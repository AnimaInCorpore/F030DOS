"""Random faces through the DSP's program (rt/falcon/faces.asm), each pixel's place in the texture beside the exact one.

    python translate/texels.py SEED [FACES]

The texture's texels are their own column, then their own row, so a pixel says which texel it has.  Tiles of a level as seen
by an eye that stands anywhere and may look up or down: walls, floors, slopes, some partly behind the eye.  Left out are those
that DOS draws without regard to depth (0xE432), and the DSP with it: slopes seen by who looks straight ahead, and from
above or below what is nowhere twice as far as at its nearest.
Wrong is a pixel that is off by more than a texel and a half and what lies within a pixel and a half.
views.py compares means of 5 x 5 pixels with DOS's picture, in which one wrong line does not show.
Target artefact: no DOS counterpart.
"""
import ctypes as C
import math
import random
import sys

import numpy as np

import dsp

W, H = 208, 128
FACE, TEXELS, POKE = 0x10000, 0x40000, 0x80000
UTAB, MULT = 0x840 + 32, 0xFFFF80                       # the first slot: rt/faces.s, .slots and .bytes
PAGE, SHADES = 0x3000, 0x2000
SCREEN = [0x1A0000, 0x100000, 0x1A0000, 0x0FC000]       # half the width and height, the middle: 14 bits of a fraction
TILE = 192 * 16                                         # 16 times the engine's: whole numbers are rough close to the eye


class Dsp(dsp.Core):
    def __init__(self):
        super().__init__()
        self.done = 0
        self.pixels = (C.c_uint16 * (320 * 129))()
        self.page = np.ctypeslib.as_array(self.pixels).reshape(-1, 320)[:H]
        C.c_int.in_dll(self.lib, "d5_seen").value = 0
        self.poke(0, SHADES, [0x100 * (k >> 8) + (k & 255) for k in range(4096)])
        self.poke(0, 0x868, SCREEN + [0, 0, 0])         # no light
        self.run(200000)

    def texture(self, f):
        """Texel f(column, row)"""
        for y in range(64):
            t = [0, 0] + [f(x, y) for x in range(64)]
            self.send([TEXELS, PAGE + 62 * 64 + (y ^ 32)] + [t[k] << 16 | t[k + 1] << 8 | t[k + 2] for k in range(0, 66, 3)])

    def face(self, m):
        self.page[:] = 0xFFFF
        self.send(m)
        self.done += 1
        for _ in range(20000):
            self.run(400)
            while (r := self.lib.d5_take(self.pixels, 22)) == 1:
                pass
            assert r == 0, self.error()
            if self.var("d5_done") >= self.done:
                return self.page[::-1, :W].astype(int)      # the engine counts lines from the bottom
        raise SystemExit("no answer: " + self.error())


