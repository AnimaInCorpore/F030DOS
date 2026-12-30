"""Level 1 as it is played, with the light that moves: ../logic's pilot plays it, and
the original's own code says how bright every corner is in every picture.  Makes
folders like build/disk for ../bench (run.py --disk): the way of COUNT steps of the
game from step 0, COUNT, 2 COUNT ... on, each three times over:

  N_still   the level's own light only, as in the benchmark's fly-through
  N_head    and the player's headlight, which is always on
  N_all     and shots, muzzle flashes, explosions, robots, what lies about, and the
            flashing after the reactor has gone up

usage: python3 light.py GAMEDIR LOGIC.EXE DISK OUTDIR [--parts 4] [--count 300] [--slow 1]

--slow N flies the same way at 1/N of the speed: N pictures a step, so COUNT steps are
N * COUNT pictures.  Those between two steps have the place, the view and the light
that moves in between, too.  (Not a game played in finer steps: the pilot would fly
elsewhere.)

LIGHT.BIN  longs: per picture where its entries begin (bytes into the file), and
           where the last one's end; an entry: address of a face's two light words
           in LEVEL.DSP's X memory, and the two.  Only what changes is there; the
           first picture's entries set everything that ever does.
"""
import concurrent.futures
import math
import os
import shutil
import struct
import subprocess
import sys

import refrender
from convert import cross, depth, hog, norm, read_level
from refrender import s24

HERE = os.path.dirname(os.path.abspath(__file__))
KINDS = ("still", "head", "all")
MOST = 63 * 32          # 31.5 of the 32 levels, where the original's spans stop
# the original's view space in the full window at 320x200: Window_scale, Render_zoom
SX, SY, SZ = 0.75, 1.0, 0x9000 / 65536
# what ../bench/bench.s has room for: PATH_BYTES / 52, LIGHT_BYTES
MOST_PICTURES, MOST_LIGHT = 4800, 2048 * 1024


def play(logic, game, out, mode, steps):
    os.makedirs(out, exist_ok=True)
    for name in ("DESCENT.HOG", "DESCENT.PIG"):
        if not os.path.exists(os.path.join(out, name)):
            shutil.copyfile(os.path.join(game, name), os.path.join(out, name))
    with open(os.path.join(out, "LOGIC.CFG"), "w") as f:
        f.write("1 1 %d 5 0 -1 0 0 0 %d\n" % (steps, mode))
    subprocess.run([os.path.abspath(logic)], cwd=out, check=True, stdout=subprocess.DEVNULL)


def convert(game, camera, first, count, out):
    subprocess.run([sys.executable, os.path.join(HERE, "convert.py"), os.path.join(game, "DESCENT.HOG"),
                    os.path.join(game, "DESCENT.PIG"), out, "--camera", camera, str(first), str(count)], check=True)


def mix(a, b, part):
    return [x + (y - x) * part for x, y in zip(a, b)]


def between(game, lines, slow, name):
    """CAMERA.TXT with SLOW pictures a step; the last step stands still."""
    verts, segs = read_level(hog(os.path.join(game, "DESCENT.HOG"))["level01.rdl"])
    outside = 0
    with open(name, "w") as f:
        for a, b in zip(lines, lines[1:] + lines[-1:]):
            print(*a, file=f)
            near = list(dict.fromkeys([a[0], b[0]] + [k for s in (a[0], b[0]) for k in segs[s]["kids"] if k >= 0]))
            for i in range(1, slow):
                v = mix(a[2:], b[2:], i / slow)
                eye = [x / 65536 for x in v[:3]]
                ahead = norm(v[9:12])
                right = norm(cross(v[6:9], ahead))
                deep = {k: depth(verts, segs[k], eye) for k in near}
                at = next((k for k in near if deep[k] >= 0), None)
                if at is None:
                    at = max(near, key=deep.get)
                    outside += 1
                axes = [round(65536 * x) for axis in (right, cross(ahead, right), ahead) for x in axis]
                print(at, a[1], *map(round, v[:3]), *axes, file=f)
    print("%d pictures a step; %d of those between are in no cell" % (slow, outside))


def write_view(name, seen):
    with open(name, "wb") as f:
        for queue in seen:
            f.write(struct.pack(">%dH" % (1 + len(queue)), len(queue), *queue))


