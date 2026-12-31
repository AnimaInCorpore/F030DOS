#!/usr/bin/env python3
"""Build TIE Fighter's logo, registration, main menu and Tech Room for the Falcon,
play them, or test them.

    python work/falcon_film.py play     the program, in Hatari
    python work/falcon_film.py check    every picture and its colours, read back
                                        from the display, compared with the
                                        recordings of DOS (work/dos_capture.py)
    python work/falcon_film.py live     the same with a mouse and keys: scripted packets
                                        through TOS's mouse vector and letters in its
                                        buffer, from room to room; compared with
                                        browser/*.js
    python work/falcon_film.py views    every ship of the Tech Room from sides taken at
                                        random (--count, --seed), compared with
                                        browser/tie-tech.js
    python work/falcon_film.py pace     how long the work for a film frame takes
                                        and when the pictures come, beside DOS
    python work/falcon_film.py films [STATE...]
                                        the title (8) and the animations, each from its
                                        own first picture on, several at a time, and
                                        every picture compared with DOS; with --pace how
                                        long the work for their frames takes instead
    python work/falcon_film.py build    TIE.TOS only

    --no-dsp                            with any of them: the 68030 draws the ships, as
                                        where the DSP is not to be had
    --scene tech, --scene ships         check and pace take this recording of the
                                        Tech Room instead of the logo and the menu
    --scene register, erase, reg2       or one of the registration; check compares the
                                        pilots' files that it leaves too

The program runs in build/falcon/<what>/C with the files of the game that it reads;
in a test the menu and the room get the input that the recording has.  Needs the
patched, cycle-exact Hatari of F030Arcade, its TOS, vasm and vlink, and for the DSP's
part (ship_dsp.py) DOSBox and Motorola's assembler.  Target artefact: no DOS counterpart.
"""
import argparse
import base64
import json
import os
import shutil
import struct
import subprocess
import sys
import time
import zlib
from concurrent.futures import ProcessPoolExecutor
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
DOOR5 = [(16, 128, *p[2:]) for p in DOOR]                       # on the fifth
DESKS = {"register": 1, "erase": 1, "reg2": 2}                  # the registration: before the menu, behind its door
RECORD = 768 + 64000
TIMER = 2457600 / 64 / 153
# mouse packets: the menu's or room's number in this run, frame, buttons (2 left, 1
# right), way in x and y; or keys: -1 and the letter, 27 is Escape.  The pointer begins
# at 190,100, in the Tech Room at 256,156, in the registration at 124,106 and is moved
# by the game; the registration's dialog takes its input more than once in a frame.
LIVE = [(1, 3, 0, -60, -20), (1, 4, 2, 0, 0), (1, 5, 0, 0, 0),      # the second pilot, who is captured
        (1, 10, 0, 127, 5), (1, 10, 0, 23, 0), (1, 12, 2, 0, 0), (1, 13, 0, 0, 0),    # the guard is at the door
        (1, 25, 0, -80, 79), (1, 27, 2, 0, 0), (1, 29, 0, 0, 0),    # delete him: a dialog,
        (1, 32, 0, -62, 10), (1, 33, 2, 0, 0), (1, 34, 2, 0, 30), (1, 35, 2, 0, -30), (1, 36, 0, 0, 0),    # yes
        (1, 40, -1, ord("r"), 0), (1, 40, -1, ord("o"), 0), (1, 40, -1, ord("o"), 0),   # a repeated key counts once
        (1, 40, -1, ord("k"), 0), (1, 40, -1, ord("x"), 0),         # and nothing after eight letters
        (1, 47, -1, 8, 0), (1, 52, -1, 13, 0),                      # a new pilot; Enter is a click on the door
        (2, 3, 0, 0, -20), (2, 4, 0, 45, -5),                       # to door 3
        (2, 10, 0, 127, 20), (2, 10, 0, 127, 0), (2, 10, 0, 0, 127),    # against the lower right corner
        (2, 12, 0, -127, -127), (2, 13, 0, -127, -127), (2, 14, 0, -127, 0),   # and the upper left one
        (2, 16, 0, 64, 110), (2, 18, 2, 0, 0), (2, 19, 2, 120, 0), (2, 21, 0, 0, 0),    # down on 6, up elsewhere
        (3, 5, 0, -40, -5), (3, 7, 1, 0, 0), (3, 7, 0, 100, 0),     # a click between two frames, and away
        (4, 3, 0, 50, -23), (4, 5, 2, 0, 0), (4, 6, 0, 0, 0),       # door 3
        (5, 3, 0, 20, 0), (5, 5, 2, 0, 0), (5, 7, 0, 0, 0),         # the next ship,
        (5, 12, 2, 0, 0), (5, 12, 0, -95, 0), (5, 12, 0, -95, 0),   # the next within a frame,
        (5, 15, 2, 0, 0), (5, 17, 0, 0, 0), (5, 20, 0, 0, 15),      # one back,
        (5, 21, 2, 0, 0), (5, 23, 0, 40, 0),                        # turned, let go elsewhere,
        (5, 26, 0, -100, -90), (5, 34, 1, 0, 0), (5, 35, 0, 0, 0),  # the door
        (6, 3, 0, 50, -23), (6, 4, 2, 0, 0), (6, 5, 0, 0, 0),
        (7, 4, 0, -127, -60), (7, 6, 0, -80, 0), (7, 9, -1, 27, 0),     # the same ship; its door, Escape
        (8, 3, 0, -127, 28), (8, 3, 0, -50, 0), (8, 5, 2, 0, 0), (8, 6, 0, 0, 0),   # door 5: the new pilot is there
        (9, 4, -1, ord("-"), 0), (9, 10, -1, 127, 0),               # another name, and his again
        (9, 14, 0, -127, 78), (9, 14, 0, -31, 0), (9, 16, 2, 0, 0), (9, 18, 0, 0, 0),    # the next page
        (9, 22, -1, 27, 0),
        (10, 4, 0, 20, 30), (10, 6, -1, 27, 0)]
