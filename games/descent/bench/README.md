# Level 1 fly-through benchmark

How fast can a stock Falcon030 draw Descent's level 1 at 256x240? Results are in
[../FEASIBILITY.md](../FEASIBILITY.md).

```sh
make all     # build/disk: program, DSP program, level data
make check   # all 300 pictures without holes, some compared with a reference,
             # with the spans coming by either route, drawn in pairs, and drawn
             # from shaded textures
make run     # time every variant
make fight   # time the level as it is played, with moving light (needs ../logic)
make show    # watch that in a window, the ship at half its speed (SLOW=1: at its own)
```

Both start several Hataris at a time (`run.py --jobs`), each in a folder under
`build/runs`; the emulated times do not depend on it. In the tables, "pairs" means
that where the DSP finds every texel at least two pixels wide, one look-up writes
two pixels.

256x200 is the 3D view above a 40-row status bar: the middle of the 256x240 picture
at the same scale, so less is seen above and below. The rows of the bar stay untouched
(`make check` tests that).

"Shaded textures" is the fastest way to draw (flag 32 of a run, light every 16
pixels, by DMA only). Each texture the way shows is stored once for each of the 34
light levels it is seen in, 8 KB each, made when it is first needed. The time for
that is the column "copying or shading". "Ahead" (flag 128) makes those of the nearest
cells before they are needed, at most three a picture, and as many as fit before the
flight starts ("shaded before the start", ms); see "Shading ahead" in `bench.s`. "All
there" (flag 64) flies the way twice and times the second flight, when none has to be
made. "First picture" and "slowest later" are single pictures' times in ms. The DSP sends a chain of
commands made for the 68030: see "transport 5" in the header of `dsp.asm`, and
"Drawing from textures that are stored already shaded" in `bench.s`. "Nothing drawn"
with shaded textures is the DSP's part alone.

`make check` compares these pictures with the host port's. They are not the same to
the bit, because the older loops have two small faults that these do not (the comment
in `run.py` names them); it fails if more than 0.5 % of a size's pixels are clearly
different, or if shading ahead or the second flight changes a single pixel.

A full check or timing takes some minutes. `run.py --sizes 0`, `1` and `2` (256x240,
128x120, 256x200) do one size each, in folders of their own, and can run side by side
(with fewer `--jobs` each).

`make fight` lets the pilot of `../logic` play level 1. `../tools/light.py` turns that into
four flights of 300 pictures under `build/fight`, each with the level's own light
(`1_still`), with the headlight (`1_head`) and with all light (`1_all`), and `fight.py`
times them and adds the game's own steps. Each is a folder like `build/disk` with one
file more, `LIGHT.BIN`: which faces change their light in which picture (format in
`light.py`). The program sends these to the DSP ahead of each picture, if the file is there.
`run.py --disk ../build/fight/2_all`, with or without `--check`, runs the ordinary tables and
checks on one of them.

`make show` flies all 1,200 steps at once, four times over. `STEPS.BIN` tells the program how
long the game's own step and its light took before each picture, and it waits that long.
The way is the recorded one: nothing can be steered, and robots and shots are not drawn,
only their light. The pilot turns by 12 degrees a picture on average and by up to 37, too
fast to look at, so the ship flies at half its speed: `light.py --slow 2` puts a picture
between every two steps, with its own place, view and light. The pictures a second stay
the same. `make show SLOW=1` flies as fast as the game, `SLOW=4` at a quarter.

Beside `RESULT.BIN` each timed run leaves a `Tnn.BIN`, longs: ticks for shading before the
start, then for every picture when it was finished, then for every picture how many
textures had been shaded by its end.

The drawing loops are laid out for the 68030's 256-byte instruction cache: see the
comment above `PIXEL_GOURAUD` in `bench.s`. An assertion stops the build if a loop
outgrows it.

## On a real Falcon

```sh
make falcon     # build/falcon/DESCBNCH: the folder to copy over (README.TXT inside)
make rehearse   # that folder's own run here; keeps what a good run brings back
python3 run.py --read FOLDER    # a Falcon's folder: figures, and its pictures against those
```

The folder runs the timings over the host port first, then checks the DMA's
words against the same words over the host port, picture by picture, and only
if they all arrive times the DMA. If the check fails, it saves both streams of
that picture (`FAILDMA.RAW`, `FAILREF.RAW`). Results are written before and
after every run. A watchdog on the 200 Hz timer and catches on the bus error
and its neighbours end the program in order. Needs 14 MB and a colour or VGA
monitor. Neither 256x200 nor the shaded textures are among its runs yet.

Files go onto a BlueSCSI image with `F030Arcade`'s `scripts/hda_copy.py`, and
come back with its `--get`:

```sh
python3 ../../../../F030Arcade/scripts/hda_copy.py /Volumes/BlueSCSI/HD30_512.img ../build/falcon/DESCBNCH
python3 ../../../../F030Arcade/scripts/hda_copy.py /Volumes/BlueSCSI/HD30_512.img --get DESCBNCH --out ../build/falcon/real
```

The spans reach the 68030 one of two ways, chosen per run: over the DSP's host
port, which the 68030 copies to RAM, or from the DSP's SSI through the sound
crossbar straight into RAM by the DMA record channel. The second takes the
sound hardware for the run.

Needs vasm, vlink, Motorola's ASM56000 under DOSBox, the patched Hatari and
TOS 4.02. They are taken from `F030Arcade`'s `third_party`, next to F030DOS, on
macOS and in an MSYS2 UCRT64 shell on Windows; override `ARCADE`, or `VASM`,
`VLINK`, `ASM56K`, `DOSBOX`, `HATARI`, `TOS`.
The claim and release of the sound DMA are
[F030TREX](https://github.com/AnimaInCorpore/F030TREX)'s `TREX/m68030/ssi_dma.s`,
assembled from a checkout next to F030DOS, too (`TREX`).

| File | What it is |
|---|---|
| `bench.s` | 68030: loading, video, the span loops, both transports, timing, the DMA check, results |
| `dsp.asm` | DSP56001: portal walk, transform, clipping, spans; all stream formats are in its header |
| `fight.py` | times the played flights, adds the game's logic and light; shows one |
| `run.py` | writes `CONFIG.BIN`, runs Hatari, reads `RESULT.BIN`; packs and reads back the Falcon folder |
| `FALCON.TXT` | the Falcon folder's `README.TXT` |
| `../tools/convert.py` | disc data and camera path to the program's files; formats in its header |
| `../tools/light.py` | a played game to flights with moving light |
| `../tools/refrender.py` | the same renderer in floating point, to check against |

Everything under `../build` comes from the game's data, including pictures and
video: keep it out of anything published.
