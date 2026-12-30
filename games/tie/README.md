# F030TieFighter — TIE Fighter CD for Atari Falcon030

Reverse-engineering workspace for the DOS *TIE Fighter CD* build. The hashed
selected executable and original execution decide behaviour.

## Current status — 2026-12-30

**The LucasArts logo and the main menu run on the Falcon**, one after the other in one program. In
the menu the mouse opens the doors, shows their names and clicks. For both, a recording of the original in
DOSBox Staging, the headless JavaScript reference and the Falcon program agree on every picture
and its palette, byte for byte: 105 of the logo, 130 of the menu. A menu frame in which something
changes takes 22 of the 80 ms there are, 56 at most (Hatari, 16 MHz, VGA).

Not there yet: the title and the registration between the two, everything behind the doors (a click
starts the menu again), sound. Never run on a real Falcon. Records:
[film.md](analysis/functions/film.md), [menu.md](analysis/functions/menu.md). The view in flight has its reference in
JavaScript, not yet a Falcon version: [flight.md](analysis/functions/flight.md).

```text
python work/falcon_film.py play          logo and menu in Hatari; a key ends the logo, Escape the menu
python work/dos_capture.py logo          record the original (about 15 s)
python work/dos_capture.py menu          the same for the menu (25 s)
python work/dos_flight.py record b8m6dm  fly a mission in the original and log what it draws (45 s)
python work/dos_flight.py check b8m6dm   draw its frames again from the log and compare
python work/dos_flight.py record b8m6dm --memory 10   the same flight with the machine's memory
node work/film_check.mjs                 the reference against the recording: the logo
node work/menu_check.mjs                 and the menu
node work/flight_check.mjs               and the flights recorded with memory (47 of them: 1 min)
python work/falcon_film.py check         the Falcon program against both recordings
python work/falcon_film.py live          the menu with a mouse, against the reference
python work/falcon_film.py pace          its times beside those of DOS
```

They need the player's own files in `game/SWTieCD` ([AGENTS.md](AGENTS.md), Workspace). On a Falcon,
put `build/falcon/build-vga/C/TIE.TOS` (`falcon_film.py build`) into the game's `TIECD` folder.

`Z_TIE__.EXE` is a Watcom LE image, not the withdrawn private DOS4G/OLX model,
and the full executable has byte-identical rebuild evidence. LFD containers,
palettes, images, animations, fonts, scene films and the 3D ships are decoded; the films' sound
operations and runtime-built PANL tables remain open. The flight's renderer is read
([renderer.md](analysis/renderer.md)), and its reference in JavaScript takes the same steps and leaves the same pixels as DOS in 1,315 recorded frames
([flight.md](analysis/functions/flight.md)). There is a plan for the DSP
with the figures of 20 flights ([dsp-3d.md](analysis/dsp-3d.md)); no 3D code runs on the Falcon yet. The
game's CD check passes in DOSBox Staging, which has its own MSCDEX; in QEMU it
still stops the game. Next are the flight on the Falcon and the rooms behind the doors.
Reassembly and naming counts are not gameplay completion.

[analysis/todo.md](analysis/todo.md) owns the work queue;
[analysis/ztie.md](analysis/ztie.md) owns executable/startup evidence;
[analysis/LFD.md](analysis/LFD.md) owns resource contracts;
[analysis/reassembly.md](analysis/reassembly.md) owns rebuild evidence.

Follow [AGENTS.md](AGENTS.md) and the shared [method](../../method/METHOD.md).
Original media, installed assets, listings and emulator outputs remain local.
