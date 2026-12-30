#!/usr/bin/env python3
"""Build TIE Fighter's logo, main menu and Tech Room for the Falcon, play them, or
test them.

    python work/falcon_film.py play     the program, in Hatari
    python work/falcon_film.py check    every picture and its colours, read back
                                        from the display, compared with the
                                        recordings of DOS (work/dos_capture.py)
    python work/falcon_film.py live     the same with a mouse: scripted packets
                                        through TOS's mouse vector, two clicks,
                                        Escape; compared with browser/*.js
    python work/falcon_film.py views    every ship of the Tech Room from sides taken at
                                        random (--count, --seed), compared with
                                        browser/tie-tech.js
    python work/falcon_film.py pace     how long the work for a film frame takes
                                        and when the pictures come, beside DOS
    python work/falcon_film.py build    TIE.TOS only

    --no-dsp                            with any of them: the 68030 draws the ships, as
                                        where the DSP is not to be had
    --scene tech, --scene ships         check and pace take this recording of the
                                        Tech Room instead of the logo and the menu

The program runs in build/falcon/<what>/C with the files of the game that it reads;
in a test the menu and the room get the input that the recording has.  Needs the
patched, cycle-exact Hatari of F030Arcade, its TOS, vasm and vlink, and for the DSP's
part (ship_dsp.py) DOSBox and Motorola's assembler.  Target artefact: no DOS counterpart.
"""
import argparse
import json
import os
import shutil
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path

import ship_dsp

ROOT = Path(__file__).resolve().parent.parent
TOOLS = Path(os.environ.get("F030ARCADE", ROOT.parents[2] / "F030Arcade")) / "third_party"
HATARI = os.environ.get("HATARI", str(TOOLS / "hatari/build-ucrt64/src/hatari.exe"))
TOS = os.environ.get("TOS", str(TOOLS / "tos/tos402.img"))
DLLS = os.environ.get("UCRT64_BIN", r"C:\msys64\ucrt64\bin")      # Hatari ends without a word if they are missing
ENV = dict(os.environ, PATH=DLLS + os.pathsep + os.environ.get("PATH", ""))
SOURCE = ROOT / "src/target/falcon/film"
GAME = ROOT / "game/SWTieCD/TIECD"
ROOMS = "BLUEPRNT", "SHIPSET1", "SHIPSET2", "SPECIES", "SPECIES2", *(f"SHIP{n}" for n in range(1, 13))
DOOR = [(240, 77, 0)] * 4 + [(240, 77, 1), (240, 77, 0)]        # a click on the third door
RECORD = 768 + 64000
TIMER = 2457600 / 64 / 153
# mouse packets: menu or room, frame, buttons (2 left, 1 right; -1 is Escape), way in
# x and y.  The pointer begins at 190,100, in the room at 256,156.
LIVE = [(1, 3, 0, 0, -20), (1, 4, 0, 45, -5),                       # to door 3
        (1, 10, 0, 127, 20), (1, 10, 0, 127, 0), (1, 10, 0, 0, 127),    # against the lower right corner
        (1, 12, 0, -127, -127), (1, 13, 0, -127, -127), (1, 14, 0, -127, 0),   # and the upper left one
        (1, 16, 0, 64, 110), (1, 18, 2, 0, 0), (1, 19, 2, 120, 0), (1, 21, 0, 0, 0),    # down on 6, up elsewhere
        (2, 5, 0, -40, -5), (2, 7, 1, 0, 0), (2, 7, 0, 100, 0),     # a click between two frames, and away
        (3, 3, 0, 50, -23), (3, 5, 2, 0, 0), (3, 6, 0, 0, 0),       # door 3
        (4, 3, 0, 20, 0), (4, 5, 2, 0, 0), (4, 7, 0, 0, 0),         # the next ship,
        (4, 12, 2, 0, 0), (4, 12, 0, -95, 0), (4, 12, 0, -95, 0),   # the next within a frame,
        (4, 15, 2, 0, 0), (4, 17, 0, 0, 0), (4, 20, 0, 0, 15),      # one back,
        (4, 21, 2, 0, 0), (4, 23, 0, 40, 0),                        # turned, let go elsewhere,
        (4, 26, 0, -100, -90), (4, 34, 1, 0, 0), (4, 35, 0, 0, 0),  # the door
        (5, 3, 0, 50, -23), (5, 4, 2, 0, 0), (5, 5, 0, 0, 0),
        (6, 4, 0, -127, -60), (6, 6, 0, -80, 0), (6, 9, -1, 0, 0),  # the same ship; its door, Escape
        (7, 4, 0, 20, 30), (7, 6, -1, 0, 0)]
