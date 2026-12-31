#!/usr/bin/env python3
"""The Tech Room's DSP program (src/target/falcon/film/ship.asm): built, and tried
in the DSP of the neighbouring Hatari without the rest of the machine.

    python work/ship_dsp.py build               build/dsp/SHIP.LOD and ship.bin
    python work/ship_dsp.py check [--count N] [--seed S]
                                                every ship from N sides, every
                                                group of every line, beside the
                                                JavaScript reference
    python work/ship_dsp.py profile [--count N] where the time goes

`ship.bin` is what TIE.TOS has in it: 512 words for the internal memory and then
blocks as the program itself takes them, three bytes a word.  Target artefact: no
DOS counterpart.
"""
import argparse
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
THIRD = Path(os.environ.get("F030ARCADE_ROOT", ROOT.parents[2] / "F030Arcade")) / "third_party"
SOURCE = ROOT / "src/target/falcon/film/ship.asm"
OUT = ROOT / "build/dsp"


def dosbox():
    for p in (os.environ.get("DOSBOX"), shutil.which("dosbox"), "C:/msys64/ucrt64/bin/dosbox.exe"):
        if p and Path(p).exists():
            return p
    raise SystemExit("no DOSBox for the assembler: set DOSBOX")


def put(source, target):
    """Moves a file; another run may be reading the old one just now."""
    for left in range(50, -1, -1):
        try:
            return os.replace(source, target)
        except PermissionError:
            if not left:
                raise
            time.sleep(0.1)


