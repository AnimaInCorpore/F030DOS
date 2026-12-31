#!/usr/bin/env python3
"""The flight demo in Hatari.

  run.py check   places on the way, on the tour and all over the area: nothing left
                 out, no unit lost, and the pixels against tools/refrender.py's way
                 of drawing with the same 14 colours a texture
  run.py robot   somebody plays with the keys: the ship stays in the level and off its
                 walls, and nothing is left out of what it sees
  run.py time    the benchmark's 300 pictures: this renderer, the DSP by itself, and
                 with the 66 ms that a game's logic and light take (FEASIBILITY.md)
  run.py show    a window, to fly in
"""
import argparse
import concurrent.futures
import math
import multiprocessing
import os
import pickle
import shutil
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.normpath(os.path.join(HERE, "..", "build", "flight"))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import refrender                                                        # noqa: E402

TICKS = 38400.0
W, H = 256, 200
MARK = 0xf81f
MAX_TEST = 1024
GAME = 66                       # ms


def command(args, program):
    return [os.path.abspath(args.hatari), "--machine", "falcon", "--cpulevel", "3",
            "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false",
            "--videl-contention", "true", "--dsp", "emu", "--memsize", str(args.memory),
            "--ttram", "0", "--monitor", args.monitor, "--tos", os.path.abspath(args.tos),
            "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit", "off",
            "--harddrive", ".", "--auto", "C:\\" + program, "--log-level", "warn", "--alert-level", "fatal"]


def test(args, name, first, count, step=1, shots=False, idle=False, busy=0, robot=False):
    """One run of TEST.TOS in a folder and a Hatari of its own."""
    folder = os.path.join(BUILD, "runs", name)
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    shutil.copyfile(os.path.join(BUILD, "TEST.TOS"), os.path.join(folder, "TEST.TOS"))
    shutil.copyfile(os.path.join(BUILD, "FLIGHT.DAT"), os.path.join(folder, "FLIGHT.DAT"))
    with open(os.path.join(folder, "TEST.CFG"), "wb") as f:
        f.write(struct.pack(">5I", first, count, step, shots + 2 * idle + 4 * robot, round(busy * TICKS / 1000)))
    result, size = os.path.join(folder, "TEST.RES"), 36 + (12 + 32) * MAX_TEST
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    with open(folder + ".log", "w") as out:
        p = subprocess.Popen(command(args, "TEST.TOS") + ["--sound", "off", "--benchmark", "--run-vbls", str(args.vbls)],
                             cwd=folder, env=env, stdout=out, stderr=subprocess.STDOUT)
        try:
            while p.poll() is None and not (os.path.exists(result) and os.path.getsize(result) == size):
                time.sleep(.3)
        finally:
            if p.poll() is None:
                p.terminate()
                p.wait()
    if not os.path.exists(result) or os.path.getsize(result) != size:
        raise SystemExit("%s: no result from Hatari; see %s.log" % (name, folder))
    d = open(result, "rb").read()
    r = dict(zip("pictures errors units bad_picture bad_units bad_flush all code wait".split(), struct.unpack(">9i", d[:36])))
    shown, code, units = (struct.unpack_from(">%dI" % r["pictures"], d, 36 + 4 * MAX_TEST * i) for i in range(3))
    r["times"] = [(b - a) * 1000 / TICKS for a, b in zip((0,) + shown, shown)]
    r["codes"], r["sizes"], r["folder"] = [c * 1000 / TICKS for c in code], units, folder
    r["places"] = [struct.unpack_from(">3ih9h", d, 36 + 12 * MAX_TEST + 32 * i) for i in range(count)]
    if r["pictures"] != count:
        raise SystemExit("%s: only %d of %d pictures" % (name, r["pictures"], count))
    if r["errors"]:
        print("%s: %d pictures lost units; the last was %d: %d units sent, %d beyond"
              % (name, r["errors"], r["bad_picture"], r["bad_units"], r["bad_flush"]))
    return r


# ---- pictures ----------------------------------------------------------------
REF = DATA = None


def expect(place):
    """Per pixel (texture, u, v, light) as the reference sees it, or None."""
    DATA.path[0] = place
    queue, windows, build = refrender.walk(DATA, 0, 2)
    fb, missing = [None] * (W * H), 0
    for s in reversed(queue):
        wx0, wy0, wx1, wy1 = windows[s]
        for number, (kind, tex, vofs, att, _) in enumerate(DATA.segment(s)):
            pts = build(vofs, att) if kind == "face" else None
            if not pts:
                continue
            missing += (s, number) not in REF["faces"]
            n = len(pts)
            for y in range(max(wy0, math.ceil(min(p[1] for p in pts))), min(wy1, math.ceil(max(p[1] for p in pts)))):
                ends = []
                for i in range(n):
                    a, b = pts[i], pts[(i + 1) % n]
                    if a[1] > b[1]:
                        a, b = b, a
                    if a[1] <= y < b[1]:
                        t = (y - a[1]) / (b[1] - a[1])
                        ends.append([a[k] + t * (b[k] - a[k]) for k in (0, 2, 3, 4, 5)])
                if len(ends) < 2:
                    continue
                l, r = min(ends), max(ends)
                x0, x1 = max(wx0, math.ceil(l[0])), min(wx1, math.ceil(r[0]))
                for x in range(x0, x1):
                    t = (x - l[0]) / (r[0] - l[0])
                    q, qu, qv, li = (l[k] + t * (r[k] - l[k]) for k in (1, 2, 3, 4))
                    fb[y * W + x] = REF["alias"][tex], qu / q, qv / q, li
    return fb, missing


