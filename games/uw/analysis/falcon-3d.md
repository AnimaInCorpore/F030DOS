# The 3D view on a Falcon: a renderer experiment and its speed

2026-12-26. The port has no playable Falcon code. This note records how fast
F030TREX's renderer draws Underworld's levels, as it is and with perspective
correction added (`falcon/`), so that the port can choose a renderer. Both play
films: walks computed on the PC. All times are from Hatari 2.6.1-devel (F030Arcade a305097b,
cycle-exact, 68030 at 16 MHz, 32 MHz DSP, RGB, TOS 4.02). Nothing here has run
on a real Falcon.

## Result

A stock Falcon draws the bare view (walls, floors, ceilings) at about 19 to
23 pictures a second with textures in perspective, and at 22 to 24 with bent
textures on tiles cut smaller. Creatures, objects, game logic and sound are not
in it. The table is for the cut tiles; the corrected films are under
Perspective.

| Film | Picture | Memory | ms a picture | A second | Slowest, ms |
|---|---|---|---:|---:|---:|
| Level 1 | 176x112 | 14 MB, lit texels | 42.1 | 23.7 | 60 |
| Level 3 | 176x112 | 14 MB, lit texels | 43.0 | 23.3 | 56 |
| Level 5 | 176x112 | 14 MB, lit texels | 44.5 | 22.5 | 59 |
| Level 8 | 176x112 | 14 MB, lit texels | 46.5 | 21.5 | 65 |
| Level 1 | 176x112 | 4 MB, colour tables | 54.4 | 18.4 | 72 |
| Level 1 | 256x160 | 14 MB, lit texels | 76.8 | 13.0 | 94 |

- The original's window is 172x112 (`data-formats.md`, `.BYT`); 176 is the next
  width the test could use.
- Lit texels are 16-bit screen words, one copy for each of 16 light levels: at
  most 48 x 64x64 + 10 x 32x32 = 206,848 texels a level, 6.6 MB. Colour tables
  keep one 8-bit copy and look up twice a pixel.
- Fetching 320 words a display line, as a full 320x200 screen does, costs
  1.0 ms more (43.2 ms, level 1).
- For a playable game 12 to 16 pictures a second is a guess, not a measurement.
  An older F030TREX build ran about 1.2 times slower on a real Falcon than in
  Hatari's 68030 timing model; the present gap is unknown.

## Where the time goes

Least squares over the lit films of levels 1, 3 and 5 and the 256x160 one
(880 pictures, 1.8 ms rms):

    draw = 1.49 us a pixel + 2.2 us a span + 23.5 us a triangle that shows

Level 1 has 19,598 pixels, 2,316 spans and 137 triangles that show, so pixels
take 29 of the 42 ms. The 68030 copies them and sets the pace. A finished pixel
sent by the DSP over SSI takes 2 us (68 DSP clocks a 16-bit unit), so moving the
texel fetch to the DSP would not be faster.

The upload is 3.1 to 3.9 ms a picture on level 1, and 15.7 ms when the set of
walls changes (every eighth picture there).

## Perspective

The renderer maps textures without perspective correction, which bends them on
near walls. The film tool limits this by halving tiles whose edge would bend by
more than a set number of screen pixels. Level 1, 176x112, lit texels; the error
is the distance from the true texel, over every fifth picture:

| Tiles | Triangles | Spans | Draw, ms | Whole picture | Over 1 texel off | Worst, texels |
|---|---:|---:|---:|---:|---:|---:|
| not cut for perspective | 88 | 1,340 | 33.0 | 37.9 ms, 26.4 a second | 70 % | 22 |
| 3.5 pixels (the films above) | 137 | 2,316 | 36.6 | 42.1 ms, 23.7 a second | 30 % | 9 |
| 1.5 pixels | 165 | 2,661 | 38.5 | 45.4 ms, 22.0 a second | 17 % | 6 |
| 0.75 pixels | 229 | 3,396 | 43.6 | 51.9 ms, 19.3 a second | 9 % | 5 |

The last two change their set of walls every fifth picture instead of every
eighth, which adds about 1 ms to the whole picture. Compare the draw times.

