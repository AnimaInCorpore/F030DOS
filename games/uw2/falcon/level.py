"""A level of Ultima Underworld II as walk.s wants it.  Target artefact: no DOS counterpart; the output holds
game data and stays in build/.  Reads the local game files that work/ark.py knows (analysis/data-formats.md)."""
import collections, math, struct, sys
from pathlib import Path
import numpy as np

HERE = Path(__file__).resolve().parent
WORK = HERE.parent / "work"
sys.path.insert(0, str(WORK))
from ark import Ark  # noqa: E402

UNIT, STEPS = 2048, 512                     # a tile, a step of height
EYE = round(.68 * UNIT)                     # placeholders: eye, lens, reach, light, ceiling's texture
HFOV, FAR, CEILING = 64, 12, 15
AROUND = 14
SIDES = "nsew"
OPEN = {0: "", 1: "nsew", 2: "se", 3: "sw", 4: "ne", 5: "nw", 6: "nsew", 7: "nsew", 8: "nsew", 9: "nsew"}
STEP = {"n": (0, 1), "s": (0, -1), "e": (1, 0), "w": (-1, 0)}
BACK = dict(zip("nsew", "snwe"))
ENDS = {"n": ((0, 1), (1, 1)), "s": ((1, 0), (0, 0)), "e": ((1, 1), (1, 0)), "w": ((0, 0), (0, 1))}  # left, right from inside
CORNERS = ((0, 0), (1, 0), (1, 1), (0, 1))


class Level:
    def __init__(self, number):
        ark = Ark(WORK / "extracted/D3/DATA/LEV.ARK")
        raw = np.frombuffer(ark.record(number)[0][:16384], "<u4").astype(np.int64).reshape(64, 64)
        self.kind, self.floor, self.floor_tex, self.wall_tex = raw & 15, raw >> 4 & 15, raw >> 10 & 15, raw >> 16 & 63
        self.textures = struct.unpack_from("<64H", ark.record(number + 80)[0])
        edge = np.ones((64, 64), bool)
        edge[1:-1, 1:-1] = False
        if self.kind.max() > 9 or self.kind[edge].any():
            sys.exit("level %d has tiles that walk.s does not know, or an open border" % number)

    def height(self, x, y, corner):
        cx, cy = corner
        return int(self.floor[y, x]) + {6: cy, 7: 1 - cy, 8: cx, 9: 1 - cx}.get(int(self.kind[y, x]), 0)

    def cells(self):
        out = bytearray()
        for y in range(64):
            for x in range(64):
                kind = int(self.kind[y, x])
                h = [self.height(x, y, c) for c in CORNERS]
                sides = walls = steps = 0
                tex, top = [0] * 4, [0] * 8
                for n, s in enumerate(SIDES):
                    if s not in OPEN[kind]:
                        continue
                    sides |= 1 << n
                    dx, dy = STEP[s]
                    nx, ny = x + dx, y + dy
                    if BACK[s] not in OPEN[int(self.kind[ny, nx])]:
                        walls |= 1 << n
                        continue
                    own = [self.height(x, y, c) for c in ENDS[s]]
                    other = [self.height(nx, ny, (c[0] - dx, c[1] - dy)) for c in ENDS[s]]
                    if any(o > e for o, e in zip(other, own)):
                        steps |= 1 << n
                        tex[n] = int(self.wall_tex[ny, nx])
                        top[2 * n:2 * n + 2] = [max(o, e) for o, e in zip(other, own)]
                out += bytes([sides, walls, steps, kind, *h, int(self.floor_tex[y, x]), int(self.wall_tex[y, x]), max(h), min(h), *tex, *top]) + bytes(8)
        assert len(out) == 4096 * 32
        return bytes(out)

    def used(self):
        there = self.kind > 0
        return sorted(set(self.floor_tex[there].tolist()) | set(self.wall_tex[there].tolist()) | {CEILING})

    # ---- A way through the level, the same that the films take (games/uw/falcon/uwfilm.py)
    def sweep(self, start):
        came, todo = {start: None}, collections.deque([start])
        while todo:
            x, y = here = todo.popleft()
            for s in OPEN[int(self.kind[y, x])]:
                dx, dy = STEP[s]
                nx, ny = x + dx, y + dy
                if not (0 < nx < 63 and 0 < ny < 63) or (nx, ny) in came or BACK[s] not in OPEN[int(self.kind[ny, nx])]:
                    continue
                l = ENDS[s][0]
                if abs(self.height(nx, ny, (l[0] - dx, l[1] - dy)) - self.height(x, y, l)) > 1 or 2 <= self.kind[ny, nx] <= 5:
                    continue
                came[nx, ny] = here
                todo.append((nx, ny))
        return came, here

    def way(self):
        best = None
        for y, x in np.argwhere(self.kind > 0)[::7]:
            came, end = self.sweep((int(x), int(y)))
            if best is None or len(came) > best[0]:
                best = len(came), end
        came, here = self.sweep(best[1])
        way = [here]
        while came[way[-1]]:
            way.append(came[way[-1]])
        return way[::-1]

    def path(self, pictures):
        """Per picture x, y, floor in tiles, and the heading"""
        p = np.array([(x + .5, y + .5, self.floor[y, x] / 4 + (.125 if self.kind[y, x] > 5 else 0)) for x, y in self.way()])
        i = np.arange((len(p) - 1) * 20 + 1) / 20
        line = np.stack([np.interp(i, range(len(p)), p[:, k]) for k in range(3)], -1)
        for _ in range(3):
            line = np.stack([np.convolve(np.pad(line[:, c], 7, mode="edge"), np.ones(15) / 15, "valid") for c in range(3)], -1)
        far = np.concatenate(([0], np.cumsum(np.linalg.norm(np.diff(line[:, :2], axis=0), axis=1))))
        at = lambda s: np.stack([np.interp(s, far, line[:, k]) for k in range(3)], -1)
        out = []
        for s in np.linspace(.3, far[-1] - 1.7, pictures):
            d = at(min(s + 1.6, far[-1])) - at(max(0, min(s, far[-1] - .2)))
            out.append((*at(s), math.atan2(d[0], d[1])))
        return out


