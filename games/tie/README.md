# F030TieFighter — TIE Fighter CD for Atari Falcon030

Reverse-engineering workspace for the DOS *TIE Fighter CD* build. The hashed
selected executable and original execution decide behaviour.

## Current status — 2027-01-01

**The whole game runs on the Falcon**, in Hatari: `TIEF030.PRG`. From the logos to the way back to the desktop: registration, menu, all rooms, training, combat chamber and
battles with briefing, flight and debriefing, the pilot's panel, saving. The flight is in **640×480 or 320×200**, as the player's option says; the CD's game comes with 640×480, and so does the port.
It is the original's code, translated from the player's `Z_TIE__.EXE` to the 68030, with a layer for the Falcon below it and the flight's view drawn by the 68030 and the DSP together
([translation.md](analysis/translation.md)). **Music and sound effects** come from the game's own two drivers, translated the same way; the DSP plays the music between two pictures
([Sound](analysis/translation.md#sound)).

- **Faithful:** the translation runs beside the original: over 124 million function entries every register and every byte written agree, and so do all 16,658 blocks of its code, begun one by one from random states (99 % of the instructions). In random flights of 12 missions the finished
  program's pictures are DOS's pixel for pixel in both sizes, and its whole memory one picture later is the original's. A pilot's file after a mission has the same bytes.
- **Speed**, patched Hatari `77997245…`, 16 MHz, RGB: in a mission with eight ships in sight about 240 ms a picture in 320×200 and 335 ms in 640×480, 4 and 3 a second; without sound, as `IMUSE.INI` can say, 164 and 231 ms, 6 and 4 a second. In the heaviest mission measured 300 to 600 and 500 to 700 ms, for a while up to 2 s in 640×480. The game's clock compensates, as it did on slow PCs.
  The game's logic takes 100 to 160 ms of it. With 320×200 set in the options (Escape in the menu, Flight Res) it runs faster.
- **Needs** a Falcon with 14 MB, 12 of them free, an RGB or VGA monitor, and the player's own files.
- **Missing:** joysticks (mouse and keys work), a test on a real Falcon, somebody who compares the sound by ear. The films and the ways between rooms take 1.5 to 3.3 times as long as on the reference PC without sound, 1.8 to 4.4 times with it (until 2027-01-02 3.5 to 9.8). 239 of the program's 2,190 functions no player has run; those are compared block by block only.

```text
python translate/falcon.py play          build it from your own files and start it in Hatari
```

`build/falcon/game/hd/C` then has `TIEF030.PRG` and `TIEF030.DAT` beside `TIECD`, as they go onto a Falcon's disk; the CD's `ASTREAM` folder is looked for in the program's folder, in `CD` beside it and on all drives.
`TIEF030.DAT` is made from your copy of the game: keep it to yourself. The program writes pilots' files, as the original does.
To build it, the checkout of [F030OPL2](https://github.com/AnimaInCorpore/F030OPL2) must lie beside this repository: the synthesizer comes from there. It is under GPL-3.0, and so is a program built with it.

## The slices written by hand

Before the translation, parts of the game were written anew, each with a recording of DOS and a headless reference in JavaScript. They are a program of their own, `TIE.TOS`; the whole game uses their view of the flight.

**The opening, the registration, the main menu, all animations and the Tech Room.** The opening is
the LucasArts logo, the title with its text and the films behind it, some of them streams of whole pictures from the CD, which the DSP decodes. At the
registration a pilot signs in: chosen from the list or typed as a new name, looked up with rank and score, or deleted; a guard stops
those without a name and those captured or killed. In
the menu the mouse opens the doors, shows their names and clicks; the ways through the doors are films. Behind the fifth door is the registration again, behind the third the Tech Room:
all 66 ships of the game in 3D, turning, with their names and data, the buttons for another ship and
another view, and the door back. For all of them, recordings of the original in DOSBox Staging, the headless
JavaScript reference and the Falcon program agree on every picture and its palette, byte for byte: 105 of
the logo, 723 of the title, 15,530 of 77 films, 691 of the registration, 130 of the menu, 1,129 of the Tech Room (on the Falcon the first eight of the Tech Room's two recordings,
the fade from the hangar, by their colours only). The pilots' files are the same as well.

The program **makes and deletes pilots' files** (`NAME.TFR`) in its folder, as the original does: use a copy of the game's folder if yours has pilots to keep.

The DSP draws the ships, from the model to the display's planes, and every one of them has a picture for each of
the original's 12.5 frames a second. A picture takes 28 ms of the frame's 80 as the mean of all ships, 51 for the
TIE Fighter and 59 for a TIE Defender near the viewer (Hatari, 16 MHz, VGA). If the DSP is not to be had, the
68030 draws the same pictures alone, in 95, about 175 and 269 ms; frames then go by without one.

**The view of the flight.** Put into the memory of 1,315 recorded moments of 32 missions, the program draws 1,314 of them as DOS does, pixel for
pixel and in its 256 colours: ships, bolts, explosions, planets and stars behind the cockpit's window. A picture takes 67 ms in the median and 86 in the mean, about 15 and 12 a second
(patched Hatari `77997245…`, 16 MHz, VGA), without the game's own logic and the instruments. In 640×480 it is 86 ms in the median and 156 in the mean, and 294 of 313 pictures are the same; the others differ by one pixel
at the edge of an outline, one of them by three more. The DSP does the vertices, light, hidden surfaces and pixels.

**A second version of that view, in 16-bit colours,** is a trial beside the program (`src/target/falcon/flight/`); the game does not use it. The DSP makes ships, lines, sprites and the cockpit's
outline, every pixel where the original has it, with shades half as far apart. 266 frames of recorded flights, drawn from the game's state alone, with stars, planets and turned sprites, take 54.9 ms
in the median, 62.9 in the mean and 260 at most (patched Hatari `6754f703`, 16 MHz, RGB; other frames than above, so not to be compared). [dsp-3d.md](analysis/dsp-3d.md#the-trial-in-16-bit-colours)

Not in this program: the last two parts of the opening (the game's own logo and the credits) and the rooms behind the other doors; the whole game above has them. Ten of the
films ask for more than the machine has and end 0.4 to 3.8 s behind DOS, with every picture ([films.md](analysis/functions/films.md#pace)). Never run on a real Falcon. Records:
[film.md](analysis/functions/film.md), [title.md](analysis/functions/title.md), [films.md](analysis/functions/films.md), [register.md](analysis/functions/register.md), [menu.md](analysis/functions/menu.md),
[tech.md](analysis/functions/tech.md), [flight.md](analysis/functions/flight.md), [dsp-3d.md](analysis/dsp-3d.md).

```text
python work/falcon_film.py play          TIE.TOS in Hatari: Enter ends the opening, Space a film; type a name and Enter; Escape leaves a room and the menu
python work/dos_capture.py logo          record the original (about 15 s)
python work/dos_capture.py menu          the same for the menu (25 s)
python work/dos_capture.py register      and the registration; erase: a pilot deleted, a new one; reg2: behind door 5
python work/dos_capture.py title         and the title; films: every animation, some numbers after it: these
python work/dos_capture.py tech          and the Tech Room; ships: with every ship
python work/dos_flight.py record b8m6dm  fly a mission in the original and log what it draws (45 s)
python work/dos_flight.py check b8m6dm   draw its frames again from the log and compare
python work/dos_flight.py record b8m6dm --memory 10   the same flight with the machine's memory
node work/film_check.mjs                 the reference against the recording: the logo
node work/menu_check.mjs                 and the menu
node work/register_check.mjs             and the registration
node work/title_check.mjs                and the title; films_check.mjs: every animation
node work/tech_check.mjs                 and the Tech Room
node work/flight_check.mjs               and the flights recorded with memory (47 of them: 1 min)
python work/falcon_film.py check         the Falcon program against the recordings of logo and menu
python work/falcon_film.py check --scene register and of the registration; also erase and reg2
python work/falcon_film.py check --scene tech     and of the Tech Room; --scene ships: with every ship
python work/falcon_film.py films         the title and every animation; --pace: their times
python work/falcon_film.py views         every ship from random sides, against the reference; --no-dsp: drawn by the 68030
python work/ship_dsp.py check            the DSP program alone, in Hatari's DSP core, against the reference
python work/flight_dsp.py check          and the one for the flight (6 s)
python work/falcon_flight.py check       the flight's view on the Falcon against the recorded flights (1 min)
python work/flight16_dsp.py check        the 16-bit trial's DSP program alone, against the reference
python work/falcon_flight16.py check     and its frames on the Falcon, from the game's state: every pixel, and how long they take
python work/falcon_flight16.py show      the same frames one after the other in Hatari, with the game's colours; a key ends it
python work/falcon_film.py live          all rooms with mouse and keys, against the reference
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
([flight.md](analysis/functions/flight.md)). The Falcon draws it with the DSP
([dsp-3d.md](analysis/dsp-3d.md)). The game's CD check passes in DOSBox Staging, which has its own MSCDEX; in QEMU it
still stops the game. Next are a real Falcon, the speed of the game's logic, and joysticks.
Reassembly and naming counts are not gameplay completion.

[analysis/todo.md](analysis/todo.md) owns the work queue;
[analysis/ztie.md](analysis/ztie.md) owns executable/startup evidence;
[analysis/LFD.md](analysis/LFD.md) owns resource contracts;
[analysis/reassembly.md](analysis/reassembly.md) owns rebuild evidence.

Follow [AGENTS.md](AGENTS.md) and the shared [method](../../method/METHOD.md).
Original media, installed assets, listings and emulator outputs remain local.
