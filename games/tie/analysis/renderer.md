# The 3D flight renderer

2026-12-30. **PARTIALLY RESOLVED: read from the code, never run or traced.** Exceptions are marked:
the [`SHIP`](#ship) layout is checked against every record. Link addresses in `Z_TIE__.EXE`.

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
- Between meshes `0x64720` compares part, order and boxes, and last does an exact test (`0x1BBF4`, only skimmed).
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
- Lines are thin polygons. Sprites are turned and scaled into a buffer (`0x48530`) and then go through the
  same edges and spans. The cockpit is drawn once; its mask (`0x44008`) keeps the 3D view off it.
- A star is a dot, set only where the picture still has a background colour.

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
- **Face data**, 2n + 4 bytes: flags (bits 0 to 5 n, 0x40 Gouraud, 0x80 two-sided), two bytes, then vertex and
  edge in turn, and the first vertex again. A line (n = 2) is {flags, u16 width, vertex, vertex, edge}.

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

- `0x1BBF4`; the use of the shift; the marks; moving parts; `0x5A050` for objects from 0x5000 on.
- How many objects, faces and pixels a real frame has. That needs a trace of the running game
  (`work/dos_oracle.py` can do it) and decides whether transform or fill costs more.
- Which rate the game's timer has in flight. In the films it is 250 a second.
