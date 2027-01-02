"""Build the translated game for the Falcon and start it in Hatari.

    python translate/falcon.py build       TIEF030.PRG and TIEF030.DAT in build/falcon/game/hd/C with
                                           a copy of the player's game; D is the CD
    python translate/falcon.py play        the same, and start it
    python translate/falcon.py run ...     without sound and as fast as it goes; more Hatari options

The .DAT is derived from the player's Z_TIE__.EXE and IMUSE.EXE: it is made here and never published.  With
F030OPL2's synthesizer in it (opl.py) it is under the GPL-3.0.
Needs the patched, cycle-exact Hatari of F030Arcade, its TOS, vasm and vlink; the CD's files in
build/pc/cd (work/README.md).  Target artefact: no DOS counterpart.
"""
import array
import concurrent.futures
import hashlib
import os
import re
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

import build
import drivers
import lock
import natives
import opl
from build import HEAD, HERE, OUT, ROOT
from pcrun import EAX, EBP, EBX, ECX, EDI, EDX, ESI, ESP, SHIFT

sys.path.append(str(ROOT / "work"))
import flight_dsp
import ship_dsp

TOOLS = ROOT.parents[2] / "F030Arcade/third_party"
HATARI = os.environ.get("HATARI", str(TOOLS / "hatari/build-ucrt64/src/hatari.exe"))
ENV = dict(os.environ, PATH=os.environ.get("UCRT64_BIN", r"C:\msys64\ucrt64\bin") + os.pathsep + os.environ.get("PATH", ""))      # its libraries
TOS = os.environ.get("TOS", str(TOOLS / "tos/tos402.img"))
PLACE = ROOT / "build/falcon/game"
BASE = 0x400000                 # where the PC's memory is assembled for
MEMTOP = 0xA50000               # its size: the program takes two blocks of 4 MB from the extender
PROGRAM = 0x1C0000              # the translation lies at the PC's addresses below, where the PC had the program
HOLE = 0xD5000                  # and has so much room, down to the end of a picture of 640 x 480 at 0xA0000;
LOW = 0x11000                   # the rest is below that, down to what DOS and the BIOS keep, as main() finds it,
REST = 0x12000                  # and 256 bytes that the program gets from DOS
UNDER = 0x150000                # memory of the flight's view, below the PC's: a multiple of 64 KB
TOP_AT = 0x30000 + UNDER + MEMTOP  # TOP in the test machine, where TOS gives the block: the crash report's a5
FILES = ("host", "dos", "vga", "load", "draw", "sound")
TWICE = ("page", "view", "check")                       # what is there twice, for 320 x 200 and for 640 x 480
FILM = ROOT / "src/target/falcon/film"
VIEW = ("flight", "sprites", "space", "fview", "fvars")                         # what the game and the film player share, with planar.s and dspio.s
ARGS = "/trebla /320"
SYNTH = OUT / "synth.blocks"            # the synthesizer as the DSP loads it


def view(width, height):
    """The flight's view of the film player and what brings it into the game: the program with its data, and its memory."""
    code, space = [f"WIDTH equ {width}", f"HEIGHT equ {height}"], []
    for f in [FILM / f"{x}.s" for x in VIEW] + [HERE / f"rt/falcon/{x}.s" for x in TWICE]:
        to = code
        for l in f.read_text(encoding="utf-8").splitlines():
            if (l.split(";")[0].split() or [""])[0] in ("text", "data", "bss"):
                to = space if l.split()[0] == "bss" else code
            else:
                to.append(re.sub(r'(?<=incbin  )"(flight6?)\.bin"', lambda m: f'"{(ship_dsp.OUT / m[1]).as_posix()}s.bin"', l))
        code.append("        even")
    return code, space