ROOM = 5, 7                                                         # behind the clicks on door 3
DESK = 1, 9                                                         # before the menu, and behind door 5


def recorded(scene):
    return json.loads((ROOT / f"build/dos/capture/{scene}.json").read_text())


def takes(scene):
    """ROOM.RAW for the registration: who was there last, his level, and for every time
    that the original takes its input: x, y, buttons, a key, the cursor's half second.
    A dialog takes it once for each of its pictures; the picture that puts back what
    was under it takes none, and the one behind that belongs to the frame before."""
    had = json.loads((ROOT / f"build/dos/capture/{scene}.pilots.json").read_text())
    r, out, i = recorded(scene), [struct.pack(">10sH", had["last"].encode(), had["level"])], 0
    while i < len(r):
        frame = [x for x in r[i:i + 80] if x["frame"] == r[i]["frame"]]
        cursor = lambda x: x["blink"] or 0
        for x, blink in [(frame[0], cursor(frame[0 if r[i]["frame"] == 0 else -1]))] + [(x, cursor(x)) for x in frame if x["dialog"]]:
            out.append(struct.pack(">5H", *x["taken"], x["buttons"], x["key"], blink))
        i += len(frame)
    return b"".join(out)


def pilots(d, scene):
    """The pilots' files of the recording, in place of those that are there."""
    for p in (d / "C").glob("*.TFR"):
        p.unlink()
    for name, data in json.loads((ROOT / f"build/dos/capture/{scene}.pilots.json").read_text())["before"]:
        (d / f"C/{name}.TFR").write_bytes(base64.b64decode(data))


