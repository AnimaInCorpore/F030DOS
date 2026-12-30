#!/usr/bin/env python3
"""What moving light costs: times the level as it is played.

  fight.py --hatari PATH --tos PATH [--fights ../build/fight] [--jobs 6]
           [--variants 2/1/7,2/1/39,2/1/167,2/1/183]

FIGHTS holds what ../tools/light.py made: flights 1 to 4 of the played game, each
with the level's own light (still), with the headlight (head) and with every light
(all).  The game's own steps and the original's calculation of the light come from
`../logic/run.py --light FIGHTS/game`, which has to run first; they are added to the
pictures one by one.  `make fight` does all of it.

  fight.py --hatari PATH --tos PATH --show ../build/show/1_all [--slow 2] [--variants 2/1/183]

shows a flight of light.py's in a window, with as many pictures a second as the game would
have: before each the program waits as long as the game's own step and its light took
there.  --slow is what light.py was given: so many pictures a step, so the ship is that
much slower.  `make show` flies all 1,200 steps at half the speed, four times over;
closing the window ends it.
"""
import argparse
import concurrent.futures
import contextlib
import importlib.util
import io
import os
import shutil
import struct
import subprocess

import run

LOGIC = os.path.join(run.HERE, "..", "logic", "run.py")
STEPS = os.path.join(run.HERE, "..", "build", "logic", "runs", "light_f0")
KINDS = ("still", "head", "all")
COUNT = 300


def part(sorted_values, share):
    return sorted_values[min(len(sorted_values) - 1, int(share * len(sorted_values)))]


def steps():
    """Per step of the game, in ms: the logic and the light together, the light alone."""
    spec = importlib.util.spec_from_file_location("logic_run", LOGIC)
    logic = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(logic)
    return [((p["time"] + p["light"]) * 1000.0 / run.TICKS, p["light"] * 1000.0 / run.TICKS)
            for p in logic.read(STEPS)[1]]


def show(args, variants):
    folder = os.path.abspath(args.show)
    count = os.path.getsize(os.path.join(folder, "PATH.BIN")) // 52
    first = (int(os.path.basename(folder).split("_")[0]) - 1) * count // args.slow
    waits = [ms for ms, _ in steps()[first:first + count // args.slow] for _ in range(args.slow)]
    if len(waits) != count:
        raise SystemExit("%d pictures, but steps for %d: is --slow what light.py was given?" % (count, len(waits)))
    for name in run.PROGRAM[:2]:
        shutil.copyfile(os.path.join(run.DISK, name), os.path.join(folder, name))
    with open(os.path.join(folder, "STEPS.BIN"), "wb") as f:
        for ms in waits:
            f.write(struct.pack(">I", round(ms * run.TICKS / 1000)))
    run.clean(folder)
    run.write_config(folder, [v + (count, 0) for v in variants])
    subprocess.run([os.path.abspath(args.hatari), "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16",
                    "--cpu-exact", "true", "--mmu", "false", "--videl-contention", "true", "--dsp", "emu",
                    "--memsize", "14", "--ttram", "0", "--monitor", args.monitor, "--tos", os.path.abspath(args.tos),
                    "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit", "off", "--sound", "off",
                    "--window", "--zoom", "2", "--harddrive", ".", "--auto", "C:\\BENCH.TOS"], cwd=folder)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--hatari", required=True)
    ap.add_argument("--tos", required=True)
    ap.add_argument("--fights", default=os.path.join(run.HERE, "..", "build", "fight"))
    ap.add_argument("--variants", help="mode/kernel/flags,... as for run.py")
    ap.add_argument("--show", metavar="FLIGHT")
    ap.add_argument("--slow", type=int, default=1, help="with --show: pictures a step")
    ap.add_argument("--jobs", type=int, default=6, help="how many Hataris at a time")
    ap.add_argument("--monitor", default="rgb")
    ap.add_argument("--vbls", type=int, default=90000)
    args = ap.parse_args()
    names = args.variants or (",".join(["2/1/183"] * 4) if args.show else "2/1/7,2/1/39,2/1/167,2/1/183")
    variants = [tuple(int(x) for x in v.split("/")) for v in names.split(",")]
    if args.show:
        show(args, variants)
        return
    flights = sorted(int(d[:-4]) for d in os.listdir(args.fights) if d.endswith("_all"))
    base = run.RUNS + "_fight"
    shutil.rmtree(base, ignore_errors=True)

    def fly(job):
        variant, flight, kind = job
        folder = os.path.join(base, "%d_%s_%d_%d_%d" % ((flight, kind) + variant))
        shutil.copytree(os.path.join(args.fights, "%d_%s" % (flight, kind)), folder)
        for name in run.PROGRAM[:2]:
            shutil.copyfile(os.path.join(run.DISK, name), os.path.join(folder, name))
        row = run.hatari(args, [variant + (COUNT, 0)], folder)[1][0]
        return row, run.picture_times(folder, 0, COUNT)

    jobs = [(v, f, k) for v in variants for f in flights for k in KINDS]
    with contextlib.redirect_stdout(io.StringIO()), concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        got = dict(zip(jobs, pool.map(fly, jobs)))

    print("ms a picture, the first of each flight left out")
    print("%-9s %6s %-5s %7s %7s %7s %7s %8s %9s %6s"
          % ("variant", "flight", "light", "mean", "median", "95 %", "slowest", "shading", "textures", "most"))
    for (variant, flight, kind), (row, (_, times, made)) in got.items():
        t = sorted(times[1:])
        print("%-9s %6d %-5s %7.1f %7.1f %7.1f %7.1f %8.1f %9.1f %6d"
              % ("%d/%d/%d" % variant, flight, kind, sum(t) / len(t), part(t, .5), part(t, .95), t[-1],
                 1000.0 * row["copy"] / run.TICKS / COUNT, sum(made[1:]) / len(t), max(made[1:])))
    if not os.path.exists(STEPS):
        print("no sums: ../logic/run.py --light has not run")
        return
    game = steps()
    print("\nwith the game's own step and its light, picture by picture, light: all")
    print("%-9s %8s %6s %7s %7s %7s %9s %9s %9s"
          % ("variant", "mean", "fps", "median", "95 %", "slowest", "> 200 ms", "> 250 ms", "> 300 ms"))
    for variant in variants:
        t = sorted(ms + game[(flight - 1) * COUNT + i][0] for flight in flights
                   for i, ms in enumerate(got[variant, flight, "all"][1][1]) if i)
        print("%-9s %8.1f %6.2f %7.1f %7.1f %7.1f %8.1f%% %8.1f%% %8.1f%%"
              % (("%d/%d/%d" % variant, sum(t) / len(t), 1000 * len(t) / sum(t), part(t, .5), part(t, .95), t[-1])
                 + tuple(100.0 * sum(x > most for x in t) / len(t) for most in (200, 250, 300))))
    light = [ms for _, ms in game[:len(flights) * COUNT]]
    print("the light alone: %.1f ms a step" % (sum(light) / len(light)))


if __name__ == "__main__":
    main()
