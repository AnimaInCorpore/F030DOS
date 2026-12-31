#!/usr/bin/env python3
"""The rooms that are played, with a mouse and keys that come through the keyboard
processor.

    python work/falcon_mouse.py          about 80 s; Windows only

work/falcon_film.py live hands its packets to TOS's mouse vector.  Here moves,
clicks and keys are posted to the window of an own Hatari, without taking the focus
or the real pointer (as UW2's translate/storm.py does), so they arrive as bytes at
the ACIA.  Hatari's debugger writes the program's memory to a file every half second.
In the registration the pointer has to stop at the upper edge and to choose a pilot of
the list (the line where the button is let go: Hatari's window puts the pointer back
when a posted button goes down, so not the one it was on); a letter behind his name
and Enter make a new one, with his file, and bring the menu.  There the pointer reaches door 3, whose sign and door
follow; the click has to bring the Tech Room, a click on its button the next ship, and
one on its door the menu again.  Target artefact: no DOS counterpart.
"""
import ctypes
import os
import re
import struct
import subprocess
import sys
import time

import falcon_film as f

FIRST, EVERY, SHOTS = 1260, 30, 60              # vertical blanks
NAMES = "mouse_x", "menu_on", "sign_place", "frame", "menu_next", "sign", "scene", "room_scene", "room_ship", \
    "desk_scene", "name_text"
MEMORY = 0xC0000                                # the variables lie below that
SHORT = "NEWACE7", "TOPACE7"                    # of the four pilots that the CD-ROM has


def symbols(d):
    """The places of the variables behind the program's start, from the linker's map."""
    m = subprocess.run([str(f.TOOLS / "vlink/vlink"), str(d / "film.o"), "-b", "ataritos", "-tos-flags", "1", "-e",
                        "_main", "-M", "-o", str(d / "map.tos")], check=True, capture_output=True, text=True).stdout
    out = {}
    for name in NAMES + ("palette_copy",):
        found = re.search(rf"0x([0-9a-f]+)\s+{name}:", m)
        out[name] = int(found.group(1), 16)
    return out


def window(pid):
    from ctypes import wintypes as w
    user, found = ctypes.windll.user32, []

    @ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
    def look(h, _):
        owner = w.DWORD()
        user.GetWindowThreadProcessId(h, ctypes.byref(owner))
        if owner.value == pid and user.IsWindowVisible(h):
            found.append(h)
        return True

    user.EnumWindows(look, 0)
    return found[0] if found else None


