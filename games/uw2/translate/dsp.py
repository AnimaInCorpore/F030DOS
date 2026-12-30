"""The DSP's program: F030OPL2's synthesiser with the 3D view's faces (rt/falcon/faces.asm) in it.

    program()      assembles it: {(space, address): words}
    Core()         the DSP of the neighbouring Hatari with the program in it, for tests
    image()        the same as oplrt_image.i, in the form its host code loads
    tables()       what the faces need in Y memory: [(address, words)]

F030OPL2 is GPL-3.0 and stays where it is: nothing of it is copied into this repository, and what
is made here falls under the same licence.  Target artefact: no DOS counterpart.
"""
import ctypes as C
import importlib.util
import os
import re
import shutil
import struct
import subprocess
from pathlib import Path

from opl import OPL2, ROOT, swap

HERE = Path(__file__).resolve().parent
HATARI = Path(os.environ.get("HATARI_ROOT", ROOT.parents[2] / "F030Arcade/third_party/hatari"))
SRC = OPL2 / "tools/opl/dsp"
OUT = ROOT / "build/translate/dsp"
DOSBOX = shutil.which("dosbox") or "C:/msys64/ucrt64/bin/dosbox.exe"
FILES = ("ASM56000.EXE", "CLDLOD.EXE", "DOS4GW.EXE", "ioequ.inc", "oplrttab.inc")
EVENTS = 256                # register writes in a period
LIMITS = [(0x0000, 0x0040), (0x0080, 0x0200), (0x0A80, 0x1000), (0x2000, 0x2520), (0x2800, 0x2C00)]       # P memory that is ours


def cut(t, a, b, new=""):
    """All from a up to b becomes something else."""
    assert t.count(a) == 1, (t.count(a), a)
    i = t.index(a)
    j = t.index(b, i)
    return t[:i] + new + t[j:]


