#!/usr/bin/env python3
"""Play levels on the PC and, in Hatari, on the Falcon: both must agree in every
object of every picture; then say how long the Falcon took.  The PC always uses the
original wall check and rays, the Falcon the fast ones (walls.c, rays.c) unless
--original or --old-rays is given.

  run.py --hatari PATH --tos PATH                  the runs of the notes
  run.py --hatari PATH --tos PATH LEVEL[:DIFFICULTY[:RATE[:PICTURES]]]...
  run.py --hatari PATH --tos PATH --profile NM LEVEL...    where the time goes:
         the program counter at every 200 Hz interrupt (NM: the compiler's nm)
  run.py --hatari PATH --tos PATH --light FOLDER   the original's moving light, timed:
         the game that ../tools/light.py left in FOLDER (OUTDIR/game)
"""
import argparse
import bisect
import concurrent.futures
import os
import shutil
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
BUILD = os.path.normpath(os.path.join(HERE, "..", "build", "logic"))
GAME = os.path.normpath(os.path.join(HERE, "..", "build", "game"))
RUNS = os.path.join(BUILD, "runs")
HEAD = ("magic planned done level difficulty rate profile overflows int3s unexpected over_at moved "
        "segments vertices robots left").split()
PICTURE = "hash time objects robots segment fighting ai physics weapon fvi n_ai n_physics n_weapon n_fvi prepared light".split()
TICKS = 38400.0
PARTS = "ai physics weapon fvi".split()
# level 1 from the start to the exit; the same in finer steps; heavier ones
RUNS_OF_THE_NOTES = ["1:1:5:2000", "1:1:10", "7", "9", "15", "24"]


def read(folder):
    """RESULT.BIN as (header, pictures); None as long as it is not all there."""
    try:
        data = open(os.path.join(folder, "RESULT.BIN"), "rb").read()
    except OSError:
        return None
    if len(data) < 64:
        return None
    order = ">" if data[:4] == b"DLOG" else "<"
    head = dict(zip(HEAD, struct.unpack_from(order + "16I", data)))
    if len(data) != 64 + 64 * head["done"]:
        return None
    return head, [dict(zip(PICTURE, p)) for p in struct.iter_unpack(order + "16I", data[64:])]


def folder_for(name, config):
    folder = os.path.join(RUNS, name)
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder, exist_ok=True)
    for f in ("DESCENT.HOG", "DESCENT.PIG"):
        try:
            os.link(os.path.join(GAME, f), os.path.join(folder, f))
        except OSError:
            shutil.copyfile(os.path.join(GAME, f), os.path.join(folder, f))
    with open(os.path.join(folder, "LOGIC.CFG"), "w", newline="\n") as f:
        f.write(" ".join(map(str, config)) + "\n")
    return folder


def failed(folder):
    path = os.path.join(folder, "ERROR.TXT")
    return open(path).read().strip() if os.path.exists(path) else "no result; see " + folder


def pc(name, config):
    folder = folder_for(name, config)
    subprocess.run([os.path.join(BUILD, "pc", "logic.exe")], cwd=folder, stdout=subprocess.DEVNULL)
    return read(folder) or sys.exit(failed(folder))


def profile(args, folder):
    """Hatari's trace has the program counter at each Timer C interrupt."""
    names = []
    for line in subprocess.run([args.profile, "-n", os.path.join(folder, "LOGIC.TOS")], capture_output=True, text=True).stdout.splitlines():
        p = line.split()
        if len(p) == 3 and p[1] in "tT" and not p[2].startswith((".", "L")):
            names.append((int(p[0], 16), p[2]))
    starts = [a for a, _ in names]
    base, counts, sampling = None, {}, False
    for line in open(os.path.join(folder, "trace.log"), errors="replace"):
        if line.startswith("GEMDOS"):
            if base is None and "Mshrink(0x" in line and "Pexec" not in line:
                base = int(line.split("Mshrink(0x")[1].split(",")[0], 16) + 256
            if "Super(0x0)" in line:                # the last one before the results is the game's
                counts, sampling = {}, True
            elif "Super(" in line:
                sampling = False
            elif "RESULT.BIN" in line:
                break
            elif "LOGIC.TOS" in line:
                base = None
        elif sampling and line.startswith("cpu exception 30 vector 114"):
            pc = int(line.split("currpc ")[1].split()[0], 16) - base
            i = bisect.bisect_right(starts, pc) - 1
            name = names[i][1] if 0 <= i and pc < starts[-1] + 4096 else "(TOS)"
            counts[name] = counts.get(name, 0) + 1
    return counts


