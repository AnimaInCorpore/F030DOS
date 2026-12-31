#!/usr/bin/env python3
"""SHIP records, the 3D models (analysis/renderer.md, "SHIP").

    python work/ship.py audit            every record of the tree against the layout
    python work/ship.py count            vertices, edges and faces of the models
    python work/ship.py cover            what a picture of a model consists of: faces that
                                         look here, visible pixels and runs of a face

The layout is read from the renderer in Z_TIE__.EXE; the audit is what the
files themselves say to it.  Offsets are from the start of the payload.
"""
import collections
import math
import statistics
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import lfd                                                          # noqa: E402

TREE = Path(__file__).resolve().parent.parent / "game/SWTieCD/TIECD"
LAST = 0x7FFFFFFF


def s16(d, o):
    return struct.unpack_from("<h", d, o)[0]


def u16(d, o):
    return struct.unpack_from("<H", d, o)[0]


def s32(d, o):
    return struct.unpack_from("<i", d, o)[0]


def tree(d, o):
    """0x1B414: the components of a tree, 16 bytes a node; child A = 0 is a leaf."""
    a, b = u16(d, o + 12), u16(d, o + 14)
    return [b] if a == 0 else tree(d, o + a) + tree(d, o + b)


def mesh(d, o):
    """0x1C6D0 ff.; every index has to be in range and every byte in its place."""
    kind, _, nv, ne, nf = d[o:o + 5]
    assert kind in (0x81, 0x83), f"mesh type {kind:#x}"
    faces = o + 5 + nf + 12 + 12 * nv                   # colours, box, vertices, normals
    at = faces + 8 * nf
    out = collections.Counter(vertices=nv, edges=ne, faces=nf)
    for i in range(nf):
        head = faces + 8 * i
        assert head + s16(d, head + 6) == at, "face data is not contiguous"
        n = d[at] & 0x3F
        if n == 2:                                      # a line: v, v, edge
            vs, es = d[at + 3:at + 5], d[at + 5:at + 6]
            out["lines"] += 1
        else:                                           # n times v, edge; the first v again, a byte, the second again
            vs, es = d[at + 1:at + 4 + 2 * n:2], d[at + 2:at + 1 + 2 * n:2]
            assert vs[-2:] == vs[:2], "a face is not closed"
        assert max(vs) < nv and max(es) < ne, "an index is out of range"
        out["gouraud"] += d[at] >> 6 & 1
        out["two-sided"] += d[at] >> 7
        at += 2 * n + 4
    if kind & 2:
        assert sorted(d[at:at + 3 * nf:3]) == list(range(nf)), "the face BSP is not a permutation"
        out["bsp"] = 1
    return out


def ship(d):
    """(components, [(distance, tree's components)]); a component is a list of
    (distance, mesh), the finest first."""
    count, levels = d[0x20], d[0x21]
    first, parts = 0x24 + 6 * levels, []
    for c in range(count):
        at = first + 64 * c
        at += u16(d, at + 0x2C)
        meshes = []
        while not meshes or meshes[-1][0] != LAST:
            meshes.append((s32(d, at), mesh(d, at + u16(d, at + 4))))
            at += 6
        parts.append(meshes)
    trees = [(s32(d, 0x26 + 6 * i), tree(d, 0x24 + 6 * i + u16(d, 0x24 + 6 * i) + 2)) for i in range(levels)]
    assert sorted(trees[-1][1]) == list(range(count)), "the finest tree has not every component once"
    return parts, trees