def source():
    """The kernel with less in it: one mix, no rhythm section, no bench; the host by interrupts."""
    t = (SRC / "oplrt.asm").read_text()
    faces = (HERE / "rt/falcon/faces.asm").read_text()
    equs, rest = faces.split(";HOT\n")
    hot, cold = rest.split(";COLD\n")
    synth = dict(re.findall(r"^;([A-Z]+)\n(.*?)(?=^;[A-Z]+\n|\Z)", (HERE / "rt/falcon/synth.asm").read_text(), re.M | re.S))
    # what we have no use for
    t = cut(t, "; ------------------------------------------------------- rhythm stages\n", "; One operator: trigger, key, envelope, gains")
    t = cut(t, "emit_block_stream_stereo:\n", "; ---------------------------------------------------- block boundary pass")
    t = cut(t, "emit_block_stream:\n", "hot_code_end:\n", synth["EMIT"] + "\n")
    t = cut(t, "        move    #NOISE_CONSTANTS,r0\n", "        move    #>4,a\n        move    a1,x:tremolo_shift\n")
    t = swap(t, "        jsr     clock_silent_noise\n", "")
    t = cut(t, "; ------------------------------------------------------- rhythm boundary\n", "; An operator's increment for this block")
    t = swap(t, "        jset    #0,x:rhythm_on,rhythm_boundary\n", "")
    t = cut(t, "try_events:\n", "try_stream_start:\n")
    t = swap(t, "        jne     try_events\n", "        jne     try_stream_start\n")
    t = cut(t, "; 192 samples, each 16 bits", "; Wait for the transmitter to leave the half")
    t = cut(t, "noise_pending:  ds", "render_ahead:   ds")
    # no long instruction: the host's words come from an interrupt
    a, b = t.index("clear_mix:\n"), t.index("clear_mix_done:\n")
    t = t[:a] + """clear_mix:
        move    #MIX_RING,r5
        clr     a
        do      x:span_frames,clear_mix_done
        move    a,y:(r5)+
""" + t[b:]
    # the channels in one pass, each operator's samples right behind its envelope: rt/falcon/synth.asm.
    # Their stages, loaders and modes go, op_boundary and op_inside stay for what is rare
    t = cut(t, "stage_mod_plain:\n", "op_boundary:\n", synth["HOT"] + synth["SLOW"])
    t = cut(t, "ob_total:\n", "ob_keyed:\n", synth["TAIL"])
    s, e = t.index("trigger_record:\n"), t.index("op_inside:\n")
    t = t[:s] + t[s:e].replace("(r5)", "(r2)") + t[e:]
    t = cut(t, "render_channels:\n", "clear_mix:\n")
    t = cut(t, "bb_operators:\n", "; ------------------------------------------------------------ one block", "bb_operators:\n        jmp     synth_channels\n\n")
    t = swap(t, "        jsr     block_boundary\n        jsr     clear_mix\n        jsr     render_channels\n", "        jsr     clear_mix\n        jsr     block_boundary\n")
    t = swap(t, "        move    #>ATTACK_DONE,a\n", synth["START"] + "        move    #>ATTACK_DONE,a\n")
    t = swap(t, "render_rt:      ds", "k_3ff:          ds")
    t = swap(t, "render_op:      ds", "k_200:          ds")
    # the stream: periods come by interrupt, and the faces get what time is left
    t = swap(t, "STREAM_EVENT_BASE equ   $2000 ", f"EVENTS_SWAP     equ     ${2 * EVENTS:04x}\nSTREAM_EVENT_BASE equ   $1c00 ")
    t = swap(t, "        movep   #$3000,x:m_ipr ", "        movep   #$2c00,x:m_ipr ")
    t = cut(t, "        move    #>1,a\n        move    a1,x:tracking\n        jsr     host_ack\n", "        move    x:current_events,a\n        move    #>$1000,x0\n        eor     x0,a\n        move    a1,x:current_events\n        move    a1,x:event_read\n", """        move    #>1,a
        move    a1,x:tracking
        move    a1,x:render_ahead
        jsr     faces_open
        jsr     host_ack
        bset    #0,x:m_hcr
        bset    #1,x:m_hcr
        bset    #4,x:m_hcr

refill_pending:
        jset    #M_STOP_BIT,x:stopped,command_stream_stop
        jsr     track_halves
        jsr     early_receive
        move    x:early_state,a
        tst     a
        jeq     refill_pending
""")
    t = swap(t, "        move    x:current_events,a\n        move    #>$1000,x0\n        eor     x0,a\n        move    a1,x:current_events\n", "        move    x:current_events,a\n        move    #>EVENTS_SWAP,x0\n        eor     x0,a\n        move    a1,x:current_events\n")
    t = swap(t, "        move    a1,x:early_state\n        jmp     refill_render\n", """        move    a1,x:early_state
        bset    #4,x:m_hcr
        jsr     render_period
        jmp     refill_pending
""")
    t = cut(t, "early_receive:\n", "; Expand staged samples only at promotion", "early_receive:\n        jmp     faces_slice\n\n")
    t = cut(t, "command_status:\n", "command_stream_stop:\n")
    t = cut(t, "command_stream_stop:\n", "; ----------------------------------------------------- transmitter tracking", """command_stream_stop:
        movep   #0,x:m_hcr
        movep   #0,x:m_crb
        clr     a
        move    a1,x:tracking
        move    #>-1,m4
        move    #>-1,m6
        movep   a1,x:m_tx
        jmp     command_loop

""")
    # a block of the synthesiser's can wait as long as there are 18 ms of sound: the faces go first
    t = swap(t, "sw_free:\n        rts\n", """sw_free:
        move    r6,x0
        move    x:out_pointer,a
        sub     x0,a      #>SSI_RING_WORDS,x0
        jgt     sw_ahead
        add     x0,a
sw_ahead:
        move    #>FACES_RESERVE,x0
        cmp     x0,a      x:fifo_in,x0
        jlt     sw_go
        move    x0,x:fifo_was
        jsr     early_receive
        jsr     track_halves
        move    x:fifo_was,x0
        move    x:fifo_in,a
        cmp     x0,a                    ; nothing to do, or the host has to read first
        jne     sw_free
sw_go:
        rts
""")
    # and ours
    t = swap(t, "; ------------------------------------------------------------ entry vectors\n", synth["EQU"] + equs + "\n; ------------------------------------------------------------ entry vectors\n")
    t = swap(t, "        jsr     ssi_tx_exception\n", """        jsr     ssi_tx_exception
        org     p:$0020
        jsr     face_message
        org     p:$0022
        movep   y:(r4)+,x:m_htx
        nop
""")
    t = swap(t, "hot_code_end:\n", hot + "\nhot_code_end:\n")
    i = t.rindex("        end")
    return t[:i] + "        org     p:$0a80\n" + synth["COLD"] + cold + "\n        end\n"