def falcon(args, name, config, played, more=()):
    """played: the PC's run, whose controls are repeated"""
    if played:
        there = played.result()
        if there[0]["moved"]:       # the pilot did more than steer
            played = None
    folder = folder_for(name, config)
    if played:
        shutil.copyfile(os.path.join(RUNS, name.rsplit("_", 1)[0] + "_pc", "CONTROLS.TXT"), os.path.join(folder, "CONTROLS.TXT"))
    for f in more:
        shutil.copyfile(os.path.join(RUNS, name.rsplit("_", 1)[0] + "_pc", f), os.path.join(folder, f))
    shutil.copyfile(os.path.join(BUILD, args.build, "LOGIC.TOS"), os.path.join(folder, "LOGIC.TOS"))
    cmd = [os.path.abspath(args.hatari), "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16",
           "--cpu-exact", "true", "--mmu", "false", "--videl-contention", "true", "--dsp", "emu",
           "--memsize", "14", "--ttram", "0", "--monitor", "rgb", "--tos", os.path.abspath(args.tos),
           "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit", "off", "--sound", "off",
           "--harddrive", ".", "--auto", "C:\\LOGIC.TOS", "--benchmark", "--run-vbls", str(args.vbls),
           "--log-level", "warn", "--alert-level", "fatal"]
    if args.profile:
        cmd += ["--trace", "cpu_exception,gemdos", "--trace-file", "trace.log"]
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    path = os.path.join(folder, "hatari.log")
    with open(path, "w") as log:
        proc = subprocess.Popen(cmd, cwd=folder, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            while proc.poll() is None and not read(folder) and not os.path.exists(os.path.join(folder, "ERROR.TXT")):
                time.sleep(0.5)
                if "remaining at program" in open(path).read():     # it crashed with a file open
                    break
            time.sleep(0.5)
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait()
    return read(folder)


def light(args):
    """set_dynamic_light in every step, for the cells in view that VIEW.BIN lists."""
    name = "light"
    config = open(os.path.join(args.light, "LOGIC.CFG")).read().split()
    folder = os.path.join(RUNS, name + "_pc")
    shutil.rmtree(folder, ignore_errors=True)
    shutil.copytree(args.light, folder)
    there = read(folder)
    config = [int(x) for x in config[:4]] + [0, -1] + args.fast + [0, 2]

    class Played:
        result = staticmethod(lambda: there)
    here = falcon(args, name + "_f0", config, Played, ["VIEW.BIN"]) or sys.exit(failed(os.path.join(RUNS, name + "_f0")))
    at = compare(there, here)
    if at is not None:
        sys.exit("PC and Falcon differ from picture %d on" % at)
    ms = [p["light"] * 1000 / TICKS for p in here[1]]
    for what, t in ("all steps", ms), ("fights", [t for t, p in zip(ms, here[1]) if p["fighting"]]):
        t = sorted(t)
        print("moving light, %s: %d, %.1f ms a step, median %.1f, 95 of 100 below %.1f, worst %.1f" % (
            what, len(t), sum(t) / len(t), t[len(t) // 2], t[len(t) * 95 // 100], t[-1]))


def compare(a, b):
    """The first picture in which the two games differ, or None."""
    for i, (p, q) in enumerate(zip(a[1], b[1])):
        if p["hash"] != q["hash"]:
            return i
    return None if len(a[1]) == len(b[1]) else min(len(a[1]), len(b[1]))


def explain(args, name, config, at):
    """Both again up to that picture: what is different?"""
    folders = [os.path.join(RUNS, name + end) for end in ("_pcd", "_fd")]
    pc(name + "_pcd", config + [0, at, 0, 0])
    falcon(args, name + "_fd", config + [0, at] + args.fast, None)
    lists = [open(os.path.join(f, "DUMP.TXT")).read().splitlines() for f in folders]
    for a, b in list(p for p in zip(*lists) if p[0] != p[1])[:6]:
        print("  PC     %s\n  Falcon %s" % (a, b))
    print("  %d and %d lines" % tuple(map(len, lists)))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("runs", nargs="*", default=None)
    ap.add_argument("--hatari", required=True)
    ap.add_argument("--tos", required=True)
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) - 4))
    ap.add_argument("--vbls", type=int, default=60000)
    ap.add_argument("--build", default="falcon", help="folder of LOGIC.TOS in build/logic")
    ap.add_argument("--original", action="store_true", help="the original wall check and rays on the Falcon too")
    ap.add_argument("--old-rays", action="store_true", help="only the original rays there")
    ap.add_argument("--profile", metavar="NM")
    ap.add_argument("--light", metavar="FOLDER")
    ap.add_argument("--no-parts", action="store_true", help="total times only")
    args = ap.parse_args()
    args.no_parts |= bool(args.profile)
    args.fast = [0, 0] if args.original else [1, 0] if args.old_rays else [1, 1]     # walls, rays
    if args.light:
        light(args)
        return
    suffix = ("" if args.build == "falcon" else "-" + args.build) + ("-original" if args.original else "-oldrays" if args.old_rays else "")
    runs = []
    for r in args.runs or RUNS_OF_THE_NOTES:
        v = [int(x) for x in r.split(":")]
        runs.append(tuple(v + [1, 5, 400][len(v) - 1:]))

    began = time.time()
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        jobs = []
        for level, difficulty, rate, pictures in runs:
            name = "%02d_%d_%02d%s" % (level, difficulty, rate, suffix)
            config = [level, difficulty, pictures, rate]
            played = pool.submit(pc, name + "_pc", config + [0, -1, 0, 0])
            jobs.append([played] + [pool.submit(falcon, args, name + "_f%d" % p, config + [p, -1] + args.fast, played)
                                    for p in ((0,) if args.no_parts else (0, 1))])
        results = [[j.result() for j in job] for job in jobs]

    bad = False
    print("| level | difficulty | step | pictures | robots | ms a picture | median | 95 of 100 | worst | robots' minds | movement | shots | rays (in those) | rays |")
    print("|---:|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
    for (level, difficulty, rate, pictures), (there, *here) in zip(runs, results):
        name = "%02d_%d_%02d%s" % (level, difficulty, rate, suffix)
        if not all(here):
            sys.exit(failed(os.path.join(RUNS, name + "_f%d" % here.index(None))))
        for h in here:
            at = compare(there, h)
            if at is not None:
                print("level %d: PC and Falcon differ from picture %d on" % (level, at))
                explain(args, name, [level, difficulty, pictures, rate], at)
                bad = True
                break
        t = sorted(p["time"] * 1000 / TICKS for p in here[0][1])
        n = len(t)
        line = "| %d | %d | 1/%d s | %d | %d -> %d | %.1f | %.1f | %.1f | %.1f |" % (
            level, difficulty, rate, n, here[0][0]["robots"], here[0][0]["left"], sum(t) / n, t[n // 2], t[n * 95 // 100], t[-1])
        if len(here) > 1:
            q = here[1][1]
            line += "".join(" %.1f |" % (sum(p[k] for p in q) / n * 1000 / TICKS) for k in PARTS)
            line += " %.1f |" % (sum(p["n_fvi"] for p in q) / n)
        print(line)
        if args.profile:
            counts = profile(args, os.path.join(RUNS, name + "_f0"))
            for own in ("controls", "look", "add", "add_vector", "main", "gettime"):
                counts.pop(own, None)
            total = sum(counts.values())
            for f, c in sorted(counts.items(), key=lambda x: -x[1])[:30]:
                print("  %5.1f %%  %6.1f ms  %s" % (100.0 * c / total, sum(t) / n * c / total, f))
        h = there[0]
        if h["overflows"] or h["int3s"] or h["unexpected"] or h["moved"]:
            print("  level %d: %d overflows, %d \"cannot happen\", %d calls of functions left out, pilot moved %d times" % (
                level, h["overflows"], h["int3s"], h["unexpected"], h["moved"]))
    if args.fast[0]:
        print("making the walls' data, once a level: %.0f to %.0f ms" % tuple(
            f(here[0][1][0]["prepared"] * 1000 / TICKS for _, *here in results) for f in (min, max)))
    print("(%.0f s; the PC and the Falcon %s)" % (time.time() - began, "DIFFER" if bad else "played the same game to the bit"))
    sys.exit(bad)


if __name__ == "__main__":
    main()
