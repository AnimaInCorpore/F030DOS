"""Play the Falcon build in Hatari from a list of keys and mouse clicks.

    from hatari import Session
    s = Session("name"); s.wait(6000); s.press(" ", 0x39); s.shot(); s.run(2000)

or routes of route.py, six at a time:  python translate/hatari.py ROUTE SECONDS [ROUTE SECONDS ...]

SOUND=1 records the sound: NAME-sound1/sound.wav.  DSP=none: without it, as on a Falcon whose DSP is taken.
SWITCH=0, 1, 8 or 9: SOUND.CFG says music only, both, nothing or effects only.
MONITOR=rgb: a television.  Runs with one of these have a folder of their own, as turn-switch9.
Steps are written to PG.KEY and played by rt/falcon/test.s inside the game.  Pictures, the game's own screen and
what the program did go to build/falcon/test/NAME.  Target artefact: no DOS counterpart.
"""
import bisect
import collections
import os
import re
import shutil
import struct
import subprocess
import sys
import time
import wave

import falcon
from pcrun import write_png

DEFINES = os.environ.get("DEFINES", "").split()
os.environ.setdefault("SDL_WINDOW_ACTIVATE_WHEN_SHOWN", "0")     # else whoever types meanwhile types into the game
PLACE = falcon.ROOT / os.environ.get("PLACE", "build/falcon/test")
NOTMINE = ("hatari.py", "box86.py", "cycles.py", "lock.py", "route.py", "mouse.py", "compare.py", "blocks.py", "screen.py")
LOADED = 0x560000                               # where TOS and the loader put the program here
W, H = 640, 480
COUNTERS = (("dsp", "opl_host_running", 20), ("events", "opl_dec_overflow", 2), ("lost", "test_lost", 20))      # file, place, bytes


def build():
    f = PLACE / "C/PG/EXE/PGF030.DAT"
    if not f.exists() or any(x.stat().st_mtime > f.stat().st_mtime for x in [*falcon.HERE.glob("*.py"), *falcon.HERE.glob("rt/**/*.s")] if x.name not in NOTMINE):
        falcon.make(PLACE, defines=("TEST", *DEFINES))
    return PLACE / "C"


