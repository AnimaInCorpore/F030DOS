# F030TieFighter — TIE Fighter CD for Atari Falcon030

Reverse-engineering workspace for the DOS *TIE Fighter CD* build. The hashed
selected executable and original execution decide behaviour.

## Current status — 2026-12-29

**The first port slice runs: the LucasArts logo**, the first thing the game
shows. A recording of the original in DOSBox Staging, the headless JavaScript
reference and the Falcon program agree on all 105 pictures and their palettes,
byte for byte, and on the pace: 1,480 ticks of 1/250 s for the film, DOS 1,479.
Emulated only so far (Hatari), without sound.
[analysis/functions/film.md](analysis/functions/film.md) has the record.

```text
python work/dos_capture.py logo          record the original (about 25 s)
python work/dos_capture.py logo --times  and how long its film frames take
node work/film_check.mjs                 the reference against the recording
python work/falcon_film.py check         the Falcon program against the recording
python work/falcon_film.py pace          its times beside those of DOS
python work/falcon_film.py play          watch it in Hatari
```

They need the player's own files in `game/SWTieCD` ([AGENTS.md](AGENTS.md), Workspace). On a Falcon,
put `build/falcon/build-vga/C/FILM.TOS` (`falcon_film.py build`) into the game's `TIECD` folder.

`Z_TIE__.EXE` is a Watcom LE image, not the withdrawn private DOS4G/OLX model,
and the full executable has byte-identical rebuild evidence. LFD containers,
palettes, images, animations and the scene films are decoded; the films' sound
operations, SHIP rendering and runtime-built PANL tables remain open. The
game's CD check passes in DOSBox Staging, which has its own MSCDEX; in QEMU it
still stops the game. Next is the rest of the opening, then the menu.
Reassembly and naming counts are not gameplay completion.

[analysis/todo.md](analysis/todo.md) owns the work queue;
[analysis/ztie.md](analysis/ztie.md) owns executable/startup evidence;
[analysis/LFD.md](analysis/LFD.md) owns resource contracts;
[analysis/reassembly.md](analysis/reassembly.md) owns rebuild evidence.

Follow [AGENTS.md](AGENTS.md) and the shared [method](../../method/METHOD.md).
Original media, installed assets, listings and emulator outputs remain local.
