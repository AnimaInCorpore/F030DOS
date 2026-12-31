# The landscape: map, projection, triangles

Status: **RESOLVED** for what is drawn, in which order and with which texture and light, with
sky picture, reflections and shadows off. **IDENTIFIED** only: map generation, sprites,
those three options. Written 2026-12-31.

The program is `CARPET.EXE` of the 1994 CD (866,133 bytes, SHA-256
`536447866b0ea94c1214451fce12a582dc96a9da8f60828f0661ef4135f1cd4f`), another build than the
Plus one in [executable.md](executable.md). Its code object (LE object 1) loaded at linear
`0x1e9000` in DOSBox Staging 0.83.1 with 16 MB; the places below are that build's.

| Function | Object 1 | File | Linear | Grade |
|---|---:|---:|---:|---|
| `MC94_1:19050` landscape: grid, projection, order | `0x19050` | `0x634a4` | `0x202050` | RESOLVED, options off |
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
   **whole pixels**. The scale is sqrt(w² + h²) / 2. Roll turns the projected points.
4. A cell with all corners beyond one side of the screen is dropped.
5. Far row to near row; in each row from both ends to the middle. After a cell come its
   sprites, so there is no depth buffer.
6. Two triangles a cell. The diagonal alternates like a chessboard.

## `MC94_1:622e3`: a triangle

Seen from behind it is dropped. Texture and light are **linear on the screen**: one set of steps
for the whole triangle, no division in a row. Rows run from the left edge up to, but not
including, the right one; the bottom row belongs to the next triangle.

## Evidence

[`bench/land.py`](../bench/land.py) follows both functions from the recorded memory. Against the
program's own screen of the same moment, at 320x200 and below the panel:

| Level | Pixels of ground | Same colour | Off by at most 8 of 255 |
|---|---:|---:|---:|
| 1 | 39,561 | 90.5 % | 92.7 % |
| 5 (palms in front) | 21,089 | 62.9 % | 65.3 % |
| 9 | 40,740 | 87.7 % | 94.0 % |

The rest is sprites, which `land.py` does not draw, and single pixels from rounding. The step of
the sea's waves could not be read from memory; the best of its 32 was taken.

## Differences of the test in `bench/` from DOS

| Difference | Grade |
|---|---|
| 256x200 instead of 320x200, true colour instead of 256 colours | intended |
| 14 colours a tile | intended, 1.5 of 255 off in the mean, 3.9 in the worst tile (level 1) |
| light in pieces of 8 or 16 pixels, colours kept while light is within one row of 64 | intended |
| 17 fractional bits for texture and light, 9 for a pixel | texel or row next to it at times |
| sprites, sky picture, reflections, shadows, panel missing | not built |

`bench/` measures drawing time. It is not a port slice: there are no fixtures and no JavaScript
reference for these functions yet.
