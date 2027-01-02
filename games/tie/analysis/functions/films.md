# The animations: opening, ways through the doors, scenes of the tour

Updated 2026-12-30. DOS image, addresses and evidence as in [film.md](film.md), whose player runs all of this.

| | Source | Checked by |
|---|---|---|
| Reference | [`browser/tie-scene.js`](../../browser/tie-scene.js) on `tie-film.js` | `node work/films_check.mjs`: 77 recordings, 15,530 pictures |
| Falcon | `scene.s`, `layers.s`, `lines.s`, `stream.s`, `stream.asm` (DSP), `idle.s` in [`src/target/falcon/film/`](../../src/target/falcon/film/) | `python work/falcon_film.py films`: the same recordings and the [title](title.md), 78 runs, 16,238 pictures |

**Status: RESOLVED** for every film that the table can play (72 states; 390 and 420 with three ranks each). Pictures and palettes are those
of DOS in the same order and the same film frames, byte for byte. **TBD:** state 80, the game's own logo (`0x72780`), and 90/91, the credits (`0x71090`): they are
programs of their own, not films of the table. No sound (user decision).

```text
python work/dos_capture.py films [STATE...] [--order N]   record them; 390 and 420 for a rank in the Emperor's order
node work/films_check.mjs [STATE...]                      the reference
python work/falcon_film.py films [STATE...] [--jobs N]    the Falcon program, each film by itself; --pace: its times
python work/stream_dsp.py check                           the DSP's part alone, all 25 streams
```

## The table

`0x672DF` runs the state `[0xD2F48]`: 8 → `0x668A0` ([title.md](title.md)), 80 → `0x72780`, 90 and 91 → `0x71090`, 100 and 101 → the
[registration](register.md), 110 → the [menu](menu.md), films → `0x77CE0`. Tables in the data object, all indexed by the place of the state in the first:

| Address | What | Entry |
|---|---|---|
| `0xD0C02` | states, 0 at the end | u16 |
| `0xD037A` | the `.LFD` file | 14 characters |
| `0xD082E` | the `FILM` | 10 characters |
| `0xCFB6A` | the stream of its CUST block, or nothing | 24 characters |
| `0xD0CB0` | the state that follows: its end, Space, left button | u16 |
| `0xD0D5C` | the same for Enter and the right button | u16 |
| `0xD0B8A` | state 390: a film for each rank in the Emperor's order | 10 characters |

- Some need a second file (cases in `0x77CE0`): 520, 581 · 590, 591, 730, 740 · 623 · 580 · 258 to 263.
- State 420 takes another arm if the later battles are there: `0x800C0` looks for `BATTLE8` to `10`, `0x800E8` for `11` to `13`.
- A film frame is 20 ticks of 250 a second, 24 in 30, 31, 32, 50, 70, 500 to 531, 550 to 591 and 700 to 730.
- The opening is 6 → 8 → 10 → 20 → 30 → 40 → 50 → 60 → 61 → 70 → 71 → 72 → 80 → 90.
- 270 has no name in the table, it comes from the tour's text, and no file has such a film.

## A scene