def soundtrack(avi, wav):
    """The sound of a recording as a file of its own.  Hatari does not finish the recording when it stops after
    --run-vbls: the lengths of the lists are 0, so they are not looked at."""
    kind = None
    with open(avi, "rb") as f, wave.open(str(wav), "wb") as w:
        while len(h := f.read(8)) == 8:
            k, n = struct.unpack("<4sL", h)
            at = f.tell()
            if k in (b"RIFF", b"LIST"):
                n = 4
            elif k == b"strh":
                kind = f.read(4)
            elif k == b"strf" and kind == b"auds":
                _, c, rate, _, _, bits = struct.unpack("<HHLLHH", f.read(16))
                w.setparams((c, bits // 8, rate, 0, "NONE", ""))
            elif k == b"01wb":
                w.writeframesraw(f.read(n))
            f.seek(at + n)


def symbols():
    s = {}
    for l in open(PLACE / "falcon.lst", encoding="latin-1"):
        m = re.match(r"^([0-9A-F]{8}) (\w+)\s*$", l)
        if m and not l[9:].startswith(("L", "l_", "$")):
            s[m[2]] = int(m[1], 16)
    return s


class Session:
    """The same calls as pcrun.PC has for a route; but what the game shows is not known here."""
    def __init__(self, name, own=False):
        self.own = own
        self.name, self.steps, self.n, self.prof, self.names, self.cyc = name, [], 0, set(), {}, {}

    def step(self, what, a=0, b=0, c=0):
        self.steps.append((what, a & 0xFFFF, b & 0xFFFF, c & 0xFFFF))

    def wait(self, ms):
        """So long, and until the game looks for a key again, but for six seconds at most: the Falcon takes longer
        than the PC of route.py."""
        self.step(1, max(1, round(ms / 10)))
        self.step(2, 12, 600)

    def asked(self, n):
        """Until the game has looked for a key n times, a minute at most."""
        self.step(2, n, 6000)

    def press(self, ch, scan=0, ms=1000):
        self.step(3, scan << 8 | ord(ch))
        self.wait(ms)

    def tap(self, x, y, ms=1500, button=1):
        self.step(4, x, y)
        self.wait(100)
        self.step(4, x, y, button)
        self.step(1, 20)
        self.step(4, x, y)
        self.wait(ms)

    def turn(self, ms):
        """route.endturn(), whose end only the game itself can see here."""
        import route
        if not hasattr(self, "end"):
            self.end = True
            self.step(4, 300, 200)          # the pointer is not to be in the picture
            self.wait(300)
            self.step(6)
        self.tap(*route.END, 1500)
        self.tap(*route.FIRST, ms)
        self.step(6, 250, 40)
        self.wait(500)

    def shot(self, name=None, profile=False):
        """A picture NNN.png of the Falcon and one, NNN-game.png, of what the game wrote."""
        self.n += 1
        self.step(5)
        self.names[self.n] = name
        if profile:
            self.prof.add(self.n)

    def profile(self):
        """What the program did since the last one, 100 samples a second, up to 655 seconds."""
        self.shot("profile", True)

    def cycles(self, on):
        """Hatari's profiler, from cycles(True) to cycles(False): NNN.cyc."""
        self.shot("cycles")
        self.cyc[self.n] = on

    def profiles(self, d, sym, base):
        names = sorted((a, n) for n, a in sym.items())
        at = [a for a, _ in names]
        last = 0
        for f in sorted(d.glob("*.prof")):
            v = struct.unpack(">65537L", f.read_bytes())
            n, c = v[0], collections.Counter()
            for k in range(max(last, n - 65536), n):
                x = v[1 + k % 65536]
                j = bisect.bisect_right(at, x - base) - 1
                c["ROM" if x >= 0xE00000 else names[j][1] if 0 <= j and falcon.ORG <= x - base < sym["last"] else "elsewhere"] += 1
            t = sum(c.values()) or 1
            print(f.name, f"{t / 100:.1f} s:", ", ".join(f"{x} {100 * y / t:.1f}" for x, y in c.most_common(24)))
            last = n

    def place(self, a):
        """An address of the Falcon's, as the listing has it."""
        a -= self.base
        n, b = max(((n, b) for n, b in self.sym.items() if b <= a), key=lambda x: x[1], default=("?", 0))
        return f"{n}+{a - b:x} (listing {a:x})"

    def prepare(self):
        """The game's folder with the steps in it, and an empty one for what comes of them."""
        c = build()
        if self.own:                        # a folder of its own: several may run at once, and saved games stay apart
            shutil.rmtree(PLACE / f"own/{self.name}", ignore_errors=True)
            c = shutil.copytree(c, PLACE / f"own/{self.name}/C")
        (c / "PG/EXE/PG.KEY").write_bytes(b"".join(struct.pack(">4H", *x) for x in self.steps) + bytes(8))
        if self.own and "SWITCH" in os.environ:     # the player's choice in the game's own set-up
            x = bytearray((c / "PG/EXE/SOUND.CFG").read_bytes())
            x[20] = int(os.environ["SWITCH"])
            (c / "PG/EXE/SOUND.CFG").write_bytes(x)
        if os.environ.get("DSP") == "none":  # TOS would wait for it for minutes
            (c / "PG/EXE/OPLDATA.BIN").unlink(missing_ok=True)
        d = PLACE / self.name
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True)
        return c, d

    def run(self, vbls, *more, monitor="vga", debug=""):
        c, d = self.prepare()
        sym = self.sym = symbols()
        shown, dac = "'($3f8).l'", f"'($3f8).l - {sym['shown'] - sym['dac']}'"
        for k in range(self.n + 2):         # every picture sets the breakpoint for the next
            p = "last" if k > self.n else f"{k:03d}"
            f = d / f"{p}.ini"
            keep = f"screenshot {(d / p).as_posix()}.png\nsavebin {(d / p).as_posix()}.shown {shown} {W * H}\nsavebin {(d / p).as_posix()}.dac {dac} 1024\n"
            cyc = "" if k not in self.cyc else "profile on\n" if self.cyc[k] else f"profile save {(d / p).as_posix()}.cyc\nprofile off\n"
            f.write_text((keep if k else f"b VBL = {vbls - 20} :once :trace :quiet :file {(d / 'last.ini').as_posix()}\n")
                         + cyc + (f"savebin {(d / p).as_posix()}.prof '($3f4).l' {4 * 65537}\n" if k in self.prof or k > self.n else "")
                         + (f"savebin {(d / 'times').as_posix()}.bin '($3f0).l' 16000\nsavebin {(d / 'writes').as_posix()}.bin '($3e8).l' {8 * 98304}\n" if k > self.n else "")
                         + ("".join(f"savebin {(d / n).as_posix()}.bin '($3f4).l {sym[x] - sym['test_samples']:+d}' {size}\n" for n, x, size in COUNTERS) if k > self.n else "")
                         + (f"b ($3fc).w = {k + 1} :once :trace :quiet :file {(d / f'{k + 1:03d}.ini').as_posix()}\n" if k < self.n else ""))
        if debug:                           # more commands for the debugger, at the start
            with open(d / "000.ini", "a", newline="\n") as f:
                f.write(debug)
        t = time.time()
        record = os.environ.get("SOUND")
        more = (("--sound", "44100", "--avirecord", "true", "--avi-vcodec", "png", "--png-level", "1", "--avi-file", str(d / "run.avi")) if record else ("--sound", "off")) + more
        r = subprocess.run(falcon.hatari(c, "--fast-forward", "true", "--run-vbls", str(vbls), "--parse", str(d / "000.ini"),
                                         "--log-file", str(d / "log.txt"), "--conout", "2", *more, monitor=monitor), capture_output=True, text=True, errors="replace",
                           env=os.environ | {"SDL_VIDEODRIVER": "dummy"})       # no window: a mouse that passes over one moves the pointer in the game
        o = r.stdout + r.stderr
        (d / "out.txt").write_text(o, encoding="utf-8")
        for f in d.glob("*.ini"):
            f.unlink()
        if record and (d / "run.avi").exists():
            soundtrack(d / "run.avi", d / "sound.wav")
            (d / "run.avi").unlink()
        for f in d.glob("*.shown"):
            pal = b"".join(bytes((x[0] | x[0] >> 6, x[1] | x[1] >> 6, x[3] | x[3] >> 6)) for x in struct.iter_unpack("4B", f.with_suffix(".dac").read_bytes()))
            write_png(d / f"{f.stem}-game.png", f.read_bytes()[::-1], pal)
        if m := re.search(r"value at \(\$3f4\).l = \$([0-9a-f]+)", o):
            self.base = int(m[1], 16) - sym["test_samples"]
            self.profiles(d, sym, self.base)
        self.times = struct.unpack(">4000L", (d / "times.bin").read_bytes())[:len(self.steps)] if (d / "times.bin").exists() else ()
        k = 0
        for i, x in enumerate(self.steps):
            if x[0] == 5:
                k += 1
                if i < len(self.times) and self.times[i]:
                    print(f"{k:03d} {self.names[k]}: {self.times[i] / 100:.1f} s")
        if (d / "dsp.bin").exists() and (v := struct.unpack(">H3L2H", (d / "dsp.bin").read_bytes()[:18]))[2]:
            print(f"the DSP: {v[2]} periods, {v[1] >> 12} of them late, {v[3]} errors" + (", THE PORT FAILED" if v[5] else "") + (", TOO MANY EVENTS" if any((d / "events.bin").read_bytes()) else ""))
        if (d / "lost.bin").exists():
            v = struct.unpack(">5L", (d / "lost.bin").read_bytes())
            print("interrupts of the PC's clock given up, in 1/256 s:", ", ".join(f"{n} {x}" for n, x in zip(("before the game wants them", "for the DSP", "unknown", "with its flag off", "with the last one still at work"), v) if x) or "none")
        if "stopped" in o:
            v = [int(x, 16) for x in re.findall(r"\b[0-9a-f]{8}\b", o[o.index("stopped"):])[:26]]
            print("STOPPED at", self.place(v[0]), f"vector {v[1]}, d0-d7", *(f"{x:x}" for x in v[3:11]), "a0-a6", *(f"{x:x}" for x in v[11:18]), "stack", *(self.place(x) if self.base <= x < self.base + sym["last"] else f"{x:x}" for x in v[18:]))
        print(f"{len(list(d.glob('???.png')))} pictures, {time.time() - t:.0f} s")
        return d


def play(name, seconds, monitor):
    """One route, in this process."""
    import route
    s = Session(name + "".join(f"-{k}{os.environ[k]}".lower() for k in ("SOUND", "SWITCH", "DSP", "MONITOR") if k in os.environ), True)
    route.ROUTES[name](s, s.shot)
    s.run(seconds * 60, monitor=monitor)
    print(f"{name}: {sum(1 for t in s.times if t)} of {len(s.steps)} steps")


if __name__ == "__main__":
    from concurrent.futures import ThreadPoolExecutor
    monitor = os.environ.get("MONITOR", "vga")
    if sys.argv[1] == "-1":
        play(sys.argv[2], int(sys.argv[3]), monitor)
    else:
        build()
        with ThreadPoolExecutor(6) as pool:
            for r in pool.map(lambda x: subprocess.run([sys.executable, __file__, "-1", *x], capture_output=True, text=True), list(zip(sys.argv[1::2], sys.argv[2::2]))):
                print("\n".join(l[:240] for l in (r.stdout + r.stderr).splitlines() if ".prof" not in l), flush=True)