def build(what, monitor="", scene="menu", no_dsp=False):
    d = ROOT / "build/falcon" / (what + monitor + (f"-{scene}" if scene != "menu" else ""))
    (d / "C/RESOURCE").mkdir(parents=True, exist_ok=True)
    options = {"check": ["-DTAP_ON"], "live": ["-DTAP_ON", "-DLIVE_ON"],
               "views": ["-DTAP_ON", "-DVIEWS_ON"], "pace": ["-DPACE_ON"]}.get(what, [])
    options += {"films": ["-DTAP_ON"], "films-pace": ["-DPACE_ON"]}.get(what, [])
    options += ["-DSCENE_ON"] if scene == "film" else ["-DROOM_ON"] if scene != "menu" else []
    options += [f"-DDESK_ON={DESKS[scene]}"] if scene in DESKS else []
    options += ["-DNO_DSP"] if no_dsp else []
    ship_dsp.build()
    ship_dsp.build(SOURCE / "stream.asm")
    subprocess.run([str(TOOLS / "vasm/vasmm68k_mot"), "-quiet", "-Felf", "-m68030", *options, "-I", str(SOURCE),
                    "-I", str(ship_dsp.OUT), "-L", str(d / "film.lst"), "-o", str(d / "film.o"), str(SOURCE / "main.s")], check=True)
    subprocess.run([str(TOOLS / "vlink/vlink"), str(d / "film.o"), "-b", "ataritos", "-tos-flags", "1",
                    "-e", "_main", "-o", str(d / "C/TIE.TOS")], check=True)
    if scene == "film":
        return d
    if what in ("play", "live"):
        link(films_need(), d / "C")
    for f in ("LOGO", "EMPIRE", "MAINMENU", "TIETEXT0", "REGISTER", *ROOMS):
        if (GAME / f"RESOURCE/{f}.LFD").exists() and not (d / f"C/RESOURCE/{f}.LFD").exists():    # there is no SHIP8 to 12
            shutil.copy(GAME / f"RESOURCE/{f}.LFD", d / "C/RESOURCE")
    shutil.copy(GAME / "Z_TIE__.EXE", d / "C")
    if scene in DESKS:
        pilots(d, scene)
    elif what != "play" or not list((d / "C").glob("*.TFR")):   # who has played stays
        pilots(d, "erase") if what == "live" else [shutil.copy(p, d / "C") for p in GAME.glob("*.TFR")]
    if what == "live":
        (d / "C/LIVE.RAW").write_bytes(b"".join(
            struct.pack(">HBbbB", menu << 8 | frame, 0xF8 | buttons if buttons >= 0 else 0, x, y, 0)
            for menu, frame, buttons, x, y in LIVE))
    elif options and what != "views":
        frames = {r["frame"]: (*r["taken"], r["buttons"]) for r in recorded(scene)}
        script = b"".join(struct.pack(">3H", *frames[f]) for f in sorted(frames))
        if scene != "menu":
            (d / "C/ROOM.RAW").write_bytes(takes(scene) if scene in DESKS else script)
            script = b"".join(struct.pack(">3H", *p) for p in (DOOR5 if scene in DESKS else DOOR))
        (d / "C/INPUT.RAW").write_bytes(script)
    for f in ("TAP.LOG", "TAP.END", "PACE.LOG"):
        (d / "C" / f).unlink(missing_ok=True)
    return d


def link(names, to):
    """Files of the game for a test, from a copy that the emulated machine may open."""
    for f in names:
        own = ROOT / "build/falcon/game" / f.relative_to(GAME)
        if not own.exists():
            own.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(f, own)
        at = to / f.relative_to(GAME)
        at.parent.mkdir(parents=True, exist_ok=True)
        if not at.exists():
            os.link(own, at)


def films_need():
    """The files that the title and the animations read; no sound yet."""
    return [p for p in (GAME / "RESOURCE").glob("*.LFD") if not p.name.startswith(("TIESPCH", "TIEMUS", "TIESFX"))] \
        + list((GAME / "ASTREAM").glob("*")) + [GAME / "Z_TIE__.EXE"]


