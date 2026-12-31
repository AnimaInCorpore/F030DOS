"""Magic Carpet's landscape as CARPET.EXE (CD of 1994) draws it, from the memory of a running level.

The game makes its landscape at run time from a few numbers, so `record` lets it do that in
DOSBox Staging and keeps the memory afterwards.  `grid`, `triangles` and `rows` follow the
program's routines at 0x202050 and 0x24b2e3 (linear addresses there; MC94_1:19050 and
MC94_1:622e3 in ../analysis/landscape.md): what is drawn, in which
order, with which texture corners and which light.  Left out: the sky's picture, reflections;
things.py has what stands in the cells.
"""
import http.client
import json
import math
import os
import shutil
import struct
import subprocess
import time

LOW, TOP = 0x200000, 0x730000           # what `record` keeps, with the screen and the
STATE_BYTES = 0x7463 + 1000 * 0xa4      # state of the game, which has the things in it
HEIGHT, TYPE, SHADE, ANGLE = 0x2a4fb0, 0x294fb0, 0x2b4fb0, 0x2c4fb0
TABLE, SINE, QUADRANTS, CORNERS, TILES, TILE = 0x2809b0, 0x25f7ec, 0x25ab20, 0x25ab48, 0x6fc038, 0x261fec
EYE_X, EYE_Y, EYE_Z, YAW, STATE = 0x27c8ac, 0x27c8aa, 0x27c884, 0x27c8a8, 0x274f6c
ASIDE = 0x25af7c
FAR, FOG, FOG_END = 5120 ** 2, 3840 ** 2, 4864 ** 2

CONF = """[sdl]
output = texture
fullscreen = false
[dosbox]
machine = svga_s3
memsize = 16
[cpu]
core = normal
cpu_cycles = 40000
cpu_cycles_protected = 40000
[mixer]
nosound = true
[sblaster]
sbtype = none
oplmode = none
[webserver]
webserver_enabled = on
webserver_bind_address = 127.0.0.1
webserver_port = {port}
[autoexec]
mount c "{c}"
imgmount d "{cd}" -t iso
c:
cd \\carpet
CARPET.EXE -custom -level {level}
"""


def record(dosbox, disc, game, folder, level):
    """Start a level of the original and keep its memory and screen: folder/level.mem."""
    c = os.path.join(folder, "C")
    shutil.rmtree(c, ignore_errors=True)
    shutil.copytree(game, os.path.join(c, "CARPET"))
    port = 8200 + level
    conf = os.path.join(folder, "dosbox.conf")
    with open(conf, "w") as f:
        f.write(CONF.format(port=port, c=os.path.abspath(c), cd=os.path.abspath(disc), level=level))
    p = subprocess.Popen([dosbox, "--noprimaryconf", "--nolocalconf", "--conf", conf],
                         env=dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy"),
                         stdout=open(os.path.join(folder, "dosbox.log"), "w"), stderr=subprocess.STDOUT)

    def read(at, n):
        line = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
        line.request("GET", "/api/v1/memory/%#x/%#x" % (at, n))
        r = line.getresponse()
        body = r.read()
        line.close()
        if r.status >= 300:
            raise OSError(r.status)
        return body

    try:
        end = time.time() + 60
        while True:
            if time.time() > end or p.poll() is not None:
                raise SystemExit("the original did not reach level %d" % level)
            time.sleep(1)
            try:                                # drawn once there is an eye and a landscape
                if read(0x449, 1)[0] == 0x13 and any(read(EYE_X, 2)) and any(read(HEIGHT, 65536)):
                    break
            except (OSError, http.client.HTTPException, json.JSONDecodeError):
                pass
        time.sleep(4)
        memory = b"".join(read(a, min(1 << 20, TOP - a)) for a in range(LOW, TOP, 1 << 20))
        screen = read(0xa0000, 64000)
        state = struct.unpack("<I", read(STATE, 4))[0]
        state = b"".join(read(state + a, min(1 << 16, STATE_BYTES - a)) for a in range(0, STATE_BYTES, 1 << 16))
    finally:
        p.terminate()
        p.wait()
        shutil.rmtree(c, ignore_errors=True)
    with open(os.path.join(folder, "level.mem"), "wb") as f:
        f.write(memory + screen + state)


