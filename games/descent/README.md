# Descent (1995) for the Atari Falcon030

**A feasibility study, not a playable port yet.** It answers one question by measurement: can a
stock Falcon030 (16 MHz, 14 MB) run Descent at the 5 pictures a second the original needs?

## Current status — 2026-12-31

Almost. At 256x200 the played level 1, with game logic and moving light, comes to 206 ms a
picture, 4.85 pictures a second. Robots, weapons, cockpit and sound are not drawn or played, and
later levels are slower.

A prototype in which the DSP draws the pixels itself, with light on every pixel, takes 124 to 129 ms
for the same flights and leaves the 68030 free for the logic. By calculation that makes 7.8
pictures a second. Level 1 can be flown through with it in Hatari, without robots, shots, sound or
the original's logic. It depends on DMA straight into the screen, which no real Falcon has run yet,
and it is not in `bench/`.

[FEASIBILITY.md](FEASIBILITY.md) has the verdict, every figure and its limits. All of it is
measured in F030Arcade's patched, cycle-exact Hatari; nothing has run on a real Falcon.

There is something to fly in now: [flight](flight/README.md) goes from level 1's start to the
reactor, by itself or steered, at 6 to 8 pictures a second. The DSP writes the 68030 code that
draws each picture, which leaves the 68030 half of its time: with a stand-in for the game's logic
and light, 6.8 pictures a second instead of 5.1 on the same way. It has part of the level, 14 colours
a texture, and no robots.

| Directory | What it is |
|---|---|
| [bench](bench/README.md) | level 1 drawn by the DSP56001 (portal walk, transform, clipping, spans) and the 68030 (texels, from textures stored already shaded), with checks and timings |
| [flight](flight/README.md) | a small demo to fly in: the same level drawn by 68030 code that the DSP writes, with steering and collision |
| [logic](logic/README.md) | the original's game logic, compiled for the Falcon, played by a simple pilot and compared with the PC after every step, with a faster wall check and faster rays |
| [tools](tools) | the disc's data to the benchmark's files, the played level with its light, a reference renderer, statistics |

Missing: objects, cockpit, sound, animated and see-through textures, moving doors, and a DSP
format for levels larger than level 1. Logic and renderer have been timed apart and added up; they
have not run in one program.

## What it needs

- Your own copy of the game: the *Descent Anniversary Edition* disc image as
  `assets/DescentAnniversaryEdition.iso`. `DESCENT.HOG` and `DESCENT.PIG` are read from it.
- For `logic/`, Parallax's released source as `assets/descent-src`: see
  [logic/README.md](logic/README.md).
- [F030Arcade](https://github.com/AnimaInCorpore/F030Arcade) and
  [F030TREX](https://github.com/AnimaInCorpore/F030TREX) next to F030DOS, DOSBox for Motorola's
  assembler, and for `logic/` GCC for the PC and `m68k-atari-mintelf-gcc`. On Windows, everything
  runs from an MSYS2 UCRT64 shell.

`assets/` and `build/` are ignored. Everything in `build/` is made from the game's data, pictures
included, and must not be published.

## Build and run

```sh
make -C bench all     # program, DSP program and level data in build/disk
make -C bench check   # every picture without holes, some against the reference renderer
make -C bench run     # the timing table
make -C logic run     # five levels on the PC and the Falcon, compared and timed
make -C bench fight   # the level as it is played, with moving light, timed
make -C bench show    # watch that flight in a Hatari window, at half the ship's speed
make -C flight show   # fly yourself; needs only the disc image
```

From F030DOS's root, `make descent` builds benchmark and logic and `make run-descent` shows the
played flight; `make descent-flight` and `make run-descent-flight` are for the demo.

## Where it differs from the other ports

The other ports recover their game from the DOS executable. Descent's source was released, so the
logic here is the original's own code. That source is supporting evidence, as
[the method](../../method/METHOD.md) has it: `logic/` shows that the Falcon and the PC play the
same game to the bit, both from the released source. Neither has been compared with the shipped
`DESCENT.EXE`; which version the source matches is open.

## Source and licence

The released source is not in this repository. Parallax's licence allows using it and creating
derivative works for non-commercial, revenue-free purposes only; copyright 1993-1998 Parallax
Software Corporation. That applies to what is derived from it here:

- `logic/rays.c` follows `find_vector_intersection` and `fvi_sub` (`FVI.C`), some 45 lines of it
  word for word;
- `logic/main.c` calls what `GameLoop` and the level start call (`GAME.C`, `GAMESEQ.C`), in their
  order;
- `logic/maths.c` rewrites `FIX.ASM` and `VECMAT.ASM`, `logic/walls.c` replaces two functions of
  `GAMESEG.C`, and `logic/glue.c` declares globals of files that are left out;
- `logic/prepare.py` quotes the lines it changes.

`bench/` and `tools/` are written from the data formats and the original's algorithms. For the
rest, F030DOS's own terms apply (see its [README](../../README.md)).

Until 2026-12-30 Descent had a repository of its own; it was brought in at that one's commit
`c87667d`.