ROOM = 4, 6                                                         # behind the clicks on door 3


def recorded(scene):
    return json.loads((ROOT / f"build/dos/capture/{scene}.json").read_text())


def build(what, monitor="", scene="menu", no_dsp=False):
    d = ROOT / "build/falcon" / (what + monitor + (f"-{scene}" if scene != "menu" else ""))
    (d / "C/RESOURCE").mkdir(parents=True, exist_ok=True)
    options = {"check": ["-DTAP_ON"], "live": ["-DTAP_ON", "-DLIVE_ON"],
               "views": ["-DTAP_ON", "-DVIEWS_ON"], "pace": ["-DPACE_ON"]}.get(what, [])
    options += ["-DROOM_ON"] if scene != "menu" else []
    options += ["-DNO_DSP"] if no_dsp else []
    ship_dsp.build()
    subprocess.run([str(TOOLS / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", *options, "-I", str(SOURCE),
                    "-I", str(ship_dsp.OUT), "-L", str(d / "film.lst"), "-o", str(d / "film.o"), str(SOURCE / "main.s")], check=True)
    subprocess.run([str(TOOLS / "vlink/vlink"), str(d / "film.o"), "-b", "ataritos", "-tos-flags", "1",
                    "-e", "_main", "-o", str(d / "C/TIE.TOS")], check=True)
    for f in ("LOGO", "EMPIRE", "MAINMENU", "TIETEXT0", *ROOMS):
        if (GAME / f"RESOURCE/{f}.LFD").exists():       # there is no SHIP8 to 12
            shutil.copy(GAME / f"RESOURCE/{f}.LFD", d / "C/RESOURCE")
    shutil.copy(GAME / "Z_TIE__.EXE", d / "C")
    if what == "live":
        (d / "C/LIVE.RAW").write_bytes(b"".join(
            struct.pack(">HBbbB", menu << 8 | frame, 0xF8 | buttons if buttons >= 0 else 0, x, y, 0)
            for menu, frame, buttons, x, y in LIVE))
    elif options and what != "views":
        frames = {r["frame"]: (*r["taken"], r["buttons"]) for r in recorded(scene)}
        script = b"".join(struct.pack(">3H", *frames[f]) for f in sorted(frames))
        if scene != "menu":
            (d / "C/ROOM.RAW").write_bytes(script)
            script = b"".join(struct.pack(">3H", *p) for p in DOOR)
        (d / "C/INPUT.RAW").write_bytes(script)
    for f in ("TAP.LOG", "TAP.END", "PACE.LOG"):
        (d / "C" / f).unlink(missing_ok=True)
    return d


def hatari(d, monitor, *more):
    return [HATARI, "--machine", "falcon", "--cpulevel", "3", "--cpuclock", "16", "--cpu-exact", "true", "--mmu",
            "false", "--videl-contention", "true", "--dsp", "emu", "--ttram", "0", "--memsize", "4",
            "--monitor", monitor, "--tos", TOS, "--fast-boot", "true", "--patch-tos", "true", "--confirm-quit",
            "off", *more, "--harddrive", str(d / "C"), "--auto", "C:\\TIE.TOS"]


def run(d, a):
    env = dict(ENV, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    begin, last = time.time(), (0, time.time())     # give up when nothing more is written
    with (d / "hatari.log").open("w") as log:
        p = subprocess.Popen(hatari(d, a.monitor, "--sound", "off", "--fast-forward", "on"),
                             cwd=d / "C", env=env, stdout=log, stderr=subprocess.STDOUT)
        while time.time() < begin + a.seconds and p.poll() is None and not (d / "C/TAP.END").exists():
            time.sleep(0.2)
            size = (d / "C/TAP.LOG").stat().st_size if (d / "C/TAP.LOG").exists() else 0
            last = (size, time.time()) if size != last[0] else last
            if a.what in ("check", "live", "views") and time.time() > last[1] + 15:
                break
        done = (d / "C/TAP.END").exists()
        if p.poll() is None:
            p.terminate()
            p.wait()
    if not done:
        print("the program did not come to its end; what there is:")
    return done


BIT = [[bytes((v >> 7 - b & 1) << p for v in range(256)) for p in range(8)] for b in range(8)]


def chunky(planes):
    """The Falcon's eight planes, sixteen pixels in eight words, a byte a pixel."""
    out, plane = bytearray(64000), []
    for p in range(8):
        row = bytearray(8000)
        row[0::2], row[1::2] = planes[2 * p::16], planes[2 * p + 1::16]
        plane.append(row)
    for b in range(8):                              # every eighth pixel of all planes at once
        n = 0
        for p in range(8):
            n |= int.from_bytes(plane[p].translate(BIT[b][p]), "little")
        out[b::8] = n.to_bytes(8000, "little")
    return bytes(out)


def faded(colours, step):
    """0x9FB94: the colours of the first half of a fade over black, 16 steps."""
    level = max(1, step * 256 // 8)
    return bytes(c - c * level // 256 for c in colours)


def expected(what):
    """(scene, frame, step, pixels, colours) of every picture.  In DOS the menu
    fades from the pilot's registration, here from the logo's last picture; the
    room fades from the hangar in both, but its doors were not the same: None."""
    for scene in ("logo", "menu") if what == "menu" else (what,):
        dos = zlib.decompress((ROOT / f"build/dos/capture/{scene}.bin").read_bytes())
        for i, r in enumerate(recorded(scene)):
            pixels, colours = dos[i * RECORD:i * RECORD + 64000], dos[i * RECORD + 64000:(i + 1) * RECORD]
            if what != "menu" and i < 8:
                pixels = None
            if scene == "menu" and i < 8:
                pixels, colours = last[0], faded(last[1], i)
            elif scene == "logo":
                last = pixels, colours
            yield scene, r["frame"] - (scene == "logo"), r["step"], pixels, colours


def taken():
    """0x8F2A4, 0x8F5A8: what each frame of each menu or room takes from the packets of LIVE."""
    out, menu = [], 1
    while menu <= LIVE[-1][0]:
        x, y, keys, was, frames = *((256, 156) if menu in ROOM else (190, 100)), 0, 0, []
        up = True
        last = [p for p in LIVE if p[0] == menu][-1]
        for f in range(last[1] + (1 if last[2] < 0 else 2)):    # Escape ends it at once
            seen, at = 0, (x, y)
            for m, g, b, dx, dy in LIVE:
                if (m, g) == (menu, f) and b >= 0:
                    x, y, keys = min(319, max(0, x + dx)), min(199, max(0, y + dy)), b
                    seen |= b
                    up |= not b
                    at = (x, y) if b else at
            if keys:
                seen, at = seen | keys, (x, y)
            now, place = (0, (x, y)) if not seen or (up and seen == was) else (seen, at)
            frames.append(dict(x=place[0], y=place[1], button=now != 0, px=x, py=y))
            up, was = not keys, now
        out.append(frames)
        menu += 1
    return out


def reference(d):
    (d / "taken.json").write_text(json.dumps(taken()))
    subprocess.run(["node", str(ROOT / "work/menu_check.mjs"), "--play", str(d / "taken.json"), str(d / "live")], check=True)
    data = (d / "live.ref").read_bytes()
    for i, r in enumerate(json.loads((d / "live.ref.json").read_text())):
        yield r["scene"], r["frame"], r["step"], data[i * RECORD:i * RECORD + 64000], data[i * RECORD + 64000:(i + 1) * RECORD]


def check(d, want, whose):
    log = (d / "C/TAP.LOG").read_bytes() if (d / "C/TAP.LOG").exists() else b""
    n, want, bad = len(log) // RECORD, list(want), 0
    for i, (scene, frame, step, w, wc) in enumerate(want[:n]):
        colours, pixels = log[i * RECORD:i * RECORD + 768], chunky(log[i * RECORD + 768:(i + 1) * RECORD])
        p = [k for k in range(64000) if pixels[k] != w[k]] if w and pixels != w else []
        c = [k for k in range(768) if colours[k] != wc[k]] if colours != wc else []
        if p or c:
            bad += 1
            if bad <= 10:
                print(f"{scene}, picture {i}, frame {frame}.{step}: {len(p)} pixels"
                      + (f" from {p[0] % 320},{p[0] // 320}: {pixels[p[0]]} for {w[p[0]]}" if p else "")
                      + f", {len(c)} colour bytes" + (f" from {c[0]}: {colours[c[0]]} for {wc[c[0]]}" if c else ""))
    if n != len(want):
        print(f"{n} pictures, {whose} has {len(want)}")
        bad += 1
    names = " and ".join(dict.fromkeys(w[0] for w in want))
    print(f"{names}: {bad} of {n} pictures differ" if bad else f"{names}: all {n} pictures and palettes are those of {whose}")
    return not bad


def ships(what, d, *more):
    return not subprocess.run(["node", str(ROOT / "work/ship_views.mjs"), what, str(d / "C"), *map(str, more)]).returncode


def pace(d):
    log = (d / "C/PACE.LOG").read_bytes()
    records = [struct.unpack_from(">HHIII", log, o) for o in range(0, len(log), 16)]
    good = True
    for scene, base in (("logo", 0), ("menu", 0x1000)):
        begin, ready, shown = {}, {}, {}
        for kind, frame, ticks, raw, left in records:
            if frame & 0x1000 != base:
                continue
            at = (raw + (153 - left) / 153) / TIMER * 1000
            if kind == 2:
                shown.setdefault(frame - base, []).append(ticks)
            else:
                (begin, ready)[kind][frame - base] = at
        work = {f: ready[f] - begin[f] for f in ready}
        first = work.pop(0)
        worst = max(work, key=work.get)
        print(f"{scene}: work for a frame: {first:.1f} ms for the first, before anything of it is shown; then mean "
              f"{sum(work.values()) / len(work):.1f} ms, most {work[worst]:.1f} ms in frame {worst}, of the 80.0 ms it has")
        if scene == "menu":
            drawn = [w for w in work.values() if w > 5]
            print(f"  {len(drawn)} of {len(work)} frames had something new to draw: mean {sum(drawn) / len(drawn):.1f} ms")
        here = {f: shown[f][-1] - shown[f - 1][-1] for f in shown if f}
        if scene == "logo":
            dos = dict(json.loads((ROOT / "build/dos/capture/logo.times.json").read_text()))
        else:                                   # stopped at every picture, with the clock standing still
            at = {r["frame"]: r["clock"] for r in recorded("menu")}
            dos = {f: at[f] - at[f - 1] for f in at if f}
        print("  ticks of 1/250 s from frame to frame, where the Falcon and DOS are not the same:",
              " ".join(f"{f}:{here[f]}/{dos[f]}" for f in here if here[f] != dos.get(f)))
        total, want = sum(here.values()), sum(dos.values())
        print(f"  frames 1 to {max(here)}: {total} ticks, DOS {want}")
        late = [f for f in here if 1 < f and work[f] > 80]
        if late or abs(total - want) > 20:
            print("  too slow in frames", late)
            good = False
    return good


def pace_room(d, scene):
    """The Tech Room goes on at DOS's pace: frames for which there is no time have no picture."""
    log, notes, before = (d / "C/PACE.LOG").read_bytes(), {}, 0
    for kind, frame, _, raw, left in struct.iter_unpack(">HHIII", log):
        at = (raw + (153 - left) / 153) / TIMER * 1000
        if frame & 0x2000:                      # begun, ready, shown, a part is done, a ship is loaded: from and to
            notes.setdefault((kind, frame & 0xFFF), []).append(at)
        else:
            before = at
    mean = lambda v: sum(v) / len(v)
    begin, ready, shown = ({f: v[0] for (k, f), v in notes.items() if k == kind} for kind in range(3))
    loads = {f: v[1] - v[0] for (k, f), v in notes.items() if k == 4}
    ship = {r["frame"]: r["ship"] for r in recorded(scene)}
    drawn = {f: ready[f] - begin[f] for f in ready if f > 1 and f not in loads}
    print(f"{scene}: {begin[0] - before:.0f} ms from the hangar's last picture to the room, with its files from an emulated "
          f"drive; the first frame {ready[0] - begin[0]:.0f} ms")
    if len(loads) > 1:
        print(f"  another ship is loaded in {mean([v for f, v in loads.items() if f]):.0f} ms (mean)")
    parts = [[y - x for x, y in zip([begin[f], *notes[3, f]], [*notes[3, f], ready[f]])] for f in drawn]
    ship_, behind, page, rest = (mean(p) for p in zip(*parts))
    print(f"  work for a picture: mean {mean(list(drawn.values())):.1f} ms, most {max(drawn.values()):.1f} ms; of the mean the ship "
          f"{ship_:.1f} (on the DSP: that it begins), what is behind it {behind:.1f}, the ship onto the page {page:.1f}, "
          f"what is over it {rest:.1f}")
    late = sorted(w for w in drawn.values() if w > 80)
    print(f"  {len(late)} of {len(drawn)} frames had more than 80 ms of work")
    kinds = {}
    for f, w in drawn.items():
        kinds.setdefault(ship[f], []).append(w)
    order = sorted(kinds, key=lambda s: mean(kinds[s]))
    print("  the most work, by the ship's number:", ", ".join(f"{s}: {mean(kinds[s]):.0f}" for s in order[:-9:-1]),
          "ms; the least:", ", ".join(f"{s}: {mean(kinds[s]):.0f}" for s in order[:4]), "ms")
    print(f"  {sum(max(v) <= 80 for v in kinds.values())} of {len(kinds)} ships have a picture for every frame")
    last = max(shown)
    here, dos = shown[last] - shown[1] - sum(v for f, v in loads.items() if f > 1), (last - 1) * 80
    print(f"  {len(shown)} pictures for {last + 1} frames; from frame 1 to {last} {here / 1000:.2f} s and the loading, "
          f"DOS {dos / 1000:.2f} s")
    return abs(here - dos) < 400


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("what", choices=("build", "play", "check", "live", "views", "pace"))
    a.add_argument("--scene", choices=("menu", "tech", "ships"), default="menu")
    a.add_argument("--monitor", choices=("rgb", "vga", "tv"), default="vga")
    a.add_argument("--seconds", type=float, default=60)
    a.add_argument("--count", type=int, default=8, help="views: of each ship")
    a.add_argument("--seed", type=int, default=1, help="views: another one, other sides")
    a.add_argument("--no-dsp", action="store_true", help="the 68030 draws the ships, as where the DSP is not to be had")
    a = a.parse_args()
    d = build(a.what, (f"-{a.seed}" if a.what == "views" else "-" + a.monitor) + ("-68030" if a.no_dsp else ""), a.scene,
              a.no_dsp)
    if a.what == "build":
        print(d / "C/TIE.TOS")
    elif a.what == "play":
        subprocess.run(hatari(d, a.monitor), cwd=d / "C", env=ENV)
    else:
        if a.what == "views":
            ships("make", d, a.count, a.seed)
        done = run(d, a)
        good = {"check": lambda d: check(d, expected(a.scene), "DOS"),
                "pace": lambda d: pace(d) if a.scene == "menu" else pace_room(d, a.scene),
                "views": lambda d: ships("check", d),
                "live": lambda d: check(d, reference(d), "the reference")}[a.what](d)
        sys.exit(not (done and good))


if __name__ == "__main__":
    main()
