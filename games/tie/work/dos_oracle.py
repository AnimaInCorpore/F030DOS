#!/usr/bin/env python3
"""Run the original TIE Fighter CD in DOSBox Staging and read its memory.

The game's own CD check (analysis/ztie.md, section 7 item 10) wants a real
MSCDEX drive that holds \\ASTREAM\\A.WRK.  DOSBox Staging supplies the
redirector itself, so mounting the player's CD image answers the check: no
DOS ATAPI driver, and no change to the game.

A copy of the installed game goes to build/dos/<name>/C; `game/` is never
written.  DOSBox's HTTP interface (127.0.0.1 only) reads and writes the
guest's linear memory and its registers between two instructions.

    python work/dos_oracle.py boot --seconds 60          # sample a run
    python work/dos_oracle.py boot --keep --seconds 5    # leave it running
    python work/dos_oracle.py stop boot

Needs DOSBox Staging 0.83 or later (DOSBOX=<path of dosbox.exe>).
"""
import argparse
import hashlib
import http.client
import json
import os
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAME = ROOT / "game/SWTieCD"
OUT = ROOT / "build/dos"
EXE_SIZE = 1031495
PORT = 8086

CONF = """[sdl]
output = texture
fullscreen = false
[dosbox]
machine = svga_s3
memsize = {memory}
[cpu]
core = normal
cpu_cycles = {cycles}
cpu_cycles_protected = {cycles}
[dos]
ems = true
xms = true
[mixer]
nosound = true
[sblaster]
{sound}
[speaker]
pcspeaker = off
[midi]
mididevice = none
[webserver]
webserver_enabled = on
webserver_bind_address = 127.0.0.1
webserver_port = {port}
[autoexec]
@echo off
mount c "{c}"
imgmount d "{cd}" -t iso
c:
cd \\tiecd
{keys}
{command}
echo ended > c:\\ended.txt
"""


SOUND = {"none": "sbtype = none\noplmode = none",
         "sb16": "sbtype = sb16\nsbbase = 220\nirq = 7\ndma = 1\nhdma = 5\noplmode = opl3"}


class Stops:
    """Stops in the game's code, over the memory interface alone.

    `set` replaces one or more whole instructions (five bytes at least, none
    of them a branch or a call) by a jump to a routine in the unused tail of
    the code object's last page.  The routine saves the registers and the
    game's 250 Hz counter, reports the stop and waits; `go` lets it put the
    counter back, execute the replaced instructions and return.  So a stop
    costs the game no time of its own clock, however long the harness reads.
    Interrupts stay on.  Addresses are the link addresses of work/lin.py.
    """

    CLOCK = 0xFB650
    CAVE, CAVE_END = 0xBAE90, 0xBB000
    NAMES = ("edi", "esi", "ebp", "esp", "ebx", "edx", "ecx", "eax")

    def __init__(self, guest, code, data, image):
        self.g, self.code, self.data, self.mem = guest, code, data, image
        self.links, self.kept = [], []
        n = self.CAVE_END - self.CAVE
        if any(self.read(self.CAVE, n)):
            raise RuntimeError("the tail of the code object is in use")
        self.hit = self.host(self.CAVE)         # u32 number of the stop, 0: runs
        self.ticks, self.stack = self.hit + 4, self.hit + 8
        self.free = self.CAVE + 12

    def host(self, link):
        return link + (self.data if link >= 0xC0000 else self.code)

    def read(self, link, n):
        return self.g.read(self.host(link), n)

    def u16(self, link):
        return int.from_bytes(self.read(link, 2), "little")

    def u32(self, link):
        return int.from_bytes(self.read(link, 4), "little")

    def set(self, link):
        from capstone import CS_ARCH_X86, CS_MODE_32, Cs
        n = 0
        for i in Cs(CS_ARCH_X86, CS_MODE_32).disasm(bytes(self.mem[link:link + 24]), link):
            if i.mnemonic[0] == "j" or i.mnemonic in ("call", "ret", "loop"):
                raise ValueError(f"{link:#x}: {i.mnemonic} cannot be moved")
            n += i.size
            if n >= 5:
                break
        d = lambda v: (v & 0xFFFFFFFF).to_bytes(4, "little")
        old = self.read(link, n)
        self.links.append(link)
        clock = d(self.host(self.CLOCK))
        stub = (b"\x9c\x60"                                      # pushfd; pushad
                + b"\xa1" + clock + b"\xa3" + d(self.ticks)       # keep the clock
                + b"\x89\x25" + d(self.stack)                    # keep esp
                + b"\xc7\x05" + d(self.hit) + d(len(self.links))
                + b"\x83\x3d" + d(self.hit) + b"\x00\x75\xf7"   # wait for 0
                + b"\xa1" + d(self.ticks) + b"\xa3" + clock
                + b"\x61\x9d" + old)                            # popad; popfd
        at = self.free
        stub += b"\xe9" + d(link + n - (at + len(stub) + 5))
        self.free += len(stub)
        if self.free > self.CAVE_END:
            raise RuntimeError("no room for another stop")
        self.g.write(self.host(at), stub)
        self.g.write(self.host(link), b"\xe9" + d(at - (link + 5)) + b"\x90" * (n - 5))

    def wait(self, seconds=20):
        """The link address of the stop that the game reached, or None.
        `cpu` then holds the registers and `clock` the game's time in ticks."""
        end = time.time() + seconds
        while time.time() < end:
            n, ticks, esp = struct.unpack("<3I", self.g.read(self.hit, 12))
            if n:
                self.cpu = dict(zip(self.NAMES, struct.unpack("<8I", self.g.read(esp, 32))))
                self.clock = self.u32(0xD2B84) + ticks
                return self.links[n - 1]
        return None

    def go(self):
        self.g.write(self.hit, bytes(4))


