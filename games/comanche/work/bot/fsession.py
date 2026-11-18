#!/usr/bin/env python3
"""A Hatari session for the Comanche port that needs no command FIFO.

N/A - target harness. hbot.Session drives Hatari through --cmd-fifo, which
Hatari compiles only with Unix domain sockets: the Windows (MSYS2 UCRT64)
build has neither the FIFO nor --control-socket, and its readline debugger
console reads the Windows console, not a pipe. This session uses the one
channel left, the debugger's own breakpoint scripts:

- a permanent trace breakpoint on `input_poll` (once a frame, in the attract,
  on every menu screen and in flight) runs `cmd.ini`, which Hatari re-reads
  on every hit;
- the host writes one job into `cmd.ini` (state `savebin`s, and optionally a
  key), and the job's last line overwrites `cmd.ini` with one constant ROM
  byte (a space), so every job runs exactly once and the space is its ack;
- a key goes in as a raw IKBD byte: d0 = the scancode (bit 7 = release) and
  PC = the `bsr process_scan` inside input_poll, the path a byte read by
  Bconin takes. process_scan then updates key_state, key_queue and the edge
  bits exactly as the IKBD interrupt would, and input_poll's own snapshot
  publishes them to input_events in the same frame.

So one job is one game frame, and a key is consumed by the frame it is
injected into - which is also why the input_pending race hbot had to wait
out (docs/PORTING-PLAN.md, 2026-10-15) cannot happen here.
"""
import os, pathlib, re, shutil, struct, subprocess, time

import hbot
from hbot import STATE, State, K

ROOT = pathlib.Path(__file__).resolve().parents[2]          # F030Comanche
# The checkout that holds F030Arcade: beside this repository, or beside
# F030DOS when this runs from its games/comanche copy.
ARBEIT = pathlib.Path(os.environ.get("ARBEIT") or next(
    (p for p in ROOT.parents if (p / "F030Arcade").is_dir()), ROOT.parent))
HATARI = pathlib.Path(os.environ.get(
    "HATARI", ARBEIT / "F030Arcade/third_party/hatari/build-ucrt64/src/hatari.exe"))
ETOS = ARBEIT / "F030Arcade/third_party/tos/etos512de.img"
UCRT = pathlib.Path(os.environ.get("UCRT64_BIN", r"C:\msys64\ucrt64\bin"))

# input_poll + $26 is its `bsr process_scan` (build/cpu-68060/input.lst:
# input_poll at 00:8C, the bsr at 00:B2). Checked at start-up against the
# instruction word, so a moved routine fails loudly instead of jumping wild.
SCAN_ENTRY = 0x26
BSR_PROCESS_SCAN = 0x614E

# A space in the EmuTOS 512 KB image (ROM at $E00000, offset $4F6); the job
# wipe copies it over cmd.ini. Checked at start-up too.
ROM_SPACE = 0xE004F6

# Extra state the menu sweep reads, on top of hbot.STATE.
EXTRA = [
    ("set", "menu_settings", 11),
    ("exit", "exit_requested", 2),
    ("sky", "sky_enabled", 2),
    ("lowres", "terrain_lowres", 2),
    ("dtl", "dtl_cached", 1),
    ("gtext", "menu_group_text", 0x200),
    ("kq", "key_queue", 4),
    ("bar", "menu_bar_text", 55),
    ("mus", "music_mem", 0x11D),         # D_MASTER = $2C5A8 - MUS_BASE = $11C
    ("musen", "music_enable", 2),
    ("curve", "snd_curve", 4),
    ("sndmode", "snd_mode_cur", 1),
    ("snddig", "snd_digital", 1),
]


class FState(State):
    def __init__(self, raw):
        super().__init__(raw)
        self.settings = raw["set"].decode("latin-1")
        self.exit = struct.unpack(">h", raw["exit"])[0]
        self.sky = struct.unpack(">h", raw["sky"])[0]
        self.lowres = struct.unpack(">h", raw["lowres"])[0]
        self.dtl = raw["dtl"].decode("latin-1")
        self.group_text = raw["gtext"]
        self.bar_text = raw["bar"]
        self.cheat_column = raw["bar"][0x2D] == ord("C")
        self.music_master = raw["mus"][0x11C]
        self.music_enable = struct.unpack(">H", raw["musen"])[0]
        self.snd_curve = struct.unpack(">I", raw["curve"])[0]
        self.snd_mode = raw["sndmode"][0]
        self.snd_digital = raw["snddig"][0]