def in_view(job):
    """The cells in view in some pictures, at 256x240: the other sizes see no more."""
    folder, pictures = job
    data = refrender.Data(folder)
    return [refrender.walk(data, p, 0)[0] for p in pictures]


def magnitude(v):
    """vm_vec_mag_quick"""
    a, b, c = sorted(map(abs, v), reverse=True)
    return a + (b / 4 + c / 8) * 1.5


def headlight(eye, axes, corner, normal):
    """compute_headlight_light: Beam_brightness and Face_reflectivity are 1/2"""
    d = [a - b for a, b in zip(corner, eye)]
    right, up, fwd = (sum(a * b for a, b in zip(d, axis)) for axis in axes)
    far = magnitude((right * SX, up * SY, fwd * SZ))
    if far >= 64:
        return 0.0
    facing = max(0.0, -0.5 * sum(a * b for a, b in zip(axes[2], normal)))
    return 0.5 * (64 - far) / 32 * (0.25 + facing / 2)


def faces(data):
    """Per cell its faces: address of the light words, corners, normal, own light."""
    cells = []
    for s in range(min(data.x[0x100 + i] & 0xffff for i in (0,)) - 0x100):
        head = data.x[0x100 + s]
        a, found, points = head & 0xffff, [], set()
        for _ in range(head >> 16):
            w = data.x[a]
            v = [data.x[a + 1] & 0xfff, data.x[a + 1] >> 12, data.x[a + 2] & 0xfff, data.x[a + 2] >> 12]
            points.update(v)
            if w & 3 == 2:
                a += 3
                continue
            own = [data.x[a + 7] & 0xfff, data.x[a + 7] >> 12, data.x[a + 8] & 0xfff, data.x[a + 8] >> 12]
            found.append((a + 7, v, own))
            a += 9
        at = {o: [c / refrender.UNIT for c in data.vertex(o)] for o in points}
        middle = [sum(p[i] for p in at.values()) / len(at) for i in range(3)]
        out = []
        for address, v, own in found:
            p, q, r = (at[o] for o in v[:3])
            e, f = [b - a for a, b in zip(p, q)], [b - a for a, b in zip(p, r)]
            n = [e[1] * f[2] - e[2] * f[1], e[2] * f[0] - e[0] * f[2], e[0] * f[1] - e[1] * f[0]]
            size = math.hypot(*n) or 1.0
            if sum(a * (m - b) for a, m, b in zip(n, middle, p)) < 0:
                size = -size                        # the original's point into the cell
            out.append((address, v, [at[o] for o in v], [a / size for a in n], own))
        cells.append(out)
    return cells


