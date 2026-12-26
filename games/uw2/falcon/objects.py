"""What stands and lies in a level of Underworld II: items, creatures, doors, furniture, from the local game files.
How the program draws them is in analysis/data-formats.md, "Objects in the 3D view"; the addresses below are file
offsets in UW2.EXE.  Target artefact: no DOS counterpart; writes nothing.
Lengths are in tiles; x goes east, y north, z up; angles count from north, clockwise."""
import math, struct, sys
from pathlib import Path
import numpy as np

WORK = Path(__file__).resolve().parent.parent / "work"
sys.path.insert(0, str(WORK))
from ark import Ark  # noqa: E402
from gr8_decode import decode_type8, records  # noqa: E402

MODEL_TABLE, MODEL_BASE = 0x550E0, 0x5517A                      # 32 offsets, and what they count from
MODEL_COLOURS, MODEL_OF = 0x6947A, 0x6951A                      # five bytes a model; model of object 0x150 and up
ANGLES, BRIDGE_COLOURS = 0x6955A, 0x6957A
VARIABLES = 0x2680                                              # a model's colours: words from here on
CREATURE_PIXEL, ITEM_PIXEL = (3 / 256, 3 / 256), (4 / 256, 5 / 256)
DOOR_STATES = 5                                                 # closed, three between, open
PORTCULLIS, SECRET = 6, 7


def find(name):
    return next(p for p in sorted((WORK / "extracted").rglob(name)))


