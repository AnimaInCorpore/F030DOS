"""UW2.EXE as it is laid out in memory: segments, overlays, relocations.

The addresses used by the whole translator are file offsets, as in every record of
this port.  A code unit is one segment of the program (CS is constant inside it):
resident ones come from the FBOV `exeinfo` table, overlaid ones from their resident
header (analysis/ghidra.md 15, 19 and 20).  Target artefact: no DOS counterpart.
"""
import struct
from dataclasses import dataclass, field
from pathlib import Path

from patches import apply, driver

ROOT = Path(__file__).resolve().parents[1]
EXE = ROOT / "work/extracted/D3/UW2.EXE"
IMAGE = 0x2E00          # file offset of the load image
EXEINFO = 0x66B40       # 174 entries of seg, maxoff, flags, minoff
NSEG = 174
POOL = 0x71B90          # first overlay's code
# The sound library's driver for the Ad Lib card, a program of its own that the game loads as
# data and calls: here one more code segment behind the EXE.  Its place in memory is fixed, in
# what is the ROM of a PC; whoever registers it copies it there (rt/falcon/ail.s, pc/lock.c).
DRIVER = ROOT / "work/extracted/D5/SOUND/DM02.ADV"
DRVSEG = 0xF100
LOAD = 0x1010           # the segment the program was loaded at


@dataclass
class Unit:
    """One code segment: CS value, where its offset 0 is in the file, its extent."""
    index: int
    seg: int
    base: int           # file offset of offset 0
    lo: int             # first file offset of the unit's bytes
    hi: int             # end
    flags: int
    overlay: bool
    stubs: dict = field(default_factory=dict)   # stub offset -> file offset of the body
    relocs: set = field(default_factory=set)    # file offsets of segment words (V or seg)


class Image:
    def __init__(self, path=EXE):
        self.data = d = apply(Path(path).read_bytes())
        self.cblp, self.cp, self.crlc, self.hdr = struct.unpack_from("<4H", d, 2)
        self.ss, self.sp = struct.unpack_from("<2H", d, 0x0E)
        self.ip, self.cs = struct.unpack_from("<2H", d, 0x14)
        rel = struct.unpack_from("<H", d, 0x18)[0]
        self.end = (self.cp - 1) * 512 + self.cblp
        self.relocs = set()
        for k in range(self.crlc):
            o, s = struct.unpack_from("<2H", d, rel + 4 * k)
            self.relocs.add(IMAGE + s * 16 + o)
        self.units = []
        self.info = []
        for k in range(NSEG):
            seg, maxoff, flags, minoff = struct.unpack_from("<4H", d, EXEINFO + 8 * k)
            self.info.append((seg, maxoff, flags, minoff))
            base = IMAGE + seg * 16
            if d[base:base + 2] == b"\xcd\x3f" and flags & 2:
                off, size, relsize, nstub = struct.unpack_from("<IHHI", d, base + 4)
                u = Unit(k, seg, POOL + off, POOL + off, POOL + off + size, flags, True)
                for j in range(nstub):
                    so = 0x20 + 5 * j
                    assert d[base + so:base + so + 2] == b"\xcd\x3f"
                    u.stubs[so] = u.base + self.u16(base + so + 2)
                # the fixups follow the code: offsets of words that hold V
                fix = u.hi
                u.fix = fix, relsize
                for j in range(relsize // 2):
                    r = u.base + self.u16(fix + 2 * j)
                    assert self.u16(r) % 8 == 0 and self.u16(r) // 8 < NSEG
                    u.relocs.add(r)
            else:
                u = Unit(k, seg, base, base + minoff, base + maxoff, flags, False)
            self.units.append(u)
        base = self.driver = len(d) + 15 & ~15
        v = driver(DRIVER.read_bytes())
        self.data = d.ljust(base, b"\0") + v
        self.drvtable = {}      # function number -> entry
        p = base + self.u16(base)
        while self.u16(p) != 0xFFFF:
            self.drvtable[self.u16(p)] = base + self.u16(p + 2)
            p += 4
        self.units.append(Unit(NSEG, DRVSEG - LOAD, base, base, base + len(v), 1, False))
        self.info.append((DRVSEG - LOAD, len(v), 1, 0))

    def u8(self, a): return self.data[a]
    def u16(self, a): return struct.unpack_from("<H", self.data, a)[0]
    def u32(self, a): return struct.unpack_from("<I", self.data, a)[0]

    def unit_of(self, a):
        for u in self.units:
            if u.lo <= a < u.hi and u.flags & 1 | u.overlay:
                return u
        return None


if __name__ == "__main__":
    im = Image()
    print(f"cs:ip {im.cs:04x}:{im.ip:04x} ss:sp {im.ss:04x}:{im.sp:04x} relocs {im.crlc} image end {im.end:#x}")
    tot = {}
    for u in im.units:
        n = u.hi - u.lo
        key = (u.flags, u.overlay)
        tot[key] = tot.get(key, 0) + n
    print({f"{k[0]:x}{'ov' if k[1] else ''}": v for k, v in tot.items()})
    for u in im.units[:400]:
        print(f"{u.index:3d} V={u.index*8:03x} seg {u.seg:04x} file {u.lo:06x}-{u.hi:06x} {u.hi-u.lo:6d} fl {u.flags:x} {'OV stubs %d rel %d' % (len(u.stubs), len(u.relocs)) if u.overlay else ''}")