def assemble(d, source):
    name = source.stem.upper()
    for f in ("ASM56000.EXE", "CLDLOD.EXE", "DOS4GW.EXE"):
        shutil.copy(THIRD / "asm56k" / f, d / f)
    (d / f"{name}.ASM").write_text(source.read_text(encoding="ascii"), encoding="ascii", newline="\r\n")
    (d / "BUILD.BAT").write_text(f"@ECHO OFF\nASM56000.EXE -q -a -b{name}.CLD -z -l{name}.LST {name}.ASM\n"
                                 f"CLDLOD.EXE {name}.CLD > {name}.LOD\nEXIT\n", newline="\r\n")
    subprocess.run([dosbox(), "--noprimaryconf", "--set", "output=texture", str(d / "BUILD.BAT")],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
    said = (d / f"{name}.LST").read_text(errors="replace") if (d / f"{name}.LST").exists() else ""
    if not re.search(r"^0 +Errors", said, re.M) or not re.search(r"^0 +Warnings", said, re.M):
        lines = said.splitlines()
        bad = [i for i, l in enumerate(lines) if l.startswith("**** ")]
        raise SystemExit(f"{source.name} does not assemble:\n" + "\n".join(f"{lines[i]}\n    {lines[i - 1]}" for i in bad[:40]))
    os.utime(d / f"{name}.LOD")                 # DOSBox's clock can be ahead of ours
    for f in (".ASM", ".LST", ".LOD"):
        put(d / (name + f), OUT / (name + f))


def words(source=SOURCE):
    """{space: {address: word}} of the assembled program; assembles it if the source is newer."""
    OUT.mkdir(parents=True, exist_ok=True)
    lod = OUT / (source.stem.upper() + ".LOD")
    if not lod.exists() or lod.stat().st_mtime < source.stat().st_mtime:
        with tempfile.TemporaryDirectory(prefix="asm", dir=OUT) as d:       # tests run side by side
            assemble(Path(d), source)
    memory, at = {"X": {}, "Y": {}, "P": {}}, None
    for line in lod.read_text(errors="replace").splitlines():
        if m := re.match(r"_DATA ([XYPL]) ([0-9A-F]+)", line):
            at = [m[1], int(m[2], 16)]
        elif line.startswith("_"):
            at = None
        elif at:
            pair = at[0] == "L"
            for n, w in enumerate(line.split()):
                space = "XY"[n % 2] if pair else at[0]
                assert at[1] not in memory[space], f"{space}:{at[1]:04x} is there twice"
                memory[space][at[1]] = int(w, 16)
                at[1] += n % 2 if pair else 1
    if source == SOURCE:
        assert max(memory["P"]) < 0xC00, "the program reaches into CODES"
    return memory


def blocks(memory):
    """What the program loads after its internal part: [(space, address, words)]."""
    out = []
    for n, space in enumerate("XYP"):
        for a in sorted(memory[space]):
            if space == "P" and a < 0x200:
                continue
            if out and out[-1][0] == n and out[-1][1] + len(out[-1][2]) == a:
                out[-1][2].append(memory[space][a])
            else:
                out.append((n, a, [memory[space][a]]))
    return out


def image(memory):
    boot = [memory["P"].get(a, 0) for a in range(0x200)]
    rest = [w for n, a, block in blocks(memory) for w in (len(block), n, a, *block)]
    return b"".join(struct.pack(">I", w)[1:] for w in boot + rest)


def build(source=SOURCE):
    memory, name = words(source), source.stem + ".bin"
    data = image(memory)
    if not (OUT / name).exists() or (OUT / name).read_bytes() != data:
        with tempfile.TemporaryDirectory(prefix="bin", dir=OUT) as d:
            (Path(d) / name).write_bytes(data)
            put(Path(d) / name, OUT / name)
    return memory


def bench(name="ship56"):
    """work/pc/ship56.c or stream56.c with Hatari's DSP."""
    hatari, gcc = THIRD / "hatari", shutil.which("gcc") or "C:/msys64/ucrt64/bin/gcc.exe"
    exe, own = OUT / f"{name}.exe", ROOT / f"work/pc/{name}.c"
    if not exe.exists() or exe.stat().st_mtime < own.stat().st_mtime:
        falcon = hatari / "src/falcon"
        env = dict(os.environ, PATH=str(Path(gcc).parent) + os.pathsep + os.environ["PATH"])
        subprocess.run([gcc, "-O2", "-w", "-DHAVE_CONFIG_H", *(f"-I{hatari / d}" for d in (
            "build-ucrt64", "src/includes", "src/debug", "src/falcon", "src/cpu")), "-o", str(exe), str(own),
            *(str(falcon / f) for f in ("dsp_core.c", "dsp_cpu.c", "dsp_disasm.c")), "-lm"], check=True, env=env)
    return exe


def labels(source=SOURCE):
    """[(address, label)] of the program's own labels."""
    out, wait, name = [], [], source.stem.upper()
    for line in (OUT / f"{name}.LST").read_text(errors="replace").splitlines():
        if m := re.match(r"^(\d+)\s+(?:([XYPL]):([0-9A-F]{4})\b)?(.*)$", line):
            wait.append(m)
    lines = (OUT / f"{name}.ASM").read_text().splitlines()
    names = {l.split()[0].rstrip(":") for l in lines if re.match(r"^[a-z]\w*\s*($|\s)", l)}
    pending = []
    for m in wait:
        words_ = m[4].split()
        name = next((w for w in words_[:4] if w in names), None) if m[2] in (None, "P") else None
        if m[2] == "P":
            for p in pending:
                out.append((int(m[3], 16), p))
            pending = []
            if name and not re.match(r"^[0-9A-F]{6}$", name):
                out.append((int(m[3], 16), name))
        elif name and len(words_) == 1:
            pending.append(name)
    return sorted(set(out))


def profile(files, source=SOURCE):
    names, sums = labels(source), {}
    for line in (l for f in files for l in f.read_text().splitlines()):
        at, clocks, times = line.split()
        name = next((n for w, n in reversed(names) if w <= int(at, 16)), "start")
        c, t = sums.get(name, (0, 0))
        sums[name] = c + int(clocks), max(t, int(times))
    total = sum(c for c, t in sums.values())
    for name, (c, t) in sorted(sums.items(), key=lambda s: -s[1][0])[:45]:
        print(f"{name:16s} {100 * c / total:5.1f} %  {t:9d} times")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=("build", "check", "profile"))
    p.add_argument("--count", type=int, default=4)
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--ship", type=int, help="this one only")
    p.add_argument("--host", type=int, default=34, help="the DSP's clocks that the host takes for a word")
    a = p.parse_args()
    memory = build()
    inside, outside = (len([k for k in memory["P"] if lo <= k < hi]) for lo, hi in ((0, 0x200), (0x200, 0x8000)))
    print(f"{SOURCE.name}: {inside} words inside, {outside} outside, {(OUT / 'ship.bin').stat().st_size} bytes")
    if a.what == "build":
        return 0
    cases = OUT / f"cases-{a.count}-{a.seed}{'-' + str(a.ship) if a.ship is not None else ''}.bin"
    spec = ROOT / "work/ship_dsp.mjs"
    if not cases.exists() or cases.stat().st_mtime < spec.stat().st_mtime:
        subprocess.run(["node", str(spec), str(cases), str(a.count), str(a.seed), *([str(a.ship)] if a.ship is not None else [])],
                       check=True)
    found = subprocess.run([str(bench()), str(OUT / "ship.bin"), str(cases), str(a.host), str(OUT / "profile.txt")],
                           env=dict(os.environ, PATH="C:/msys64/ucrt64/bin" + os.pathsep + os.environ["PATH"]))
    if a.what == "profile":
        profile([OUT / "profile.txt"])
    return found.returncode


if __name__ == "__main__":
    sys.exit(main())