def film(name, a, program):
    """One animation by itself: the display begins with the recording's first picture."""
    state, order = (8, 0) if name == "title" else (*map(int, name.split("-")), 0)[:2]
    scene = name if name == "title" else "film-" + name
    d = ROOT / ("build/falcon/films-pace" if a.pace else "build/falcon/films") / name
    link(films_need(), d / "C")
    shutil.copy(program, d / "C/TIE.TOS")
    for f in ("TAP.LOG", "TAP.END", "PACE.LOG"):
        (d / "C" / f).unlink(missing_ok=True)
    index = recorded(scene)
    dos = zlib.decompress((ROOT / f"build/dos/capture/{scene}.bin").read_bytes())
    (d / "C/SCENE.RAW").write_bytes(struct.pack(">2H", state, order) + dos[:RECORD])
    env = dict(ENV, SDL_VIDEODRIVER="dummy", SDL_AUDIODRIVER="dummy")
    log, out, done, at = d / "C/TAP.LOG", [], 0, time.time()
    with (d / "hatari.log").open("w") as text:
        p = subprocess.Popen(hatari(d, a.monitor, "--sound", "off", "--fast-forward", "on"),
                             cwd=d / "C", env=env, stdout=text, stderr=subprocess.STDOUT)
        while p.poll() is None and time.time() < at + a.seconds and not (d / "C/TAP.END").exists():
            time.sleep(0.2)
            size = log.stat().st_size if log.exists() else 0
            at, done = (time.time(), size) if size != done else (at, done)
        ended = (d / "C/TAP.END").exists()
        if p.poll() is None:
            p.terminate()
            p.wait()
    if a.pace:
        return name, *pace_film(d, index)
    bad = 0
    with log.open("rb") as tap:
        n = 0
        while len(record := tap.read(RECORD)) == RECORD and n < len(index):
            colours, pixels = record[:768], chunky(record[768:])
            w, wc = dos[n * RECORD:n * RECORD + 64000], dos[n * RECORD + 64000:(n + 1) * RECORD]
            if pixels != w or colours != wc:
                bad += 1
                if bad <= 4:
                    p = [k for k in range(64000) if pixels[k] != w[k]]
                    c = [k for k in range(768) if colours[k] != wc[k]]
                    out.append(f"  picture {n}, frame {index[n]['frame'] - 1}.{index[n]['step']}: {len(p)} pixels"
                               + (f" from {p[0] % 320},{p[0] // 320}: {pixels[p[0]]} for {w[p[0]]}" if p else "")
                               + f", {len(c)} colour bytes" + (f" from {c[0] // 3}: {colours[c[0]]} for {wc[c[0]]}" if c else ""))
            n += 1
    if done // RECORD != len(index) or not ended:
        out.append(f"  {done // RECORD} pictures, DOS has {len(index)}" + ("" if ended else "; it did not come to its end"))
        bad += 1
    if not a.keep:
        log.unlink()
    return name, n, bad, out


def films(a):
    """Every recorded animation, several emulators at a time."""
    names = sorted((p.stem[5:] for p in (ROOT / "build/dos/capture").glob("film-*.json")), key=lambda n: [int(x) for x in n.split("-")])
    names = ["title"] * (not a.states or 8 in a.states) + [n for n in names if not a.states or int(n.split("-")[0]) in a.states]
    program = build("films-pace" if a.pace else "films", scene="film") / "C/TIE.TOS"      # build/falcon/films-film
    long = lambda n: -len(recorded(n if n == "title" else "film-" + n))
    names_by_length = sorted(names, key=long)
    with ProcessPoolExecutor(min(a.jobs, len(names))) as pool:
        results = list(pool.map(film, names_by_length, [a] * len(names), [program] * len(names)))
    results.sort(key=lambda r: names.index(r[0]))
    for name, n, bad, out in results:
        if bad or a.pace:
            print(f"{name}: {bad} of {n} pictures differ" if not a.pace else f"{name}:", *out, sep="\n" if not a.pace else " ")
    good = [r for r in results if not r[2]]
    if a.pace:
        print(f"{len(good)} of {len(results)} animations are never more than 250 ms behind DOS")
    else:
        print(f"{len(good)} of {len(results)} animations: all {sum(r[1] for r in good)} pictures and palettes are those of DOS")
    return len(good) == len(results)


