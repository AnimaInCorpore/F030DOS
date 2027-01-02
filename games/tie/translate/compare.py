"""The sound of the Falcon build beside the original's: the same keys on the reference PC and in Hatari.

    python translate/compare.py [ROUTE] [again]     a route (below), about a minute; again: look at the last run again

What the two Ad Libs are told: the original and the Falcon do not reach a place at the same moment, because the Falcon
needs longer for a picture, so the notes are compared in pieces: how many of the Falcon's are in the original's, at the same
distance in time.  Then the recorded sound beside what F030OPL2's host
reference makes of the Falcon's writes, and the effects: pieces of what the original's Sound Blaster plays, looked for in the
recording; with the route `talk` a voice's own file, too.  FLIGHT=b1m3bm with the route `flight`, BIG=1 for it in 640 x 480, MUSIC=1 without effects.  Target artefact: no DOS counterpart.
"""
import collections
import ctypes as C
import os
import struct
import sys
import wave
from concurrent.futures import ThreadPoolExecutor

import numpy as np

import falcon
import hatari
import synth
import pcrun
from pcrun import PC, SHIFT
from play import ENTER

STATE = 0xF56F8
TICKS = 250                             # a second, of the program's clock
SB = 21853                              # what the original's Sound Blaster plays in a second


def opening(s):
    s.wait(50)


def room(s):
    """Through the opening to the registration, and into the main room: its music, its doors."""
    s.until(100, 101)
    s.wait(8)
    s.word("bob")
    s.key(ENTER, after=1)
    s.wait(2)
    s.until(110)
    s.wait(12)


def talk(s):
    """From the main room into a film in which somebody speaks (state 30, EMPEROR.LFD).  The Falcon needs longer for it, so the
    voices are looked for in its recording by themselves."""
    room(s)
    s.poke(0xD2F48, 30)
    s.wait(65)


def flight(s):
    """A mission from its first picture: engines, lasers, the music that follows what happens."""
    s.fly()
    s.pictures(2)
    for k in range(12):
        s.move(20, 5, 1)                # the left button fires
        s.wait(.4)
        s.move(-10, 0, 0)
        s.wait(.8)


ROUTES = {f.__name__: f for f in (opening, room, talk, flight)}
VBLS = {"opening": 50 * 70, "room": 50 * 75, "talk": 50 * 140, "flight": 50 * 60}


class Steps(hatari.Session):
    """A session's steps on the reference PC."""
    def play(self, pc):
        state = lambda: pc.u16(p - SHIFT + 0x14) if SHIFT < (p := pc.u32(STATE)) < 0x207000 else -1
        wait = lambda ticks: pc.run(int(ticks * pc.ips.value / TICKS))
        x = y = 0
        views = lambda: pc.cnt[0x56574 + SHIFT]
        for what, a, b, c in self.steps:
            if what == 1:
                wait(a)
            elif what == 2:
                n = views() + a
                while views() < n:
                    wait(5)
            elif what == 3:
                pc.lib.pc_event(pc.R.count, 0, a, 0, 0)
            elif what == 8:
                s = lambda v: v - (v >> 15 << 16)
                x, y = x + s(a), y + s(b)
                pc.mouse(x, y, c)
            elif what == 9:
                pc.poke(a | c << 16, b)
            elif what == 10:
                up = 0
                while state() not in (b, c):
                    pc.lib.pc_event(pc.R.count, 0, a | up, 0, 0)
                    up ^= 0x80
                    wait(60)
            else:
                raise SystemExit(f"step {what}")


class Block(C.Structure):
    _fields_ = [("count", C.c_uint64), *((x, C.c_uint32) for x in ("rate", "addr", "len", "at", "tick"))]


def original(route, flight, big):
    """[(seconds, register << 8 | value)] and the samples of the Sound Blaster, two channels."""
    args = falcon.ARGS + (f" mission\\{flight}" if flight else "")
    p, s = PC(f"sound-{route}{flight}{big}", args, sound=3, big=big, vesa=2 if big else 0), Steps(route)
    ROUTES[route](s)
    s.play(p)
    n, m, size = (C.c_uint32.in_dll(p.lib, x).value for x in ("opl_n", "sb_n", "sb_npcm"))
    get = lambda t, x: list((t * n).in_dll(p.lib, x))
    pcm = np.frombuffer(C.string_at(C.addressof((C.c_uint8 * 1).in_dll(p.lib, "sb_pcm")), size), np.uint8)
    return [(t / p.ips.value, x) for t, x in zip(get(C.c_uint64, "opl_when"), get(C.c_uint16, "opl_log"))], pcm[:size & ~1].reshape(-1, 2).astype(float) - 128


