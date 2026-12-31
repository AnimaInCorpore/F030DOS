# Flight demo: level 1 drawn by code that the DSP writes

Fly through level 1 from the start to the reactor on a stock Falcon030, 256x200 above
four status lines. It tries [F030TREX](https://github.com/AnimaInCorpore/F030TREX)'s newest
renderer (its torus demo, `OPTIMIZATION.md` 3.22 and 3.23) on a real level: the DSP56001
holds the cells and their textures and sends, for each picture, the 68030 instructions that
draw it. What that gains and what it leaves out is in
[../FEASIBILITY.md](../FEASIBILITY.md#code-for-the-68030-written-by-the-dsp).

```sh
make all     # build/flight/disk: FLIGHT.TOS and, from your disc, FLIGHT.DAT
make show    # fly in a Hatari window
make check   # 700 places against a reference, then 960 pictures of somebody
             # playing with the keys
make time    # the benchmark's 300 pictures, timed
```

It needs the disc image (see [../README.md](../README.md)), F030Arcade and F030TREX next to
F030DOS, and DOSBox for the assembler. The first build looks around from everywhere the ship
can get to, which takes about half a minute. `FLIGHT.TOS` has nothing of the game in it;
`FLIGHT.DAT` is made of it and must not be published. On a Falcon both files go into one
folder; 4 MB and a colour monitor will do. No Falcon has run it yet.

| Key | |
|---|---|
| none | the ship flies to the reactor by itself, again and again |
| arrows | turn, as with a stick: down pulls the nose up |
| A, Z (Y on a German keyboard) | forward, back |
| Q, E | roll |
| Return | back to the automatic flight, at its nearest place |
| Space, Esc | stop, leave |

The ship slides along walls and stays 2.5 units off them. It may enter 61 of the level's 285
cells: the way to the reactor and what lies beside it as far as the DSP's memory reaches.
Where it may not go on, it stops as at a wall although the picture shows more. The two doors
on the way are open. There are no robots, shots, sound, cockpit or moving light.

## Other levels

`make show LEVEL=level11` flies in another level of the disc, built into a folder of its own
(`build/flight_level11`); `check` and `time` take it, too, and `ZOOM=1` makes the window
smaller. The DSP's memory decides how much of a level there is: of level 11, a canyon with a river
of lava, the first 19 of the 83 cells to the reactor, 31 cells to enter and 18 seconds of automatic
flight; of level 7, dark red caves, 28 of 61, 61 cells and 31 seconds.

| 2026-12-31, Hatari (F030Arcade `6754f703`), RGB | ms a picture | with 66 ms of waiting for a game's logic |
|---|---:|---:|
| level 7 | 132.4 | 135.5 |
| level 11 | 111.9 | 116.9 |

`make check` passes with level 7. With level 11 it stops over one pixel in 1,660 pictures: a seam
where an opening meets the wall beside it, rounded differently from the reference.

Only levels 1, 7 and 11 have been built and checked. By a rough count the whole way fits in levels 22,
26 and 27 as well; 22 is almost black without flares, and the grilles of 26 and 27 are white where
one should see through. Levels 2, 5, 10, 16, 17, 23 and the three secret ones do not convert: they
repeat a texture more often than a record can say.

## How it works

- **`data.py`** finds the cells and faces that can be seen from anywhere the ship can be (83
  cells, 289 faces, 32 textures; two that are the same picture count once), gives each texture
  14 colours, and lays out the DSP's memory and the 68030's tables. The formats are at its top.
- **`dsp.asm`** walks through the cells, clips and projects as `../bench/dsp.asm` does, then
  writes code: `move.w Rn,(a6)+` for a pixel, `move.l` for two equal ones, `lea` to the next
  row, `movem.l` for the colours of another texture or light level. Perspective is exact every
  16 pixels, and such a piece has the light of its middle, if that changes by no more than one of
  the 34 levels. Up to two levels each half has its own; beyond that each pair of pixels, and
  `move.w d16(sp),(a6)+` takes the colours straight from the palettes, with none to load.
- **`flight.s`** has the DSP work one picture ahead, checks that every unit has arrived, empties
  the caches and jumps into the code. The stack lies in the middle of the palettes
  meanwhile, so the DSP names one with 16 bits. The rest is steering and collision, 50 steps a
  second.
- **Openings:** the eye keeps .2 units and the opening's own bend away from it. Eight of 162 have
  corners more than .1 unit out of their plane, and seen from between those a whole picture stayed
  empty.

## Checks

`make check` fails if a unit is lost, a pixel is left out that the reference has, the ship leaves
its cell or comes closer than 1.7 units to a wall. On 2026-12-31 nothing of that happened in 1,660
pictures. In 70 of the 700 places every pixel was compared with `../tools/refrender.py`'s way of
drawing, using the same 14 colours: 85 % are the same, .06 % are explained neither by the texel
or light level nor by the pixel next to it, .4 % in the worst picture. With one light for every 16
pixels, as at first, these were 78, 1.4 and 6 %, and steeply lit walls had stripes.