def loaded(guest, image, seconds=30):
    """(code, data): what to add to link addresses, once the game is in memory."""
    marks = ((0x8B4F0, 24), (0xC0D71, 30))
    end, found = time.time() + seconds, {}
    guess = {0x8B4F0: 0x1EA000, 0xC0D71: 0x1E5000}
    while time.time() < end:
        for at, n in marks:
            want = bytes(image[at:at + n])
            if guest.read(at + guess[at], n) == want:
                found[at] = guess[at]
                continue
            i = guest.read(0x100000, 0xF00000).find(want)
            if i >= 0:
                found[at] = 0x100000 + i - at
        # The loader copies the pages first and relocates them afterwards; a
        # stop set before the program runs would be overwritten.
        if len(found) == 2:
            code, data = found[marks[0][0]], found[marks[1][0]]
            c = guest.cpu()
            if c["cs"] == 0x160 and 0x10000 <= c["eip"] - code < 0xC0000:
                return code, data
        time.sleep(0.02)
    sys.exit("the game was not loaded")


def dosbox():
    if os.environ.get("DOSBOX"):
        return os.environ["DOSBOX"]
    local = Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/DOSBox Staging/dosbox.exe"
    return str(local) if local.exists() else "dosbox"


class Guest:
    """The machine inside a running DOSBox."""

    def __init__(self, port=PORT):
        self.port, self.line = port, None

    def _call(self, path, data=None, method="GET", kind="application/octet-stream"):
        """One request.  The connection stays open: 2 ms a call instead of 11."""
        for again in (True, False):
            kept = self.line is not None
            try:
                if not kept:
                    self.line = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
                self.line.request(method, "/api/v1" + path, data, {"Content-Type": kind} if data is not None else {})
                r = self.line.getresponse()
                body = r.read()
                break
            except (OSError, http.client.HTTPException) as e:
                self.line.close()
                self.line = None
                if not (again and kept):
                    raise OSError(f"{method} {path}: {e}") from e
        if r.status >= 300:
            raise OSError(f"{method} {path}: HTTP {r.status}")
        return body

    def cpu(self):
        r = json.loads(self._call("/cpu/state"))
        return r.get("registers", r)

    def read(self, at, n):
        return self._call(f"/memory/{at:#x}/{n:#x}")

    def write(self, at, data):
        self._call(f"/memory/{at:#x}", bytes(data), "PUT")

    def u8(self, at):
        return self.read(at, 1)[0]

    def u16(self, at):
        return int.from_bytes(self.read(at, 2), "little")

    def u32(self, at):
        return int.from_bytes(self.read(at, 4), "little")

    def text(self):
        """The 80x25 text screen, while the machine is in a text mode."""
        b = self.read(0xB8000, 4000)[::2]
        rows = (b[i:i + 80].decode("cp437").rstrip() for i in range(0, 2000, 80))
        return "\n".join(r for r in rows if r)


