"""The Ad Lib's synthesizer for the Falcon build, from the neighbouring checkout of F030OPL2.

    program()           the DSP's half beside the flight's program: {space: {address: word}}, tables and all
    blocks()            the same as flight.asm loads it: bytes
    decoder()           the 68030's half: its register decoder as source, to go into the program, and the space it needs
    python translate/opl.py check       the decoder on a 68030 beside the host reference: the same events (pc/dec.c)

F030OPL2 is GPL-3.0 and stays where it is: of its source only the few lines stand here that this file looks for, to take
what is between them or to put its own in their place, and a program built with it is under that license.  The channels'
loops and the decoder's busy half are games/uw2's (its rt/falcon/synth.asm and dec.s).  Ours: rt/falcon/synth.asm.
Target artefact: no DOS counterpart.
"""
import functools
import importlib.util
import os
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT / "work") not in sys.path:
    sys.path.insert(0, str(ROOT / "work"))
import dsp_program

HERE = Path(__file__).resolve().parent
OPL2 = Path(os.environ.get("OPL2_ROOT", ROOT.parents[2] / "F030OPL2"))
UW2 = ROOT.parent / "uw2/translate"
SYNTH = HERE / "rt/falcon/synth.asm"
OUT = ROOT / "build/translate"
GXX = shutil.which("g++") or "C:/msys64/ucrt64/bin/g++.exe"
EVENTS = 128                # register events in a period: what the flight's queue has room for
MAX_EVENTS = 2048           # that may wait
THEIRS = {"OP": 0x400, "CH": 0x900, "ATTACK": 0xA00, "DECAY": 0xA40, "VIB": 0xA80, "WAVE": 0x1000}     # where F030OPL2 has them
# ours, as in rt/falcon/synth.asm: unfolded, and where that is kept; the waves: a sine, its positive half twice, that half
# once, its first quarter twice
PLACE, STORE, QUARTER, KEPT = 0x2A40, 0x3840, 0x7D00, 930
OPS, CH, STEPS, ATTACK, VIB, GAIN = PLACE + 1, PLACE + 577, PLACE + 730, PLACE + 858, PLACE + 922, 0x200
WAVES = tuple(PLACE + a for a in (0, 0x600, 0x400, 0xA00))
EVENT_OPS = 0x400           # an event's address: the operators, and behind them the channels; below are the scalars
TREMOLO, RHYTHM = 0x10, 0x2F


def swap(t, old, new, n=1):
    assert t.count(old) == n, (t.count(old), old)
    return t.replace(old, new)


def part(t, a, b):
    """The text from a up to b."""
    assert t.count(a) == 1, (t.count(a), a)
    i = t.index(a)
    return t[i:t.index(b, i)]


