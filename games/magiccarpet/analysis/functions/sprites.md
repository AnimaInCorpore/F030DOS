# Things on the ground: function records

Slice: trees, creatures, people, balls and their shadows, from a level's list of things to pixels, in a level
started with `CARPET.EXE -custom -level N`. In the original these are pictures that always face the viewer. Written 2026-12-31.

| Status | Functions |
|---|---|
| **Verified** in the Python model against DOS, and on the 68030 (in Hatari) against the model | `1c600` (kinds without mixing), `1ad60` (the two slopes a carpet can have, and upright; far trees are drawn differently on purpose), `18580` (its result), the cells' turn in `19050` |
| **Verified** in the model only | `3be50`, `3c9f0`, `40dfd`, `40e88`, `40f71`: the films inside the pictures |
| **Missing** | a JavaScript reference; what the things do (`2dce0`); mixing with the ground |

## Identity

`CARPET.EXE` of the 1994 CD, 866,133 bytes, SHA-256
`536447866b0ea94c1214451fce12a582dc96a9da8f60828f0661ef4135f1cd4f`. Names are offsets in its code object
(LE object 1); in the file add `0x4a454`, in the recorded memory `0x1e9000`. `tools/check_records.py` compares the hashes with the file.

| Function | Range | SHA-256 | What it does |
|---|---|---|---|
| `MC94_1:19050` | `19050-1ace8` | `82b0015037aac9a609765fee110d350384a141bcb67bfa633ed46506b31d3df4` | the landscape; after each cell its things |
| `MC94_1:1c600` | `1c600-1da23` | `0c945c7fcae3b05c72db242612c43d599620be2b0c5b65d3af68e56ff724b82a` | a cell's things: picture, light, size, place |
| `MC94_1:1ad60` | `1ad60-1c600` | `67d376f893baf595ac045697eec24ed6195bf347e1e6e645058deb7e8d56d5ec` | draws one picture |
| `MC94_1:18580` | `18580-1903f` | `0885ac4e6139448e22e065919855453ca77e87ccfd248d90a76a4ed85a00dd21` | the lines of a leaning view |
| `MC94_1:61e00` | `61e00-61f08` | `4c5eda3ffb4126d8507ab91890e10d740d157e8b6cf43ba8c2c515f39aa42df5` | height of the ground ([flight.md](flight.md)) |
| `MC94_1:3be50` | `3be50-3bebb` | `b82344deab9141716177d6177307770511ddf170031ecd520aa754431e1ecca1` | steps the films that were seen |
| `MC94_1:3c9f0` | `3c9f0-3ca4a` | `eae03d31d4541777568b00bfd75b92a846e7c604efb7099562d61a5742dfe1b2` | one step of a film |
| `MC94_1:40de0` | `40de0-40dfd` | `b3ec0978525fa6f407da6a1f25588ce6790684ce817fe2e035cd970248a41fd2` | sets the size for the next |
| `MC94_1:40dfd` | `40dfd-40e88` | `2b352d1188157ccf743f4d2d7f2e4ec08bc680912fec9c8c392452b14ac4e682` | a frame of a film |
| `MC94_1:40e88` | `40e88-40f36` | `561f1ebaec63803f4e91b32d9b74bb468b69c6c493da8c628a3d352be8c4e0b1` | its blocks |
| `MC94_1:40f71` | `40f71-41024` | `18d3a1916c30d91bc95a625880961c9db7fa73f8caa84767e154ab467b773372` | a block of type 7 |

## Evidence

`tools/record_flight.py --pictures` keeps screens of the original in flight, each with the view record it was drawn from, the place, kind,
direction and step of all 1000 things, and the films' counters. `bench/things.py` is the model. `tools/check_pictures.py`
draws the same views at 320x200 and compares each pixel below the panel:

| Level | Pictures | Pixels of things | Same colour | Shadows on the ground | Same colour |
|---|---:|---:|---:|---:|---:|
| 1 | 28 | 16,161 | **all** | 1,972 | 88.6 % |
| 2 | 28 | 164 | **all** | 2 | 2 |
| 5 | 28 | 13,296 | **all** | 1,340 | 78.0 % |
| 9 | 28 | 56,845 | **all** | 1,960 | 95.1 % |

Another 49 pixels are a shadow that lies on a thing: all are right. A shadow darkens what is there, so on the ground it is as right as the ground itself,
which is 87 to 93 % in these pictures ([landscape.md](../landscape.md)).

`make -C bench check` compares 75 pictures a level of the 68030's at 256x200 with the same model:

| Level | Pixels of things | Not the model's | Of them not beside an edge | Shadows | Not a shadow of the ground there, or beside it |
|---|---:|---:|---:|---:|---:|
| 1 | 25,306 | 81 | 27 | 3,523 | 20 |
| 2 | 25,854 | 79 | 13 | 3,155 | 13 |
| 5 | 181,137 | 182 | 73 | 20,132 | 228 |
| 9 | 626 | 13 | 0 | 44 | 0 |

Those I looked at lie where a nearer hill begins a pixel earlier or later than in the model and covers the thing, or does not: a known
difference of the ground. Nothing has run on a physical Falcon.

Here the model draws **far trees as the 68030 does** (`Things.far`), not as the original. The check also counts where the two ways differ: 16,340
pixels on level 2 and 98,830 on level 5, 0.4 and 2.6 % of the 75 pictures; none on level 1, where only three such trees are in view, all with a level view, and none on level 9, which has none. In the two pictures of level 5
with a level view all 9,328 pixels of things are the original's.