def tile(r):
    """[(x, y, z, u, v)] as the engine has them, and whether the eye looks straight ahead"""
    turn, up = r.uniform(0, 2 * math.pi), r.choice((0, 0, r.uniform(-.6, .6)))
    ex, ey, ez = r.uniform(0, TILE), r.uniform(0, TILE), r.uniform(.1, .9) * TILE
    x, y = r.randrange(-3, 4) * TILE, r.randrange(-3, 4) * TILE
    z = r.randrange(-3, 4) * TILE // 4
    kind = r.random()
    if kind < .5:                                       # a wall
        a, b = r.choice((((0, 0), (1, 0)), ((0, 0), (0, 1)), ((0, 0), (1, 1)), ((1, 0), (0, 1))))
        h = r.choice((TILE // 4, TILE, TILE, 2 * TILE))
        p = [(x + a[0] * TILE, y + a[1] * TILE, z + h, 0, 0), (x + b[0] * TILE, y + b[1] * TILE, z + h, 63, 0),
             (x + b[0] * TILE, y + b[1] * TILE, z, 63, 63), (x + a[0] * TILE, y + a[1] * TILE, z, 0, 63)]
    else:                                               # floor, ceiling, a slope
        s = r.choice((0, 0, TILE // 4))
        p = [(x, y, z, 0, 0), (x + TILE, y, z, 63, 0), (x + TILE, y + TILE, z + s, 63, 63), (x, y + TILE, z + s, 0, 63)]
    o = []
    for px, py, pz, u, v in p:
        px, py, pz = px - ex, py - ey, pz - ez
        c, s = math.cos(turn), math.sin(turn)
        px, d = px * c - py * s, px * s + py * c
        c, s = math.cos(up), math.sin(up)
        o.append((round(px), round(pz * c - d * s), round(d * c + pz * s), u, v))
    return o, up == 0


def exact(p):
    """Columns and rows of the texture for every pixel, and which pixels are well inside.  None: not to be seen."""
    q = np.array(p, float)
    hx, hy, cx, cy = (x / 2 ** 14 for x in SCREEN)
    n = np.cross(q[1, :3] - q[0, :3], q[2, :3] - q[0, :3])
    far = n @ q[0, :3]
    if np.linalg.norm(n) < 1 or abs(far) < 4 * np.linalg.norm(n):
        return None
    m = np.c_[q[:, :3], np.ones(len(q))]
    cu, cv = (np.linalg.lstsq(m, q[:, k], rcond=None)[0] for k in (3, 4))
    gx, gy = np.meshgrid((np.arange(W) - cx) / hx, (np.arange(H) - cy) / hy)
    d = (n[0] * gx + n[1] * gy + n[2]) / far
    z = np.where(d > 1e-6, 1 / np.maximum(d, 1e-6), 0)
    ray = np.stack([gx, gy, np.ones_like(gx)], 2)
    ins, mid = z > TILE / 200, q[:, :3].mean(0)
    for j in range(len(q)):
        e = np.cross(q[j, :3], q[(j + 1) % len(q), :3])
        ins &= (ray @ e) * np.sign(e @ mid) > 0
    if ins.sum() < 200:
        return None
    return (cu[0] * gx + cu[1] * gy + cu[2]) * z + cu[3], (cv[0] * gx + cv[1] * gy + cv[2]) * z + cv[3], ins


def main():
    r, n = random.Random(int(sys.argv[1])), int(sys.argv[2]) if len(sys.argv) > 2 else 1000
    k, faces, pixels, wrong, lines, worst = Dsp(), [], 0, 0, 0, []
    while len(faces) < n:
        p, level = tile(r)
        near, far = min(q[2] for q in p), max(q[2] for q in p)
        if (len({q[1] for q in p}) > 1 and len({q[:1] + q[2:3] for q in p}) > 2 if level else 0 <= near and 2 * near + 2 >= far):
            continue
        e = exact(p)
        if e is not None:
            faces.append((p, level, e))
    got = []
    for f in (lambda x, y: x), (lambda x, y: y):
        k.texture(f)
        for p, level, _ in faces:
            m = [len(p) | (0x100 if level else 0), UTAB, MULT, 0x3F3F]
            for x, y, z, u, v in p:
                m += [(x & 0xFFFF) << 8 | u, (y & 0xFFFF) << 8 | v & 255, (z & 0xFFFF) << 8 | v >> 8]
            got.append(k.face([FACE | len(m)] + m))
    for i, (p, level, (u, v, ins)) in enumerate(faces):
        drawn = got[i] != 0xFFFF
        bad = np.zeros((H, W), bool)
        for g, w in (got[i], 63.5 - u), (got[n + i], 63.5 - v):       # the engine counts texels from the other end
            slack = 1.5 + 1.5 * sum(np.abs(x) for x in np.gradient(w))
            bad |= np.abs(((g & 63) + .5 - w + 32) % 64 - 32) > slack
        bad &= drawn & ins
        pixels += int((drawn & ins).sum())
        wrong += int(bad.sum())
        runs = max(int(bad.sum(0).max()), int(bad.sum(1).max()))
        lines += runs >= 8
        worst.append((runs, int(bad.sum()), i))
    print(f"seed {sys.argv[1]}: {n} faces, {pixels} pixels, {wrong} in the wrong place, {lines} faces with 8 or more in a line")
    for runs, b, i in sorted(worst, reverse=True)[:5]:
        if b:
            print("  face", i, "wrong", b, "in a line", runs, "corners", faces[i][0])
    return k, faces, got


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main()