def source():
    """synth.asm with everything in it."""
    kernel, uw2 = (OPL2 / "tools/opl/dsp/oplrt.asm").read_text(), (UW2 / "rt/falcon/synth.asm").read_text()
    ours = dict(re.findall(r"^;([A-Z]+)\n(.*?)(?=^;[A-Z]+\n|\Z)", uw2, re.M | re.S))
    operator = part(kernel, "op_boundary:\n", "; Stream emit:")
    operator = operator.replace(part(operator, "ob_total:\n", "ob_keyed:\n"), ours["TAIL"])
    trigger = part(kernel, "trigger_record:\n", "op_inside:\n").replace("(r5)", "(r2)")
    inside = part(kernel, "op_inside:\n", "\nrender_channels:\n")
    inside = inside[:inside.rindex("        jmp ")] + inside[inside.rindex("        jmp "):].split("\n")[0] + "\n"
    pieces = {
        "RECORDS": part(kernel, "OPR_PHASE       equ", "CMD_PING "),
        "BOUNDARY": part(kernel, "block_boundary:\n", "bb_operators:\n") + "        jmp     <synth_channels\n",
        "COLD": ours["COLD"][:ours["COLD"].index("; A span that an event starts")],
        "OPERATOR": ours["SLOW"] + operator + part(kernel, "trigger_attack:\n", "; A key-on: r1 -> SL") + trigger + inside,
        "MACROS": ours["HOT"][:ours["HOT"].index("synth_channels:")],
        "HOT": ours["HOT"][ours["HOT"].index("synth_channels:"):]}
    near = set(re.findall(r"^(\w+):?(?=\s)", pieces["HOT"], re.M))
    for k, v in pieces.items():         # an operator's phase: its fraction stands before it, in X, too
        v = re.sub(r"^        move    l:\(r7\),b10 *\n", "        move    x:(r7)-,b\n        move    x:(r7)+,b0\n", v, flags=re.M)
        v = re.sub(r"^        move    b10,l:\(r7\) *\n", "        move    b1,x:(r7)-\n        move    b0,x:(r7)+\n", v, flags=re.M)
        pieces[k] = re.sub(r"^        move    a10,l:\(r1\) .*\n", "        move    a1,x:(r1)-\n        move    a1,x:(r1)+\n", v, flags=re.M)
        assert "l:(r7)" not in pieces[k] and "l:(r1)" not in pieces[k]
    for k, v in pieces.items():         # a short jump reaches the internal memory only
        pieces[k] = re.sub(r"^(\w*:?\s+j\w+\s+)<(\w+)", lambda m: m[1] + ("<" if m[2] in near or m[2] in ("synth_channels", "slow", "silent") else ">") + m[2], v, flags=re.M)
    pieces["MACROS"] = swap(pieces["MACROS"], "jne     <slow", "jne     >slow")
    t = SYNTH.read_text()
    for k, v in pieces.items():
        t = swap(t, f";<<{k}>>\n", v)
    t = swap(t, "        include 'oplrttab.inc'\n", (OPL2 / "tools/opl/dsp/oplrttab.inc").read_text())
    return t


def tables():
    """What F030OPL2's own tool has for the DSP: {(space, address): words}."""
    src, exe, to = OPL2 / "tools/opl/opl-upload-image.cpp", OUT / "opl-upload-image.exe", OUT / "OPLDATA.BIN"
    if not exe.exists() or exe.stat().st_mtime < src.stat().st_mtime:
        OUT.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ, PATH=str(Path(GXX).parent) + os.pathsep + os.environ["PATH"])
        subprocess.run([GXX, "-std=c++17", "-O1", "-static", "-I", str(OPL2 / "tools/opl"), "-o", str(exe), str(src)], check=True, env=env)
    subprocess.run([str(exe), str(to)], check=True)
    b = to.read_bytes()
    magic, n = struct.unpack_from(">2I", b)
    assert magic == 0x4F504C52
    at, out = 8, {}
    for _ in range(n):
        space, a, k = struct.unpack_from(">3I", b, at)
        out["XY"[space], a] = struct.unpack_from(f">{k}I", b, at + 12)
        at += 12 + 4 * k
    return out


@functools.cache
def program():
    OUT.mkdir(parents=True, exist_ok=True)
    asm, text = OUT / "synth.asm", source()
    if not asm.exists() or asm.read_text() != text:
        asm.write_text(text, newline="\n")
    memory = dsp_program.Program(asm, "synth", 0x8000).words()
    assert all(0x4000 + STORE <= a < 0x7CC0 for a in memory["P"]), f"P up to {max(memory['P']):04x}"
    t = tables()

    def put(space, a, words):
        for k, w in enumerate(words):
            assert memory[space].get(a + k, w) == w, f"{space}:{a + k:04x}"
            memory[space][a + k] = w

    put("X", OPS, [w if k % 32 != 9 else WAVES[0] for k, w in enumerate(t["X", THEIRS["OP"]][:18 * 32])])
    put("X", CH, t["X", THEIRS["CH"]][:9 * 8])
    put("X", ATTACK, t["X", THEIRS["ATTACK"]])
    put("X", VIB, t["X", THEIRS["VIB"]])
    put("X", STEPS, [w for pair in zip(t["X", THEIRS["DECAY"]], t["Y", THEIRS["DECAY"]]) for w in pair])
    # it starts folded up
    state = memory.pop("X")
    assert all(PLACE <= a < PLACE + KEPT for a in state)
    memory["X"] = {}
    put("Y", STORE, [state.get(PLACE + k, 0) for k in range(KEPT)])
    put("Y", STORE + KEPT, t["X", GAIN])
    assert STORE + KEPT + 512 <= 0x3E00
    wave = t["Y", THEIRS["WAVE"]]
    q, zero = wave[:256], (0,) * 256
    half = q + q[::-1]
    assert wave[:4096] == half + tuple(~v & 0xFFFF00 for v in half) + half + 2 * zero + 2 * half + 2 * (q + zero) and not any(v & 0xFF or v >> 20 for v in q)
    put("P", QUARTER, [q[k] << 4 | q[k + 1] >> 8 for k in range(0, 256, 2)])
    return memory


