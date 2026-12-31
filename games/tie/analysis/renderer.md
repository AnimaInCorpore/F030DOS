# The 3D flight renderer

2026-12-30. **RESOLVED for the main view at 320×200**: the reference in JavaScript,
[`browser/tie-flight.js`](../browser/tie-flight.js), draws recorded frames with the same steps and the same pixels as DOS. This page is the
overview; the routines, their quirks and what is not proven are in the record, [functions/flight.md](functions/flight.md). The
[`SHIP`](#ship) layout is checked against every record. Link addresses in `Z_TIE__.EXE`.

It is an **active-edge scan-line renderer**: no depth buffer, no painter's order, no texture mapping
in the code that was read. Every visible polygon pixel is written once.

## Frame

`0x55A60` is the flight session, its loop at `0x55DBA` calls the tick `0x56270`: wait until at least four
ticks of the game's timer have gone by, input, render `0x56574`, simulation. Inside `0x56574`:

1. camera matrix `0x26140`
2. edge pools and buckets `0x6258C`
3. planet and sun bitmaps `0x11C90`
4. 120 objects (`0x56B61`): distance and view pyramid, then the model `0x1B12C`
5. 64 shots and small objects `0x54710`
6. effect sprites `0x10720`
7. **the scan-line pass `0x626C0`**, which the game times itself (`0x570B8`)
8. stars `0x4D9F8`

## Transform and light

- 3×3 matrix with 15 bits of fraction, translation in 32 bits. Vertices are three i16; `0x59DF8` takes nine
  multiplications for one. A coordinate `0x7Fxx` repeats the one xx / 2 vertices before.
- Projection `0x5ACC4`, `0x5AD60`: a 64/32 division each, kept for every vertex; focal length 256 at 320 columns,
  512 at 640; y times 0.909 at 320×200.
- One light vector, turned into the object's space. `0x1E7E4`: a dot product for a flat face, 16 levels;
  for a Gouraud face one for every vertex normal, kept. Up to eight near point lights add to it.

## Visibility

- Components are walked front to back through a BSP (`0x1B414`), and so are the faces of a mesh (`0x1E388`).
- Back faces `0x1E674`. Edges go into a bucket for each line (`0xEB778`); per line they are stepped and
  sorted by x (`0x627FB`), and faces are switched on and off (`0x633DC`): the lower number in the mesh wins.
- Between meshes `0x64720` compares part, order and boxes, and last does an exact test, `0x1BBF4`: are the eye and the smaller
  object's middle on the same side of the larger one's face?
- Three choices of detail: a component tree by distance, a largest distance for each component, a mesh by
  distance for each component.
- The near plane cuts edges (`0x5B090`). There is no cutting at the sides, only in y at the edge's setup and
  in x at the span, where the cockpit's mask cuts too.

## Spans

- Edges `0x59278`: about two divisions, then 8 bytes a line {x, shade}. An edge of two faces is traced once.
- `0x64088`: flat faces are filled by long words (`0x8FAE0`). Gouraud faces use ramps of 16 colours (`0xC191C`), one
  division a span and ten instructions a pixel with an error carried along the line (`0x64499` to `0x644B0`,
  checked in the listing).
- The result goes straight to `0xA0000`; only what the last frame covered is erased. The view has 189
  lines at 320×200, 455 at 640×480.
- Lines are thin polygons. ~~Sprites are turned and scaled into a buffer (`0x48530`) and then go through the
  same edges and spans.~~ ~~Corrected 2026-12-30 by the recording: only some do. Galaxies and nebulae behind the scene are set on the
  screen directly, where no run goes. Which sprite takes which way is not read.~~ Corrected again the same day, now read and proven:
  the first sentence was right, for **all** pictures. Their surface has colour 0, and a run of colour 0 copies the buffer; the recording
  had been read as if such a run drew nothing. The cockpit is drawn once; its mask (`0x44008`) keeps the 3D view off it.
- A star is a dot, set only where the picture still has a background colour.

## In flight

**RESOLVED: what a frame draws.** `work/dos_flight.py` starts a mission in DOSBox Staging, steers it with a simple
pilot and logs every mesh, polygon, edge, sprite and run of pixels from inside the game. 20 flights in seven campaign
missions and `HD3M`, one outside the campaign, at 320×200, 11,289 frames.

- **Proof that the log is complete** (`check`): each frame is drawn again from its runs alone, over DOS's screen of the frame
  before. In all 20 flights **no pixel of a run is wrong**, except where a star was set on it afterwards. Where no run went, the view
  changes only by stars and inside the box around a sprite's corners: 0 pixels unexplained. That confirms the ramps, the carried error
  and the erasing described above.
- **Proof that the meshes are the files'**: the 75,886 transforms of the twelve close flights have 154 different sizes
  (vertices, edges, faces), and each of them exists in `SHIP`.
- The game does not limit a run's shade. In 12 of 1,332,709 Gouraud runs it reads past the 16 shades into the next
  colour's.
- **A second picture:** the target's display in the cockpit is drawn by the same code. It is small, 524 pixels in
  the median near fighters, but has 32 of the 48 faces that show, 60 at most, and 92 of the 210 vertices.

Three kinds of flight: from the mission's start (8), set down near enemy fighters (6), near a large ship (6). In
the last two the recorder moves the player's ship; the drawing is the game's own. `python work/dos_flight.py stats …`,
median / 95 % / most of a frame, both pictures together (columns do not add up, each figure is its own median):

| | from the start | fighters | large ships |
|---|---:|---:|---:|
| Frames flown | 7,330 | 2,704 | 841 |
| Craft drawn in the view | 1 / 7 / 14 | 2 / 6 / 13 | 2 / 5 / 11 |
| Meshes transformed | 9 / 42 / 132 | 17 / 47 / 111 | 28 / 55 / 97 |
| Vertices | 138 / 396 / 1,357 | 210 / 594 / 1,158 | 243 / 582 / 1,046 |
| Faces tested | 95 / 250 / 837 | 139 / 323 / 745 | 150 / 356 / 657 |
| Faces that show | 41 / 114 / 242 | 48 / 162 / 265 | 51 / 126 / 256 |
| Edges | 75 / 193 / 489 | 93 / 254 / 564 | 110 / 286 / 505 |
| Sprites | 7 / 13 / 29 | 7 / 12 / 17 | 7 / 12 / 14 |
| Stars | 78 / 135 / 166 | 74 / 140 / 163 | 83 / 134 / 164 |
| Runs | 297 / 705 / 1,947 | 357 / 769 / 2,074 | 492 / 1,401 / 2,367 |
| Pixels | 3,052 / 10,751 / 35,652 | 3,492 / 11,895 / 35,652 | 6,138 / 34,049 / 36,905 |
| of them space, erasing | 2,008 / 8,137 / 34,141 | 2,533 / 10,207 / 34,018 | 2,902 / 13,777 / 34,703 |
| ships and their parts | 390 / 2,059 / 35,124 | 440 / 1,574 / 33,338 | 449 / 32,259 / 36,726 |
| Gouraud among these | 265 / 1,338 / 35,124 | 294 / 933 / 10,508 | 286 / 27,329 / 35,394 |

- **Runs are short.** Near fighters 46 % of the models' runs are one pixel long and 84 % at most four. Near large ships 36 % of the
  pixels are in runs of more than 64.
- The window of the cockpits recorded is 33,000 to 35,000 pixels. The 414 frames after the ship was lost, seen from outside
  on all 60,480 pixels, are checked but not counted.
- **The timer runs at 250 Hz** (249.87 measured, the counter `0xFB650` read while the game was held). The game
  converts with 236 ticks a second (`0x562B8`), so its clock is 6 % fast.
- The frame rates in the recordings (19 to 59 a second) are those of DOSBox at 25,000 cycles with the hooks in place, not of a PC.

**Objects:** 120 records of 0x58 bytes at `0xE38BC`: +3 kind (0 fighter, 4 large ship), +4 type (0 free), +6 position, three i32,
+0x1E angles, +0x33 side, +0x54 pointer to the rest, there at +0xE the place in the view. Player `0xEB160`, target
`0xEB16A`, camera's object `0xE2D98` (0xFFFF outside). Input is taken in `0x5C440`, right after `0x22DF0`:
stick x `0xEB6D2`, y `0xEB6CE`, buttons `0xEB6DE`, key `0xEB6E8`.

## SHIP

**RESOLVED for header, trees, components, meshes, vertices, faces and face BSP.** `python work/ship.py audit`:
234 records of `RES320`, `RES640` and `RESOURCE`, 7,995 meshes, 45,213 faces; every index in range,
face data without gaps, every face BSP with each face once. In the 78 models of `RES320` the box of
the vertices of the finest meshes is the header's box, to the unit.

Offsets in the payload:

| Offset | Content |
|---|---|
| 0x10 | i32 largest distance |
| 0x14 | box, six i16 |
| 0x20, 0x21 | u8 components (1 to 39), levels (1 to 5) |
| 0x22 | shift of the scale, 0 or 2 |
| 0x24 | a level: u16 offset of its tree from here, i32 distance; the farthest first |
| then | 64 bytes a component |

- **Tree**, at its offset + 2: 16 bytes a node, normal, point, u16 child A, u16 child B (offsets from the
  tree's start). A = 0 is a leaf, B its component.
- **Component:** +0 class, +0x0C largest distance, +0x2C u16 offset of its meshes, +0x32 and +0x34 what a moving
  part turns about, +0x36 its middle. A mesh in that list: i32 distance, u16 offset from here; the finest first,
  the last with 0x7FFFFFFF.
- **Mesh:** u8 kind (0x83 with a face BSP, 0x81 without), reference flag, vertices, edges, faces; a colour for
  each face; box; vertices, then their normals, three i16 each; faces {normal, i16 offset of its data from here};
  face data; face BSP, 3 bytes a face; marks, a count and 3 bytes each.
- **Face data**, 2n + 4 bytes: flags (bits 0 to 5 n, 0x40 Gouraud, 0x80 two-sided), n times vertex and edge, the first vertex again,
  a byte, the second vertex again, which marks at that corner need ([flight.md](functions/flight.md#marks); in every face of all
  records, `ship.py audit`). ~~"two bytes, then vertex and edge in turn, and the first vertex again"~~ (before 2026-12-30) cut the same bytes
  so that the polygon began at its second vertex. A line (n = 2) is {flags, u16 width, vertex, vertex, edge}.

Corrected 2026-12-30: `LFD.md` §6c said vertices "are **not** stored as one flat `i16` triple array in model
space". They are, for each mesh. The scan had missed them because of the `0x7Fxx` words.

| Finest level | Components | Vertices | Edges | Faces |
|---|---|---|---|---|
| TIEFTR | 3 | 55 | 90 | 45 |
| SHUTTLE | 7 | 69 | 109 | 48 |
| XWING | 5 | 130 | 191 | 87 |
| CORV | 8 | 176 | 259 | 99 |
| ISD | 39 | 406 | 563 | 249 |
| median of 78 | 6.5 | 103 | 188 | 79.5 |

## Open

- ~~`0x1BBF4`; the use of the shift; the marks; moving parts; `0x5A050` for objects from 0x5000 on.~~ **RESOLVED 2026-12-30**,
  [functions/flight.md](functions/flight.md). What is left is listed there under Unproven.
- ~~How many objects, faces and pixels a real frame has; the timer's rate in flight~~ **RESOLVED 2026-12-30**, [In flight](#in-flight).
- ~~640×480 was not recorded~~ It is, 2026-12-31: 313 pictures of 12 missions on the reference PC (`translate/record.py`), and the JavaScript and the Falcon agree with them. Views other than the cockpit's front and the one from outside
  are compared in random flights (`translate/picture.py`).