### Real correction, built

`falcon/` puts it into F030TREX's player. The DSP keeps 1/z, U/z and V/z as planes
over the picture and divides where a span starts and after every 16 pixels; the
68030 copies the texels as before. Films with whole tiles, 176x112, the same film
with and without:

| Film | Memory | Without | Corrected | A second | Slowest | Over 1 texel off | Over 2 |
|---|---|---:|---:|---:|---:|---:|---:|
| Level 1 | 14 MB, lit texels | 37.9 ms | 44.2 ms | 22.6 | 75 ms | 4.5 % | 1.0 % |
| Level 3 | 14 MB, lit texels | 39.2 ms | 45.9 ms | 21.8 | 74 ms | 5.4 % | 1.3 % |
| Level 5 | 14 MB, lit texels | 38.4 ms | 47.3 ms | 21.2 | 69 ms | 4.6 % | 1.4 % |
| Level 8 | 14 MB, lit texels | 41.8 ms | 53.0 ms | 18.9 | 74 ms | 6.5 % | 1.3 % |
| Level 1 | 4 MB, colour tables | 50.5 ms | 61.2 ms | 16.3 | 83 ms | 4.5 % | 1.0 % |

- **It costs 6 to 11 ms**, not the 4 to 5 ms that a stand-in load had suggested
  before it was built. Against the cut tiles of the first table it is 2 to 7 ms
  slower, and the bend is gone.
- The errors are from dumps of every ninth picture, against the exact place. Part of them is
  the renderer's own rounding: without correction, 2.8 % and 0.6 % of level 1
  are that far from the bent place it aims at.
- Level 8 looks 10.5 tiles far instead of 11.5: with whole tiles its film
  exceeds the player's depth buckets.
- The 68030 spends 59 % of its time on pixels (20.8 cycles each). A span costs
  the DSP about 380 clocks and four divisions, and every further 16 pixels two more.
- Not tried: no divisions for small or distant triangles, and a path of their own
  for floors and ceilings, whose depth is the same along a row (36 % of the
  pixels). Both would cut the cost.
- The DSP program ends at P:$6DB of $7A9.

Three faults cost the most time, all in the hand-over between the processors:

- The Falcon's DMA address runs up to 16 units ahead of what is in memory. The
  68030 has to stay that much further behind.
- The DSP's "picture complete" words are read once. If the 68030 did not know
  whether they belonged to this picture or the next, it took unfinished data as
  complete: in one build now and then (one of eight runs in one series, none in
  others), in another every time. It now decides that before the first span.
- The loop for a span has to fit the 68030's 256-byte instruction cache: 3.6 ms.

### What the originals do

Read from the executables, not compared with pictures of the DOS games:

- **Underworld I corrects sideways only.** For a wall it projects the edge of
  every texel column with a division (`0x4230..0x429E` in `UW.EXE`, `idiv bp`
  at `0x425B`) and fills a table with U for each screen column. Then it draws
  rows (`0x432C..0x433E`): U from the table, V in equal steps from edge to edge,
  one division a row. So V bends a little on near walls. This is the only
  texel loop the scan found; how it treats floors was not traced.
- **Underworld II corrects fully**, with a division every two pixels on slopes,
  and rows or columns without divisions where the depth is constant
  (`../../uw2/analysis/ghidra.md` §37).

Full correction therefore matches Underworld II. For Underworld I it is
straighter than the original, which the port has to record as a difference or
imitate.

### Underworld II

Its level cells are the same, and three of its levels run through the same
Falcon and DSP code; only the converter differs (a private copy: `T64.TR`, one
texture list a level). 160 pictures each, 176x112, 14 MB, corrected:

| Level slot | ms a picture | A second | Slowest | Over 1 texel off | Over 2 |
|---|---:|---:|---:|---:|---:|
| 0, castle | 41.5 | 24.1 | 50 ms | 6.2 % | 1.6 % |
| 16, prison tower | 41.3 | 24.2 | 48 ms | 7.9 % | 2.1 % |
| 24, ice caves | 46.6 | 21.5 | 63 ms | 5.0 % | 1.8 % |