def keys(steps, seed):
    """A list of (step, scan code, pressed): somebody who wanders about, and into walls"""
    rng, out, now, held = np.random.default_rng(seed), [], 0, set()
    while now < steps:
        want = set()
        if rng.random() < .85: want.add(0x48 if rng.random() < .9 else 0x50)
        if rng.random() < .55: want.add(int(rng.choice([0x4B, 0x4D])))
        if rng.random() < .15: want.add(int(rng.choice([0x1E, 0x20])))
        if rng.random() < .3: want.add(0x2A)
        out += [(now, k, 0) for k in sorted(held - want)] + [(now, k, 255) for k in sorted(want - held)]
        held, now = want, now + int(rng.integers(20, 130))
    return out + [(65535, 0, 0)]


def write(out, number, width, height, aspect, direct, pictures, steps, seed, Blob, coverage, rgb565, limits):
    """scene.bin, scene.i and model.inc for the player.  Returns the path."""
    level, o = Level(number), Blob()
    vertices, triangles = limits
    wide = width / 2 / math.tan(math.radians(HFOV / 2)); high = wide / aspect
    # The DSP takes columns from -409 to 409 and rows from -1024 to 1023.  What is nearer than WHOLE could reach
    # beyond although some of it shows, as a tile is at most 2896 deep and a piece of a wall 2048 high.
    side8 = min(15, int((409 - width / 2 - 8) / wide * 8)); steep = (1024 - height / 2 - 8) / high
    whole = max(520, math.ceil((height / 2 / high * 2896 + 2048) / (steep - height / 2 / high)))
    assert side8 / 8 > width / 2 / wide + .2 and steep >= 3
    o.add("PD_INV", "L", [15] + [min(0x7FFFFF, round((1 << 23) / n)) for n in range(1, 256)])
    for name, words in zip(("PD_COVERX", "PD_COVERY"), coverage()): o.add(name, "L", words)
    o.add("PD_CELLS", "B", level.cells())
    around = []
    for k in range(32 * 34):                # a bit per side that leads away from the eye; 0: too far
        dx, dy = k % 32 - AROUND, k // 32 - AROUND
        near = max(abs(dx), abs(dy)) < AROUND - 1 and dx * dx + dy * dy <= (FAR + .5) ** 2
        around.append(near * (128 | (dy >= 0) | (dy <= 0) * 2 | (dx >= 0) * 4 | (dx <= 0) * 8))
    o.add("PD_AROUND", "B", around)
    o.add("PD_SINE", "H", [round(16384 * math.sin(2 * math.pi * k / 4096)) for k in range(4096 + 1024)])
    place = [(k // 4 * 64 * 256 + k % 4 * 64) for k in range(64)]
    o.add("PD_PLACE", "L", place)
    light_bytes = 64 // 4 * 64 * 256 * 2
    levels = [min(15, max(0, int(((z + .5) * 256 / UNIT - 1) * 15 / (FAR - 1)))) for z in range(-128, 128)]
    o.add("PD_LIGHT", "L", [n * (light_bytes if direct else 512) for n in levels])
    used = level.used()
    o.add("PD_USED", "H", [len(used), *used])
    data = (WORK / "extracted/D2/DATA/T64.TR").read_bytes()
    sheet = np.zeros((16 * 64, 256), np.uint8)
    for k, t in enumerate(level.textures):
        at = struct.unpack_from("<I", data, 4 + 4 * t)[0]
        sheet[k // 4 * 64:k // 4 * 64 + 64, k % 4 * 64:k % 4 * 64 + 64] = np.frombuffer(data, np.uint8, 4096, at).reshape(64, 64)
    o.add("PD_TEXELS", "B", sheet.tobytes())
    files = WORK / "extracted/D3/DATA"
    pal = np.frombuffer((files / "PALS.DAT").read_bytes()[:768], np.uint8).reshape(256, 3) * 255. / 63
    dark = np.frombuffer((files / "LIGHT.DAT").read_bytes(), np.uint8)[:4096].reshape(16, 256)
    o.add("PD_CLUTS", "H", rgb565(pal[dark]).reshape(-1).tolist())
    path = level.path(pictures)
    words = [(round(x * UNIT * 256), round(y * UNIT * 256), round(a / 2 / math.pi * 65536) & 0xFFFF, round(z * UNIT)) for x, y, z, a in path]
    o.add("PD_PATH", "L", [w for x, y, a, z in words for w in (x, y, a << 16 | z)])
    o.add("PD_START", "L", [words[0][0], words[0][1], words[0][2] << 16])
    o.add("PD_KEYS", "H", [w for k in keys(steps, seed) for w in k])
    cols, ring = (width + 23) // 24, 2048
    xuv = 0x0800 + ring + triangles + 2
    xproj = xuv + 2 * triangles
    ytri = 0x07AA + max(240, 270 * (cols < 9)) * cols
    assert xproj + 4 * vertices <= 0x3EA9 and ytri + 3 * triangles <= 0x4000 and height % 8 == 0
    o.write(out / "scene.bin", out / "scene.i", [
        ("WIDTH", width), ("HEIGHT", height), ("OBJECTS", 1), ("SETS", 2), ("VERTICES", vertices), ("TRIANGLES", triangles), ("SAMPLES", pictures),
        ("STEP_TIME", 2 * 256), ("DSP_XUV", xuv), ("DSP_XPROJ", xproj), ("DSP_YTRI", ytri), ("BLACK", 1), ("POINTS", 0), ("LIVE", 0),
        ("DIRECT", int(direct)), ("SMALL", 0), ("STREAM_KB", 128 if width * height < 30000 else 256), ("SHAPES", 0), ("SHADOWS", 0), ("LEVELS", 0), ("FILLED", 0),
        ("ASPECT", round(aspect * 1000)), ("SIDE8", side8), ("STEEP", min(4, int(steep))), ("WHOLE", whole),
        ("CELL_LONGS", 1), ("CELL_ROWS", height // 4), ("LIGHT_BYTES", light_bytes), ("CEILING", CEILING), ("EYE", EYE),
        ("LENS", round(wide)), ("LENS_X", round(wide / 400 * 32768)), ("LENS_MID", round((width - 256) / 2 / 400 * 32768)), ("LENS_Y", round(high / 1000 * 32768)),
        ("ROW_DEPTH", int(high / (height / 2 + 1) * 256)),
        ("HOLE_FIRST", (first := max(0, int(height / 2 - 4.2 * high / (FAR - 2.5))))), ("HOLE_ROWS", height - 2 * first)])
    (out / "model.inc").write_text("".join("%s\t\tequ\t%d\n" % e for e in (
        ("SCENE", 1), ("N_OBJ", 1), ("N_VERT", vertices), ("N_TRI", triangles), ("SCREEN_W", width), ("SCREEN_H", height), ("CENTRE_Y", height // 2),
        ("LIVE", 0), ("DIRECT", int(direct)), ("RING", ring), ("DEPTH", 1), ("SMALL", 0))))
    return level, path
