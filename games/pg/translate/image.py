"""PANZER.EXE as it lies in memory: both LE objects at the places the DOS oracle measured, fixups applied.

`v` is a vaddr, the LE linear address the port's sub_ names use (object 1 from 0x10000, object 2 from
0x80000).  Linear = v + V2L in object 1, v - 0x80000 + DATA in object 2.
Target artefact: no DOS counterpart.
"""
import hashlib
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "work"))
import le_map as L  # noqa: E402

SHA = "115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86"
CODE, DATA = 0x17D000, 0x1E0000
V2L = CODE - 0x10000
if hashlib.sha256(L.d).hexdigest() != SHA:
    raise SystemExit("not the PANZER.EXE this port was made from")

VSIZE = [o[0] for o in L.objs]
BASES = (CODE, DATA)
OBJ = []                    # the two objects' bytes, relocated
FIX = {}                    # linear address of a relocated long -> the linear address it holds


def _build():
    for i, (vs, base, _fl, first, cnt, _) in enumerate(L.objs):
        OBJ.append(bytearray(b"".join(L.d[L.page_off(n):L.page_off(n) + L.page_len(n)].ljust(L.page_size, b"\0")
                                      for n in range(first, first + cnt)).ljust((vs + 4095) & ~4095, b"\0")))
    for i, (_vs, _base, _fl, first, cnt, _) in enumerate(L.objs):
        for n in range(first, first + cnt):
            for soff, kind, obj, toff in L.fixups(n):
                if kind != 7:
                    raise SystemExit(f"fixup kind {kind}")
                at = (n - first) * L.page_size + soff
                if at < 0:          # the part of a long that began on the page before
                    continue
                to = BASES[obj - 1] + toff
                struct.pack_into("<I", OBJ[i], at, to)
                FIX[BASES[i] + at] = to


_build()
ENTRY = BASES[L.u32(L.LE + 0x18) - 1] + L.u32(L.LE + 0x1C)
STACK = BASES[L.u32(L.LE + 0x20) - 1] + L.u32(L.LE + 0x24)


def linear(v):
    return v + V2L if v < 0x80000 else v - 0x80000 + DATA


def vaddr(a):
    return a - V2L if CODE <= a < CODE + len(OBJ[0]) else a - DATA + 0x80000


if __name__ == "__main__":
    print(f"object 1 {len(OBJ[0]):#x} bytes at {CODE:#x}, object 2 {VSIZE[1]:#x} at {DATA:#x}, "
          f"{len(FIX)} fixups, entry {ENTRY:#x} (v {vaddr(ENTRY):#x}), stack {STACK:#x}")
