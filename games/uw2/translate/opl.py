"""The DSP's Ad Lib synthesiser for the Falcon build, from the neighbouring checkout of F030OPL2.

    source()            its register decoder and stream host as source, to go into the program,
                        and the space it needs
    image(path)         OPLDATA.BIN, the tables the synthesiser starts with
    python translate/opl.py check [LOG...]     our part of the decoder against theirs

F030OPL2 is GPL-3.0 and stays where it is: nothing of it is copied into this repository.
Target artefact: no DOS counterpart.
"""
import os
import random
import re
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OPL2 = Path(os.environ.get("OPL2_ROOT", ROOT.parents[2] / "F030OPL2"))
M68K = OPL2 / "tools/opl/m68k"
TICKS = 256                 # opl_host_clock is called so often a second
EVENTS = 1024               # register writes that may wait


def swap(t, old, new):
    assert t.count(old) == 1, (t.count(old), old)
    return t.replace(old, new)


SERVICE = """opl_host_service
        tst.w   opl_host_running
        beq.s   .ret
        btst    #4,DSP_HOST_ISR                 ; HF3
        beq.s   .ret
        tst.b   faces_busy                      ; a message to the DSP is under way: right after it
        bne.s   .late
        bset    #0,opl_busy                     ; a tick meanwhile leaves the DSP and the registers alone
        bne.s   .ret
        move.w  sr,-(sp)
        move.w  #$2500,sr                       ; this can take longer than a byte of the keyboard waits, 1.3 ms
        move.l  clock_frames,clock_taken
        bsr     payload
        move.w  (sp)+,sr
        sf      opl_busy
.ret
        rts
.late
        st      faces_late
        rts

"""
WRITE = """opl_host_write
        st      opl_busy                        ; as above: a tick leaves the registers alone, and the keyboard may come
        move.w  sr,-(sp)
        move.w  #$2500,sr
        moveq   #0,d2
        move.b  d1,d2                           ; value
        moveq   #0,d1
        move.b  d0,d1                           ; register
        move.l  clock_frames,d0
        cmpi.l  #PERIOD_FRAMES-1,d0
        bls.s   .in
        move.l  #PERIOD_FRAMES-1,d0
.in
        add.l   next_start,d0
        bsr     opl_dec_write
        move.w  (sp)+,sr
        sf      opl_busy
        rts

"""
EVENT = """        lea     DSP_HOST_ISR.w,a0
        bra.s   .event_next
.event
        btst    #1,(a0)
        beq.s   .event
        move.l  (a1)+,2(a0)
.event_next
        dbra    d3,.event
"""
HEADER = """        ori.l   #$20000,d0                      ; M_PERIOD
        cmp.w   #DAC_PLAYING,fx_state
        bne.s   .fm_alone
        ori.w   #$8000,d0
.fm_alone
        bsr     send
"""


def decoder(ours=True):
    """Its register decoder; with ours, the busy half is rt/falcon/dec.s."""
    dec = swap((M68K / "opldec.s").read_text(), "MAX_EVENTS      equ     3072", f"MAX_EVENTS      equ     {EVENTS}")
    # what did not fit into the period before is due at once
    dec = swap(dec, "        sub.l   d6,d0\n        moveq   #12,d1\n", "        sub.l   d6,d0\n        bpl.s   .in_time\n        moveq   #0,d0\n.in_time\n        moveq   #12,d1\n")
    if ours:
        # our own flush and updates, rt/falcon/dec.s
        own = dict(re.findall(r"^;([A-Z]+)\n(.*?)(?=^;[A-Z]+\n|\Z)", (ROOT / "translate/rt/falcon/dec.s").read_text(), re.M | re.S))
        for part, a, b in (("WRITE", "\nopl_dec_write\n", "\nw_none\n"), ("FLUSH", "\n; Every marked word, operator by operator in index order.\n", "\n; emitChannel(index"),
                           ("EMIT", "\n; One event at the current frame:", "\n; Pipeline::takePeriod's selection")):
            assert dec.count(a) == 1 == dec.count(b), part
            dec = dec[:dec.index(a) + 1] + own[part] + dec[dec.index(b):]
        dec = swap(dec, "S_SIZE          equ     S_FRESH+4\n", "S_IMAGE         equ     S_FRESH+4               ; what the registers hold\nS_SIZE          equ     S_IMAGE+256\n"
                   "K_INC           equ     24                      ; in a record's shadow, where the DSP has nothing: what\nK_RATE          equ     25                      ; the steps and the rates came from\n")
    return dec