class Session:
    def __init__(self, release, out, prg="comanche_d.tos", dsp="emu", ff=True, extra=()):
        self.d = pathlib.Path(release).resolve()
        self.out = pathlib.Path(out).resolve()
        self.out.mkdir(parents=True, exist_ok=True)
        self.snap = self.out / "snap"
        self.snap.mkdir(exist_ok=True)
        self.cmd = self.out / "cmd.ini"
        self.cmd.write_text(" ")
        # A second channel at publish_screen, for pictures: input_poll runs
        # inside the flight frame, where the captured screen lacked what the
        # Videl shows (the options bar and the cockpit were missing from
        # every flight capture taken there).
        self.shotcmd = self.out / "shot.ini"
        self.shotcmd.write_text(" ")
        shutil.copy(self.d / prg, self.d / "SWEEP.TOS")
        (self.d / "sweep.ini").write_text("symbols autoload exec\n")
        # Hatari's program-termination event (GEMDOS Pterm) leaves a marker,
        # which tells a clean exit from a hang or a crash: both of those stop
        # input_poll as well.
        self.term_mark = self.out / "terminated.bin"
        self.term_mark.unlink(missing_ok=True)
        (self.d / "sweepterm.ini").write_text(f"savebin {self.term_mark} ${ROM_SPACE:x} 1\n")
        (self.d / "sweeparm.ini").write_text(
            f"b pc = input_poll :trace :quiet :file {self.cmd}\n"
            f"b pc = publish_screen :trace :quiet :file {self.shotcmd}\n")
        self.state_lines = [f"savebin {self.snap}/{n}.bin {sym} ${ln:x}"
                            for n, sym, ln in STATE + EXTRA]
        cmd = [str(HATARI), "--machine", "falcon", "--memsize", "14", "--tos", str(ETOS),
               "--cpulevel", "6", "--cpuclock", "32", "--fpu", "internal", "--ttram", "64",
               "--addr24", "false", "--cpu-exact", "true", "--compatible", "true",
               "--patch-tos", "true", "--fast-boot", "true", "--dsp", dsp, "--monitor", "rgb",
               "--frameskips", "0", "--sound", "off", "--fast-forward", "true" if ff else "false",
               "--disable-video", "on", "--confirm-quit", "off",
               "--parse", "sweep.ini", "--parse", "prg:sweeparm.ini", "--parse", "term:sweepterm.ini",
               "--log-file", str(self.out / "hatari.log"), "--alert-level", "fatal",
               "--harddrive", str(self.d), "--auto", "C:\\SWEEP.TOS", *extra]
        env = dict(os.environ)
        env["PATH"] = str(UCRT) + os.pathsep + env.get("PATH", "")
        self.stdout = open(self.out / "stdout.txt", "w")
        self.p = subprocess.Popen(cmd, cwd=self.d, stdin=subprocess.DEVNULL,
                                  stdout=self.stdout, stderr=subprocess.STDOUT, env=env)
        self.jobs = 0
        try:
            self._start_checks()
        except Exception:
            self.close()
            raise

    def _start_checks(self):
        # The first job doubles as the start-up checks. Hatari takes no
        # symbol+offset addresses, so input_poll's value is read once from
        # the debugger's own evaluation in the log.
        before = self.stdout_size()
        if not self.run(["e input_poll"], timeout=90):
            raise RuntimeError("the game never reached input_poll")
        m = None
        for _ in range(200):
            m = re.search(r"\$([0-9a-fA-F]+) \(hex\)", self.stdout_text(before))
            if m:
                break
            time.sleep(0.01)
        if not m:
            raise RuntimeError("no value for input_poll in the debugger output")
        self.scan_at = int(m.group(1), 16) + SCAN_ENTRY
        probe = self.out / "probe.bin"
        rom = self.out / "rom.bin"
        self.run([f"savebin {probe} ${self.scan_at:x} 2", f"savebin {rom} ${ROM_SPACE:x} 1"])
        if struct.unpack(">H", probe.read_bytes())[0] != BSR_PROCESS_SCAN:
            raise RuntimeError("input_poll+$%x is not bsr process_scan" % SCAN_ENTRY)
        if rom.read_bytes() != b" ":
            raise RuntimeError("ROM byte at $%x is not a space" % ROM_SPACE)

    # --- the channel ---------------------------------------------------------
    def stdout_size(self):
        self.stdout.flush()
        return (self.out / "stdout.txt").stat().st_size

    def stdout_text(self, start=0):
        with open(self.out / "stdout.txt", "rb") as f:
            f.seek(start)
            return f.read().decode("latin-1")

    def alive(self):
        return self.p.poll() is None

    def terminated(self, timeout=10):
        """True once the program has ended through GEMDOS (Pterm)."""
        t0 = time.time()
        while time.time() - t0 < timeout:
            if self.term_mark.exists():
                return True
            time.sleep(0.05)
        return False

    def run(self, lines, timeout=20, channel=None):
        """Run one job in the next frame; True once it has run."""
        chan = channel or self.cmd
        tmp = chan.with_suffix(".tmp")
        tmp.write_text("".join(l + "\n" for l in lines) + f"savebin {chan} ${ROM_SPACE:x} 1\n")
        for _ in range(50):
            try:
                os.replace(tmp, chan)
                break
            except PermissionError:      # Hatari has the file open this instant
                time.sleep(0.002)
        t0 = time.time()
        while time.time() - t0 < timeout:
            try:
                if chan.read_bytes() == b" ":
                    self.jobs += 1
                    return True
            except OSError:
                pass
            if not self.alive():
                return False
            time.sleep(0.002)
        return False

    def frames(self, n):
        """Let exactly n frames pass (n empty jobs)."""
        for _ in range(n):
            if not self.run([]):
                return False
        return True

    def key(self, code):
        return self.run(["r d0=$%x" % code, "r pc=$%x" % self.scan_at])

    # --- hbot.Session's interface ---------------------------------------------
    def state(self, timeout=20):
        done = self.snap / "done.bin"
        done.unlink(missing_ok=True)
        if not self.run(self.state_lines + [f"savebin {done} frame_count 4"], timeout):
            return None
        raw = {}
        for n, _, ln in STATE + EXTRA:
            b = (self.snap / f"{n}.bin").read_bytes()
            if len(b) != ln:
                return None
            raw[n] = b
        return FState(raw)

    def tap(self, code, hold=2):
        """Make, `hold` frames, break - one keystroke."""
        return self.key(code) and self.frames(hold) and self.key(code | 0x80) and self.frames(1)

    def chord(self, mod, code, hold=2):
        return (self.key(mod) and self.frames(1) and self.key(code) and self.frames(hold)
                and self.key(code | 0x80) and self.frames(1) and self.key(mod | 0x80)
                and self.frames(1))

    def wait(self, seconds):
        """Free-running wait (the game runs at full fast-forward speed)."""
        time.sleep(seconds)

    def shot(self, name):
        """The displayed RGB565 frame as PNG, via hbot's fb2png."""
        # The debugger splits its arguments at spaces.
        name = re.sub(r"[^A-Za-z0-9._-]", "_", name)
        # The two screens never move: their addresses come from an ordinary
        # job, the picture from the publish channel, where display_screen is
        # the frame about to be shown. Both buffers are saved because the
        # debugger cannot follow a pointer; the one display_screen names stays.
        ptr = self.out / "screens.bin"
        ptr2 = self.out / "screens2.bin"
        if not self.run([f"savebin {ptr} display_screen 4", f"savebin {ptr2} work_screen 4"]):
            return None
        bufs = {struct.unpack(">I", ptr.read_bytes())[0], struct.unpack(">I", ptr2.read_bytes())[0]}
        pub = self.out / "published.bin"
        lines = [f"savebin {pub} display_screen 4"]
        lines += [f"savebin {self.out}/buf{a:x}.bin ${a:x} $25800" for a in sorted(bufs)]
        if not self.run(lines, channel=self.shotcmd):
            return None
        addr = struct.unpack(">I", pub.read_bytes())[0]
        binf = self.out / f"{name}.bin"
        binf.unlink(missing_ok=True)
        os.replace(self.out / f"buf{addr:x}.bin", binf)
        ppm = self.out / f"{name}.ppm"
        subprocess.run(["node", str(hbot.FB2PNG), str(binf), str(ppm), "320", "240"],
                       capture_output=True)
        png = self.out / f"{name}.png"
        subprocess.run(["magick", str(ppm), str(png)], capture_output=True)
        ppm.unlink(missing_ok=True)
        return png, binf

    def close(self):
        if self.alive():
            self.p.kill()
            self.p.wait(timeout=20)
        for f in ("SWEEP.TOS", "sweep.ini", "sweeparm.ini", "sweepterm.ini"):
            (self.d / f).unlink(missing_ok=True)
