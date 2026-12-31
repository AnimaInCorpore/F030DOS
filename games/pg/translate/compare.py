"""The Falcon build beside the original on the reference PC, at the same place; and the reference PC beside QEMU.

    python translate/compare.py qemu                the reference PC's Poland map, unit table and files beside what QEMU gave
    python translate/compare.py pictures            the way to the Poland map, a move: each screen, about 3 min
    python translate/compare.py sound [ROUTE] [SECONDS]     a route's music and effects: what the sound cards are told, and the
                                                    Falcon's recorded sound beside what an Ad Lib makes of it, about 3 min
    python translate/compare.py memory FUNC [EAX]   the PC's whole memory when the function at FUNC is first entered
                                                    (with this eax): what the two sides have that is not the same

The lockstep test (lock.py) has the layer of the Falcon replaced by the reference PC's; what that layer does wrong shows
here.  Target artefact: the same places in PANZER.EXE.
"""
import ctypes as C
import hashlib
import os
import struct
import subprocess
import sys
import wave
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

import falcon
import hatari
import image
import opl
from pcrun import GCC, PC

LOW, HIGH = 0x1E0000, 0x4C0000              # the data and what the game takes behind it


FIXTURE = image.ROOT / "tests/fixtures/dos-frame-poland_tactical"    # QEMU's picture: tools/collect-frame-fixture.py
CYCLING = {111, 112}                        # the marker's colours change with the clock
UNITS, UNITSIZE = image.DATA + 0x179B0, 22500                       # analysis/equipment-country-producers.md
UNITSHA = "49043371b1ec68974343ab343bc4b778a11894f9c1b071695e496ea425137515"
OPENED = "scenstat.bin", "game001.scn", "map01.set", "map01.stm", "axarrow1.shp", "axarrow1.shp"       # analysis/scenario-route.md


class There(Exception):
    pass


class Until(PC):
    """The reference PC that plays until it is there."""
    def run(self, n=1 << 40):
        end = self.R.count + n
        while self.R.count < end:
            if super().run(end - self.R.count) == 1:
                if self.eax is None or self.R.r[0] == self.eax:
                    raise There
                super().run(1)


def way(p, shot):
    """With time enough for the songs to fade out, here and there."""
    p.wait(6000)
    for _ in range(3):
        p.press(" ", 0x39, 3000)
    p.wait(8000)
    shot("menu")
    p.tap(609, 143, 4000)
    shot("list")
    p.tap(147, 245, 2000)
    shot("chosen")
    p.tap(147, 453, 7000)
    shot("start")
    p.press(" ", 0x39, 10000)
    shot("brief")
    p.press(" ", 0x39, 10000)
    shot("map")
    p.tap(230, 300)
    shot("unit")
    p.tap(275, 275, 4000)
    shot("moved")


def qemu():
    """The reference PC is mine: does it show what the program shows on an emulator that others have made?"""
    p, at, files = PC("qemu"), {}, {}

    def shot(name):
        at[name], files[name] = (p.screen(), bytes(p.dac)), len(p.opens())
        if name == "menu":
            at["units"] = hashlib.sha256(bytes(p.mem[UNITS:UNITS + UNITSIZE])).hexdigest()
    way(p, shot)
    q = np.frombuffer(FIXTURE.with_suffix(".pixels").read_bytes(), np.uint8)
    qc = np.frombuffer(FIXTURE.with_suffix(".palette").read_bytes(), np.uint8).reshape(256, 3) >> 2
    a, c = np.frombuffer(at["map"][0], np.uint8), np.frombuffer(at["map"][1], np.uint8).reshape(256, 3)
    used = [int(k) for k in np.unique(q)]
    other = [k for k in used if (qc[k] != c[k]).any()]
    opened = [x.split("\\")[-1].lower() for x in p.opens()[files["menu"]:files["map"]]]
    print(f"picture: {int((a != q).sum())} of {len(q)} pixels differ")
    print(f"colours: {len(other)} of {len(used)} differ: {other}; of these change with the clock: {sorted(CYCLING & set(other))}")
    print(f"unit table: {'the same' if at['units'] == UNITSHA else 'differs'}; files opened: {'the same, in the same order' if opened == list(OPENED) else opened}")
    return not (a != q).any() and set(other) <= CYCLING and at["units"] == UNITSHA and opened == list(OPENED)


