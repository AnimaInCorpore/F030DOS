"""The Falcon build beside the original on the reference PC, at the same place; and the reference PC beside QEMU.

    python translate/compare.py qemu                the reference PC's Poland map, unit table and files beside what QEMU gave
    python translate/compare.py pictures            the way to the Poland map, a move: each screen, about 3 min
    python translate/compare.py memory FUNC [EAX]   the PC's whole memory when the function at FUNC is first entered
                                                    (with this eax): what the two sides have that is not the same

The lockstep test (lock.py) has the layer of the Falcon replaced by the reference PC's; what that layer does wrong shows
here.  Target artefact: the same places in PANZER.EXE.
"""
import hashlib
import sys

import numpy as np

import falcon
import hatari
import image
from pcrun import PC

LOW, HIGH = 0x1E0000, 0x4C0000              # the data and what the game takes behind it


FIXTURE = image.ROOT / "tests/fixtures/dos-frame-poland_tactical"    # QEMU's picture: tools/collect-frame-fixture.py
CYCLING = {111, 112}                        # the marker's colours change with the clock
UNITS, UNITSIZE = image.DATA + 0x179B0, 22500                       # analysis/equipment-country-producers.md
UNITSHA = "49043371b1ec68974343ab343bc4b778a11894f9c1b071695e496ea425137515"
OPENED = "scenstat.bin", "game001.scn", "map01.set", "map01.stm", "axarrow1.shp", "axarrow1.shp"       # analysis/scenario-route.md


class There(Exception):
    pass


class Until(PC):
    """The reference PC that plays until it is there."""
    def run(self, n=1 << 40):
        end = self.R.count + n
        while self.R.count < end:
            if super().run(end - self.R.count) == 1:
                if self.eax is None or self.R.r[0] == self.eax:
                    raise There
                super().run(1)


def way(p, shot):
    p.wait(6000)
    for _ in range(3):
        p.press(" ", 0x39, 3000)
    p.wait(2000)
    shot("menu")
    p.tap(609, 143, 4000)
    shot("list")
    p.tap(147, 245, 2000)
    shot("chosen")
    p.tap(147, 453, 4000)
    shot("start")
    p.press(" ", 0x39, 6000)
    shot("brief")
    p.press(" ", 0x39, 7000)
    shot("map")
    p.tap(230, 300)
    shot("unit")
    p.tap(275, 275, 4000)
    shot("moved")


def qemu():
    """The reference PC is mine: does it show what the program shows on an emulator that others have made?"""
    p, at, files = PC("qemu"), {}, {}

    def shot(name):
        at[name], files[name] = (p.screen(), bytes(p.dac)), len(p.opens())
        if name == "menu":
            at["units"] = hashlib.sha256(bytes(p.mem[UNITS:UNITS + UNITSIZE])).hexdigest()
    way(p, shot)
    q = np.frombuffer(FIXTURE.with_suffix(".pixels").read_bytes(), np.uint8)
    qc = np.frombuffer(FIXTURE.with_suffix(".palette").read_bytes(), np.uint8).reshape(256, 3) >> 2
    a, c = np.frombuffer(at["map"][0], np.uint8), np.frombuffer(at["map"][1], np.uint8).reshape(256, 3)
    used = [int(k) for k in np.unique(q)]
    other = [k for k in used if (qc[k] != c[k]).any()]
    opened = [x.split("\\")[-1].lower() for x in p.opens()[files["menu"]:files["map"]]]
    print(f"picture: {int((a != q).sum())} of {len(q)} pixels differ")
    print(f"colours: {len(other)} of {len(used)} differ: {other}; of these change with the clock: {sorted(CYCLING & set(other))}")
    print(f"unit table: {'the same' if at['units'] == UNITSHA else 'differs'}; files opened: {'the same, in the same order' if opened == list(OPENED) else opened}")
    return not (a != q).any() and set(other) <= CYCLING and at["units"] == UNITSHA and opened == list(OPENED)


def pictures():
    from PIL import Image
    read = lambda f: np.array(Image.open(f).convert("RGB")).astype(int)[:480]
    s = hatari.Session("pictures", True)
    way(s, s.shot)
    s.wait(1000)
    d = s.run(130 * 60)
    pc, n = PC("pictures"), 0

    def shot(name):
        nonlocal n
        n += 1
        pc.png(str(d / f"{n:03d}-pc.png"))
        dos, game, screen = (read(d / f"{n:03d}{x}.png") for x in ("-pc", "-game", ""))
        differ = lambda a, b, t: int((np.abs(a - b).max(2) > t).sum())     # the Falcon has six bits a colour
        print(f"{name}: {differ(dos, game, 3)} pixels between DOS and what the game wrote, {differ(game, screen, 8)} between that and the screen", flush=True)
    way(pc, shot)


def memory(func, eax=None):
    hatari.build()
    sym = hatari.symbols()
    s = hatari.Session("memory", True)
    way(s, s.shot)
    out = hatari.PLACE / "memory.bin"
    out.unlink(missing_ok=True)
    top = hatari.LOADED + falcon.TOPOFF
    ini = hatari.PLACE / "memory.ini"
    ini.write_text(f"savebin {out.as_posix()} ${top - HIGH:x} ${HIGH - LOW:x}\n")
    s.run(130 * 60, debug=f"b pc = ${sym[f'f{func:05x}'] - falcon.ORG + hatari.LOADED:x}" + (f" && d0 = ${eax:x}" if eax is not None else "")
          + f" :once :trace :quiet :file {ini.as_posix()}\n")
    ini.unlink()
    if not out.exists():
        raise SystemExit("the Falcon does not get there")
    a = np.frombuffer(out.read_bytes(), np.uint8)[::-1]
    out.unlink()
    pc = Until("memory")
    pc.brk[func], pc.eax = 1, eax
    try:
        way(pc, lambda name: None)
        raise SystemExit("the PC does not get there")
    except There:
        pass
    seen = []
    b = np.frombuffer(bytes(pc.mem[LOW:HIGH]), np.uint8)
    d = np.flatnonzero(a != b)
    print(len(d), "bytes differ")
    for k in d:
        if seen and k - seen[-1][1] <= 8:
            seen[-1][1] = int(k)
        else:
            seen.append([int(k), int(k)])
    for x, y in seen:
        print(f"{x + LOW:x} to {y + LOW:x} (data {x + LOW - image.DATA:x}): Falcon {a[x:min(y + 1, x + 16)].tobytes().hex()}, PC {b[x:min(y + 1, x + 16)].tobytes().hex()}")


if __name__ == "__main__":
    if sys.argv[1:2] == ["memory"]:
        memory(*(int(x, 16) for x in sys.argv[2:4]))
    elif sys.argv[1:] == ["pictures"]:
        pictures()
    elif sys.argv[1:] == ["qemu"]:
        sys.exit(not qemu())
    else:
        print(__doc__)
