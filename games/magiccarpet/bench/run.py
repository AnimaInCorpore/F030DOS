#!/usr/bin/env python3
"""The landscape test in Hatari.

  run.py check   the model (land.py) against the original's own screen, then the Falcon's
                 pictures against the model with the same 16 colours a tile
  run.py time    the flight's 300 pictures: as they are, the DSP by itself, with waiting for a game
  run.py show    a window, to fly in: the keys are in land.s
"""
import argparse
import concurrent.futures
import multiprocessing
import os
import pickle
import shutil
import struct
import subprocess
import sys
import time

import data
import land
import things

TICKS = 38400.0
W, H = data.W, data.H
MARK = 0xf81f
MAX_TEST = 1024
HEAD = 44
GAME = 30                       # ms


def command(args, program):
    return [os.path.abspath(args.hatari), "--machine", "falcon", "--cpulevel", "3",
            "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false",
            "--videl-contention", "true", "--dsp", "emu", "--memsize", "4",
            "--ttram", "0", "--monitor", args.monitor, "--tos", os.path.abspath(args.tos),
            "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit", "off",
            "--harddrive", ".", "--auto", "C:\\" + program, "--log-level", "warn", "--alert-level", "fatal"]


def test(args, name, first, count, shots=False, idle=False, busy=0, bare=False):
    """One run of TEST.TOS in a folder and a Hatari of its own."""
    folder = os.path.join(args.build, "runs", name)
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    for n in ("TEST.TOS", "LAND.DAT"):
        shutil.copyfile(os.path.join(args.build, n), os.path.join(folder, n))
    with open(os.path.join(folder, "TEST.CFG"), "wb") as f:
        f.write(struct.pack(">4I", first, count, shots + 2 * idle + 4 * bare, round(busy * TICKS / 1000)))
    result, size = os.path.join(folder, "TEST.RES"), HEAD + 12 * MAX_TEST
    with open(folder + ".log", "w") as out:
        p = subprocess.Popen(command(args, "TEST.TOS") + ["--sound", "off", "--benchmark", "--run-vbls", str(args.vbls)],
                             cwd=folder, env=dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy"),
                             stdout=out, stderr=subprocess.STDOUT)
        try:
            while p.poll() is None and not (os.path.exists(result) and os.path.getsize(result) == size):
                time.sleep(.2)
        finally:
            if p.poll() is None:
                p.terminate()
                p.wait()
    if not os.path.exists(result) or os.path.getsize(result) != size:
        raise SystemExit("%s: no result from Hatari; see %s.log" % (name, folder))
    d = open(result, "rb").read()
    r = dict(zip("pictures errors units bad_picture bad_units bad_flush all code wait sky bad_numbers".split(), struct.unpack(">11i", d[:HEAD])))
    shown, code, units = (struct.unpack_from(">%dI" % r["pictures"], d, HEAD + 4 * MAX_TEST * i) for i in range(3))
    r["times"] = [(b - a) * 1000 / TICKS for a, b in zip((0,) + shown, shown)]
    r["codes"], r["sizes"], r["folder"] = [c * 1000 / TICKS for c in code], units, folder
    if r["pictures"] != count:
        raise SystemExit("%s: only %d of %d pictures" % (name, r["pictures"], count))
    if r["bad_numbers"]:
        raise SystemExit("%s: at %d places land.s has other numbers than data.py" % (name, r["bad_numbers"]))
    if r["errors"]:
        print("%s: %d pictures lost units; the last was %d: %d units sent, %d beyond"
              % (name, r["errors"], r["bad_picture"], r["bad_units"], r["bad_flush"]))
    return r


REF = LEVEL = THINGS = PALETTE = None


def load(args):
    global REF, LEVEL, THINGS, PALETTE
    REF = pickle.load(open(os.path.join(args.build, "reference.pickle"), "rb"))
    LEVEL = land.Level(os.path.join(args.build, "level.mem"))
    THINGS = things.Things(LEVEL, data.GAME)
    THINGS.start()
    PALETTE = [data.falcon(c) for c in data.palette(data.GAME)]


def colour(kind, u, v, light):
    texels, colours = REF["tiles"][kind]
    return colours[max(0, min(63, light))][texels[(v & 31) * 32 + (u & 31)]]


def shot(path, at):
    with open(path, "rb") as f:
        f.seek(at * W * H * 2)
        return struct.unpack(">%dH" % (W * H), f.read(W * H * 2))


