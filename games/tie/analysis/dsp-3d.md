# What the DSP can do for the 3D view

2026-12-30, with the figures of [recorded flights](renderer.md#in-flight) since the same day; 2026-12-31 the flight's own program. The
Tech Room's ships were first drawn [on the 68030 alone](#what-the-68030-does-alone), then [on the DSP](#what-the-dsp-does-in-the-tech-room); now it
draws the flight's view in the game, [in 256 colours](#scene). There is also [a trial in 16-bit colours](#the-trial-in-16-bit-colours), without the game round it. Three kinds of statement are kept apart:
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

| ms a picture, patched Hatari `77997245…`, 68030 at 16 MHz, DSP at 32, 2027-01-02 | mean | median | 95 % | most |
|---|---:|---:|---:|---:|
| all of it | 85.7 | 66.5 | 220 | 538 |
| the camera, the window, new ramps | 5.3 | 2.4 | 12.7 | 50 |
| planets and galaxies | 13.5 | 10.3 | 29.2 | 52 |
| objects, their parts, which mesh; meshes to the DSP | 30.7 | 23.0 | 85 | 162 |
| explosions, bolts | 9.3 | 5.2 | 19.6 | 218 |
| waiting for the DSP | 6.2 | 0.1 | 40 | 301 |
| its lines onto the page, flat pictures and empty space behind them | 18.9 | 10.5 | 79 | 137 |
| stars | 1.3 | 1.2 | 2.0 | 2.6 |
| *the DSP alone, from the first word (`work/flight_dsp.py check`)* | *23.7* | *12.0* | *90* | *209* |

These are single frames from 47 recordings, most of them ten of the game's frames apart, so a mesh is less often still in the DSP than in a real flight. The game itself,
instruments and sound are not in it. On 2026-12-31 it was 89.7 ms in the mean and 70.1 in the median, and before the last round of work of that day 130 and 98.

**Who does what.** The 68030 finds what there is to draw, which mesh of it and where, as the original does, and turns the flat pictures. The DSP does the rest:
vertices, near plane, faces, light, lamps, edges, marks, the scan with the cockpit's outline, the order between faces, runs, and a line at a time the words for the
eight planes; and it finds the stars before anything else is there to do. It has the scene's commands in a queue of 1,024 words that an interrupt fills, so the 68030
seldom waits for it. The program is 5,045 words.

**640×480** has the same program with other constants (`flight.asm` assembled twice, `flight6.bin`): 86 ms in the median, 156 in the mean, 95 % below 422, 313 pictures, not counting the bus that the display takes there (2027-01-02; before that day's work 93, 174 and 518: [what made the difference](#what-f030trexs-newer-work-offers)). The pixels are 4.8 times as many, the
vertices the same. In the finished game a busy scene's view takes 70 ms (`translation.md` §Speed).

**The open choice below is closed: 256 colours in eight planes.** The planes cost the DSP a sixth of its time and the 68030 nine words for sixteen pixels; a 16-bit
picture would be sixteen words. Palette effects stay as they are.

| Command | Words | |
|---|---|---|
| 0 `scan` | | the last one of a picture. Answer: how far the memory was used, bit 23: not enough, and nothing follows. Then for each line stretches of groups: `256 * first + n`, for each group a mask and eight plane words; 0 ends the line. Groups of one colour: 0, then `1024 * n + the colour's place` in the table of colours. Bit 22 of the answer: one of DOS's limits was reached |
| 1, 2, 3, 4 | n, address, words | loads X, Y, P, L (pairs) |
| 5 `ping` | | answered with 0 |
| 6 `picture` | end of its memory, first line, end | a picture or a part of one. Behind the end of its memory are two long words for each mesh, if there are parts |
| 7 `object` | 30 | axes in the view and in the world, light, place, number, radius, flags |
| 8 `lamps` | n, 4 each | |
| 9 `mesh` | address, number, flags | its box is tested first. Flags: bit 16 marks, 17 the target's colours, 18: what DOS carries on from mesh to mesh has a place, which is in the lower 16 bits, 19: it is there from the first part |
| 10 `strokes` | address | lines in space |
| 11 `flat` | object, place, key, lines, stretches | where a flat picture has pixels. `$800000` before a line is answered like `ping` |
| 12 `posts` | | the frame round the target |
| 13 `stars` | 9 of the axes, 4 more | answered with how many and a word for each; comes before `picture` |
| 14 `tell` | | answered with three words of the picture that the game keeps |
| 15 `sound` | n, 2 each | a period of music with n events; answered with 384 samples. Only while the synthesizer is unfolded |
| 16 | n, the program | the flight's program for the other resolution; the synthesizer stays |
| 17 `unfold`, 18 `fold` | | the memory is the synthesizer's, or the picture's |

15 to 18 are there with SOUND = 1 only ([below](#sound-beside-the-flight)).

A word with bit 23 among the lines is a question: two meshes whose boxes meet, with the face of each that is open there. Which one is in front depends on the side of
the first one's face on which the eye and the other object are (`0x1BBF4`); the 68030 answers with one word.

**What a picture needs** (measured): 33 meshes are named and 21 of them are in the view; the DSP's arena for vertices, edges and faces takes 1,480 long words in the
mean and 6,100 near large ships; the cockpit's outline 1,400 to 2,500 of Y. The meshes get the rest of 10,304. A mesh is 112 long words in the mean, 791 at most.
If a picture does not fit, it is made in parts from the same list: 2 of 1,315, but 52 of 313 in 640×480, and the big battles' are among them. Each part has some of the lines and its edges alone. The first one gets
every mesh; the others leave out what has no line in them, [see below](#what-f030trexs-newer-work-offers). The largest mesh of the last picture says how much room the meshes get at least.

**What made it faster**, in the mean a picture: meshes stay compiled in main memory and in the DSP in a ring of blocks, and those whose box is out of the view are
not sent (−21 ms; 42 % of what was sent was never seen); the stars on the DSP (−11); the turned pictures expand a line once, then walk it (−7); flat pictures and
empty space line by line while the DSP makes the next (−1).

### Sound beside the flight

`translate/rt/falcon/synth.asm`, 2027-01-01. The flight uses all of the DSP's 32K words, and the game's music needs F030OPL2's synthesizer at the same time. Both are in the DSP
from the game's start to its end, `flight.asm` assembled with SOUND = 1 and behind it the synthesizer, at `P:$7840` to `$7DFF`. What they work with lies in the same place, and they take turns:

| | while a picture is made | between two pictures |
|---|---|---|
| `L:$3840-$3DFF` | the synthesizer's code, 128 words of a sine, its state; the rest of the flight's program | the same |
| `L:$2A40-$383F` | `SECOND`: a picture that has filled `ARENA` goes on here (`hop`) | four waves, 18 operators, tables, a period's samples |
| internal memory | the flight's loops, `LINE`, `SPANS` | the synthesizer's inner loops |

- To unfold the synthesizer takes 1.4 ms, to fold it 0.35 (in Hatari's DSP core). The meshes that the flight keeps in the DSP stay there, so sound costs no mesh that has to be sent again.
- The cockpit's outline takes half the memory with SOUND: a pair is one word instead of two.
- `work/flight_dsp.py` with `SOUND=1` (`translate/synth.py flight`) plays music between the recorded pictures and compares both: the same pixels, and every sample is the one of F030OPL2's reference.
- **Time.** A period is 15.6 ms of music and takes the DSP 5.6 to 8.9 ms in the mean with the game's own, 11.5 at most. So about half of the DSP is the flight's. That was enough in every flight measured, once the DSP no longer
  waited for the 68030 inside a picture: with the commands kept in main memory first, it is away 45 ms instead of 90 in b1m3bm.

### The trial in 16-bit colours

**A second version of the flight's view**, made on the same day without knowing of the one above: `src/target/falcon/flight/`, `work/flight16_dsp.py`, `work/falcon_flight16.py`. **The game uses the version
under [Scene](#scene)**; this one is a trial with recorded states. The next three parts are about it, and what they decide counts for it alone. Its times come from another build of Hatari and
from 266 other frames, so the two versions cannot be compared by these tables.

### How the runs should come: host port or sound DMA

**Measured 2026-12-31**, `work/send_trial.py` (F030Arcade's Hatari 2.6.1-devel, `6754f703`, 16 MHz, RGB, 320×200 in 16-bit colours): the runs of all
models in frames of nine new recordings (3,318 frames flown, both pictures; `dos_flight.py check`: no pixel wrong), drawn by the 68030 in four ways. All 36 pictures are
pixel for pixel those of the model. In ms for the 68030, the frame with the median / 95 % / most pixels of ships:

| Way | fighters | large ships |
|---|---:|---:|
| host port, three words a run, the 68030 steps the shade | 2.5 / 4.6 / 13.9 | 3.3 / 34.6 / 41.4 |
| **host port, one word for each piece of one shade** | 1.9 / 3.1 / 6.7 | 2.5 / 16.2 / 19.3 |
| sound DMA, a word for two pixels, as Magic Carpet has it | 1.4 / 3.1 / 10.7 | 1.8 / 26.6 / 32.3 |
| the same, time on the line beside it (2 µs for 16 bits) | 1.4 / 3.0 / 12.4 | 1.8 / 31.4 / 38.4 |
| sound DMA, the pieces | 1.6 / 2.6 / 6.2 | 2.1 / 14.9 / 17.9 |

- **Pieces over the host port are the way to go.** Near large ships they halve the time of stepping the shade, and pixels by sound DMA take longer both to
  send and to draw. Sending the pieces by DMA saves the 68030 1.4 ms at most and needs the sound hardware's matrix.
- Magic Carpet's reason for DMA is missing here: there each pixel has its own texel, here a shade lasts for many.
- Not in it: the DSP's own work (it sent a ready list), the check of the look, erasing, sprites, stars, instruments. All four ways leave out the error that DOS carries
  along a line, so its pattern of two shades is missing. Whether that looks right has to be judged on a picture.

### What the DSP does in the flight

**Measured 2026-12-31** (F030Arcade's Hatari 2.6.1-devel, `6754f703`, 16 MHz, RGB, 320×200 in 16-bit colours; never on a real Falcon):
[`flight.asm`](../src/target/falcon/flight/flight.asm) makes a scene from the meshes to the runs, hidden surfaces and cockpit's outline included, and the 68030
([`scene.s`](../src/target/falcon/flight/scene.s)) fills them. This is the trial with ready lists for the DSP, in the repository until `255083c`; whole frames are [in the next part](#what-the-68030-does-in-the-flight).
It drew the 266 frames of eight recorded flights that have their own memory: every pixel is covered by what covers it in DOS, plain colours are equal, shades are at most half a shade off
([the ledger](functions/flight.md#dsp)). In ms:

| | median | 90 % | 95 % | longest | mean |
|---|---:|---:|---:|---:|---:|
| **from the first word to the last pixel, the whole machine** | 14.6 | 52.9 | 71.6 | 112.6 | 22.5 |
| the DSP's part alone, when a word takes the host 34 of its clocks (`flight16_dsp.py check`) | 13.0 | | 51.6 | 80.6 | 18.4 |
| of it the scan | 6.1 | | 34.4 | 57.8 | 10.0 |

65 % of the frames take 20 ms at most, 85 % 40 ms. Near fighters the mean is 15 to 18 ms, near large ships 24 to 81.
**Not in it:** the game, choosing the meshes and turning the objects' axes (the 68030 sent ready numbers), a mesh that is wanted for the first time, stars, turning
sprites and planets into the back buffer, the target's small display, the instruments.

- **Memory decides, not speed.** The meshes of a frame take 3,100 to 5,400 double words in the median of most flights, and 2,795 were left. Those sent again in
  each frame were about half of the time to the scan. But the records of edges, 3,840 double words, are needed by few frames: 53 of 640 in the median. Now
  both share one area: the 68030 says how far the records may go, a quarter more than in the frame before, and has the rest for meshes. If that is not enough the DSP
  says so before it draws, and the frame is sent once more. 201 of the 266 frames then need no mesh again. With that, and meshes loaded in one go, the median fell from 26 to 15 ms, the mean from 33 to 22.
- What does not fit goes through a room left over the records, one mesh after the other, while the others stay: throwing out the oldest would throw out each just before it is
  wanted. The 13 frames with more than 40 ms to the scan all send meshes again, 8,600 to 18,200 words; without any it is 18 ms at most. Tighter meshes are the next step there: a face's corners take a
  double word each and hold two numbers of seven bits.
- **Waiting for each word costs 1 ms** in the mean against asking only at the beginning of a run (`-DSCENE_FAST`: 21.5 instead of 22.5; right in Hatari too). So the
  default waits, until a real Falcon has shown that it need not.
- No single place in the DSP's program takes more than 9 % of its time (`flight16_dsp.py profile`); there is no hot loop to unroll.

**How it looks:** 16 shades a ramp, taken without DOS's error along the line, have edges that show on large ships. 16 bits allow a colour between two shades: 32 pieces a ramp instead of
16 make 259 words of 190 in the mean frame and give an even slope. That is what the program sends.

### What the 68030 does in the flight

**Measured 2026-12-31** (the same Hatari and settings; never on a real Falcon): `python work/falcon_flight16.py check` gives the Falcon the game's state at the
beginning of a frame - camera, object table, shots, crafts, the tables of the types - and the mission's models and pictures as they are in the game's files. The rest is the
program's: objects, choice of meshes, axes, moving parts, lights, sprites, planets, order, stars. **All 266 frames are right**, by the rules of the
[ledger](functions/flight.md#dsp), stars included. In ms, each column sorted by itself:

| | median | 90 % | 95 % | longest | mean |
|---|---:|---:|---:|---:|---:|
| **a whole frame**, from the camera to the last star | 54.9 | 105.5 | 134.5 | 260.1 | 62.9 |
| until the scan begins | 39.1 | 84.3 | 106.2 | 192.8 | 48.4 |
| the scan and filling | 7.1 | 25.9 | 40.6 | 68.4 | 11.7 |
| stars | 2.8 | 3.3 | 3.4 | 3.7 | 2.9 |
| the 68030's part before the scan alone, without a DSP (`alone`) | 35.9 | 80.4 | 93.2 | 176.4 | 45.1 |

45 % of the frames take 50 ms at most, 81 % 80 ms, 96 % 150 ms. Near fighters the mean is 51 ms, near large ships 78, in the flight with missiles 86.
**In it, unlike in a flight:** each frame is drawn three times and the last one counts, so the DSP has the meshes that stay, and all meshes and pictures are made.
**Not in it:** the game, the target's small display, the instruments, taking the old stars away (`stars_clear`), a mesh that is wanted for the first time.

Where the time goes, mean of 213 frames of all eight recordings, Hatari's profiler, first pass included:

| | ms |
|---|---:|
| `copy_turned`: pictures turned into the back buffer | 19.4 |
| `scene_draw`: taking the runs and filling them, waiting for the DSP included | 12.4 |
| `scene_load`: meshes for the DSP, waiting included | 12.4 |
| `mesh_send`, `mesh_place`: which mesh, and where in the DSP | 8.2 |
| `image`, `way_make`, `stretch_new`, `sprites_draw`: the pictures' edges and gaps | 4.7 |
| `components`, `tree`, `seen`, `in_sight`: what of a model is seen, in which order | 6.4 |
| stars | 2.9 |

- **The 68030 decides now, not the DSP**, and of its work the turned pictures are the largest part: glows, explosions, nebulae. In `b4m4im` a frame's pictures have about as many runs as pixels, 1,145 and 1,130, so
  the work is for each run and each line, not for each pixel. What helped, from 46 to 19 ms in `b4m4im`: a row's runs are read once and not for every line that repeats it; runs that end up
  narrower than a point drop out there; a table of 16-bit colours for each picture; a line is walked once, and which stretches are painted is noted on the way instead of
  searched for afterwards; pictures well inside the view skip all clipping.
- **In the longest frame half of the time is turned pictures** (48 %, first pass included): `b8m6dm-ships` 140 has a group of explosions, large and one over the other. **The crowded ones have meshes that do not
  fit:** in 23 of the 51 frames of `b13m8aw` more than 6,500 words go to the DSP, 17,800 at most; where the meshes stay it is 400 to 1,200.
- **The stars went to the DSP**: 2.9 instead of 9.6 ms. It turns, mirrors and divides 768 places; the 68030 tests and paints the 150 to 200 that are in the view.
- A gap for a mesh: within a frame the gaps only get smaller. So a size that found none is not looked for again: 3.5 instead of 7.5 ms.
- Waiting for every word costs 1 ms here too (`-DSCENE_FAST`: 61.9 instead of 62.9).
- The first complete version took 95.8 ms in the mean and 513.8 at most.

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

## What F030TREX's newer work offers

**Looked into 2027-01-01, ~~nothing built but the page's address~~ built 2027-01-02, [results below](#built-and-measured).** F030TREX (`C:\Arbeit\F030TREX`, `3d4285c`, its `OPTIMIZATION.md`) has gone on since the table above: 68030 code written by the DSP, spans as pairs of
colours over SSI and DMA, and an X-wing among asteroids at 256 and 640 columns. TIE's figures here are **measured** in the translated game (patched Hatari `77997245…`, RGB, 640×480, nobody at the controls), F030TREX's are from its document and another build of Hatari.

**Where a picture's time goes decides what can help:**

| ms a picture, 640×480 | all | `flight.s`, the view | the game | |
|---|---:|---:|---:|---|
| b5m4aw, pictures 20 to 39, without sound | 178 | 57 | 87 | |
| b1m3bm, the same | 246 | 65 | 136 | |
| b12m4mm, the same | 297 | 80 | 180 | |
| b12m4mm, 59 to 64, with sound: many explosions | 1,350 | **654** | 341 | sound 255 |

So the view is a quarter to a third of an ordinary picture, and no renderer brings more than that. **In the slowest pictures it is half**, and there it is not the polygons: 264 ms go to `fl_copy_turned`, 50 to `fl_merge_line`, 49 to `fl_outline`, and 129 meshes go to
the DSP again because they do not fit.

What carries over, in the order of what it should bring (*the gains are estimates*):

| F030TREX | TIE today | What it should bring |
|---|---|---|
| **Textures lie unpacked, and a pixel is a step and a fetch**, 16 to 22 clocks (its 1.7) | `fl_copy_turned` unpacks a picture's runs each time that it is drawn: 24,300 codes and 30,600 points for 18,800 pixels, 14 µs a pixel. (~~Again for each line~~, corrected 2027-01-01: each row of the picture once, which then serves all lines that it covers. But most pictures are drawn smaller than they are, so most of what is unpacked is never seen.) A run ends at the sum of the lengths before it times the size, so the way from a point to its source is the same in every line of a picture: one table for each picture drawn, and the pixels stay DOS's | some 200 of the 264 ms in the worst pictures; 3 to 5 ms in ordinary ones. Costs memory for unpacked pictures, to be counted. **Built** |
| **One colour needs no pixels from the DSP** (single-colour spans) | the DSP sends nine words for each group of 16 pixels. 37 % of the groups have one colour in the recordings of 640×480, 22 % in 320×200; 86 % near the large ship of b12m4mm, where 75 % are like their left neighbour. One word for a stretch and four `move.l` a group would do | about 8 µs for each such group: 27 ms near that ship, 3 ms in the mean at 640×480, 0.4 at 320×200. **Built** |
| **A loop that runs for each row has to fit in the 68030's cache of 256 bytes**: its largest gain, 38 % (its 3.9) | `fl_lines` spreads what every line needs over 392 bytes, so each line fetches it again: about 10 ms a picture for 456 lines with hardly anything in them. A short way for an empty line, and a count of empty lines from the DSP | 6 to 8 of these 10 ms at 640×480, about half at 320×200. **Built** |
| Meshes packed tighter: two heights or three parts of a normal in a word (its 3.23f) | a face's corner is a long word for two numbers of 7 bits; meshes that do not fit are sent again in each picture | up to 60 ms in the worst pictures, nothing where all fit. **Not built:** counted again it is 2 ms in the mean and 14 in the battle. Meshes without a line in a part are left out instead |
| **The screen's address in three bytes can be read half written** (its 3.23h) | written in the vertical blank, which was safe. Since there is sound an interrupt of IPL 5 can hold that up | **built** (`vbl` in `vga.s`): not while the Videl takes it. In some 60 pictures of b12m4mm none came late, so it is a precaution |

What does not:

- **SSI and DMA instead of the host port.** A word takes 2 µs there, a group's nine 18 µs; through the host port the 68030 needs about 10 µs for a group and has it on the page then. From a buffer it would have to be copied as well. The DSP is waited for 8 to 16 ms a picture
  only, and with sound it has no time to work ahead: it makes music while the 68030 does the game's logic.
- **68030 code made by the DSP, and pairs of colours:** both are for 16 bits a pixel. Here a word is a plane of 16 pixels. 256 colours are decided, and the Videl has no 640 true-colour columns on VGA.
- **`movem` for long stretches** brought 4 % of the drawing there. Here it only makes sense together with stretches of one colour.
- **Levels of detail that grow into each other, rocks mixed from forms, a budget of time for the scene, the order by tangents:** they change what is shown, or solve what DOS's own scan already does to the pixel.

### Built and measured

2027-01-02. Every step kept the pixels: 1,314 of 1,315 recorded pictures at 320×200 and 294 of 313 at 640×480 are DOS's, and the others are the same ones with the same few pixels as before. The view alone over all recordings, patched Hatari `77997245…`, VGA, without sound, in ms:

| | 640×480 mean | median | 95 % | most | 320×200 mean | median | 95 % | most |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| before | 174.3 | 92.8 | 518 | 1,621 | 89.7 | 70.1 | 220 | 530 |
| 1: explosions unpacked once | 170.7 | 88.2 | 517 | 1,487 | 86.7 | 67.7 | 222 | 531 |
| 2, 3: a short way for empty lines, a word for groups of one colour | 163.2 | 85.3 | 463 | 1,496 | 84.9 | 65.8 | 217 | 532 |
| 4: a picture's later parts without the meshes that they do not show | **156.1** | 86.2 | **422** | 1,492 | 85.7 | 66.5 | 220 | 538 |

What the game gains from it is in [translation.md](translation.md#speed).

1. **Explosions** (`sprites.s`). `fl_unpacked` keeps up to 160 KB of pictures with a byte for each point (the pictures of one recording are 72 KB at most, those of all 47 together 257); a drawn picture gets one table from its points to those of the source, which all its lines use. In the battle of b12m4mm with sound a drawn picture takes 7.8 ms instead
   of 12.8, unpacking included; the estimate of 200 out of 264 ms was too high, because most of what is left is the pixels. The view's memory is 1.3 MB instead of 1.1, as that store came and both sizes share the room.
2. **`fl_lines`** (`fview.s`). What every line needs now fits into the 68030's cache; the rare cases are behind it, and a line with nothing in it goes a short way.
3. **Groups of one colour** (`flight.asm`, `scan`): 0 and one word, `1024 * n + the colour's place`, stand for n groups. Near the large ship of b12m4mm-ships the lines take 165 ms instead of 328 (picture 105) and 127 instead of 225 (60): more than estimated, since those groups now need four `move.l` and no mask.
4. **Pictures in parts.** In 640×480, 52 of 313 pictures do not fit into the DSP's memory at once and are made in up to five parts, with every mesh sent for each. From the second part on, those that have no line in it are left out. Pictures in three parts take 395 instead of 475 ms,
   in four 351 instead of 608, in five 287 instead of 655. What made it difficult is that DOS carries some numbers on from one mesh to the next (it does not clear them), and they decide pixels. So the first part, which sees every mesh, leaves them in a table of two long words a mesh
   behind the picture's memory, and each mesh of a later part takes them from there. Where one of DOS's limits was reached (bit 22 of `scan`'s answer), nothing is left out.
   The room that is kept free for meshes follows the last picture's largest mesh; 900 words, as before, where a picture fits in one part beside them.

Some pictures got slower by more than 5 ms. At 640×480 it is 16 of 313: 12 are their recording's first picture, when everything is set up (6 to 10 ms, once a flight), and four have less room for meshes than before, by 8, 13, 51 and 86 ms (b5m4aw 105). At 320×200 it is 16 of 1,315, by 21 ms at most.

**An old mistake came to light.** The DSP's version without sound took memory for a clipped face without asking if there was any. The 900 words that always stayed free had hidden it: no recording had gone wrong. With less room, picture 75 of b5m4aw wrote beyond the end and the
program stopped. Both versions ask now (`roomy`).

**What is left** in the slowest pictures (b5m4aw 100, b12m4mm): `fl_merge_line`, 363 ms, some 320 cycles for each group of explosions that is brought onto the planes; `fl_copy_turned`'s pixels, 458; the explosions' outlines for the DSP, `fl_outline`, 283. Not tried: the DSP turns the explosions
and converts them to planes itself, or works on the next picture while the 68030 does the game's logic (with sound it makes music then).

## Proposed split

| Stage | Where | Why |
|---|---|---|
| Objects: distance, pyramid, choice of mesh | 68030 | few numbers, many pointers |
| Transform, back faces, light, projection | DSP | multiplications; up to 1,357 vertices and 837 faces a frame. The meshes of a mission can stay in its memory if they fit (to be counted) |
| Order | both: components by the 68030 with the BSP in the record, faces by the DSP with the BSP in the mesh | the exact test of the original (`0x1BBF4`) needs the face that is open at that pixel, its plane and two points |
| Hidden surfaces, cockpit | DSP, front to back with a bit a pixel, the cockpit set first | proven in the chase, and it writes every pixel once like the original |
| Spans to the 68030 | host port, a place and then a word for each piece of one shade. The Tech Room sends finished groups instead, see above | [measured](#how-the-runs-should-come-host-port-or-sound-dma): half the time of a step a pixel near large ships |
| Flat fill | 68030; the blitter for the long runs of large ships is not tried yet | 5.7 against 16.6 cycles a pixel |
| Gouraud fill | DSP finds the pieces of one half shade, the 68030 fills them | the same trial, and [the look](#what-the-dsp-does-in-the-flight): 77 % of all faces are Gouraud |
| Stars | DSP finds the places, the 68030 paints them | [measured](#what-the-68030-does-in-the-flight): 2.9 instead of 9.6 ms |
| Sprites, planets, instruments | 68030 | bitmaps. Turned they are the largest part of its time |

**Rough size (inferred, not a promise):** every recorded frame at the siblings' costs: 23.5 µs a face that shows, 2.2 µs a run,
1.49 µs a Gouraud pixel (Underworld's, with a texel) and 0.36 µs any other (5.7 cycles), in ms, median / 95 % / most:

| | from the start | fighters | large ships |
|---|---:|---:|---:|
| As above | 3 / 9 / 56 | 4 / 9 / 28 | 6 / 48 / 59 |
| Gouraud in pieces, each at the price of a run | 3 / 8 / 23 | 4 / 8 / 20 | 6 / 19 / 24 |

Not in it: stars, turning the sprites, instruments, the faces that do not show, the game itself. Hatari's costs, not a Falcon's.
~~"Three ships of 80 pixels and one of 160 are about 9,000 pixels and 1,200 runs … So 20 ms"~~ (2026-12-30, before the recording) assumed far more
than a fight shows: in 95 % of the frames near fighters the ships have at most 1,574 pixels, because they are mostly farther away.

## The depth of the picture

**Closed 2026-12-31: 256 colours**, see [Scene](#scene). The [trial](#the-trial-in-16-bit-colours) had decided for 16 bits. What was written before:

| | 256 colours, planar | 16-bit |
|---|---|---|
| Like the original | exact, and the palette effects work | colours like it, palette effects must be made again |
| Bytes at 320×200 | 64,000 | 128,000 |
| A pixel | shared by eight planes, so short runs and Gouraud need a chunky buffer and a conversion | one word |
| In the siblings | no port fills polygons like this | all of the ports above |

**The trial's decision, 2026-12-31: 16-bit for the flight view**, 256 colours for films and menus as now. The runs are filled as they come, without a conversion, and the ramps get shades
between DOS's. The reference in JavaScript stays at 256 colours. The palette effects have still to be made again.

## Traps the siblings found

- TOS keeps its DSP loader at `P:$7EA9` to `$7F40`; clear the BCR after `Dsp_ExecBoot`, or external memory has wait states.
- Unmodified Hatari runs the DSP at twice its speed. Only the patched one counts here.
- The route over SSI and DMA takes the sound hardware's matrix, and it does not save the copy. For TIE it is not faster either, see
  [the trial](#how-the-runs-should-come-host-port-or-sound-dma).
- The chase keeps x of a span in a byte: 320 columns need another format.
- The word-by-word host port without a ready test is not proven on a real Falcon; an untested read lost words in Underworld II. The flight's 16-bit trial asks for each word.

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
3. ~~The trial of the two depths with the recorded spans, 68030 only.~~ Not needed: 256 colours do, see [Scene](#scene). The trial was made all the same, `work/send_trial.py`, and led to
   [a version in 16-bit colours](#the-trial-in-16-bit-colours).
4. ~~The DSP program for one ship, in the Tech Room, where the 68030's version is the yardstick~~ **DONE 2026-12-30**, `src/target/falcon/film/ship.asm`, `dsp.s`,
   [functions/tech.md](functions/tech.md#dsp): 66 of 66 ships in every frame. ~~Then for a scene: several objects, the near plane, erasing, the cockpit.~~ **DONE 2026-12-31**, [Scene](#scene). And in 16-bit colours, `src/target/falcon/flight/`,
   [the trial](#what-the-dsp-does-in-the-flight).
5. In the 16-bit trial: ~~the 68030's half of a frame, by the reference: objects, choice of meshes, axes, moving parts, what `flight16_dsp.mjs` does now; stars, and sprites and planets turned into the back buffer.~~ **DONE
   2026-12-31**, [above](#what-the-68030-does-in-the-flight): the recorded frames come from the game's state alone, 54.9 ms in the median, 62.9 in the mean.
6. There, tighter meshes. Step 5 shows that the crowded frames need them: nearly half of those of `b13m8aw` send meshes again, 6,500 to 17,800 words.
7. There, the turned pictures, 19 of 63 ms: whether the DSP can walk the lines and the 68030 only paint, as with the stars. Not tried.