class Files:
    def __init__(self):
        read = lambda n: find(n).read_bytes()
        self.exe, self.common, self.pals = read("UW2.EXE"), read("COMOBJ.DAT"), read("ALLPALS.DAT")
        self.slots, self.pages = read("AS.AN"), read("PG.MP")
        self.frames = np.frombuffer(read("CR.AN"), np.uint8).reshape(32, 8, 8, 8)
        self.angles = self.exe[ANGLES:ANGLES + 32]
        self.gr = {}

    def picture(self, name, k):
        """Number k of a .GR file, as palette indices; 0 is see-through"""
        if name not in self.gr:
            b = find(name).read_bytes(); self.gr[name] = b, records(b)
        b, place = self.gr[name]; s, e = place[k]
        if e <= s or e > len(b): return None
        kind, w, h = b[s:s + 3]; colours = self.pals[b[s + 3] * 16:b[s + 3] * 16 + 16]
        if kind == 4: d = b[s + 5:s + 5 + w * h]
        elif kind == 8: d = decode_type8(b[s:e], colours)
        elif kind == 10: d = bytes(colours[v] for c in b[s + 6:e] for v in (c >> 4, c & 15))
        else: return None
        return np.frombuffer(bytes(d[:w * h]).ljust(w * h, b"\0"), np.uint8).reshape(h, w)

    def shape_class(self, i):
        """How the program draws object i: 0 a picture, 1 a creature, 2 a model, 3 a texture on a flat model"""
        return self.common[2 + 11 * i + 9] & 3

    def creature(self, slot, aux):
        """All frames of a creature: (width, height, hot x, hot y, pixels)"""
        out, last = [], -1
        for page in range(8):
            end = self.pages[slot * 8 + page]
            if end == 255: break
            b = find("CR%02o.%02o" % (slot, page)).read_bytes(); colours = b[aux * 32:aux * 32 + 32]
            for k in range(end - last):
                at = struct.unpack_from("<H", b, 128 + 2 * (last + 1 + k))[0]
                w, h, hx, hy, kind = b[at:at + 5]; n = struct.unpack_from("<H", b, at + 5)[0]
                bits = {6: 5, 8: 4}[kind]; data = b[at + 7:at + 7 + (n * bits + 7) // 8 + 1]
                whole = int.from_bytes(data, "big"); size = len(data) * 8
                words = [whole >> (size - bits * (i + 1)) & ((1 << bits) - 1) for i in range(n)]
                d = bytes(colours[v] for v in unpack(words, w * h))
                out.append((w, h, hx, hy, np.frombuffer(d.ljust(w * h, b"\0"), np.uint8).reshape(h, w)))
            last = end
        return out


def unpack(words, size):
    """The run lengths of the .GR types 6 and 8 (work/gr8_decode.py), for a stream that may end with its last run"""
    out, at = [], 0

    def get():
        nonlocal at
        at += 1
        return words[at - 1]

    def wide():
        v = get()
        if v: return v << 4 | get()
        v = 0
        for _ in range(4): v = v << 4 | get()
        return v

    def count():
        return get() or wide()

    def run(control):
        n = wide() if control == 0 else control if control > 2 else 0
        if n: out.extend([get()] * n)

    try:
        while at < len(words):
            control = get()
            if control == 2:
                for _ in range(count()): run(get())
            else: run(control)
            for _ in range(count()): out.append(get())
    except IndexError: pass
    return out[:size]


class Model:
    """Faces of a model in the order the program paints them, as a tree: ("face", corners, U and V or None, normal,
    colour), ("sort", normal, point, one side, other side).  colour: number and darkness per corner, or None: textured"""
    def __init__(self, exe, number):
        self.b, self.v, self.dark = exe, {}, {}
        self.flat, self.round = (0, 0), 0
        at = MODEL_BASE + struct.unpack_from("<H", exe, MODEL_TABLE + 2 * number)[0]
        self.tree = self.node(at + 10)

    def node(self, p):
        b, out, plane, smooth = self.b, [], (0, 0, 0), False

        def u():
            nonlocal p
            p += 2
            return struct.unpack_from("<H", b, p - 2)[0]

        def fx():
            v = u()
            return (v - 65536 if v > 32767 else v) / 256

        point = lambda: u() // 8
        while True:
            c = u()
            if c == 0: return out
            elif c == 0x78: p += 10                             # its middle, for sorting
            elif c == 0x7A: v = [fx(), fx(), fx()]; self.v[point()] = v
            elif c == 0x82:
                n = u(); k = point()
                for i in range(n): self.v[k + i] = [fx(), fx(), fx()]
            elif c in (0x86, 0x88, 0x8A):
                r = point(); d = fx(); v = list(self.v[r]); v[{0x86: 0, 0x88: 2, 0x8A: 1}[c]] += d; self.v[point()] = v
            elif c == 0x8C: v = list(self.v[point()]); u(); v[2] = None; self.v[point()] = v    # at the ceiling
            elif c in (0x90, 0x92, 0x94):
                d = fx(), fx(); v = list(self.v[point()])
                for k, i in enumerate({0x90: (0, 2), 0x92: (0, 1), 0x94: (1, 2)}[c]): v[i] += d[k]
                self.v[point()] = v
            elif c in (0x58, 0x5E, 0x60, 0x62, 0x64, 0x66, 0x68):
                u(); plane = [0, 0, 0]                          # bytes to pass over if it faces away
                for k in {0x58: (0, 2, 1), 0x5E: (2, 1), 0x60: (0, 1), 0x62: (0, 2), 0x64: (0,), 0x66: (2,), 0x68: (1,)}[c]: plane[k] = fx(); u()
            elif c == 0x7E:
                f = [point() for _ in range(u())]
                colour = (self.round, [self.dark.get(k, 0) for k in f]) if smooth else (self.flat[0], [self.flat[1]] * len(f))
                out.append(("face", f, None, plane, colour)); smooth = False
            elif c in (0xA8, 0xB4, 0xCE):
                if c == 0xA8: u()
                f = [(point(), u() / 65535, u() / 65535) for _ in range(u())]
                out.append(("face", [k[0] for k in f], [k[1:] for k in f], plane, None))
            elif c in (0xA0, 0xD2):
                if c == 0xA0: u()
                f = list(b[p:p + 4]); p += 4
                out.append(("face", f, [(0, 0), (1, 0), (1, 1), (0, 1)], plane, None))
            elif c in (6, 0xC, 0xE, 0x10):
                normal, spot = [0, 0, 0], [0, 0, 0]
                for k in {6: (0, 2, 1), 0xC: (0, 1), 0xE: (0, 2), 0x10: (0, 2)}[c]: normal[k] = fx(); spot[k] = fx()
                one = u() + p; other = u() + p
                out.append(("sort", normal, spot, self.node(one), self.node(other)))
            elif c == 0xBC: self.flat = (u() - VARIABLES) // 2, u()
            elif c == 0xD4:
                n = u(); self.round = (u() - VARIABLES) // 2
                for _ in range(n): k = point(); self.dark[k] = b[p]; p += 1
                p += n & 1
            elif c == 0xD6: smooth = True
            elif c == 0x14: p += 6                              # if a variable is so large
            elif c == 0xBE: p += 4
            elif c in (0xB2, 0x2E, 0x12): p += 2
            elif c in (0x40, 0x44): pass
            else: raise ValueError("model opcode %x at %x" % (c, p - 2))


def convex(p, normal):
    """The corners' numbers of convex pieces that make up a flat polygon: ears cut off, then put together again"""
    turn = lambda a, b, c: np.cross(p[b] - p[a], p[c] - p[b]) @ normal
    good = lambda f: all(turn(f[k - 2], f[k - 1], f[k]) > -1e-9 for k in range(len(f)))
    left, out = list(range(len(p))), []
    if good(left): return [left]
    while len(left) > 3:
        for k in range(len(left)):
            a, b, c = left[k - 2], left[k - 1], left[k]
            if turn(a, b, c) <= 1e-9: continue
            if not any(turn(a, b, q) >= -1e-9 and turn(b, c, q) >= -1e-9 and np.cross(p[a] - p[c], p[q] - p[a]) @ normal >= -1e-9 for q in left if q not in (a, b, c)): break
        else: break
        out.append([a, b, c]); left.pop(k - 1)
    out.append(left)
    merged = True
    while merged:
        merged = False
        for i, j in ((i, j) for i in range(len(out)) for j in range(i)):
            for a, b in zip(out[i], out[i][1:] + out[i][:1]):
                if a in out[j] and b in out[j] and out[j][out[j].index(b) - len(out[j]) + 1] == a:
                    f = out[i][out[i].index(b):] + out[i][:out[i].index(b)]; g = out[j][out[j].index(a):] + out[j][:out[j].index(a)]
                    if good(f + g[1:-1]): out[j] = f + g[1:-1]; out.pop(i); merged = True; break
            if merged: break
    return out


class Things:
    """What a level holds.  kind: item, creature, model, door; every thing has a box: low and high corner."""
    def __init__(self, number, level):
        self.files, self.level, self.models, self.creatures = Files(), level, {}, {}
        ark = Ark(find("LEV.ARK")); self.raw = ark.record(number)[0]
        self.door_pictures = ark.record(number + 80)[0][128:134]
        self.list, self.doors, self.bridges = [], 0, {}
        first = np.frombuffer(self.raw[:16384], "<u2").reshape(64, 64, 2)[..., 1] >> 6
        for y in range(64):
            for x in range(64):
                k, seen = int(first[y, x]), set()
                while k and k not in seen:
                    seen.add(k)
                    o = self.raw[0x4000 + 27 * k:][:27] if k < 256 else self.raw[0x5B00 + 8 * (k - 256):][:8]
                    a, b, c, d = struct.unpack_from("<4H", o)
                    if not a & 0x4000 and level.kind[y, x]: self.add(x, y, o, a, b, d)
                    k = c >> 6

    def add(self, x, y, o, a, b, d):
        i, flags, turn, owner = a & 0x1FF, a >> 9 & 15, b >> 7 & 7, d & 63
        at = np.array([x + ((b >> 13) + .5) / 8, y + ((b >> 10 & 7) + .5) / 8, (b & 127) / 32])
        t = dict(id=i, home=(x, y), at=at, turn=turn)
        how = self.files.shape_class(i)
        if how == 1 and len(o) == 27: self.creature(t, o)
        elif how == 0 and not 0x180 <= i < 0x1C0: self.item(t, i, owner)
        elif how == 2 and 0x140 <= i < 0x150: self.door(t, i, flags, a >> 13 & 1)
        elif how == 2 and 0x150 <= i < 0x170:
            number = struct.unpack_from("<h", self.files.exe, MODEL_OF + 2 * (i - 0x150))[0]
            if number >= 0: self.model(t, number & 255, flags, owner)
        elif how == 3: self.model(t, 0x14, 0, 0, ("flat", i & 15)) if i & 0x30 == 0x30 else self.model(t, 0x16, 0, 0, ("tile", owner))

    # ---- Pictures that always face the eye
    def item(self, t, i, owner):
        if i >= 0x1C0 and owner: t["pictures"] = [("ANIMO.GR", owner)]
        else: t["pictures"] = [("OBJECTS.GR", 0xE0 if i & 0x1E0 == 0xE0 and i & 0x18 else i)]    # all runes look the same
        p = self.files.picture(*t["pictures"][0])
        if p is None or not p.any(): return
        w, h = p.shape[1] * ITEM_PIXEL[0], p.shape[0] * ITEM_PIXEL[1]
        t.update(kind="item", box=(t["at"] - (w / 2, w / 2, 0), t["at"] + (w / 2, w / 2, h)))
        self.list.append(t)

    def creature(self, t, o):
        slot, aux = self.files.slots[2 * (t["id"] - 64)], self.files.slots[2 * (t["id"] - 64) + 1]
        if slot == 255: return
        if (slot, aux) not in self.creatures: self.creatures[slot, aux] = self.files.creature(slot, aux)
        frames, act = self.creatures[slot, aux], min(o[0x15] & 63, 7)
        views = [[int(k) for k in v[:v[7]] if k < len(frames)] for v in self.files.frames[slot, act]]
        if not all(views): return
        most = [frames[k] for v in views for k in v]; s = CREATURE_PIXEL[0]
        w, up, down = max(max(f[2], f[0] - f[2]) for f in most) * s, max(f[3] for f in most) * s, max(f[1] - f[3] for f in most) * s
        t.update(kind="creature", slot=(slot, aux), views=views, first=struct.unpack_from("<H", o, 0xB)[0] >> 12,
                 box=(t["at"] - (w, w, max(down, 0)), t["at"] + (w, w, up)))
        self.list.append(t)

    # ---- Models
    def turned(self, t, v):
        a = t["turn"] * math.pi / 4; c, s = round(math.cos(a), 12), round(math.sin(a), 12)
        return np.array([v[0] * c + v[1] * s, -v[0] * s + v[1] * c, v[2]])

    def spot(self, t, v):
        """A model's corner in the level"""
        p = t["at"] + self.turned(t, (v[0], v[1], v[2] or 0))
        if v[2] is None: p[2] = 4
        return p

    def face(self, t, corners, uv, normal, texture, colours, size=None):
        """One face for the list: corners against the clock as seen from its front.  texture: (name, number), or a
        ramp of one colour that gets darker: V is the darkness then"""
        p = np.array(corners, float); n = self.turned(t, normal); n /= np.linalg.norm(n) or 1
        across = sum(np.cross(p[k] - p[0], p[k + 1] - p[0]) for k in range(1, len(p) - 1))
        if across @ n < 0: p, uv = p[::-1], uv[::-1]
        return ("face", p, np.array(uv, float), n, texture)

    def texture_size(self, texture):
        return (64, 64) if texture[0] == "tile" else self.texture(texture).shape[::-1]

    def texture(self, name):
        kind, k = name
        if kind == "ramp": return np.arange(16, dtype=np.uint8)[:, None] * 0 + k
        if kind == "door": return self.files.picture("DOORS.GR", k)
        return self.files.picture({"thing": "TMOBJ.GR", "flat": "TMFLAT.GR"}[kind], k)

    def model(self, t, number, flags, owner, texture=None):
        e = self.files.exe; how, *rest = e[MODEL_COLOURS + 5 * number:][:5]
        colours = {k: rest[k] for k in range(4)}
        if number == 2:                                         # a bridge: of wood, stone, or one of the level's floors
            if flags < rest[3]: colours[0] = struct.unpack_from("<H", e, BRIDGE_COLOURS + 2 * flags)[0]
            else: texture = "tile", flags - rest[3]; colours[0] = self.level.average(flags - rest[3])
        if number == 29: colours[2], colours[3] = owner * 4 + 5 & 255, owner * 4
        if how & 16 and not texture and rest[3]: texture = "thing", rest[2] + flags % rest[3]
        if number not in self.models: self.models[number] = Model(e, number)
        m = self.models[number]

        def build(tree):
            out = []
            for f in tree:
                if f[0] == "sort":
                    one, other = build(f[3]), build(f[4])
                    if one and other:
                        n = self.turned(t, f[1]); n /= np.linalg.norm(n)
                        o = self.spot(t, f[2]); middle = np.mean([p for g in flatten(one) for p in g[1]], 0)
                        if (middle - o) @ n < 0: one, other = other, one
                        out.append(("sort", n, o, one, other))  # one: on the normal's side
                    else: out += one + other
                    continue
                _, corners, uv, normal, colour = f
                p = [self.spot(t, m.v[k]) for k in corners]
                if colour:
                    f = self.face(t, p, [(0, s) for s in colour[1]], normal, ("ramp", colours.get(colour[0], 0)), None)
                    n = sum(np.cross(f[1][k - 1], f[1][k]) for k in range(len(p)))
                    out += [(f[0], f[1][k], f[2][k], *f[3:]) for k in convex(f[1], n / (np.linalg.norm(n) or 1))]
                elif not texture: continue
                elif number == 10: out += self.stack(t, p, normal, texture)
                else: out.append(self.face(t, p, [(u * self.texture_size(texture)[0], v * self.texture_size(texture)[1]) for u, v in uv], normal, texture, None))
            return out

        tree = build(m.tree); points = np.concatenate([f[1] for f in flatten(tree)])
        t.update(kind="model", number=number, trees=[tree], box=(points.min(0), points.max(0)))
        if number == 2: self.bridges[t["home"]] = max(points[:, 2].max(), self.bridges.get(t["home"], 0))
        self.list.append(t)

    def stack(self, t, p, normal, texture):
        """A pillar's side from its foot to the ceiling: its texture once a tile.  p: left and right above, then below"""
        out, top = [], p[0][2]
        w, h = self.texture_size(texture)
        while top > p[3][2] + 1e-6:
            low = max(p[3][2], top - 1)
            q = [np.array([*c[:2], z]) for c, z in zip(p, (top, top, low, low))]
            out.append(self.face(t, q, [(0, 0), (w, 0), (w, (top - low) * h), (0, (top - low) * h)], normal, texture, None)); top = low
        return out

    def door(self, t, i, flags, side):
        kind, open_now = i & 7, i & 8 or flags & 7
        if kind != PORTCULLIS and open_now: t["at"] = t["at"] - (0, 0, 24 / 32)     # an open one is kept that much higher
        x, y = t["home"]; wall = "tile", int(self.level.wall_tex[y, x])
        front, back, z = (0, -1, 0), (0, 1, 0), t["at"][2]
        left, right, end_l, end_r, high, thick = -48 / 256, 80 / 256, -112 / 256, 144 / 256, 208 / 256, 8 / 256
        frame = []

        def flat(x0, x1, z0, z1, u0, u1, v0, v1, texture, y0=None):
            """An upright piece of the door's plane, seen from both sides"""
            for normal, y in ((front, 0), (back, thick)):
                p = [self.spot(t, (a, y if y0 is None else y0, b)) for a, b in ((x0, z1), (x1, z1), (x1, z0), (x0, z0))]
                yield self.face(t, p, [(u0, v0), (u1, v0), (u1, v1), (u0, v1)], normal, texture, None)

        for x0, x1, u0, u1 in ((end_l, left, 0, 16), (right, end_r, 48, 64)): frame += flat(x0, x1, 0, high, u0, u1, 12, 64, wall)
        low = high                                              # above it the texture goes on, as the walls' does
        while z + low < 4 - 1e-6:
            top = min(4 - z, math.floor(low + 1e-6) + 1)
            frame += flat(end_l, end_r, low, top, 0, 64, (math.floor(low + 1e-6) + 1 - top) * 64, (math.floor(low + 1e-6) + 1 - low) * 64, wall); low = top
        trees = []
        for state in range(DOOR_STATES):
            leaf, inside = [], []
            if state:
                c = "ramp", self.level.average(wall[1])
                for a, n in ((left, 1), (right, -1)):
                    inside.append(self.face(t, [self.spot(t, v) for v in ((a, 0, 0), (a, 0, high), (a, thick, high), (a, thick, 0))], [(0, 1)] * 4, (n, 0, 0), c, None))
                inside.append(self.face(t, [self.spot(t, v) for v in ((left, 0, high), (right, 0, high), (right, thick, high), (left, thick, high))], [(0, 2)] * 4, (0, 0, -1), c, None))
            if kind == PORTCULLIS:
                iron, up, r = ("ramp", 0xCA), state * 48 / 256, 4 / 256
                bars = [(left + (k + 1) * 38 / 256 - 11 / 256 - r, left + (k + 1) * 38 / 256 - 11 / 256 + r, up, high) for k in range(3)]
                bars += [(left, right, up + k * 42 / 256 - r, up + k * 42 / 256 + r) for k in range(1, 5) if up + k * 42 / 256 < high]
                for n, (x0, x1, z0, z1) in enumerate(bars):
                    for f in flat(x0, x1, z0, z1, 0, 0, 3 + 2 * (n > 2), 3 + 2 * (n > 2), iron, thick / 2): leaf.append(f)
            else:
                texture = wall if kind == SECRET else ("door", self.door_pictures[kind])
                angle = (2 * side - 1) * state * math.pi / 8; c, s = math.cos(angle), math.sin(angle)
                spots = [self.spot(t, (left + d * c, thick / 2 - d * s, h)) for d, h in ((0, high), (.5, high), (.5, 0), (0, 0))]
                for normal, sign in (((-s, -c, 0), 1), ((s, c, 0), -1)):
                    uv = [(16, 12), (48, 12), (48, 64), (16, 64)] if kind == SECRET else [(0, 12), (32, 12), (32, 64), (0, 64)]
                    leaf.append(self.face(t, spots, uv, normal, texture, None))
            behind = state and kind != PORTCULLIS and -math.sin((2 * side - 1) * state * math.pi / 8) > 0
            trees.append([("sort", self.turned(t, back), self.spot(t, (0, thick / 2, 0)), leaf if behind else [], [] if behind else leaf)] + frame + inside
                         if state else leaf + frame)
        points = np.concatenate([f[1] for f in frame])
        t.update(kind="door", number=self.doors, state=4 if open_now else 0, trees=trees, box=(points.min(0), points.max(0)), type=kind)
        self.doors += 1; self.list.append(t)


def flatten(tree):
    """All faces of a tree"""
    for f in tree:
        if f[0] == "sort": yield from flatten(f[3]); yield from flatten(f[4])
        else: yield f


def nearest_first(tree, eye):
    """Its faces as seen from eye, the nearest first: the opposite of the order the program paints them in"""
    for f in reversed(tree):
        if f[0] == "sort":
            near, far = (f[3], f[4]) if (eye - f[2]) @ f[1] > 0 else (f[4], f[3])
            yield from nearest_first(near, eye); yield from nearest_first(far, eye)
        else: yield f