def lod():
    """Assembled, if a source is newer: the .LOD's path."""
    OUT.mkdir(parents=True, exist_ok=True)
    made = OUT / "FACES.LOD"
    if made.exists() and made.stat().st_mtime > max(f.stat().st_mtime for f in (SRC / "oplrt.asm", HERE / "rt/falcon/faces.asm", HERE / "rt/falcon/synth.asm", HERE / "dsp.py")):
        return made
    for f in FILES:
        shutil.copy(SRC / f, OUT / f)
    (OUT / "FACES.ASM").write_text(source(), newline="\r\n")
    (OUT / "BUILD.BAT").write_text("@ECHO OFF\nASM56000.EXE -q -a -bFACES.CLD -z -lFACES.LST FACES.ASM\nCLDLOD.EXE FACES.CLD > FACES.LOD\nEXIT\n", newline="\r\n")
    for f in ("FACES.CLD", "FACES.LOD", "FACES.LST"):
        (OUT / f).unlink(missing_ok=True)
    subprocess.run([DOSBOX, "--noprimaryconf", "--set", "output=texture", str(OUT / "BUILD.BAT")], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
    lst = (OUT / "FACES.LST").read_text(errors="replace") if (OUT / "FACES.LST").exists() else ""
    if not re.search(r"^0 +Errors", lst, re.M) or not re.search(r"^0 +Warnings", lst, re.M):
        made.unlink(missing_ok=True)
        said = [l for l in lst.splitlines() if re.match(r"\*\*\*\* ", l)]
        raise SystemExit("FACES.ASM does not assemble: build/translate/dsp/FACES.LST\n" + "\n".join(said[:40]))
    os.utime(made)                      # DOSBox's clock can be ahead of ours
    return made


def stage2():
    spec = importlib.util.spec_from_file_location("stage2", OPL2 / "tools/generate_dsp_stage2.py")
    m = importlib.util.module_from_spec(spec)
    import sys
    sys.modules["stage2"] = m
    spec.loader.exec_module(m)
    return m


def program():
    m = stage2()
    sections, entry = m.parse_lod(lod())
    sections = m.merge_sections(sections)
    for s in sections:
        assert any(a <= s.address and s.limit <= b for a, b in LIMITS), f"P:${s.address:04x}-${s.limit - 1:04x} lies where something else is"
    return {(s.space, s.address): s.words for s in sections}


def symbols():
    """The listing's labels: {name: address}."""
    lod()
    o, wait = {}, []
    for l in (OUT / "FACES.LST").read_text(errors="replace").splitlines():
        if m := re.match(r"^\d+(?::\d+)? +(\w+):\s*(;.*)?$", l):
            wait.append(m.group(1))
        elif m := re.match(r"^\d+(?::\d+)? +([XYPL]):([0-9A-F]{4})\b *(?:[0-9A-F]{6})? *(?:(\w+):? +ds\b)?", l):
            for w in wait + ([m.group(3)] if m.group(3) else []):
                o[w] = int(m.group(2), 16)
            wait = []
    return o


def tables():
    recip = [0, 0, 0x7FFFFF, 0x7FFFFF]
    for n in range(2, 209):
        q = (1 << 46) // n
        recip += [q >> 23, q & 0x7FFFFF]
    utab = [page + 32 + 64 * c for page in (0x3000, 0x2000, 0x1000) for at, wide in ((0, 63), (0, 31), (32, 31)) for c in (at + (u & wide) for u in range(-32, 32))]
    lights = []
    for odd in (0, 1):
        for h in range(32):
            a, b = (0x2000 + 256 * (x >> 1) for x in (h + odd, h + 1 - odd))
            lights += [a, b - a & 0xFFFFFF]
    return [(0x0640, recip), (0x0840, utab), (0x0380, lights)]


def image():
    """What the host boots, as oplrt_image.i has it: F030OPL2's loader and this program."""
    m = stage2()
    old = (SRC / "oplrt_image.i").read_text()
    head, rest = old.split("dsp_program_image:\n")
    sections, entry = m.parse_lod(lod())
    sections = m.merge_sections(sections)
    assert entry == 0 and all(s.space == "P" and (s.limit <= m.LOADER_FIRST or s.address >= m.LOADER_LIMIT) for s in sections)
    stream = [m.STAGE2_MAGIC, len(sections)] + [w for s in sections for w in (s.address, len(s.words), *s.words)]
    head = re.sub(r"(DSP_STAGE2_TRANSFER_WORDS equ) \d+", rf"\1 {len(stream)}", head)
    return head + "dsp_program_image:\n" + "\n".join(m.format_values("dc.l", stream, 8, 4)) + "\n"


def data(b):
    """OPLDATA.BIN with our tables, and without what this program has no room or use for."""
    code = [(a, a + len(w)) for (s, a), w in program().items()]
    taken = {0: [(0x0640, 0x0880), (0x0F00, 0x1000), (0x1C00, 0x4000)], 1: [(0x0200, 0x0400), (0x0640, 0x0A80), *code, (0x2000, 0x4000)]}
    magic, n = struct.unpack_from(">2I", b)
    assert magic == 0x4F504C52
    at, out = 8, []
    for _ in range(n):
        space, a, k = struct.unpack_from(">3I", b, at)
        w = struct.unpack_from(f">{k}I", b, at + 12)
        at += 12 + 4 * k
        inside = [x for x, y in taken[space] if a < y and a + k > x]
        if inside:              # the records of eighteen operators, the rest is for thirty-six
            w = w[:max(0, min(inside) - a)]
        if w:
            out.append((space, a, w))
    assert at == len(b)
    out += [(1, a, w) for a, w in tables()]
    return struct.pack(">2I", magic, len(out)) + b"".join(struct.pack(f">3I{len(w)}I", s, a, len(w), *w) for s, a, w in out)


def objects(out):
    """Hatari's DSP core and pc/dsp56.c, compiled."""
    inc = ["-I", str(HATARI / "build-ucrt64")] + [x for d in ("includes", "debug", "falcon", "cpu") for x in ("-I", str(HATARI / "src" / d))]
    o = []
    for s in [HATARI / f"src/falcon/{f}.c" for f in ("dsp_core", "dsp_cpu", "dsp_disasm")] + [HERE / "pc/dsp56.c"]:
        x = Path(out) / (s.stem + ".o")
        if not x.exists() or x.stat().st_mtime < s.stat().st_mtime:
            x.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run(["gcc", "-O2", "-w", "-DHAVE_CONFIG_H", *inc, "-c", "-o", str(x), str(s)], check=True)
        o.append(x)
    return o


class Core:
    """The DSP with the program in its memory, started, and the synthesiser's stream going."""

    def __init__(self, stream=True):
        o = objects(ROOT / "build/pc/dsp")
        dll = ROOT / "build/pc/dsp/dsp56.dll"
        if not dll.exists() or any(x.stat().st_mtime > dll.stat().st_mtime for x in o):
            subprocess.run(["gcc", "-shared", "-static-libgcc", "-o", str(dll), *map(str, o), "-lm"], check=True)
        self.lib = L = C.CDLL(str(dll))
        L.d5_run.argtypes = [C.c_int64]
        L.d5_open()
        for (s, a), w in program().items():
            self.poke("XYP".index(s), a, w)
        for a, w in tables():
            self.poke(1, a, w)
        self.sym = symbols()
        L.d5_run(200000)
        if stream:
            self.send([0x090000])
            assert L.d5_reply() == 0, self.error()

    def var(self, name, t=C.c_uint32):
        return t.in_dll(self.lib, name).value

    def error(self):
        return f"{C.string_at(C.addressof((C.c_char * 256).in_dll(self.lib, 'd5_err'))).decode()} pc {self.lib.d5_pc():04x} missed {self.var('d5_missed')}" \
            + (" after " + " ".join(f"{x:x}" for x in (C.c_uint16 * 64).in_dll(self.lib, "d5_miss")) if self.var("d5_missed") else "")

    def poke(self, s, a, words):
        for k, w in enumerate(words):
            self.lib.d5_poke(s, a + k, w)

    def peek(self, s, a, n=1):
        return [self.lib.d5_peek(s, a + k) for k in range(n)]

    def run(self, clocks):
        self.lib.d5_run(clocks)

    def send(self, words, clocks=24):
        assert self.lib.d5_send((C.c_uint32 * len(words))(*(w & 0xFFFFFF for w in words)), len(words), clocks) == 0, self.error()


if __name__ == "__main__":
    for (s, a), w in program().items():
        print(f"{s}:${a:04x}-${a + len(w) - 1:04x}  {len(w)} words")