def pictures():
    from PIL import Image
    read = lambda f: np.array(Image.open(f).convert("RGB")).astype(int)[:480]
    s = hatari.Session("pictures", True)
    way(s, s.shot)
    s.wait(1000)
    d = s.run(150 * 60)
    pc, n = PC("pictures", sound=True), 0

    def shot(name):
        nonlocal n
        n += 1
        pc.png(str(d / f"{n:03d}-pc.png"))
        dos, game, screen = (read(d / f"{n:03d}{x}.png") for x in ("-pc", "-game", ""))
        differ = lambda a, b, t: int((np.abs(a - b).max(2) > t).sum())     # the Falcon has six bits a colour
        print(f"{name}: {differ(dos, game, 3)} pixels between DOS and what the game wrote, {differ(game, screen, 8)} between that and the screen", flush=True)
    way(pc, shot)


class Block(C.Structure):
    _fields_ = [("count", C.c_uint64), *((x, C.c_uint32) for x in ("rate", "addr", "len", "at", "tick"))]


def original(name):
    """A route on the reference PC with its sound cards: [(tick, register << 8 | value, seconds)], [(tick, rate, bytes)]."""
    import route
    p = PC(f"sound-{name}", sound=True)
    route.ROUTES[name](p, lambda *a, **k: None)
    n, m, size = (C.c_uint32.in_dll(p.lib, x).value for x in ("opl_n", "sb_n", "sb_npcm"))
    get = lambda t, k, x: list((t * k).in_dll(p.lib, x))
    pcm = bytes((C.c_uint8 * size).in_dll(p.lib, "sb_pcm"))
    return ([(t, x, c / p.ips.value) for t, x, c in zip(get(C.c_uint32, n, "opl_tick"), get(C.c_uint16, n, "opl_log"), get(C.c_uint64, n, "opl_when"))],
            [(x.tick, x.rate, pcm[x.at:x.at + x.len]) for x in (Block * m).in_dll(p.lib, "sb_log")])


def adlib(writes):
    """What an Ad Lib makes of them, 44100 a second."""
    exe, f = falcon.OUT / "oplref.exe", falcon.OUT / f"oplref-{os.getpid()}.bin"
    if not exe.exists() or exe.stat().st_mtime < (falcon.HERE / "pc/oplref.cpp").stat().st_mtime:
        env = dict(os.environ, PATH=str(Path(GCC).parent) + os.pathsep + os.environ["PATH"])
        subprocess.run([str(Path(GCC).with_name("g++.exe")) if os.name == "nt" else "g++", "-O2", "-static", "-I", str(opl.OPL2 / "tools/opl"), "-o", str(exe), str(falcon.HERE / "pc/oplref.cpp")],
                       check=True, env=env)
    f.write_bytes(b"".join(struct.pack("<3i", int(s * 49716), x >> 8, x & 255) for _, x, s in writes) + struct.pack("<3i", int((writes[-1][2] + 1) * 49716), -1, 0))
    subprocess.run([str(exe), str(f), str(f.with_suffix(".raw"))], check=True)
    a = np.fromfile(f.with_suffix(".raw"), "<i2").astype(float)
    f.unlink()
    f.with_suffix(".raw").unlink()
    return np.interp(np.arange(0, len(a) - 1, 49716 / 44100), np.arange(len(a)), a)


def spectra(a, hop=441, bands=40):
    """The loudness of 40 bands from 100 to 8000 Hz, 100 times a second."""
    n, w = 2048, np.hanning(2048)
    edges = np.unique((np.geomspace(100, 8000, bands + 1) / 44100 * n).astype(int))
    k = np.arange(0, len(a) - n, hop)
    out = np.empty((len(k), len(edges) - 1))
    for j in range(0, len(k), 1000):
        s = np.abs(np.fft.rfft(a[k[j:j + 1000, None] + np.arange(n)] * w)) ** 2
        out[j:j + 1000] = np.log10(np.add.reduceat(s, edges, 1)[:, :-1] + 1e4)
    return out


