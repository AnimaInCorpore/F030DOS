# The flight view

Updated 2026-12-31. DOS image and addresses as in [film.md](film.md): `Z_TIE__.EXE`, link addresses. The
overview is [renderer.md](../renderer.md).

| | Source | Checked by |
|---|---|---|
| Reference | [`browser/tie-flight.js`](../../browser/tie-flight.js) | `node work/flight_check.mjs` against recorded flights of DOS |
| Falcon, in the game | [`film/flight.s`](../../src/target/falcon/film/flight.s), [`flight.asm`](../../src/target/falcon/film/flight.asm) and more, 256 colours: [Scene](#scene) | `python work/falcon_flight.py check` against DOS: 1,314 of 1,315 frames |
| 16-bit trial, DSP | [`flight/flight.asm`](../../src/target/falcon/flight/flight.asm): from the meshes to the runs, [DSP](#dsp) | `python work/flight16_dsp.py check` against the reference: 266 of 266 frames |
| 16-bit trial, 68030 | [`flight/objects.s`](../../src/target/falcon/flight/objects.s) and more find what is seen, [`scene.s`](../../src/target/falcon/flight/scene.s) sends and fills: [68030](#68030) | `python work/falcon_flight16.py check`: the same frames on the whole machine |

**Slice:** `0x56574`, the main view of a frame at 320×200, from the camera to the stars: the cockpit's front view
and the view from outside. **Status:** in every frame that was recorded with its memory the reference takes the same steps as DOS
with the same values and leaves the same 64,000 pixels; the numbers are under [Evidence](#evidence). What no recorded
frame reaches, and what is refused, is under [Unproven](#unproven).

## Evidence

`python work/dos_flight.py record MISSION --memory N` keeps the machine's whole memory at `0x5657A` in every Nth
frame. The reference draws in that memory, so it starts from exactly what DOS had, stale tables included.
`node work/flight_check.mjs` compares, in order and with their values:

| Step | Where in DOS | Compared |
|---|---|---|
| craft, model near enough | `0x56C06`, `0x1B1AF` | object; surface, depth |
| component looked at | `0x1B42F` | order |
| mesh transformed, mesh that shows | `0x1DDEC`, `0x1DFE5` | object, component, vertices, faces, edges, depth; faces that show |
| division | `0x5ACC4`, `0x5AD60` | order |
| face, line, new edge | `0x59278`, `0x1F328`, `0x593F0` | corners; order |
| picture | `0x486F8`, `0x497A2` | seven of its corners' coordinates; where it begins |
| run of pixels | `0x640A8` | line, from, to, surface, address |
| its colour | `0x6452E`, `0x64481`, `0x644CE` | colour, or shade, step, ramp and error |
| stars | `0x4E39E` | how many |

**Result, 2026-12-30:** 47 flights in 32 missions, 1,315 frames with their own memory, **all of them the same in every step and in all
64,000 pixels**. Four of the flights keep every frame (243), the others every tenth. The flights:

- eight missions from the start, near fighters or near a large ship, 19 flights: `b1m1fm`, `b2m3iw`, `b4m4im`, `b7m4dw`, `b8m6dm`,
  `b10m5mm`, `b13m8aw`, `hd3m`;
- `--memory 1`: `b10m5mm --close ships`, `b13m8aw --close ships`, `b8m6dm --close fighters`, `b2m3iw`;
- 24 more missions, most with `--missiles`: `b1m2fm` `b1m3bm` `b1m5gm` `b2m1fw` `b3m1bm` `b3m2bm` `b3m4gm` `b4m2bm` `b5m2gw` `b5m4aw` `b6m1aw`
  `b6m3gw` `b7m1am` `b8m2dm` `b9m1dw` `b9m4dw` `b10m4mm` `b11m1mw` `b12m1am` `b12m3gm` `b12m7mm` `b13m1mm` `b13m6aw` `train`.

Each group found faults that the one before had not: the last one an explosion's size, a line painted behind the eye and the star in the corner. So the next
missions may find more.

The 9,504 frames between two kept memories are drawn as well, 9,183 of them the same: they get the recorded state `0xE2D8C` to `0xEB800` and DOS's
picture before, and are compared inside the cockpit's window. They are a hint, not the proof, because what lies
outside that state is not theirs: the size of the window after a change of the view, and points that DOS left
from the frame before ([Turned pictures](#turned)). The flights with every frame's memory show it: such frames are the same there.

`work/dos_flight.py check` draws each frame from its runs alone. In all 47 flights no pixel of a run is wrong. Nine pixels elsewhere are not explained by its own
rules: three are a run of a [picture without lines](#turned), six lie in a gap of the cockpit of `b5m4aw`, change once and stay (an instrument,
inferred).

**The recorder had to be corrected for this.** Its hooks used the game's stack, and the game reads a word there that it never
set ([Models](#models)). Since 2026-12-30 they have their own.

## Frame

`0x56574`. Camera; pools emptied; planets; objects 0 to 0x6F, and to 0x77 if `[0xEB776]`; 64 shots; the list of
pictures from the farthest, then the target's frame; the scan; the stars. By an object's kind, `+3`: up to 5 a craft,
6 and 7 a thing of one mesh, 0xB and 0xD a picture or a part of a model. A shot shows with `+0` from 8 to 0xB;
its angles are bytes, and types 0x64 to 0x69 tumble by the frame's ticks.

**Reference:** `draw`. **Difference:** the simulation and what the game does between the views are not here. The state that the
frame leaves in the tables of the game's memory is written back as DOS does; the pools for the frame itself are
variables. Refused: `[0xEB6C4]` or `[0xEB6B2]` (another kind of view), `[0xE2DB4]` or `[0xE2DB8]` with the camera on a ship
(a camera behind it), `[0xEB75D]` or `[0xEB29C]` (another kind of flight), objects of kind 0xE (`0x29088`).

## Arithmetic

- **Vector product**, inline everywhere: three 16×16 products added in 32 bits, held to ±0x3FFF0000 from ±0x40000000 on, `sar 15`.
  The sum may wrap before it is held.
- `imul`, `shrd 15`: a 32-bit value by a 1.15 one, each product cut by itself.
- `0x31F68`: a 32-bit value by a 16-bit fraction, rounded; 0xFFFF is 1. `0x31EE0`: a·b/c with 64 bits between, 0x7FFFFFFF on overflow.
- `0x15AF0`: a length as the longest side and a quarter of the two others.

**Reference:** `dot`, `far15`, `part16`, `muldiv`, `distance`. **Difference:** none.

## Angles

A turn is 0x10000. `0x5BBE0` interpolates half a turn of a sine, 512 steps, in 0 to 0xFFFF. `0x5BBE8`, `0x5BC58`, `0x5BEA4` halve
it to 1.15, `r >> 1 & (r | 0xFFFE)`: the result is odd only if the raw value was odd too. **Turned pictures use the raw value.**
`0x5C2C0` divides the short side by the long one and looks up the angle; equal sides, also 0 and 0, give 45°. `0x5C258`
adds the length, `0x5C3B4` the quadrant, `0x5C0BC` makes two angles and a distance of a place.

**Reference:** `arch`, `wave`, `sin`, `cos`, `corner`, `atan`, `angles`. The tables are read from the game's memory. **Difference:** none.

## Rotation

`0x263AC` makes an object's axes from two angles, `0x264DC` turns them by the roll, with `0x287F4`, a rotation about any axis. The
rows are right, −front, up. An object keeps its matrix at `+0x42`; `+0x40` says that it must be made again.
`0x265F8` turns the axes into the view, and the light into the model.

**Reference:** `turning`, `turn`, `heading`, `rolled`, `orient`, `seen`. **Difference:** none.

## Camera

`0x26140`: the ship's matrix with front and up turned round, then tilt `[0xE2DA2]` and pan `[0xE2DA4]`. The eye is the ship's
place and `[0xEB25A]`… for the player's own. With `[0xE2D98]` 0xFFFF it is a place in space that looks at
`[0xEB158]`. `0x59D20`, `0x59D68`, `0x59DB0` turn a place into the view.

**Reference:** `look`, `across`. **Difference:** none.

## Objects

`0x196C0` gives a place: 32 bits for an object, 16 bits × 256 for a shot (from 0x3800 on); from 0x8000 on it is a point of the
mission, refused. `0x56C06` for a craft: its place in the view goes into its record (`+0x54`, `+0x0E`), then distance and a pyramid
of 90° with the type's radius (`0xCBBC8 + 22·type`). `0x57518`, `0x575E4`, `0x576E4` do the same for the rest. `0x56D1E` takes a thing's
mesh from `0xCCEE8`, else the first component of its model.

**Reference:** `place`, `toView`, `inView`, `craft`, `thing`. **Difference:** none.

## Models

`0x8BA84` finds a resource, `0x1AF50` a type's header and components. `0x1B12C`: the header's largest distance; the
component tree for the distance; the eye in the model's space, halved together until it fits 16 bits. `0x1B414` walks the
tree, nearest child first, and lists the components that are near enough. `0x1B690` draws them in that order.
`0x1AFF0`, `0x1B0A8` take a component's mesh by the distance of its middle. `[0xEB730]` 1 takes the next coarser one unless it is the
last or has few faces, −1 the one for half the distance.

**An engine's glow (component kind 3) is turned by a word that DOS never sets.** `0x1B690` works the angle out once, if
`[esp+0xC]` is 0. Nothing writes that word before; it holds what `0x1B414` has left on the stack: the EBX that its last
call from the top level saved, there the low half of the plane's y times the eye's. If it is not 0 the angle is what the caller
had in EDI, the eye's third coordinate. Each further glow of the ship adds the roll again. In the recordings all 18 glows take
the first way. The second is proven by eight frames recorded before the recorder's correction, whose hook had overwritten the word; that the
original takes it by itself is read, not seen.

**Reference:** `resource`, `model`, `meshFor`, `componentMesh`, `tree`, `ship`, `components`. **Difference:** none. A model of one component with
a glow is refused, because the word is older there.

**For the Falcon:** the glow's angle has no meaning when the word is not 0. A port may always work it out.

## Colours

`0x1D480` copies one of three sets of 16 bytes to `0xC19EC` by the object's `+0x34`: the marks of a squadron.
A target's colours go through `0xC1BEB` and `0xC1C13`, its aimed-at part takes the third column.

**Reference:** `colourSet`, `light`. **Difference:** none.

## Moving parts

`0x2759C`. A component's `+0x32` leads to a point and an axis; the angle is a byte in the object's record, `+0x1CA +
component`. The model's axes and the light are turned about the axis, and the place by the point less the turned point,
scaled by the header's shift. `0x28100` puts all back.

**Reference:** `movePart`, `restorePart`. **Difference:** none. The branch for `[0xEB29C]` is not reached.

## Projection

`0x5ACC4`, `0x5AD60`: (|v|·2^n + half) / z in 64 by 32 bits, the sign afterwards; `[0xEB771]` n is 8 at 320 columns. y
times `[0xEB72C]` / 65536. An overflow gives 0x7FFFFF00.

**Reference:** `divide`, `projectX`, `projectY`, `project`. **Difference:** none.

## Vertices

`0x59DF8`: nine products, the sum `sar 16`, plus the place. `0x5A050` for objects from 0x5000 on, whose models are four times
finer: `sar 14`. That is the shift that [renderer.md](../renderer.md) had open.

**Reference:** `transform`. **Difference:** none; DOS keeps the products of repeated coordinates, the reference does not.

## Box

`0x5A2A8`, `0x5A458`, `0x5A608`, `0x5A7F4`: the least and the most of the mesh's box along each axis of the view, before a vertex is
touched. Behind the eye or outside the pyramid: the mesh is left out. The same in the world, in units of 32, for the
[order](#order).

**Reference:** `reach`. **Difference:** none.

## Mesh

`0x1D61B`. Kinds 0x80 to 0x83; bit 0 has light, 0x82 and 0x83 a face BSP; 0x40 and 0x41 are lines alone. A record in the pool
`[0xEAC64]`: box, object, component, faces, the line in which each face was open last, colour and number of each face.
0xC000 bytes and 0x7E surfaces at most; what does not fit is left out. The first use of a mesh replaces the coordinates
`0x7Fxx` in the game's memory.

**Reference:** `mesh`, `strokes`. **Difference:** none. Kind 0xFF, polygons of their own (`0x1D71C`), is refused.

## Faces

A face shows if the eye is in front of it (`0x1E674`), or if it has two sides (flag 0x80); then with the light turned round. In
the picture at all: [Edges](#edges). `0x1E388` numbers those that show through the BSP from the nearest on, else in the file's order.
**The number decides**: of the open faces of a mesh the lowest is seen.

**Reference:** `front`, `face`, `byTree`. **Difference:** none.

## Light

`0x1E7E4`. Without flag 0x40: normal · light, `sar 11`, one of 16 shades of the colour's row at `0xC191B`. With it the
vertices' normals (`0x1E961`), kept for the mesh; the colour is one of the ramps from `0xC191C`. A colour from 0x40 on is
filled, below it a ramp is drawn.

**Reference:** `light`, `lightVertex`. **Difference:** none.

## Lights

`0x57158`: up to eight explosions (kind 0xD) near a craft, in the model's units, with a power by type and state.
Only vertices take them: power · (1 + cosine) / 2 / distance², added to the light and held at 0x7FFF.

**Reference:** `lamps`, `lightVertex`. **Difference:** none.

## Near clip

`0x5B090` cuts an edge at z = 0. The fraction has 16 bits after both values were halved to fit; x and y there are multiplied
by the focal length and held. **When the cut is the first to ask for a vertex's light, it takes the normal's
words without their signs**; the wrong light stays for the mesh. `0x59698` closes a face along the eye's plane with an edge that is
free, `0x59A78` finds one.

**Reference:** `clip`, `cut`, `between`, `spread`, `atPlane`, `close`, `freeEdge`. **Difference:** none.

## Edges

`0x5B658`: each edge once for a mesh: its points, height and width, and where it lies. A face goes when all its edges
are on the left, or all are above, below, level or on the right. Edges above and below the picture, and level ones, are not traced.
`0x5B578` lets a face pass that reaches behind the eye. `0x59278` traces the new edges of a face; one that was traced for another face gets this
face's number as its second.

**Reference:** `inSight`, `edgesOf`, `segment`, `polygon`. **Difference:** none.

## Edge records

`0x58267` and in every tracer: count, surface, face, second face, pointer to its points. The points, 8 bytes each, are x in 24.8 and light, one a line, in the pool
`[0xEBF0C]`. New ones go before the others of their first line. `0x5818C` is the upright one.

**Reference:** `record`, `point`, `upright`. **Difference:** none. The points are in the game's own pool, because DOS sometimes reads old ones there.

## Tracing

`0x59AC0`, `0x59BB0`, `0x58B08`, `0x58D4C` begin in the picture, from the end that is in it or above it. Steep edges (`0x58238` and
three more) count lines a column in 24.8 and have x in whole pixels; the others (`0x58778` and three more) add columns a
line. The border is height / 2 against width; at exactly 2 to 1 it is steep. `0x59442`: the light's step from line to line, halved
before the division and doubled after it, so always even.

**Reference:** `trace`, `steep`, `level45`, `traceEdge`, `over`, `lightStep`. **Difference:** none.

## Lines

`0x1F328`, a face of two points: width · scale / depth + 1. `0x1C6D0` makes a surface of its edges: two traced and, for a flat line,
two upright. **The light of a steep line's second edge starts from half the width** (`0x1D34C` takes the wrong register), so a bright
line fades to dark across. `0x1D81C` draws a mesh of lines in one colour each, surfaces from 0x80 on.

**Reference:** `stroke`, `strokes`, `thin`, `thinStep`, `freeSurface`. **Difference:** none.

## Marks

What is painted on a face: `0x1EC68`. A list of polygons and lines, surfaces from 0xF0 on; a corner lies at
a vertex and so many 32nds along the two edges there. Near the eye they are placed in space, else in the
picture. A line with both ends behind the eye has no points and leaves nothing. 0xFF and a distance: the rest only nearer than that. `0x633E6`: at such an edge the face's colour in the mesh's
record is exchanged for the mark's; a mark that runs out of the window on the right is open at the line's end, and `0x631D5` puts the face's colour back there. `0x5ABF8` to `0x5AE30`, `0x58F4C` draw a polygon of its own.

**A face's list goes on behind the corner that closes it** (found with the Tech Room, 2026-12-30): the first vertex again, a byte, the second vertex again. A mark
names a corner by its place in that list, and one at the closing corner goes towards the entry behind it. That entry was taken for a pad before.

**Reference:** `markings`, `markInSpace`, `markInPicture`, `mark`, `closeMarks`, `freePolygon`. **Difference:** none.

## Outline

The cockpit is a list of stretches for each line, `[0xCDDE6]`: a signed first byte, open or covered, then lengths; 0 and a byte add 0xFF, 0, 0 and a
byte 0x1FF. Decoded in nine places of the scan.

**Reference:** `stretch`, `nextStretch`. **Difference:** none.

## Scan

`0x626C0`. For each line: edges that end go, a bubble sort of the rest by x, the new ones after those at the same place (`0x627F1`).
Space on the left is erased from where the last picture's first edge was, `[0xCDDF0]`, on the right up to `[0xCDDF4]`.
At an edge (`0x633DC`) a face of its surface opens or closes; if the lowest open face changes, the run up to here
is drawn. A surface that opens is compared with the first one (`0x63E78`); when the first one ends, the best of
those below is searched (`0x63CD0`). While the cockpit covers the line the first may stay unknown.

**Reference:** `scan`, `rest`, `advance`, `meet`, `leave`, `enter`, `take`. **Difference:** none.

## Runs

`0x64088`. No surface: the colour of space `[0xC5504]`, or, if that is 0, a copy of the back buffer; the same for
colour 0. A ramp: shade at the run's edge and at its partner, the next edge with the same face; the step is one
division by their distance. (shade + error) `sar 11` is the pixel, the 11 bits below go on. The error starts from the line's lowest bit: a
pattern of two lines. The 17th shade is the 16th.

**Reference:** `paint`. **Difference:** none.

## Order

`0x64720`, which of two surfaces is in front. Two components of one object: the one drawn first. Two objects: the boxes, apart along an axis
with the eye beside one; else `0x1BBF4`. **`0x1BBF4` is the exact test that was open in [renderer.md](../renderer.md):** it takes the
larger object's face that is open here, and asks whether the smaller object's middle and the eye are on the same side
of its plane. Same side: the smaller one is in front. A picture or a line of its own (0x80 on) is a point against the box; of two of them the
later one is in front.

**Reference:** `under`, `nearer`, `byPlane`. **Difference:** none. Docked or carried objects have a rule of their own, read but not reached; the order of
parts of two targets is refused.

## Sprites

`0x106BC` keeps 32 at most, more are lost. `0x10720` sorts them by depth with a bubble sort; the farthest is drawn first. `0x10390`: an object's
state gives a picture (from 0x8000 on), a component of its model (a part that broke off is type 0x59), or nothing (from 0xFF00 on);
`0x54710` the same for a shot. The angle is that of the model's axis that lies more across the view.
Size: the type's radius × 256 / depth, 0x400 at most; an object's `+5` scales it, in quarters up to 3, from 4 on in quarters and one more.

**Reference:** `sprite`, `turned`, `pictureOf`, `shot`, `pictures`, `picture`. **Difference:** none.

## Turned

**Every picture, planets and galaxies too, goes this way:** `0x48530` turns and scales it into the back buffer `[0xD4C0C]`, `0x486F8` makes a surface
of colour 0 of it, whose runs copy the back buffer. The correction of 2026-12-30 in renderer.md, that galaxies are set on the screen directly,
was wrong; it took these copies for something else because the runs' colour is 0.

`0x48D88` makes a table of one turned line, a point for each column or, when steep, for each line of the view; kept
while the angle stays. `0x4977C` and eight copies of its loop, one for each direction, put the picture's runs along it, moved by a line
each time; so there are no divisions for a pixel, and a picture that grows repeats lines and columns.
`0x486F8` looks for pixels that are set, colour below 0x40, two around the corners: a left and a right edge for the whole picture
and a pair for each further gap in a line. What it finds it translates through the picture's 0x40 colours, so that it is not found again.

**A picture that lies outside but for its border has no lines**; its two long edges are records of 0 points then, whose
count runs below 0. They read whatever is in the pool there until the picture's end.

**Reference:** `wayOf`, `spot`, `image`, `copyTurned`, `outline`. **Difference:** DOS keeps account of which part of a line is in the view;
the reference looks at each point. The same pixels, also the last one that DOS leaves out.

**On the Falcon** (`fl_copy_turned` in `sprites.s`, 2027-01-02) a picture's runs are unpacked once into a store of 160 KB, a byte a point, and stay there. A run ends at the sum of the lengths before it times the size, so a point's way to its source is the same in all lines of a
picture: one table for each picture drawn serves them all, and the pixels are still DOS's.

## Target

`0x603EC`. The target too far to be seen well gets a small frame of four upright edges, `0x447F8`, colour 0xCE. None is drawn
with `[0xEB6C4]` set, at the map and at the recorder's desk (the reference refuses those views, the Falcon draws them).

**Reference:** `pointer`, `frame`. **Difference:** none. Refused if the player's object is not the one the camera sits in.

## Space

`0x11C90`: 125 cells and 16 steps along each axis of the view, then planets and galaxies from a list for each side of the cube round the
eye. `0x4D9F8`: 768 stars on three planes, each in a cell; those behind are mirrored. A star is set only where the picture has a
colour from space's on; the last picture's stars that are not set again get the colour of space. The star at 0, 0 never does: DOS looks its place, 0, up in a table
whose empty entries are 0.

**Reference:** `sky`, `planet`, `stars`. **Difference:** none.

## Scene

The Falcon's version: `flight.s` (camera, objects, components, light, order between parts), `space.s` (planets, stars), `sprites.s` (turned pictures, the target's
frame), `fview.s` (the DSP and the page) and `flight.asm` (everything from the vertices to the planes). How the work is split and what it costs:
[dsp-3d.md](../dsp-3d.md#scene). `work/falcon_flight.py check` puts the memory of each recorded frame into the port and compares the page with DOS's:
1,314 of 1,315 are the same.

| | The original | The port | Difference |
|---|---|---|---|
| A flat picture without lines | shows where its edges are read from: memory that is another picture's | has none | the 318 pixels of `b11m1mw-ships-missiles-mem10`, frame 100. Not repeated: it is what lies in memory by chance |
| Edges at the same place on a line | in the order in which they were made | the same, but in a picture that is made in parts the first line of a part begins anew | 2 pixels in one of 1,315 frames when all are made in two parts on purpose; none seen otherwise |
| Points far to the side | 32 bits, and they run over | held at 2²² and 2²³; lengths from 2²³ on halved; x beyond ±32,767 clamped | none in the recordings |
| What one mesh leaves to the next | DOS does not clear some numbers between two meshes, and they decide pixels | the same. In a picture made in parts, the first part sees every mesh and keeps these numbers in a table for the later ones, which leave out meshes without a line in them | none, also when every picture is made in three parts or more on purpose |
| `0x6F` single surfaces, the pool of 48 KB, the marks' pool | at the limit a mesh is left out | the same for meshes; the marks' pool is not counted | none in the recordings |
| A turned picture's points | tables of a line's places, `0x48D88` | the same places as a product | none in the recordings |
| The last picture's stars | put out one by one from a list | the page has its own list of groups that are not empty | none. But the original does not put out a star on the display's first pixel: an empty entry of its table is 0, too. The port keeps that star (`FL_STUCK`) |
| A star over pixels of colour `$FB` and more | shows, because these count as empty space | the same | none |
| What it cannot prove | | is left out, and `FL_REFUSED` says which case | see below; nothing in the recordings is refused |

`FL_REFUSED`: 1 to 7 cases of `flight.s` (another view, another kind of object, order between parts), 8 the picture's list is full, 9 the target's frame for a
player who is somewhere else, 10 a mesh of free polygons, 12 a mesh with more points or edges than the DSP has room for.

## DSP

**This part and [the next](#68030) are about the 16-bit trial**, a second version (`src/target/falcon/flight/`). The game uses the one under [Scene](#scene).

**Target artefact** in its form; each routine names its place in the original. **RESOLVED** in Hatari for the main view: all 266 frames of the eight recordings
with memory that are on this machine. The recordings are local evidence and are not in the repository.

| From the 68030 | |
|---|---|
| once | 512 words with `Dsp_ExecBoot`, the rest of the program, 64 ramps of 32 colours, 256 colours |
| when they change | the ramps' bytes, the colours of an object, the cockpit's outline |
| a mesh | places, normals, faces, corners, tree and marks as pairs of 24-bit words with every address worked out: `compile` in `work/flight16_dsp.mjs`. It stays in the DSP while it is wanted |
| a frame | `frame` with the room for records of edges, then in DOS's order `new_object`, `new_part`, `explosions`, `mesh`, `lines`, `picture`, `posts`, and `scan`; then `stars` |

| To the 68030 | |
|---|---|
| a run | its place and how many pieces, then pixels and colour of each piece; no pieces: so many pixels of the back buffer |
| a question | object, component and open face of two surfaces whose boxes meet: `0x1BBF4` needs the 68030's object table. In one of 266 frames, twice |
| after `stars` | the last star first: brightness and place of each that is in the view, then an end |
| at the end | how far the records went. Or at once, instead of a picture: they had no room, the frame again |

- **Program:** 491 words in the internal memory, 3,921 outside, of them the stars in `P:$7DA0`-`$7E9D`; `X:$3EA9` with TOS's loader stays as it is. The stack of the machine is ten deep.
- **Check alone:** `work/pc/flight16.c` runs it in Hatari's DSP core and compares every pixel and the borders `[0xCDDF0]`, `[0xCDDF4]` afterwards; no pixel comes twice; it has as many
  edges as the reference. Every 50th frame first gets half the room for its edges and has to say so.

**Differences** from DOS, all of them:

| | DOS | here |
|---|---|---|
| shade | 16 a ramp, with an error that is carried along the line and starts from the line's lowest bit | the nearest of 32, half a shade apart, no error. 0 to 3.4 % of a flight's shaded pixels are one of these 32 beside the reference's value, because the step is a 24-bit number |
| numbers | 32 bits | 24, light and boxes × 256, places held to 22 bits. In the reference these limits change no pixel of the 266 frames |
| a picture without lines in the view | two edges without lines, whose places are those of whatever comes next; they show space where there is space and move the borders | left out |
| room | pools of its own size, what does not fit is lost | 110 vertices and 127 edges a mesh, 640 edges, 80 meshes, 72 lines and pictures, 416 face slots, 400 marks. The recorded frames stay below; the edges are asked for again, more of the others is **unproven** |

## 68030

**RESOLVED** in Hatari for the same 266 frames: from the game's state alone every pixel and every star is as in the reference, by the ledger above. The routines name their places
in DOS; the files in `src/target/falcon/flight/`:

| | |
|---|---|
| `objects.s` | a frame: camera, missiles, objects, shots, lights, choice of the model, components, sprites, moving parts, the target's frame |
| `axes.s`, `../turn.s` | sine, cosine, rotation, projection and its divisions; `turn.s` is shared with the Tech Room |
| `order.s` | which of two open faces is nearer: `0x1BBF4`, asked by the DSP |
| `picture.s` | sky, planets, sprites: turned into the back buffer, edges and gaps |
| `stars.s` | what the DSP needs for them, and painting |
| `model.s` | at the beginning of a mission: models and meshes from `SHIP`, with every address worked out for place 0 and a list of what has to be moved |
| `host.s` | where a mesh goes in the DSP, and what is sent |
| `defs.s`, `vars.s` | the game's structures, at DOS's offsets but with the 68030's order of bytes; the tables |
| `trial.s` | the test: `work/flight_world.mjs` takes the state out of a recording, `work/falcon_flight16.py` compares |

**Differences** from DOS, all of them:

| | DOS | here |
|---|---|---|
| turned pictures | runs go into the back buffer, then `0x486F8` looks for painted pixels, line by line, and translates them | the runs carry their final 16-bit colour, 0 is nothing; stretches that are painted are noted while they are painted. The back buffer is never cleared nor searched |
| models | picked up from a pool while flying | all of the mission are made at its beginning; four times finer ones at their first use |
| stars | painted in order, each over space or a star; old ones are searched for | the last one first, over space only, which gives the same picture. Each of two pages has its list of stars |
| room | pools of its own size | the picture's gaps are never used twice in a frame. What has no room is left out and counted (`refused`), 0 in the recorded frames |

## Unproven

**The 16-bit trial, the 68030's part:** a real Falcon; an object of kind 0xE (`0x29088`) and a shot whose state is a mesh, which are left out and counted as `refused`; types from 0xA0 on, whose table has not been
read. Two pages in turn and taking the old stars away: the test paints each page anew.

**The 16-bit trial, the DSP's part:** a real Falcon; frames that need more room than the table above; what the reference refuses; the target's display, whose window has another size.

**Refused by the reference**, `not proven: …`: the kinds of view and flight under [Frame](#frame); kind 0xE objects; meshes of kind 0xFF; a shot whose state is a mesh; a part of a part; a mission point as a place; an edge measured before; an upright edge
above the picture; the order of parts of two targets; a glow on a model of one component.

**In the reference as read, but reached by no recorded frame** (measured with Node's coverage, `NODE_V8_COVERAGE`):

- a shot drawn as a picture, and the tumbling types 0x64 to 0x69;
- meshes without light of their own (kinds 0x80, 0x82, 0x40);
- `[0xEB730]` 1, the coarser detail;
- an object that is `[0xEB724]`, and the parts that share the aimed-at part's number when that is 1;
- in the exact test: docked and carried objects, a moved part as the open face, a coordinate `0x7Fxx`;
- surface 0x80, which nothing in this view makes, and its rules in `0x63CD0`, `0x63E78`, `0x64720`;
- some orders in which an edge of two faces opens one and closes the other (`0x633DC`);
- a run without a partner, a target's frame round something that is no craft, a stretch of more than 0x1FE columns;
- products that overflow in `0x31EE0`.

**Not recorded:** ~~640×480,~~ the side and rear views, the map, the camera behind the ship, and the target's
display in the cockpit, which is drawn by the same code with another window. On the Falcon they are compared with the original in random flights
(`translate/picture.py`, 2026-12-31); 640×480 has recordings of its own, [below](#640).

## 640

**The same view in 640×480, 2026-12-31. RESOLVED** for the scope of the recordings: 313 pictures of 12 missions, made by `translate/record.py` on the reference PC in the format of `work/dos_flight.py`. The checks read them
with `BIG=1`.

| | |
|---|---|
| JavaScript (`work/flight_check.mjs`) | the same steps and pixels |
| the DSP's program alone (`work/flight_dsp.py`), also in 2 to 4 parts | 313 of 313 |
| the Falcon (`work/falcon_flight.py`) | 294 of 313 the same. 18 differ by a stray pixel, one more by three pixels that were left over |

- **The size** comes from `[EB14C]`, `[EB150]` and the window's own numbers. The projection shifts by 9 instead of 8 and has no factor for the height, as the pixels are square.
- **The cockpit's outline** ([Outline](#outline), `0x62A72`) is 640 columns wide, and some of the cockpits' end at column 641. DOS then writes one pixel at the beginning of the next line. The port stops at the line's end: the stray pixel is its only difference there. Nothing
  puts that pixel right in DOS either until something is drawn over it.
- **Memory:** lines, covered places and the cockpit's outline are larger; the DSP keeps two ends of the cockpit's holes in one long word (X the covered, Y the open one), and what does not fit makes the picture in parts, ~~up to four~~ up to five in the recordings (corrected 2027-01-02).
- **Points far to the side** need more than 24 bits before the division: the edges of the near plane are cut in 48.
- **Stars** end at line 447 in DOS with its window of 64 KB, see [translation.md](../translation.md#resolution).
- **Two faults of the port** that 320×200 had not shown: an outline's line without a pixel (`bfset` with the width 0 sets 32), and the flag that stars are due, set before the question was sent.