### Walking, with the tiles found on the Falcon

`../../uw2/falcon/` steers through a level of Underworld II with the keyboard. The
68030 finds the visible tiles for every picture and the DSP gets new corners and
triangles each time. Motion and collisions are placeholders. 160 pictures each along a
fixed way, 176x112, 14 MB unless noted, Hatari 2.6.1-devel a305097b:

| Level slot | ms a picture | A second | Slowest | Finding tiles, mean and most | Triangles, mean and most | Wrong pixels |
|---|---:|---:|---:|---:|---:|---:|
| 0, castle | 45.1 | 22.2 | 57 ms | 8.5, 16 ms | 86, 178 | 0.20 % |
| 0, castle, 4 MB | 64.7 | 15.5 | 77 ms | 8.9, 16 ms | 86, 178 | 0.16 % |
| 3 | 54.0 | 18.5 | 94 ms | 14.6, 42 ms | 153, 476 | 0.17 % |
| 25 | 59.0 | 17.0 | 85 ms | 15.8, 37 ms | 175, 321 | 0.11 % |
| 32 | 47.6 | 21.0 | 55 ms | 10.0, 18 ms | 103, 188 | 0.31 % |
| 55 | 41.0 | 24.4 | 57 ms | 6.3, 17 ms | 54, 154 | 0.11 % |

So finding the tiles costs the castle 3.6 ms a picture net against the film (45.1 to
41.5), and wide levels up to 42 ms in one picture. Spans, not triangles, still take
most of the time: 34 to 40 ms.

The same ways at 256x240, the size of F030TREX's PS1 T-Rex demo, square pixels, 160 pictures:

| Level slot | ms a picture | A second | Slowest | Wrong pixels |
|---|---:|---:|---:|---:|
| 0, castle | 120.7 | 8.3 | 141 ms | 0.07 % |
| 0, castle, 4 MB | 190.0 | 5.3 | 209 ms | 0.06 % |
| 3 | 133.5 | 7.5 | 193 ms | 0.07 % |
| 25 | 139.0 | 7.2 | 168 ms | 0.04 % |
| 32 | 124.6 | 8.0 | 137 ms | 0.11 % |
| 55 | 115.1 | 8.7 | 133 ms | 0.04 % |

3.1 times the pixels take 2.7 times as long in the castle. With Hatari's 68030 at 32
MHz, which no stock Falcon has, the castle takes 66.2 ms: 15.1 a second.

With the items, creatures, furniture and doors (2026-12-26), 160 pictures each, 14 MB
unless noted, same Hatari; "empty" is the same program without them:

| Level slot, size | ms a picture | Empty | Slowest | Wrong pixels |
|---|---:|---:|---:|---:|
| 0, castle, 176x112 | 53.8 | 45.2 | 79 ms | 0.14 % |
| 0, castle, 176x112, 4 MB | 72.7 | – | 90 ms | 0.14 % |
| 16, prison tower, 176x112 | 68.2 | 45.5 | 159 ms | 0.18 % |
| 24, ice caves, 176x112 | 54.4 | 53.9 | 78 ms | 0.14 % |
| 0, castle, 256x240 | 132.5 | 120.8 | 160 ms | 0.04 % |
| 0, castle, 256x240, 4 MB (100 pictures) | 201.7 | 190.0 | 225 ms | 0.05 % |
| 16, prison tower, 256x240 | 149.1 | 121.2 | 272 ms | 0.06 % |
| 24, ice caves, 256x240 (100 pictures) | 132.9 | 132.1 | 161 ms | 0.08 % |

Pictures that each look at a thing from close by take longer: 160 to 172 ms in the castle
at 256x240 (slowest 319), 150 to 158 in the tower (344, a barracks full of beds, 900 triangles).

- **A tree for each tile.** Things are cut at the open sides of their tile, so the tiles'
  order still holds. Inside, a tree of planes made on the PC gives the nearest face first;
  pictures that face the eye hang in its leaves and are sorted there. The castle has 5,600
  faces, five times over for the positions of its doors, in 277 KB.
