# Magic Carpet's landscape by code that the DSP writes: a test (2026-12-31)

## Verdict

**It works, at about 10 to 13 pictures a second for the bare landscape at 256x200,** with
original level data, texture and smooth light. The DSP is what limits it. The 68030 waits
through 44 to 50 % of a picture's time, so about 30 ms of game a picture cost next to nothing in
two levels and 8 ms in the third.

Still missing: sprites (trees, creatures, spells), the sky picture, reflections, shadows, the
panel and the game itself. How fast the whole game would be is therefore open.

## Measured

Flights of 300 pictures over three levels, with a sky of one colour. Cycle-exact Hatari 2.6.1-devel
(F030Arcade's build, git `6754f703`), stock 16 MHz Falcon, 4 MB, RGB. **Nothing has run on a
physical Falcon;** Descent's study allows for up to 1.2 times slower there.

| Level | Pictures a second | A picture | Slowest | 68030 draws | Sky | 68030 waits | DSP without sending | With 30 ms of game |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 9.8 | 102 ms | 173 ms | 40 ms | 14 ms | 45 ms | 83 ms | 103 ms |
| 5 | 13.0 | 77 ms | 87 ms | 25 ms | 12 ms | 39 ms | 70 ms | 77 ms |
| 9 | 10.1 | 99 ms | 197 ms | 37 ms | 16 ms | 44 ms | 77 ms | 107 ms |

The flights are my own, 384 units above the ground; the slowest pictures are those close to a
slope that fills the view.

**Pictures:** `make check` draws all 900 without a lost unit and compares every sixth with
a model in Python. No pixel of ground is left out. About a quarter of the pixels differ from
the model, nearly all by the texel or light row next to it, as the light is taken in pieces. 0.3 to
0.4 % differ by more. The model itself is held against the original's screens
([analysis/landscape.md](analysis/landscape.md)).

## Why it suits this game

- **No perspective in a triangle.** The original draws texture and light linearly on the screen,
  so the DSP needs one set-up a triangle and no division in a row.
- **Little is drawn twice:** 22,000 to 28,000 pixels a picture, 1.0 to 1.2 times what is seen.
- **Tiles are small.** 14 colours a tile are 1.3 to 1.6 of 255 off in the mean, 3.9 in the worst
  tile, and a tile takes 192 DSP words.

What works against it: rows are only 9 to 11 pixels long on average. Changing the light means loading 14
registers, and that pays only on long rows. So the colours stay while the light is within
one of the 64 rows of them; by simulation that saves about a tenth of the units, and no steps are
visible in the pictures.

## Where the DSP's time goes

Fitted to 441 pictures of the three levels without sending (error 2.2 ms); level 1, first 150 pictures:

| Part | ms |
|---|---:|
| Fixed: receiving and going through 840 corners, 780 cells | 13 |
| Corners in range | 3 |
| Triangles tried and set up (about 500 and 350) | 15 |
| Rows (about 2,900) | 13 |
| Writing the code (about 32,000 units) | 35 |

Sending adds 7 to 22 ms: the interrupts, and waiting for the link where the code comes thick.
A transmit ring of 2048 units instead of 1024 took 4 ms off level 1.

**Ideas, not tried:** the 68030 could turn and project the corners in the time it now waits. A
table instead of the eight divisions a triangle would save a few ms.

## Open

- **Sprites.** They are drawn between the cells, far to near, so the DSP's code has to stop for
  them or draw them itself. The 68030 has the time, but their cost is not measured. This
  comes first.
- **DSP memory.** 134 tiles fit; level 1 needs 126, levels 5 and 9 need 81 and 74. The whole
  sheet has 152. The other levels and what the game changes while it runs (castles, craters)
  are not counted.
- **Sky picture, reflections, shadows.** They are options of the original, off in my runs.
- **Game logic.** Its time on a 68030 is unknown.

## Run it

From `bench/`, with F030Arcade and F030TREX next to F030DOS, DOSBox Staging 0.83 or later and the
1994 CD's image in `assets/`:

```bash
make show LEVEL=1
```

`make time` and `make check` give the figures above; `LEVEL=5` and `9` the other levels. The level is
recorded from the original running in DOSBox. All that comes from the game stays in `game/` and
`build/`.