def marked_twice(text):
    """The functions that paint onto the page while the view is there (natives.MARK) once more, for the notes of 640 x 480."""
    lines = "\n".join(text).split("\n")
    at = [k for k, l in enumerate(lines) if ENTRY.match(l)] + [len(lines)]
    mine = {f"F_{a:05x}" for a in natives.MARK}
    blocks = [(b, e) for b, e in zip(at, at[1:]) if lines[b].split(":")[0] in mine]
    assert len(blocks) == len(mine)
    label = lambda l: m[1] if (m := re.match(r"^(\w+):", l)) else None
    own = {n for b, e in blocks for l in lines[b:e] if (n := label(l))}
    inside = [l for b, e in blocks for l in lines[b:e]]
    kept = {k for b, e in blocks for k in range(b, e)}
    for k, l in enumerate(lines):                       # nobody comes in but at the entries
        assert k in kept or not {w for w in re.findall(r"\b[LF]_[0-9a-f]{5,6}\b", l) if w in own} - mine, l
    word, out, k = re.compile(r"(?<![\w.$])[A-Za-z_]\w*"), [], 0
    for b, e in blocks:
        assert re.match(r"^\s*(rts|bra|jmp)\b", [l for l in lines[b:e] if not l.strip().startswith(";")][-1]), lines[b]
    inside = [word.sub(lambda m: "big_" + m[0] if m[0] in own else m[0], l) for l in inside]
    while k < len(inside):                              # emit.py, mark(): the byte's place in the page / 16
        l = inside[k]
        if (m := re.match(r"^\s*move\.w (a[0-3]),d7$", l)) and any("(marks-$60,d7.w)" in x for x in inside[k + 1:k + 4]):
            out.append(f"\tmove.l {m[1]},d7")
            k += 1
            if m := re.match(r"^\s*(addq?|subq?)\.w (#\d+),d7$", inside[k]):
                out.append(f"\t{m[1]}.l {m[2]},d7")
                k += 1
            assert inside[k].split() == ["lsr.w", "#4,d7"] and inside[k + 1].split() == ["st", "(marks-$60,d7.w)"]
            out += ["\tsub.l #PAGE-640*480,d7", "\tlsr.l #4,d7", "\tand.l #$7fff,d7", "\tst (big_marks,d7.l)"]
            k += 2
        else:
            out.append(l)
            k += 1
    assert not any("(marks-" in l for l in out)
    for b, _ in reversed(blocks):
        lines[b + 1:b + 1] = ["\ttst.b big", f"\tbne big_{lines[b].split(':')[0]}"]
    return lines + out


def mended(text):
    """natives.MEND: a crash of the original less; natives.LOOPS, by hand"""
    for a, more in (natives.MEND | natives.LOOPS).items():
        k = text.index(f"L_{a:x}:")
        text = text[:k] + ["\t" + x for x in more] + [f"mended_{a:x}:"] + text[k:]
    return text


LABEL = re.compile(r"^(\w+)(?=:|\s+(?:equ|macro)\b|\s*$)|^(\w+)(?=\s+(?:rs|ds|dc|dcb|incbin)\b)|^\s+macro\s+(\w+)")
ENTRY = re.compile(r"^(F_[0-9a-f]{5,6}|page_mode|vga_idle|vga_all|vga_before|vga_rect|view_leave|view_flush):", re.M)


def twins():
    """What there is twice, with names of its own: the programs and what the rest calls, which goes to the one or the other;
    and the memory."""
    out, spaces = [], []
    for p, size in (("small_", (320, 200)), ("big_", (640, 480))):
        code, space = view(*size)
        text = "\n".join(code)
        own = {m[1] or m[2] or m[3] for l in code + space if (m := LABEL.match(l))}
        entries = set(ENTRY.findall(text))
        change = own if p == "big_" else entries        # the small one's others keep their names
        named = lambda t: re.sub(r"(?<![\w.$\"/])[A-Za-z_]\w*", lambda m: p + m[0] if m[0] in change else m[0], t)
        out.append(named(text))
        spaces.append(named("\n".join(space)))
    out += [f"{n}: tst.b big\n        bne big_{n}\n        bra small_{n}" for n in sorted(entries)]
    return out, spaces