`0x77CE0` opens the files, adds the [lines](#lines), loads the film with `0x78580` as the callback for each block, and runs the view. The callback runs the
block's operations of frame 0 **while it loads** (the first frame does them again): so an actor that is made later already finds the layer
of the ones before it, and the sort order of equal layers follows from that.

- 130: the actor with flag 15 is [a highlight](#a-highlight).
- 390 and 420: actors are thrown away or get a picture by the pilot's rank (`0x787C4`).
- 20 and 25: the ranges of their palettes turn. In all other films, those palettes stand still.

## Never played

`0xA6228` in `0xA5F70`: one block without its resource and the film is not played at all. **409, 410 and 411** want the voices `pri10`, `pri06` and `pri05`, which no file of
the CD has, with or without a sound card. The state that follows comes at once.

## Lines

What is said, as text: `0x6F588`, `0x6FDBC`, `0x6F6B4`, `0x6FAA0`. Table `0xCE9F6`, 216 entries of 14 bytes: state, group, from, to (film frames), dx, y, style. The words are the
line (place in the table less 0, 108 or 156) of the second block of `TIETEXT<group>`; `font8`, shadow in colour `0x10`, at most three lines at a time.

- Styles 0 and 1, a storyteller: greys 16 to 31, one step a frame, two with 1, from their first frame up and to their last down.
- Styles 2 and 3, a person: colour 13 or 3. Left out if the voice is heard and the pilot has not asked for the text.
- 4 and 5: x is absolute; no entry has them.
- The rectangle that is shown ends with the last letter's column (`0x9E134`), so the shadow's last column is black in a frame in which nothing else has changed.

## Streams

The CUST block marked `0x7B` (`0x78B70`, `0x78D2C`): the whole screen from a file of the `ASTREAM` folder, one picture a film frame. **`.WRK` RESOLVED**, all 25
files, 3,746 pictures:

| | |
|---|---|
| Header, 16 bytes | u16 2, u16 number of pictures, rest unused. `A.WRK` has another one and is no stream |
| Picture | u32 length, then 40 × 25 blocks of 8 × 8 pixels (`0x89600`) |
| `0x7FFE` | the block is as in the picture before |
| `0x7FFD`, s16 | copied from the picture before, from the place + s16 |
| `0x7FFF`, s16, 8 × (mask, pixels) | the same with single pixels already there |
| other | an s16 offset, then 64 pixels: 1 = a run, even = pixels, 3 mod 4 = from the picture before, 1 mod 4 = as they are |

Quirk: the original compares half a mask with `0x0B` where `0xB0` was meant; kept. Offsets reach at most 20 lines up or down and never over the edge; a
tile of 16 × 8 pixels has at most 143 bytes. No other actor than a [line](#lines) ever lies over a stream.

Of the 1,000 blocks of a picture 514 are runs, 420 the same, 34 moved and 31 masked (means over all files); the 5,010 runs are mostly 1 to 7 pixels long. So what counts is the work between two
runs. In the translated game `0x89600` is written by hand for that: `F_89600`, `translate/rt/falcon/draw.s`, 148 cycles a run instead of 650 ([Speed](../translation.md#films-and-rooms)); difference: none, 1,000 random pictures
beside the original (`leaf.py streams`).

## A highlight

`0x64C10` draws a picture whose pixels are what lies under them plus a number: in 130 the actor with flag 15 makes what is behind it lighter by `0x70`.
**Falcon:** `layers.s`. **Difference:** none.

## Colours

VIEW operation 17 sets the target colours to black and the film's own palette, the one it was opened with (`+0x10`); in the menus that is `PLTT standard`.
Colours of type 1 leave the display alone except at half of the steps. **Falcon:** `film.s` `operation`, `palette.s`. **Difference:** none.

## Falcon

Pictures are converted once into runs of planes; the blitter shifts and masks them, all eight planes with one start. Only the tiles of 16 × 8 pixels that change are
drawn, back to front, without what a layer in front covers. Three pages, so that nothing waits for the display. While a frame waits, the lists of coming pictures are made (`idle.s`).

| Difference | Why | Kind |
|---|---|---|
| a film whose frames need more time than they have falls behind DOS on its clock and drops nothing | DOS does the same on a slow PC (film.md, Clock) | open: pace |
| the file of a stream is read ahead into 256 KB | the display must not wait for the disk | target artefact |
| 409 to 411 are a list, `never_played`; `films_check.mjs` derives them from the files of the CD | reading eight directories before each film | target artefact |

### Streams on the DSP

The 68030 sends the file's bytes; the DSP keeps both pictures, decodes, and returns tiles of 16 × 8 pixels with a bit for each half line that has changed, in planes where it has time, else as
pixels, which the 68030 turns. What the page that is drawn now lacks from the two pictures before is copied from the last page while the DSP is not ready. Without a DSP the
68030 decodes alone, exact but slower.

- 25 of 25 files without a wrong pixel in the DSP alone (`stream_dsp.py check`).
- Work for a frame, mean of all frames, against the 68030 alone: `OS1-V3` 87 and 182 ms, `SWARM` 96 and 194, `S1_V3` 87 and 151, of 80.
- Not tried: the sound DMA as the DSP's feeder would save the 68030 about 15 ms a picture. Sound will need it.

### Pace

`falcon_film.py films --pace`: every film begins with what DOS had on the display; work is what a frame takes until its picture is ready.

| Film | Work, mean / most, of | Behind DOS at its end |
|---|---|---|
| 610, a pan | 83 / 283 of 80 | +3.8 s of 34.2 |
| 623 | 109 / 114 of 80 | +3.2 s of 8.2 |
| 620, stream | 87 / 107 of 80 | +2.3 s of 16.1 |
| 10, stream | 87 / 113 of 80 | +2.2 s of 20.2 |
| title | 57 / 191 of 80 | +2.0 s of 55.4 |
| 730 | 98 / 131 of 96 | +1.9 s of 38.9 |
| 405 and 404 | 87 / 127 and 84 / 123 of 80 | +1.7 and +1.2 s of 11.7 |
| 40, stream | 96 / 109 of 80 | +1.2 s of 5.6 |
| 60 | 93 / 140 of 80 | +0.9 s of 4.6 |
| 61, stream | 81 / 102 of 80 | +0.4 s of 13.2 |
| the 67 others | below their frame's time in the mean | −0.4 to +0.9 s; 251 to 263 have 13 frames of up to 270 ms from frame 5 on, while their new pictures are converted |

Hatari as in [film.md](film.md#falcon), 16 MHz, 4 MB, VGA, no sound, cycle-exact; its GEMDOS drive takes no time, so **reading from a disk is not in these figures** (a stream needs up to 500 KB a second).

## Unproven

- A real Falcon, and its disk's speed.
- Leaving a film with a button or a key: from the code only. The program takes the same states from the tables.
- 420 with the ranks between the recorded ones.
- Wipes (`0xA010C`, indexed by type − 1), VIEW operation 16, styles 4 and 5: no film of the CD has them.
