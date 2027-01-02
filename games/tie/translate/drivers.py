"""The sound drivers of the player's game as they lie in memory: LX files of one object each in IMUSE.EXE.

    python translate/drivers.py         where they are and what they contain

IMUSE.ENG (the engine: music, sound effects, mixing) and FM2.MDR (the Ad Lib) are translated like the program.  The game
loads them itself (0xB2284), always to the same places, as its way there is always the same; in the translation's names
their code follows the program's, at the link address PLACE + offset.  The Sound Blaster's driver is not translated: the
Falcon has its own (rt/falcon/sound.s), the lockstep runs the original's on the reference.  The lockstep and the Falcon's
layer both check that the drivers are where they are expected.  Target artefact: no DOS counterpart.
"""
import hashlib
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FILE = ROOT / "game/SWTieCD/TIECD/IMUSE.EXE"
SHIFT = 0x100000
# name: (offset of its LX file in IMUSE.EXE, where it is loaded, end of its code, SHA-256 of its bytes without fixups)
ENG, FM = 0x129038, 0x124044                    # link addresses: the PC has them SHIFT higher
MODULES = {"IMUSE.ENG": (0x923E4, ENG, 0x7DA0, "c377a0c4e3220776afbff825b6d7eb9da204e5dc19655c4f9c4b04b98855c02f"),
           "FM2.MDR": (0x4C2E8, FM, 0x1068, "4924e3843531a856999d42708c092a901ef5e6afd0703acc1ec743df2016469b")}

TICK = ENG + 0xBED                              # what the game's timer interrupt calls, 125 times a second


def lx(d, z):
    """(size, bytes without fixups, [(offset, target offset)]) of the one-object LX file at z."""
    u = lambda a: struct.unpack_from("<I", d, a)[0]
    o = z + u(z + 0x3C)
    assert d[o:o + 2] == b"LX" and u(o + 0x44) == 1
    pages, shift = u(o + 0x14), u(o + 0x2C)
    size, _base, _flags, first, count = struct.unpack_from("<5I", d, o + u(o + 0x40))
    assert first == 1 and count == pages
    data, b = z + u(o + 0x80), bytearray()
    for k in range(pages):
        off, n, fl = struct.unpack_from("<IHH", d, o + u(o + 0x48) + 8 * k)
        assert fl == 0, fl
        b += d[data + (off << shift):data + (off << shift) + n].ljust(4096, b"\0")
    fix, tab, rec = set(), o + u(o + 0x68), o + u(o + 0x6C)
    for k in range(pages):
        a, e = rec + u(tab + 4 * k), rec + u(tab + 4 * k + 4)
        while a < e:
            src, fl = d[a], d[a + 1]
            assert src & 0x0F == 7 and fl & 3 == 0 and not fl & 0x40, (hex(src), hex(fl))       # a 32-bit offset, to this object
            if src & 0x20:                      # a list of places that hold it
                n, at = d[a + 2], None
                a += 3
            else:
                n, at = 1, struct.unpack_from("<h", d, a + 2)
                a += 4
            assert d[a] == 1
            t = u(a + 1) if fl & 0x10 else struct.unpack_from("<H", d, a + 1)[0]
            a += 5 if fl & 0x10 else 3
            if at is None:
                at = struct.unpack_from(f"<{n}h", d, a)
                a += 2 * n
            fix.update((k * 4096 + s, t) for s in at)
    return size, bytes(b[:size].ljust(size, b"\0")), sorted(fix)


def load():
    """{name: (link address, size, bytes with the fixups applied for it, {link address: link address it holds})}"""
    d, out = FILE.read_bytes(), {}
    for name, (z, at, _end, sha) in MODULES.items():
        size, b, fix = lx(d, z)
        if hashlib.sha256(b).hexdigest() != sha:
            raise SystemExit(f"IMUSE.EXE does not hold the {name} this port was made from")
        b = bytearray(b)
        for s, t in fix:
            if 0 <= s <= size - 4:
                struct.pack_into("<I", b, s, at + t)
        out[name] = at, size, bytes(b), {at + s: at + t for s, t in fix if 0 <= s <= size - 4}
    return out


CODE = tuple((at, at + end) for _z, at, end, _sha in MODULES.values())


def code(a):
    return any(lo <= a < hi for lo, hi in CODE)


if __name__ == "__main__":
    d = FILE.read_bytes()
    for n, (z, at, end, sha) in MODULES.items():
        size, b, fix = lx(d, z)
        print(n, hashlib.sha256(b).hexdigest(), f"{size:#x} bytes at {at + SHIFT:x}, code to {at + SHIFT + end:x}, {len(fix)} fixups", b[:16].hex(" "))
