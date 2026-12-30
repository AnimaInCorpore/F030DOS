#!/usr/bin/env python3
"""Run the fly-through benchmark in Hatari and report the times.

  run.py --hatari PATH --tos PATH            time every variant (300 pictures)
  run.py --hatari PATH --tos PATH --check    every picture without holes, and
                                             some against tools/refrender.py's
  run.py --package DIR                       a folder for a real Falcon
  run.py --hatari PATH --tos PATH --rehearse DIR
                                             run that folder here, keep what a
                                             good machine should bring back
  run.py --read DIR                          what a Falcon brought back
"""
import argparse
import array
import concurrent.futures
import glob
import os
import shutil
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
DISK = os.path.normpath(os.path.join(HERE, "..", "build", "disk"))
REF = os.path.normpath(os.path.join(HERE, "..", "build", "ref"))
CHECK = os.path.normpath(os.path.join(HERE, "..", "build", "check"))
RUNS = os.path.normpath(os.path.join(HERE, "..", "build", "runs"))
EXPECTED = os.path.normpath(os.path.join(HERE, "..", "build", "falcon", "expected"))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))

MODES = ["256x240", "128x120 doubled", "256x200"]
KERNELS = ["per pixel", "per 16 pixels", "nothing drawn"]
TICKS = 38400.0
PIXELS = 256 * 240  # the screen, in every mode
VIEW = [256 * 240, 256 * 240, 256 * 200]  # what the 3D view covers of it, from the top

# mode, kernel, flags (1: port read without polling, 2: data cache on,
# 4: the spans come by DMA instead of over the host port, 16: texels two pixels
# wide or wider are drawn in pairs; that only at 256x240 and 256x200, by DMA;
# 32: from textures stored already shaded, by DMA, with kernel 1, or with kernel 2
# the DSP's part of that alone; 64: the way is flown twice and the second time
# timed, when every shaded texture it needs is there; 128: textures of near cells are
# shaded ahead, with 32 and kernel 1)
DMA = 4
PAIRS = 16
SHADED = 32
AGAIN = 64
AHEAD = 128
VARIANTS = [(m, k, f) for m in (0, 1) for k in (0, 1, 2) for f in (3, 3 | DMA, 3 | DMA | PAIRS)
            if not f & PAIRS or (m == 0 and k < 2)]
VARIANTS += [(0, 0, 1), (0, 0, 2), (0, 0, 1 | DMA)]  # data cache off; port polled
VARIANTS += [(2, k, f) for k in (0, 1) for f in (3, 3 | DMA, 3 | DMA | PAIRS)] + [(2, 2, 3 | DMA)]
VARIANTS += [(m, 1, 3 | DMA | SHADED | f) for m in (0, 1, 2) for f in (0, PAIRS, AHEAD, AHEAD | PAIRS, AGAIN, AGAIN | PAIRS)
             if m != 1 or not f & PAIRS]
VARIANTS += [(m, 2, 3 | DMA | SHADED) for m in (0, 1, 2)]

# The run on a real Falcon: (mode, kernel, flags, pictures, dump).  The host
# port comes first, being the route less likely to stop the machine; then the
# DMA's stream is checked, and only then used.  Kernel 3 is that check.
# (Sixteen, so that RESULT.TXT fits the screen.)
SIZES = [(0, 0), (0, 1), (0, 2), (1, 0), (1, 1)]
FALCON = [(m, k, 3, 300, 0 if k == 2 else 60) for m, k in SIZES]
FALCON += [(0, 0, 2, 300, 0), (0, 3, 3 | DMA, 300, 0)]
FALCON += [(m, k, 3 | DMA, 300, 0) for m, k in SIZES]
FALCON += [(0, k, 3 | DMA | PAIRS, 300, 0) for k in (0, 1)]
FALCON += [(0, 0, 3 | DMA | PAIRS, 181, 60), (1, 0, 3 | DMA, 181, 60)]  # pictures: times are none