def colour(texture, u, v, light):
    texels, colours = REF["textures"][texture]
    return colours[min(33, max(0, int(light)))][texels[(int(v) & 63) * 64 + (int(u) & 63)]]


def compare(job):
    """A picture: pixels nothing drew, pixels unlike the reference, and those that no
    texel next to the right one, nor a neighbour's, explains."""
    number, place, path, at, full = job
    with open(path, "rb") as f:
        f.seek(at * W * H * 2)
        got = struct.unpack(">%dH" % (W * H), f.read(W * H * 2))
    holes = got.count(MARK)
    if not full and not holes:
        return number, holes, 0, 0, 0, 0
    fb, missing = expect(place)
    # where the level's own seams do not meet, the reference leaves out as many
    own = fb.count(None)
    holes = holes if own > 50 else max(0, holes - 2 * own)
    unlike = unexplained = empty = 0
    for i, c in enumerate(got):
        e = fb[i]
        if e is None:
            empty += 1
            continue
        if colour(*e) == c:
            continue
        unlike += 1
        y, x = divmod(i, W)
        ok = False
        for dy, dx in ((0, 0), (0, 1), (0, -1), (1, 0), (-1, 0)):
            if not (0 <= y + dy < H and 0 <= x + dx < W) or fb[(y + dy) * W + x + dx] is None:
                continue
            t, u, v, l = fb[(y + dy) * W + x + dx]
            # a pixel at a slant covers many texels: allow for those beside it
            for du in (0, -1, 1):
                for dv in (0, -1, 1):
                    for dl in (0, 1, -1):
                        if colour(t, u + du, v + dv, l + dl) == c:
                            ok = True
                            break
                    if ok:
                        break
                if ok:
                    break
            if ok:
                break
        unexplained += not ok
    return number, holes, unlike, unexplained, empty, missing


def robot(args):
    """Random keys from places all over the area."""
    import convert
    import data
    load_reference()
    segs, verts, solid = REF["segs"], REF["verts"], REF["solid"]
    count = args.count or 120
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        runs = list(pool.map(lambda i: test(args, "robot%d" % i, 300 + 37 * i, count, shots=True, robot=True), range(8)))
    worst, askew, outside, been, way = 9.0, 0.0, 0, set(), 0.0
    jobs = []
    for r in runs:
        before = None
        for i, (x, y, z, cell, *m) in enumerate(r["places"]):
            cell = REF["cells"][cell]
            eye = [c / refrender.UNIT for c in (x, y, z)]
            been.add(cell)
            way += math.dist(eye, before) if before else 0
            before = eye
            outside += convert.depth(verts, segs[cell], eye) < -.02
            if i:                               # (the place it starts from may be closer)
                worst = min([worst] + [data.away(eye, w) for w in solid[cell]])
            rows = [[a / 16384 for a in m[k:k + 3]] for k in (0, 3, 6)]
            for a in range(3):
                for b in range(3):
                    askew = max(askew, abs(sum(p * q for p, q in zip(rows[a], rows[b])) - (a == b)))
            place = data.as_path(((x, y, z), m, cell))
            jobs.append((len(jobs), place, os.path.join(r["folder"], "SHOTS.BIN"), i, len(jobs) % args.every == 0))
    with multiprocessing.get_context("fork").Pool(args.jobs) as pool:
        got = pool.map(compare, jobs, 1)
    full = [g for g, j in zip(got, jobs) if j[4]]
    holes = [(g[0], g[1]) for g in got if g[1]]
    lost = sum(r["errors"] for r in runs)
    print("%d pictures of %d flights, %.0f units through %d cells: %d eyes outside their cell, %.2f units from a wall at "
          "the closest, axes askew by %.4f at most" % (len(got), len(runs), way, len(been), outside, worst, askew))
    print("%d lost units, %d with pixels left out (%d pixels, worst %s); of %d compared %.3f%% of the pixels not explained, "
          "%d faces not in the DSP's data" % (lost, len(holes), sum(h for _, h in holes), max(holes, key=lambda h: h[1], default="-"),
                                              len(full), 100 * sum(g[3] for g in full) / (W * H * len(full)), sum(g[5] for g in full)))
    if lost or holes or outside or worst < 1.7:
        raise SystemExit(1)


