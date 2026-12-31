#!/usr/bin/env python3
"""How the DSP should send the flight's ships: a trial.

    python work/send_trial.py --flight b8m6dm-ships ...     frames of recorded flights (work/dos_flight.py)
    python work/send_trial.py [--seed N]                    made-up ones, without the game's files

Of the recorded flights together it takes the frames with the median, 95 % and most pixels of ships, every run of a model in
both pictures, the view and the target's.  The made-up ones have the numbers and lengths of runs in analysis/renderer.md,
In flight.  send_trial/send.s draws each in 16-bit colours in four ways and times it in Hatari, send_trial/send.asm sends:

    spans   host port, three words a run; the 68030 steps the shade from pixel to pixel
    pieces  host port, a word a run and one for each piece of one shade
    pairs   from memory, as the sound DMA would leave it: a word for two pixels, as in Magic Carpet
    stored  from memory: the pieces

Every way has to leave the same picture as the model here.  For the last two the time on the line comes on top, beside the
drawing and not after it: 2 us for 16 bits (measured in the siblings).  Not in it: finding the runs, erasing,
stars, instruments.  Target artefact: no DOS counterpart.
"""
import argparse
import os
import random
import re
import shutil
import struct
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
THIRD = Path(os.environ.get("F030ARCADE_ROOT", ROOT.parents[2] / "F030Arcade")) / "third_party"
SOURCE, OUT = Path(__file__).resolve().parent / "send_trial", ROOT / "build/send_trial"
WAYS = "spans", "pieces", "pairs", "stored"
WIDTH, HEIGHT, LINE = 320, 189, 320
# name, pixels of ships, share of them in Gouraud faces, ((share of the pixels, shortest, longest run), ...)
FIGHT = ((.14, 1, 1), (.35, 2, 4), (.41, 5, 14), (.10, 33, 60))
LARGE = ((.02, 1, 2), (.10, 3, 10), (.26, 11, 32), (.26, 33, 64), (.36, 65, 160))
FRAMES = (("fighters, median", 440, .67, FIGHT), ("fighters, 95 %", 1574, .59, FIGHT),
          ("large ships, 95 %", 32259, .85, LARGE))


