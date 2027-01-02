"""A program for the Falcon's DSP: assembled, made into what the 68030 loads, and
tried in the DSP core of the neighbouring Hatari without the rest of the machine.
work/ship_dsp.py (and through it stream_dsp.py and flight_dsp.py) and work/flight16_dsp.py use it.

What is loaded: 512 words for the internal memory and then blocks as the program
itself takes them - how many words, space, address, the words -, three bytes a word.
Target artefact: no DOS counterpart.
"""
import os
import re
import shutil
import struct
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
THIRD = Path(os.environ.get("F030ARCADE_ROOT", ROOT.parents[2] / "F030Arcade")) / "third_party"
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


def bench(own, exe):
    """A program in C with Hatari's DSP: one of work/pc."""
    hatari, gcc = THIRD / "hatari", shutil.which("gcc") or "C:/msys64/ucrt64/bin/gcc.exe"
    if not exe.exists() or exe.stat().st_mtime < own.stat().st_mtime:
        falcon = hatari / "src/falcon"
        config = next((d for d in ("build", "build-ucrt64") if (hatari / d / "config.h").exists()), "build")
        env = dict(os.environ, PATH=str(Path(gcc).parent) + os.pathsep + os.environ["PATH"])
        subprocess.run([gcc, "-O2", "-w", "-DHAVE_CONFIG_H", *(f"-I{hatari / d}" for d in (
            config, "src/includes", "src/debug", "src/falcon", "src/cpu")), "-o", str(exe), str(own),
            *(str(falcon / f) for f in ("dsp_core.c", "dsp_cpu.c", "dsp_disasm.c")), "-lm"], check=True, env=env)
    return exe


class Program:
    """source; name: of the files in build/dsp, at most eight letters; end: P addresses from here on are not its own, but for a part beyond P:4000."""

    def __init__(self, source, name, end):
        self.source, self.name, self.end = source, name.upper(), end
        self.lod, self.bin = OUT / f"{self.name}.LOD", OUT / f"{name.lower()}.bin"

    def assemble(self, d):
        n = self.name
        for f in ("ASM56000.EXE", "CLDLOD.EXE", "DOS4GW.EXE"):
            shutil.copy(THIRD / "asm56k" / f, d / f)
        (d / f"{n}.ASM").write_text(self.source.read_text(encoding="ascii"), encoding="ascii", newline="\r\n")
        (d / "BUILD.BAT").write_text(f"@ECHO OFF\nASM56000.EXE -q -a -b{n}.CLD -z -l{n}.LST {n}.ASM\n"
                                     f"CLDLOD.EXE {n}.CLD > {n}.LOD\nEXIT\n", newline="\r\n")
        subprocess.run([dosbox(), "--noprimaryconf", "--set", "output=texture", str(d / "BUILD.BAT")],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
        said = (d / f"{n}.LST").read_text(errors="replace") if (d / f"{n}.LST").exists() else ""
        if not re.search(r"^0 +Errors", said, re.M) or not re.search(r"^0 +Warnings", said, re.M):
            lines = said.splitlines()
            bad = [i for i, l in enumerate(lines) if l.startswith("**** ")]
            raise SystemExit(f"{self.source.name} does not assemble:\n" + "\n".join(f"{lines[i]}\n    {lines[i - 1]}" for i in bad[:40]))
        os.utime(d / f"{n}.LOD")                # DOSBox's clock can be ahead of ours
        for f in (f"{n}.ASM", f"{n}.LST", f"{n}.LOD"):
            put(d / f, OUT / f)

    def words(self):
        """{space: {address: word}} of the assembled program; assembles it if the source is newer."""
        OUT.mkdir(parents=True, exist_ok=True)
        if not self.lod.exists() or self.lod.stat().st_mtime < self.source.stat().st_mtime:
            with tempfile.TemporaryDirectory(prefix="asm", dir=OUT) as d:       # tests run side by side
                self.assemble(Path(d))
        memory, at = {"X": {}, "Y": {}, "P": {}}, None
        for line in self.lod.read_text(errors="replace").splitlines():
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
        assert max((a for a in memory["P"] if a < 0x4000), default=0) < self.end, f"the program reaches beyond P:{self.end:04x}"
        return memory

    @staticmethod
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

    def image(self, memory):
        boot = [memory["P"].get(a, 0) for a in range(0x200)]
        rest = [w for n, a, block in self.blocks(memory) for w in (len(block), n, a, *block)]
        return b"".join(struct.pack(">I", w)[1:] for w in boot + rest)

    def build(self):
        memory = self.words()
        data = self.image(memory)
        if not self.bin.exists() or self.bin.read_bytes() != data:
            with tempfile.TemporaryDirectory(prefix="bin", dir=OUT) as d:
                (Path(d) / "new.bin").write_bytes(data)
                put(Path(d) / "new.bin", self.bin)
        return memory

    def size(self, memory):
        inside, outside = (len([k for k in memory["P"] if lo <= k < hi]) for lo, hi in ((0, 0x200), (0x200, 0x8000)))
        return f"{self.source.name}: {inside} words inside, {outside} outside, {self.bin.stat().st_size} bytes"

    def labels(self):
        """[(address, label)] of the program's own labels."""
        out, wait = [], []
        for line in (OUT / f"{self.name}.LST").read_text(errors="replace").splitlines():
            if m := re.match(r"^(\d+)\s+(?:([XYPL]):([0-9A-F]{4})\b)?(.*)$", line):
                wait.append(m)
        source = (OUT / f"{self.name}.ASM").read_text().splitlines()
        names = {l.split()[0].rstrip(":") for l in source if re.match(r"^[a-z]\w*\s*($|\s)", l)}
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

    def profile(self, *paths, most=45):
        """Where the time went: a line for each label, from the `address clocks times` of one bench or several."""
        names, sums = self.labels(), {}
        for line in (l for path in paths for l in path.read_text().splitlines()):
            at, clocks, times = line.split()
            name = next((n for w, n in reversed(names) if w <= int(at, 16)), "start")
            c, t = sums.get(name, (0, 0))
            sums[name] = c + int(clocks), max(t, int(times))
        total = sum(c for c, t in sums.values())
        for name, (c, t) in sorted(sums.items(), key=lambda s: -s[1][0])[:most]:
            print(f"{name:16s} {100 * c / total:5.1f} %  {t:9d} times")
