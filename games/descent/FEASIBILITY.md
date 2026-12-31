# Descent on a stock Falcon030: feasibility (2026-12-29)

## Verdict

**Faster way found (2026-12-30):** if the DSP draws the pixels itself and the 68030 only
feeds it, level 1 comes to about **7.8 pictures a second at 256x200 with its logic and
moving light, at the original's light on every pixel.** The renderer is built and
measured, the logic's time is fitted in by calculation; see "The DSP draws". Level 1 can be
flown through with it, without robots, shots and sound ("Flying it"). The rest of this
verdict is about the first design, in which the 68030 draws.

It can run, but **renderer and game logic together just miss the 5 pictures a second the
original needs,** at 256x200 in level 1, and reach them only in a very small picture;
drawing robots and weapons, and sound, still come on top. As released, the logic takes
123 ms a step in level 1 and 177 to 332 ms in four later levels, not the 30 to 50 ms
assumed at first.
Faster checks of points against walls and of what a moving object hits, with the same
results to the bit, halve that: 59 ms and 87 to 164 ms. The renderer draws from
textures stored already shaded, which takes a quarter less time than before for the same
picture (not at 128x120), and gets its spans from the DSP by DMA. Level 1 would run at:

- **256x200 above a status bar: 4.7 to 4.9 pictures a second.** That is the level as it is
  played, with the headlight, shots and explosions lighting the walls (see "Moving light").

The other figures add the averages of a calm fly-through and of the logic, without that
light. By the same sum 256x200 would reach 5.1 to 5.3; what is missing there, about 15 ms
a picture, would come on top here, too:

- 256x240: 4.6 to 4.8 pictures a second
- 128x120, every pixel doubled: 7.6; the four later levels 4.2 to 6.3
- 256x200 in the four later levels: 3.3 to 4.6