def light(kind, folder, seen, camera, dynamic):
    """LIGHT.BIN for these pictures; dynamic[p]: what the original gave each vertex."""
    data = refrender.Data(folder)
    cells = faces(data)
    now, changes = {}, []
    for cell in cells:
        for address, _, _, _, own in cell:
            now[address] = tuple(own)
    first = {}
    for p, queue in enumerate(seen):
        eye = [s24(a) / refrender.UNIT for a in data.path[p][:3]]
        axes, flash = camera[p]
        change = []
        for s in queue:
            for address, v, at, normal, own in cells[s]:
                l = []
                for o, corner, base in zip(v, at, own):
                    if kind == "all":
                        base = base * flash + dynamic[p][o // 3] / 32
                    l.append(max(0, min(MOST, int(base + 2048 * headlight(eye, axes, corner, normal)))))
                l = tuple(l)
                if l != now[address]:
                    now[address] = l
                    if p:
                        change.append((address, l))
                first.setdefault(address, l)
        changes.append(change)
    changes[0] = sorted(first.items())
    at, table, body = 4 * (len(changes) + 1), [], []
    for change in changes:
        table.append(at + 4 * len(body))
        for address, l in change:
            body += [address, l[0] | l[1] << 12, l[2] | l[3] << 12]
    table.append(at + 4 * len(body))
    assert table[-1] <= MOST_LIGHT, "%s: %d bytes of light, too many for bench.s" % (folder, table[-1])
    with open(os.path.join(folder, "LIGHT.BIN"), "wb") as f:
        f.write(struct.pack(">%dI" % (len(table) + len(body)), *table, *body))
    return folder, sum(map(len, changes[1:])) / max(1, len(changes) - 1)


def main():
    game, logic, disk, out = sys.argv[1:5]
    arg = lambda name, d: int(sys.argv[sys.argv.index(name) + 1]) if name in sys.argv else d
    parts, count, slow = arg("--parts", 4), arg("--count", 300), arg("--slow", 1)
    size = count * slow             # pictures a part
    assert size <= MOST_PICTURES, "%d pictures, too many for bench.s" % size
    folder = os.path.join(out, "game")
    play(logic, game, folder, 1, parts * count)
    camera = os.path.join(folder, "CAMERA.TXT")
    lines = [[int(x) for x in line.split()] for line in open(camera)]
    assert len(lines) >= parts * count, "the game was over after %d steps" % len(lines)
    gone, n = [], 0                 # flash_frame: a fifth of a turn in 1/5 s
    for v in lines:
        n += v[1] >> 1 & 1
        gone.append(n)
    shown = lines
    if slow > 1:
        camera = os.path.join(folder, "BETWEEN.TXT")
        between(game, lines, slow, camera)
        shown = [[int(x) for x in line.split()] for line in open(camera)]
        gone = [a + (b - a) * i / slow for a, b in zip(gone, gone[1:] + gone[-1:]) for i in range(slow)]
    views = [([[a / 65536 for a in v[i:i + 3]] for i in (5, 8, 11)],
              (math.sin(2 * math.pi * 0.2 * n) + 1) / 2 if n else 1.0) for v, n in zip(shown, gone)]
    names = [[os.path.join(out, "%d_%s" % (n + 1, k)) for k in KINDS] for n in range(parts)]
    with concurrent.futures.ThreadPoolExecutor() as pool:
        list(pool.map(lambda n: convert(game, camera, n * size, size, names[n][0]), range(parts)))
    with concurrent.futures.ProcessPoolExecutor(min(12, os.cpu_count() or 1)) as pool:
        jobs = [(names[n][0], range(p, min(size, p + 25))) for n in range(parts) for p in range(0, size, 25)]
        seen = sum(pool.map(in_view, jobs), [])
        # the game lights what is in view in a step, or in a picture next to it
        view = os.path.join(folder, "VIEW.BIN")
        write_view(view, [list(dict.fromkeys(s for q in [seen[p]] + seen[max(0, p - slow + 1):p + slow] for s in q))
                          for p in range(0, len(seen), slow)])
        play(logic, game, folder, 2, parts * count)
        if slow > 1:                # ../logic/run.py --light times the steps' own
            write_view(view, seen[::slow])
        length = os.path.getsize(os.path.join(folder, "LIGHTS.BIN")) // (parts * count)
        with open(os.path.join(folder, "LIGHTS.BIN"), "rb") as f:
            steps = [struct.unpack("<%di" % (length // 4), f.read(length)) for _ in range(parts * count)]
        dynamic = [mix(a, b, i / slow) if i else a for a, b in zip(steps, steps[1:] + steps[-1:]) for i in range(slow)]
        todo = []
        for n in range(parts):
            for k in KINDS:
                d = os.path.join(out, "%d_%s" % (n + 1, k))
                os.makedirs(d, exist_ok=True)
                for name in ("LEVEL.DSP", "TEX.BIN", "SHADE.BIN", "PATH.BIN", "BENCH.TOS", "DSP.LOD"):
                    source = os.path.join(disk if name in ("BENCH.TOS", "DSP.LOD") else names[n][0], name)
                    if source != os.path.join(d, name):
                        shutil.copyfile(source, os.path.join(d, name))
                if k != "still":
                    a = slice(n * size, (n + 1) * size)
                    todo.append(pool.submit(light, k, d, seen[a], views[a], dynamic[a]))
        for t in todo:
            print("%s: %.0f faces a picture change their light" % t.result())
    fighting = [sum(v[1] & 1 for v in lines[n * count:(n + 1) * count]) for n in range(parts)]
    print("steps with a fight, of %d: %s; reactor gone from step %s on" % (
        count, fighting, next((i for i, v in enumerate(lines) if v[1] & 2), "-")))


if __name__ == "__main__":
    main()