def left_out(job):
    """Pixels nothing drew: with the model's ground all around, or below the rows that the sky fills.
    A cell just at the limit of 20 cells may be missing, as the DSP's numbers are finer than the model's."""
    path, at, eye = job
    got, holes = shot(path, at), 0
    sky = struct.unpack(">I", data.picture(LEVEL, eye)[-4:])[0]
    ground = land.draw(LEVEL, eye, lambda *p: True, False, (5120 - 4) ** 2)
    for i, c in enumerate(got):
        if c == MARK:
            y, x = divmod(i, W)
            holes += y >= sky or ground[i] and all(ground[b * W + a] for a in (x - 1, x, x + 1) for b in (y - 1, y, y + 1)
                                                   if 0 <= a < W and 0 <= b < H)
    return holes


def darker(c, light):
    """A colour in the shadow, as things.s makes it."""
    if light == 40:
        return (c >> 1 & 0x7bef) + ((c >> 1 & 0x7bef) >> 1 & 0x7bef)
    c = ((c << 16 | c) & 0x07e0f81f) * (64 - light) >> 5 & 0x07e0f81f
    return (c >> 16 | c) & 0xffff


def thing(number, light):
    return "thing", PALETTE[number if light == 32 else LEVEL.table[light * 256 + number]]


def ground(p, c, exact):
    """Whether a pixel of the model's ground, or of the sky, may have become this colour."""
    if p is None:
        return c == REF["sky"]
    kind, u, v, light = p[0], *(int(k) >> 16 for k in p[1:])
    if exact:
        return c == colour(kind, u, v, light)
    return any(colour(kind, u + a, v + b, light + l) == c for a in (0, -1, 1) for b in (0, -1, 1) for l in (0, 1, -1, 2, -2))


def below(p):
    """All colours that ground () allows."""
    if p is None:
        return {REF["sky"]}
    if p[0] == "thing":
        return {p[1]}
    if p[0] == "shadow":
        return {darker(c, p[2]) for c in below(p[1])}
    kind, u, v, light = p[0], *(int(k) >> 16 for k in p[1:])
    return {colour(kind, u + a, v + b, light + l) for a in (0, -1, 1) for b in (0, -1, 1) for l in (0, 1, -1, 2, -2)}


def fits(p, c, exact=False):
    if p is not None and p[0] == "thing":
        return c == p[1]
    if p is not None and p[0] == "shadow":
        return c in below(p)
    return ground(p, c, exact)


def compare(job):
    """Pixels of the ground unlike the model, and those that neither the texel beside it, nor one light row more or
    less, nor the next pixel explains; pixels of things, those that are not exactly the model's, and those that the next
    pixel does not explain either (the ground of a nearer cell begins a pixel earlier or later); the same of shadows, which
    may also lie on the ground of the next pixel."""
    path, at, eye = job
    got, r = shot(path, at), [0] * 9
    want = land.draw(LEVEL, eye, lambda *p: p, None, things=lambda out, cell, kind: THINGS.draw(
        out, eye, cell, kind, thing, lambda p, light: ("shadow", p, light)))
    for i, c in enumerate(got):
        e = want[i]
        y, x = divmod(i, W)
        what = 0 if e is None else {"thing": 3, "shadow": 6}.get(e[0], 0)
        r[what] += 1
        if c == MARK and e is None or fits(e, c, True):
            continue
        around = [want[b * W + a] for b, a in ((y, x + 1), (y, x - 1), (y + 1, x), (y - 1, x)) if 0 <= a < W and 0 <= b < H]
        if c == MARK or e is None:              # the edge of the land
            r[what + 2] += c != MARK and c != REF["sky"] and all(a is None for a in around)
            continue
        r[what + 1] += 1
        r[what + 2] += not (fits(e, c) or any(fits(a, c) for a in around) or what == 6 and any(
            fits(("shadow", a[1] if a and a[0] == "shadow" else a, e[2]), c) for a in around))
    return r


def png(path, words, w, h):
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "descent", "tools"))
    import refrender
    refrender.png(path, words, w, h)