def assembled(name, base, defines, film):
    """The program for a block of memory at `base`: its bytes, and the addresses of labels."""
    d = build.translated(True)
    top = base + MEMTOP
    sources = [(HERE / f"rt/falcon/{x}.s").read_text() for x in FILES + (("test",) if "TEST" in defines else ())]
    sources[0] += (HERE / "rt/engine.s").read_text()
    pair, spaces = film
    synth, synth_space = opl.decoder()
    tables = {"engine_pointers": drivers.ENG, "fm_pointers": drivers.FM}        # where a driver has the addresses of its functions
    of = lambda s: max(a for a in tables.values() if a <= s) if s >= min(tables.values()) else None
    sources += pair[2:]
    there = set(re.findall(r"^(F_[0-9a-f]{5,6}):", "\n".join(sources), re.M))
    missing = [a for a in d["native"] if f"F_{a:05x}" not in there]
    if missing:
        raise SystemExit("not written: " + " ".join(f"{a:x}" for a in missing))
    odd = {s: a for s, a in d["pointers"].items() if s & 1 and s >= 0xC0000 and not of(s)}
    lines = ["        mc68030", f"TOP equ ${top:x}", f"MEMTOP equ ${MEMTOP:x}", f"ANCHOR equ ${d['anchor']:x}", *(f"{x} equ 1" for x in defines),
             f"        org ${top - PROGRAM - HEAD:x}", f" dc.l evtab,ptrtab,last,TOP-${d['anchor']:x}",
             "        jmp host_start",
             # the pointers that lie at odd addresses, which the loader cannot move
             "odd_pointers:", *(f"        move.l #F_{a:05x},TOP-4-${s + SHIFT:x}" for s, a in odd.items()), "        rts",
             "main_regs: ds.l 7", "main_sp: ds.l 1", "heap: ds.l 1",
             *marked_twice(mended(d["text"])), (HERE / "rt/strings.s").read_text(), "        cnop 0,4",
             "text_end:", f"        ds.b ${top - PROGRAM + HOLE:x}-*", "PICTURE: ds.b TOP-$a0000-PICTURE",
             "GAME equ 1", *(FILM / "planar.s").read_text().splitlines(), "        macro FL_TIME", "        endm",
             *sources[:len(FILES)], *(l for n, at in tables.items() for l in (f"{n}:", *(f" dc.l TOP-4-${s + SHIFT:x},F_{a:05x}" for s, a in d["pointers"].items() if of(s) == at and not drivers.code(s)), " dc.l 0")),
             *synth, *synth_space, f'synth_program: incbin "{SYNTH.as_posix()}"', "synth_program_end:", "        even", *(FILM / "dspio.s").read_text().splitlines(), "        even", *pair[:2], *sources[len(FILES):], "        cnop 0,16",
             "last:", "shown equ last", f"        ifgt last+640*480-(TOP-${REST:x})", "        fail the rest of the program is too large", "        endc", "evtab:", *(f" dc.l F_{a:05x},${1 << 24 | a:x}" for a in d["funcs"]), *(f" dc.l F_{a:05x},${2 << 24 | a:x}" for a in d["native"]), " dc.l 0,0",
             "ptrtab:", *(f" dc.l ${s:x},F_{a:05x}" for s, a in d["pointers"].items()), " dc.l 0,0",
             *(l for s in spaces for l in (f"        offset ${base - UNDER:x}", s, f"        ifgt *-${base:x}", "        fail the view needs more memory", "        endc"))]
    key = hashlib.sha1("\n".join(lines).encode() + b"".join(x.read_bytes() for x in (ship_dsp.OUT / "flights.bin", ship_dsp.OUT / "flight6s.bin", SYNTH))).hexdigest()
    done = OUT / f"{name}.key"
    if done.exists() and done.read_text() == key:           # another mission or another folder: the same program
        b = (OUT / f"{name}.bin").read_bytes()
    else:
        done.unlink(missing_ok=True)
        b = build.assemble(name, lines)
        done.write_text(key)
    lst = (OUT / f"{name}.lst").read_text(encoding="latin-1")
    at = {m[2]: int(m[1], 16) for m in re.finditer(r"^([0-9A-F]{8}) (last|text_end|PICTURE|main_regs|odd_pointers|test_samples|colours)\s*$", lst, re.M)}
    return b, at, odd


def snapshot(name, base, args):
    """The PC as it is at main(), its pointers to functions those of this assembly: registers, memory."""
    pc = lock.Lock("falcon", args, made=OUT / f"{name}.bin", base=base + MEMTOP - PROGRAM - HEAD)
    pc.brkmask.value = 128
    if pc.until(lock.MAIN) != lock.MAIN:
        raise SystemExit("the reference does not reach main(): " + pc.error())
    top = pc.lib.heap_top()
    r = pc.R.r
    regs = [r[k] for k in (EAX, EBX, ECX, EDX, ESI, EDI, EBP)]
    return regs, r[ESP], top, bytes(pc.mem[:top])