def source():
    """Both files with names that cannot meet ours: (code and data, space for variables)."""
    import dsp

    code, space = [], []
    host = (M68K / "oplhost.s").read_text()
    host = swap(host, "OPL_HOST_CLOCK_FRAMES equ 246", f"OPL_HOST_CLOCK_FRAMES equ {round(49169.92 / TICKS)}")
    host = swap(host, "MAX_EVENTS      equ     2048", f"MAX_EVENTS      equ     {EVENTS}")
    # our program for the DSP takes a period whenever it shows that it wants one, without an answer:
    # rt/falcon/faces.asm.  The samples come from rt/falcon/ail.s
    a, b = host.index("\nopl_host_service\n") + 1, host.index("; The payload of the period at next_start")
    host = host[:a] + SERVICE + host[b:]
    a, b = host.index("\nopl_host_write\n") + 1, host.index("\nopl_host_clock\n") + 1
    host = host[:a] + WRITE + host[b:]      # changes d0-d2 d6-d7 a0-a1
    a, b = host.index("        bra.s   .event_next\n"), host.index("        ; the PCM: the hook fills")
    host = host[:a] + EVENT + host[b:]
    host = swap(host, "        move.l  #MAX_EVENTS,d2\n", f"        move.l  #{dsp.EVENTS},d2\n")
    host = swap(host, "        bsr     send                            ; the count\n", HEADER)
    a, b = host.index("        ; the PCM: the hook fills"), host.index("\n.advance\n") + 1
    host = host[:a] + "        jsr     dig_send\n" + host[b:]
    a, b = host.index("        ; finish a refill in flight, then stop\n"), host.index("\n.released\n") + 1
    host = host[:a] + "        move.l  #$200000,d0                     ; M_STOP\n        bsr     send\n" + host[b:]
    host = swap(host, "        clr.l   clock_frames\n        addq.l  #1,opl_host_periods\n", "        move.l  clock_taken,d0\n        sub.l   d0,clock_frames\n        addq.l  #1,opl_host_periods\n")
    host = swap(host, "clock_frames    ds.l    1\n", "clock_frames    ds.l    1\nclock_taken     ds.l    1\n")
    inc = (OPL2 / "src/m68k/xbios.i").read_text()
    host = swap(host, '        include "xbios.i"\n', inc)
    host = swap(host, '        include "oplrt_image.i"\n', dsp.image())
    for tag, t in (("OH_", host), ("OD_", decoder())):
        names = {m for m in re.findall(r"^([A-Za-z_]\w*)", t, re.M) if not m.startswith("opl_")}
        t = re.sub(r"(?<![\w.\"])(" + "|".join(sorted(names, key=len, reverse=True)) + r")(?!\w)", lambda m: tag + m.group(1), t)
        to = code
        for l in t.splitlines():
            w = l.split(";")[0].split()
            if w and not l[:1].strip() and w[0] in ("global", "xref", "end", "text", "data", "bss", "even", "section"):
                if w[0] == "bss":
                    to = space
                if w[0] in ("text", "data"):
                    to = code
                if w[0] in ("text", "data", "bss"):
                    to.append("        cnop    0,4")
                if w[0] == "even":
                    to.append("        even")
                continue
            to.append(l)
    return code, space