A renderer of another kind was tried on 2026-12-31: the DSP writes the code that draws
the picture. By itself it is a little slower, with finer light, but it leaves the 68030 half of
its time, so level 1 with a stand-in for logic and light runs at **6.8 pictures a second instead
of 5.1** (7.5 with light as coarse as today's). It
has 14 colours a texture and a part of the level so far (see "Code for the 68030 written by
the DSP").

Below 5 pictures a second the original does not skip time but runs in slow motion:
it counts at most 1/5 s a picture. At 256x200 level 1 would run about 5 % too slowly on
average. The small picture is fast enough clearly in levels 1 and 15, barely in 7 and 24,
not in 9.

For the later levels it is the logic that has to become faster: 5 pictures a second at
256x200 leave it 64 to 68 ms. Its time is now spread over many functions (see "Game
logic").

These figures are measured in cycle-exact Hatari: the renderer with a level 1
fly-through and the way of a played game, the logic with the original's code playing
five levels. Nothing has run on a physical Falcon. The DMA figures lean harder on the
emulator than the host port ones (see "DMA against the host port").

## The DSP draws

In the first design the 68030 copies every texel at 23 to 25 clocks a pixel, close to its
limit, and has no time left for the logic. Here the work is divided the other way:

- **The DSP** walks through the cells, transforms, clips and sorts, then paints the picture
  row by row, texture and light included. The textures in view lie in its own memory, with
  as few bits a texel as their colours need.
- **SSI and record DMA** carry finished rows straight into the hidden screen page.
- **The 68030** sends cells, camera and new textures, about 2 ms a picture, and flips the
  pages. The rest of the picture time is free for the game.

Measured with a prototype in Hatari `bb1c5b80` (16 MHz, 14 MB, RGB, cycle-exact, Videl
contention), 256x200, 300 pictures each: the played flights of "Moving light" with all
their light, and the calm way. The renderer alone:

| | 68030 draws, light on every pixel | DSP draws, light on every pixel | 95 of 100 below | Slowest |
|---|---:|---:|---:|---:|
| Played, 1st part | 193 ms | **124 ms** | 142 ms | 158 ms |
| Played, 2nd part | 198 ms | **127 ms** | 161 ms | 174 ms |
| Played, 3rd part | 205 ms | **129 ms** | 173 ms | 233 ms |
| Played, 4th part | 202 ms | **129 ms** | 154 ms | 185 ms |
| Calm way | 204 ms | **139 ms** | 196 ms | 209 ms |

The first design's fastest loop, shaded textures in pairs with light every 16 pixels, takes
139 ms on the played flights. So the new renderer is only 9 % faster than that by
itself, with better light. The real gain is that the logic can run at the same time.

**Room for the logic.** While the DSP draws, a loop that does nothing but read memory gets
through as much as in 113 ms without the DMA; the DMA takes about 12 ms a picture from it.
Below, each step's measured logic and light are set against the spare time of its
picture, and what does not fit is added. Levels 7 to 24 are rougher: their own logic, 7 ms
for the light, but level 1's pictures. The logic itself has not run beside the picture. A
stand-in has: the memory loop, for as long as each step's logic and light took. Over about 450
pictures of each played flight that gave 127, 128, 130 and 129 ms a picture.

| 256x200 | Logic and light | Average | 95 of 100 below | Over 200 ms | First design |
|---|---:|---:|---:|---:|---:|
| Level 1 | 67 ms | **129 ms, 7.8 fps** | 159 ms | 0.5 % | 206 ms, 4.85 fps |
| Level 15 | 94 ms | 131 ms, 7.6 fps | 174 ms | 1 % | |
| Level 7 | 126 ms | 148 ms, 6.8 fps | 232 ms | 13 % | |
| Level 24 | 133 ms | 156 ms, 6.4 fps | 258 ms | 18 % | |
| Level 9 | 170 ms | 185 ms, 5.4 fps | 312 ms | 28 % | |

**Picture quality.** Light is taken at every pixel from the game's 34 levels, perspective
is exact every 16 pixels, as in the first design. Against the floating-point reference:

| 70 pictures of all five flights | Pixels that differ | Clearly (by more than 32 of 256) |
|---|---:|---:|
| 68030 draws, light on every pixel | 13.7 % | 0.91 % |
| DSP draws | **11.7 %** | 0.94 % |

Over 295 pictures, every fifth, it is 11.1 % and 0.88 %, and no pixel is left undrawn. No 8x8
block's average is off by more than 45 of 256; the ones above 24 (71 of 236,000)
that I looked at lie on near walls seen at a flat angle, where 16 pixels are too long for
perspective. The first
picture of a run is one pixel to the right and not counted, see below.

**What limits it now.** The serial port needs 2 us a pixel, 102 ms a picture, and stands
still during most of the geometry, about 10 ms. So this design cannot get below about 112 ms
at 256x200. Of the DSP's 126 ms (1st played part) the texel addresses take about 40, the
pixels 19, setting up rows of faces 19, light 11, watching the ring and waiting 12, the send
interrupt 10, geometry and the rest 15. Going lower would need part of the pixels over
the host port, about 17 clocks each for the 68030 (estimate). 256x240 is not built; there the
serial port alone needs 123 ms.

**Instead: the DSP writes 68030 code,** and the 68030 only runs it (worked out, not built). A
pixel is then a move with its texel's offset, two words at least. Over the serial port that
is 204 ms a picture, twice the pixels themselves. The 68030 would also fetch both words from
ST-RAM, uncached, besides reading the texel and writing the pixel: four accesses a pixel. The DSP
would save little, as it needs about 40 ms for the texel addresses either way.
Code with loops is short enough to send and to run from the cache, but that is nearly the
first design: its DSP already sends steps and jumps for cached loops, which take 23 to 25
clocks a pixel. New loops would also have to be fetched into the cache each time.

**What the prototype does not have or show:**

- **The DMA into the screen on a real Falcon.** No Falcon has run this route; here everything
  depends on it, 100 KB a picture instead of 56. The DSP's own speed should be the same there.
- **Robots, shots and everything else that moves, the status bar, see-through and animated
  textures.** Drawing robots is more work for the DSP and lengthens the picture directly.
- **Fuller views.** Its tables hold the fullest of the 1,500 pictures: 100 faces, 40 of
  them on one row, 130 vertices, with room for 18 textures. The disc has views with 112 faces, 180
  vertices and 19 textures. In this version faces would be missing there; the one to fly (below)
  leaves them black.
- **Loose ends:** the last 32 words flushed out of the serial port land in the status bar's
  first row; the very first picture starts with an old word and is shifted by one pixel; a
  part of the DSP memory TOS needs for loading programs is overwritten.

The first thing to settle is the DMA route on a real Falcon. If it fails, what is left is the
first design with its spans over the host port: 215 to 239 ms a picture on the calm way,
without the logic.

### Flying it

For the pictures above the PC had chosen cells and textures beforehand. In a second version the
Falcon does that itself, so the player can fly anywhere in level 1. For each picture the 68030
moves the ship and keeps it off the walls, finds the cells and faces in view, works out the
headlight at every corner, finds room for new textures and makes the DSP's lists. If a
texture has to wait for another's place, the DSP asks for it by interrupt when it gets to
that row.

Same Hatari, 256x200, with the memory loop as a stand-in for 67 ms of logic:

| | Average | 95 of 100 below | Over 200 ms | Slowest |
|---|---:|---:|---:|---:|
| Four flights with random keys, 1,000 pictures played back | 129 ms, 7.7 fps | 190 ms | 3.6 % | 326 ms |
| The program flying itself with random keys, 2,648 pictures | 122 ms, 8.2 fps | | | |

- **The choice** takes the 68030 23 to 29 ms a picture on average, ship and walls 4 to 6 more, at
  worst about 230 ms together, in a view with 32 cells and 8 new textures. This comes on top of the
  logic. The two fit beside the drawing on average, not in wide views.
- **Checks.** The Falcon's lists are the PC's word for word in all 1,000 pictures. On the PC they
  were set against the reference's exact walk in 3,000 pictures: in 8 of them cells were left out
  for lack of room, in 2 a face was missing. What does not fit is black, in at most
  1 of 100 pictures. 21 pictures against the reference with the same headlight: 7.6 % of the pixels
  differ, 0.6 % clearly, 2.0 % in the worst.
- **Banked views needed a fix.** With the ship on its side in a tunnel, each row crosses many
  levels of light. The DSP's store of shaded colours held about 27 pairs of texture and light and was
  rebuilt all the time: 290 ms a picture. It now also uses the memory that the picture's faces leave
  free, and the same views take about 150 ms. The played flights above were not run again with it.
- **Asking the DSP's port without a break slows the DSP,** by about 8 % here (120 instead of 111 ms).
  The waiting loops now ask only every half millisecond or so.
- **Missing:** robots, shots, sound, the original's logic, the light that moves apart from the
  headlight. All doors stand open. Thrust, drag and the distance to the walls follow the original's
  figures, but the walls are not its own code and were not checked against it.

`build/rend/fly.cmd` opens it in a Hatari window: W and S go, arrows turn, Q and E roll, A, D, R and F
slide, M mouse on or off, I arrows the other way, T stand-in on or off, Backspace back to the
start, space stop.

The prototype is in `build/rend/src`, which git ignores, and is not part of `make -C bench`.
`build/rend/show.cmd` shows the four played flights in a Hatari window, with that stand-in
and the speed below the picture (keys: 1 to 4 flight, T stand-in on or off, space stop).

## Measured

This is the first design: the DSP finds the spans, the 68030 draws.

`bench/` flies 300 pictures of level 1, from the start to the reactor, in a
256x240 true-colour mode: textured, lit, perspective-correct, clipped. The
DSP56001 does the portal walk, transform, clipping and spans; the 68030 copies
texels. Stock 16 MHz, 14 MB, RGB, Videl contention.

| Picture, from shaded textures | Light computed | Renderer | Slowest picture | With level 1's game logic, 59 ms |
|---|---|---:|---:|---:|
| 256x240, near texels in pairs | every 16 pixels | 6.6 fps, 151 ms | 208 ms | 4.8 fps |
| 256x240 | every 16 pixels | 6.3 fps, 158 ms | 208 ms | 4.6 fps |
| 256x200, near texels in pairs | every 16 pixels | 7.6 fps, 132 ms | 177 ms | 5.3 fps |
| 256x200 | every 16 pixels | 7.4 fps, 136 ms | 177 ms | 5.1 fps |
| 128x120, doubled | every 16 pixels | 13.8 fps, 73 ms | 94 ms | 7.6 fps |

That is with the textures of near cells shaded ahead (see "Shaded textures"). The older loops look up
the colour and then its shade at every pixel:

| Picture, shaded at every pixel | Light computed | Renderer, spans by DMA | Renderer, spans over the host port | DMA with level 1's game logic, 59 ms |
|---|---|---:|---:|---:|
| 256x240, near texels in pairs | every pixel | 4.4 fps, 229 ms | not built | 3.5 fps |
| 256x240, near texels in pairs | every 16 pixels | 4.8 fps, 209 ms | not built | 3.7 fps |
| 256x240 | every pixel | 4.1 fps, 241 ms | 3.6 fps, 281 ms | 3.3 fps |
| 256x240 | every 16 pixels | 4.6 fps, 218 ms | 4.0 fps, 252 ms | 3.6 fps |
| 256x200, near texels in pairs | every pixel | 5.1 fps, 198 ms | not built | 3.9 fps |
| 256x200, near texels in pairs | every 16 pixels | 5.5 fps, 181 ms | not built | 4.2 fps |
| 256x200 | every pixel | 4.9 fps, 204 ms | 4.2 fps, 239 ms | 3.8 fps |
| 256x200 | every 16 pixels | 5.4 fps, 185 ms | 4.7 fps, 215 ms | 4.1 fps |
| 128x120, doubled | every pixel | 12.3 fps, 82 ms | 10.1 fps, 99 ms | 7.1 fps |
| 128x120, doubled | every 16 pixels | 13.7 fps, 73 ms | 10.8 fps, 93 ms | 7.6 fps |

The last columns add the two averages, of the fly-through and of a played level 1; the
two have not run together, and there is no moving light in them. Real hardware may be up
to 1.2 times slower than the emulator, which the tables do not include. Lighting every
16 pixels looks almost the same, with faint steps on near walls.

Where the 68030's time goes at 256x240 (light every 16 pixels, no pairs):

| 68030, ms a picture | Shaded textures, DMA | DMA | Host port |
|---|---:|---:|---:|
| Drawing, span setup included | 151 | 216 | 215 |
| Shading textures | 3 | 0 | 0 |
| Copying the spans from the DSP's host port | 0 | 0 | 30 |
| Waiting for the DSP | 1 | 0 | 7 |
| Whole picture | 158 | 218 | 252 |

That is 2.4 us a pixel instead of 3.4. The DSP works at the same time: 129 ms a picture
for the shaded textures' stream (114 ms at 256x200, 59 ms at 128x120) and 143 ms for the
older one, sending included. Drawing alone at 256x200 now takes little more than the DSP
does, so without the game logic a faster loop would gain little more; with the
logic of level 1 the DSP has about 80 ms to spare.

### Shaded textures

A texture is stored multiplied by its light, 8 KB for each of the 34 light levels it is
seen in, so a texel costs one look-up instead of two. The light levels are the game's own
and all of them; light is taken every 16 pixels, as before in the faster variant.

- **Gain:** at 256x200 185 ms become 136, in pairs 181 become 132. At 128x120 it gains
  nothing, 73 ms either way: there the four pixels to write for each texel take most of
  the time.
- **Picture:** the older loops had two small faults, a drift of 1/65536 texel a pixel in
  textures that run backwards and wrong steps where a texture passes more than 128 texels
  in 16 pixels. With both evened out, 898 of 900 pictures (300 in each size) are the same
  to the bit, and the other two differ in one pixel each. As they stand, 0.2 % of the
  pixels differ from the older loops' at 256x240 and 256x200, 1.0 % at 128x120, under
  0.05 % clearly.
- **Making them:** 5 to 6 ms each. The way shows about 450 of them. Made when first
  needed, they came in bursts: at 256x200 the first picture took 0.87 s and the turn into
  a new area pictures of 225, 452, 306 and 267 ms; no other took more than 186.
- **Shading ahead** takes the bursts away on this calm way; in a played game some stay
  (see "Moving light"). A face's light lies between that of its
  corners, so the level itself says which textures a cell can need. In each new cell the
  program walks through the open sides and lists what is missing for the nearest cells,
  up to 448 textures, and makes at most three a picture (17 ms), nearest first. Only the
  camera's cell counts, not the recorded way. While loading, that takes 2.3 s for the
  first 448.

  | 256x200 | Average | First picture | Slowest later | Shading, a picture |
  |---|---:|---:|---:|---:|
  | Made when first needed | 141 ms | 866 ms | 452 ms | 8.0 ms |
  | Shaded ahead | 136 ms | 129 ms | **177 ms** | 2.9 ms |
  | Every texture there | 133 ms | 129 ms | 177 ms | 0 |

  The pictures are the same to the bit, all 300 in each size, and also when only 240 or
  160 textures fit and are thrown out and made again all the time (150 pictures).
- **Other levels**, simulated only (the DSP program cannot hold them): on ways through
  levels 7, 9 and 15 up to 81 textures in two pictures become at most six, three in each,
  with 3 to 8 ms of shading a picture on average.
- **How much room it needs:** shading, ms a picture, over the first half of the way at
  256x200. Below 320 textures it does harm: what is near but out of sight then pushes out
  what is in view.

  | Room for | 512 (4 MB) | 384 | 320 | 240 |
  |---|---:|---:|---:|---:|
  | Made when first needed | 13 | 13 | 14 | 35 |
  | Shaded ahead | 4 | 5 | 12 | 55 |
- **Memory:** 4 MB hold 512 of them; four copies of each texture, for the older loops, take
  5.6 MB in this level. With more kinds of light in view at once 512 could be too few.

The DSP prepares more for the 68030 than before. What of that pays, timed:

- **Ready steps and jumps** (built): the DSP sends a chain of commands, each the distance
  the 68030 jumps, with the texture steps packed for its registers. It also decides which
  pieces cross a texture's edge (one in six) and need wrapping at every pixel. The
  steps and folding a change of texture into the piece's command took 256x200 from 147 to
  141 ms, for 2.5 ms more DSP time.
- **Ready texel addresses** (not built): the loop with an address from the DSP for each
  pixel takes 24 to 27 clocks a pixel, the one that adds up its own 23 to 25. The addresses
  would also be 52,000 more words a picture, about 100 ms of DMA.

The load along the way, from 30 of the pictures: 17 segments (most 37), 44 faces
drawn (most 102), 1,616 spans, 4,791 pieces of up to 16 pixels, 1.03 screenfuls
of pixels.

### Moving light

In the original a corner's light is the level's own plus what moves: the player's
headlight, shots, muzzle flashes, explosions, robots, and after the reactor has blown up
every lamp flashes. The headlight is always on, reaches 64 units and gives a near wall up
to 16 of the 32 levels; the fly-through above had left it out. A shaded texture that is
needed at a new level has to be made, 5 to 6 ms.

To measure it, the logic's pilot played level 1. The first 1,200 steps were drawn as
pictures from the player's place, 64 % of them in a fight, with the light the original's
own code gives each corner in each step. 256x200, light every 16 pixels, ms a picture:

| Shaded textures | Level's own light | and headlight | and everything else | Slowest picture, with all light |
|---|---:|---:|---:|---:|
| Made when first needed | 139 | 140 | 144 | 548 |
| Shaded ahead | 137 | 139 | **144** | 341 |
| Shaded ahead, near texels in pairs | 133 | 135 | **139** | 340 |
| None: the older loop, for comparison | 178 | 178 | 179 | 234 |

- **Moving light is cheap while the level is played:** 3 ms more a picture on average
  until the reactor blows up, 137 becoming 141, for half a texture more a picture. There
  are only 34 levels, and most of those asked for are stored already. 26 to 41 faces
  change their light in a picture, 22 to 31 of them from the headlight alone.
- **After the reactor has gone** it costs 27 ms more, 138 becoming 164. Shading ahead then
  does harm (164 against 156 ms), probably because the levels it prepares have changed again
  by the time they are needed.
- **Some pictures are slow,** the worst of them with or without moving light. The played way
  is not calm: the pilot dashes into a new area and up to 39 textures are missing at once,
  where three a picture are made ahead. Until the reactor blows up 7 of 1,024 pictures take
  longer than the older loop's slowest, 234 ms, the slowest 331 ms; with the level's own
  light alone it is 3, the slowest 319. After that it is 13 of 172, and 2 without the
  flashing.
- **Working out the light** takes the 68030 7 ms a step (half the steps under 5, 95 of 100
  under 20, worst 42), 9 ms in fights: the original's `set_dynamic_light`, timed on the
  Falcon in the same game to the bit. The headlight is not in it. The original adds it
  while it draws; here that would be the DSP's work, and is not timed.
- **Picture, logic and light together,** step by step:

  | 256x200, as played | Average | Median | 95 of 100 below | Slowest | Over 200 ms |
  |---|---:|---:|---:|---:|---:|
  | Shaded ahead, near texels in pairs | 206 ms, 4.85 fps | 205 ms | 278 ms | 414 ms | 56 % |
  | Shaded ahead | 211 ms, 4.75 fps | 209 ms | 281 ms | 415 ms | 60 % |
  | The older loop | 245 ms, 4.07 fps | 246 ms | 302 ms | 372 ms | 92 % |

- **Checked,** all 1,200 pictures: the shaded textures' differ from the older loop's in 0.2
  to 0.4 % of the pixels, up to 0.03 % clearly; shaded ahead or when needed, they are the
  same to the bit. Five pictures have 1 to 13 undrawn pixels where the level's faces do not
  quite meet. The older loop and the floating-point reference leave the same gaps, give or
  take one pixel.
- **A fault found this way** and put right: where a wall at a flat angle ran past the 1024th
  texel within 16 pixels, the DSP sent a wrong step and single pixels came from beside the
  texture, 12 in the 600 pictures of two parts. The calm way never met it.

### Near texels in pairs, and the instruction cache

Measured with the older loops. With shaded textures the pairs save 4 to 6 ms, and 2.4 %
(256x200) to 2.8 % (256x240) of the pixels differ from the exact loop's, 0.1 % clearly.

Close to a wall one texel covers several pixels. Over 30 pictures of the way, 25
% of the pixels repeat the texel to their left, about 35 % in corridors.

- **Pairs:** 35 % of the pixels lie in 16-pixel pieces where every texel is at
  least two pixels wide. There one look-up now writes two pixels. That saves 12
  ms a picture with light on every pixel, 9 ms with light every 16.
- **Who decides:** the DSP, in the lowest bit of U. The same test on the 68030
  cost 9 to 14 ms a picture, most of what the pairs save. The DSP needs 6 ms for
  it and has them to spare at 256x240.
- **Picture:** a texel's edge can move by one pixel. Over all 300 pictures 3.2 %
  of the pixels differ from the exact loop's, 0.1 % clearly; side by side I
  could hardly tell.
- **Exact instead:** skipping the look-up only when the texel really is the same
  took 237 ms with light every 16 pixels, 9 % more than no special case. A
  repeated texel is already in the data cache, so there is little left to save,
  and every pixel pays for the comparison.
- **Longer runs:** texels four pixels wide or wider make up 6 % of the pixels. A
  third loop for them is not built; it would have to share the instruction
  cache.
- **Limit:** with every pixel of the picture drawn in pairs it would still take
  about 187 ms.

What helped more is where the code lies. The 68030's instruction cache holds 256
bytes, and a full piece ran through 274 (light on every pixel) because the code
for a span's end sat in the middle. With that moved out of the way, the same
arithmetic takes 241 instead of 273 ms (light on every pixel), and 82 instead of
106 ms at 128x120. The build stops if a loop outgrows the cache.

### A 256x200 view above a status bar

The middle 200 rows of the same picture, at the same scale; the 40 rows below are
left for a status bar, which is not drawn. A sixth fewer pixels saves 29 to 36 ms
a picture by DMA with the older loops, about a seventh of the time, and 19 to 22 ms from
shaded textures. All 300 pictures are without holes,
nothing is drawn into the bar's rows, and the DSP program is the same: only its
set-up values and the scale of the camera matrix differ.

The older loops' figures above are from earlier builds of the program. What was added
since moves their code to other addresses, and them by at most 1.2 %.

### DMA against the host port

The DSP's transmit interrupt sends the spans out of its serial port (SSI),
through the sound crossbar, and the DMA record channel writes them to ST-RAM.
The 68030 draws them as they arrive, while the DSP is already a picture ahead.
The route is the one F030TREX uses.

- **Gain:** 34 to 40 ms a picture at 256x240, 17 to 20 ms at 128x120. That is more
  than the 30 ms of copying alone: the 7 ms of waiting goes too, and the drawing
  loop reads half as many bytes of spans. The emulator charges the 68030 about
  7 ms a picture for the DMA's use of the bus, which is included.
- **Picture:** the same, but for texture coordinates sent to 1/256 texel, U to
  1/128. Over all 300 pictures 0.1 % of the pixels differ from the host port's.
- **Cost:** about 25 ms of DSP time, the test for pairs included, which it has to
  spare; two buffers, 512 KB
  each in the benchmark and far more than a picture needs; the sound record
  channel and crossbar. F030TREX's demo plays DMA sound
  beside this route.
- **Confidence:** lower than for the host port. No Falcon has run this route, and
  the emulator's bus cost for recording on four tracks is extrapolated from one
  track of playback (F030Arcade, `f030probe/PROGRESS.md`; section 12 of that
  probe would measure it). The program clears the 68030's data cache before
  reading what the DMA wrote, which an emulator run cannot test. The route is set
  to four tracks (about 1 MB/s); by arithmetic one track (250 KB/s) would still
  carry a picture's 39 KB in less time than it takes to draw, but I have not
  tried it. Not so with shaded textures: their stream is 56 KB a picture at 256x200,
  65 KB at 256x240.

### Code for the 68030 written by the DSP

*2026-12-31.* F030TREX's torus demo draws with 68030 code that the DSP makes for each picture
(`OPTIMIZATION.md` 3.22 and 3.23 there). `flight/` does it with level 1: a small demo to
[fly in](flight/README.md). The textures lie in the DSP's memory with 14 colours each, which the
68030 has in registers; a pixel is one `move.w Rn,(a6)+`. The 68030 reads no texels.

The same 300 pictures of the calm fly-through at 256x200, the same Hatari (F030Arcade
`6754f703`), 16 MHz, RGB, 4 MB for the new renderer and 14 MB for today's:

| | ms a picture | Pictures a second | 68030 drawing | Waiting for the DSP | Slowest |
|---|---:|---:|---:|---:|---:|
| Today: shaded textures ahead, pairs | 131.6 | 7.60 | 123.2 | 2.1 | 177 |
| Code from the DSP, light every 16 pixels | 128.3 | 7.79 | 61.5 | 66.5 | 163 |
| **Code from the DSP, finer light** | **144.0** | **6.95** | **60.9** | **82.7** | 188 |
| the DSP by itself, nothing sent | 121.3 | | | | 149 |
| Today, with 66 ms for logic and light (*added up*) | 198 | 5.1 | | | |
| Code from the DSP, light every 16 pixels, with 66 ms of waiting | 133.5 | 7.49 | 61.5 | 5.7 | 168 |
| **Code from the DSP, finer light, with 66 ms of waiting** | **146.9** | **6.81** | 60.9 | 19.6 | 192 |

On VGA the new renderer takes 154.8 ms, 158.9 with the 66 ms; today's was not timed there.

- **Light every 16 pixels was too coarse to fly with.** Where a wall's light changes by several
  levels in 16 pixels, it had stripes, as today's renderer has. Now 63 % of the pixels lie in
  pieces of 16 that change by a level at most and are lit as a whole; 18 % in pieces of up to two
  levels, lit in halves; and 19 % in steeper ones, where each pair of pixels has its own light
  and `move.w d16(sp),(a6)+` takes the colour straight from the palette in memory. That needs two
  units instead of one, but no palette in registers. It costs 16 ms a picture, 13 with the 66 ms.
  Palettes for every 4 pixels cost 25 ms. Other limits than one and two levels changed the time
  by 2 ms at most.
- **By itself it is 9 % slower than today's,** with one light for 16 pixels 3 % faster. A picture is
  53,600 units of 16 bits, 107 ms on the link at 2 us each. Far cells keep the DSP busy and near
  walls the link, one after the other, so the picture takes longer than either. A ring four times
  as large saved 2 % before the light was finer.
- **With the game it gains a third,** because the 68030 draws in half the time and has the
  rest for the logic while the DSP makes the next picture. The 66 ms are 59 of logic and
  7 of light, as measured above, but here the 68030 only reads the clock for that long. *Not
  measured:* the logic's own use of the bus beside the DMA, and moving light, which has to be
  sent to the DSP. The played level is harder to draw than this way, too: today it takes 206 ms, not 198.
- **The picture is no worse.** Against the reference in the game's own colours, 38 pictures: rms
  error 6.4 of 255 instead of 10.2, and 0.4 % of the pixels off by more than 48 instead of 1.1 %. The
  14 colours alone cost 2.2 on average, 7.3 in the worst texture. The new loop also takes the light
  in the middle of a piece and not at its start, which today's could do as well.
- **It loads 1,880 palettes a picture;** at 186 clocks (F030TREX's figure) that is 22 ms of the
  68030's time. With 2,240 for light every 16 pixels, drawing every other row backwards would have
  saved 22 % of them, loading only the registers that change 13 % of the registers. Both were counted,
  not built.
- **The DSP's memory is the limit.** Level 1 has 89 textures and 285 cells; there is room for 32
  textures and 83 cells. A whole level needs textures and cells to be exchanged on the way. One
  texture is 704 words. *Not tried.* Robots and shots would have to be drawn by the 68030 as
  before, or bring textures of their own.
- **Confidence:** as for the DMA above, and lower. A lost unit is a wrong instruction; the program
  checks for it before it runs a picture, and none was lost in Hatari. The emulator lets the DMA in only
  between two instructions, which holds the link up during each palette; a Falcon may be faster there.

### Against the earlier estimate

The estimate assumed 2.75 to 3.5 us a pixel. The upper figure is met with light
every 16 pixels, or almost (3.6 us) with light on every pixel and pairs. The 2.75
came from
F030TREX's `keep`, whose loop has no per-pixel light and no perspective
correction.

### Game logic

`logic/` compiles the released C code for the Falcon (GCC 15, `-O3`, the x86 assembly
rewritten with 68030 multiplications and divisions) and lets a simple pilot play:
fly to the next robot, fight, go on, destroy the reactor. Timed is the original's step
of the game without picture and sound, in the 256x240 video mode. Difficulty is the
game's default (Rookie), a step is 1/5 s.

| Level | Steps | Robots, start to end | As released | Fast wall check | Fast rays too | Median | 95 of 100 below | Worst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1, until the reactor blows up | 1,274 | 39 to 1 | 123 ms | 80 ms | **59 ms** | 58 ms | 94 ms | 200 ms |
| 15 | 400 | 49 to 41 | 177 ms | 121 ms | **87 ms** | 77 ms | 152 ms | 283 ms |
| 7 | 400 | 95 to 83 | 237 ms | 182 ms | **120 ms** | 107 ms | 213 ms | 387 ms |
| 24 | 400 | 85 to 77 | 242 ms | 182 ms | **127 ms** | 110 ms | 239 ms | 606 ms |
| 9 | 400 | 107 to 96 | 332 ms | 241 ms | **164 ms** | 150 ms | 293 ms | 441 ms |

The first three times are averages; the last three columns are with both.

- **Checked:** the same code plays the same game on a PC. After every one of these
  2,874 steps, place, attitude, speed and shields of every object, the doors and the
  random numbers are the same there to the last bit.
- **The wall check** (on which side of its cell's walls does a point lie?) took about
  40 % of the first 400 steps of level 1. `logic/walls.c` works out the walls' data once
  a level and answers most questions with 16-bit multiplications; for a good third a
  comparison with a box is enough. 10.7 million answers in all 27 levels were compared
  with the original's: no difference.
- **The rays** (may this object move there, does this robot see the player?) then took
  53 to 58 %. `logic/rays.c` walks through the same cells in the same order, but drops
  most faces it does not touch without a square root, and works out the point and the
  distance of a hit only where they matter. A ray takes 1.6 to 2.3 ms instead of 3.5 to
  5.5. 1.5 million rays in all 27 levels gave the original's results in every field.
- **Peaks:** for a point in no cell the original searched the same cells over and over,
  6,300 times in one step of level 7, which took 5 s. Without the repeats the worst step
  there is 0.4 s.
- **What it costs:** 300 to 510 KB of tables for these levels, and 1.4 to 3.7 s more to load
  one.
- **Where the rest goes:** rays 35 %, 12 to 26 a step. In level 1 robots' decisions take
  21 ms and movement 28, both with their rays. In the first 400 steps the ray search is
  the largest single function with 18 %, `do_ai_frame` has 10 % (15 % in level 9), the
  wall check 7 to 8 %, all others 7 % or less.
- **Length of a step:** 1/10 s costs almost as much as 1/5 s (66 against 71 ms, first
  400 steps of level 1). The logic does not get cheaper when pictures come faster.
- **Difficulty:** Ace takes 30 % more than Rookie; **compiler:** `-O2` takes 13 % more
  than `-O3`, `-Os` 44 % more (first 200 steps of level 1, with the original's code).
- **Room for it:** 5 pictures a second at 256x200 leave 64 to 68 ms for the logic, 10 at
  128x120 leave 27 ms.

A person would play differently: this pilot fights in 64 % of the steps, takes on every
robot of level 1 and cannot die. The benchmark's DMA traffic was not running at the
same time.

### What the benchmark leaves out

Robots, weapons and all other objects, the cockpit, sound, animated textures,
see-through textures (drawn solid) and moving doors (those on the way are
removed). Collision and all other game logic is measured apart, see above, and so is
moving light. All of these add time, except a cockpit
or status bar, which would shrink the 3D view.

The view is 90 degrees across, the original's in its full window about 74. The narrower
one shows less of the level and larger texels; its time is not measured.

### Not tried, possibly faster

- Drawing a piece whose shaded texture is missing with the older loop, and making only a
  few textures a picture. No picture should then be much slower than the older loop's
  slowest, 234 ms instead of up to 341.
- No shading ahead once the reactor has gone: about 8 ms a picture there.
- Rows where a texture's V stands still: a loop for them takes 17 to 21 clocks a pixel
  instead of 23 to 25, but they are only 7 to 12 % of the pixels.
- Fewer or shorter divisions on the DSP, where much of its time goes. That helps only
  once the 68030 waits for it.
- 128x100 doubled above a status bar: about 11 ms less than 128x120, if it gains in
  the same proportion as 256x200 did.
- Drawing near walls 2x2 instead of 2x1, a row used twice. It needs the DSP to
  find rows whose spans match.

## What the game asks of a renderer (measured from the disc)

27 levels and 3 secret levels, 4,574 views from segment centres looking through
open sides, 90 degrees across, portal walk as in the original. Doors closed:

| Per picture | Median | 90 % | 99 % | Worst |
|---|---:|---:|---:|---:|
| Textured faces | 17 | 36 | 60 | 112 |
| Vertices | 32 | 60 | 98 | 180 |
| Screenfuls of pixels drawn | 1.00 | 1.03 | 1.14 | 1.70 |
| Textures on screen | 4 | 8 | 13 | 19 |

With every door and wall seen through: at most 164 faces and 309 vertices.

- Largest level: 786 segments, 2,790 vertices, 116 textures (464 KB at 64x64).
- Models with 30 or more polygons (28, mostly robots and ships): median 106
  triangles, largest 373.
- All sound samples 1.23 MB, all bitmaps unpacked 5.89 MB.

Robots are not in the view counts above. The fly-through, which looks about
while moving and has two doors removed, is heavier than the median view.

## Other requirements

- **Memory:** 14 MB. Shaded textures take 4 MB (see there) and the level's textures
  as they are 1.5 MB more. The older loops keep each texture four times over (64 KB),
  which saves the 68030 an instruction a pixel and 11 to 15 % of the picture
  time. Level 1 has 89 textures, overlay combinations included: 5.6 MB.
- **FPU:** not needed for level data (16.16 fixed point).
- **Level size on the DSP:** level 1 fills about 13K of X and 3K of Y memory.
  Larger levels (up to 786 segments, against 285) would not fit as stored now;
  they need a tighter format or loading by area.
- **Game logic** (physics, collisions, robot AI, weapons): measured above, and the
  biggest problem. Its code and constants take 0.4 MB, its variables 1.4 to 1.7
  with the tables.
- **Source:** Parallax released it for non-commercial use, without the sound and
  modem code. x86 assembly has to be rewritten. Game data stays the player's
  own copy.
- **Original minimum:** 386 at 33 MHz, 486 recommended.
- No Falcon port of Descent turned up in a web search.

## On a real Falcon

Not done yet. `make -C bench falcon` packs `build/falcon/DESCBNCH`, about 15
minutes of runs on a 14 MB machine; `build/falcon/DESCBNCH/README.TXT` says
what to do. It times the host port first, then compares what the DMA delivers
with the same words sent over the host port, over all 300 pictures, and only if
they agree times the DMA. So one visit answers two things: how far the emulator's
figures are from the machine's, and whether the DMA route works there at all. The
shaded textures are not among its runs yet.

## Reproducing the measurements

The benchmark (see `bench/README.md`):

```sh
make -C bench check   # every picture without holes, some against a reference,
                      # by host port, by DMA and from shaded textures
make -C bench run     # the timing table
```

The code from the DSP (see `flight/README.md`):

```sh
make -C flight check  # 700 places against a reference, and random flights
make -C flight time
```

The game logic (see `logic/README.md`; needs the released source in
`assets/descent-src`), and the level as it is played, with moving light:

```sh
make -C logic run     # five levels on the PC and the Falcon, compared and timed
make -C bench fight
```

The figures read from the disc:

```sh
mkdir disc
python3 -I tools/isols.py assets/DescentAnniversaryEdition.iso disc DESCENT/DESCENT.HOG DESCENT/DESCENT.PIG
python3 -I tools/scene.py disc/DESCENT.HOG
python3 -I tools/pig.py disc/DESCENT.PIG
```
