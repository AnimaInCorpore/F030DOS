#!/usr/bin/env python3
"""The landscape test in Hatari.

  run.py check   the model (land.py) against the original's own screen, then the Falcon's
                 pictures against the model with the same 14 colours a tile
  run.py time    the flight's 300 pictures: as they are, the DSP by itself, with waiting for a game
  run.py show    a window: the flight again and again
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

TICKS = 38400.0
W, H = data.W, data.H
MARK = 0xf81f
MAX_TEST = 1024
HEAD = 40
GAME = 30                       # ms


def command(args, program):
    return [os.path.abspath(args.hatari), "--machine", "falcon", "--cpulevel", "3",
            "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false",
            "--videl-contention", "true", "--dsp", "emu", "--memsize", "4",
            "--ttram", "0", "--monitor", args.monitor, "--tos", os.path.abspath(args.tos),
            "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit", "off",
            "--harddrive", ".", "--auto", "C:\\" + program, "--log-level", "warn", "--alert-level", "fatal"]


def test(args, name, first, count, shots=False, idle=False, busy=0):
    """One run of TEST.TOS in a folder and a Hatari of its own."""
    folder = os.path.join(args.build, "runs", name)
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    for n in ("TEST.TOS", "LAND.DAT"):
        shutil.copyfile(os.path.join(args.build, n), os.path.join(folder, n))
    with open(os.path.join(folder, "TEST.CFG"), "wb") as f:
        f.write(struct.pack(">4I", first, count, shots + 2 * idle, round(busy * TICKS / 1000)))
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
    r = dict(zip("pictures errors units bad_picture bad_units bad_flush all code wait sky".split(), struct.unpack(">10i", d[:HEAD])))
    shown, code, units = (struct.unpack_from(">%dI" % r["pictures"], d, HEAD + 4 * MAX_TEST * i) for i in range(3))
    r["times"] = [(b - a) * 1000 / TICKS for a, b in zip((0,) + shown, shown)]
    r["codes"], r["sizes"], r["folder"] = [c * 1000 / TICKS for c in code], units, folder
    if r["pictures"] != count:
        raise SystemExit("%s: only %d of %d pictures" % (name, r["pictures"], count))
    if r["errors"]:
        print("%s: %d pictures lost units; the last was %d: %d units sent, %d beyond"
              % (name, r["errors"], r["bad_picture"], r["bad_units"], r["bad_flush"]))
    return r


REF = LEVEL = None


def load(args):
    global REF, LEVEL
    REF = pickle.load(open(os.path.join(args.build, "reference.pickle"), "rb"))
    LEVEL = land.Level(os.path.join(args.build, "level.mem"))


def colour(kind, u, v, light):
    texels, colours = REF["tiles"][kind]
    return colours[max(0, min(63, light))][texels[(v & 31) * 32 + (u & 31)]]


def compare(job):
    """Pixels nothing drew where the model has ground, pixels unlike the model, and those that
    neither the texel beside it, nor one light row more or less, nor the next pixel explains."""
    path, at, eye = job
    with open(path, "rb") as f:
        f.seek(at * W * H * 2)
        got = struct.unpack(">%dH" % (W * H), f.read(W * H * 2))
    want = land.draw(LEVEL, eye, lambda *p: p, None)
    holes = unlike = unexplained = 0
    for i, c in enumerate(got):
        e = want[i]
        y, x = divmod(i, W)
        if c == MARK or e is None:
            around = [want[b * W + a] for a in (x - 1, x, x + 1) for b in (y - 1, y, y + 1) if 0 <= a < W and 0 <= b < H]
            if c == MARK:
                holes += None not in around
            elif c != REF["sky"]:
                unexplained += all(a is None for a in around)
            continue
        if c == colour(e[0], int(e[1]) >> 16, int(e[2]) >> 16, int(e[3]) >> 16):
            continue
        unlike += 1
        ok = False
        for dy, dx in ((0, 0), (0, 1), (0, -1), (1, 0), (-1, 0)):
            if not (0 <= y + dy < H and 0 <= x + dx < W):
                continue
            n = want[(y + dy) * W + x + dx]
            if n is None:
                ok = ok or c == REF["sky"]
                continue
            kind, u, v, light = n[0], *(int(k) >> 16 for k in n[1:])
            if any(colour(kind, u + a, v + b, light + l) == c for a in (0, -1, 1) for b in (0, -1, 1) for l in (0, 1, -1, 2, -2)):
                ok = True
                break
        unexplained += not ok
    return holes, unlike, unexplained


def png(path, words, w, h):
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "descent", "tools"))
    import refrender
    refrender.png(path, words, w, h)


def check(args):
    load(args)
    # ---- the model against the original's screen, below its panel; sprites are not in it
    colours = data.palette(data.GAME)
    best = None
    for step in range(32):                      # the sea's whole cycle
        eye = dict(LEVEL.start, turn=LEVEL.turn + step)
        own = land.draw(LEVEL, eye, lambda kind, u, v, light: LEVEL.table[(int(light) >> 16) * 256 + LEVEL.tiles[kind][
            (int(v) >> 16 & 31) * 32 + (int(u) >> 16 & 31)]], None)
        at = [i for i in range(320 * 72, 64000) if own[i] is not None]
        off = [max(abs(a - b) for a, b in zip(colours[own[i]], colours[LEVEL.screen[i]])) for i in at]
        if best is None or off.count(0) > best[1].count(0):
            best = own, off
    own, off = best
    print("the model against the original's screen, below row 72: %d pixels of ground, %.1f%% the same colour, %.1f%% off by "
          "at most 8 of 255 (the original has sprites there)"
          % (len(off), 100 * off.count(0) / len(off), 100 * sum(o <= 8 for o in off) / len(off)))
    out = os.path.join(args.build, "pictures")
    os.makedirs(out, exist_ok=True)
    back = LEVEL.table[0]
    for name, pixels in (("original", LEVEL.screen), ("model", [back if c is None else c for c in own])):
        png(os.path.join(out, name + ".png"), struct.pack(">64000H", *(data.falcon(colours[c]) for c in pixels)), 320, 200)
    # ---- the Falcon's pictures
    count = args.count or data.PICTURES
    part = (count + args.jobs - 1) // args.jobs
    parts = [(a, min(part, count - a)) for a in range(0, count, part)]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        runs = list(pool.map(lambda p: test(args, "check%03d" % p[0], p[0], p[1], shots=True), parts))
    jobs = [(os.path.join(r["folder"], "SHOTS.BIN"), i, REF["eyes"][a + i]) for (a, n), r in zip(parts, runs) for i in range(n)]
    for n in range(0, count, args.png):
        with open(jobs[n][0], "rb") as f:
            f.seek(jobs[n][1] * W * H * 2)
            png(os.path.join(out, "%03d.png" % n), f.read(W * H * 2), W, H)
    jobs = jobs[::args.every]
    with multiprocessing.get_context("fork").Pool(args.jobs) as pool:
        got = pool.map(compare, jobs, 1)
    lost, n = sum(r["errors"] for r in runs), len(jobs) * W * H
    worst = max(range(len(got)), key=lambda i: got[i][2])
    print("%d pictures, %d lost units; %d compared: %d pixels left out, %.2f%% unlike the model, %.3f%% not explained by the "
          "texel, light row or pixel beside it, worst picture %d with %.2f%%"
          % (count, lost, len(jobs), sum(g[0] for g in got), 100 * sum(g[1] for g in got) / n, 100 * sum(g[2] for g in got) / n,
             worst * args.every, 100 * got[worst][2] / (W * H)))
    if lost or sum(g[0] for g in got):
        raise SystemExit(1)


def times(args):
    jobs = [("this renderer", dict()), ("the DSP by itself", dict(idle=True)), ("with %d ms of game" % GAME, dict(busy=GAME))]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        got = list(pool.map(lambda j: test(args, "time%d" % j[0], 0, args.count or data.PICTURES, **j[1][1]), enumerate(jobs)))
    print("| 256x200, %d pictures | fps | ms a picture | 68030 drawing | sky | waiting for the DSP | units a picture | slowest |"
          % got[0]["pictures"])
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