def main():
    d = f.build("play", "-mouse")
    at, code = symbols(d), (d / "C/TIE.TOS").read_bytes()[28:]
    for old in (*d.glob("m*.bin"), *(d / f"C/{n}A.TFR" for n in SHORT if (d / f"C/{n}A.TFR").exists())):
        old.unlink()
    lines = []
    for i in range(SHOTS):
        shot = d / f"m{i}.bin"
        (d / f"m{i}.ini").write_text(f"savebin {shot.as_posix()} 0 ${MEMORY:x}\n")
        lines.append(f"b VBL > {FIRST + i * EVERY} :once :trace :quiet :file {(d / f'm{i}.ini').as_posix()}\n")
    (d / "mouse.ini").write_text("".join(lines))
    env = dict(f.ENV, SDL_AUDIODRIVER="dummy", SDL_WINDOW_ACTIVATE_WHEN_SHOWN="0")
    rows, start = [], None
    with (d / "mouse.log").open("w") as log:
        p = subprocess.Popen(f.hatari(d, "vga", "--sound", "off", "--parse", str(d / "mouse.ini")),
                             cwd=d / "C", env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            post = ctypes.windll.user32.PostMessageW
            post.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_size_t, ctypes.c_ssize_t]
            x, y, h, end = 400, 400, None, time.time() + 110

            def move(dx, dy, times, keys=0):
                nonlocal x, y
                for _ in range(times):
                    x, y = min(max(x + dx, 2), size[2] - 3), min(max(y + dy, 2), size[3] - 3)   # in the window
                    post(h, 0x200, keys, (y & 0xFFFF) << 16 | x & 0xFFFF)
                    time.sleep(.008)

            def shot(i):
                path = d / f"m{i}.bin"
                while not (path.exists() and path.stat().st_size == MEMORY):
                    if time.time() > end or p.poll() is not None:
                        sys.exit(f"no snapshot {i}")
                    time.sleep(.02)
                time.sleep(.05)
                ram = path.read_bytes()
                nonlocal start
                if start is None:               # a stretch of code without an address in it
                    c = at["palette_copy"]
                    start = ram.find(code[c:c + 48]) - c
                get = lambda n, fmt: struct.unpack_from(fmt, ram, start + at[n])[0]
                place = get("sign_place", ">I")
                row = dict(x=get("mouse_x", ">h"), y=struct.unpack_from(">h", ram, start + at["mouse_x"] + 2)[0],
                           menu=get("menu_on", ">B") != 0, frame=get("frame", ">H"),
                           door=0 if not place else struct.unpack_from(">H", ram, place + 8)[0] // 4,
                           room=get("scene", ">I") == start + at["room_scene"], ship=get("room_ship", ">H"),
                           desk=get("scene", ">I") == start + at["desk_scene"],
                           name=get("name_text", "10s").split(b"\0")[0].decode("ascii"),
                           sign=struct.unpack_from(">H", ram, get("sign", ">I") + 26)[0] if get("sign", ">I") else 0)
                rows.append(row)
                print(i, row, flush=True)
                return row

            shot(0)
            h = window(p.pid)
            size = (ctypes.c_long * 4)()
            ctypes.windll.user32.GetClientRect(ctypes.c_void_p(h), size)
            move(0, 0, 1)
            shot(1)
            move(-6, -6, 90)                    # against the edge
            edge = shot(3)["y"]
            i = 5

            def click(to_x, to_y, near=(12, 6)):    # there by what the snapshots say; the one before and those after
                nonlocal i
                while True:
                    r = shot(i)
                    i += 2
                    dx, dy = to_x - r["x"], to_y - r["y"]
                    if abs(dx) < near[0] and abs(dy) < near[1]:
                        break
                    n = max(1, max(abs(dx), abs(dy)) // 8)
                    move(round(dx / n), round(dy / n), n)
                there = shot(i - 1)
                post(h, 0x201, 1, y << 16 | x)
                time.sleep(.15)
                post(h, 0x202, 0, y << 16 | x)
                i += 3
                return there, [shot(k) for k in range(i - 3, i)]

            def key(scan):
                post(h, 0x100, 0, scan << 16 | 1)
                time.sleep(.1)
                post(h, 0x101, 0, 0xC0 << 24 | scan << 16 | 1)
                time.sleep(.3)

            at_desk, picked = click(100, 113, (20, 3))
            key(0x1E)                           # A
            typed = shot(i)
            key(0x1C)                           # Enter
            i += 4
            over, room = click(240, 77)
            _, ship = click(279, 157)
            move(6, 0, 90)                      # to the right edge: then there is a way to the left
            _, after = click(40, 72, (40, 40))    # the door is large
        finally:
            p.terminate()
            p.wait()
            for old in d.glob("m*.bin"):
                old.unlink()
    good = (edge == 0 and at_desk["desk"] and picked[-1]["name"] in SHORT
            and typed["name"] == picked[-1]["name"] + "A" and (d / f"C/{typed['name']}.TFR").exists() and (typed["x"], typed["y"]) == (280, 115) and over["menu"] and not over["desk"]
            and over["door"] == 3 and over["sign"] == 1 and room[-1]["room"] and room[-1]["ship"] == 0
            and ship[-1]["ship"] == 1 and after[-1]["menu"] and not after[-1]["room"])
    print("the mouse of the program that is played:", "the edge, a new pilot, door 3 with its sign, the room, its next ship, its door "
          "and the menu again" if good else "NOT as expected")
    sys.exit(not good)


if __name__ == "__main__":
    main()
