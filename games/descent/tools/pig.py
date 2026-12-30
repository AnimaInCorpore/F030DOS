"""Read Descent 1 PIG: bitmap and sound totals, polygon model sizes."""
import struct
import sys

d = open(sys.argv[1], "rb").read()
start = struct.unpack_from("<i", d, 0)[0]
nb, ns = struct.unpack_from("<ii", d, start)
print(f"data tables end at {start}, bitmaps {nb}, sounds {ns}")
hdr = start + 8
bm_hdrs = []
for i in range(nb):
    name, dflags, w, h, flags, avg, off = struct.unpack_from("<8sBBBBBi", d, hdr + 17 * i)
    bm_hdrs.append((name.split(b"\0")[0].decode("latin1"), dflags, w + (256 if dflags & 128 else 0), h, flags, off))
snd_at = hdr + 17 * nb
snds = [struct.unpack_from("<8siii", d, snd_at + 20 * i) for i in range(ns)]
data_at = snd_at + 20 * ns
tex64 = [b for b in bm_hdrs if b[2] == 64 and b[3] == 64]
print(f"64x64 bitmaps {len(tex64)}; all bitmaps unpacked {sum(b[2] * b[3] for b in bm_hdrs) / 1048576:.2f} MB; "
      f"sound samples {sum(s[1] for s in snds) / 1048576:.2f} MB")

# Polygon models: find every model program by walking its opcodes.
s16 = lambda p: struct.unpack_from("<h", d, p)[0]


class Bad(Exception):
    pass


def walk(p, st, depth=0):
    if depth > 24:
        raise Bad
    while True:
        if p < 0 or p + 4 > start:
            raise Bad
        op, n = s16(p), s16(p + 2)
        st["end"] = max(st["end"], p + 2)
        if op == 0:
            return
        if op in (1, 7):
            if not 0 < n < 2000:
                raise Bad
            st["pts"] += n
            p += n * 12 + (4 if op == 1 else 8)
        elif op in (2, 3):
            if not 3 <= n <= 25:
                raise Bad
            st["tmap" if op == 3 else "flat"] += 1
            st["tris"] += n - 2
            p += 30 + ((n & ~1) + 1) * 2 + (n * 12 if op == 3 else 0)
        elif op == 4:
            a, b = s16(p + 28), s16(p + 30)
            if a <= 0 or b <= 0:
                raise Bad
            walk(p + a, st, depth + 1)
            walk(p + b, st, depth + 1)
            p += 32
        elif op == 5:
            st["rods"] += 1
            p += 36
        elif op == 6:
            a = s16(p + 16)
            if a <= 0:
                raise Bad
            walk(p + a, st, depth + 1)
            p += 20
        elif op == 8:
            p += 4
        else:
            raise Bad


models, p = [], 4
while p < start - 8:
    if s16(p) == 7 and 0 < s16(p + 2) < 2000 and s16(p + 4) == 0:
        st = {"pts": 0, "tmap": 0, "flat": 0, "tris": 0, "rods": 0, "end": 0}
        try:
            walk(p, st)
        except (Bad, struct.error, RecursionError):
            p += 1
            continue
        models.append(st)
        p = st["end"]
    else:
        p += 1
big = [m for m in models if m["tmap"] + m["flat"] >= 30]
print(f"model programs found {len(models)}, with 30+ polygons {len(big)}")
for key in ("pts", "tmap", "flat", "tris"):
    xs = sorted(m[key] for m in big)
    print(f"  {key:<5} median {xs[len(xs) // 2]:>4}  p90 {xs[int(.9 * len(xs))]:>4}  max {xs[-1]:>4}")
