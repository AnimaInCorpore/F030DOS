# The Tech Room

2026-12-30. DOS image and addresses as in [film.md](film.md): `Z_TIE__.EXE`, link addresses.

| | Source | Checked by |
|---|---|---|
| Reference | [`browser/tie-tech.js`](../../browser/tie-tech.js) on [`tie-film.js`](../../browser/tie-film.js) and, for the ship, [`tie-flight.js`](../../browser/tie-flight.js) | `node work/tech_check.mjs` against two recordings of DOS |
| Falcon | [`src/target/falcon/film/`](../../src/target/falcon/film/): `room.s`; for the ship [`ship.asm`](../../src/target/falcon/film/ship.asm) on the DSP with `dsp.s` beside it, and `ship.s`, `scan.s` where there is none | `python work/falcon_film.py check --scene tech` and `--scene ships` against the same recordings; `views` for every ship from other sides, `--no-dsp` for the 68030 alone; `live` and `work/falcon_mouse.py` with a mouse |

**Slice:** state 150 of the state machine `0x672DF`, function `0x6E0E0`, behind the menu's third door: a ship that turns, its
name and data, the buttons for another ship and another view, the door back. **Status:** reference and Falcon present the
same 1,129 pictures with the same 256 colours as DOS, byte for byte, in the same frames, with all 66 ships of the game. What the
recordings do not have is under [Unproven](#unproven).

## Evidence

`python work/dos_capture.py tech`: the menu, a click on door 3, then every button, short and held, eight ships, the door opened, left
again and clicked: 525 pictures, 17 of the fade in frame 0, frames 1 to 508. `ships`: the next ship after every eight frames, once round
and out: 604 pictures, 66 ships. A record also holds the ship's number, how far its text is, and the two angles; the reference has the same in every frame.

## Places

`0x6E0E0`. The pointer goes to 256,156. `BLUEPRNT.LFD`, `FILM blueprnt` with one frame. `0x6E3E4` gets each of its actors and knows
them by the word of operation 9: 3 the arrows, 5 a projector, 0xF the door, 0x19 the sign. Areas in the order they are searched; left, top, right,
bottom, the last two outside:

| Area | On release |
|---|---|
| 62, 150, 92, 164 | the ship before |
| 62, 165, 92, 178 | first angle + 0x1000 |
| 263, 150, 295, 164 | the next ship |
| 263, 165, 295, 178 | first angle − 0x1000 |
| 0, 30, 80, 116 | state 110, the menu |

The input rules are the menu's ([menu.md](menu.md#input)): a button keeps the pointer and **does what it does when it is let go, wherever the
pointer is then**. `0x6E4B8`: while it is held, ANIM `arrows` shows picture 0 to 3, 32 pixels to the left for the first two, 0x13 to the right for the others. `0x6E588` acts on it.

**Falcon:** `room_places`, `room_input`, `room_update`. **Difference:** Escape leaves the room, a target artefact; what keys do in it was not read.

## Ships

71 numbers, `[0xFB3FE]`, kept from visit to visit. 0 to 11 are ships with a file of their own, `SHIP1.LFD` to `SHIP12.LFD`; only 1 to 7
are on the CD. Then come the sets: `0x807E0` looks for `SHIPSET1` to `SHIPSET4`, there are two, with 44 and 15 ships. `0x809B8` and `0x80918` go to the
ship before and the next one, past numbers that have none and round at the ends.

`0x80AD4` takes the strings of a ship. In a `SHIPn` file `TEXT shipn` has the name as the first string of block 0, and in block 3 a file, a model's
name and the lines of data. In a set each block is a ship: name, model, lines of data; the file is `species.lfd` or `species2.lfd`. The lines end with the first empty string.

**Falcon:** `ships_load`, `ship_take`, `record_read`. **Difference:** only the two sets that exist are looked for; a set that is missing keeps the room closed. A file is read
through its `RMAP`, one record at a time.

## View

`0x78E70` makes an actor at layer 20 for the window 131, 30, 278, 200 with the step `0x79560` and the picture `0x7975C`. The step: second
angle `[0xF6546]` + 0x1F0, kept from visit to visit; first angle `[0xF6534]` − 0x40, and + 0x40 in the frames whose number has bit 0x40;
each visit begins at 0x4C00.

`0x7975C`, `0x7A438`, `0x79DEC`: the flight's renderer ([flight.md](flight.md)) with one object.

- The camera stands at 0, −0x800, 0 and looks along y. The ship is as far ahead as it is large: word 0xA of its header · 256 / 200.
- Always the finest component tree and the finest meshes. `0x79FD4` walks the tree and draws each component as it reaches it.
- The ramps are the room's own, 0x2D0 bytes from `0xD0E1E`; they are exchanged with the flight's at `0xC191C` around the drawing.
- One light, 0x49E6 along each axis. Space is colour 0: what is not the ship stays as it is.

**Falcon:** `ship_compile`, `ship_turn`; then `model_compile`, `dsp_draw`, `dsp_show` and the DSP's program, or `ship_draw`, `scan`, `paint`. **Difference:** see
[Falcon](#falcon) and [DSP](#dsp). The program refuses a model that needs what none of the 66 has: another kind of mesh than 0x83, or a part behind the eye.

## Projectors

`0x6E62C`. ANIM `projctr` three times, 33 pictures: three rounds of eleven. Operation 10 gives each its number, 0 to 2, and so its round.
In frame 0 it shows the round's first picture; then it goes one picture a frame towards the ship's number modulo 11, not round the end.

**Falcon:** `room_update`. **Difference:** none.

## Door

`0x6E6A8`. As a door of the menu, six pictures. While the pointer is on it, DELT `bluexfrt`, the sign, is shown; `0x6EA5C` writes line 0xAA of
`TIETEXT0.LFD` into the middle of it, font 0, colour 15.

**Falcon:** `room_update`, `exit_paint`. **Difference:** none in the pictures; the sounds are not ported (user decision).

## Text

`0x6E768`: the ship's name in 98, 153, 257, 161 and line 0x21, "Rotate Craft", in 98, 167, 257, 175; font 0, colour 15, in front of everything.
~~The first rectangle begins at 151~~ (first reading, 2026-12-30; the recording shows 153).

`0x6E7CC`, `0x6E820`: the data over the ship, font 1, at layer 10. A counter `[0xF599A]` runs from 0 to 319 and begins again with each ship.

| Line | At | From counter |
|---|---|---|
| the name | 30 | 8 |
| line 0x22 of `TIETEXT0.LFD` with the size | 38 | 10 |
| data, the last one ending at 0x98 | 8 lines each | 16, then 4 later each |

A line begins in colour 0x18 and goes up one colour a frame to 0x1F. From 0x8E on all of them go down again; from 0x95 there is nothing until the counter is round.
The size, `0x6EAB4`: half of word 0xC of the model's header, shifted by byte 0x20, · 0x645 / 65,536, then rounded to 5, from 100 on to 50.

**Falcon:** `room_update`, `size_write`, `label_make`, `label_draw`. **Difference:** none.

## Falcon

`TIE.TOS`, 53,537 bytes with the registration, 7,263 of them the DSP's program, and 1 MB of variables, tested with 4 MB. It needs `Z_TIE__.EXE` in the game's folder for the renderer's tables
(sines, ramps, how light changes a colour) and `BLUEPRNT`, `SHIP1` to `7`, `SHIPSET1`, `SHIPSET2`, `SPECIES` and `SPECIES2.LFD` in `RESOURCE`. They are read
when the door is entered for the first time. If one is missing that all ships need, the menu comes again.

| Difference | Why | Kind |
|---|---|---|
| a frame for which there is no time has no picture; the ship turns as fast as in DOS | with the DSP none was left out, without it most ships take longer than 80 ms, see below. The original does not make up for lost time (`0x8D370`), but in the recordings it lost none: 20 ticks a frame with every ship, in DOSBox Staging, whose clock stands still at every stop | target artefact |
| a ship is compiled when it is chosen: big-endian, only what the room shows, everything worked out that does not depend on the angle | for a picture only the work that depends on the angle is left | target artefact |
| the DSP draws the ship | [below](#dsp) | target artefact |
| the 68030 alone: edges are traced for the whole picture, the scan writes a list of runs for it, and then the runs are painted | each loop fits the 256 bytes of the instruction cache; one loop for all took 9 % longer | target artefact |
| the ship is painted into a byte a pixel (by the DSP a line, by the 68030 the whole picture) and turned into planes where it is; the rest of the page is made again only where something changed | the room behind it covers the whole display | target artefact |
| a line of data is kept as bits; its colour changes without drawing it anew | it changes in every frame of a fade | target artefact |
| no sound | user decision | open |

| Hatari, 16 MHz, 4 MB: VGA / RGB monitor | with the DSP | the 68030 alone |
|---|---|---|
| Pictures like DOS | 1,129 of 1,129 | 1,129 of 1,129 |
| Work for a picture, mean over all ships (`ships`) | **28 / 29 ms** | 95 / 88 ms |
| the most in one frame, `ships` / `tech` | 68 / 90 ms, RGB 65 / 91 | |
| TIE Fighter, the first one seen, mean | 51 / 45 ms | 173 to 178 / 160 to 163 ms, 5.7 pictures a second |
| TIE Defender near the viewer (`tech`), mean | 59 / 56 ms | 269 / 239 ms |
| Ships with a picture for each of the 12.5 frames a second (`ships`) | **66 of 66** | 14 / 21 of 66 |
| Pictures for the frames of `ships` / `tech` | 588 of 588 / 509 of 509 | |
| Frames 1 to 587 without loading, DOS 46.88 s | 46.89 / 46.88 s | 46.94 / 46.98 s |
| Another ship, its file on an emulated drive | 45 / 42 ms | |
| From the hangar's last picture to the room, files on an emulated drive | 146 / 136 ms | |

- Of the 28 ms: 1 to send the angles, 10 for what is behind the ship and the wait for the display, 13 for the ship onto the page, 4 for what is over it. Near the
  viewer the third is 32 ms: the way through the host port.
- 3 of `tech`'s 496 frames without loading, with RGB 4, have more than 80 ms of work; the next frame makes up for it.
- The 68030's figures are of the same day, before the DSP was used, with the program that is now chosen by `--no-dsp`. ~~The way into the room took 253 / 248 ms~~: a
  table that only the 68030's version needs is now made with its first ship.
- Hatari as in [film.md](film.md#falcon). These are emulator times, not a Falcon's.
- In `check` the clock stands still while a picture is written, and every frame has one. The first eight pictures, the fade from the hangar, are compared by their colours only.
- `python work/falcon_film.py views --count 12 --seed N`: every ship from its first side and eleven random ones, as they are on a page. Seeds 1 to 4: 3,168 of 3,168
  views as the reference has them, all drawn by the DSP; the 68030 alone (`--no-dsp`) 924 of 924, and all 604 pictures of `ships`.
- `live`: 447 pictures like the reference with packets through TOS's mouse vector: registration, hangar, room, next ship, one more within a single frame, one back,
  a turn let go elsewhere, the door, the hangar, the room again with the same ship, Escape.
- `falcon_mouse.py`: the program that is played, with the mouse in Hatari's window: into the room, the next ship, out by the door.

## DSP

**Target artefact**, no DOS counterpart; the routines are those of [flight.md](flight.md), each with its place in the original. **RESOLVED** in Hatari: all pictures above.

The DSP56001 has the whole ship from the model's tree to the planes of the display; the 68030 has what comes from files and goes to the page.

| | |
|---|---|
| when the room is entered | `dsp_open`: `Dsp_Lock`, `Dsp_FlushSubroutines`, `Dsp_ExecBoot` with 512 words, then the rest of the program and the tables made from the player's `Z_TIE__.EXE` |
| when a ship is chosen | `model_compile`: tree, meshes, faces and marks as pairs of 24-bit words, with every address and colour worked out |
| for each picture | `dsp_draw` sends 15 words: axes, light, eye. The DSP begins while the 68030 makes what is behind the ship |
| for each of the 170 lines | the first group of 16 pixels and how many; for each group a word with a bit for each pixel that is the ship's; if there is one, eight words for the page |
| `dsp_show` | takes them straight onto the page, over what is behind, and marks the groups of this picture and of the one before |

- **Program:** 2,360 words, 490 of them in the internal memory: the scan, the runs and the conversion. The outer memory has the rest, the tables, the model and a
  picture's lists; TOS's loader at `X:$3EA9` stays as it is.
- **A line at a time:** the DSP sorts a line's edges, paints its runs as places in a table of colours, and adds sixteen table words to a group's eight planes. No picture is kept.
- **Room:** 110 vertices and 160 faces a mesh, 50 meshes and 224 faces a ship; the game's largest have 39 and 216. `model_compile` refuses more, and the 68030 draws that ship.
- **No DSP:** if another program has locked it, if there is none, or if it does not say "TIE" when it begins, the 68030 draws everything. If it stops answering in a picture,
  that ship goes and the next one is drawn by the 68030. Both tried, with Hatari's `--dsp none` and with programs that were broken on purpose.
- **The host port:** the 68030 asks before each line and each group; the eight words of a group come without a question. The first of them is there 20 of the DSP's clocks after
  the mask was taken, the 68030 needs about 34 for one: none late in Hatari. On a real Falcon this is **unproven**.

`python work/ship_dsp.py check --count 12 --seed N` runs the same program in Hatari's DSP core without the rest of the machine: 3,168 of 3,168 views, 19.7 ms a picture in the mean
with the host's 34 clocks a word, the first line after 6.2, the longest 57.2. `profile` says where they go: 17 % the conversion to planes, the largest single part.

## Unproven

- A real Falcon, and a real mouse; there above all the DSP's words that are read without a question.
- What keys do in the room.
- The step's other kinds of view (`0x79560`, word `+0x48` other than 2) belong to other rooms and are not ported.
- That the original keeps its 12.5 frames a second with every ship on a PC of its time. It would then turn slower than here.