def picture_png(path, at, out):
    with open(path, "rb") as f:
        f.seek(at * W * H * 2)
        refrender.png(out, f.read(W * H * 2), W, H)


def load_reference():
    global REF, DATA
    REF = pickle.load(open(os.path.join(BUILD, "reference.pickle"), "rb"))
    DATA = refrender.Data(os.path.join(BUILD, "level"))
    assert not any(MARK in colours for _, table in REF["textures"].values() for colours in table)


def check(args):
    load_reference()
    places = REF["test"]
    count = len(places) if not args.count else args.count
    part = (count + args.jobs - 1) // args.jobs
    parts = [(a, min(part, count - a)) for a in range(0, count, part)]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        runs = list(pool.map(lambda p: test(args, "check%03d" % p[0], p[0], p[1], shots=True), parts))
    jobs = [(a + i, places[a + i], os.path.join(r["folder"], "SHOTS.BIN"), i, (a + i) % args.every == 0)
            for (a, n), r in zip(parts, runs) for i in range(n)]
    with multiprocessing.get_context("fork").Pool(args.jobs) as pool:
        got = pool.map(compare, jobs, 1)
    full = [g for g, j in zip(got, jobs) if j[4]]
    holes = [(g[0], g[1]) for g in got if g[1]]
    lost = sum(r["errors"] for r in runs)
    print("%d pictures, %d that lost units, %d with pixels left out (%d pixels)"
          % (len(got), lost, len(holes), sum(h for _, h in holes)))
    for n, h in sorted(holes, key=lambda a: -a[1])[:8]:
        print("  picture %d: %d" % (n, h))
    pixels = W * H * len(full)
    print("%d compared pixel by pixel: %.2f%% exactly the reference's, %.3f%% not explained by a texel or pixel beside it, "
          "worst picture %d with %.2f%%; the reference leaves out %d; %d faces not in the DSP's data"
          % (len(full), 100 - 100 * sum(g[2] for g in full) / pixels, 100 * sum(g[3] for g in full) / pixels,
             max(full, key=lambda g: g[3])[0], 100 * max(g[3] for g in full) / (W * H), sum(g[4] for g in full), sum(g[5] for g in full)))
    out = os.path.join(BUILD, "pictures")
    os.makedirs(out, exist_ok=True)
    wanted = {int(n) for n in args.png.split(",") if n}
    for number, _, path, at, _ in jobs:
        if number in wanted:
            picture_png(path, at, os.path.join(out, "%03d.png" % number))
    if lost or holes:
        raise SystemExit(1)


def times(args):
    jobs = [("this renderer", dict()), ("the DSP by itself", dict(idle=True)),
            ("with %d ms of game" % GAME, dict(busy=GAME))]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        got = list(pool.map(lambda j: test(args, "time%d" % j[0], 0, args.count or 300, **j[1][1]), enumerate(jobs)))
    print("| 256x200, 300 pictures of the way | fps | ms a picture | 68030 drawing | waiting for the DSP | units a picture | slowest |")
    print("|---|---:|---:|---:|---:|---:|---:|")
    for (name, _), r in zip(jobs, got):
        n = r["pictures"]
        ms = 1000 / TICKS / n
        print("| %s | %.2f | %.1f | %.1f | %.1f | %d | %.0f |" % (
            name, 1000 / (r["all"] * ms), r["all"] * ms, r["code"] * ms, r["wait"] * ms, r["units"] // n, max(r["times"][2:])))
    print("most units in a picture: %d" % max(got[0]["sizes"]))


def show(args):
    subprocess.run(command(args, "FLIGHT.TOS") + ["--sound", "off", "--zoom", str(args.zoom)], cwd=os.path.join(BUILD, "disk"))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("what", choices=["check", "robot", "time", "show"])
    p.add_argument("--hatari", required=True)
    p.add_argument("--tos", required=True)
    p.add_argument("--monitor", default="rgb", help="rgb, as the benchmark's, or vga")
    p.add_argument("--memory", type=int, default=4)
    p.add_argument("--vbls", type=int, default=60000)
    p.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 1))
    p.add_argument("--count", type=int, default=0, help="only so many places")
    p.add_argument("--every", type=int, default=10, help="compare every so many pictures in full")
    p.add_argument("--build", default=BUILD, help="folder of the build, to try variants")
    p.add_argument("--zoom", type=int, default=2, help="of the window to fly in")
    p.add_argument("--png", default="0,100,200,299,320,400,650", help="pictures to keep as PNG")
    args = p.parse_args()
    globals()["BUILD"] = os.path.abspath(args.build)
    {"check": check, "robot": robot, "time": times, "show": show}[args.what](args)


if __name__ == "__main__":
    main()
