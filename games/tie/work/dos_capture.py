#!/usr/bin/env python3
"""Record what the original draws, one record for every picture it presents.

    python work/dos_capture.py logo            the LucasArts logo, logo_f
    python work/dos_capture.py logo --times    how long its film frames take

The game runs in DOSBox Staging (work/dos_oracle.py).  It is stopped at
0x9FFEC, the end of each step of the present routine 0x9FDC0: one step for a
plain frame, 16 or more for a frame with a transition.  A record holds the
320x200 screen as the VGA has it, the 256 colours last written
to the DAC, the film's frame, the step within it and the game's 250 Hz clock.
The clock stands still while the harness reads.

The result goes to build/dos/capture/<film>.bin and .json.  It is a capture of
the original: local evidence, never committed.
"""
import argparse, json, sys, time, zlib
from pathlib import Path
import dos_oracle as dos
import lin

OUT = dos.ROOT / "build/dos/capture"
PRESENTED, FRAME_DONE = 0x9FFEC, 0x9F48B
FILM, SHADOW, RATE, HEAP = 0xF64A8, 0xD2C58, 0xD2B82, 0xD2F84
FILMS = {"logo": "logo_f"}


def pointer(b, handle):
    """0x8BA84: a memory handle to its address in the guest."""
    g, heap = b.g, b.u32(HEAP)
    first = g.u32(heap + (handle >> 12) * 16)
    return first + g.u32(g.u32(heap + 0x102) + ((handle & 0xFFF) - 1) * 8)


def times(film, port, seconds):
    """The game's ticks from the end of one film frame to the end of the next,
    with nothing stopped in between."""
    work = dos.prepare(f"times-{film}")
    _, g = dos.start(work, port=port)
    out = []
    try:
        code, dat = dos.loaded(g, lin.MEM)
        b = dos.Stops(g, code, dat, lin.MEM)
        b.set(FRAME_DONE)
        end = time.time() + seconds
        while time.time() < end and b.wait(10):
            at = b.u32(FILM)
            name = g.read(at + 4, 8).split(b"\0")[0].decode("latin1") if at else ""
            if name == FILMS[film]:
                out.append((g.u16(at + 0x2E) - 1, b.clock))
            elif out:
                break
            b.go()
    finally:
        dos.stop(work)
    return [(f, c - p) for (_, p), (f, c) in zip(out, out[1:])]


def record(b):
    g, c = b.g, b.cpu
    film = b.u32(FILM)
    shadow = pointer(b, g.u16(b.u32(SHADOW) + 0x10))
    return dict(name=g.read(film + 4, 8).split(b"\0")[0].decode("latin1") if film else "",
                frame=g.u16(film + 0x2E) if film else -1, step=c["ebp"],
                clock=b.clock, rate=b.u16(RATE)), \
        g.read(0xA0000, 64000) + g.read(shadow, 768)


def capture(film, port, seconds):
    work = dos.prepare(f"capture-{film}")
    _, g = dos.start(work, port=port)
    index, data, begun = [], [], False
    try:
        code, dat = dos.loaded(g, lin.MEM)
        b = dos.Stops(g, code, dat, lin.MEM)
        b.set(PRESENTED)
        end = time.time() + seconds
        while time.time() < end and b.wait(10):
            r, d = record(b)
            if r["name"] == FILMS[film]:
                begun = True
                index.append(r); data.append(d)
            elif begun:
                break
            b.go()
    finally:
        dos.stop(work)
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{film}.json").write_text(json.dumps(index))
    (OUT / f"{film}.bin").write_bytes(zlib.compress(b"".join(data), 6))
    return index


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film", choices=FILMS)
    ap.add_argument("--port", type=int, default=8093)
    ap.add_argument("--seconds", type=float, default=60)
    ap.add_argument("--times", action="store_true", help="only how long the film frames take")
    a = ap.parse_args()
    if a.times:
        r = times(a.film, a.port, a.seconds)
        print(" ".join(f"{f}:{n}" for f, n in r))
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / f"{a.film}.times.json").write_text(json.dumps(r))
        sys.exit(not r)
    t = time.time()
    r = capture(a.film, a.port, a.seconds)
    if not r:
        sys.exit("nothing was recorded")
    frames = [x["frame"] for x in r]
    print(f"{len(r)} pictures, film frames {min(frames)}..{max(frames)}, "
          f"rate {sorted(set(x['rate'] for x in r))}, {time.time() - t:.0f} s")
