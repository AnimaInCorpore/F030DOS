# Descent's own game logic, timed

How long does the original's game logic take on a stock Falcon030: physics,
collisions, robots, weapons, doors, everything of a step but the picture and the
sound? Results are in [../FEASIBILITY.md](../FEASIBILITY.md).

```sh
make        # build/logic: the program for the PC and for the Falcon
make run    # play the runs of the notes on both, compare, time the Falcon
```

`make run` takes about two minutes: it starts several Hataris at a time
(`run.py --jobs`), which does not change the emulated times.

It compiles Parallax's released C code, 26 files of it, which is not in this
repository. Get it first (non-commercial licence, see its `README.TXT`):

```sh
git clone --depth 1 https://github.com/videogamepreservation/descent ../assets/descent-src
```

It also needs `DESCENT.HOG` and `DESCENT.PIG` in `../build/game` (`make -C
../bench data`), GCC for the PC and for the Falcon (`m68k-atari-mintelf-gcc`),
and the patched Hatari and TOS 4.02 as for the benchmark. Override `CROSS`,
`HATARI`, `TOS`, `SOURCE`.

## What runs

- **The code** is the original's, with the switches it was sold with, and only the
  changes `prepare.py` lists: what a big-endian machine and GCC need, and the two
  replacements below. The x86 assembly is rewritten in `maths.c`, with the original's
  results, rounding included; multiplications and divisions are single 68030
  instructions, inline.
- **The wall check** (on which side of its cell's walls is a point?) is `walls.c`
  instead of the original's `get_seg_masks` and `get_side_dists`: the same answers from
  a table made once a level.
- **The rays** (what does something moving from here to there hit first?) are `rays.c`
  instead of `find_vector_intersection`, and so is `trace_segs`, the search for the cell
  a point is in: again the same answers from less work.
- The PC plays with the originals, the Falcon with the replacements, so that the
  comparison below covers them. `run.py --original` times the originals on the Falcon,
  `--old-rays` only the original rays.
- **A level** starts as in the game. A simple pilot then flies to the nearest robot,
  fights it, goes on to the next, destroys the reactor and heads for the exit. It
  cannot die and has every key and endless energy.
- **A step** is the original's `GameLoop` without drawing, sound and reading the
  controls. Its length is fixed: 1/5 s, the longest the original allows (below 5
  pictures a second it runs in slow motion).
- **The PC plays first** and writes down what the pilot did; the Falcon repeats it, so
  the pilot costs nothing there. After every step both note a checksum over every
  object (place, attitude, speed, shields, life) and wall and over the random
  numbers. `run.py` compares them all and shows the first object that differs.
- **Time** is Timer C's, 26 us a tick, in the benchmark's 256x240 mode, so that the
  Videl takes its share of the memory. The parts of a step are timed in a run of
  their own, because looking at the clock costs 1 to 2 %.

## Checking the replacements

`LOGIC.CFG` holds `level difficulty steps steps_a_second profile dump_at walls rays
verbose light`. With a 2 for `walls` and `rays` the program asks the original and the
replacement every question and counts different answers. For a level on the PC, in a
folder of `build/logic` that holds the game's two files:

```sh
echo "9 1 2000 5 0 -1 2 2 0" > LOGIC.CFG && ../pc/logic.exe | grep different
```

## Moving light

`light` in `LOGIC.CFG` is for the benchmark (`make -C ../bench fight`). 1 writes the
player's cell, place and attitude after every step to `CAMERA.TXT`. 2 reads from
`VIEW.BIN` which cells each picture shows, calls the original's `set_dynamic_light` for
them after every step and, on the PC, writes the light of every corner to `LIGHTS.BIN`.
`run.py --light FOLDER` times that call on the Falcon, for the game that
`../tools/light.py` left in FOLDER.

## Where the time goes

```sh
python3 run.py --hatari HATARI --tos TOS --profile m68k-atari-mintelf-nm 1 7
```

lists the functions by their share, from the program counter at every 200 Hz
interrupt in Hatari's trace. Other levels, difficulties, steps and lengths:
`LEVEL:DIFFICULTY:STEPS_A_SECOND:PICTURES`, for example `9:3:5:200`. Another compiler
setting: `make OPT=-O2 OUT=O2`, then `run.py --build O2`.

| File | What it is |
|---|---|
| `prepare.py` | copies the original's files to `build/logic/src`, with the changes |
| `maths.h`, `maths.c` | the original's assembly, for the 68030 and the PC |
| `walls.c`, `walls.h` | the fast wall check: how it works and why it cannot differ |
| `rays.c` | the fast rays and the search for a cell |
| `glue.c` | reads the game's files into big-endian structures; globals of files left out |
| `stubs.c` | drawing, sound, network: nothing; what should never be called is counted |
| `main.c` | level start, pilot, the timed step, checksums, results |
| `falcon.S` | video mode and caches |
| `misread.py` | stops the build where GCC 15 gets an address wrong |
| `run.py` | runs both, compares, prints the table |