def pace_film(d, index):
    if not (d / "C/PACE.LOG").exists():
        return 0, 1, ["it did not come to its end"]
    log = (d / "C/PACE.LOG").read_bytes()
    begin, ready, shown = {}, {}, {}
    for kind, frame, _, raw, left in struct.iter_unpack(">HHIII", log):
        if kind < 3:
            (begin, ready, shown)[kind].setdefault(frame, (raw + (153 - left) / 153) / TIMER * 1000)
    work = {f: ready[f] - begin[f] for f in ready if f}
    has = index[0]["rate"] * 4
    late = sorted(w for w in work.values() if w > has)
    mean = sum(work.values()) / len(work)
    clock = {}
    for r in index:                                 # DOS: when each frame was shown, in ms
        clock.setdefault(r["frame"] - index[0]["frame"], r["clock"] * 4)
    behind = {f: shown[f] - shown[0] - (clock[f] - clock[0]) for f in shown if f in clock}
    last = max(behind)
    return len(work), int(max(behind.values()) > 250 or abs(behind[last]) > 250), [
        f"work mean {mean:.0f} ms, most {max(work.values()):.0f} ms in frame {max(work, key=work.get)}, of {has}, {len(late)} of {len(work)} "
        f"frames had more; against DOS at most {max(behind.values()):.0f} ms behind, in frame {max(behind, key=behind.get)}, "
        f"{behind[last]:+.0f} ms at the end of {(clock[last] - clock[0]) / 1000:.1f} s; the first frame {ready[0] - begin[0]:.0f} ms"]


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
    size, plane = len(planes) // 8, []
    out = bytearray(8 * size)
    for p in range(8):
        row = bytearray(size)
        row[0::2], row[1::2] = planes[2 * p::16], planes[2 * p + 1::16]
        plane.append(row)
    for b in range(8):                              # every eighth pixel of all planes at once
        n = 0
        for p in range(8):
            n |= int.from_bytes(plane[p].translate(BIT[b][p]), "little")
        out[b::8] = n.to_bytes(size, "little")
    return bytes(out)