def blocks():
    return b"".join(struct.pack(">I", w)[1:] for n, a, words in dsp_program.Program.blocks(program()) for w in (len(words), n, a, *words))


def decoder():
    """(code, space for variables), with names that cannot meet ours."""
    s = importlib.util.spec_from_file_location("uw2_opl", UW2 / "opl.py")
    m = importlib.util.module_from_spec(s)
    s.loader.exec_module(m)
    t = swap(m.decoder(), f"MAX_EVENTS      equ     {m.EVENTS}", f"MAX_EVENTS      equ     {MAX_EVENTS}")
    t = swap(t, "CH_BASE         equ     $0900", f"CH_BASE         equ     ${EVENT_OPS + CH - OPS:04x}")
    t = swap(t, "WAVE_BASE       equ     $1000", f"WAVE_BASE       equ     ${WAVES[0]:04x}")
    t = swap(t, "SC_RHYTHM       equ     $0030", f"SC_RHYTHM       equ     ${RHYTHM:04x}")
    t = swap(t, ".sine   moveq   #10,d0\n        lsl.w   d0,d1\n        add.w   #WAVE_BASE,d1\n", ".sine   add.w   d1,d1\n        move.w  waves(pc,d1.w),d1\n")
    # What waits stays where it is: time does not go back, so the first event that is not due ends it, and the next period
    # begins there.  (The original moves all that wait to the front, for each period.)  A key's FLAGS and TRIG are one write
    # of the chip: both in this period or both in the next.
    i, j = t.index("        lea     opl_dec_events,a1\n        move.l  a1,a2"), t.index("; Register offset 0x00..0x1f to")
    t = t[:i] + """        lea     opl_dec_events,a1
        move.l  opl_dec_first,d5
        move.l  d5,d0
        add.l   d0,d0
        add.l   d5,d0
        lsl.l   #2,d0                           ; * EV_SIZE
        add.l   d0,a1
        move.l  opl_dec_count,d3
        sub.l   d5,d3                           ; that wait
        moveq   #0,d4                           ; taken
        bra     .next
.event  move.l  (a1),d0
        sub.l   d7,d0
        bpl     .done                           ; not due
        cmp.l   d2,d4
        bhs     .full
        move.l  d2,d0
        sub.l   d4,d0
        subq.l  #1,d0
        bne.s   .room                           ; the last place
        tst.l   d3
        beq.s   .room
        move.w  EV_SIZE+4(a1),d0
        cmp.w   #CH_BASE,d0
        bhs.s   .room
        and.w   #$fc1f,d0
        cmp.w   #$0400+OP_TRIG,d0
        beq.s   .full                           ; is none
.room   move.l  (a1),d0
        sub.l   d6,d0
        bpl.s   .in_time
        moveq   #0,d0
.in_time
        moveq   #12,d1
        lsl.l   d1,d0
        or.w    4(a1),d0
        move.l  d0,(a0)+
        move.l  8(a1),d0
        and.l   #$ffffff,d0
        move.l  d0,(a0)+
        addq.l  #1,d4
        addq.l  #1,d5
        lea     EV_SIZE(a1),a1
.next   subq.l  #1,d3
        bpl.s   .event
        bra.s   .done
.full   move.w  #1,opl_dec_overflow             ; due, but the table is full
.done   cmp.l   opl_dec_count,d5
        blo.s   .some
        moveq   #0,d5
        clr.l   opl_dec_count
.some   move.l  d5,opl_dec_first
        move.l  d4,d0
        movem.l (sp)+,d1-d7/a1-a6
        rts

; The events that wait, to the front
gather  movem.l d0-d1/a0-a1,-(sp)
        lea     opl_dec_events,a0
        move.l  opl_dec_first,d0
        move.l  d0,d1
        add.l   d0,d0
        add.l   d1,d0
        lsl.l   #2,d0
        lea     (a0,d0.l),a1
        move.l  opl_dec_count,d0
        sub.l   d1,d0
        move.l  d0,opl_dec_count
        clr.l   opl_dec_first
        bra.s   .next
.one    move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
        move.l  (a1)+,(a0)+
.next   subq.l  #1,d0
        bpl.s   .one
        movem.l (sp)+,d0-d1/a0-a1
        rts

""" + t[j:]
    t = swap(t, ".full   move.w  #1,opl_dec_overflow\n        rts\n", """.full   tst.l   opl_dec_first
        beq.s   .none
        bsr     gather
        bra     emit_raw
.none   move.w  #1,opl_dec_overflow
        rts
""")
    t += "\n        bss\nopl_dec_first\n        ds.l    1\n"
    t = swap(t, "\n; emitChannel(index", "\nwaves   dc.w    " + ",".join(f"${a:04x}" for a in WAVES) + "\n; emitChannel(index")
    code, space = [], []
    names = {m for m in re.findall(r"^([A-Za-z_]\w*)", t, re.M) if not m.startswith("opl_")}
    t = re.sub(r"(?<![\w.\"])(" + "|".join(sorted(names, key=len, reverse=True)) + r")(?!\w)", lambda m: "OD_" + m.group(1), t)
    to = code
    for l in t.splitlines():
        w = l.split(";")[0].split()
        if w and not l[:1].strip() and w[0] in ("global", "xref", "end", "text", "data", "bss", "even", "section"):
            if w[0] in ("text", "data", "bss"):
                to = space if w[0] == "bss" else code
                to.append("        cnop    0,4")
            if w[0] == "even":
                to.append("        even")
            continue
        to.append(l)
    return code, space