def alike(a, b):
    """Correlation of two such pictures, each band's mean taken out."""
    a, b = a - a.mean(0), b - b.mean(0)
    return float((a * b).sum() / np.sqrt((a * a).sum() * (b * b).sum() + 1e-9))


RECORDER = .9965            # so much slower than the sound is the emulator's recording, the music as well as the effects


def found(a, rate, x, size=3000):
    """Where a block of the card's is in the recording: [(time, pieces found, pieces, their mean likeness, their spread)].
    It is looked for in pieces of 1/15 s, for the music plays at the same time, and a period that comes twice shows."""
    v = np.frombuffer(x, np.uint8).astype(float) - 128
    t = np.interp(np.arange(0, len(v) - 1, rate * RECORDER / 44100), np.arange(len(v)), v)
    full = 1 << int(np.ceil(np.log2(len(a) + size)))
    f, e = np.fft.rfft(a, full), np.cumsum(np.concatenate(([0], a * a)))
    at, m = [], 0
    for o in range(0, max(1, len(t) - size), size):
        u = t[o:o + size] - t[o:o + size].mean()
        if u.std() < 4:
            continue
        m += 1
        c = np.fft.irfft(f * np.conj(np.fft.rfft(u, full)), full)[:len(a) - len(u)]
        q = c / np.sqrt((u * u).sum() * (e[len(u):-1] - e[:-len(u) - 1]) + 1e6)[:len(c)]
        while q[k := int(np.argmax(q))] > .45 and len(at) < 1000:
            at.append(((k - o) / 44100, float(q[k])))
            q[max(0, k - 4000):k + 4000] = 0
    out = []
    for t, q in sorted(at):         # the same block, if they begin together
        if out and t - out[-1][0][0] < .05:
            out[-1].append((t, q))
        else:
            out.append([(t, q)])
    return [(g[0][0], len(g), m, sum(q for _, q in g) / len(g), g[-1][0] - g[0][0]) for g in out if len(g) * 2 > m]


def sound(name="turn", seconds="120"):
    """seconds = 0: look at the last run again."""
    os.environ["SOUND"] = "1"
    if seconds != "0":
        hatari.build()
    with ThreadPoolExecutor(1) as pool:
        ran = pool.submit(subprocess.run, [sys.executable, str(falcon.HERE / "hatari.py"), "-1", name, seconds], capture_output=True, text=True) if seconds != "0" else None
        w, b = original(name)
        if ran:
            print("\n".join(l[:200] for l in ran.result().stdout.splitlines() if ".prof" not in l))
    d = hatari.PLACE / f"{name}-sound1"
    log = []
    for k, x in enumerate(struct.iter_unpack(">2L", (d / "writes.bin").read_bytes())):
        if k and not any(x):
            break
        log.append(x)
    # the registers, but for the two timers, which only the search for a card uses
    song = lambda l: [(x[0], x[1]) for x in l if not x[1] >> 24 and not 2 <= x[1] >> 8 <= 4]
    dos, ours = song(w), song(log)
    n = next((k for k, (x, y) in enumerate(zip(dos, ours)) if x[1] != y[1]), min(len(dos), len(ours)))
    late = sorted({y[0] - x[0] for x, y in zip(dos[:n], ours[:n])})
    print(f"music: the first {n} register writes are the same, {dos[n - 1][0] / 120:.1f} s; the Falcon's come {late} interrupts of the clock later")
    played = [log[k][1] & 0xFFFFFF for k in range(len(log)) if log[k][1] >> 24 == 2]
    same = next((k for k, (x, y) in enumerate(zip(b, played)) if len(x[2]) != y), min(len(b), len(played)))
    print(f"effects: {len(b)} blocks on the PC, {len(played)} on the Falcon, the first {same} of the same length in the same order")
    with wave.open(str(d / "sound.wav")) as f:
        rate, a = f.getframerate(), np.frombuffer(f.readframes(1 << 28), "<i2").reshape(-1, 2).astype(float)
    assert rate == 44100
    a = a.mean(1)
    # the title's music: where in the recording is it, does it keep that distance, and does it sound the same?
    end = dos[n - 1][0]
    ref = spectra(adlib([x for x in w if x[0] <= end]))
    rec = spectra(a)
    first = int(next(x[2] for x in w if x[1] >> 12 == 11 and x[1] & 0x20) * 100)         # the first key on
    at, part = [], 300
    for t in range(first, len(ref) - part, part):
        r = [alike(ref[t:t + part], rec[s:s + part]) for s in range(0, min(len(rec) - part, 6000), 2)]
        s = 2 * int(np.argmax(r))
        fine = [alike(ref[t:t + part], rec[x:x + part]) for x in range(max(0, s - 2), s + 3)]
        at.append((t, max(0, s - 2) + int(np.argmax(fine)) - t, max(fine), float(np.median(r))))
    print("three seconds of the music each, where the recording is like it (s later: likeness, the median of all other places):", ", ".join(f"{(x[1]) / 100:.2f}: {x[2]:.3f}, {x[3]:.2f}" for x in at))
    # the effects: each kind of block, looked for in the recording
    for r, x in dict.fromkeys((r, x) for _, r, x in b if len(x) > 300 and len(set(x)) > 4):
        places = found(a, r, x)
        print(f"a block of {len(x)} bytes, {r} Hz: {sum(y[2] == x for y in b)} times on the PC, {played.count(len(x))} of that length on the Falcon; in the recording at",
              ", ".join(f"{t:.2f} s ({n} of {m} pieces, {q:.2f}{f', {j * 1000:.0f} ms out of step' if j > .002 else ''})" for t, n, m, q, j in places) or "no place")
    return a