PROGRAM = ["BENCH.TOS", "DSP.LOD", "LEVEL.DSP", "TEX.BIN", "SHADE.BIN", "PATH.BIN"]
LIGHT = "LIGHT.BIN"  # and this, in the folders of tools/light.py
HEADER = ("magic state planned current monitor tos mch snd claim check "
          "check_picture check_word check_values crash fault check_words").split()
RECORD = "mode kernel flags pictures status total draw wait copy words pads checked".split()


def read_results(folder):
    """RESULT.BIN as (header, rows), or None if it is not there in full."""
    path = os.path.join(folder, "RESULT.BIN")
    if not os.path.exists(path):
        return None
    data = open(path, "rb").read()
    if len(data) < 64 or data[:4] != b"DBN2":
        return None
    head = dict(zip(HEADER, struct.unpack_from(">4s15i", data)))
    if len(data) != 64 + 48 * head["planned"]:
        return None
    rows = [dict(zip(RECORD, struct.unpack_from(">12I", data, 64 + 48 * i))) for i in range(head["planned"])]
    return head, rows


def picture_times(folder, run, count):
    """Of a run, in ms: shading ahead before the start, and how long each picture
    took, from the last one's end to its own; and the textures shaded in each."""
    path = os.path.join(folder, "T%02d.BIN" % run)
    if not os.path.exists(path) or os.path.getsize(path) != 4 + 8 * count:
        return None, None, None
    ready, *rest = struct.unpack(">%dI" % (1 + 2 * count), open(path, "rb").read())
    done, made = rest[:count], rest[count:]
    return (1000.0 * ready / TICKS, [1000.0 * (b - a) / TICKS for a, b in zip([0] + done, done)],
            [b - a for a, b in zip([0] + made, made)])


def write_config(folder, runs):
    with open(os.path.join(folder, "CONFIG.BIN"), "wb") as f:
        f.write(struct.pack(">I", len(runs)))
        for r in runs:
            f.write(struct.pack(">5I", *r))


def clean(folder):
    """Take away what an earlier run left."""
    for pattern in ("RESULT.BIN", "RESULT.TXT", "P??_???.RAW", "T[0-9][0-9].BIN", "FAILDMA.RAW", "FAILREF.RAW"):
        for name in glob.glob(os.path.join(folder, pattern)):
            os.remove(name)


