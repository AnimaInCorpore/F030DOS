# F030TieFighter — TIE Fighter CD for Atari Falcon030

Reverse-engineering workspace for the DOS *TIE Fighter CD* build. The hashed
selected executable and original execution decide behaviour.

## Current status — 2026-12-30

**The LucasArts logo, the main menu and the Tech Room run on the Falcon**, in one program. In
the menu the mouse opens the doors, shows their names and clicks. Behind the third door is the Tech Room:
all 66 ships of the game in 3D, turning, with their names and data, the buttons for another ship and
another view, and the door back. For all three, recordings of the original in DOSBox Staging, the headless
JavaScript reference and the Falcon program agree on every picture and its palette, byte for byte: 105 of
the logo, 130 of the menu, 1,129 of the room (on the Falcon the first eight of the room's two recordings,
the fade from the hangar, by their colours only).

The DSP draws the ships, from the model to the display's planes, and every one of them has a picture for each of
the original's 12.5 frames a second. A picture takes 28 ms of the frame's 80 as the mean of all ships, 51 for the
TIE Fighter and 59 for a TIE Defender near the viewer (Hatari, 16 MHz, VGA). If the DSP is not to be had, the
68030 draws the same pictures alone, in 95, about 175 and 269 ms; frames then go by without one.

Not there yet: the title and the registration between logo and menu, everything behind the other doors (a click
starts the menu again), sound. Never run on a real Falcon. Records:
[film.md](analysis/functions/film.md), [menu.md](analysis/functions/menu.md),
[tech.md](analysis/functions/tech.md).
The view in flight has its reference in JavaScript, and since 2026-12-31 the DSP draws whole scenes of it in 16-bit
colours: ships, lines, sprites and the cockpit's outline, every pixel where the original has it, with shades half as far apart. 266 frames of recorded
flights, drawn from the game's state alone, with stars, planets and turned sprites, take 54.9 ms in the median, 62.9 in the mean and 260 at most (Hatari, 16 MHz, RGB). That is a trial
with recorded states, not yet a flight: the game itself, the instruments and the target's display are missing. [flight.md](analysis/functions/flight.md), [dsp-3d.md](analysis/dsp-3d.md).

```text
python work/falcon_film.py play          logo, menu and Tech Room in Hatari; a key ends the logo, Escape the room and the menu
python work/dos_capture.py logo          record the original (about 15 s)
python work/dos_capture.py menu          the same for the menu (25 s)
python work/dos_capture.py tech          and the Tech Room; ships: with every ship
python work/dos_flight.py record b8m6dm  fly a mission in the original and log what it draws (45 s)
python work/dos_flight.py check b8m6dm   draw its frames again from the log and compare
python work/dos_flight.py record b8m6dm --memory 10   the same flight with the machine's memory
node work/film_check.mjs                 the reference against the recording: the logo
node work/menu_check.mjs                 and the menu
node work/tech_check.mjs                 and the Tech Room
node work/flight_check.mjs               and the flights recorded with memory (47 of them: 1 min)
python work/falcon_film.py check         the Falcon program against the recordings of logo and menu
python work/falcon_film.py check --scene tech     and of the Tech Room; --scene ships: with every ship
python work/falcon_film.py views         every ship from random sides, against the reference; --no-dsp: drawn by the 68030
python work/ship_dsp.py check            the DSP program alone, in Hatari's DSP core, against the reference
python work/flight_dsp.py check          the flight's DSP program alone, against the reference
python work/falcon_flight.py check       recorded frames of the flight on the Falcon, from the game's state: every pixel, and how long they take
python work/falcon_flight.py show        the same frames one after the other in Hatari, with the game's colours; a key ends it
python work/falcon_film.py live          menu and room with a mouse, against the reference
python work/falcon_film.py pace          its times beside those of DOS; also with --scene
```

They need the player's own files in `game/SWTieCD` ([AGENTS.md](AGENTS.md), Workspace). On a Falcon,
put `build/falcon/build-vga/C/TIE.TOS` (`falcon_film.py build`) into the game's `TIECD` folder, beside
`Z_TIE__.EXE` and `RESOURCE`: the program holds nothing of the game and reads it all from there.

`Z_TIE__.EXE` is a Watcom LE image, not the withdrawn private DOS4G/OLX model,
and the full executable has byte-identical rebuild evidence. LFD containers,
palettes, images, animations, fonts, scene films and the 3D ships are decoded; the films' sound
operations and runtime-built PANL tables remain open. The flight's renderer is read
([renderer.md](analysis/renderer.md)), and its reference in JavaScript takes the same steps and leaves the same pixels as DOS in 1,315 recorded frames
([flight.md](analysis/functions/flight.md)). There is a plan for the DSP
with the figures of 20 flights ([dsp-3d.md](analysis/dsp-3d.md)); the Tech Room's ships were its first part and show what
the 68030 does with and without it, whole frames of the flight are the second. The game's CD check passes in DOSBox Staging, which has its own MSCDEX; in QEMU it
still stops the game. Next are the game's own steps in a flight, faster crowded frames, and the rooms behind the other doors.
Reassembly and naming counts are not gameplay completion.

[analysis/todo.md](analysis/todo.md) owns the work queue;
[analysis/ztie.md](analysis/ztie.md) owns executable/startup evidence;
[analysis/LFD.md](analysis/LFD.md) owns resource contracts;
[analysis/reassembly.md](analysis/reassembly.md) owns rebuild evidence.

Follow [AGENTS.md](AGENTS.md) and the shared [method](../../method/METHOD.md).
Original media, installed assets, listings and emulator outputs remain local.