def check():
    """The decoder's events for random register writes and for the game's music are those that synth.py gives to the DSP."""
    import build
    import lock
    import synth

    exe, s, gcc = OUT / "dec.exe", OUT / "dec.s", str(Path(GXX).parent / "gcc.exe")
    subprocess.run([gcc, "-O2", "-I", str(lock.MUS), "-o", str(exe), str(HERE / "pc/dec.c"), *map(str, lock.core()), "-lm"],
                   check=True, env=synth.ENV)
    code, space = decoder()
    s.write_text("\n".join([" org $20000", " dc.l opl_dec_begin,opl_dec_write,opl_dec_take,opl_dec_overflow,wire,opl_dec_count,opl_dec_first", *code, *space, " even", "wire ds.l 2048", ""]))
    subprocess.run([str(build.VASM), "-quiet", "-Fbin", "-m68030", "-o", str(s.with_suffix(".bin")), str(s)], check=True)
    bad = 0
    for name, w, most in [(f"seed{k}", synth.writes(k), EVENTS) for k in range(20)] + [(f"mini{k}", synth.writes(k), 12 + k) for k in range(20)] + [("music", synth.music(), EVENTS)]:
        to, _ = synth.periods(name, w, most)
        r = subprocess.run([str(exe), str(s.with_suffix(".bin")), str(to.with_suffix(".writes")), str(to), str(most), str(MAX_EVENTS)], capture_output=True, text=True, env=synth.ENV)
        bad += r.returncode != 0
        print(f"{name}: {r.stdout.strip() or r.returncode}", flush=True)
    return bad


if __name__ == "__main__" and sys.argv[1:] == ["check"]:
    sys.exit(check() != 0)
if __name__ == "__main__":
    m = program()
    for n, a, w in dsp_program.Program.blocks(m):
        print(f"{'XYP'[n]}:${a:04x}-${a + len(w) - 1:04x}  {len(w)} words")
    print(len(blocks()), "bytes")
    c, s = decoder()
    print(len(c), "lines of the decoder,", len(s), "of variables")
