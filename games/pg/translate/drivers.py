"""The two sound drivers of the player's game as they lie in memory: LX files of one object each, fixups applied.

    python translate/drivers.py         where they are and what they contain

The game loads them itself (DLL_load of its sound library), always to the same two places, as its way there is
always the same.  In the translation's names their code follows the program's: vaddr V[k] + offset.  The Falcon's layer and the
lockstep both check that the drivers are where they are expected.  Target artefact: no DOS counterpart.
"""
import hashlib
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FILES = "A32SBFM.DLL", "A32SBDG.DLL"
SHA = "618e4200dab19ed492035c0a21a1af1be70ba7bed91378164603b350c523ab11", "99acf41846f02fac929d4282a1650e6d1aeff4647b3624d89055589f0ac4d4c9"
AT = 0x219BE9, 0x21FA72             # linear: where the game loads them on its way through main(); the files lie before them
V = 0x74000, 0x78000                # and as vaddrs, behind the program's code
REGISTER = 0x6587F                  # AIL_register_driver(driver): from here on it is in use
VECTORS = {1: (0x654, 0x6AC, 0x72B)}                    # interrupt handlers, whose addresses the code hands to DOS
# loops that wait for the hardware, done by hand: offset -> (offset behind it, name)
HAND = {0: {0x13B6: (0x13CC, "rt_opl")}, 1: {0x338: (0x36B, "rt_retraces")}}


def lx(d):
    """(size, bytes without fixups, [(offset, target offset)], {ordinal: offset}) of a one-object LX driver."""
    o = struct.unpack_from("<I", d, 0x3C)[0]
    u = lambda a: struct.unpack_from("<I", d, a)[0]
    assert d[o:o + 2] == b"LX" and u(o + 0x44) == 1
    pages, shift = u(o + 0x14), u(o + 0x2C)
    size, base, _flags, first, count = struct.unpack_from("<5I", d, o + u(o + 0x40))
    assert first == 1 and count == pages
    data = u(o + 0x80)
    b = bytearray()
    for k in range(pages):
        off, n, fl = struct.unpack_from("<IHH", d, o + u(o + 0x48) + 8 * k)
        assert fl == 0, fl
        b += d[data + (off << shift):data + (off << shift) + n].ljust(4096, b"\0")
    fix, tab, rec = [], o + u(o + 0x68), o + u(o + 0x6C)
    for k in range(pages):
        a, e = rec + u(tab + 4 * k), rec + u(tab + 4 * k + 4)
        while a < e:
            src, fl = d[a], d[a + 1]
            assert src & 0x2F == 7 and fl & 3 == 0 and not fl & 0x40, (hex(src), hex(fl))    # a 32-bit offset, to this object
            so = struct.unpack_from("<h", d, a + 2)[0]
            a += 4
            assert d[a] == 1
            a += 1
            t = u(a) if fl & 0x10 else struct.unpack_from("<H", d, a)[0]
            a += 4 if fl & 0x10 else 2
            fix.append((k * 4096 + so, t))
    return size, bytes(b[:size].ljust(size, b"\0")), sorted(set(fix)), base


def load(k):
    """(size, bytes with the fixups applied for AT[k], {offset: linear address it holds}, [offsets of the functions])."""
    d = (ROOT / "game/EXE" / FILES[k]).read_bytes()
    if hashlib.sha256(d).hexdigest() != SHA[k]:
        raise SystemExit(f"not the {FILES[k]} this port was made from")
    size, b, fix, base = lx(d)
    b, at = bytearray(b), {}
    for a, t in fix:
        at[a] = AT[k] + t
        struct.pack_into("<I", b, a, at[a])
    o, f = at[0] - AT[k], []
    while struct.unpack_from("<I", b, o)[0] != 0xFFFFFFFF:      # (number, function)
        f.append(at[o + 4] - AT[k])
        o += 8
    return size, bytes(b), at, f


def checksum(k):
    """As rt_driver (rt/rt.s) forms it over the driver in memory: its longs, each on top of the sum turned by a bit."""
    size, b, *_ = load(k)
    c = 0
    for x in struct.unpack(f"<{size // 4}I", b[:size & ~3]):
        c = ((c << 1 | c >> 31) + x) & 0xFFFFFFFF
    return c


if __name__ == "__main__":
    for n in FILES:
        d = (ROOT / "game/EXE" / n).read_bytes()
        size, b, fix, base = lx(d)
        print(n, hashlib.sha256(d).hexdigest(), hex(size), hex(base), len(fix), "fixups", b[:64].hex(" "))
        for m in __import__("re").finditer(rb"[\x20-\x7e]{6,}", b):
            print("  ", hex(m.start()), m[0].decode()[:100])
