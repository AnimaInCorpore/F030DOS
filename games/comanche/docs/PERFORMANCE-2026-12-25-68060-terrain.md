# The terrain marcher on a 68060 (2026-12-25)

`src/march060.s` replaces `render_terrain_ring` in the `TARGET_CPU=68060`
image. It draws the same bytes. By the timing model below it needs **1.11
million cycles a frame instead of 2.33**, 16.7 ms instead of 35 ms at 66 MHz.

**No figure here is a hardware measurement.** They come from a timing model
written from the MC68060 user's manual, section 10. Hatari cannot confirm them:
its 68060 charges about one cycle per instruction and models neither caches nor
pairing, so it counts the new marcher as 0.2-8% *slower* (last section). A CT60
run is owed.

## The model

- An interpreter runs the linked program's own marcher (`comanche_d.tos` and
  its map file) on cameras, maps, projection pages and .DTL tables recorded
  from the JavaScript reference: four attract demos, 280 frames each.
- It times each instruction by the manual: the two pipes' pairing rules, address
  stalls, branch costs with a branch cache, both 8 KB four-way caches.
- Memory follows the CT60's published 2001 design figures: an SDRAM line in
  5-1-1-1 clocks on an open row, 5 more on a closed one, four rows open. TT-RAM
  is taken as copyback; how CT60 TOS maps it was not found.
- From memory, not the manual: the 96-byte instruction buffer.

The model is not in the repository.

| 192 columns | cycles/frame | address stalls | memory stalls | a sample |
|---|---:|---:|---:|---:|
| `render_terrain_ring` | 2,332k | 522k | 530k | 34.7 |
| `render_terrain_060` | 1,115k | 2k | 427k | 12.8 |

Worst frame 2,621k before and 1,354k after. Low detail (96 columns): 1,384k
before, 749k after. The gain holds over the memory assumptions tried:

| Memory | before | after |
|---|---:|---:|
| every line on an open row | 2,181k | 1,007k |
| the design figures | 2,332k | 1,108k |
| every line on a closed row | 2,423k | 1,192k |
| slower: 9 and 16 clocks to the first word | 2,585k | 1,298k |

(The tables sample slightly different frames: every 14th and every 20th.)

## What changed

1. **The map index** comes from MOVE, AND, LSR and OR. `BFEXTU` is six cycles
   and pairs with nothing; two a sample were 576k cycles a frame.
2. **Two samples overlap.** The next index is formed while this sample's height
   and page row are read, which fills every change/use stall.
3. **The maps are also kept turned over** and a frame reads the copy whose rows
   run along its lateral walk. This saves 90k cycles a frame and costs 2 MB of
   BSS (the program needs 10.6 MB instead of 8.6) and about 10.5M cycles at
   each map load.
4. **`ring_maprow` is not used**: 4 KB of table in an 8 KB data cache.
5. **Each column keeps its next span's address** and first unpainted row, so a
   span solves neither. Its bottom and top rows are written without a test;
   half of all spans are one row.
6. The four products a ring are inline and keep only the high half.

Tried on paper and left out: skipping hidden groups with a coarse maximum map
(only 0-15% of groups could be skipped, about what the tests cost), 4x4 map
tiles (fewer misses in three demos of four, but a costlier index at every
sample), and
`MOVE16` for the silhouette archive (needs 16-byte alignment TOS does not
promise).

## The original on a 486 and a Pentium

The original's loop (0000D950-0000F317, its emitters and span writer) was
modelled on the same frames at its own code and data addresses: instruction
clocks, first-level caches, a 256 KB second-level cache, prefetch, write buffers
and the Pentium's branch prediction. The range is the board: burst rates and
DRAM differ widely, and no measured figure for the game was found. Some 486
instruction clocks are from memory. Terrain drawing only: no sky, sprites, panel
or transfer to the screen, so "a second" is not the game's frame rate.

| Machine | M clocks/frame | ms/frame | a second |
|---|---:|---:|---:|
| 486DX2-66, original | 3.05 (2.5-4.2) | 46 (38-63) | 22 (16-27) |
| Pentium 90, original | 2.2 (1.9-3.0) | 25 (21-33) | 40 (30-47) |
| 68060 at 66 MHz, before | 2.33 (2.2-2.6) | 35 (33-39) | 29 (26-31) |
| 68060 at 66 MHz, now | 1.11 (1.0-1.3) | 17 (15-19) | 60 (51-66) |

