# The main menu

Updated 2026-12-30. DOS image and addresses as in [film.md](film.md): `Z_TIE__.EXE`, link addresses.

| | Source | Checked by |
|---|---|---|
| Reference | [`browser/tie-menu.js`](../../browser/tie-menu.js) on [`tie-film.js`](../../browser/tie-film.js) | `node work/menu_check.mjs` against a recording of DOS |
| Falcon | [`src/target/falcon/film/`](../../src/target/falcon/film/): `menu.s`, `pointer.s` and the film player | `python work/falcon_film.py check` against the same recording; `live` and `work/falcon_mouse.py` with a mouse |

**Slice:** state 110 of the state machine `0x672DF`, function `0x70820`, for a new pilot: the hangar, six
doors, the sign, the pointer, the click. **Status:** reference and Falcon present the same 130 pictures
with the same 256 colours as DOS, byte for byte, in the same frames, and end in the same one with
the same next state. What the recording does not have is under [Unproven](#unproven). Before the menu and behind door 5
is the [registration](register.md), behind door 3 the [Tech Room](tech.md).

## Evidence

`python work/dos_capture.py menu` drives the original from the logo through the registration of a new
pilot to the menu, moves the pointer over all six places and clicks. 45 s, 130 pictures: 17 of the
fade in frame 0, then frames 1 to 113. A record also holds the input that the game took for the
frame (`[0xD2BE2]`, `[0xD2BF8]`), where it drew the pointer (`[0xD2E62]`) and the pilot's tour.
The harness writes the pointer and the button into the variables of the game's mouse routine
`0x8F2A4`. A click needs its place at `[0xD2BEA]` as well: without that the game took it at 0,0.

## Setup

`0x70820`. The pointer goes to 190,100. `MAINMENU.LFD`, `FILM mainmenu` with one frame: transition
(2, 2), palette `main-1`; DELT `main-1` and `main-2` at layer 20, which cover the display; ANIM
`m-hang-d` and `m-door-1` to `-7` at layer 10; DELT `plug` at 5 and `maintitl` at 1. DELT `title`, the sign, is made
after the film and lies in front. The doors are found by name; each has six pictures.

Operation 9 on `plug` writes the actor's word `+0x5A`, which only callbacks read; `plug` has none.

**Falcon:** `menu_load`, `menu_play`. **Difference:** none in the program that is played, where the registration comes before it. ~~Entered from the
logo~~: only the check of this one scene still does that, so the first half of its fade begins from another picture.

## Frame

`0x9F3C0`, the order inside one frame: take the input (`0x8EFE8`); input areas (`0xAB5A8`) and film step;
updates of the areas (`0xABB4C`), callbacks of the actors, sort; draw; wait for the 20 ticks; present
with the pointer; the view's callback. **A door opens in the frame that takes the pointer.** The view's
callback `0x70C8C` shows the pointer after frame 0, so the fade is without it. The view ends after
the frame in which `0x9F15C` got a next state; that frame is presented.

**Falcon:** `film_play` with `menu_on` and `menu_scene`. **Difference:** frames in which nothing changes are not drawn
again, see [Falcon](#falcon).

## Places

Areas in the order they are searched; left, top, right, bottom, the last two outside.

| Door | Area | State after a click | Text |
|---|---|---|---|
| 0 | 14, 28, 170, 64; only during a tour of duty | 180 | not ported |
| 2 | 82, 64, 128, 90 | 160 | 0x2A for a new pilot; 0x2C if `[0xFAE31+tour]` is 1; 0x2D if `0x81828` finds no tour |
| 3 | 220, 64, 260, 90 | 150 | 0x25 |
| 4 | 272, 68, 304, 94 | 140 | 0x26 |
| 5 | 0, 110, 34, 146 | 101 | 0x27 |
| 6 | 44, 96, 82, 126 | 120 | 0x28 |
| 7 | 130, 86, 168, 106 | 130 | 0x29 |

Door 1 (text 0x24) has no area. Callback `0x70CC0`: the door's and the sign's `+0x5A` = 1, the sign's
`+0x5C` = door; at a release the area's `+0x1F` = state. `0x70DD4` hands that to `0x9F15C`.

**Falcon:** `places`, `menu_input`, `menu_update`. **Difference:** only states 150, the [Tech Room](tech.md), and 101, the [registration](register.md), are ported. A click on
another door ends the menu as in DOS, and it comes again.

## Input

`0x8F5A8` takes the mouse for a frame: buttons that were down since the last one, with the place
where they were; a release between two presses is not lost. `0xABC00` makes 1 (down), 2 (held) and
3 (up) of it. `0xAB5A8`: a press on a type-4 area keeps the pointer (`[0xD300C]`); the area gets every
frame until the release, **which counts even if the pointer has left it**. Both buttons act.

**Falcon:** `mouse`, `mouse_take`, `place_take`. **Difference:** a step of the mouse is a pixel; DOS
scales by `0x8FD08`, not read. Escape ends the program, a target artefact: what keys do in the menu was not read.

## Doors

`0x70FF8`: with `+0x5A` set the next picture up to the last, and the word is cleared; else one back
down to the first. Sounds at the ends are not ported (user decision).

**Falcon:** `menu_update`. **Difference:** none in the pictures.

## Sign

`0x70E14` shows it in every frame with `+0x5A` = 1. `0x70E78` draws the DELT, then the text in the middle of
its box twice: one to the right and down in colour 16, then in colour 15. The box is left to
right + 1 and top to bottom + 1; halves are rounded down.

**Falcon:** `sign_paint`, `sign_middle`. **Difference:** the text is drawn into the converted picture, once for
each place.

## Text

`0x6FC24(i)`: a table gives the file, a counter made at the start (`0x6F4C5`) the line in it. The
menu's are lines `i` of the first block of `TIETEXT0.LFD`, `TEXT tietext0`. A block is a word of
length and lines that end with 0.

**Falcon:** `text_line`. **Difference:** only lines of the first block are looked up.

## Font

**`FONT` RESOLVED**, 5 of 5 records fill their length: u16 first character, count, bits of a row,
height, base line, 0; a byte of width for each; then `height` rows of `bits / 8` bytes for each, the first
pixel in the highest bit. Font 0 is `font8` of `EMPIRE.LFD`, font 1 `font6` (`0x65DA6`). Letters are one
pixel apart (`0x9C9C3`). `0x9D4D0` measures, `0xB2A80` draws; characters outside the font are left out.
In a text, bytes 1 and 2 change the colour: not used by the menu, refused by the reference. The registration draws with a
[shadow](register.md#drawing) (font `+0x18`), which the reference's `Font` has as well.

**Falcon:** `font_load`, `font_use`, `text_width`, `text_draw`; `label_make` in the Tech Room, `canvas_text` in the registration. **Difference:** all take fonts of 16 bits a row only.

## Pointer

`XCURSOR.C`. The first of two 16×16 pictures in the program (`0xD2C60`), chosen by `0x9B72A(0)`: an
arrow of 13 lines, colour 15 with a rim of colour 2, tip at 0,0. Reference and Falcon make it from
that rule. `0x9B965` draws it and keeps what was under it. While the game waits for the next
frame, `0x8D3AC` → `0x8F20C` → `0x9B8FD` moves it on the display, so it is not bound to the 12.5 frames.

**Falcon:** `pointer.s`. **Difference:** the vertical blank moves it, also while a frame is being made.

## Falcon

`TIE.TOS`, 53,537 bytes with registration and Tech Room, tested with 4 MB: the logo, the registration, then the menu. For logo and menu it reads
`LOGO`, `MAINMENU`, `EMPIRE` and `TIETEXT0.LFD` from `RESOURCE`. A key ends the logo, Escape the menu.

| Difference | Why | Kind |
|---|---|---|
| `main-1` and `main-2` are kept as a page; when a door or the sign changes, the groups under it are copied from there and what lies over them is drawn again | drawing the whole hangar took 71 ms on average on a VGA and up to 91 of the 80 there are | target artefact |
| the pointer is put on the shown page and taken off in the vertical blank | it never is in a page that is being drawn, and moves at the monitor's rate | target artefact |
| no title between logo and registration; behind the doors only the Tech Room and the registration | not ported yet | open |
| a pilot with a tour gets the texts of a new one | not ported yet | open |
| no sound | user decision | open |

| Hatari, 16 MHz, 4 MB | Pictures like DOS | Work for a frame with something new, mean | Most | Frames 1 to 113 |
|---|---|---|---|---|
| VGA monitor | 235 of 235, logo and menu | 22.2 ms | 55.9 ms | 2,253 ticks, DOS 2,244 |
| RGB monitor | 235 of 235 | 23.8 ms | 51.6 ms | 2,253 ticks, DOS 2,244 |

- Hatari as in [film.md](film.md#falcon). These are emulator times, not a Falcon's.
- The most is frame 1, which fills the second page; it is the nine ticks. DOS's clock stood still while it was recorded.
- In the check the first eight pictures are compared with the logo's last picture and the first half of a fade from it.
- `falcon_film.py live`: 447 pictures like the reference with packets through TOS's mouse vector and keys: a pilot deleted and a new one signed in
  ([register.md](register.md#falcon)), both far corners, a press on door 6 let go elsewhere, a click between two frames, two visits to the
  [Tech Room](tech.md#falcon), one through door 5, Escape.
- `falcon_mouse.py`: the program that is played, keys, moves and clicks through Hatari's keyboard processor.

## Unproven

- A real Falcon, and a real mouse.
- Door 0 and the texts 0x2B, 0x2C, 0x2D and 0x24: they need a pilot in or after a tour.
- What keys do in the menu, and the speed of the mouse in DOS (`0x8FD08`, `0x8F36C` for a joystick).
- What DOS shows between a click and the next scene.
