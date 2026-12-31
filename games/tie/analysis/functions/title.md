# The title

Updated 2026-12-30. State 8, `0x668A0`: the line of the long time ago, the name that flies off among the stars, the text that climbs up the screen. No film but a program of its own on the
[film player's](film.md) actors, colours and transitions; image, addresses and evidence as there.

| | Source | Checked by |
|---|---|---|
| Reference | [`browser/tie-title.js`](../../browser/tie-title.js) | `node work/title_check.mjs` |
| Falcon | `title.s` in [`src/target/falcon/film/`](../../src/target/falcon/film/) | `python work/falcon_film.py films 8` |

**Status: RESOLVED.** All 723 pictures and palettes of 691 frames are those of DOS, on both. Recorded with `python work/dos_capture.py title`; the HTTP 500 that
stopped the first two tries earlier on 2026-12-30 did not come again, its cause is unknown.

## Frames

A frame is 20 ticks. `0x66E80` (stars), `0x66CB8` (name), `0x66B9C` (after each frame):

| Frame | |
|---|---|
| 0 | palettes `title` and `standard`; transition (2, 2); only `DELT along` |
| `0x26` | `along` is gone; transition (2, 2) |
| `0x27` | the stars and the name, at its largest |
| `0x54` | [colours](#colours) of the name begin to fade |
| `0x64` | the name is gone |
| from `0x26C` | the text gets one darker every second frame |
| `0x2B1`, `0x2B2` | the text is gone; the end |

Space and the left button lead to state 10, Enter and the right one to 100, the registration (`0xD0CB0`, `0xD0D5C`).

## Colours

The name has the colours 81 to 95. In frame `0x54` the target gets the current colours with these black, and a transition (2, 5) takes them there over the next frames.
**Falcon:** `title_frame`, `name_step`. **Difference:** none.

## The name

`DELT starwars`, 256 × 135, 9,913 pixels. Its scale begins at `0x1CC` and loses 12 a frame; from `0x27` to `0x64` that number itself gets smaller by one each
time `0x30` a frame add up to `0x100`. `0x66DFC` is the version for a slow machine, without the flight: not ported.

## Scaling

`0xA2FB8`, `0xB3CB0`: a DELT at another size, `0x100` is its own, about its middle. Every column and line is shown as often as the scale's whole part says, and once more whenever the low bytes
have added up to 256.
**Falcon:** `name_places`, `name_middle`, `name_list`; the name is put together as bits, a row at a time. **Difference:** none in the pixels.

## The text

Eighteen lines of `TEXT title` in `helv-20`, a font of 24 bits a row. `0x671FC` writes a line into one of ten slots of a page when it reaches the screen, `0x66EE0` moves it, `0x66FD4` draws all.

- A line begins 28 rows below the one before it and climbs one row a frame, in 4096ths; from the lower edge on its speed loses 16 of these every frame.
- A row on screen line y has a width of 320 − 2 · (200 − y); `0x877E0` leaves pixels out with a carried rest.
- Table `0xCE3E4`: which of the twenty rows go first as the line gets nearer to the horizon, y = 40.
- Colour `0x60` + (y − 40) / 2, less what has got darker, at least `0x60`.

**Falcon:** `text_open`, `text_step` and what follows them. **Difference:** none in the pixels.

## Unproven

- A real Falcon. The version for slow machines and what chooses it.
- Leaving the title: from the code only.
