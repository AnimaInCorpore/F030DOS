# The opening: logos, title, intro, menu, credits

Updated 2026-12-26. DOS image `work/extracted/D3/UW2.EXE`, SHA-256
`b07d9fde7bfb8a44e0c75388ad1bbbcd99207841f056f711a78ea51af90ea120`. All addresses are
file offsets in it.

| | Source | Checked by |
|---|---|---|
| Reference | [`browser/uw2-opening.js`](../../browser/uw2-opening.js) | `node work/opening_check.mjs` against recordings of DOS |
| Falcon | [`src/target/falcon/opening/`](../../src/target/falcon/opening/) | `python work/falcon_opening.py check` against the reference |

**Status:** five scenes and a route with keys and mouse agree from their first call to the last.
What no recording meets is listed under [Unproven](#unproven).

## Evidence

`work/dos_tap.py` runs a copy of the game in DOSBox Staging with the first instruction of 58
functions replaced by an interrupt. A resident recorder (`work/dostap/uwtap.s`) writes every
call with its tick and arguments, the palette in use at every `dac_set`, and the VGA's memory,
registers and DAC whenever the game polls after drawing. The game's clock stands while it writes.

| Scene | Recorded with | Calls | Palettes | Pictures |
|---|---|---|---|---|
| `title` | `--end cutscene_play:2` | 498 | 301 | 27 |
| `cs000` | `--set cutscene_play=0 --end cutscene_play:2` | 2,202 | 729 | 572 |
| `cs001` | `--set cutscene_play=1 --end cutscene_play:2` | 474 | 64 | 59 |
| `cs012` | `--set cutscene_play=10 --end cutscene_play:2` | 240 | 59 | 24 |
| `menu` | `--set cutscene_play=3 --set main_menu=0`, stopped by hand | 73 | 19 | 2 |
| `input` | see below | 504 | 203 | 29 |

The reference makes the same calls in the same order with the same arguments, palettes and
pictures, pixel for pixel. Its clock is the recording's: where both sides reached a deadline within
6 ticks, the recording decides. DOS's own speed is therefore not reproduced, only its waits.

`input` is the menu with the recorder as mouse driver (`INT 33h` AX=0, 3, 0Bh) and keys typed by
DOSBox:

```text
python work/dos_tap.py input --set cutscene_play=3 --set main_menu=0 --end menu_choose:3 --seconds 60 \
  --mouse "400:40,0,0 430:0,60,0 460:0,0,1 500:0,-40,1 540:-200,0,1 570:220,-40,1 600:0,0,0 1500:0,0,2 1520:0,0,0" \
  --keys "5 4 esc esc kp_2 kp_8 kp_2 enter esc"
```

It drags over all three buttons and beside them, chooses Introduction, clicks into it, leaves both
scenes with Esc, moves with the keypad and enters and leaves the credits. The recording holds what
the game read; reference and Falcon get the same.

## Route

`main` `0x88940`: `main_init` `0x88976` (45 steps, [ghidra.md](../ghidra.md) §32), `0x88B3F`,
`main_menu(1)` `0x98FD8`, then the game (`0x1E241`).

1. Rows, full clip window, flip, font 1; `picture_show(5, 6)` and `picture_show(6, 7)`: the logos.
2. Cursor, cleared page, palette 0.
3. `0x88B3F`: takes events until there are no keys left, then `cutscene_play(9)`, the title.
4. `main_menu`: while no game is saved, cutscenes 0 (the letter) and 1 first.

**Falcon:** `main.s` `opening`. **Difference:** only the steps that can be seen; the others open
files, memory and drivers. The menu is the one without a saved game.

## Clock

`[0x2148]` points at a 32-bit counter. `page_play` divides 256 by the file's pictures a second and
`pause` multiplies seconds by 256; against the BIOS clock the recordings give 255.1 a second over
90 s. The palette and the start address change in the VGA's vertical retrace, 70.086 Hz.

**Falcon:** `hw.s`. MFP timer A counts 256 a second. The VGA's retraces are counted on that clock,
so a wait is as long as in DOS on every monitor. **Difference:** retraces that pass while `update`
converts a picture count as waited for, at most two: DOS has not to do that work.

## Video

Mode X, 320×200, two pages at 0 and `0x3F00`. Line 199 is on top. A row table `[0x36AC]` holds the
address of each line; `[0x3840]` is the one before the last flip.

| DOS | Reference | Contract |
|---|---|---|
| `0x617C` | `buildRows` | addresses of the lines `top..last`, each a stride further |
| `0x7D36`, `0x6111` | `flip`, `flipRows` | keeps the table, builds the one of the other page |
| `0x7CFA`, `0x610E` | `pageShow` | the drawn page becomes the start address; flips |
| `0x81A7`, `0x68CD` | `pageCopy` | the other page into this one |
| `0x808A`, `0x5FC7` | `split` | stride, height, line compare; the lines under the split are at address 0 |
| `0x80CF`, `0x605D` | `pan` | start address in one retrace, pel panning in the next |
| `0x8111`, `0x6837`, `0x6294`, `0x6249` | `setClip` | window; the lines just outside it lead to `0x7D80`, spare memory, and get their own address back with the next window |
| `0x8342`, `0x838C`, `0x6A0E`, `0x6A7E`, `0x63D3` | `rect`, `rectUnclipped`, `span` | filled boxes; without a split the subtitle box reaches line −1, which is such a guard line |
| `0x8ACC2` | `resetClip` | full window, page cleared, cursor kept |
| `0x8612`, `0x5824`, `0x58E6` | `blit` | bitmap with skipped left and top part; with `[0xDC4]` clipped, and then the window's bottom line is never drawn; `[0xDC5]`: 0 is see-through |

**Falcon:** `video.s`, `draw.s`. **Differences:** see [Falcon](#falcon).

## Palette

`[0x219C]` is the palette in use, 768 bytes of six bits.

| DOS | Reference | Contract |
|---|---|---|
| `0x22B0E` | `dacSet` | waits for the retrace, writes a range to the DAC |
| `0x8AD7F`, `0x8ADAA` | `palSetAll`, `palSetRange` | copy, then `dac_set` |
| `0x8ACF1`, `0x8AD51` | `palRead`, `palLoad` | record `n` of `PALS.DAT` |
| `0x8ADF3`, `0x8AF10` | `fade` | `rate * 8` steps, at least 8 ticks apart, `sum / steps` rounded down; rate 0: at once |

**Falcon:** `text.s`, `hw.s` `colours_set`. **Difference:** none in the values: the Falcon's 256
colour registers have the same six bits.

## Text

| DOS | Reference | Contract |
|---|---|---|
| `0x8AC7B`, `0x8AC14`, `0x724D` | `fontLoad` | `FONT*.SYS`, name from the table at DGROUP `0x14C8`; the widths follow each glyph |
| `0x7B9B`, `0x7A15` | `textWidth` | at most 54 characters |
| `0x7ABD`, `0x7186`, `0x7875`, `0x72B1` | `text` | not drawn at all if a corner is outside the window; characters outside `20h..7Ah` are `?` |
| `0x356D7` | `stringGet` | Huffman string of `STRINGS.PAK`; block from the id or `[0x3498]` = `0xC00` + scene |
| `0x809A8` | `wrap` | lines of at most 320 pixels, six at most |
| `0x812EB` | `subtitle` | clears the band, centres the lines |

**Falcon:** `text.s`, `files.s`. **Difference:** none.

## Cursor

`[0x26C]` counts how often the cursor was shown, `[0x26E]` says that it is drawn, `[0x268]`,
`[0x26A]` is its place. Record 0 of `CURSORS.GR` is type `0x0A`: 6 bytes of header, then two pixels
a byte, colours through `ALLPALS.DAT`.

| DOS | Reference | Contract |
|---|---|---|
| `0x1E7B7` | `cursorShow` | count up; at 1 saves what is under it and draws |
| `0x1E7CD` | `cursorHide` | count down; at 0 puts it back |
| `0x1E76B`, `0x1F367` | `cursorErase`, `cursorDraw` | |
| `0x1EE3C`, `0x1ED74` | `cursorSet`, `cursorPush` | hot spot `width / 2 - 1`, `height / 2` |
| `0x1EF76` | `cursorMove` | half the driver's motion counts, clamped to the picture |

**Falcon:** `input.s`. **Difference:** none. The part of `0x1EF76` that moves the cursor by
keyboard belongs to other screens and is not ported.

## Input

| DOS | Reference | Contract |
|---|---|---|
| `0x245D8` | `keyRead` | scan codes from the ring of the game's INT 9; a key held down counts once; table 60D8:0010 |
| `0x1EBA5` | `keyEvent` | adds `0x100` Ctrl, `0x200` Alt, `0x400` Shift for special keys; Caps Lock |
| `0x1EADD` | `mouseEvent` | moves the cursor; buttons 1..3 or −1 |
| `0x1EC8B`, `0x1EC3E` | `eventPump` | asks keyboard and mouse in turns, the other one if there is nothing |

**Falcon:** `hw.s` `acia` fills the ring and the motion counters from the keyboard's bytes,
`input.s` reads them as DOS does. **Differences (target artefact):** the ST keyboard's main keys
have the PC's scan codes and its cursor keys those of the keypad, without `E0` in front, so the part
that takes `E0` apart is left out. The buttons are swapped to the PC's order.

## Pictures

`0x72843` reads a slot of an `.ARK` file, packed ones through LZSS. `0x9A5EA` draws slot `n` of
`BYT.ARK` over the page; `picture_show` `0x9A5A0` clears a page, draws, loads the palette and shows.
**Falcon:** `files.s`, `menu.s`. **Difference:** files are read at once, without EMS.

## Player

`cutscene_play` `0x82B35` sets `[0x5CE4]`, font 3 and the string block and hides the cursor.
`cutscene_run` `0x828E3` reads the script `CSnnn.N00`, fades out and plays chunks (`0x82637`) from 1
on until a script command ends the scene. A chunk is an LPF file; its pages (`0x820C9`) are played
in the order of their first record.

For every record: page flip and pan, picture (`0x8160F` for deltas, `blit` for whole ones), page
show, `service`, `poll`, the script's commands for this frame, then wait until 256 / rate ticks have
passed since the frame before. After that come the subtitle, a pause, a skip's end and a repeat.

- `service` `0x8139B`: colour cycles, and every 8 ticks the palette morphs.
- `poll` `0x8124F`: Esc ends the scene unless command 12 forbade it; any other key or a mouse button
  ends a pause and skips to where command 4, 7 or 11 says.
- The last record of a file with `[0x1A]` set only leads back to its first picture and is not played.
- `0x83150` puts `LBACKnnn.BYT` into a virtual screen that is higher or wider than the window; command
  21 or 23 then pans over it.

**Falcon:** `cutscene.s`. **Differences:** a chunk is loaded whole instead of through EMS. Only
full-screen scenes play; numbers from `0x100` on belong to the game's window.

## Commands

A script entry is a frame number, a command and its arguments. Table at DGROUP `0x1074`, handlers
`0x8076E..0x81103`; the comments at `COMMANDS` in the reference name each one.

- **Met by a recording:** 0, 3, 5, 6, 8, 9, 10, 13, 19, 20, 21, 22, 23, 24, 25, 27.
- **From the disassembly only:** 1, 2, 4, 7, 11, 12, 14, 15, 16, 17, 18, 26.
- 13 (voice) shows its subtitle, 25 (music) and 27 (wait for the voice) do nothing: that is what
  DOS does without a sound card, which is how it was recorded.

## Morph

Command 17 and 19 start a change from one palette to another in `steps` steps, up to 16 at a time.
`0x82D60` counts units of 8 ticks since its last call, with the rest carried over; `0x82FB1` sets
`from + (to - from) * at / steps`, rounded towards 0. A chunk's end finishes them (`0x82EB8`). After a
morph that ends, the others wait for the next call.

## Cycle

`0x806A4`: up to 16 ranges from the LPF header, each turned by one entry every `0x38E / rate` ticks;
`0x25EA9` turns the range.

## Menu

`0x98FD8`. Buttons from `OPBTN.GR`, places from DGROUP `0x19EA`; Create Character is chosen at first.

- `menu_choose` `0x994EC`: on the keypad 8 and 4 go up, 2 and 6 down, 7 and 9 to the first, 1 and 3 to
  the last; Enter chooses, Alt+X leaves the program. **The menu does take keys**; [input-drivers.md](input-drivers.md) had it
  as mouse-only.
- `0x992FF`: while a button is held, the one under the cursor lights up; letting go chooses it, and
  beside all of them chooses nothing. So who dies, clicks the skull away and lets go of the button only when the menu is there has
  chosen what lies under the pointer. The original does so (2026-12-29, on the reference PC and in Hatari); Escape leads back from Create Character.

**Falcon:** `menu.s`. **Difference:** Create Character is not ported. It fades out as DOS does, then
the menu comes back, which is what the DOS function's 0 does when a player leaves it.

## Falcon

Target: MC68030, supervisor mode, flat ST-RAM; vasm (Motorola syntax, `-m68030`, ELF) and vlink to a
TOS program of 18,909 bytes, tested with 4 MB. It runs in the folder of the player's installed game; every
file and table, those inside `UW2.EXE` too, is read from there.

| Difference | Why | Kind |
|---|---|---|
| 256 colours in eight planes, not RGB565 | up to 29 palette changes a second in the title, 28 in the letter, with at most 11 new pictures; a change is a write to the registers instead of 128,000 bytes | target artefact |
| `vram` holds the game's video memory, a byte a pixel; `mirror` the same in planes | the game draws bytes. Only 32-pixel blocks that were written are converted | target artefact |
| a split or panned picture is put together in one of three pages | the Videl has no line compare | target artefact |
| VGA monitor: 320×240 with the 200 lines in the middle | no 200-line mode there | target artefact |
| 60 Hz display | a picture or a palette shows up to 1/60 s after the VGA would show it | target artefact |
| no music, no voice | not ported; DOS without a sound card | open |

`falcon_opening.py check` runs test builds in the cycle-exact Hatari (F030Arcade, commit `a305097b`)
that record what they do. A picture is read back from the display: the 64,000 bytes at its base
address and the colour registers. All of it has to be what the reference shows on its VGA. The Falcon also
records the ticks at which a frame or pause was over and the morphs were counted, and the reference
does it then.

| Scene | Calls | Palettes | Pictures | DOS | Falcon |
|---|---|---|---|---|---|
| `title` | 486 | 289 | 27 | 11.5 s | 11.8 s |
| `cs000` | 2,190 | 717 | 572 | 90.4 s | 92.8 s |
| `cs001` | 474 | 64 | 59 | 15.0 s | 15.3 s |
| `cs012` | 240 | 59 | 24 | 49.4 s | 49.8 s |
| `menu` | 73 | 19 | 2 | 0.1 s | 0.3 s |
| `input` | 494 | 203 | 27 | 30.4 s | 30.2 s |

- Colour cycles and the VGA's retrace fall differently at another speed, so the number of palettes
  differs from DOS, and by a few from one build to the next; the pictures of the scenes without
  input are the same number.
- The seconds (`falcon_opening.py pace`) are from builds that record no pictures and do not stop the
  clock: Hatari, RGB monitor, 4 MB, against DOSBox Staging at 25,000 cycles. Most of the difference
  is the first picture of a scene, a whole page to convert, 0.1 to 0.2 s each. The longest pan, 200
  steps, takes 6.4 s instead of 5.9 s.
- By hand, in Hatari: RGB and VGA pictures, keys and mouse through the emulated keyboard processor,
  and back to the desktop with Alt+X on both monitors.

## Unproven

- A real Falcon. Everything here ran in Hatari.
- The commands from the disassembly only, and Esc where command 12 forbids it.
- Keys with Shift, Ctrl and Caps Lock; `E0` keys in the menu.
- The menu while a game is saved, and Create Character.
- Scenes in the game's window, and the letter's skip with a key other than Esc.