def notes(writes):
    """Every key that goes down: (seconds, pitch, what the two operators are, their loudness), on whatever channel: that depends
    on what has played before."""
    held, out = [0] * 256, []
    for t, x, *_ in writes:
        r, v = x >> 8, x & 255
        if 0xB0 <= r <= 0xB8 and v & 32 and not held[r] & 32:
            c = r - 0xB0
            op = [c // 3 * 8 + c % 3 + k for k in (0, 3)]
            out.append((t, (held[0xA0 + c] | (v & 31) << 8, held[0xC0 + c], *(held[b + o] for b in (0x20, 0x60, 0x80, 0xE0) for o in op)), tuple(held[0x40 + o] for o in op)))
        held[r] = v
    return out


def pieces(dos, ours, size=2, near=.03):
    """For every two seconds of the Falcon's notes: where in the original's most of them are, [(from, to, notes, found, found as
    loud, how much later)]; neighbours of the same distance are one piece."""
    where, out, k = collections.defaultdict(list), [], 0
    for j, (t, what, _) in enumerate(dos):
        where[what].append((t, j))
    while k < len(ours):
        end = next((i for i in range(k, len(ours)) if ours[i][0] >= ours[k][0] + size), len(ours))
        votes = collections.Counter(round((t - s) / near) for t, what, _ in ours[k:end] for s, _ in where[what])
        late = max(votes, key=lambda v: votes[v] + votes[v - 1] + votes[v + 1], default=0) * near
        used, found = set(), []
        for t, what, loud in ours[k:end]:
            at = min((x for x in where[what] if x[1] not in used and abs(t - late - x[0]) < 2 * near), key=lambda x: abs(t - late - x[0]), default=None)
            if at:
                used.add(at[1])
                found.append((t - at[0], loud == dos[at[1]][2]))
        late = float(np.median([x[0] for x in found])) if found else None
        new = [ours[k][0], ours[end - 1][0], end - k, len(found), sum(x[1] for x in found), late]
        if out and late is not None and out[-1][5] is not None and abs(out[-1][5] - late) < near:
            out[-1][1:5] = [new[1], *(x + y for x, y in zip(out[-1][2:5], new[2:5]))]
        else:
            out.append(new)
        k = end
    return out


def recorded(d):
    with wave.open(str(d / "sound.wav")) as f:
        return f.getframerate(), np.frombuffer(f.readframes(1 << 28), "<i2").reshape(-1, 2).astype(float)


def falcons(d):
    """The Falcon's writes, from rt/falcon/test.s: (seconds, register << 8 | value, the synthesizer's sample)."""
    return [(t / TICKS, x, at) for t, x, at in struct.iter_unpack(">3L", (d / "writes.bin").read_bytes()) if at]


def reference(writes, name):
    """What the DSP has to make of them: samples of 24585 a second."""
    to, said = synth.periods(name, [(at, x >> 8, x & 255) for _, x, at in writes])
    b = to.read_bytes()
    w, at, out = np.frombuffer(b, "<i4"), 0, []
    while at < len(w):
        at += 1 + 2 * int(w[at])
        out.append(w[at:at + 384])
        at += 384
    return np.concatenate(out).astype(np.int32).astype(np.uint32).astype(np.uint16).astype(np.int16).astype(float)


def music(ref, rec, rate, size=.2):
    """Each fifth of a second with music in it: (seconds, how much later in the recording, likeness there, the best one up to 50 ms
    away).  Some thirty are looked for everywhere, and where most of them are says where the others have to be: a single one may
    be found where the music repeats itself."""
    n = round(size * rate)
    a = np.interp(np.arange(0, len(ref) - 1, synth.RATE / 2 / rate), np.arange(len(ref)), ref)
    parts = [(k, u - u.mean()) for k in range(0, len(a) - n, n) if (u := a[k:k + n]).std() > 20]
    full, e = 1 << int(np.ceil(np.log2(len(rec) + n))), np.cumsum(np.concatenate(([0], rec * rec)))
    f = np.fft.rfft(rec, full)

    def found(k, u, lo, hi):
        q = np.fft.irfft(f * np.conj(np.fft.rfft(u, full)), full)[:hi] if lo == 0 else np.correlate(rec[lo:hi + n - 1], u)
        return q / np.sqrt((u * u).sum() * (e[lo + n:hi + n] - e[lo:hi]) + 1e6)
    some = [(int(q.argmax()) - k, float(q.max())) for k, u in parts[::max(1, len(parts) // 30)] for q in [found(k, u, 0, len(rec) - n)]]
    late = max(some, key=lambda x: (sum(l for at, l in some if abs(at - x[0]) < 60), x[1]))[0]
    w, out = round(.05 * rate), []
    for k, u in parts:
        if k + late + w + n < len(rec):
            q = found(k, u, k + late - w, k + late + w)
            out.append((k / rate, late / rate, float(q[w - 30:w + 30].max()), float(q.max())))
    return out


def effects(pcm, rec, rate, size=.15):
    """Pieces of the original's effects: (seconds, where in the recording, likeness), the loudest of each second."""
    full = 1 << int(np.ceil(np.log2(len(rec) + rate)))
    out, n = [], round(size * SB)
    both = [(np.fft.rfft(x, full), np.cumsum(np.concatenate(([0], x * x)))) for x in rec.T]
    for o in range(0, len(pcm) - SB, SB):
        k = o + max(range(0, SB - n, n // 4), key=lambda k: float((pcm[o + k:o + k + n] ** 2).sum()))
        best = (0, 0)
        for c, (f, e) in enumerate(both):
            v = pcm[k:k + n, c]
            if v.std() < 3:
                continue
            u = np.interp(np.arange(0, n - 1, SB / rate), np.arange(n), v)
            u -= u.mean()
            q = np.fft.irfft(f * np.conj(np.fft.rfft(u, full)), full)[:len(rec) - len(u)]
            q /= np.sqrt((u * u).sum() * (e[len(u):-1] - e[:-len(u) - 1]) + 1e6)[:len(q)]
            best = max(best, (float(q.max()), int(q.argmax())))
        if best[0]:
            out.append((k / SB, best[1] / rate, best[0]))
    return out


def voices(names, rec, rate, size=.3):
    """A voice's file in the recording: (name, seconds, where it begins, its pieces that are where they belong, pieces, likeness)."""
    full, e, out = 1 << int(np.ceil(np.log2(len(rec) + rate))), np.cumsum(np.concatenate(([0], rec * rec))), []
    f, n, own = np.fft.rfft(rec, full), round(size * SB / 2), {}
    for path in (pcrun.GAME / "TIECD/RESOURCE").glob("TIESPCH*.LFD"):
        b, at = path.read_bytes(), 0
        while at + 16 <= len(b):
            kind, name, size_ = b[at:at + 4], b[at + 4:at + 12].split(b"\0")[0].decode(), struct.unpack_from("<L", b, at + 12)[0]
            if kind == b"VOIC" and name in names:
                d, pcm = b[at + 16:at + 16 + size_], b""
                p = struct.unpack_from("<H", d, 20)[0]
                while p < len(d) and d[p]:              # the blocks of a .VOC: 1 has samples
                    k = int.from_bytes(d[p + 1:p + 4], "little")
                    pcm += d[p + 6:p + 4 + k] if d[p] == 1 else b""
                    p += 4 + k
                own[name] = np.frombuffer(pcm, np.uint8).astype(float) - 128
            at += 16 + size_
    for name in names:
        v, found = own[name], []
        for k in range(0, len(v) - n, n):
            if v[k:k + n].std() > 6:
                u = np.interp(np.arange(0, n - 1, SB / 2 / rate), np.arange(n), v[k:k + n])
                u -= u.mean()
                q = np.fft.irfft(f * np.conj(np.fft.rfft(u, full)), full)[:len(rec) - len(u)] / np.sqrt((u * u).sum() * (e[len(u):-1] - e[:-len(u) - 1]) + 1e6)
                found.append((int(q.argmax()) / rate - k / (SB / 2), float(q.max())))
        at = float(np.median([x[0] for x in found]))
        good = [x[1] for x in found if abs(x[0] - at) < .02]
        out.append((name, len(v) / (SB / 2), at, len(good), len(found), float(np.median(good)) if good else 0))
    return out


def sound(route="opening", again=""):
    big, name = hatari.BIG, f"sound-{route}{hatari.BIG}" + "-music" * bool(os.environ.get("MUSIC"))
    d = hatari.PLACE / name

    def ran():
        s = hatari.Session(name)
        ROUTES[route](s)
        s.log(1)
        s.shot()
        s.run(VBLS[route], sound=True)
    hatari.build()
    with ThreadPoolExecutor(1) as pool:
        job = None if again else pool.submit(ran)
        w, pcm = original(route, hatari.FLIGHT, big)
        if job:
            job.result()
    log = falcons(d)
    dos, ours = notes(w), notes(log)
    print(f"music: {len(dos)} notes on the PC, {len(ours)} on the Falcon")
    for a, b, n, m, loud, late in pieces(dos, ours):
        print(f"  {a:.2f} to {b:.2f} s on the Falcon: {n} notes, {m} are the PC's" + (f" {late:.2f} s before, {loud} of them as loud" if m else ""))
    rate, rec = recorded(d)
    print(f"recorded: {len(rec) / rate:.1f} s, the loudest sample {np.abs(rec).max():.0f}")
    m = music(reference(log, name), rec.mean(1), rate)
    off = [x for x in m if x[3] - x[2] > .1]
    print(f"music in the recording: {len(m)} pieces of .2 s, {m[0][1]:.3f} s later than the synthesizer's clock; likeness with the reference {np.median([x[2] for x in m]):.3f} in the median,",
          f"{np.mean([x[2] > .3 for x in m]) * 100:.0f} % above .3; {len(off)} pieces are better elsewhere:", ", ".join(f"{t:.1f} s ({q:.2f}, {b:.2f})" for t, _, q, b in off[:20]))
    print("effects of the PC in the recording:", ", ".join(f"{t:.1f} s: at {s:.2f} ({q:.2f})" for t, s, q in effects(pcm, rec, rate)))
    for name, long, at, good, n, like in voices(("emp1",), rec.mean(1), rate) if route == "talk" else ():
        print(f"the voice {name}, {long:.1f} s: at {at:.2f} in the recording, {good} of {n} pieces where they belong, likeness {like:.2f}")


if __name__ == "__main__":
    if sys.argv[1:2] and sys.argv[1] not in ROUTES:
        sys.exit(__doc__)
    sound(*sys.argv[1:3])