def runs(rnd, pixels, gouraud, lengths):
    """[(x, y, pixels, shade 4.11, step, ramp)] without overlap; the step is never negative: the ramp turns round instead"""
    sizes = []
    for share, low, high in lengths:
        left = round(pixels * share)
        while left > 0:
            sizes.append(min(rnd.randint(low, high), left))
            left -= sizes[-1]
    rnd.shuffle(sizes)
    rows, out = [WIDTH] * HEIGHT, []
    for n in sorted(sizes, reverse=True):
        y = rnd.choice([y for y in range(HEIGHT) if rows[y] >= n])
        rows[y] -= n
        out.append((y, n))
    rnd.shuffle(out)
    at, result = {}, []
    for y, n in sorted(out, key=lambda r: r[0]):
        x = at.get(y, 0)
        at[y] = x + n
        ramp, step = rnd.randrange(32), 0
        if rnd.random() < gouraud:                      # a shade lasts 20 pixels in long runs
            step = min(round(2048 / (20 if n > 32 else 10) * rnd.uniform(.6, 1.6)), 32767 // n)
        result.append((x, y, n, rnd.randint(0, 32767 - step * (n - 1)), step, ramp))
    return result


def recorded(names):
    """[(name, runs)], {ramp: number}: a flat colour is a ramp's one shade; a ramp that falls is turned round"""
    import dos_flight as fly
    found, ramps = [], {}
    for name in names:
        for k, (e, log, state, _) in enumerate(fly.frames(name)):
            if state.u16(fly.CAMERA) == 0xFFFF:
                continue
            rows = log[(log[:, 0] == fly.IDS["run"]) | (log[:, 0] == fly.IDS["flat"]) | (log[:, 0] == fly.IDS["shaded"])
                       | (log[:, 0] == fly.IDS["even"])].tolist()
            frame = [(r, f) for r, f in zip(rows, rows[1:]) if r[0] == fly.IDS["run"] and r[3] > r[2] and 0 < r[4] < 0x80]
            found.append((sum(r[3] - r[2] for r, _ in frame), len(frame), name, k, frame))
    found.sort(key=lambda f: f[:4])
    out = []
    for what, share in (("median", .5), ("95 %", .95), ("most", 1)):
        _, _, name, k, frame = found[min(len(found) - 1, int(share * len(found)))]
        now = []
        for r, f in frame:
            y, x = divmod(r[5] + r[6] + r[2] - 0xA0000, LINE)
            n, step, turned = r[3] - r[2], 0, False
            if f[0] == fly.IDS["flat"]:
                ramp, v = ("flat", (f[1] & 255) >> 4), (f[1] & 15) << 11
            else:
                even = f[0] == fly.IDS["even"]
                ramp, v, step = ("ramp", f[2 if even else 3]), min(max(f[1], 0), 32767), 0 if even else f[2]
                if step < 0:
                    v, step, turned = 32767 - v, -step, True
                step = min(step, (32767 - v) // max(n - 1, 1))
            now.append((x, y, n, v, step, ramps.setdefault((ramp, turned), len(ramps))))
        out.append((f"{what} of {len(found)}: {name} {k}", now))
    return out, ramps


def shades(run):
    _, _, n, v, step, _ = run
    return [v + i * step >> 11 for i in range(n)]


def pieces(run):
    out = []
    for s in shades(run):
        if out and out[-1][1] == s and out[-1][0] < 255:
            out[-1][0] += 1
        else:
            out.append([1, s])
    return out


def words(way, frame, colours):
    out = []
    for r in frame:
        x, y, n, v, step, ramp = r
        place = y * LINE + x
        if way == "spans":
            out += [place * 2, n << 15 | v, ramp << 16 | step]
        elif way == "pieces":
            p = pieces(r)
            out += [place << 8 | len(p)] + [k << 16 | colours[ramp][s] for k, s in p]
        elif way == "pairs":
            s = shades(r)
            out += [place, n] + ([ramp << 8 | s[0] << 4] if n & 1 else [])
            s = s[n & 1:]
            out += [ramp << 8 | a << 4 | b for a, b in zip(s[::2], s[1::2])]
        else:
            p = pieces(r)
            out += [place, len(p)] + [w for k, s in p for w in (k, colours[ramp][s])]
    return out


def assemble():
    dosbox = os.environ.get("DOSBOX") or shutil.which("dosbox")
    d = OUT / "dsp"
    d.mkdir(parents=True, exist_ok=True)
    for f in ("ASM56000.EXE", "CLDLOD.EXE", "DOS4GW.EXE"):
        shutil.copy(THIRD / "asm56k" / f, d / f)
    (d / "SEND.ASM").write_text((SOURCE / "send.asm").read_text(), newline="\r\n")
    (d / "BUILD.BAT").write_text("@ECHO OFF\nASM56000.EXE -q -a -bSEND.CLD -z -lSEND.LST SEND.ASM\n"
                                 "CLDLOD.EXE SEND.CLD > SEND.LOD\nEXIT\n", newline="\r\n")
    (d / "SEND.LOD").unlink(missing_ok=True)
    subprocess.run([dosbox, "--noprimaryconf", "--set", "output=texture", str(d / "BUILD.BAT")], timeout=60,
                   env=dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy"),
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    said = (d / "SEND.LST").read_text(errors="replace")
    if not re.search(r"^0 +Errors", said, re.M):
        raise SystemExit(said)
    memory, at = {}, None
    for line in (d / "SEND.LOD").read_text(errors="replace").splitlines():
        if m := re.match(r"_DATA P ([0-9A-F]+)", line):
            at = int(m[1], 16)
        elif line.startswith("_"):
            at = None
        elif at is not None:
            for w in line.split():
                memory[at] = int(w, 16)
                at += 1
    return b"".join(memory.get(a, 0).to_bytes(3, "big") for a in range(max(memory) + 1))


def hatari():
    for p in (os.environ.get("HATARI"), THIRD / "hatari/build/src/hatari", THIRD / "hatari/build-ucrt64/src/hatari.exe"):
        if p and Path(p).exists():
            return str(p)
    raise SystemExit("no Hatari: set HATARI")


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--seed", type=int, default=1)
    a.add_argument("--flight", nargs="+", default=[], metavar="NAME", help="recordings in build/dos/flight")
    a = a.parse_args()
    rnd = random.Random(a.seed)
    (OUT / "C").mkdir(parents=True, exist_ok=True)
    if a.flight:
        frames, ramps = recorded(a.flight)
        some = {}
        colours = [some.setdefault(ramp, [rnd.randrange(1, 65536) for _ in range(16)])[::-1 if turned else 1] for ramp, turned in ramps]
        if len(colours) > 256:
            raise SystemExit(f"{len(colours)} ramps are too many")
    else:
        frames = [(name, runs(rnd, *what)) for name, *what in FRAMES]
        colours = [[rnd.randrange(1, 65536) for _ in range(16)] for _ in range(32)]
    tests, dsp, blob = [], [], b""
    size = 4 + 20 * len(WAYS) * len(frames) + 4
    for name, frame in frames:
        for way in WAYS:
            w = words(way, frame, colours)
            times = max(20, min(3000, 2500000 // (sum(r[2] for r in frame) * 2 + len(frame) * 20)))
            if way in ("spans", "pieces"):
                at = 0x200 + len(dsp)
                dsp += w
            else:
                at = size + len(blob)
                blob += struct.pack(f">{len(w)}H", *w)
                blob += bytes(-len(blob) % 4)
            tests.append((WAYS.index(way), at, len(w), len(frame), times))
    if 0x200 + len(dsp) > 0x3fff:
        raise SystemExit(f"{len(dsp)} words are too many for the DSP")
    data = struct.pack(">I", size + len(blob)) + b"".join(struct.pack(">5I", *t) for t in tests) + struct.pack(">i", -1)
    data += blob + struct.pack(f">{len(dsp) + 1}I", len(dsp), *dsp)
    (OUT / "data.bin").write_bytes(data)
    (OUT / "ramps.bin").write_bytes(b"".join(struct.pack(">16H", *c) for c in colours))
    (OUT / "pairs.bin").write_bytes(b"".join(struct.pack(">2H", c[i], c[j]) for c in colours for i in range(16) for j in range(16)))
    (OUT / "send.bin").write_bytes(assemble())
    subprocess.run([str(THIRD / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", "-I", str(OUT), "-o", str(OUT / "send.o"),
                    str(SOURCE / "send.s")], check=True)
    subprocess.run([str(THIRD / "vlink/vlink"), str(OUT / "send.o"), "-b", "ataritos", "-tos-flags", "1", "-e", "start",
                    "-o", str(OUT / "C/SEND.TOS")], check=True)
    for f in ("RESULT.BIN", "END.BIN"):
        (OUT / "C" / f).unlink(missing_ok=True)
    with (OUT / "hatari.log").open("w") as log:
        p = subprocess.Popen([hatari(), "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true",
                              "--mmu", "false", "--videl-contention", "true", "--dsp", "emu", "--ttram", "0", "--memsize", "4",
                              "--monitor", "rgb", "--tos", os.environ.get("TOS", str(THIRD / "tos/tos402.img")), "--fast-boot", "true",
                              "--patch-tos", "true", "--confirm-quit", "off", "--alert-level", "fatal", "--sound", "off",
                              "--fast-forward", "on", "--harddrive", str(OUT / "C"), "--auto", "C:\\SEND.TOS"],
                             cwd=OUT / "C", stdout=log, stderr=subprocess.STDOUT,
                             env=dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy"))
        end = time.time() + 100
        while time.time() < end and p.poll() is None and not (OUT / "C/END.BIN").exists():
            time.sleep(.2)
        p.terminate()
        p.wait()
    got = (OUT / "C/RESULT.BIN").read_bytes() if (OUT / "C/RESULT.BIN").exists() else b""
    record, i = 4 + 640 * 200, 0
    print("| Frame | Runs | Pixels | Way | 68030, ms | Words | on the line, ms | Picture |\n|---|---:|---:|---|---:|---:|---:|---|")
    for name, frame in frames:
        want = [0] * (320 * 200)
        for r in frame:
            for k, s in enumerate(shades(r)):
                want[r[1] * LINE + r[0] + k] = colours[r[5]][s]
        for way in WAYS:
            part = got[i * record:(i + 1) * record]
            if len(part) < record:
                print(f"| {name} | | | {way} | no result |")
            else:
                seen = struct.unpack(">64000H", part[4:])
                wrong = sum(x != y for x, y in zip(seen, want))
                _, _, n, count, times = tests[i]
                line = "in it" if way in ("spans", "pieces") else f"{n * .002:.1f}"
                print(f"| {name} | {count} | {sum(r[2] for r in frame)} | {way} | {struct.unpack('>I', part[:4])[0] * 5 / times:.2f} "
                      f"| {n} | {line} | {f'{wrong} pixels wrong' if wrong else 'right'} |")
            i += 1


if __name__ == "__main__":
    main()
