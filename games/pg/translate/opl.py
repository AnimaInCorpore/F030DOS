"""The DSP's Ad Lib synthesizer for the Falcon build, from the neighbouring checkout of F030OPL2.

    source()            its register decoder and stream host as source, to go into the program,
                        and the space they need
    image(path)         OPLDATA.BIN, the tables that the synthesizer starts with

F030OPL2 is GPL-3.0 and stays where it is: of its source only the few lines stand here that this file looks for to put its own
in their place, and a program built with it is under that license.  Shape after games/uw2/translate/opl.py; here the DSP does nothing else, so its program is the
synthesizer's own.  The busy half of the decoder is that port's (its rt/falcon/dec.s; `python ../uw2/translate/opl.py
check` compares it with F030OPL2's, event by event).  Target artefact: no DOS counterpart.
"""
import importlib.util
import os
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OPL2 = Path(os.environ.get("OPL2_ROOT", ROOT.parents[2] / "F030OPL2"))
M68K = OPL2 / "tools/opl/m68k"
TICKS = 256                 # opl_host_clock is called so often a second (rt/falcon/host.s)
EVENTS = 2048               # events that may wait, and that a period may have: the DSP's room
UW2 = ROOT.parent / "uw2/translate/opl.py"

# A write is heard opl_delay frames after the time that it was due at, not the one it comes at: when all nine voices
# get new instruments in one interrupt, that takes the 68030 up to 60 ms, and still they begin together.  opl_stamp: that
# time, while the clock's interrupt is at work (host.s), else 0.  The keyboard's interrupt may come meanwhile; a tick
# of the clock leaves the registers alone, and what it could not do for the DSP is done at the end.
# Changes d0-d2 d6-d7 a0-a1.
WRITE = """opl_host_write
        st      opl_busy
        move.w  sr,-(sp)
        move.w  #$2500,sr
        moveq   #0,d2
        move.b  d1,d2                           ; value
        moveq   #0,d1
        move.b  d0,d1                           ; register
        move.l  opl_stamp,d0
        bne.s   .there
        move.l  opl_clock,d0
        add.l   opl_ahead,d0
.there
        cmp.l   opl_last,d0                     ; never before one that was there already
        bge.s   .after
        move.l  opl_last,d0
.after
        move.l  d0,opl_last
        bsr     opl_dec_write
        sf      opl_busy
        tst.b   opl_missed
        beq.s   .done
        jsr     opl_serve
.done
        move.w  (sp)+,sr
        rts

"""
# opl_clock counts the clock's ticks in frames; next_start + clock_frames is where the stream stands.  The DSP takes
# its periods when it has room, so that is right only on the average: opl_ahead follows it slowly.
FOLLOW = """        move.l  next_start,d0
        add.l   clock_frames,d0
        add.l   #OPL_DELAY,d0
        sub.l   opl_clock,d0
        sub.l   opl_ahead,d0                    ; so far off
        move.l  d0,d1
        bpl.s   .off
        neg.l   d1
.off
        cmp.l   #4*PERIOD_FRAMES,d1
        bhs.s   .jump                           ; at the start
        asr.l   #5,d0
.jump
        add.l   d0,opl_ahead
"""
# The DSP says READY and may then begin with the next period, which takes it milliseconds: it does not read before it is
# done.  So it gets the number of events and one word more, which stays in the port until it takes the number.  Then it
# stands there, and gets the rest at once: the port's interrupt tells (dsp in rt/falcon/host.s), or the next tick does.
READY = """        bsr     payload
        move.w  #ST_COUNT,state
.count
        moveq   #30,d0
.taken
        btst    #1,DSP_HOST_ISR                 ; TXDE: that word has gone
        dbne    d0,.taken
        beq.s   .done
        bsr     payload_rest
        move.w  #ST_SENT,state
        bra.s   .done
"""
AHEAD = "        move.l  #CMD_WRITE_X,d0\n        bsr     exchange\n" + "".join(f"        move.l  #{x},d0                         ; {y}\n        bsr     exchange\n" for x, y in ((0x96, "X:render_ahead"), (1, "one word"), (1, "on")))
REST = """        addi.l  #PERIOD_FRAMES,next_start
        move.l  clock_taken,d0
        sub.l   d0,clock_frames
        addq.l  #1,opl_host_periods
        move.l  d3,wire_count
        beq.s   .none
        move.l  wire,d0
        bra.s   .second
.none
        jsr     card_flag
.second
        bsr     send
""" + FOLLOW + """        movem.l (sp)+,d0-d3/a0-a1
        rts

payload_rest
        movem.l d0-d3/a0-a1,-(sp)
        move.l  wire_count,d3
        beq.s   .samples
        lea     wire+4,a1
        lea     DSP_HOST_ISR,a0
        add.l   d3,d3
        subq.l  #1,d3
        bra.s   .event_next
.event
        move.l  (a1)+,d0
.full
        btst    #1,(a0)
        beq.s   .full
        move.l  d0,2(a0)
.event_next
        dbra    d3,.event
        jsr     card_flag
        bsr     send
.samples
        jsr     card_send
        movem.l (sp)+,d0-d3/a0-a1
        rts

"""