- The original unrolls all 192 samples and 192 emitters, about 15 KB of code.
  The 486's 8 KB cache holds code and data together, so it refetches nearly the
  whole loop on every ring: 88,000 line fills a frame. Waiting for memory
  takes longer than the instructions.
- The Pentium pays for `SHLD`: four clocks each, unpaired, two a sample.
- The port writes four bytes a terrain row (two RGB565 pixels), the original one.

**The same method on both processors** is close to a tie. A Pentium loop
scheduled by hand on paper with this marcher's method needs 8-10 clocks a sample
(seven registers force more spills, address stalls are shorter) and 1.02-1.11M
clocks a frame with the same memory and clock, against 1.11M here. That is
within the model's error. That loop was never written or run.

## The 68030 beside them

The 68030 image's `render_terrain_ring`, on a stock Falcon in Hatari, and the
models above on the same 15 frames (DEMO1, records 10 to 290 in steps of 20,
192 columns):

| Machine | M clocks/frame | ms/frame | a second | Source |
|---|---:|---:|---:|---|
| 68030 at 16 MHz | 7.34 | 458 (400-501) | 2.2 | Hatari |
| 486DX2-66, original | 2.96 (2.4-4.1) | 44 (37-61) | 23 (16-27) | model |
| Pentium 90, original | 2.17 (1.9-2.9) | 24 (21-32) | 41 (31-48) | model |
| 68060 at 66 MHz, before | 2.33 | 35 | 29 | model |
| 68060 at 66 MHz, now | 1.05 | 16 | 63 | model |

The 68030's range is its fastest and slowest frame; the PCs' is the board.

- Running the same marcher, the 68060 needs a third of the 68030's clocks, and
  its clock is four times faster: 13 times faster in all, 29 times with
  `render_terrain_060`.
- Low detail (96 columns), records 12 to 292: 4.47M clocks, 279 ms, 3.6 a second.
- With the program and its data in 32-bit TT-RAM, still at 16 MHz: 5.60M clocks,
  349 ms. Hatari's TT-RAM timing has not been checked against hardware.

Setup: Hatari 2.6.1-devel, F030Arcade build of 2026-12-23 (a305097b),
`--machine falcon --cpulevel 3 --cpuclock 16 --memsize 14 --cpu-exact true
--compatible true --dsp off --sound off --monitor rgb`, TOS 4.02, 50 Hz.
`CycleCounter` was read at the marcher's entry and return, interrupts included.
EmuTOS gives the same within 0.3%, and every buffer read is the same.

This build's Falcon timing was fitted to runs on a real Falcon030 (F030Arcade
`f030probe`): on 2026-11-23 its mean error was 2.2% for instruction pairs, 4.8%
for caches and ST-RAM and 8.6% over all lines. `BFEXTU`, twice a sample here,
is not among the probe's instructions and follows the manual. The marcher itself
has not been timed on a Falcon.

**Older 68030 figures in this port are too low.** At records 60 to 80 the same
image takes 6.62M cycles in the marcher and 9.63M a whole frame (1.67 fps).
The build of 2026-11-09, before that calibration, gives 3.78M and 5.88M (2.73
fps). Nearly all of the difference is the 68030 manual timing, which
`HATARI_CPU030_TIMING=off` switches off (3.91M).

## Verification

- 1,120 replayed frames, half at each detail: surface, both margins and
  every ring's silhouette equal to `render_terrain_ring`'s, byte for byte.
  Silhouettes also equal the JavaScript reference's at the 28 frames recorded.
- `march_map_columns`, run in the interpreter: 0 wrong bytes in all four families.
- In Hatari (2.6.1-devel, F030Arcade build of 2026-12-23, `--cpulevel 6
  --cpuclock 32 --ttram 64`, EmuTOS 1.2.1), at replay records 10, 15, 20, 60, 70,
  80 and, at low detail, 30 and 40: terrain surface, `terrain_history`, both
  margins, `ring_silhouette` and `mfd_target_silhouette` equal between the
  previous image and this one. Record 80 reads the turned maps.
- The 68030 image is byte-identical to the one before the change.

Hatari's count from the marcher's entry to `object_update_pass`, for the
record and not as a speed: 807-886k before and 864-950k after at 192 columns.
