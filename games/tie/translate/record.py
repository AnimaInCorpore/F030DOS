"""Record flights in 640 x 480 on the reference PC, as work/dos_flight.py does in DOSBox for 320 x 200.

    python translate/record.py MISSION[-ships|-fighters][-missiles] ...  [--frames N] [--every N]
    python translate/record.py all                                       several at once

Gives build/dos/flight640/NAME.json, .bin and .mem in the form of dos_flight.py: for each picture the notes of its hooks,
the flight's state and the screen, 640 x 480; for every Nth the whole memory.  The checks read them with BIG=1.
What the original does there it does by itself: only its frame buffer is one piece (flow.LINEAR).
NAME:N ends after N pictures: b1m1fm goes on with a view that the reference refuses.
Target artefact: no DOS counterpart.
"""
import argparse
import ctypes as C
import json
import os
import shutil
import struct
import subprocess
import sys
import time
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent / "work")]
import dos_flight as df
import pcrun
from pcrun import SHIFT

OUT = HERE.parent / "build/dos/flight640"
ALL = ("b1m3bm", "b8m6dm-ships", "b4m5gm-ships", "b13m5aw-ships", "b1m1fm-fighters-missiles:44", "b5m4aw-ships", "b7m4dw", "b9m1dw-fighters",
       "b11m1mw-ships-missiles", "b12m4mm-ships", "b3m2bm-ships", "hd3m")
REGS = dict(edi=7, esi=6, ebp=5, ebx=3, edx=2, ecx=1, eax=0)


class Bench:
    """What Pilot of dos_flight.py wants of the machine."""
    def __init__(self, pc):
        self.pc, self.g = pc, self

    def host(self, a):
        return a + SHIFT

    def read(self, a, n):
        return bytes(self.pc.mem[a:a + n])

    def write(self, a, b):
        self.pc.mem[a:a + len(b)] = b


def record(name, frames, every):
    mission, *how = name.split("-")
    close = next((x for x in how if x in ("ships", "fighters")), None)
    lib = pcrun.OUT / f"pc_record_{name}.dll"
    shutil.copyfile(pcrun.OUT / "pc.dll", lib)
    pc = pcrun.PC(f"record_{name}", f"/trebla /320 mission\\{mission}", lib=C.CDLL(str(lib)), vesa=2)
    b, mem, r = Bench(pc), pc.mem, pc.R.r
    kind = {"w": 2, "b": 1, "d": 4}

    def note(what):
        k, v = what.split()
        if k == "r":
            return r[REGS[v]]
        a, n = (r[0] + int(v, 16), 4) if k == "p" else (r[4] + int(v, 16), 4) if k == "s" else (int(v, 16) + SHIFT, kind[k])
        return int.from_bytes(mem[a:a + n], "little")

    hooks = {link + SHIFT: (df.IDS[n], what) for n, (link, what) in df.HOOKS.items()}
    steered, begin, drawn = (x + SHIFT for x in (df.STEERED, df.BEGIN, df.DRAWN))
    for k in range(200):                                    # the direct start, see dos_flight.py's SWITCH
        pc.poke(df.DIRECT, k < 100)
        pc.run(int(pc.ips.value / 50))
    for a in (*hooks, steered, begin, drawn):
        pc.brk[a] |= 128
    OUT.mkdir(parents=True, exist_ok=True)
    pilot, answer, log, index, at = df.Pilot(b, close, "missiles" in how), (0, 0, 0, 0), [], [], 0
    memory = df.Memory(OUT / f"{name}.mem")
    with (OUT / f"{name}.bin").open("wb") as f:
        while len(index) < frames:
            if pc.run(4 * 10**8) != 1:
                break                                       # the mission is over
            ip = pc.R.ip
            if ip in hooks:
                n, what = hooks[ip]
                v = [note(x) for x in what]
                log.append(struct.pack("<8I", n, *v, *[0] * (7 - len(v))))
            elif ip == steered:
                x, y, fire, key = answer
                for to, v in ((df.STICK_X, x), (df.STICK_Y, y), (df.BUTTONS, fire), (df.KEY, key)):
                    pc.poke(to, v & 0xFFFF)
                answer = (x, y, fire, 0)
            elif ip == begin:
                if index and len(index) % every == 0:
                    pages = []
                    whole = bytes(mem)
                    for o in range(0, len(whole), memory.PAGE):
                        p = whole[o:o + memory.PAGE]
                        h = df.hashlib.sha256(p).digest()
                        if h not in memory.have:
                            z = zlib.compress(p, 1)
                            memory.have[h] = [memory.at, len(z)]
                            memory.at += memory.f.write(z)
                        pages.append(memory.have[h])
                    memory.shots.append(dict(frame=len(index), pages=pages))
            elif ip == drawn:
                if pc.u16(df.MODE) != 0x101:
                    raise SystemExit(f"{name}: not in 640 x 480")
                state = b.read(df.STATE + SHIFT, df.STATE_END - df.STATE)
                st = df.State(state)
                answer = pilot(st)
                parts = [zlib.compress(p, 1) for p in (b"".join(log), state, bytes(mem[0xA0000:0xA0000 + 640 * 480]))]
                log = []
                index.append(dict(at=at, sizes=[len(p) for p in parts], ticks=st.u16(df.TICKS), target=st.u16(df.TARGET), seen=pilot.seen, stick=answer))
                for p in parts:
                    at += f.write(p)
    memory.f.close()
    (OUT / f"{name}.json").write_text(json.dumps(dict(data=SHIFT, code=SHIFT, width=640, height=480, ramps=b.read(df.RAMPS + SHIFT, 0x1100).hex(),
                                                      frames=index, memory=memory.shots)))
    print(f"{name}: {len(index)} pictures, {len(memory.shots)} with memory", flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("name", nargs="+")
    p.add_argument("--frames", type=int, default=150)
    p.add_argument("--every", type=int, default=5)
    a = p.parse_args()
    if a.name == ["all"] or len(a.name) > 1:
        pcrun.library()
        t = time.time()
        with ThreadPoolExecutor(8) as pool:
            c = list(pool.map(lambda n: subprocess.run([sys.executable, __file__, n, f"--frames={a.frames}", f"--every={a.every}"]).returncode,
                              ALL if a.name == ["all"] else a.name))
        print(f"{time.time() - t:.0f} s")
        return any(c)
    if not (pcrun.OUT / "pc.dll").exists():
        pcrun.library()
    n, _, most = a.name[0].partition(":")
    record(n, int(most or a.frames), a.every)


if __name__ == "__main__":
    sys.exit(main())
