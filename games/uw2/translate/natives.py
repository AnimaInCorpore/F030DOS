"""Functions of UW2.EXE that are written by hand for the Falcon instead of being translated.

NATIVE: entry (file offset) -> (name of the 68030 routine, what it reads, what it surely
writes), the last two as liveness bits of state.py.  Target artefact: no DOS counterpart.
"""
import asmunits
from state import AH, AL, BPV, DI_, DS_, DSV, ES_, ESV, FLAGS, SI_, W

RET = W[0] | W[1] | W[2] | W[3] | ES_ | ESV | FLAGS     # what a C function may change

AXDX = W[0] | W[2]
FOUR = W[0] | W[1] | W[2] | W[3]

ALLREGS = FOUR | SI_ | DI_ | BPV | DS_ | DSV | ES_ | ESV

NATIVE = {
    0x14A2B: ("n_lmul", FOUR, RET),             # long arithmetic: rt/natives.s
    0x14E7B: ("n_lmul", FOUR, RET),
    0x14A45: ("n_ldiv", 0, RET),
    0x14A4C: ("n_ludiv", 0, RET),
    0x14A54: ("n_lmod", 0, RET),
    0x14A5C: ("n_lumod", 0, RET),
    0x14AF3: ("n_lshl", AXDX | W[1], RET),
    0x14B14: ("n_lsar", AXDX | W[1], RET),
    0x14B34: ("n_lshr", AXDX | W[1], RET),
    0x1184C: ("n_exit", 0, RET),                # exit(code)
    0x135E1: ("n_scanner", 0, RET),             # __scanner: sscanf
    0x1410E: ("n_vprinter", 0, RET),            # __vprinter: printf
    0x130BD: ("n_intdosx", 0, RET),             # intdosx(in, out, segments)
    0x12D43: ("n_findfirst", 0, RET),
    0x12D76: ("n_findnext", 0, RET),
}


for _a, _k in asmunits.HANDS.items():
    NATIVE[_a] = (f"n_{_a:05x}", 0, RET) if _a in asmunits.COMPILED else (f"n_{_a:05x}", ALLREGS, 0)


def written(where="rt"):
    """Names of the natives that exist: labels in rt/*.s."""
    import re
    from pathlib import Path
    return {m for f in sorted((Path(__file__).parent / where).glob("*.s")) for m in re.findall(r"^(n_\w+):", f.read_text(), re.M)}


TAKEN = (0x24DE7, 0x24E1A)      # fades: the program calls them through pointers only


def add_units(flow, units):
    """Every entry of a hand-written module that the rest of the program calls."""
    for site, (k, t) in flow.calls.items():
        if t is None or t in NATIVE or t not in flow.unit:
            continue
        if flow.unit[t].index in units and flow.unit[site].index not in units:
            NATIVE[t] = (f"n_{t:05x}", 0, RET)