def geometry(d, o):
    """The vertices of a mesh and its faces as (normal, vertices); lines are left out."""
    nv, nf = d[o + 2], d[o + 4]
    at, points = o + 5 + nf + 12, []
    for i in range(nv):
        v = [s16(d, at + 6 * i + 2 * k) for k in range(3)]
        for k in range(3):                              # 0x59E46: $7Fxx, the one xx / 2 before has the same
            if v[k] >> 8 == 0x7F:
                v[k] = points[i - (v[k] & 0xFF) // 2][k]
        points.append(v)
    faces, out = at + 12 * nv, []
    for i in range(nf):
        head = faces + 8 * i
        f = head + s16(d, head + 6)
        n = d[f] & 0x3F
        if n > 2:
            out.append(([s16(d, head + 2 * k) for k in range(3)], d[f] >> 7, list(d[f + 3:f + 3 + 2 * n:2])))
    return points, out


def cover(d, length, turn, tip):
    """The model seen from so far that its box is `length` pixels long, in a 320x189
    view with a focal length of 256.  A depth buffer decides, as a check of nothing
    but the amount of work.  Returns (vertices, faces, faces that look here, pixels
    drawn without a depth buffer, visible pixels, visible runs)."""
    m = []
    count, levels = d[0x20], d[0x21]
    for c in range(count):
        at = 0x24 + 6 * levels + 64 * c
        at += u16(d, at + 0x2C)
        m.append(geometry(d, at + u16(d, at + 4)))
    xyz = [p for points, _ in m for p in points]
    mid = [(min(p[k] for p in xyz) + max(p[k] for p in xyz)) / 2 for k in range(3)]
    size = max(max(p[k] for p in xyz) - min(p[k] for p in xyz) for k in range(3))
    far = 256 * size / length
    ct, st, cp, sp = math.cos(turn), math.sin(turn), math.cos(tip), math.sin(tip)

    def seen(p):
        x, y, z = (p[k] - mid[k] for k in range(3))
        x, y = x * ct - y * st, x * st + y * ct
        y, z = y * cp - z * sp, y * sp + z * cp
        return x, z, y + far

    owner, depth = {}, {}
    vertices, faces, front, drawn = 0, 0, 0, 0
    for points, polygons in m:
        view = [seen(p) for p in points]
        vertices += len(view)
        for normal, both, vs in polygons:
            faces += 1
            q = [(160 + 256 * view[v][0] / view[v][2], 94.5 - 256 * view[v][1] / view[v][2], 1 / view[v][2])
                 for v in vs if view[v][2] > 1]
            if len(q) < 3:
                continue
            area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(q, q[1:] + q[:1]))
            a, b, c = view[vs[0]], view[vs[1]], view[vs[2]]
            n = [seen([mid[k] + normal[k] for k in range(3)])[k] - (far if k == 2 else 0) for k in range(3)]
            if n[0] * a[0] + n[1] * a[1] + n[2] * a[2] >= 0 and not both or not area:
                continue
            front += 1
            for y in range(max(0, math.ceil(min(p[1] for p in q))), min(189, math.ceil(max(p[1] for p in q)))):
                cut = []
                for a, b in zip(q, q[1:] + q[:1]):
                    if (a[1] <= y) != (b[1] <= y):
                        t = (y - a[1]) / (b[1] - a[1])
                        cut.append((a[0] + t * (b[0] - a[0]), a[2] + t * (b[2] - a[2])))
                cut.sort()
                for (l, lz), (r, rz) in zip(cut[::2], cut[1::2]):
                    for x in range(max(0, math.ceil(l)), min(320, math.ceil(r))):
                        near = lz + (rz - lz) * (x - l) / (r - l)
                        drawn += 1
                        if near > depth.get((y, x), 0):
                            depth[y, x] = near
                            owner[y, x] = faces
    runs = sum(owner.get((y, x - 1)) != f for (y, x), f in owner.items())
    return vertices, faces, front, drawn, len(owner), runs


def ships(folder):
    for f in sorted((TREE / folder).glob("SPECIES*.LFD")):
        for r in lfd.load(f)[0]:
            if r.type == "SHIP":
                yield r.name, r.data


def main():
    if sys.argv[1:] == ["audit"]:
        total, bad = collections.Counter(), 0
        for folder in ("RES320", "RES640", "RESOURCE"):
            for name, d in ships(folder):
                total["records"] += 1
                try:
                    parts, _ = ship(d)
                except (AssertionError, IndexError, struct.error, RecursionError) as e:
                    bad += 1
                    print(f"{folder}/{name}: {e}")
                    continue
                for p in parts:
                    total["components"] += 1
                    for _, m in p:
                        total += m
                        total["meshes"] += 1
        print(", ".join(f"{total[k]:,} {k}" for k in ("records", "components", "meshes", "faces", "lines", "gouraud")))
        print(f"{bad} records do not fit" if bad else "every record fits")
        sys.exit(bad != 0)
    if sys.argv[1:] == ["count"]:
        rows = {}
        for name, d in ships("RES320"):
            parts, _ = ship(d)
            fine = sum((p[0][1] for p in parts), collections.Counter())
            rows[name] = len(parts), fine["vertices"], fine["edges"], fine["faces"]
        print("the finest level of every component\nmodel     components vertices edges faces")
        for name, r in sorted(rows.items(), key=lambda x: x[1][3]):
            print(f"{name:9} {r[0]:10} {r[1]:8} {r[2]:5} {r[3]:5}")
        print("median    " + " ".join(str(statistics.median(r[i] for r in rows.values())) for i in range(4)))
        return
    if sys.argv[1:] == ["cover"]:
        print("mean of twelve directions, finest level, box so many pixels long")
        print("model     length vertices faces front  drawn visible  runs")
        for name, d in ships("RES320"):
            if name not in ("TIEFTR", "XWING", "SHUTTLE", "CORV", "ISD"):
                continue
            for length in (30, 80, 160, 300):
                r = [cover(d, length, a * math.pi / 3 + .3, t) for a in range(6) for t in (-.4, .5)]
                r = [round(sum(x) / len(r)) for x in zip(*r)]
                print(f"{name:9} {length:6} {r[0]:8} {r[1]:5} {r[2]:5} {r[3]:6} {r[4]:7} {r[5]:5}")
        return
    sys.exit(__doc__)


if __name__ == "__main__":
    main()
