"""Does the game go on as before if the Falcon's own view does not write all that the original's does?

    python translate/handover.py MISSION [seconds] [seed]
    python translate/handover.py all [seconds]          several missions at once

Two reference PCs fly the same mission with the same keys and mouse, at random.  On the second one
everything that the drawing of the view (0x56B3D to 0x57114) has written is put back when it is done, but
for what the Falcon's view writes too (KEEP, KEEPS): the rest of the game must not notice.  Compared is
the whole memory at the begin of every picture, without what was put back.  Target artefact: no DOS counterpart.
"""
import collections
import ctypes as C
import random
import shutil
import subprocess
import sys

import numpy as np

import pcrun
from pcrun import CODED, OUT, SHIFT
from seam import MISSIONS, QUIT

FROM, TO, FRAME = 0x56B3D, 0x57114, 0x56574
# (address, bytes) that the Falcon's view writes, or its DSP: rt/falcon/view.s
KEEP = ((0xEB6AE, 2), (0xEB74A, 1), (0xC1918, 4), (0xC5504, 1), (0xEB28C, 4), (0xEC1BC, 4), (0xEBF1E, 2), (0xD4055, 1), (0xD404E, 1),
        (0xEB71C, 2), (0xE38BC, 0x78 * 0x58), (0xEA6D6, 0x40 * 18))
# and all that these instructions write: an object's place in the view, the memory manager
KEEPS = ((0x56C2C, 0x56C3F), (0x57518, 0x575E4), (0x8B000, 0x90000))


def undoing(lib, how=1):
    """how: 1 undo, 2 only let it take no time, which it must not on either PC."""
    at = lambda n, t=C.c_uint32: t.in_dll(lib, n)
    at("seam_at").value, at("seam_end").value, at("seam_undo", C.c_int).value = FROM + SHIFT, TO + SHIFT, how
    keep = (C.c_uint8 * 0x1000000).in_dll(lib, "seam_keep")
    C.memset(C.addressof(keep) + 0xA0000, 1, 0x10000)
    for a, n in KEEP:
        C.memset(C.addressof(keep) + a + SHIFT, 1, n)
    keeps = (C.c_uint8 * CODED).in_dll(lib, "seam_keeps")
    for a, b in KEEPS:
        C.memset(C.addressof(keeps) + a + SHIFT, 1, b - a)


def libraries(n):
    src = OUT / "seam.dll"
    pcrun.compiled(src, [pcrun.HERE / "pc/cpu.c", pcrun.HERE / "pc/hw.c"], ("-DSEAM",))
    o = []
    for k in range(2):
        d = OUT / f"handover/{n}_{k}.dll"
        d.parent.mkdir(exist_ok=True)
        shutil.copyfile(src, d)
        o.append(C.CDLL(str(d)))
    return o


def fly(mission, seconds, seed):
    def patch(mem):                             # straight into the flight
        mem[0x1020D] = 1
    pcs = [pcrun.PC(f"handover/{mission}_{seed}_{k}", rf"/trebla /320 mission\{mission}", lib=lib, patch=patch) for k, lib in enumerate(libraries(f"{mission}_{seed}"))]
    for pc in pcs:
        pc.until(0x55A60)
        pc.poke(0xCE3D0, 0, 4)
        pc.poke(0xCD180, 0x13)
        pc.until(FRAME)
        pc.brk[FRAME + SHIFT] |= 128
    a, b = pcs
    undoing(a.lib, 2)
    undoing(b.lib)
    x, y = (np.frombuffer(pc.mem, np.uint8) for pc in pcs)
    undone = np.frombuffer((C.c_uint8 * 0x1000000).in_dll(b.lib, "seam_undone"), np.uint8)
    r = random.Random(seed)
    end = a.ms() + seconds * 1000
    frames, due, odd, lost = 0, 0, collections.Counter(), 0
    while a.ms() < end:
        if a.ms() > due:
            due = a.ms() + 200
            if r.random() < 0.6:
                e = (2, r.randrange(-60, 60), r.randrange(-40, 40), r.choice((0, 0, 1, 2)))
                for pc in pcs:
                    pc.lib.pc_event(a.R.count, *e)
            else:
                s = r.choice([s for s in range(1, 0x59) if s not in QUIT])
                for pc in pcs:
                    pc.key(s)
        s = [pc.run(int(pc.ips.value / 5)) for pc in pcs]
        if s[0] == 2:
            break
        if a.R.ip != b.R.ip or a.R.count != b.R.count:
            print(f"picture {frames}: {a.R.ip - SHIFT:x} after {a.R.count}, {b.R.ip - SHIFT:x} after {b.R.count}")
            lost = 1
            break
        if s[0] == 1:
            frames += 1
            d = np.nonzero((x != y) & (undone == 0))[0]
            if len(d):
                for k in d[:2000]:
                    odd[int(k)] += 1
                if len(odd) > 4000:
                    lost = 1
                    break
    lines = [f"{mission}: {frames} pictures, {a.ms() / 1000:.0f} s, {int(undone.sum())} bytes put back somewhere, {len(odd)} differ" + (", then lost" if lost else "")]
    esp = a.R.r[4]
    i = 0
    ks = sorted(odd)
    while i < len(ks):                          # as ranges
        j = i
        while j + 1 < len(ks) and ks[j + 1] - ks[j] < 4:
            j += 1
        if len(lines) < 60:
            lines.append(f"  {ks[i] - (SHIFT if ks[i] >= SHIFT else 0):6x}..{ks[j] - (SHIFT if ks[j] >= SHIFT else 0):6x} in {max(odd[k] for k in ks[i:j + 1])} pictures" + (" (stack)" if esp - 0x4000 < ks[i] < esp + 0x1000 else ""))
        i = j + 1
    log = {}
    for at, who, kind, n, addr in (tuple(e) for e in (C.c_uint32 * 5 * 16384).in_dll(b.lib, "seam_log") if e[0]):
        if kind != 4:
            continue
        x = log.setdefault((at - SHIFT, addr - SHIFT), [0, set()])
        x[0] += n
        x[1].add(who - SHIFT)
    lines += [f"  {at:6x} reads {addr:6x} {n:8d} times, written at " + " ".join(f"{w:x}" for w in sorted(ws)[:6]) for (at, addr), (n, ws) in sorted(log.items())]
    a.png(OUT / f"handover/{mission}_a.png")
    b.png(OUT / f"handover/{mission}_b.png")
    print("\n".join(lines))
    return bool(odd or lost)


if __name__ == "__main__":
    seconds = float(sys.argv[2]) if len(sys.argv) > 2 else 20
    if sys.argv[1] == "all":
        libraries("all")
        ps = [subprocess.Popen([sys.executable, __file__, m, str(seconds), str(k)], stdout=subprocess.PIPE, text=True) for k, m in enumerate(MISSIONS)]
        print("".join(p.communicate()[0] for p in ps))
        raise SystemExit(any(p.returncode for p in ps))
    raise SystemExit(fly(sys.argv[1], seconds, int(sys.argv[3]) if len(sys.argv) > 3 else 0))
