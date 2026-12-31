# The landscape: map, projection, triangles

Status: **RESOLVED** for what is drawn, in which order and with which texture and light, with
sky picture and reflections off. **IDENTIFIED** only: map generation and those two options. What stands on the ground, and its
shadows, is in [functions/sprites.md](functions/sprites.md). Written 2026-12-31.

The program is `CARPET.EXE` of the 1994 CD (866,133 bytes, SHA-256
`536447866b0ea94c1214451fce12a582dc96a9da8f60828f0661ef4135f1cd4f`), another build than the
Plus one in [executable.md](executable.md). Its code object (LE object 1) loaded at linear
`0x1e9000` in DOSBox Staging 0.83.1 with 16 MB; the places below are that build's.

| Function | Object 1 | File | Linear | Grade |
|---|---:|---:|---:|---|
| `MC94_1:19050` landscape: grid, projection, order | `0x19050` | `0x634a4` | `0x202050` | RESOLVED, options off |
| `MC94_1:1f6e0` moves the eye, calls the landscape | `0x1f6e0` | `0x69b34` | `0x2086e0` | RESOLVED for one picture |
| `MC94_1:622e3` triangle: edges, texture, light | `0x622e3` | `0xac737` | `0x24b2e3` | RESOLVED |
| `MC94_1:203f0` makes the map from a level's numbers | `0x203f0` | `0x6a844` | `0x2093f0` | IDENTIFIED |
| `MC94_1:24db0` builds features into it | `0x24db0` | `0x6f204` | `0x20ddb0` | IDENTIFIED |

**Starting a level without the menus:** `CARPET.EXE -custom -level N`. It needs no mouse and is
how the maps below were recorded.

## Map

256 x 256 corners, repeating in both directions; a cell is 256 units wide. Each corner has
four bytes in tables of their own:

- height, times 32 units
- tile of the cell
- light, 28 to 47 in the three levels recorded
- flags: bit 3 = the sea's waves, bits 4 to 6 = one of eight ways to turn the tile

The map is made at run time from a few numbers in the level file, so it is taken from memory.

## Tiles, light

- `BLOCK32` holds 152 tiles of 32 x 32 texels, in a sheet 256 wide. Levels 1, 5 and 9 use
  126, 81 and 74 of them, with 48 colours in a tile at most.
- A pixel's colour is table[light][texel]: 64 rows, 0 all sky, 32 as the texture is, 63 black.
- The sea moves a corner by up to 64 units in height and 8 rows in light, with the product of
  two sines.
- Fog fades the light to row 0 between 15 and 19 cells from the eye.

## `MC94_1:19050`: from the grid to triangles

1. 21 rows of 40 corners around the eye, chosen by one of four quadrants of the view and
   turned by the angle left. That is 780 cells.
2. A corner behind the eye by a cell or more, or 20 cells away or farther, drops its cells.
3. Projection with one division a corner, the distance at least 128 units, the result cut to
   **whole pixels**. The scale is sqrt(w² + h²) / 2. The pitch moves every point up by pitch * 320 / 256 pixels
   (at 320 wide), then roll turns the points: looking down is a shift of the picture, not a turn in space.
4. A cell with all corners beyond one side of the screen is dropped.
5. Far row to near row; in each row from both ends to the middle. After a cell come the
   things on it ([functions/sprites.md](functions/sprites.md)), so there is no depth buffer.
6. Two triangles a cell. The diagonal alternates like a chessboard.

## `MC94_1:622e3`: a triangle

Seen from behind it is dropped. Texture and light are **linear on the screen**: one set of steps
for the whole triangle, no division in a row. Rows run from the left edge up to, but not
including, the right one; the bottom row belongs to the next triangle.

## The eye

How the player flies is in [functions/flight.md](functions/flight.md): turning by the roll, speed, height,
walls. What matters to the picture:

- **The carpet leans into the turn:** a positive roll is a right turn, and the horizon rises to the right.
- The view record's pitch is half the player's; positive looks down.
- `1f6e0` moves the eye away from slopes by up to 100 units in x and y, an eighth of the way a picture.
- The eye is 128 above the player's z.

## Evidence

[`bench/land.py`](../bench/land.py) follows both functions from the recorded memory. Against the
program's own screen of the same moment, at 320x200 and below the panel:

| Level | Pixels of ground | Same colour | Off by at most 8 of 255 |
|---|---:|---:|---:|
| 1 | 39,561 | 90.5 % | 92.7 % |
| 2 | 22,998 | 81.5 % | 85.6 % |
| 5 (palms in front) | 21,089 | 62.9 % | 65.3 % |
| 9 | 40,740 | 87.7 % | 94.0 % |

And against pictures of flights with all controls, each drawn from the view record it belongs to (`tools/check_pictures.py`):

| Level | Pictures | Ground, same colour | Pitch the wrong way | Roll the wrong way |
|---|---:|---:|---:|---:|
| 1 | 28 | 92.8 % | 29.3 % | 42.5 % |
| 2 | 28 | 91.1 % | 38.2 % | 29.5 % |
| 5 | 28 | 90.9 % | 23.2 % | 36.7 % |
| 9 | 28 | 86.6 % | 37.9 % | 47.9 % |

In an earlier recording, without the eye's move away from slopes, levels 1 and 2 had only 65.9 and 58.1 %. In level 9 an explosion covers one picture.

In the first table things are not drawn, in the second they are not counted: they are drawn by `bench/things.py` and all right. The rest is
single pixels from rounding. The step of
the sea's waves could not be read from memory; the best of its 32 was taken.

## Differences of the test in `bench/` from DOS

| Difference | Grade |
|---|---|
| 256x200 instead of 320x200, true colour instead of 256 colours | intended |
| 16 colours a tile, out of 32 palettes that the tiles share | intended, 1.4 of 255 off in the mean, 3.6 in the worst tile (level 1) |
| light in pieces of 8, 16 or 32 pixels, colours kept while light is within one row of 64 | intended |
| 17 fractional bits for texture and light, 9 for a pixel | texel or row next to it at times |
| flight | [functions/flight.md](functions/flight.md) has its own list |
| things and shadows | [functions/sprites.md](functions/sprites.md) has its own list |
| sky picture, reflections, panel missing | not built |

The drawing in `bench/` is a measurement, not a port slice: `land.py` is its reference, there is no JavaScript one yet.
The flight in it is one.