- **See-through pictures** go through the DSP like walls, but they only read its mask of
  covered pixels and never set it. The 68030 notes where their spans are, goes on, and
  draws them last and farthest first. So the opaque part needs no change.
- **Colours that change the one behind them** (2026-12-26): shadows under creatures, ghosts,
  hanging ice, shafts of light. Before, they were flat purple. The rule is the original's
  (`../../uw2/analysis/ghidra.md` §38). A lit picture only holds the palette's colours, so a table
  of 64 KB leads from a screen word back to its number, and `XFER.DAT`'s tables, with screen
  words for numbers, give the new one. Ten of the 256 colours share a word with another; the lowest
  number counts, at most 41 of 255 off in one channel. A loop of its own draws pictures with such texels,
  so the others keep their speed. Cost, 160 pictures each: castle 0.3 ms, tower 0.9 ms, ice
  caves 0.2 ms; at 256x240 castle 0.4 ms, tower 1.3 ms (100 pictures).
- **Large texels as runs.** Close by, a picture's texel covers up to 25 pixels in a row.
  From 2.5 on the 68030 writes runs instead of fetching every pixel. With that, clipping
  without copies and leaving out faces thinner than .6 pixels, the slowest view of a
  barracks went from 390 to 285 ms.
- **Nearer than the near plane.** The DSP takes nothing nearer than 501 units. A thing twice
  as far away and twice as large looks the same, so near things go there doubled: that
  halves the distance. Since 2026-12-26 a polygon with a corner still too near is doubled
  again as long as all corners fit the words (`cut_polygon`). Before, a door that opened
  towards somebody right before it, or stood open beside him, lost its near part.
  Castle, wrong pixels in the worst picture before and after: door 0 8.0 % and 0.7 %, door 3 67.8 % and
  0.9 %, 60 views of things 37.6 % and 0.4 %.

- **Order:** a ray leaves a tile only through a side that faces away from the eye, so it
  is one tile further each time, counted along rows and columns. A queue from the
  eye's own tile gives all tiles front to back without sorting. In a tile with a
  diagonal wall, the wall goes before the floor and ceiling it hides.
- **Visibility:** each tile keeps the first and last screen column that the open sides
  before it leave. Tiles more than 12.5 away are left black.
- **Near walls** are cut at 520 units and at two side planes on the 68030. At 256x240 a
  corner nearer than 989 units can lie outside the rows the DSP takes (-1024 to 1023), so
  such polygons are also cut above and below. The side planes follow the picture's width.
- **Looking up and down** moves the horizon by whole rows, at most 0.45 of the picture's
  height. Upright edges stay upright, so the search by columns still holds, and the DSP
  only gets two more matrix entries. The rows in which heights show, the black part far
  away and the depth below which polygons are cut above and below follow the horizon. No
  cost: the castle takes 119.1 ms at 256x240 with the horizon going up and down. It is a
  shift, not a turn: walls do not lean towards each other as they would for a real eye.
- **Steep near walls** overflowed the DSP's steps per column. Only the ratios of 1/z,
  U/z and V/z count, so the DSP halves all three until its limit flag stays clear.

**Checked:** every picture of the six ways above and of six walks with keys from a list
(levels 0, 2, 3, 24, 56, 58), against rays that share only the reading of the tiles. A
pixel counts as right if it shows a texel at most one away from where a ray within one
pixel hits. The worst picture has 1.8 % wrong. The walker was never inside a wall. At 256x240
the five ways, the 4 MB one and key walks in levels 0, 24 and 58: at most 0.9 % wrong.
Separately, key presses sent to Hatari's window walked, turned and ended the program.
With the horizon moving over its whole range: ways in levels 0 (both sizes, and 4 MB) and
3, and walks with simulated keys and mouse in levels 0, 2 and 24: at most 1.2 % wrong.
Mouse moves sent to Hatari's window came through TOS and turned and looked the right way.
With things: ways in levels 0, 3, 16, 24, 25, 32, 55, 56 and views of things in seven of
them: at most 1.9 % of a picture wrong, but for doors that swing right before the eye. The rays use the same trees of faces from
`objects.py`, but not the cutting and sorting. Walks into closed doors, through opened ones
and against furniture: never through a closed door or into something solid. Space bar and
mouse button sent to Hatari's window opened and closed a portcullis.
After the changes to colours and near polygons: ways in levels 0, 16 and 24, 0 and 16 at 256x240,
0 with 4 MB in both sizes, 24 with the horizon moving, keys in 0 and 58, six walks through
doors in levels 0 and 16 (one at 256x240), and views of things in 0, 16, 24, 32, 55 and 58:
at most 1.1 % of a picture wrong, doors included.