class Level:
    def __init__(self, path):
        m = open(path, "rb").read()
        self.memory = m
        self.screen, self.state = m[TOP - LOW:TOP - LOW + 64000], m[TOP - LOW + 64000:]

        def part(at, n):
            return m[at - LOW:at - LOW + n]

        def number(at, form="<i"):
            return struct.unpack_from(form, m, at - LOW)[0]
        self.height, self.type, self.shade, self.angle = (part(a, 65536) for a in (HEIGHT, TYPE, SHADE, ANGLE))
        self.sine = [number(SINE + 4 * i) for i in range(2560)]
        self.quadrants = [struct.unpack("10b", part(QUADRANTS + 10 * q, 10)) for q in range(4)]
        self.corners = [[number(CORNERS + 32 * i + 4 * k) for k in range(8)] for i in range(32)]
        self.table = part(TABLE, 64 * 256)
        base, sheet = number(TILE), part(TILES, 256 * 608)
        assert base == TILES, "the program lies elsewhere in memory"
        self.used = sorted(set(self.type))
        self.tiles = {}
        for t in self.used:
            a = number(TILE + 4 * t) - base
            self.tiles[t] = b"".join(sheet[a + 256 * y:a + 256 * y + 32] for y in range(32))
        state = number(STATE)
        self.turn = number(state + number(state + 8, "<h") * 0x801 + 0x341d)
        aside = number(ASIDE), number(ASIDE + 4)        # how far the eye is off the player (MC94_1:1f6e0)
        self.place = (number(EYE_X, "<H") - aside[0] & 0xffff, number(EYE_Y, "<H") - aside[1] & 0xffff,
                      number(EYE_Z) - 128 & 0xffff, number(YAW, "<H") & 0x7ff)
        self.start = dict(x=number(EYE_X, "<H"), y=number(EYE_Y, "<H"), z=number(EYE_Z), yaw=number(YAW, "<H"), roll=0,
                          turn=self.turn, w=320, h=200)


def scale(eye):
    return math.isqrt(eye["w"] ** 2 + eye["h"] ** 2) * 128 >> 8


def block(level, eye):
    """The block of corners around the eye: quadrant, angle within it, first corner's place
    to the side and ahead, its map cell and the steps along a row and to the next one."""
    a = (eye["yaw"] & 0x7ff) + 0x100
    q, rest = a >> 9 & 3, (a & 0x1ff) - 0x100 & 0x7ff
    x, y = eye["x"] & 255, eye["y"] & 255
    side, ahead = ((-x - 0x1300, y - 256), (-y - 0x1300, -x), (x - 0x1300, -y), (y - 0x1300, x - 256))[q]
    t = level.quadrants[q]
    column = t[8], t[9]                         # t[4], t[5]: from there to the cell whose things stand here
    row = t[6] + 40 * t[8], t[7] + 40 * t[9]
    return q, rest, side, ahead, ((eye["x"] >> 8) + t[0], (eye["y"] >> 8) + t[1]), column, row, (t[2], t[3])


def quotient(a, b):                             # as idiv
    return abs(a) // b if a >= 0 else -(abs(a) // b)


