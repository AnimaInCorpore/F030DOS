"""Reference renderer: the benchmark's algorithm in floating point, on the files
convert.py made.  Perspective is exact at every pixel, so it is what the
Falcon's pictures are compared with.

usage: python3 refrender.py datadir outdir [--mode M] [--pictures 0,100,200]
       writes ref_MNNN.raw (the screen as the Falcon holds it) and .png
"""
import math
import os
import struct
import sys
import zlib

UNIT = 1024
# width, height, bytes a logical row, bytes a logical pixel, first byte
MODES = {0: (256, 240, 512, 2, 0), 1: (128, 120, 1024, 4, 0), 2: (256, 200, 512, 2, 0)}
# The view is as high as y' = z': 200 rows at the scale of 240 take x' and z' smaller.
SCALE = {0: 1.0, 1: 1.0, 2: 200 / 240}
MAX_SEGS = 100


def s24(x):
    return x - 0x1000000 if x & 0x800000 else x


class Data:
    def __init__(self, path):
        d = open(os.path.join(path, "LEVEL.DSP"), "rb").read()
        p, self.x, self.y = 0, {}, {}
        while True:
            space = struct.unpack_from(">i", d, p)[0]
            if space < 0:
                break
            addr, n = struct.unpack_from(">ii", d, p + 4)
            words = struct.unpack_from(f">{n}I", d, p + 12)
            (self.x if space == 0 else self.y).update(enumerate(words, addr))
            p += 12 + 4 * n
        self.bits = 12 if len(self.y) <= 4096 else 16       # as convert.py has it
        self.tex = open(os.path.join(path, "TEX.BIN"), "rb").read()
        s = open(os.path.join(path, "SHADE.BIN"), "rb").read()
        self.shade = struct.unpack(f">{len(s) // 2}H", s)
        p = open(os.path.join(path, "PATH.BIN"), "rb").read()
        self.path = [struct.unpack_from(">13I", p, 52 * i) for i in range(len(p) // 52)]
        p = os.path.join(path, "LIGHT.BIN")         # moving light (light.py makes it)
        d = open(p, "rb").read() if os.path.exists(p) else b""
        self.lights = struct.unpack(f">{len(d) // 4}I", d)
        self.still = dict(self.x)

    def lit(self, picture):
        """The faces' light as it is in this picture."""
        if self.lights:
            self.x = dict(self.still)
            for i in range(self.lights[0] // 4, self.lights[picture + 1] // 4, 3):
                a = self.lights[i]
                self.x[a], self.x[a + 1] = self.lights[i + 1:i + 3]

    def vertex(self, ofs):
        return [s24(self.y[0x1000 + ofs + k]) for k in range(3)]

    def segment(self, s):
        head = self.x[0x100 + s]
        a = head & 0xffff
        for _ in range(head >> 16):
            w = self.x[a]
            low, b = (1 << self.bits) - 1, self.bits
            v = [self.x[a + 1] & low, self.x[a + 1] >> b, self.x[a + 2] & low, self.x[a + 2] >> b]
            n = w >> 4 & 15
            if w & 3 == 2:
                yield ("portal", w >> 8, v[:n], None, None)
                a += 3
            else:
                uv = [self.x[a + 3 + i] for i in range(4)]
                l = [self.x[a + 7] & 0xfff, self.x[a + 7] >> 12, self.x[a + 8] & 0xfff, self.x[a + 8] >> 12]
                att = [((u & 0xfff) / 8, (u >> 12) / 8, li / 64) for u, li in zip(uv, l)]
                yield ("face", w >> 8, v[:n], att[:n], None)
                a += 9


def clip(poly, plane):
    out = []
    for i, a in enumerate(poly):
        b = poly[(i + 1) % len(poly)]
        da, db = plane(a), plane(b)
        if da >= 0:
            out.append(a)
        if (da >= 0) != (db >= 0):
            t = da / (da - db)
            out.append([a[k] + t * (b[k] - a[k]) for k in range(len(a))])
    return out


PLANES = (lambda p: p[2] + p[0], lambda p: p[2] - p[0],
          lambda p: p[2] + p[1], lambda p: p[2] - p[1])


def project(poly, w, h, near):
    """[x', y', z', ...] to [sx - .5, sy - .5, q, q*u, q*v, l]."""
    out = []
    for p in poly:
        z = max(p[2], 1e-6)
        q = near / z
        r = [w / 2 + w / 2 * p[0] / z - 0.5, h / 2 - h / 2 * p[1] / z - 0.5, q]
        if len(p) > 3:
            r += [p[3] * q, p[4] * q, p[5]]
        out.append(r)
    return out


def area(pts):
    return sum(a[0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * a[1]
               for i, a in enumerate(pts))


def walk(data, picture, mode):
    """The cells in view in the order found, each one's window, and what makes a
    polygon of the level one of the picture."""
    w, h = MODES[mode][:2]
    rec = data.path[picture]
    eye = [s24(a) for a in rec[:3]]
    m = [s24(a) / 8388608 for a in rec[3:12]]
    m = [a if 3 <= i < 6 else a * SCALE[mode] for i, a in enumerate(m)]
    near = 0.75 * UNIT * SCALE[mode]
    start = rec[12]
    cache = {}

    def view(ofs):
        if ofs not in cache:
            d = [a - b for a, b in zip(data.vertex(ofs), eye)]
            cache[ofs] = [sum(m[3 * r + k] * d[k] for k in range(3)) for r in range(3)]
        return cache[ofs]

    def build(vofs, att):
        poly = [view(o) + (list(att[i]) if att else []) for i, o in enumerate(vofs)]
        # no near plane for portals: one right at the eye still leads on
        for plane in (lambda p: p[2] - near,) + PLANES if att else PLANES:
            poly = clip(poly, plane)
            if len(poly) < 3:
                return None
        pts = project(poly, w, h, near)
        return pts if area(pts) > 0 else None

    # queue: the segments in the order found, drawn backwards.  A segment whose
    # window grows afterwards is walked through again.
    queue, windows = [start], {start: (0, 0, w, h)}
    work = [start]
    while work:
        s = work.pop(0)
        wx0, wy0, wx1, wy1 = windows[s]
        for kind, kid, vofs, _, _ in data.segment(s):
            if kind != "portal":
                continue
            o = windows.get(kid)
            if o and o[0] <= wx0 and o[1] <= wy0 and o[2] >= wx1 and o[3] >= wy1:
                continue
            pts = build(vofs, None)
            if not pts:
                continue
            x0 = max(wx0, math.ceil(min(p[0] for p in pts)))
            x1 = min(wx1, math.ceil(max(p[0] for p in pts)))
            y0 = max(wy0, math.ceil(min(p[1] for p in pts)))
            y1 = min(wy1, math.ceil(max(p[1] for p in pts)))
            if x0 >= x1 or y0 >= y1:
                continue
            if o:
                union = (min(x0, o[0]), min(y0, o[1]), max(x1, o[2]), max(y1, o[3]))
                if union == o:
                    continue
                windows[kid] = union
            elif len(queue) < MAX_SEGS:
                windows[kid] = (x0, y0, x1, y1)
                queue.append(kid)
            else:
                continue
            if kid not in work:
                work.append(kid)
    return queue, windows, build


def render(data, picture, mode, stats):
    w, h, row_bytes, px_bytes, base = MODES[mode]
    data.lit(picture)
    queue, windows, build = walk(data, picture, mode)
    fb = [None] * (w * h)
    for s in reversed(queue):
        wx0, wy0, wx1, wy1 = windows[s]
        for kind, tex, vofs, att, _ in data.segment(s):
            if kind != "face":
                continue
            pts = build(vofs, att)
            if not pts:
                continue
            stats["faces"] += 1
            n = len(pts)
            for y in range(max(wy0, math.ceil(min(p[1] for p in pts))), min(wy1, math.ceil(max(p[1] for p in pts)))):
                ends = []
                for i in range(n):
                    a, b = pts[i], pts[(i + 1) % n]
                    if a[1] > b[1]:
                        a, b = b, a
                    if a[1] <= y < b[1]:
                        t = (y - a[1]) / (b[1] - a[1])
                        ends.append([a[k] + t * (b[k] - a[k]) for k in (0, 2, 3, 4, 5)])
                if len(ends) < 2:
                    continue
                l, r = min(ends), max(ends)
                x0, x1 = max(wx0, math.ceil(l[0])), min(wx1, math.ceil(r[0]))
                if x0 >= x1:
                    continue
                stats["spans"] += 1
                stats["pixels"] += x1 - x0
                stats["pieces"] += (x1 - x0 + 15) // 16
                for x in range(x0, x1):
                    t = (x - l[0]) / (r[0] - l[0])
                    q, qu, qv, li = (l[k] + t * (r[k] - l[k]) for k in (1, 2, 3, 4))
                    texel = data.tex[tex * 16384 + (int(qv / q) & 63) * 256 + (int(qu / q) & 255)]
                    fb[y * w + x] = data.shade[min(33, max(0, int(li))) * 256 + texel]
    stats["segments"] += len(queue)

    screen = bytearray(256 * 240 * 2)
    holes = 0
    for y in range(h):
        for x in range(w):
            c = fb[y * w + x]
            if c is None:
                holes += 1
                continue
            word = struct.pack(">H", c)
            at = base + y * row_bytes + x * px_bytes
            if mode == 1:
                for a in (at, at + 2, at + 512, at + 514):
                    screen[a:a + 2] = word
            else:
                screen[at:at + 2] = word
    stats["holes"] += holes
    return bytes(screen)


def png(path, screen, width=256, height=240):
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            c = screen[(y * width + x) * 2] << 8 | screen[(y * width + x) * 2 + 1]
            r, g, b = c >> 11, c >> 5 & 63, c & 31
            rows += bytes((r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2))

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))


def main():
    data = Data(sys.argv[1])
    out = sys.argv[2]
    os.makedirs(out, exist_ok=True)
    arg = lambda name, d: sys.argv[sys.argv.index(name) + 1] if name in sys.argv else d
    mode = int(arg("--mode", "0"))
    for picture in (int(a) for a in arg("--pictures", "0,75,150,225").split(",")):
        stats = dict.fromkeys(("segments", "faces", "spans", "pieces", "pixels", "holes"), 0)
        screen = render(data, picture, mode, stats)
        name = os.path.join(out, f"ref_{mode}_{picture:03}")
        open(name + ".raw", "wb").write(screen)
        png(name + ".png", screen)
        print(picture, stats)


if __name__ == "__main__":
    main()