def hatari(args, runs, folder=DISK, stopped_is_fine=False):
    """runs: (mode, kernel, flags, pictures, dump), or None for the folder's
    own CONFIG.BIN; returns (header, a dict per run)."""
    clean(folder)
    if runs is not None:
        write_config(folder, runs)
    cmd = [os.path.abspath(args.hatari), "--machine", "falcon", "--cpulevel", "3",
           "--cpuclock", "16", "--cpu-exact", "true", "--mmu", "false",
           "--videl-contention", "true", "--dsp", "emu", "--memsize", "14",
           "--ttram", "0", "--monitor", args.monitor, "--tos", os.path.abspath(args.tos),
           "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit", "off",
           "--sound", "off", "--harddrive", ".", "--auto", "C:\\BENCH.TOS",
           "--benchmark", "--run-vbls", str(args.vbls),
           "--log-level", "warn", "--alert-level", "fatal"]
    env = dict(os.environ, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    log = os.path.normpath(folder) + ".log"
    began = time.time()
    with open(log, "w") as out:
        proc = subprocess.Popen(cmd, cwd=folder, env=env, stdout=out, stderr=subprocess.STDOUT)
        try:
            # the program says when it is over; then it waits for a key
            while proc.poll() is None:
                got = read_results(folder)
                if got and got[0]["state"]:
                    time.sleep(2)
                    break
                time.sleep(1)
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait()
    got = read_results(folder)
    if not got or not got[0]["state"] or (got[0]["state"] != 1 and not stopped_is_fine):
        text = os.path.join(folder, "RESULT.TXT")
        if os.path.exists(text):
            print(open(text).read())
        sys.exit("no full result from Hatari; see %s" % log)
    print("(Hatari ran %.0f s)" % (time.time() - began))
    return got


def spread(args, runs):
    """Each run in a folder and a Hatari of its own, several at a time: the
    emulated clock does not care.  Returns the runs' rows and folders."""
    shutil.rmtree(RUNS, ignore_errors=True)
    folders = [os.path.join(RUNS, "%02d" % i) for i in range(len(runs))]
    for folder in folders:
        os.makedirs(folder)
        for name in PROGRAM + [LIGHT] * os.path.exists(os.path.join(DISK, LIGHT)):
            shutil.copyfile(os.path.join(DISK, name), os.path.join(folder, name))
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        got = list(pool.map(lambda job: hatari(args, [job[0]], job[1]), zip(runs, folders)))
    return [rows[0] for _, rows in got], folders


def report(rows, folders):
    """The first picture of a run is apart: it may have to shade all it shows."""
    print("| picture | light | spans by | fps | ms a picture | drawing | waiting for DSP | copying or shading "
          "| words | padding | shaded before the start | first picture | slowest later |")
    print("|---|---|---|" + "---:|" * 10)
    for number, r in enumerate(rows):
        if r["status"] != 1 or r["kernel"] >= 3 or r["total"] == 0:
            continue
        n = r["pictures"]
        ms = lambda ticks: 1000.0 * ticks / TICKS / n
        if r["flags"] & DMA:
            port = "DMA"
        else:
            port = "host port" if r["flags"] & 1 else "host port, polled"
        port += ", shaded textures" if r["flags"] & SHADED else ""
        port += " all there" if r["flags"] & AGAIN else " ahead" if r["flags"] & AHEAD else ""
        port += ", pairs" if r["flags"] & PAIRS else ""
        port += "" if r["flags"] & 2 else ", data cache off"
        # one folder for all runs, or one for each
        ready, times, _ = picture_times(*(folders, number) if isinstance(folders, str) else (folders[number], 0), n)
        slow = "%.0f | %.0f | %.0f" % (ready, times[0], max(times[1:] or times)) if times else "- | - | -"
        print("| %s | %s | %s | %.2f | %.1f | %.1f | %.1f | %.1f | %d | %d | %s |" % (
            MODES[r["mode"]], KERNELS[r["kernel"]], port, n / (r["total"] / TICKS),
            ms(r["total"]), ms(r["draw"]), ms(r["wait"]), ms(r["copy"]), r["words"] // n, r["pads"] // n, slow))


def words(path):
    """A file of big-endian words."""
    a = array.array("H", open(path, "rb").read())
    a.byteswap()
    return a


def rgb(c):
    return (c >> 11 << 3, (c >> 5 & 63) << 2, (c & 31) << 3)


def check(args):
    """Every picture of the way, the spans coming by either route: no pixel left
    out; some: compared with the reference; the routes against each other, and
    the shaded textures against the loops that shade each pixel."""
    import refrender
    os.makedirs(CHECK, exist_ok=True)
    os.makedirs(REF, exist_ok=True)
    pictures = [int(p) for p in args.pictures.split(",")]
    for mode in args.sizes:
        subprocess.run([sys.executable, os.path.join(HERE, "..", "tools", "refrender.py"), DISK, REF,
                        "--mode", str(mode), "--pictures", args.pictures], check=True,
                       stdout=subprocess.DEVNULL, env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"))
    names = {3: "port", 3 | DMA: "dma", 3 | DMA | PAIRS: "pairs"}
    shaded = {3 | DMA | SHADED: "shaded", 3 | DMA | SHADED | AGAIN: "shaded_again",
              3 | DMA | SHADED | AHEAD: "shaded_ahead", 3 | DMA | SHADED | PAIRS: "shaded_pairs"}
    runs = {}  # (mode, route): the run
    for mode in args.sizes:
        for flags, name in names.items():
            runs[mode, name] = (mode, args.kernel, flags, 300, 1)
        runs[mode, "port_16"] = (mode, 1, 3, 300, 1)  # shaded textures have their light per 16 pixels
        for flags, name in shaded.items():
            runs[mode, name] = (mode, 1, flags, 300, 1)
        if mode == 1:  # every pixel is doubled there: no pairs
            del runs[mode, "pairs"], runs[mode, "shaded_pairs"]
    rows, folders = (dict(zip(runs, got)) for got in spread(args, list(runs.values())))

    holes, worst, outside = {}, 0.0, 0  # holes: (mode, picture): most of any route
    for mode, route in runs:
        for p in range(300):
            name = os.path.join(folders[mode, route], "P00_%03d.RAW" % p)
            a = words(name)
            assert len(a) == PIXELS
            # 0xf81f: the colour the screen is cleared to, and must keep below the view
            found = a[:VIEW[mode]].count(0xf81f)
            if found:
                holes[mode, p] = max(found, holes.get((mode, p), 0))
            outside += PIXELS - VIEW[mode] - a[VIEW[mode]:].count(0xf81f)
            if p not in pictures:
                continue
            b = words(os.path.join(REF, "ref_%d_%03d.raw" % (mode, p)))
            differ = far = 0
            diff = array.array("H", bytes(2 * PIXELS))
            for i in range(VIEW[mode]):
                if a[i] == b[i]:
                    continue
                differ += 1
                if max(abs(s - t) for s, t in zip(rgb(a[i]), rgb(b[i]))) > 48:
                    far += 1
                diff[i] = 0xf81f
            diff.byteswap()
            refrender.png(os.path.join(CHECK, "falcon_%s_%d_%03d.png" % (route, mode, p)), open(name, "rb").read())
            refrender.png(os.path.join(CHECK, "diff_%s_%d_%03d.png" % (route, mode, p)), diff.tobytes())
            worst = max(worst, far / VIEW[mode])
            print("%-12s %-16s picture %3d: %5.2f%% of the pixels differ, %5.2f%% by more than 48/255"
                  % (route, MODES[mode], p, 100.0 * differ / VIEW[mode], 100.0 * far / VIEW[mode]))
    print("worst share of clearly different pixels: %.2f%%" % (100 * worst))
    print("pictures with holes: %d of %d; drawn below the view: %d pixels"
          % (len(holes), 300 * len(args.sizes), outside))
    # The level's faces do not meet exactly everywhere: seen from some places (none on
    # the fly-through's way) the reference has a few holes, too.
    ours = []
    data = refrender.Data(DISK) if holes else None
    for (mode, p), found in sorted(holes.items())[:20]:
        stats = dict.fromkeys(("segments", "faces", "spans", "pieces", "pixels", "holes"), 0)
        refrender.render(data, p, mode, stats)
        print("%-16s picture %3d: %d pixels left undrawn, %d by the reference" % (MODES[mode], p, found, stats["holes"]))
        if found > stats["holes"] + 2:
            ours.append(p)

    def against(mode, one, other):
        differ = far = 0
        for p in range(300):
            a = words(os.path.join(folders[mode, one], "P00_%03d.RAW" % p))
            b = words(os.path.join(folders[mode, other], "P00_%03d.RAW" % p))
            if a == b:
                continue
            for i in range(0, PIXELS, 32):
                c, d = a[i:i + 32], b[i:i + 32]
                if c == d:
                    continue
                for s, t in zip(c, d):
                    if s != t:
                        differ += 1
                        far += max(abs(u - v) for u, v in zip(rgb(s), rgb(t))) > 48
        return 100.0 * differ / (300 * VIEW[mode]), 100.0 * far / (300 * VIEW[mode])

    said = "300 pictures: %.3f%% of the pixels differ, %.3f%% by more than 48/255"
    moved = []
    for mode in args.sizes:
        # The two routes carry the same spans (DMA: U to 1/128 texel), so the
        # pictures should all but agree, and so should the length of the stream:
        # by DMA without its paddings, one word a picture more, the end.
        port, dma = rows[mode, "port"], rows[mode, "dma"]
        print("%-16s DMA against host port, %s; %d words more by DMA besides %d paddings"
              % (MODES[mode], said % against(mode, "port", "dma"),
                 dma["words"] - dma["pads"] - port["words"], dma["pads"]))
        if mode != 1:
            print("%-16s drawn in pairs against every pixel, %s" % (MODES[mode], said % against(mode, "dma", "pairs")))
        # Not bit for bit: the host port's loops let a falling U drift by 1/65536
        # texel a pixel and take a texture's step wrong where it passes more than
        # 128 texels in 16 pixels; these do not.
        got = against(mode, "port_16", "shaded")
        print("%-16s shaded textures against host port, %s" % (MODES[mode], said % got))
        if got[1] > 0.5:
            moved.append("the shaded textures draw another picture")
        if mode != 1:
            print("%-16s the same in pairs against every pixel, %s"
                  % (MODES[mode], said % against(mode, "shaded", "shaded_pairs")))
        # when a texture was shaded must not show
        for other in ("shaded_again", "shaded_ahead"):
            got = against(mode, "shaded", other)
            print("%-16s %s against shaded, %s" % (MODES[mode], other, said % got))
            if got[0]:
                moved.append(other + " draws another picture than shaded")
    if outside:
        sys.exit("FAILED: pixels drawn below the view")
    if ours or len(holes) > 20:
        sys.exit("FAILED: pixels left undrawn")
    if moved:
        sys.exit("FAILED: " + "; ".join(moved))


def package(folder):
    os.makedirs(folder, exist_ok=True)
    clean(folder)
    for name in PROGRAM:
        shutil.copyfile(os.path.join(DISK, name), os.path.join(folder, name))
    write_config(folder, FALCON)
    text = open(os.path.join(HERE, "FALCON.TXT")).read()
    with open(os.path.join(folder, "README.TXT"), "w", newline="\r\n") as f:
        f.write(text)
    print("packed %s: %.1f MB" % (folder, sum(os.path.getsize(os.path.join(folder, n))
                                              for n in os.listdir(folder)) / 1e6))


def rehearse(args):
    """The package's own runs in Hatari, on a copy; what they leave is what the
    Falcon's is held against."""
    scratch = os.path.join(os.path.dirname(EXPECTED), "rehearsal")
    shutil.rmtree(scratch, ignore_errors=True)
    shutil.copytree(args.rehearse, scratch)
    head, rows = hatari(args, None, scratch)
    shutil.rmtree(EXPECTED, ignore_errors=True)
    shutil.copytree(scratch, EXPECTED, ignore=shutil.ignore_patterns(*PROGRAM, "README.TXT"))
    print(open(os.path.join(EXPECTED, "RESULT.TXT")).read())


def read_back(folder):
    """A Falcon's folder: its figures, its pictures against the rehearsal's,
    and if the DMA check failed, where the two streams part."""
    text = os.path.join(folder, "RESULT.TXT")
    if os.path.exists(text):
        print(open(text).read())
    got = read_results(folder)
    if not got:
        sys.exit("no RESULT.BIN in %s" % folder)
    head, rows = got
    report(rows, folder)
    for r in rows:
        if r["status"] == 1 and r["kernel"] == 3:
            print("DMA check: %d of %d pictures, %d padding words a picture"
                  % (r["checked"], r["pictures"], r["pads"] // max(r["checked"], 1)))

    names = sorted(os.path.basename(p) for p in glob.glob(os.path.join(folder, "P??_???.RAW")))
    same = 0
    for name in names:
        good = os.path.join(EXPECTED, name)
        if not os.path.exists(good):
            print("%s: nothing to compare with" % name)
            continue
        a, b = words(os.path.join(folder, name)), words(good)
        if a == b:
            same += 1
            continue
        n = sum(s != t for s, t in zip(a, b)) + abs(len(a) - len(b))
        print("%s: %.3f%% of the pixels differ from the emulator's" % (name, 100.0 * n / PIXELS))
        sys.path.insert(0, os.path.join(HERE, "..", "tools"))
        import refrender
        os.makedirs(CHECK, exist_ok=True)
        refrender.png(os.path.join(CHECK, "real_%s.png" % name[:-4]), open(os.path.join(folder, name), "rb").read())
    print("%d of %d saved pictures are the emulator's, bit for bit" % (same, len(names)))

    dma = os.path.join(folder, "FAILDMA.RAW")
    ref = os.path.join(folder, "FAILREF.RAW")
    if os.path.exists(ref):
        sent = list(words(ref))
        raw = list(words(dma)) if os.path.exists(dma) else []
        i = j = 0  # as the program compares: a $fffe out of turn is padding
        while i < len(sent) and j < len(raw):
            if raw[j] == sent[i]:
                i += 1
            elif raw[j] != 0xfffe:
                break
            j += 1
        hexes = lambda w: " ".join("%04x" % x for x in w)
        print("\nthe check's picture: %d words sent, %d in RAM; %d agree, with %d paddings among them"
              % (len(sent), len(raw), i, j - i))
        print("sent  %s" % hexes(sent[max(i - 6, 0):i + 10]))
        print("came  %s" % hexes(raw[max(j - 6, 0):j + 10]))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--hatari")
    ap.add_argument("--tos")
    ap.add_argument("--package", metavar="DIR")
    ap.add_argument("--rehearse", metavar="DIR")
    ap.add_argument("--read", metavar="DIR")
    ap.add_argument("--monitor", default="rgb", help="the emulated monitor: rgb or vga")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--kernel", type=int, default=0, help="check: 0 light per pixel, 1 per 16 pixels")
    ap.add_argument("--pictures", help="check: which (default 0,60,120,180,240); timing: how many (300)")
    ap.add_argument("--variants", help="timing: mode/kernel/flags,... instead of the full list")
    ap.add_argument("--sizes", help="timing, check: only these modes, e.g. 2, in folders of their own, so that "
                                    "several can run at once")
    ap.add_argument("--disk", help="timing, check: another folder of data than build/disk, such as one of "
                                   "tools/light.py's; the programs are build/disk's all the same")
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) - 2),
                    help="timing, check: how many Hataris at a time")
    ap.add_argument("--vbls", type=int, default=500000, help="give up after this many emulated VBLs")
    args = ap.parse_args()
    if args.package:
        package(args.package)
        return
    if args.read:
        read_back(args.read)
        return
    if not (args.hatari and args.tos):
        ap.error("running needs --hatari and --tos")
    if args.rehearse:
        rehearse(args)
        return
    global RUNS, DISK, REF, CHECK
    if args.sizes:
        RUNS += "_" + args.sizes.replace(",", "_")
    if args.disk:
        for name in PROGRAM[:2]:
            shutil.copyfile(os.path.join(DISK, name), os.path.join(args.disk, name))
        DISK = os.path.abspath(args.disk)
        RUNS, REF, CHECK = (d + "_" + os.path.basename(DISK) for d in (RUNS, REF, CHECK))
    args.sizes = [int(m) for m in (args.sizes or "0,1,2").split(",")]
    if args.check:
        args.pictures = args.pictures or "0,60,120,180,240,299"
        check(args)
        return
    count = int(args.pictures or 300)
    variants = [v for v in VARIANTS if v[0] in args.sizes]
    if args.variants:
        variants = [tuple(int(x) for x in v.split("/")) for v in args.variants.split(",")]
    report(*spread(args, [(m, k, f, count, 0) for m, k, f in variants]))


if __name__ == "__main__":
    main()