def swap(t, old, new, n=1):
    assert t.count(old) == n, (t.count(old), old)
    return t.replace(old, new)


def decoder():
    s = importlib.util.spec_from_file_location("uw2_opl", UW2)
    m = importlib.util.module_from_spec(s)
    s.loader.exec_module(m)
    return swap(m.decoder(), f"MAX_EVENTS      equ     {m.EVENTS}", f"MAX_EVENTS      equ     {EVENTS}")


def source():
    """Both files with names that cannot meet ours: (code and data, space for variables)."""
    host, dec = (M68K / "oplhost.s").read_text(), decoder()
    host = swap(host, "OPL_HOST_CLOCK_FRAMES equ 246", f"OPL_HOST_CLOCK_FRAMES equ {round(49169.92 / TICKS)}")
    host = swap(host, "MAX_EVENTS      equ     2048", f"MAX_EVENTS      equ     {EVENTS}")
    a, b = host.index("\nopl_host_write\n") + 1, host.index("\nopl_host_clock\n") + 1
    host = host[:a] + WRITE + host[b:]
    # its service: the keyboard waits for 1.3 ms at most, the clock goes on meanwhile
    a, b = host.index("\nopl_host_service\n"), host.index("; The payload of the period at next_start")
    host = host[:a] + swap(host[a:b], "        ori.w   #$0700,sr\n", "        move.w  #$2500,sr\n") + host[b:]
    host = swap(host, "        move.l  next_start,d0\n        move.l  d0,d1\n", "        move.l  clock_frames,clock_taken\n        move.l  next_start,d0\n        move.l  d0,d1\n")
    host = swap(host, "clock_frames    ds.l    1\n", "clock_frames    ds.l    1\nclock_taken     ds.l    1\nwire_count      ds.l    1\n")
    host = swap(host, "ST_SENT         equ     2 ", "ST_COUNT        equ     3                       ; the number of events sent, waiting for the DSP to take it\nST_SENT         equ     2 ")
    host = swap(host, "        cmpi.w  #ST_SENT,d0\n", "        cmpi.w  #ST_COUNT,d0\n        beq.s   .count\n        cmpi.w  #ST_SENT,d0\n")
    host = swap(host, "        bsr     payload\n        move.w  #ST_SENT,state\n        bra.s   .done\n", READY)
    host = swap(host, "        bsr     payload\n.not_asked\n", "        bsr     payload\n        move.w  #ST_COUNT,state\n.not_asked\n        cmpi.w  #ST_COUNT,state\n        bne.s   .no_rest\n        bsr     payload_rest\n.no_rest\n")
    # up to a whole period ahead (its docs/speed-quality.md): a dense passage takes the DSP most of a period, and the 68030
    # answers at its next tick
    host = swap(host, "        move.l  #CMD_STREAM_START,d0\n", AHEAD + "        move.l  #CMD_STREAM_START,d0\n")
    # the events in one go; the samples: rt/falcon/sound.s sends them
    ask = "        move.l  #CMD_REFILL,DSP_HOST_DATA\n        move.w  #ST_ASKED,state\n"
    host = swap(host, ask, ask + "        jsr     card_make\n")                    # there is time now
    a, b = host.index("        lea     wire,a1\n        add.l   d3,d3\n"), host.index("; ---------------------------------------------------------------- the port")
    host = host[:a] + REST + host[b:]
    for f, at in ("xbios.i", OPL2 / "src/m68k/xbios.i"), ("oplrt_image.i", OPL2 / "tools/opl/dsp/oplrt_image.i"):
        host = swap(host, f'        include "{f}"\n', at.read_text())
    code, space = [], []
    for tag, t in (("OH_", host), ("OD_", dec)):
        names = {m for m in re.findall(r"^([A-Za-z_]\w*)", t, re.M) if not m.startswith("opl_")}
        t = re.sub(r"(?<![\w.\"])(" + "|".join(sorted(names, key=len, reverse=True)) + r")(?!\w)", lambda m: tag + m.group(1), t)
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


def image(path):
    """The upload image, made by F030OPL2's own tool."""
    src = OPL2 / "tools/opl/opl-upload-image.cpp"
    exe = ROOT / "build/translate/opl-upload-image.exe"
    if not exe.exists() or exe.stat().st_mtime < src.stat().st_mtime:
        from pcrun import GCC
        exe.parent.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ, PATH=str(Path(GCC).parent) + os.pathsep + os.environ["PATH"])
        subprocess.run([str(Path(GCC).with_name("g++.exe")) if os.name == "nt" else "g++", "-std=c++17", "-O1", "-static", "-I", str(OPL2 / "tools/opl"), "-o", str(exe), str(src)], check=True, env=env)
    subprocess.run([str(exe), str(path)], check=True)


if __name__ == "__main__":
    c, s = source()
    print(len(c), "lines,", len(s), "of variables")
    image(ROOT / "build/translate/OPLDATA.BIN")
    print((ROOT / "build/translate/OPLDATA.BIN").stat().st_size, "bytes of tables")
