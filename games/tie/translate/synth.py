"""The synthesizer in the DSP beside F030OPL2's host reference, sample by sample: translate/rt/falcon/synth.asm in the DSP
of the neighbouring Hatari, with the flight's program there, too.

    python translate/synth.py                   random register writes, and the game's own music
    python translate/synth.py flight            the same while the DSP draws the recorded flights (work/flight_dsp.py)
    python translate/synth.py listen NAME       the game's music as a .WAV, as the DSP makes it

The game's music: what its driver writes in the lockstep's reference, kept in build/pc/music.bin.
Target artefact: no DOS counterpart.
"""
import ctypes as C
import functools
import os
import random
import re
import struct
import subprocess
import sys
import wave
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent / "work")]
import flight_dsp
import opl
import ship_dsp as dsp

OUT = HERE.parent / "build/pc/synth"
ENV = dict(os.environ, PATH="C:/msys64/ucrt64/bin" + os.pathsep + os.environ["PATH"])
MUSIC = HERE.parent / "build/pc/music.bin"
RATE = 49169.92


def reference():
    exe, src = OUT / "opl.exe", HERE / "pc/opl.cpp"
    if not exe.exists() or exe.stat().st_mtime < src.stat().st_mtime:
        OUT.mkdir(parents=True, exist_ok=True)
        subprocess.run([opl.GXX, "-O2", "-static", "-I", str(opl.OPL2 / "tools/opl"), "-o", str(exe), str(src)], check=True, env=ENV)
    return exe


def periods(name, writes, events=opl.EVENTS):
    """What the DSP gets and has to give for these register writes: (sample, register, value)."""
    exe, w, to = reference(), OUT / f"{name}.writes", OUT / f"{name}.periods"
    w.write_bytes(b"".join(struct.pack("<3i", *x) for x in writes))
    said = subprocess.run([str(exe), str(w), str(to), str(events)], check=True, capture_output=True, text=True, env=ENV).stdout
    return to, said.strip()


@functools.cache
def program(big):
    """The flight's program with the synthesizer, as the game has them in the DSP."""
    flight_dsp.build(big, 1)
    to = OUT / f"both{big}.bin"
    data = (dsp.OUT / f"{'flight6' if big else 'flight'}s.bin").read_bytes() + opl.blocks()
    if not to.exists() or to.read_bytes() != data:
        to.write_bytes(data)
    return to


def writes(seed, n=300):
    """A player who does not know what he does, with real notes among it."""
    r, w, held, now = random.Random(seed), [], {}, 0
    regs = [1, 8, 0xBD] + [b + o for b in (0x20, 0x40, 0x60, 0x80, 0xE0) for o in range(24)] + [b + o for b in (0xA0, 0xB0, 0xC0) for o in range(9)] * (1 + seed % 4 * 3)
    for _ in range(n):
        for f in sorted(r.choice((0, 767, r.randrange(768), r.randrange(4) * 97)) for _ in range(r.choice((0, 1, 5, 30)) if seed % 5 else r.choice((0, 40, 200)))):
            g = r.choice(regs)
            v = held.get(g, 0) ^ 32 if g >> 4 == 11 and r.random() < .5 else r.randrange(256)
            if g == 0xBD:
                v &= 0xC0                       # no drums of its own: the game's driver has none
            if r.random() < (seed % 3) / 4 and g & 0xF0 in (0x40, 0x60, 0x80):
                v &= 0x3F
            held[g] = v
            w.append((now + f, g, v))
        now += 768
    return w


def record(events=3000000):
    """The opening's music in the reference PC, and that of the first room."""
    import lock

    L = lock.Lock("music", "/trebla /320", sound=1)
    L.start()
    at = 0
    try:
        while at < events:
            L.go(50000)
            at += 50000
    except lock.Ended:
        pass
    n = C.c_uint32.in_dll(L.lib, "opl_n").value
    tick, log = (C.c_uint32 * n).in_dll(L.lib, "opl_tick"), (C.c_uint16 * n).in_dll(L.lib, "opl_log")
    MUSIC.write_bytes(b"".join(struct.pack("<3i", round(t * RATE / 250), v >> 8, v & 255) for t, v in zip(tick, log)))


def music():
    if not MUSIC.exists():
        record()
    w = list(struct.iter_unpack("<3i", MUSIC.read_bytes()))
    first = w[0][0]
    w = [(t - first, g, v) for t, g, v in w if g not in (2, 3, 4)]
    assert not [x for x in w if x[1] == 0xBD and x[2] & 0x20], "the game has drums"
    return w


def alone(name, w, big=1):
    to, said = periods(name, w)
    empty = OUT / "empty.bin"
    empty.write_bytes(b"")
    r = subprocess.run([str(dsp.bench("flight56")), str(program(big)), str(empty), "34", "26", str(OUT / f"{name}.profile")], env=dict(ENV, FLIGHT56_SOUND=str(to)), capture_output=True, text=True)
    lines = (r.stdout + r.stderr).splitlines()
    return name, r.returncode, [said] + lines[:-1] if r.returncode < 2 else lines


def main():
    what = sys.argv[1] if len(sys.argv) > 1 else "check"
    OUT.mkdir(parents=True, exist_ok=True)
    reference(), dsp.bench("flight56"), program(0), program(1)
    if what == "listen":
        to, said = periods("music", music())
        b = to.read_bytes()
        w, at, out = struct.unpack(f"<{len(b) // 4}I", b), 0, []
        while at < len(w):
            at += 1 + 2 * w[at]
            out += w[at:at + 384]
            at += 384
        with wave.open(sys.argv[2], "wb") as f:
            f.setparams((1, 2, round(RATE / 2), 0, "NONE", ""))
            f.writeframes(b"".join(struct.pack("<H", v & 0xFFFF) for v in out))
        return 0
    bad = 0
    if what == "check":
        jobs = [(f"seed{s}", writes(s), s & 1) for s in range(12)] + [("music", music(), 1)]
        with ThreadPoolExecutor(6) as pool:
            for name, code, lines in pool.map(lambda j: alone(*j), jobs):
                bad += code != 0
                print(f"{name}: {'; '.join(lines)}", flush=True)
        return bad != 0
    sound, said = periods("music", music())
    for big in {"flight320": (0,), "flight640": (1,)}.get(what, (0, 1)):
        names = sorted(f.stem for f in (HERE.parent / "build/dos" / ("flight640" if big else "flight")).glob("*.mem"))
        env = dict(os.environ, BIG=str(big), SOUND="1", FLIGHT56_SOUND=str(sound), FLIGHT56_PROGRAM=str(program(1 - big)),
                   FLIGHT56_NEXT=str(dsp.OUT / f"{'flight6' if big else 'flight'}s.bin"))         # it has been the other one before
        r = subprocess.run([sys.executable, str(HERE.parent / "work/flight_dsp.py"), "check", *(names if len(sys.argv) < 3 else sys.argv[2:])], env=env, capture_output=True, text=True)
        bad += r.returncode != 0
        print(r.stdout + r.stderr)
    return bad != 0


if __name__ == "__main__":
    sys.exit(main())