def image(path):
    """The upload image, made by F030OPL2's own tool, and our tables."""
    import dsp

    src = OPL2 / "tools/opl/opl-upload-image.cpp"
    exe = ROOT / "build/translate/opl-upload-image.exe"
    if not exe.exists() or exe.stat().st_mtime < src.stat().st_mtime:
        exe.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["g++", "-std=c++17", "-O1", "-static", "-I", str(OPL2 / "tools/opl"), "-o", str(exe), str(src)], check=True)
    subprocess.run([str(exe), str(path)], check=True)
    Path(path).write_bytes(dsp.data(Path(path).read_bytes()))


def check(seeds=40, logs=()):
    """Our decoder beside F030OPL2's: the same events for the same register writes (pc/dec.c)."""
    import build

    out, mus = ROOT / "build/translate", ROOT / "build/pc/musashi"
    exe = out / "dec.exe"
    objs = [ROOT / "build/pc" / o for o in ("m68kcpu.o", "m68kops.o", "softfloat.o")]
    subprocess.run(["gcc", "-O2", "-I", str(mus), "-o", str(exe), str(ROOT / "translate/pc/dec.c"), *map(str, objs), "-lm"], check=True)
    for k, name in enumerate(("theirs", "ours")):
        s = out / f"dec_{name}.s"
        head = f" org ${(0x20000, 0x120000)[k]:x}\n dc.l opl_dec_begin,opl_dec_write,opl_dec_take,opl_dec_overflow,wire\n"
        body = [l for l in decoder(k).splitlines() if not re.match(r"\s+(global|xref|end|bss|text)\b", l)]
        s.write_text(head + "\n".join(body) + "\n even\nwire ds.l 2048\n")
        subprocess.run([str(build.VASM), "-quiet", "-Fbin", "-m68030", "-o", str(s.with_suffix(".bin")), str(s)], check=True)

    def one(what, w):
        f = out / "dec_writes.bin"
        f.write_bytes(b"".join(struct.pack("<3i", *x) for x in w))
        r = subprocess.run([str(exe), str(out / "dec_theirs.bin"), str(out / "dec_ours.bin"), str(f)], capture_output=True, text=True)
        print(what, r.stdout.strip(), flush=True)
        if r.returncode:
            raise SystemExit(1)

    for seed in range(seeds):
        r = random.Random(seed)
        regs = [1, 8, 0xBD] + [b + o for b in (0x20, 0x40, 0x60, 0x80, 0xE0) for o in range(24)] + [b + o for b in (0xA0, 0xB0, 0xC0) for o in range(10)] * (1 + seed % 4 * 3)
        w, held, now = [], {}, 0
        for period in range(400):
            n = r.choice((0, 1, 5, 30, 90)) if seed % 5 else r.choice((0, 200, 700))
            for f in sorted(r.choice((0, 767, r.randrange(768), r.randrange(4) * 97)) for _ in range(n)):
                g = r.choice(regs)
                v = held.get(g, 0) if r.random() < .2 else held.get(g, 0) ^ 32 if g >> 4 == 11 and r.random() < .5 else r.randrange(256)
                if r.random() < (seed % 3) / 4 and g & 0xF0 in (0x40, 0x60, 0x80):
                    v &= 0x3F
                held[g] = v
                w.append((now + f, g, v))
            w.append((now, -1, 0))
            now += 768
        one(f"seed {seed}:", w)
    for f in logs:                              # what the game wrote: DOS clocks, register << 8 | value
        t = struct.iter_unpack("<QI", Path(f).read_bytes())
        w, now = [], 0
        for frame, v in t:
            while frame >= now + 768:
                w.append((now, -1, 0))
                now += 768
            w.append((frame, v >> 8, v & 255))
        one(Path(f).name + ":", w + [(now, -1, 0), (now + 768, -1, 0)])


if __name__ == "__main__" and sys.argv[1:2] == ["check"]:
    check(logs=sys.argv[2:])
elif __name__ == "__main__":
    c, s = source()
    print(len(c), "lines,", len(s), "of variables")
    image(ROOT / "build/translate/OPLDATA.BIN")
    print((ROOT / "build/translate/OPLDATA.BIN").stat().st_size, "bytes of tables")
