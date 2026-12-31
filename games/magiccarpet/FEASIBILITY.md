# Magic Carpet's landscape and what stands on it, on the Falcon: a test (2026-12-31)

## Verdict

**It works, at 11 to 14 pictures a second at 256x200,** with original level data, texture, smooth light,
and the original's trees, people, creatures and balls with their shadows. **Over a dense wood it falls to 9, for moments below 4.** The DSP
finds the ground's pixels, the 68030 draws them and the figures.

- Where few things are in view, the DSP limits the speed and figures cost next to nothing: the 68030 had time left.
- Over a wood the 68030 has no time left, and each thing counts.
- 30 ms of game a picture make it 7.3 to 10.9 pictures a second.

Still missing: things that move, spells, the sky picture, reflections, the panel and the game itself. How fast the whole game would be is
therefore open.

## Measured

Flights of 300 pictures over four levels, with a sky of one colour. Cycle-exact Hatari 2.6.1-devel
(F030Arcade's build, git `6754f703`), stock 16 MHz Falcon, 4 MB, RGB. **Nothing has run on a
physical Falcon;** Descent's study allows for up to 1.2 times slower there.

| Level | Pictures a second | Without the things | A picture | Slowest | 68030 draws | Sky | 68030 waits | DSP without sending | With 30 ms of game |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 12.7 | 12.7 | 79 ms | 131 ms | 43 ms | 14 ms | 18 ms | 70 ms | 92 ms |
| 2 | 13.8 | 14.6 | 73 ms | 119 ms | 46 ms | 16 ms | 8 ms | 61 ms | 95 ms |
| 5 | 8.8 | 13.8 | 114 ms | 274 ms | 89 ms | 14 ms | 6 ms | 67 ms | 137 ms |
| 9 | 12.5 | 12.5 | 80 ms | 155 ms | 47 ms | 16 ms | 14 ms | 69 ms | 97 ms |

The flights are my own, 384 units above the ground; the slowest pictures are those close to a
slope that fills the view.

The same from 145 places a level that **the original was seen from** in a recorded flight with all its controls, looking up and
down too:

| Level | Pictures a second | Without the things | A picture | Slowest | 68030 waits |
|---|---:|---:|---:|---:|---:|
| 1 | 13.0 | 13.9 | 77 ms | 181 ms | 18 ms |
| 2 | 14.3 | 14.4 | 70 ms | 174 ms | 22 ms |
| 5 | 13.3 | 14.2 | 75 ms | 159 ms | 19 ms |
| 9 | 11.4 | 11.4 | 88 ms | 147 ms | 16 ms |

A tick of the original's flight takes the 68030 0.3 ms ([analysis/functions/flight.md](analysis/functions/flight.md)).

### What the things cost

My flight over level 5 goes through its woods: 42 things and shadows a picture in the mean, 125 in the worst one counted; 480 rows
and 6,600 pixels in the mean. In 12 pictures around the worst one the 68030 needs 199 ms a picture for them:

| Part | ms |
|---|---:|
| Pixels: about 50 clocks for one that is drawn, 35 for a clear one | 101 |
| Rows, 1,700 a picture | 51 |
| Place and size of 125 things and shadows | 29 |
| Rows at the upper and lower edge | 9 |
| The rest | 10 |

The first version took 247 ms. It worked out and drew a row in one loop, which did not fit into the 68030's
instruction cache: 1,000 clocks a row before its first pixel. Two loops, first all rows, then all pixels, brought that to 340.

### Two ways to send a picture

The first version (commit `70ba59b`) had the DSP write the 68030's instructions, as the Descent
flight demo does. Now it sends pairs of colour numbers to loops that stay in the 68030's
instruction cache, as F030TREX's torus demo does with `TORUS_STREAM=pairs`.

Both were measured on the same flights, earlier ones than above, which leaned the wrong way in turns:

| Level | Instructions | Pairs | Units a picture |
|---|---:|---:|---:|
| 1 | 101.6 ms | 82.2 ms | 34,095 -> 27,241 |
| 5 | 77.1 ms | 68.5 ms | 23,543 -> 18,771 |
| 9 | 98.7 ms | 78.3 ms | 33,849 -> 26,720 |

Part of the gain comes from two other changes made with it: the transmit ring is looked at once in
eight short rows instead of in each, and a table replaces most divisions.

- A change of light costs two units instead of four and the loading of 14 registers. Rows are
  short here, so that counts.
- The pairs of a palette at one light take 1 KB. With a palette for each tile that would be 8 MB. **32
  palettes of 16 colours that the tiles share** take 2 MB, and are nearer to the original than 14
  colours for each tile: 1.4, 1.1 and 1.3 of 255 off in the mean instead of 1.5, 1.3 and 1.6.

**Pictures:** `make check` draws all 445 of a level, 145 of them from the original's places, and searches each for pixels that nothing drew, ground or sky. On
levels 1, 2, 5 and 9 there is none, and no unit is lost. It compares 75 of them pixel by pixel with a model in Python: 17 to 28 %
differ, nearly all by the texel or light row next to it, as the light is taken in pieces. 0.2 to 0.3 % differ by
more. Of the things' 230,000 pixels 296 are not exactly the model's, nearly all beside the edge of a hill in front
([analysis/functions/sprites.md](analysis/functions/sprites.md)). The model itself is held against the original's screens ([analysis/landscape.md](analysis/landscape.md)).

## Why it suits this game

- **No perspective in a triangle.** The original draws texture and light linearly on the screen,
  so the DSP needs one set-up a triangle and no division in a row.
- **Little is drawn twice:** 22,000 to 29,000 pixels a picture, 1.0 to 1.2 times what is seen.
- **Tiles are small and alike.** 16 colours out of a shared palette are 3.6 of 255 off in the worst tile,
  and a tile takes 192 DSP words.

What works against it: rows are only 8 to 11 pixels long on average, so what a row costs weighs as
much as its pixels. The colours stay while the light is within one of the 64 rows of them; no steps
are visible in the pictures.

## Where the DSP's time goes

Fitted to 441 pictures of levels 1, 5 and 9 without sending (error 1.8 ms); level 1, first 150 pictures:

| Part | ms |
|---|---:|
| Receiving and going through 840 corners, 780 cells | 15 |
| Triangles tried and set up (about 500 and 370) | 17 |
| Rows (about 2,400) | 9 |
| Finding the pixels and writing the stream (about 22,000 units) | 25 |

Sending adds 6 to 11 ms: the interrupts, and waiting for the link where the stream comes thick.

**Ideas, not tried:**

- The 68030 could turn and project the corners in the time it still waits.
- The sky is filled down to where no ground can hide it any more, 166 to 198 rows in the mean. Hills hide most of that: 20 to 70
  would do. The DSP could tell the row; that saves the 68030 time, the DSP none.

## Open

- **Woods.** Ideas, not tried: pictures of far trees made smaller beforehand; leaving out what a hill in front hides.
- **Memory.** The program takes 3,720 KB of the 4,096. The films inside the pictures (people walking, water) would take 0.8 to 1 MB more if
  all steps were kept, so figures stand still so far.
- **DSP memory.** 134 tiles fit; level 1 needs 126, levels 2, 5 and 9 need 101, 81 and 74. The whole
  sheet has 152. The other levels and what the game changes while it runs (castles, craters)
  are not counted.
- **Sky picture, reflections.** They are options of the original, off in my runs.
- **Game logic.** Things do not move yet. The player's flight takes 0.3 ms a tick; the time of all the rest on a 68030 is unknown.

## Run it

From `bench/`, with F030Arcade and F030TREX next to F030DOS, DOSBox Staging 0.83 or later and the
1994 CD's image in `assets/`:

```bash
make show LEVEL=2 ZOOM=1
```

One starts where the level does, and the carpet flies as the original's:

| Control | Does |
|---|---|
| Mouse | to the sides turns, up is nose down, as in the original |
| Up, Down | faster ahead, faster back; the speed stays |
| Left, Right | to the side |
| W A S D | in place of the mouse: W nose down, S up, A and D turn. Not in the original |
| Return | shows a flight along a made way, and gives the carpet back |
| Space, Esc | stops, leaves |

`make time` and `make check` give the figures above; `LEVEL=2`, `5` and `9` the other levels.
The test also compares what the 68030 works out for a place with `data.py`'s numbers, at all places. `make flights` records the
original's flights, `make check-flight` compares the flight with them. The level is
recorded from the original running in DOSBox. All that comes from the game stays in `game/` and
`build/`.