def silence(ini):
    """IMUSE.INI with "no sound card": its first two 14-byte names are the
    music and the digital driver; empty ones load no driver."""
    b = bytearray(ini.read_bytes())
    b[0:28] = bytes(28)
    ini.write_bytes(b)


def prepare(name, sound="none"):
    exe = GAME / "TIECD/Z_TIE__.EXE"
    if exe.stat().st_size != EXE_SIZE:
        sys.exit("Z_TIE__.EXE is not the build this project works from")
    work = OUT / name
    shutil.rmtree(work, ignore_errors=True)
    (work / "C").mkdir(parents=True)
    shutil.copytree(GAME / "TIECD", work / "C/TIECD")
    shutil.copyfile(GAME / "TIE.CD", work / "C/TIE.CD")
    if sound == "none":
        silence(work / "C/TIECD/IMUSE.INI")
    (work / "exe.sha256").write_text(hashlib.sha256(exe.read_bytes()).hexdigest() + "\n")
    return work


def start(work, cycles=25000, command="TIE.EXE", keys="", port=PORT, window=False, sound="none", memory=16):
    conf = work / "dosbox.conf"
    conf.write_text(CONF.format(c=(work / "C").as_posix(), cd=(GAME / "cd/SWTIECD.cue").as_posix(),
                                cycles=cycles, command=command, port=port, sound=SOUND[sound], memory=memory,
                                keys=f"autotype {keys}" if keys else ""))
    env = dict(os.environ, SDL_AUDIODRIVER="dummy")
    if not window:
        env["SDL_VIDEODRIVER"] = "dummy"
    p = subprocess.Popen([dosbox(), "--noprimaryconf", "--nolocalconf", "--conf", str(conf)], env=env, cwd=work,
                         stdout=(work / "dosbox.log").open("w"), stderr=subprocess.STDOUT)
    (work / "pid").write_text(str(p.pid))
    g = Guest(port)
    end = time.time() + 20
    while True:
        try:
            g.cpu()
            return p, g
        except OSError:
            if p.poll() is not None or time.time() > end:
                p.poll() is None and p.terminate()
                sys.exit(f"DOSBox did not answer; see {work / 'dosbox.log'}")
            time.sleep(0.1)


def stop(work):
    pid = work / "pid"
    if pid.exists():
        if os.name == "nt":
            subprocess.run(["taskkill", "/F", "/PID", pid.read_text()], capture_output=True)
        else:
            os.kill(int(pid.read_text()), 15)
        pid.unlink()


def main():
    a = argparse.ArgumentParser()
    a.add_argument("name")
    a.add_argument("target", nargs="?")
    a.add_argument("--seconds", type=float, default=60)
    a.add_argument("--every", type=float, default=2)
    a.add_argument("--cycles", type=int, default=25000)
    a.add_argument("--command", default="TIE.EXE")
    a.add_argument("--keys", default="", help="AUTOTYPE's arguments")
    a.add_argument("--port", type=int, default=PORT, help="one port per instance; instances can run side by side")
    a.add_argument("--keep", action="store_true", help="leave DOSBox running")
    a.add_argument("--sound", choices=SOUND, default="none")
    a.add_argument("--window", action="store_true")
    a = a.parse_args()
    if a.name == "stop":
        return stop(OUT / a.target)
    work = prepare(a.name, a.sound)
    p, g = start(work, a.cycles, a.command, a.keys, port=a.port, window=a.window, sound=a.sound)
    began, last = time.time(), None
    try:
        while time.time() - began < a.seconds and p.poll() is None:
            ended = (work / "C/ENDED.TXT").exists()
            mode, c = g.u8(0x449), g.cpu()
            print(f"{time.time() - began:6.1f}s mode {mode:02x} tick {g.u32(0x46C):7d} "
                  f"cs:eip {c['cs']:04x}:{c['eip']:08x} esp {c['esp']:08x}")
            if mode in (2, 3):
                t = g.text()
                if t != last:
                    print("    | " + t.replace("\n", "\n    | "))
                    last = t
            if ended:
                print("the game returned to DOS")
                break
            time.sleep(a.every)
    except OSError as e:
        print("the interface closed:", e)
    if p.poll() is not None:
        print("DOSBox ended by itself, exit", p.returncode)
    elif not a.keep:
        stop(work)


if __name__ == "__main__":
    main()
