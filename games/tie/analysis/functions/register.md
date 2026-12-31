# The registration

2026-12-30. DOS image and addresses as in [film.md](film.md): `Z_TIE__.EXE`, link addresses.

| | Source | Checked by |
|---|---|---|
| Reference | [`browser/tie-register.js`](../../browser/tie-register.js) on [`tie-film.js`](../../browser/tie-film.js) and the fonts of [`tie-menu.js`](../../browser/tie-menu.js) | `node work/register_check.mjs` against three recordings of DOS |
| Falcon | [`src/target/falcon/film/`](../../src/target/falcon/film/): `register.s`; keys in `tap.s` | `python work/falcon_film.py check --scene register`, `erase` and `reg2` against the same recordings; `live` and `work/falcon_mouse.py` with mouse and keys |

**Slice:** states 100 and 101 of the state machine `0x672DF`, function `0x7A4C0`: the desk where a pilot signs in, before the main menu
(100) and behind its door 5 (101). The list of pilots with its pages, the field for a name, what the Empire knows of the pilot, the dialog
that deletes one, the door and its guard, and the pilots' files. **Status:** reference and Falcon present the same 691 pictures with the same
256 colours as DOS, byte for byte, in the same frames, and leave the same files behind. What the recordings do not have is under [Unproven](#unproven).

## Evidence

`python work/dos_capture.py register`, `erase` and `reg2`. The pilots are made by the recorder in the copy that the game runs
from: active, captured and killed ones, one with the highest score there can be, names of one letter and of eight wide ones, enough for a second page.

| Recording | Pictures | What is in it |
|---|---|---|
| `register` | 300 | state 100 with nobody signed in: the guard, lines and pages, a captured and a killed pilot, the whole display, out by the door |
| `erase` | 175 | state 100: a pilot chosen and deleted, the dialog left with No and with Yes, a click beside it, a new name typed, signed in with Enter |
| `reg2` | 216 | state 101 from the menu, with a file that is too short: the last pilot shown at once, keys that count and keys that do not, a new pilot |

**A record belongs to a picture and holds what the game took before it**: place, buttons and key, where it drew the pointer, which half of its half
second the cursor was in, the pilot chosen, the line at the top, how far the display is, whether the dialog is open. `<name>.pilots.json` has the files before and after.
Pictures are counted, not frames: the dialog shows some without a frame.

## Setup

`0x7A4C0`. `0x80714` first deletes `__temp__.tfr`. The pointer goes to 124,106. `REGISTER.LFD` has a film for each state: `register` with 30
frames, `reg2` with one. Both: transition (2, 2); palettes `reg-desk` (32 to 239) and `range` (240 to 255); DELT `reg-bak1` at layer 100, `reg-bak2`
at 90; ANIM `reg-trpa`, the guard, at 10; `reg-head`, which moves in `register` until frame 29; three times `reg-btns`, numbered by operation 10
in the actor's word `+0x5C`; `reg-dora`, the door, hidden. DELT `symbols` is made and never shown.

**Falcon:** `desk_visit`, `desk_actors`. **Difference:** none in the pictures.

## Places

Left, top, right, bottom, the last two outside. A new area goes to the front of the list, so input, updates and drawing take them **last made first**:

| Area | Place | Type | What it does |
|---|---|---|---|
| "Delete Pilot" | 148, 189, 200, 198 | 3 | only with a pilot chosen: the dialog |
| display | 149, 102, 201, 188 | | none |
| page on | 117, 189, 127, 197 | 3 | |
| page back | 75, 189, 85, 197 | 3 | |
| name | 75, 176, 127, 186 | 2 | looks the name up again |
| list | 75, 102, 127, 174 | 2 | chooses a pilot |
| door | 240, 80, 320, 150 | 4 | state 110, the menu |

**Falcon:** `desk_places`. **Difference:** none.

## Frame

`0x9F3C0`, as in [menu.md](menu.md#frame): take the input, hand it to the areas, the film's step, the areas' updates (`0xABB4C`), the actors' callbacks,
sort, draw the actors, draw the areas, wait for the 20 ticks, present, the view's callback `0x7A93C`. That callback opens the list of pilots after frame 0 and,
in state 100 only, moves the pointer to 160,130; in every frame it looks the name up and shows or hides "Delete Pilot".

**Falcon:** `desk_input`, `desk_update`, `desk_draw`. **Difference:** only what changes is drawn, see [Falcon](#falcon).

## Input

- **Buttons:** `0xABC00` keeps which one began (`[0xD3010]`). A press gives the area the button until it is let go (`0xAB5A8`, `0xABE68`, `0xABE88`, `0xABEA4`).
- **Keys** are asked for only in frames in which no button is down or let go. The game drops a key from the buffer that is the same as the one before (`0x8F0D2`).
- **Enter is the right button** for one frame (`0x8F144`, while `[0xD2C0A]` is set), and every other key moves the pointer to 280,115, onto the door
  (`0x8F688`). So a name and Enter sign the pilot in.
- Escape goes to `0x9F14C`, the view's default next state: not recorded.

**Falcon:** `key_take`, `desk_input`; `keys_on` in `tap.s`. **Difference:** Escape is a target artefact: before the menu it ends the program, behind door 5 it goes back to the
menu. A key that is held repeats at TOS's rate.

## Pilots

`0x7BD28` looks for `*.tfr`; `0x7BE54` reads the first 0x788 bytes of each. **A file that is shorter keeps its line in the table with an empty name**, and `0x7BC00`
passes over it when it counts pilots. `0x7C078` compares the last pilot's name (`[0xD14D6]`) with the whole table and uses the number it finds as a number of pilots:
**with a broken file before it the original shows the wrong pilot.** `reg2` has that, and both versions do the same.

**Falcon:** `pilots_open`, `pilot_entry`, `pages_count`. **Difference:** looks at 256 files at most. The order is the drive's own, as in DOS; DOSBox sorts.

## Record

**`.TFR` PARTIALLY RESOLVED**: 0xF10 bytes, the pilot's record of 0x788 twice. In memory it is at `0xFABC8`:

| Offset | Meaning |
|---|---|
| +1 | what became of him: 0 active, 1 captured, 2 killed |
| +2 | rank, line 1 + rank of the texts |
| +3 | level, line 0x1D + level; also `[0xF5042]` |
| +4 | score, 32 bits, lowest byte first |
| +0x5A to +0x65 | 2 in a new record |

The four files that come with the game fit: `NEWACE7` and `NEWACE10` are new pilots, `TOPACE7` and `TOPACE10` have rank 5 and 1,000,000 and 1,600,000 points.
The rest is 0 in a new record and not read here. `0x801B4` makes an empty one, `0x80244` reads a file's first, `0x8030C` and `0x80374` write one: for a
file that is there already only the first record and the second one's level are new.

**Falcon:** `record_clear`, `pilot_load`, `pilot_create`. **Difference:** the files are in the program's folder and the same byte for byte, so either version can read the other's.

## Name

`0x7C288`, `0x7C408`: letters, digits, `-` and `_`, as capitals, eight at most; Backspace and Delete take the last one away. `0x7B270` sets the display going
again, `0x7B2CC` looks for the name among the pilots and turns to his page. `0x7B3B0` draws it with `font8` in colour 7 at 2,1 and, while there is room for a letter,
a cursor five pixels long, on for a quarter of a second and off for one (`0x8F930`: bit 6 of the 250 Hz clock).

**Falcon:** `name_key`, `pilot_look`, `name_paint`. **Difference:** none.

## List

`0x7AEA4`: the line where the button is **let go**, also from outside the area: `(y − 102 + 6) / 7 − 1`, 0 to 9. `0x7AF6C` draws ten lines in `font6`, seven pixels
apart: colour 14 for the pilot chosen, 4 for one that is captured or killed, else 15, with a [shadow](#drawing).

**Falcon:** `list_event`, `list_paint`. **Difference:** none.

## Pages

`0xACF30`, `0xAD308`: a button is down while the pointer is in it and acts when it is let go there. `0x7B0A0` turns the page, round at both ends, and shows the button's
picture. `0x7AC80` writes page and pages into 92, 192, 111, 196, if there is more than one.

**Falcon:** `button_event`, `page_turn`, `button_face`, `page_label`. **Difference:** the number is written once for each page and then copied.

## Display

`0x7B490` counts the frames from the choice of a pilot, up to 0x100; all that `0x7B4DC` draws follows from that number `n`:

| n | Drawn by | |
|---|---|---|
| 0 | `0x7B578` | two lines of title, a letter more in each frame, the second from n = 4 |
| 2 | | the pilot's file is read |
| 0 to 15 | `0x7B710` | a line of text in four colours, one after the other; two lines that grow to the area's width |
| from 8 | | the ground turns from colour 0x10 to 0xF0, two rows a frame; the name fades in |
| from 16 | `0x7B858` | for a captured or killed pilot the lower line gives way by six rows, then his fate stands there and blinks |
| after that | `0x7B9B8` | eight lines run down and uncover rank, score and level, two rows a frame |

Nothing is drawn below the area: with the six rows more, the last lines are cut (`0x94098`).

**Falcon:** `shown_paint`. **Difference:** none in the pictures. A text that is too wide is cut there by whole letters, in DOS by pixels; none is that wide here.

## Dialog

`0x7C4A8`, `0x7C50C`, `0x7C688`, in the loop `0xA0B2C` of its own: 70, 77, 250, 123 with Yes at 74, 103, 124, 119 and No at 196, 103, 246, 119. The pointer goes to
160,100, afterwards to 160,180. **It shows a picture for every input it takes, 20 ticks each, and everything behind it stands still.** Three things are only seen in a recording:

- its first picture has the areas drawn again over the last picture, not the actors;
- after the answer there is one more with the dialog, and at once, 0 or 1 tick later, one with what was there before; then the frame's own;
- only Yes and No act. A click beside them does nothing.

Yes deletes the file. `0x7BF14` empties the line in the table, keeps the page if it still exists, and clears the record. Text and button for
"Revive" are in the program, but nothing calls `0x7BFF0` in this build.

**Falcon:** `desk_dialog`, `dialog_paint`, `desk_refresh`, `pilot_forget`, `delete_label`. **Difference:** none in the pictures.

## Door

`0x7AD2C`, `0x7AE3C`: over the door, `0x7AC10` lets the guard step aside if there is no name, or if the pilot is captured or killed: he comes in front of it, and a
click does nothing. Else the door opens (`0x7AB60`), once the guard is back. A click writes the last pilot's name, makes a file for a new one, reads it, and the
next state is 110.

**Falcon:** `door_event`, `desk_update`. **Difference:** none.

## Drawing

`0xA4A8C` fills, `0xA49C4` draws a line, `0xA4C28` and `0xA4E18` a box with one side lit, `0xA4AE8` an outline, `0x9E9D0` the dialog's frame, `0x9E89C` a
button, `0x9EA88` its text. The colours have roles, set by `0x9DDAC` at `[0xD2EE8]`: 0, 0x12, 8, 0x17, 7, 0x1C.

**A text's shadow:** between `0x9CF70` and `0x9CFF0` a font (`+0x18`) draws colour 0x10 a pixel to the right and one below each of its pixels (`0xB2A80`), and a text in the
middle of a box counts as one pixel wider and higher. The list, the page's number, the display's data and the dialog's title have it.

**Falcon:** `canvas_fill`, `canvas_rim`, `canvas_text`. **Difference:** see the next section.

## Falcon

Part of `TIE.TOS`, 53,537 bytes with this room. It reads `REGISTER.LFD` from `RESOURCE` and the pilots from its own folder, where it **makes, reads and
deletes** `.TFR` files as the original does, `__TEMP__.TFR` at the start.

| Difference | Why | Kind |
|---|---|---|
| the two pictures that stand still are kept as a page; under something that changes the groups are copied from there | as in the [menu](menu.md#falcon) | target artefact |
| list, name, display and dialog are drawn with a byte a pixel, converted, and kept as planes until something in them changes | letters and boxes of any place are simple there; most frames change one of them or none | target artefact |
| Escape | see [Input](#input) | target artefact |
| after the menu's door 5 the pilot who signed in is known, as in DOS; the menu does not use him yet | its other texts need a tour | open |
| no sound | user decision | open |

| Hatari, 16 MHz, 4 MB | `register` | `erase` | `reg2` |
|---|---|---|---|
| Pictures like DOS, VGA and RGB | 300 of 300 | 175 of 175 | 216 of 216 |
| Files like DOS | 13 of 13 | 13 of 13 | 14 of 14 |
| Work for a frame with something new, VGA, mean / most | 30.6 / 69.1 ms | 31.9 / 70.1 ms | 34.3 / 85.5 ms |
| the same, RGB | 29.5 / 64.8 ms | | |
| All frames after the first, DOS and Falcon alike | 22.56 s | 12.40 s | 15.84 s, Falcon 15.85 |

- Hatari as in [film.md](film.md#falcon). These are emulator times, not a Falcon's.
- One of `reg2`'s 198 frames has more than 80 ms of work; the next makes up for it.
- The first frame takes 346 ms (RGB 324), before anything is shown. The second reads the pilots: 58 to 75 ms, from an emulated drive.
- From the hangar's last picture to this room, files on an emulated drive: 87 ms.
- `erase` also passes with `--no-dsp`: the room does not use the DSP.
- `live`: 447 pictures like the reference with packets through TOS's mouse vector and keys through its keyboard buffer, ten visits to rooms from the registration to Escape,
  on VGA and RGB, and the same 13 files.
- `falcon_mouse.py`: the program that is played: a new pilot typed and signed in through Hatari's window, his file on the disk, then menu and Tech Room.

## Unproven

- A real Falcon, a real mouse and keyboard.
- Escape in DOS, and both mouse buttons at once: from the code only.
- That a text is cut at its area's edge: seen for the display's lines, for letters only read (`0x9D994`).
- What the rest of a pilot's record means. The rooms that write it are not ported.
- A drive that is full or write-protected.