def check(args):
    load(args)
    # ---- the model against the original's screen, below its panel; the things' films stand at their first step
    colours = data.palette(data.GAME)
    best = None
    for step in range(32):                      # the sea's whole cycle
        eye = dict(LEVEL.start, turn=LEVEL.turn + step)
        own = land.draw(LEVEL, eye, lambda kind, u, v, light: LEVEL.table[(int(light) >> 16) * 256 + LEVEL.tiles[kind][
            (int(v) >> 16 & 31) * 32 + (int(u) >> 16 & 31)]], None, things=lambda out, cell, kind: THINGS.draw(
                out, eye, cell, kind, lambda c, l: c if l == 32 else LEVEL.table[l * 256 + c], lambda p, l: p and LEVEL.table[l * 256 + p]))
        at = [i for i in range(320 * 72, 64000) if own[i] is not None]
        off = [max(abs(a - b) for a, b in zip(colours[own[i]], colours[LEVEL.screen[i]])) for i in at]
        if best is None or off.count(0) > best[1].count(0):
            best = own, off
    own, off = best
    print("the model against the original's screen, below row 72: %d pixels of ground, %.1f%% the same colour, %.1f%% off by "
          "at most 8 of 255 (the things' films are at their first step here)"
          % (len(off), 100 * off.count(0) / len(off), 100 * sum(o <= 8 for o in off) / len(off)))
    out = os.path.join(args.build, "pictures")
    os.makedirs(out, exist_ok=True)
    back = LEVEL.table[0]
    for name, pixels in (("original", LEVEL.screen), ("model", [back if c is None else c for c in own])):
        png(os.path.join(out, name + ".png"), struct.pack(">64000H", *(data.falcon(colours[c]) for c in pixels)), 320, 200)
    # ---- the Falcon's pictures
    count = args.count or len(REF["eyes"])
    part = (count + args.jobs - 1) // args.jobs
    parts = [(a, min(part, count - a)) for a in range(0, count, part)]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        runs = list(pool.map(lambda p: test(args, "check%03d" % p[0], p[0], p[1], shots=True), parts))
    jobs = [(os.path.join(r["folder"], "SHOTS.BIN"), i, REF["eyes"][a + i]) for (a, n), r in zip(parts, runs) for i in range(n)]
    for n in range(0, count, args.png):
        with open(jobs[n][0], "rb") as f:
            f.seek(jobs[n][1] * W * H * 2)
            png(os.path.join(out, "%03d.png" % n), f.read(W * H * 2), W, H)
    with multiprocessing.get_context("fork").Pool(args.jobs) as pool:
        holes = pool.map(left_out, jobs, 4)     # of all of them: they are rare
        jobs = jobs[::args.every]
        got = pool.map(compare, jobs, 1)
    lost = sum(r["errors"] for r in runs)
    worst = max(range(len(got)), key=lambda i: got[i][2])
    t = [sum(g[i] for g in got) for i in range(9)]
    print("%d pictures, %d lost units, %d pixels left out; %d compared: %.2f%% of the ground unlike the model, %.3f%% not "
          "explained by the texel, light row or pixel beside it, worst picture %d with %.2f%%"
          % (count, lost, sum(holes), len(jobs), 100 * t[1] / t[0], 100 * t[2] / t[0], worst * args.every, 100 * got[worst][2] / (W * H)))
    print("things: %d pixels, %d not the model's, %d of them not explained by the pixel beside it; shadows: %d pixels, "
          "%d darker or brighter than the ground allows, %d not explained"
          % tuple(t[3:]))
    if any(holes):
        print("pixels left out in pictures", [i for i, k in enumerate(holes) if k][:20])
    if lost or any(holes):
        raise SystemExit(1)


def times(args):
    load(args)
    seen = len(REF["eyes"]) - data.PICTURES
    jobs = [("this renderer", dict()), ("without the things", dict(bare=True)), ("the DSP by itself", dict(idle=True)),
            ("with %d ms of game" % GAME, dict(busy=GAME))]
    if seen:                                    # each a jump from the one before, but that costs nothing
        jobs += [("as seen in the original, a flight of all controls", dict(first=data.PICTURES, count=seen)),
                 ("the same without the things", dict(first=data.PICTURES, count=seen, bare=True))]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        got = list(pool.map(lambda j: test(args, "time%d" % j[0], **dict(dict(first=0, count=args.count or data.PICTURES), **j[1][1])), enumerate(jobs)))
    print("| 256x200 | fps | ms a picture | 68030 drawing | sky | waiting for the DSP | units a picture | slowest |")
    print("|---|---:|---:|---:|---:|---:|---:|---:|")
    for (name, _), r in zip(jobs, got):
        ms = 1000 / TICKS / r["pictures"]
        print("| %s | %.2f | %.1f | %.1f | %.1f | %.1f | %d | %.0f |" % (
            name, 1000 / (r["all"] * ms), r["all"] * ms, r["code"] * ms, r["sky"] * ms, r["wait"] * ms,
            r["units"] // r["pictures"], max(r["times"][2:])))


def show(args):
    subprocess.run(command(args, "LAND.TOS") + ["--sound", "off", "--zoom", str(args.zoom)], cwd=os.path.join(args.build, "disk"))


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("what", choices=["check", "time", "show"])
    p.add_argument("--build", required=True)
    p.add_argument("--hatari", required=True)
    p.add_argument("--tos", required=True)
    p.add_argument("--monitor", default="rgb")
    p.add_argument("--vbls", type=int, default=30000)
    p.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 1))
    p.add_argument("--count", type=int, default=0, help="only so many pictures")
    p.add_argument("--every", type=int, default=6, help="compare every so many pictures")
    p.add_argument("--png", type=int, default=30, help="keep every so many pictures as PNG")
    p.add_argument("--zoom", type=int, default=2)
    a = p.parse_args()
    {"check": check, "time": times, "show": show}[a.what](a)