## Method

F030TREX at 66daa8f (first table: 636d214), in a private copy that
`falcon/build.py` makes. The converter `falcon/uwfilm.py` reads the local game files and writes a film for F030TREX's unpaced test player
(`PS1_BENCH`), which stores six stage times a picture in `PS1STAT.RES`.

1. Read a level's tiles and texture list (`data-formats.md`, `LEV.ARK`), the
   textures from `W64.TR` and `F32.TR`, palette 0 and the 16 shade tables of
   `LIGHT.DAT`.
2. Build quads: floor or slope, ceiling, walls against closed tiles, steps
   between floors, diagonals.
3. Walk the longest shortest way on foot from a start tile: 200 pictures for
   level 1 (start 32,2), 240 for levels 3 (53,39), 5 (46,11) and 8 (39,53).
4. For every 5 or 8 pictures keep the 4x4-tile blocks that show within 12
   tiles, and halve quads that bend too much or that the DSP would drop.
5. Light a triangle by its distance, one of 16 levels from 1 to 12 tiles.
6. Time without dumping. Dump every picture in a second build (`PS1_DUMP`).
7. Compare the dumps with a perspective-correct drawing by eye, and with an exact
   model of the DSP's spans within one texel.

Assumed, not taken from the game: 64 degrees of horizontal view, pixels 1.2
times as high as wide (1.17 at 256 columns), eyes 0.68 tile above the floor, a
height unit of 1/4 tile, a ceiling at 4 tiles.

**Checked:** 22 pictures of level 1 and six each of levels 3, 5, 8 and the
256x160 film. At most 13 % of a picture's pixels differ from the model by more
than a texel (level 1, picture 192); the cause was not traced, and the pictures
look right apart from bent textures and a few short black dashes. The builds of
the tile-cutting table were timed but, apart from the uncut one, not dumped; its
error columns come from the model.

## What the films leave out

- Finding the visible tiles and halving the near ones is done on the PC. The walk
  above does it on the Falcon.
- The DSP drops a triangle with a corner nearer than 500 units (about 1/4 tile
  here). The films avoid that by halving; 62 to 119 triangles a film still reach
  into the picture with a corner too far outside it.
- Creatures, objects, doors, transparent textures, the panel, logic and sound.

## Limits of F030TREX's program met on the way

- Pictures up to 192 pixels wide (fewer than nine 24-pixel mask words a row):
  `ytri` follows the mask and starts inside the 2,048 words of `heads`, which
  damages triangles. Fixed in the private copy by reserving 270 mask rows there,
  in `ps1_dsp.asm` and `make_scene_demo.py` alike. Timings taken before the fix
  were 10 % too fast. Films 256 pixels wide are not affected.
- The mask of covered pixels ends with a word for 16 pixels, whatever the width. At 176
  pixels it holds 8, so small triangles drew up to 8 pixels past the right edge, into the
  left end of the next row. Fixed in `falcon/mkdsp.py` on 2026-12-26; the films above were
  measured before. Level 1 repeated with 160 pictures: 44.6 ms, errors unchanged.
- ✗ Withdrawn 2026-12-26: "A corner may lie at most 16,383 units from its object's
  origin." That was the converter's limit, not the DSP's: the walk draws corners up to
  27,378 units away correctly. The films use four objects around the camera for it.
- A span of 256 pixels is entry 256 of tables that had 256 entries. It is the next
  table's entry 0, which nothing else reads: that now holds the value (`draw_persp.s`).
- The player counts sets times triangles in 16 bits.