def moves(a, b):
    """Words that are one more in b, as distances: the places to change when the memory moves."""
    assert len(a) == len(b)
    o, at, n = bytearray(), 0, 0
    x, y = array.array("H", a), array.array("H", b)
    x.byteswap()
    y.byteswap()
    for k in range(len(x)):
        if x[k] != y[k]:
            assert y[k] == x[k] + 1, f"{k * 2:x}: {x[k]:x} {y[k]:x}"
            d = k - at
            while d > 255:
                o.append(0)
                d -= 255
            assert d, hex(k * 2)
            o.append(d)
            at = k
            n += 1
    return bytes(o), n


def make(place=PLACE, defines=(), args=ARGS):
    t = time.time()
    parts, both = [], (("falcon", BASE), ("falcon1", BASE + 0x10000))
    flight_dsp.build(0, 1)
    flight_dsp.build(1, 1)
    SYNTH.write_bytes(opl.blocks())
    film, _ = twins(), build.translated(True)
    with concurrent.futures.ThreadPoolExecutor() as pool:
        made = list(pool.map(lambda x: assembled(*x, defines, film), both))
    for (name, base), (b, at, odd) in zip(both, made):
        org = base + MEMTOP - PROGRAM
        code = bytearray(b[HEAD:at["last"] - org + HEAD])
        regs, sp, heap, mem = snapshot(name, base, args)
        struct.pack_into(">9I", code, at["main_regs"] - org, *regs, sp, heap)
        mem = bytearray(mem)
        for s in odd:
            struct.pack_into("<I", mem, s + SHIFT, 0)
        assert not any(mem[LOW:0xA0000]) and not any(mem[0xB0000:0xF0000]), "memory below the program is in use"
        parts.append((bytes(mem[PROGRAM:heap])[::-1] + bytes(code), bytes(mem[:LOW])[::-1]))
    one, two = parts
    assert one[1] == two[1]
    m, n = moves(one[0], two[0])
    assert at["PICTURE"] == org + HOLE
    part = one[0].rstrip(b"\0")
    part += bytes(-len(part) & 3)
    c = place / "hd/C"
    c.mkdir(parents=True, exist_ok=True)
    game(place)
    (c / "TIEF030.DAT").write_bytes(struct.pack(">4s9L", b"TIEF", BASE, MEMTOP, MEMTOP - heap, len(part), MEMTOP - LOW, LOW, len(m), MEMTOP - PROGRAM, UNDER) + part + one[1] + m)
    o = place / "loader.o"
    subprocess.run([str(TOOLS / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", "-o", str(o), str(HERE / "rt/falcon/loader.s")], check=True)
    subprocess.run([str(TOOLS / "vlink/vlink"), str(o), "-b", "ataritos", "-tos-flags", "7", "-e", "_main", "-o", str(c / "TIEF030.PRG")], check=True)
    for f in ("falcon.lst", "falcon.bin"):                  # its own: the next build may be another program
        shutil.copy(OUT / f, place / f)
    print(f"program {at['text_end'] - org} bytes of {HOLE} and {at['last'] - org - PROGRAM + 0xA0000} of {0xA0000 - REST - 640 * 480}, data {heap - PROGRAM}, {n} places to move in {len(m)} bytes, {time.time() - t:.0f} s")
    return place


def game(place):
    """The player's game as drive C:, the CD as D:.  Hatari takes folders with one letter for drives."""
    from pcrun import GAME
    c = place / "hd/C"
    if not (c / "TIECD").exists():
        shutil.copytree(GAME / "TIECD", c / "TIECD")
        shutil.copyfile(GAME / "TIE.CD", c / "TIE.CD")
    d = place / "hd/D"
    if not d.exists():
        import _winapi
        _winapi.CreateJunction(str(ROOT / "build/pc/cd"), str(d))


def hatari(place, *more, memory=14, monitor=os.environ.get("MONITOR", "rgb")):
    return [HATARI, "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false", "--videl-contention", "true",
            "--dsp", os.environ.get("DSP", "emu"), "--ttram", "0", "--memsize", str(memory), "--monitor", monitor, "--tos", TOS, "--fast-boot", "true", "--patch-tos", "true",
            "--confirm-quit", "off", *more, "--harddrive", str(place / "hd"), "--auto", "C:\\TIEF030.PRG"]


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "build"
    p = make()
    if what == "play":
        subprocess.Popen(hatari(p), env=ENV)
    elif what == "run":
        subprocess.run(hatari(p, "--sound", "off", "--fast-forward", "true", *sys.argv[2:]), env=ENV)