def faded(colours, step):
    """0x9FB94: the colours of the first half of a fade over black, 16 steps."""
    level = max(1, step * 256 // 8)
    return bytes(c - c * level // 256 for c in colours)


def expected(what):
    """(scene, frame, step, pixels, colours) of every picture.  In DOS the menu
    fades from the pilot's registration, here from the logo's last picture; the
    room fades from the hangar in both, but its doors were not the same: None.  The
    first registration fades from the title there and from nothing here."""
    for scene in ("logo", "menu") if what == "menu" else (what,):
        dos = zlib.decompress((ROOT / f"build/dos/capture/{scene}.bin").read_bytes())
        for i, r in enumerate(recorded(scene)):
            pixels, colours = dos[i * RECORD:i * RECORD + 64000], dos[i * RECORD + 64000:(i + 1) * RECORD]
            if what != "menu" and i < 8:
                pixels = None
            if DESKS.get(what) == 1 and i < 8:
                colours = None
            if scene == "menu" and i < 8:
                pixels, colours = last[0], faded(last[1], i)
            elif scene == "logo":
                last = pixels, colours
            yield scene, r["frame"] - (scene == "logo"), r["step"], pixels, colours


def taken():
    """0x8F2A4, 0x8F5A8: what each frame of each menu or room takes from the packets of LIVE.
    In the registration the game moves the pointer too: menu_check.mjs does this for it."""
    out, menu = [], 1
    while menu <= LIVE[-1][0]:
        if menu in DESK:
            out.append(dict(packets=[p[1:] for p in LIVE if p[0] == menu]))
            menu += 1
            continue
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
        c = [k for k in range(768) if colours[k] != wc[k]] if wc and colours != wc else []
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


def left(d, path, whose="DOS"):
    """The pilots' files are the ones that DOS, or the reference, has left."""
    want = {n + ".TFR": base64.b64decode(p) for n, p in json.loads(path.read_text())["after"]}
    here = {p.name.upper(): p.read_bytes() for p in (d / "C").glob("*.TFR")}
    wrong = sorted(n for n in want.keys() | here.keys() if want.get(n) != here.get(n))
    print(f"pilots' files that are not those of {whose}: " + ", ".join(wrong) if wrong
          else f"the {len(want)} pilots' files are those of {whose}")
    return not wrong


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


def pace_desk(d, scene):
    """The registration: the work for its frames; a dialog is not in them, it waits for its own pictures."""
    log, notes, before = (d / "C/PACE.LOG").read_bytes(), {}, 0
    for kind, frame, _, raw, left in struct.iter_unpack(">HHIII", log):
        at = (raw + (153 - left) / 153) / TIMER * 1000
        if frame & 0x4000:
            notes[kind, frame & 0xFFF] = at
        else:
            before = at
    dialogs = {r["frame"] for r in recorded(scene) if r["dialog"]}
    begin, ready, shown = ({f: at for (k, f), at in notes.items() if k == kind} for kind in range(3))
    work = {f: ready[f] - begin[f] for f in sorted(ready) if f > 1 and f not in dialogs}
    print(f"{scene}: " + (f"{begin[0] - before:.0f} ms from the hangar's last picture to it, its file from an emulated drive; " if before else "")
          + f"the first frame {ready[0] - begin[0]:.0f} ms, the second, which reads the pilots, {ready[1] - begin[1]:.0f} ms")
    drawn = [w for w in work.values() if w > 5]
    worst = max(work, key=work.get)
    print(f"  work for a picture: mean {sum(drawn) / len(drawn):.1f} ms in the {len(drawn)} of {len(work)} frames with something new, "
          f"most {work[worst]:.1f} ms in frame {worst}; {sum(w > 80 for w in drawn)} had more than 80 ms")
    last = max(shown)
    clock = {r["frame"]: r["clock"] for r in recorded(scene)}
    here, dos = shown[last] - shown[1], (clock[last] - clock[1]) * 4
    print(f"  from frame 1 to {last} {here / 1000:.2f} s, DOS {dos / 1000:.2f} s")
    return abs(here - dos) < 400


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("what", choices=("build", "play", "check", "live", "views", "pace", "films"))
    a.add_argument("states", nargs="*", type=int, help="films: these only")
    a.add_argument("--pace", action="store_true", help="films: the time for their frames")
    a.add_argument("--jobs", type=int, default=6, help="films: emulators at a time")
    a.add_argument("--keep", action="store_true", help="films: the pictures stay in TAP.LOG")
    a.add_argument("--scene", choices=("menu", "tech", "ships", *DESKS), default="menu")
    a.add_argument("--monitor", choices=("rgb", "vga", "tv"), default="vga")
    a.add_argument("--seconds", type=float, default=60)
    a.add_argument("--count", type=int, default=8, help="views: of each ship")
    a.add_argument("--seed", type=int, default=1, help="views: another one, other sides")
    a.add_argument("--no-dsp", action="store_true", help="the 68030 draws the ships, as where the DSP is not to be had")
    a = a.parse_args()
    if a.what == "films":
        a.seconds = 900 if a.pace else 40           # without a new picture; at the game's pace there is no sign of life
        sys.exit(not films(a))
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
        good = {"check": lambda d: check(d, expected(a.scene), "DOS")
                & (a.scene not in DESKS or left(d, ROOT / f"build/dos/capture/{a.scene}.pilots.json")),
                "pace": lambda d: pace(d) if a.scene == "menu" else (pace_desk if a.scene in DESKS else pace_room)(d, a.scene),
                "views": lambda d: ships("check", d),
                "live": lambda d: check(d, reference(d), "the reference") & left(d, d / "live.pilots.json", "the reference")
                }[a.what](d)
        sys.exit(not (done and good))


if __name__ == "__main__":
    main()
