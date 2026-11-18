# Falcon VIDEL modes

Comanche renders two packed 320×240 RGB565 pages in ST-RAM. Each page has
640-byte rows and a 256-byte-aligned base. The monitor changes the scanout
timing. The renderer uses the same surface and stride on every monitor.

`src/start.s` queries XBIOS `VgetMonitor()`. Values 1 and 3 select RGB and TV
respectively and retain the desktop's PAL/NTSC selection from bit 1 of
`$FFFF820A`. Value 2 selects VGA. A monochrome monitor is refused before
the program touches the display. The monitor ID is also written to bits 0–1
of `$FFFF82C0`.

| Output | Base clock | HHT | VFT | VDB–VDE (half-lines) | VCO | VDM |
|---|---|---|---|---|---|---|
| PAL RGB/TV | 32 MHz | `$0FE` | `$271` | `$057–$237` | `$181` / `$183` | `$000` |
| NTSC RGB/TV | 32 MHz | `$0FE` | `$20D` | `$021–$201` | `$181` / `$183` | `$000` |
| VGA | 25.175 MHz | `$0C6` | `$419` | `$03F–$3FF` | `$186` | `$005` |

VGA uses the Falcon firmware's `$114` mode, with 240 source rows doubled
to 480 scanlines. For RGB/TV, the table keeps the 320-pixel horizontal
window and sync timing from the firmware's `$024` and `$004` modes. The
PAL vertical window uses the `$064` overscan mode's 240-row window. The
NTSC window ends at the firmware's bottom border start (`$201`) and starts
480 half-lines earlier, keeping all 240 rows ahead of that boundary. Both
RGB/TV profiles leave interlace and line doubling clear. These settings
follow F030Arcade's practice of sizing the display window to the game
and keeping scan timing separate from framebuffer width and pitch.
[F030Arcade porting guide](../../F030Arcade/PORTING.md#size-the-videl-mode-to-the-games-picture) · [EmuTOS VIDEL tables](https://github.com/emutos/emutos/blob/master/bios/videl.c)

Startup waits for VBL before taking the display and points VIDEL at an
initialized game page. It clears inherited horizontal scroll and line
skip, sets the visible width to 320 words, and selects packed colour.
On exit it removes the game VBL handler and restores the saved timing,
scroll, base, both palettes and shifter selection. The last shifter write
selects the palette. TOS uses STSHIFT for 2 bpp and ST-compatible 4 bpp,
and it rewrites width and mode when STSHIFT is written. The port therefore
restores saved width and mode after the desktop shifter selection.
[Atari Falcon030 developer documentation](https://www.atarimania.com/documents/Atari-Falcon030-Developer-Support-Package.pdf) · [TOS 4.04 mode setup](https://github.com/th-otto/tos3x/blob/master/bios/vsetmode.c)

## Timing audit on 2026-11-18

Evaluated the three `dc.w` tables in `src/start.s` and passed the loaded
register values to F030Arcade's `videl_rates.py` at `7b8a9ac`. The checker
transcribes Screens Pain V0.9b. A line takes `2 × (HHT + 2) × divider`
base-clock cycles, and the refresh estimate uses `VFT >> 1` lines per frame.
VDM bits 2–3 select the cycles per pixel and give dividers of 4 on RGB/TV
and 2 on VGA here. VDM bit 0 doubles scanlines without changing either rate.
[F030Arcade timing derivation](../../F030Arcade/PORTING.md#size-the-videl-mode-to-the-games-picture)

| Output | Line rate | Frame rate | HSync |
|---|---|---|---|
| PAL RGB/TV | 15.625 kHz | 50.08 Hz | 4.75 µs |
| NTSC RGB/TV | 15.625 kHz | 59.64 Hz | 4.75 µs |
| VGA | 31.469 kHz | 60.05 Hz | 3.81 µs |

All profiles pass Arcade's checks. RGB/TV falls within 0.8 Hz of the
intended refresh and below the 8 µs HSync warning threshold. VGA clears
the 56 Hz floor. Every profile fits 240 source rows between its vertical
border limits, with 480 active scanlines on VGA. The NTSC window ends
exactly at VBB. The full timing blocks, 320-word pitch and packed-colour
selection match the saved Hatari startup and DEMO1 captures from the
November 15 checks. The register tables need no retiming on this evidence.

These are Screens Pain estimates. Hatari shares the horizontal period
formula but uses its own clock and refresh calculation. Physical monitor
lock and picture placement still need a Falcon test. F030Arcade's R-Type
case is the precedent for taking a Screens Pain dump on the target if a
monitor rejects a derived block. [Hatari VIDEL implementation](../../F030Arcade/third_party/hatari/src/falcon/videl.c)

## Hatari checks on 2026-11-15

F030Arcade's Hatari 2.6.1-devel build from 2026-11-11 ran PAL RGB and VGA
on both CPUs, NTSC RGB on the 68030, and PAL and NTSC TV on the 68060.
The RGB/TV region cases set the saved sync bit in the debugger at entry.
The replay capture at DEMO1 cursor `$155` matched byte for byte in all
profiles and matched the pre-change RGB capture. The restored video base,
pitch, timings, scroll, palettes and palette selection matched the desktop
at exit. The 68030 mono profile refused the monitor with the desktop
registers intact. The accelerated OPL2 VGA diagnostic measured 60.008 Hz
with zero host protocol errors. Physical monitor lock and picture placement
are pending a real Falcon test.