## State

The things are 1000 records of `a4` bytes from `7463` on in the state that `[0x274f6c]` points to; number 0 is none.

| Offset | What | Offset | What |
|---|---|---|---|
| 10 | flags: 1, 20 not drawn; 4 in a cell's list | 48, 4a, 4c | x, y, z |
| 14, 16 | next and previous one in the cell | 56 | kind of picture |
| 1e | direction | 58 | step of a sequence |

A kind has 14 bytes from `0x25e678` on: + 0 first picture, + 8 height in units, + a way of mixing, + c how the picture is
chosen. All tables are read from the player's own copy when the level is converted; none is in this repository.

## 19050

After **every** cell of its way through the grid, drawn or dropped, the cell's things, unless the far left corner is out of reach (behind the eye or 20 cells away).
The cell whose list is taken is that of the tile, moved by one more offset of the quadrant: relative to the corner (0, -1),
(0, 0), (-1, 0), (-1, -1).

On the Falcon the 68030 tells the DSP in 20 rows of 40 bits which cells have some (`things_find`), and the DSP puts a command
into its stream at that point (`bench/dsp.asm`, `things`), so things and ground cover each other as in the original.

## 1c600

For each thing of the cell first its shadow, then itself:

1. Side and distance from the eye, turned by the direction. Not drawn at a distance of 64 or less, or from 20 cells on.
2. Light: 32 up to 15 cells, then less with the square of the distance, 0 from 19 cells on.
3. Foot: side and height times the scale, divided by the distance; the pitch moves it, the roll turns it, as with corners.
4. Height on the screen: the kind's height times the scale / distance; width in the picture's proportion; one pixel is added to each.
5. Picture, by the kind's + c: 0, 1 always the first. 2 to 10 (hexadecimal) first + step. 11 eight pictures for 16 directions, the other half mirrored. 12 sixteen
   pictures. 13, 14 five or three, by a table, mirrored from the back. 15 the first, 16 to 24 first + step, these two drawn upright however the view leans.
6. Shadow: at the ground's height, a quarter as high, beginning at the foot with the picture's lowest row. Not on some types of ground
   (table `0x25a930`), not for kinds that mix or for 16 to 24.

68030 `things_cell`, `thing_place`; Python `Things.placed`, `look`.

## 1ad60

Number 0 of the palette is clear. **In full light a pixel is written as it is, without the light table:** row 32 of that table
is not quite the same. A shadow replaces what is on the screen by its colour in row 32 + light / 4.

A leaning picture is not turned but sheared: columns stay upright and move down or up with the slope of the horizon, rows begin a little further to the side
each. The original has eight variants for all slopes; a carpet leans by 45 degrees at most, which takes two. An upright one is only scaled; its
foot moves by a quarter of width + height with the roll.

68030 `thing_place`, `thing_rows`, `thing_pixels`; Python `Things.rows`. Rounding: the products are shifted first and negated then.

**Far trees** go another way on the Falcon (`thing_small`; Python `Things.far`, `data.py` `small`): things of a kind that the level has 30 or more of, always with the
same picture, that stand on the ground and are at most 48 pixels high. Their pictures and shadows are ready in all sizes, with the pixels
that the original takes for a level view. When the view leans by an angle a, the original gives a picture height / cos a rows and width * cos a columns;
the ready one keeps height and width, so it is wider and shorter by that factor, 4.5 % at the 17 degrees of the test flight. Its foot lies where the
original's does. Leaning rows and columns are the same.

## 18580

Makes a table of the screen's lines for the slope before each picture. The table's entries are x * slope >> 16; the 68030 (`things_ready`) and
the model work with the slope itself.

## 3be50

213 of the 529 pictures hold a film of 1 to 24 steps after their pixels, in the format of FLC: this is how people walk and water spouts. Once
a round, those that **were drawn in the last picture** take a step; all things with the same picture are at the same step. Of the
blocks that `40e88` knows (4, 7, 15) the game's files have only type 7 and, in two pictures, type 16, which is skipped. Each film ends as it began.

Python `film`. Not on the Falcon yet: see below.

## Differences from DOS

| Difference | Grade |
|---|---|
| 256x200 in true colour instead of 320x200 in 256 colours: scale 162 instead of 188 | intended |
| a colour of the light table is converted once, 33 rows of 256; no colours are lost with things | intended |
| shadow: (32 - light / 4) / 32 of red, green and blue instead of the table's nearest colour | intended, the factor is at most 1/64 off the table's best |
| far trees, up to 48 pixels high, come from pictures made ready in all sizes; no difference in a level view, else 1 / cosine of the roll wider and shorter | intended, for speed: 8.6 instead of 5.7 pictures a second in the woods of level 5 |
| films stand at their first step | **missing**: all steps would take 0.8 to 1 MB, and memory is full |
| things stand where they are when the level starts; none moves, comes or goes | **missing**, waits for `2dce0` |
| kinds that mix with the ground (+ a above 1) | **missing**; levels 1, 2, 5 and 9 have none, `data.py` stops at one |
| the other six slopes in `1ad60` | none is reached by a carpet |
| choice of picture, place, size, order, clear pixels | none, but for the far trees |

## Open

- Films: which steps does a level need, and can they be kept packed as in the file and be stepped as the original does?
- What the things do: `2dce0` and its handlers.
- A JavaScript reference. The Python model stands in for it, as with the landscape.