def grid(level, eye, far=FAR):
    """21 rows of 40 corners: x, y, light (16.16), flags, type, texture corners, cell of the things (or None), near row first."""
    q, rest, side, ahead, (mx0, my0), column, row, (tx, ty) = block(level, eye)
    sn, cs, s, turn = level.sine[rest], level.sine[rest + 512], scale(eye), eye["turn"] << 6
    sr, cr = level.sine[eye["roll"] & 0x7ff], level.sine[(eye["roll"] & 0x7ff) + 512]
    out = []
    for j in range(21):
        line = []
        for i in range(40):
            mx, my = mx0 + row[0] * j + column[0] * i & 255, my0 + row[1] * j + column[1] * i & 255
            a, f, k = side + 256 * i, ahead + 256 * j, my << 8 | mx
            x, z = (cs * a >> 16) - (sn * f >> 16), (sn * a >> 16) + (cs * f >> 16)
            d, flags = x * x + z * z, (a >= 0) * 4 | (mx + my & 1)
            if z <= -256 or d >= far:
                line.append((0, 0, 0, flags | 2, 0, 0, None))
                continue
            z = max(z, 128)
            y, light = level.height[k] * 32 - eye["z"], (level.shade[k] << 16) + 0x8000
            if level.angle[k] & 8:              # the sea's waves
                w = (level.sine[turn + (my << 7) & 0x7ff] >> 8) * (level.sine[turn + (mx << 7) & 0x7ff] >> 8)
                y -= w >> 10
                light += 8 * w
            if d > FOG:
                light = max(0, light * (FOG_END - d) // (FOG_END - FOG))
            sx, sy = quotient(x * s, z), quotient(y * s, z) + (eye.get("pitch", 0) * eye["w"] >> 8)
            px, py = eye["w"] // 2 + (sx * cr - sy * sr >> 16), eye["h"] // 2 - (sy * cr + sx * sr >> 16)
            flags |= (px < 0) * 8 | (px >= eye["w"]) * 16 | (py < 0) * 32 | (py >= eye["h"]) * 64
            n = (my + ty & 255) << 8 | (mx + tx & 255)
            line.append((px, py, light, flags, level.type[n], (level.angle[n] >> 2 & 0x1c) + q,
                         (my + ty + level.quadrants[q][5] & 255) << 8 | (mx + tx + level.quadrants[q][4] & 255)))
        out.append(line)
    return out


def cells(level, corners):
    """In the order they are drawn: type and the two triangles, three corners (x, y, u, v, light) each, of a cell, or
    () if it is dropped, and the cell whose things are drawn after it."""
    for j in range(20, 0, -1):
        far, near = corners[j], corners[j - 1]
        middle = next((i for i in range(1, 40) if far[i][3] & 4), 40)
        for i in list(range(middle - 1)) + list(range(38, middle - 2, -1)):
            p = far[i], far[i + 1], near[i + 1], near[i]
            if (p[0][3] | p[1][3] | p[2][3] | p[3][3]) & 2 or p[0][3] & p[1][3] & p[2][3] & p[3][3] & 0x78:
                yield p[0][4], (), p[0][6]
                continue
            t = level.corners[p[0][5]]
            a, b, c, d = ((c[0], c[1], t[2 * k], t[2 * k + 1], c[2]) for k, c in enumerate(p))
            yield p[0][4], ((a, d, b), (d, c, b)) if p[0][3] & 1 else ((a, c, b), (a, d, c)), p[0][6]


def triangles(level, corners):
    """Type and three corners of each triangle, in the order they are drawn."""
    for kind, both, _ in cells(level, corners):
        for three in both:
            yield kind, three


def rows(three, w, h):
    """(y, first x, end x, u, v, light at the first) of each row, and a pixel's steps; or None."""
    p, q, r = three
    if (q[0] - p[0]) * (r[1] - p[1]) - (r[0] - p[0]) * (q[1] - p[1]) >= 0:
        return None                             # seen from below
    a, b, c = sorted(three, key=lambda k: k[1])
    n, m = c[1] - a[1], b[1] - a[1]
    middle = a[0] + (c[0] - a[0]) * m / n
    wide = b[0] - middle
    step = [(b[k] - a[k] - (c[k] - a[k]) * m / n) / wide if abs(wide) >= 1 else 0 for k in (2, 3, 4)]
    out = []
    for y in range(max(0, a[1]), min(h, c[1])):
        t = (y - a[1]) / n
        long = a[0] + (c[0] - a[0]) * t
        short = a[0] + (b[0] - a[0]) * (y - a[1]) / m if y < b[1] else b[0] + (c[0] - b[0]) * (y - b[1]) / (c[1] - b[1])
        left = min(long, short)
        x0, x1 = max(0, math.floor(left + 1e-6)), min(w, math.floor(max(long, short) + 1e-6))
        if x1 > x0:
            first = (x0 - math.floor(left + 1e-6)) + left - long
            out.append((y, x0, x1) + tuple(a[k] + (c[k] - a[k]) * t + first * s for k, s in zip((2, 3, 4), step)))
    return out, step


def draw(level, eye, pixel, empty, far=FAR, things=None):
    """Every pixel of the view as pixel(type, u, v, light) makes it; things(out, cell, type) draws what stands in a cell."""
    w, h = eye["w"], eye["h"]
    out = [empty] * (w * h)
    for kind, both, cell in cells(level, grid(level, eye, far)):
        for three in both:
            got = rows(three, w, h)
            if got:
                (du, dv, dl) = got[1]
                for y, x0, x1, u, v, light in got[0]:
                    for x in range(x0, x1):
                        out[y * w + x] = pixel(kind, u, v, light)
                        u, v, light = u + du, v + dv, light + dl
        if things and cell is not None:
            things(out, cell, kind)
    return out


def flight(level, count, w=256, h=200, step=110):
    """Over the level from the player's place, towards land, 384 above the ground (a cell is 256).

    It turns as the original does (MC94_1:2b9ff, MC94_1:2fc00), a tick a picture: the roll goes a quarter
    of the way to what is asked for, and the direction changes by an eighth of the roll."""
    def ground(x, y):
        return max(level.height[(int(y) + b >> 8 & 255) << 8 | (int(x) + a >> 8 & 255)]
                   for a in (-128, 128, 384) for b in (-128, 128, 384)) * 32

    def land(a):
        return sum(ground(x + math.sin(a) * d, y - math.cos(a) * d) > 0 for d in range(512, 5120, 512))
    x, y, z, yaw, roll, out = float(level.start["x"]), float(level.start["y"]), float(level.start["z"]), 0., 0., []
    for k in range(count):
        if k % 24 == 0:
            want = 8 * 1024 / math.pi / 24 * max((-.9, -.5, -.2, 0, .2, .5, .9),
                       key=lambda d: land(yaw + d) - abs(d) * .8 + .7 * math.sin(k * 1.7 + d * 5))
        roll += (want - roll) / 4
        yaw += roll / 8 * math.pi / 1024
        x += math.sin(yaw) * step
        y -= math.cos(yaw) * step
        z += (max(ground(x, y), ground(x + math.sin(yaw) * 512, y - math.cos(yaw) * 512)) + 384 - z) * .2
        out.append(dict(x=int(x) & 65535, y=int(y) & 65535, z=int(z), yaw=int(yaw * 1024 / math.pi) & 0x7ff,
                        roll=int(roll) & 0x7ff, turn=level.turn + k, w=w, h=h))
    return out