def memory(func, eax=None):
    switch = os.environ.setdefault("SWITCH", "1")       # as for hatari.py, here for both
    hatari.build()
    sym = hatari.symbols()
    s = hatari.Session("memory", True)
    way(s, s.shot)
    out = hatari.PLACE / "memory.bin"
    out.unlink(missing_ok=True)
    top = hatari.LOADED + falcon.TOPOFF
    ini = hatari.PLACE / "memory.ini"
    ini.write_text(f"savebin {out.as_posix()} ${top - HIGH:x} ${HIGH - LOW:x}\n")
    s.run(150 * 60, debug=f"b pc = ${sym[f'f{func:05x}'] - falcon.ORG + hatari.LOADED:x}" + (f" && d0 = ${eax:x}" if eax is not None else "")
          + f" :once :trace :quiet :file {ini.as_posix()}\n")
    ini.unlink()
    if not out.exists():
        raise SystemExit("the Falcon does not get there")
    a = np.frombuffer(out.read_bytes(), np.uint8)[::-1]
    out.unlink()
    pc = Until("memory", sound=True)
    cfg = pc.dir / "PG/EXE/SOUND.CFG"
    x = bytearray(cfg.read_bytes())
    x[20] = int(switch)
    cfg.write_bytes(x)
    pc.brk[func], pc.eax = 1, eax
    try:
        way(pc, lambda name: None)
        raise SystemExit("the PC does not get there")
    except There:
        pass
    seen = []
    b = np.frombuffer(bytes(pc.mem[LOW:HIGH]), np.uint8)
    d = np.flatnonzero(a != b)
    print(len(d), "bytes differ")
    for k in d:
        if seen and k - seen[-1][1] <= 8:
            seen[-1][1] = int(k)
        else:
            seen.append([int(k), int(k)])
    for x, y in seen:
        print(f"{x + LOW:x} to {y + LOW:x} (data {x + LOW - image.DATA:x}): Falcon {a[x:min(y + 1, x + 16)].tobytes().hex()}, PC {b[x:min(y + 1, x + 16)].tobytes().hex()}")


if __name__ == "__main__":
    if sys.argv[1:2] == ["memory"]:
        memory(*(int(x, 16) for x in sys.argv[2:4]))
    elif sys.argv[1:] == ["pictures"]:
        pictures()
    elif sys.argv[1:2] == ["sound"]:
        sound(*sys.argv[2:4])
    elif sys.argv[1:] == ["qemu"]:
        sys.exit(not qemu())
    else:
        print(__doc__)
