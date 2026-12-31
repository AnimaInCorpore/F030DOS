# The film player, and the LucasArts logo

Updated 2026-12-30. The menu, the Tech Room, the title and all animations play on it: [menu.md](menu.md), [tech.md](tech.md), [title.md](title.md), [films.md](films.md). DOS image `game/SWTieCD/TIECD/Z_TIE__.EXE`, SHA-256
`3ed63f4c40513e1a23a847359a3c8b8c6370ba956d49f2fa28147fa8d58f847f`.
Addresses are link addresses: code from `0x10000`, data from `0xC0000`
([ztie.md](../ztie.md) §4). In DOSBox Staging DOS/4GW put the code `0x1EA000` and the data
`0x1E5000` higher.

| | Source | Checked by |
|---|---|---|
| Reference | [`browser/tie-film.js`](../../browser/tie-film.js) | `node work/film_check.mjs` against a recording of DOS |
| Falcon | [`src/target/falcon/film/`](../../src/target/falcon/film/) | `python work/falcon_film.py check` against the same recording |

**Slice:** `LOGO.LFD`, `FILM logo_f`, 73 film frames: scene 6 of the scene function `0x77CE0`, the
first thing the game shows. **Status:** reference and Falcon present the same 105 pictures with the
same 256 colours as DOS, byte for byte, in the same film frames. What the logo does not use is
refused by the reference and listed under [Unproven](#unproven).
**Since then** the 77 recordings of [films.md](films.md) have proven the rest of what the CD's films use; it is said here where it belongs.

## Evidence

`work/dos_oracle.py` runs a copy of the game in DOSBox Staging 0.83.1 with the player's CD image
mounted and reads the guest's memory over DOSBox's HTTP interface. `work/dos_capture.py` stops the
game at `0x9FFEC`, the end of each step of the present routine, through a small wait routine in the
unused tail of the code object's last page. The routine puts the game's 250 Hz counter back, so a stop takes none of
the game's time. A record is the VGA's 64,000 bytes, the 256 colours last written to the DAC
(`[0xD2C58]`), the film's frame, the step and the clock.

```text
python work/dos_capture.py logo            105 pictures, 25 s
python work/dos_capture.py logo --times    ticks from film frame to film frame, nothing stopped in between
```

Recorded without a sound card. The recording stays in `build/`, out of the repository.

## Resources

`XRES.C`. A resource is found by type and name in the open `.LFD` files. `logo_f` takes its images
and palettes from `LOGO.LFD`, `DELT stars` and the colours before the film, `PLTT standard`, from
`EMPIRE.LFD`.

**Falcon:** `film.s` `find_resource`. **Difference:** both files are loaded whole and searched in a
fixed order; DOS has a resource list. Unproven for a name that several open files have.

## Load

The film's blocks become film objects with a type, the place of the next operation and a pointer to
an actor or palette. New actors go into the actor list before those of the same layer
(`0x910A8`), so **the later block is further back**. All are created hidden.

An actor that a scene adds later (`0x910A8`) goes the same way: before the first one that does not lie further back.

**Falcon:** `film.s` `film_load`. **Difference:** none that can be seen; a film with other block
types is refused. The callback of a scene gets every block's frame 0 already here: [films.md](films.md#a-scene). DOS loads a film each time; here the menu's and the room's stay in memory, `film_keep` and `film_take` exchange them.

## Frame

The view's loop `0x9F3C0`, once per film frame:

1. `0x9F774`: view scroll, film step `0xA6744`, step of the actors that belong to no film `0x915FC`.
2. `0x9F7A8`: callbacks, then the actors are sorted if an operation 6 asked for it.
3. `0x9F4E4`: clear the canvas; `0x9F53C`: draw.
4. `0x9F760`: wait for the frame's end, then present `0x94258` → `0x9FDC0`.
5. Frame + 1.

**Falcon:** `film.s` `film_play`. **Difference:** no views, scroll, callbacks or dialogs; the logo has none.

## Step

`0xA8268`. If no transition is running, the target palette `[0xD2C54]` and the old one `[0xD2C50]`
become the current one `[0xD2C4C]`. Then every block in file order:

- **An actor moves first, then gets its operations** (`0xA8760` calls the actor's own step function
  at `+0x6E` before it looks at them). So a new speed acts from the next frame on. Corrected the same day: the first reading was
  that `0x915FC` moves film actors after the film step; the recording showed every new speed one frame later.
- `0xA8C70` takes the block to the frame's operations; they run up to the next operation 3 or 2.

Last, the colours: with an operation 18 the asked transition begins; without one, a changed target
palette is queued as an instant change.

**Falcon:** `film.s` `film_step`. **Difference:** none.

## Operations

Dispatch `0xA8490` (VIEW), `0xA865C` (PLTT), `0xA8760` → `0xA8858` (actors), `0xA89B4` (VOIC).
The whole table is in [LFD.md](../LFD.md) §6b. The logo uses 4, 5, 6, 7, 8, 11, 13, 15 and 18, and
sound operations; the other films also 9, 10, 14 (mirrored) and 17 ([films.md](films.md#colours)). 12 is only in `train`, the training room's film, not ported yet; 16 is in none.

9 and 10 set two words of the actor, `+0x5A` and `+0x5C`, that only a scene's callbacks read. The menu's film has a 9 without one; the Tech Room
knows its actors by 9 and numbers its three projectors with 10.

**Falcon:** `film.s` `operation`. **Difference:** the sound operations do nothing (user decision: no
sound in the first implementation).

## Motion

`0x920F0`, `0x92294`. Place, speed and an ANIM's picture number are words with a second word of
256ths: part += part of the speed; whole += speed + part / 256 rounded to zero; the part keeps the
rest and its sign. An ANIM's picture number then wraps at the number of pictures.

**Falcon:** `film.s` `actor_step`. **Difference:** none. The clip window's own speed (operation 12)
is not ported.

## Delt

`0xA2B08`, blitters `0xB3584` and, with clipping, `0xB3605`. Spans of a place and pixels, plain or run-length
coded, [LFD.md](../LFD.md) §2. Pixels between them stay as they are.

Operation 14 turns the picture over inside the actor's box, across, down or both (`0xA2C4C`, `0xB3790`, `0xB39B0`). Quirk, kept: a mirrored picture that is not all
inside its window ends one column and one line too early.

**Falcon:** `draw.s` `delt_convert`, `delt_draw`, in animations `layers.s`. **Difference:** see [Falcon](#falcon). The scale is the title's only:
[title.md](title.md#scaling).

## Anim

`XACTANIM.C`. One DELT per picture; the actor's state word chooses. **Falcon:** `film.s` `film_load`.

## Draw

`0x914C0`. The list from its front; the stable sort `0x924BC` puts **the highest layer at the front, so
at the back of the picture**. `0x9F280` intersects the actor's clip window (left, top, right, bottom;
the last two exclusive) with the view.

**Falcon:** `draw.s` `draw_actors`, `film.s` `actor_sort`. **Difference:** none.

## Palettes

Records hold eight bits a channel; `0x97B7F` ff. shifts them right by two at loading. Everything after
that has six. Operation 15 (`0x9A270`) copies a record into the target palette. `0x99430` compares
with what the DAC has and writes only the changed range, after waiting for the vertical retrace
(`0x8FE4C`): **no change, no wait**.

A palette has ranges of colours that turn. Only the films 20 and 25 let them: [films.md](films.md#a-scene).

**Falcon:** `palette.s`, `hw.s` `colours_set`. **Difference:** the display gets all 256 colours.

## Transitions

Operation 18 names one for the image and one for the colours (`0xA7D00`, `0x9F9F8`). Steps
(`0x9FB60`): 1 for type 1, 16 for type 2, 32 for the others. Step 0 counts too, so type 2
has 17.

- Image type 2 (`0xA0170`): the new picture at half of the steps, and again at the last.
- Colours type 2 (`0x9FB94`): to black in the first half (`0x9A904`), from black in the second
  (`0x9AA3C`). Type 5: from the old palette to the target (`0x9A7A0`). Type 1: at once.
- Level = max(1, 256 · step / steps); colour = a + (b − a) · level / 256, rounded to zero.
- **Colours type 5 with an image type up to 3 is spread over the following film frames, one step in each**
  (`0xA7D00` sets `[+0x27]` to 0). All others run inside one film frame.

The logo has `(2, 2)` in frames 0 and 72, `(2, 5)` in frame 18.

**Falcon:** `palette.s` `transition`, `colour_step`; `film.s` `film_play`. **Difference:** none for the pairs that films have: image types 1 to 3 with colours of type 1, 2, 3, 4 and 5 (3 only to black, 4 only from it).
**Corrected 2026-12-30:** the table of the wipes `0xA010C` is indexed by the type less one; ~~by the type~~. No film of the CD has a wipe.

## Clock

Interrupt 8 (`0x8D520`) at 1193182 / 4773 = 249.99 a second counts `[0xFB650]`. `0x8D370` waits until
20 of them (`[0xD2B82]`) have gone by since it last returned, 80 ms; what a frame took too long is not made up for.
Steps of a transition wait for a retrace each, 70.086 a second.

**Falcon:** `hw.s`. MFP timer A at 250.98 a second, of which 65,276 in 65,536 count. Retraces are
counted on the same clock, so a fade is as long on every monitor.

## Leaving

`0x66338`, called by the view's callback `0x78500`. **Enter or the right button** go to the state in
`0xD0D5C`; **Space, the left button or the film's end** to the one in `0xD0CB0`. After the logo that is
state 7, `perelogo`, which `0x78520` replaces by 8, the [title](title.md): `perelogo` is never shown, and its file is not
on the CD.

**Falcon:** `main.s` `state_play`, `scene.s` `scene_play`. **Difference:** none in the states; which key or button was pressed is read, not recorded.

## Falcon

Target: MC68030, supervisor mode, flat ST-RAM; vasm (Motorola syntax, `-m68030`, ELF) and vlink to a TOS
program, `TIE.TOS`, 53,537 bytes with registration, menu and Tech Room, tested with 4 MB. It runs in the player's `TIECD` folder and
reads the logo from `RESOURCE\LOGO.LFD` and `RESOURCE\EMPIRE.LFD`.

| Difference | Why | Kind |
|---|---|---|
| 256 colours in eight planes | fades are writes to the colour registers | target artefact |
| a picture is converted once into groups of sixteen pixels with a mask, and again only when its picture, x or side clipping changes | converting what changed in every frame took 92.6 ms of the 80 there are; the starfield, half of all groups, only moves up and down | target artefact |
| two pages, shown at the vertical blank | the VGA is written while it is shown | target artefact |
| VGA monitor: 320×240 with the 200 lines in the middle | no 200-line mode there | target artefact |
| no sound | user decision | open |

`falcon_film.py check` reads every picture back from the display's base address and colour registers and
compares it with the recording of DOS.

| Hatari, 16 MHz, 4 MB | Pictures like DOS | Work for a film frame, mean / most | Frames 1 to 72 |
|---|---|---|---|
| VGA monitor | 105 of 105 | 43.0 ms / 57.7 ms | 1,480 ticks, DOS 1,479 |
| RGB monitor | 105 of 105 | 43.6 ms / 62.3 ms | 1,480 ticks, DOS 1,479 |

- Hatari: the patched one of F030Arcade, binary of 2026-12-28, SHA-256 `c01bdebf1a372a2a…`
  (sources at `bb1c5b80`), CPU and Videl contention cycle-exact. These are emulator times, not a Falcon's.
- The first frame takes 160 to 166 ms, before anything is shown: both starfields are converted.
- The closing fade takes 76 ticks, in DOS 77.

## Unproven

- A real Falcon.
- Operation 12 (`train`), 16 and wipes (in no film) and sound: from the code only. ~~All films but five, operations 14 and 17, flips, scale, other transitions, CUST blocks~~: proven the same day, [films.md](films.md),
  [title.md](title.md).
- 524 of the 9,775 times lie at or beyond their film's frame count. They are never reached if a film
  ends at its count; not checked in DOS.
- Leaving the logo early: read, not recorded.
