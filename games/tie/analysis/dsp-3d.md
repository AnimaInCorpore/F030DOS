# What the DSP can do for the 3D view

2026-12-30, with the figures of [recorded flights](renderer.md#in-flight) since the same day. The flight has no Falcon code yet; the
Tech Room's ships do, first [on the 68030 alone](#what-the-68030-does-alone), now [on the DSP](#what-the-dsp-does-in-the-tech-room). Three kinds of statement are kept apart:
**measured** (by a script here or by a sibling port, in Hatari unless a real Falcon is named), **read** (from the
DOS code, [renderer.md](renderer.md)) and **inferred**.

**Answer (inferred):** the DSP should take everything between the model and the list of spans: transform, back
faces, light, projection, edges, hidden surfaces. The 68030 fills the spans, and the blitter helps only near large ships. That fits TIE Fighter better
than its textured siblings, because its faces have one colour or a ramp of 16 and no texture to fetch.

**What the recording changed:** the split holds, but the usual frame is not what a fill rate decides. In a fight a
frame has about 210 vertices, 139 faces to test and 357 runs, half of them for the 440 pixels of ships. **There the geometry is the work, and
that is the DSP's.** Only near a large ship do pixels decide, and there the Gouraud fill does.

## What the original asks for

Read: each visible pixel once, faces flat or Gouraud, no textures, stars as dots, sprites for effects, a cockpit
as a mask. Measured, `python work/ship.py cover` (mean of twelve directions, 320×200, box of the ship so many
pixels long):

| Front faces / pixels / runs | 30 | 80 | 160 | 300 |
|---|---|---|---|---|
| XWING | 46 / 164 / 71 | 46 / 1,188 / 229 | 47 / 5,110 / 508 | 47 / 18,549 / 857 |
| TIEFTR | 22 / 731 / 117 | 23 / 5,296 / 365 | 23 / 21,704 / 769 | 25 / 48,960 / 902 |
| ISD | 118 / 145 / 65 | 120 / 1,049 / 250 | 122 / 4,464 / 594 | 125 / 16,282 / 1,097 |

These are the finest meshes; the game takes coarser ones far away. **A distant ship costs vertices and faces, a near
one pixels.** An X-wing of 80 pixels has 130 vertices for 1,188 pixels.

What the DSP saves there (inferred): nine multiplications a vertex, a division pair, a dot product a face or normal and
the edge setup are what its parallel multiply-accumulate is made for. A 68030 without a coprocessor needs 28 to 44 cycles for each `muls.w`
or `muls.l`, so 130 vertices are about 2 ms in multiplications alone, for one ship of up to 120 objects.

### What a real frame has

**Measured** in 10,875 frames flown in the original, median / 95 % / most ([renderer.md](renderer.md#in-flight) has the full table):

| | fighters | large ships |
|---|---:|---:|
| Vertices | 210 / 594 / 1,158 | 243 / 582 / 1,046 |
| Faces that show | 48 / 162 / 265 | 51 / 126 / 256 |
| Runs | 357 / 769 / 2,074 | 492 / 1,401 / 2,367 |
| Pixels | 3,492 / 11,895 / 35,652 | 6,138 / 34,049 / 36,905 |
| of them erasing | 2,533 / 10,207 / 34,018 | 2,902 / 13,777 / 34,703 |
| of them ships | 440 / 1,574 / 33,338 | 449 / 32,259 / 36,726 |
| Gouraud among these | 294 / 933 / 10,508 | 286 / 27,329 / 35,394 |

What follows (inferred):

- **Short runs as pixels.** Near fighters 46 % of the models' runs are one pixel long, 84 % at most four. A span of four words costs
  more than such a run; the DSP should send place and colour.
- **The blitter only for long runs.** Near large ships 62 % of the models' pixels are in runs of more than 32, near fighters 10 %.
- **Gouraud in pieces.** In runs of more than 32 pixels a shade lasts 20 pixels on average (2,636,413 pixels, 134,499 shades). Filled piece by
  piece they cost nearly what a flat face does. That drops the error DOS carries along the line, so its look has to be judged.
- **Erase like the original**, only what the last frame covered: 2,533 pixels in the median instead of the 33,000 of the window. With two pages it is
  what the last two covered.
- **The target's display is a second scene.** It is small on the screen, but near fighters it has 32 of the 48 faces that show. It must be in the budget.

### What the 68030 does alone

**Measured** (Hatari, 16 MHz, VGA; [functions/tech.md](functions/tech.md#falcon)): the Tech Room draws one ship of the finest mesh in a window of 147×170,
all pixels as in DOS, without the DSP: 95 ms a picture as the mean of 66 ships, 173 for the TIE Fighter, 269 for a TIE Defender near the viewer. A profile of
the ships' part, earlier the same day (`ship.s`, `scan.s`; 83 ms then as the mean of random views):

| Part | Share |
|---|---:|
| vertices, faces, light, edges | about 40 % |
| the scan: which face is seen from where to where | 28 % |
| painting, flat and Gouraud | 10 % |
| the list of runs between the two | 5 % |

The rest is spread over marks, lines and loading of the caches. Turning the bytes into planes comes on top: 12 ms in the mean, 25 for a ship that fills the window.

What follows (inferred): **the split holds, and the scan belongs to the DSP as much as the geometry does.** Both are two thirds of the time, painting is a tenth. A
16-bit picture would save the planes, not more. The room is also the place to try the DSP program: one ship, no cockpit, and every picture can be compared with DOS.

### What the DSP does in the Tech Room

**Measured** (the same Hatari, the same window, 2026-12-30; [functions/tech.md](functions/tech.md#dsp)): the DSP draws the ship from the model to the planes, every picture
still as in DOS. A picture takes 28 ms instead of 95 in the mean of 66 ships, 51 instead of 175 for the TIE Fighter, 59 instead of 269 for the TIE Defender near the viewer.

| | |
|---|---:|
| the DSP for a picture, in the mean of 3,168 views, with sending | 19.7 ms |
| of it until the first line comes: vertices, faces, light, edges | 6.2 ms |
| the longest | 57.2 ms |
| the largest single part: a byte a pixel into planes | 17 % |
| the 68030 to take the lines, in the mean / near the viewer | 13 / 32 ms |

What follows (inferred):

- **The scan went to the DSP and stays there.** With it the 68030 gets finished pixels, not spans: nine words for sixteen pixels. Near a large ship the host port is then what costs most.
- **256 colours are possible without a chunky buffer on the 68030.** The DSP makes the planes a line at a time, for a sixth of its time.
- The flight's window is about twice as wide and has up to 120 objects. A model of the finest mesh takes 1,540 words of X and of Y in the median, 4,225 at most
  (C-3 Passenger Liner), of 5,812 that this program leaves free. Two to four ships fit together, not all of a mission: the coarser meshes have to be counted too.

### Scene

**The flight's view on the Falcon, 2026-12-31** (`src/target/falcon/film/flight.asm`, `flight.s`, `space.s`, `sprites.s`, `fview.s`; differences from DOS:
[functions/flight.md](functions/flight.md#scene)). It keeps the original's 256 colours and its window of up to 320×200: **1,314 of 1,315 recorded frames
are DOS's pixel for pixel**, drawn from the same memory; the other one is known.

| ms a picture, patched Hatari `c01bdebf…`, 68030 at 16 MHz, DSP at 32 | mean | median | 95 % | most |
|---|---:|---:|---:|---:|
| all of it | 89.7 | 70.0 | 225 | 529 |
| the camera, the window, new ramps | 5.3 | 2.4 | 12.8 | 50 |
| planets and galaxies | 16.1 | 12.7 | 34.7 | 56 |
| objects, their parts, which mesh; meshes to the DSP | 31.0 | 23.2 | 85 | 163 |
| explosions, bolts | 9.5 | 5.4 | 18.9 | 241 |
| waiting for the DSP | 6.2 | 0.1 | 39 | 295 |
| its lines onto the page, flat pictures and empty space behind them | 20.0 | 11.7 | 81 | 132 |
| stars | 1.3 | 1.2 | 2.0 | 2.6 |
| *the DSP alone, from the first word (`work/flight_dsp.py check`)* | *24.2* | *12.1* | *94* | *227* |

These are single frames from 47 recordings, most of them ten of the game's frames apart, so a mesh is less often still in the DSP than in a real flight. The game itself,
instruments and sound are not in it. Before the last round of work it was 130 ms in the mean and 98 in the median.

**Who does what.** The 68030 finds what there is to draw, which mesh of it and where, as the original does, and turns the flat pictures. The DSP does the rest:
vertices, near plane, faces, light, lamps, edges, marks, the scan with the cockpit's outline, the order between faces, runs, and a line at a time the words for the
eight planes; and it finds the stars before anything else is there to do. It has the scene's commands in a queue of 1,024 words that an interrupt fills, so the 68030
seldom waits for it. The program is 4,830 words.

**640×480** has the same program with other constants (`flight.asm` assembled twice, `flight6.bin`): 93 ms in the median, 174 in the mean, 95 % below 517, 313 pictures, not counting the bus that the display takes there. The pixels are 4.8 times as many, the
vertices the same. In the finished game a busy scene's view takes 70 ms (`translation.md` §Speed).

**The open choice below is closed: 256 colours in eight planes.** The planes cost the DSP a sixth of its time and the 68030 nine words for sixteen pixels; a 16-bit
picture would be sixteen words. Palette effects stay as they are.

| Command | Words | |
|---|---|---|
| 0 `scan` | | the last one of a picture. Answer: how far the memory was used, bit 23: not enough, and nothing follows. Then for each line stretches of groups: `256 * first + n`, for each group a mask and eight plane words; 0 ends the line |
| 1, 2, 3, 4 | n, address, words | loads X, Y, P, L (pairs) |
| 5 `ping` | | answered with 0 |
| 6 `picture` | end of its memory, first line, end | a picture or a part of one |
| 7 `object` | 30 | axes in the view and in the world, light, place, number, radius, flags |
| 8 `lamps` | n, 4 each | |
| 9 `mesh` | address, number, flags | its box is tested first |
| 10 `strokes` | address | lines in space |
| 11 `flat` | object, place, key, lines, stretches | where a flat picture has pixels. `$800000` before a line is answered like `ping` |
| 12 `posts` | | the frame round the target |
| 13 `stars` | 9 of the axes, 4 more | answered with how many and a word for each; comes before `picture` |

A word with bit 23 among the lines is a question: two meshes whose boxes meet, with the face of each that is open there. Which one is in front depends on the side of
the first one's face on which the eye and the other object are (`0x1BBF4`); the 68030 answers with one word.

**What a picture needs** (measured): 33 meshes are named and 21 of them are in the view; the DSP's arena for vertices, edges and faces takes 1,480 long words in the
mean and 6,100 near large ships; the cockpit's outline 1,400 to 2,500 of Y. The meshes get the rest of 10,304. A mesh is 112 long words in the mean, 791 at most.
If a picture does not fit, it is made in two or three parts from the same list; that was needed for 2 of 1,315.

**What made it faster**, in the mean a picture: meshes stay compiled in main memory and in the DSP in a ring of blocks, and those whose box is out of the view are
not sent (−21 ms; 42 % of what was sent was never seen); the stars on the DSP (−11); the turned pictures expand a line once, then walk it (−7); flat pictures and
empty space line by line while the DSP makes the next (−1).

## What the siblings show

| Port | Work of the DSP | Measured |
|---|---|---|
| F030TREX `chase`, a space battle | transform, back faces, order by depth, hidden pixels with a bit a pixel, spans | 256×136, 16-bit: 48.7 ms mean, 165 most; 16.3 pictures a second shown. From a seat, with the cockpit as a mask: 53.5 and 55.3 ms |
| F29 | matrices, transform, near plane, projection, BSP, edge table; the 68030 starts the blitter for each line | 320×240, 16-bit: 25 a second with sixteen small objects, 11.6 with one large one |
| Underworld | the same as the chase, for textured walls | 176×112: 1.49 µs a pixel, 2.2 µs a span, 23.5 µs a triangle that shows |
| Underworld II | spans | 16.6 cycles a 16-bit pixel through the host port, 5.7 for filling |
| Comanche | the terrain's columns | 415 to 177 ms a picture |

- All of these are Hatari figures of the ports' own documents. On a real Falcon only an older F030TREX renderer was timed: 952 ms where
  the emulator of that time said 461.7.
- F29's conclusion is the one to remember: "Fill cost dominates, not object count."
- The chase is the nearest relative: ships in front of stars, seen from a cockpit. Its textures are what costs most; TIE has none.

## Proposed split

| Stage | Where | Why |
|---|---|---|
| Objects: distance, pyramid, choice of mesh | 68030 | few numbers, many pointers |
| Transform, back faces, light, projection | DSP | multiplications; up to 1,357 vertices and 837 faces a frame. The meshes of a mission can stay in its memory if they fit (to be counted) |
| Order | both: components by the 68030 with the BSP in the record, faces by the DSP with the BSP in the mesh | the exact test of the original (`0x1BBF4`) needs the face that is open at that pixel, its plane and two points |
| Hidden surfaces, cockpit | DSP, front to back with a bit a pixel, the cockpit set first | proven in the chase, and it writes every pixel once like the original |
| Spans to the 68030 | host port, {place, length, colour, step}; runs of one to four pixels as place and colours. The Tech Room sends finished groups instead, see above | a few words a span, not the pixels |
| Flat fill | 68030 for short runs, blitter for the long ones of large ships | 5.7 against 16.6 cycles a pixel |
| Gouraud fill | 68030, from a ramp; long runs in pieces of one shade | needs a trial: 77 % of all faces are Gouraud |
| Stars, sprites, instruments | 68030 | dots and bitmaps |

**Rough size (inferred, not a promise):** every recorded frame at the siblings' costs: 23.5 µs a face that shows, 2.2 µs a run,
1.49 µs a Gouraud pixel (Underworld's, with a texel) and 0.36 µs any other (5.7 cycles), in ms, median / 95 % / most:

| | from the start | fighters | large ships |
|---|---:|---:|---:|
| As above | 3 / 9 / 56 | 4 / 9 / 28 | 6 / 48 / 59 |
| Gouraud in pieces, each at the price of a run | 3 / 8 / 23 | 4 / 8 / 20 | 6 / 19 / 24 |

Not in it: stars, turning the sprites, instruments, the faces that do not show, the game itself. Hatari's costs, not a Falcon's.
~~"Three ships of 80 pixels and one of 160 are about 9,000 pixels and 1,200 runs … So 20 ms"~~ (2026-12-30, before the recording) assumed far more
than a fight shows: in 95 % of the frames near fighters the ships have at most 1,574 pixels, because they are mostly farther away.

## The open choice: depth of the picture

**Closed 2026-12-31: 256 colours**, see [Scene](#scene). What was written before:

| | 256 colours, planar | 16-bit |
|---|---|---|
| Like the original | exact, and the palette effects work | colours like it, palette effects must be made again |
| Bytes at 320×200 | 64,000 | 128,000 |
| A pixel | shared by eight planes, so short runs and Gouraud need a chunky buffer and a conversion | one word |
| In the siblings | no port fills polygons like this | all of the ports above |

Recommended (inferred): **16-bit for the flight view**, 256 colours for films and menus as now. A short trial of both with the same
span list should decide it; the reference in JavaScript stays at 256 colours in both cases.

## Traps the siblings found

- TOS keeps its DSP loader at `P:$7EA9` to `$7F40`; clear the BCR after `Dsp_ExecBoot`, or external memory has wait states.
- Unmodified Hatari runs the DSP at twice its speed. Only the patched one counts here.
- The route over SSI and DMA takes the sound hardware's matrix, and it does not save the copy.
- The chase keeps x of a span in a byte: 320 columns need another format.
- The word-by-word host port without a ready test is not proven on a real Falcon; an untested read lost words in Underworld II.

## Before reuse

The chase's ship models are commercial content and stay out. The licence of a source file has to be checked before it is copied from
F030TREX or from Underworld II's `faces.asm`.

## Order of work

1. ~~**Trace a flight in DOS**~~ **DONE 2026-12-30**, `work/dos_flight.py`: the split holds, with the changes above. A recording has every run of
   a frame, the camera and the object table, so it is the input and the answer for step 2.
2. ~~The reference in JavaScript: transform, order, light and spans against that recording.~~ **DONE 2026-12-30**, `browser/tie-flight.js`,
   [functions/flight.md](functions/flight.md). Two things matter for the split: the original decides between two meshes by the faces that are
   **open at that pixel** (`0x1BBF4`), so an order made once a frame can differ from it; and pictures (glows, explosions, planets)
   go through the same hidden surfaces, as holes that show a second buffer.
3. ~~The trial of the two depths with the recorded spans, 68030 only.~~ Not needed: 256 colours do, see [Scene](#scene).
4. ~~The DSP program for one ship, in the Tech Room, where the 68030's version is the yardstick~~ **DONE 2026-12-30**, `src/target/falcon/film/ship.asm`, `dsp.s`,
   [functions/tech.md](functions/tech.md#dsp): 66 of 66 ships in every frame. ~~Then for a scene: several objects, the near plane, erasing, the cockpit.~~ **DONE 2026-12-31**, [Scene](#scene).
