# The whole game on the Falcon: Z_TIE__.EXE translated

Written 2026-12-31. DOS image `game/SWTieCD/TIECD/Z_TIE__.EXE` (1,031,495 bytes, `analysis/ztie.md`). All addresses
are link addresses as `work/lin.py` shows them; in memory the program lies 0x100000 higher.

**What it is.** The program's 32-bit code is translated to MC68030 code by `translate/`, function by function and
instruction by instruction, and with it the game's own two sound drivers out of `IMUSE.EXE`. DOS, its extender, BIOS, VGA,
timer, keyboard, mouse and the sound card are replaced by a layer written for the Falcon. The flight's view is drawn by the 68030 and the DSP together
(`src/target/falcon/film/flight.s`, `flight.asm`); the DSP also plays the music ([Sound](#sound)). It is the original's logic, not a rewrite of it.

**It departs from METHOD.md §4.3a:** there is no semantic JavaScript reference and no function record for the
translated code. In their place the original program itself runs beside the translation and every write of the two is
compared ([the proof](#proof)). So this route shows that the program behaves as in DOS, not that anybody has understood
each function. What is written by hand has its records: `functions/flight.md` and the files under
`src/target/falcon/film/`.

**Status: PARTIALLY RESOLVED. The game runs from the logos to the end in Hatari**: registration, all rooms, training,
combat chamber and battles with briefing, flight and debriefing, the pilot's panel, saving, leaving to the desktop.
The flight is in 640×480 or 320×200, as the player's option says; the game comes with 640×480. ~~It is silent.~~ It has music and sound effects since 2027-01-01. It has not run on a real Falcon. It needs a Falcon with 14 MB: the program asks its extender for two
blocks of 4 MB, as on a PC with 8 MB.

```text
python translate/falcon.py play             build it from the player's files and start it in Hatari
python translate/storm.py all 10 60         ten random players, the translation beside the original
python translate/states.py                  players led through every room, talk and film, a tour of duty, the flight recorder
python translate/states.py missions         every mission of the game, flown at random
python translate/states.py left             which functions no player has run
python translate/blocks.py 60000 4000       every block of the code beside the original's from the same random state
python translate/blocks.py errors 2000      and whether that sees an error
python translate/picture.py all 20 1        random flights on the Falcon, every pixel beside the original's
python translate/frames.py all 8            random flights on the Falcon, all memory beside the original's one picture later
python translate/leaf.py 3000               what is written by hand to be faster, beside the original with random input; also with the names of some of its tests
python translate/handover.py all 60         does the game notice that the view is another one
python translate/seam.py 0x56574 all 60     who reads what the drawing of a picture leaves
python translate/tour.py                    the same keys on the Falcon and on the PC, the pictures of the rooms
python translate/tour.py mission leave      a whole mission, saving, the way out; the pilots' files
python translate/tour.py resolution         the option for the flight's picture, switched there and back with a flight after each
python translate/cost.py b1m3bm 19 6        where a picture's time goes
python translate/pace.py                    how long the films and the ways between rooms take, here and on the PC; pace.py cost chamber: where the time goes
python translate/compare.py room            what is heard, beside the PC; also opening, talk (a speech), and flight with FLIGHT=b1m3bm
python translate/synth.py                   the synthesizer in the DSP beside F030OPL2's reference, every sample; synth.py flight: while pictures are drawn
python translate/opl.py check               its register decoder on the 68030, every event
```

With `BIG=1` in the environment the checks fly in 640×480, with `MONITOR=vga` on a VGA monitor instead of an RGB one. `WHAT=desk` has `picture.py` look at the
flight recorder's desk, `WHAT=pages` at the map, the views and pages behind the flight's keys. With `SILENT=1` `IMUSE.INI` names no card,
with `MUSIC=1` none for effects.

Nothing that `translate/` makes may be committed or published: `tie.s`, `falcon.s` and `TIEF030.DAT` are derived from
the player's `Z_TIE__.EXE` and `IMUSE.EXE`. The program also holds a part of [F030OPL2](https://github.com/AnimaInCorpore/F030OPL2), which is read from the
checkout beside this repository: it is under GPL-3.0, and so is a program built with it.

[Translation](#translation) · [By hand](#by-hand) · [Falcon](#falcon) · [Sound](#sound) · [View](#view) · [640×480](#resolution) · [Proof](#proof) ·
[Differences](#differences) · [Speed](#speed) · [Unproven](#unproven)

## Translation

| File | |
|---|---|
| `flow.py` | follows the code from the entry, the load module's fixups and the switch tables: 2,190 functions, 182,561 instructions; changes seven numbers in them ([640×480](#resolution)). With the sound drivers 2,492 functions, 194,924 instructions |
| `drivers.py` | finds the two [drivers](#sound) in `IMUSE.EXE`, checks their SHA-256 and lays them where the game loads them |
| `opl.py` | takes the synthesizer's tables and code from F030OPL2's checkout |
| `emit.py` | the 68030 source; a register's known value, the addresses in a0–a3 and the flags that are still read are followed through each block |
| `times.py` | multiplications by a constant as shifts and additions; it tries its own sequences against random numbers |
| `natives.py` | which functions are written by hand, wrapped, or watched for what they paint; one [error of the original](functions/recorder.md#goals-without-goals) that is mended |
| `build.py`, `falcon.py` | source and program for the lockstep, and for the Falcon |

**Memory is reversed.** The PC's byte at linear address L is the host's byte at TOP − 1 − L. A word or long then has the
68030's byte order at TOP − 2 − L or TOP − 4 − L, so no access swaps bytes. Pointers, structures, files and overlapping
copies stay as they are on the PC. Flat 32-bit code has one address space, so one base register is enough; the
16-bit games of this repository need one for each segment.

**Registers:** d0–d6 are eax ebx ecx edx esi edi ebp. a5 is TOP, a4 the middle of the busiest 64 KB of the data, so that
`d16(a4)` reaches 44 % of all fixed addresses; a6 is the program's stack, which grows upwards here; a7 the 68030's own
stack with the return addresses. Where DOS has a return address there is a hole of four bytes. d7 and a0–a3 are free.

**Flags** come from the 68030 where they agree and are made only where they are read. An instruction whose flags are
read later is moved there if nothing between them minds. `int`, `in` and `out` are never moved: they act outside of what
the translator sees.

**Walks through tables.** The game looks through its 120 objects, 64 shots and 32 ships again and again, about 26 times
in a picture; most entries are empty. The compiled loop multiplies the index by 88 and compares one byte. `emit.py`
knows this shape (51 loops) and passes over a run of empty entries with a pointer, leaving counters and registers as
the original has them at the next entry. 105 cycles an entry became 17.

**Data in the code:** 47 bytes that the program reads through `cs:`; `flow.py` puts them among the data.

## By hand

46 functions that speak to DOS or the hardware, or start and end the C library, are not translated. In the lockstep the
reference runs them; on the Falcon most of them are translated after all and their `int 21h`, `in` and `out` call the
layer below. Every hand-written routine names its DOS address where it is defined.

`rt/strings.s` has the repeated string instructions. They go element by element, so overlapping copies come out as on
the PC.

Some are written by hand only to be faster; each has to leave what the original leaves, and `leaf.py` compares them with it. For loading:

| DOS | `rt/falcon/` | Difference |
|---|---|---|
| `0x4C168`: the nearest of a palette's colours, by the sum of three squares; of equal ones the first | `load.s`: squares from a table, a colour is given up as soon as a part of its sum is too much | none in the result |
| `0x23E44`: reads a file in pieces of 64 bytes | `load.s`: in one piece | the file's pointer and the memory are the same; DOS is called less often |
| `0x8FA8C`: `memmove` | `vga.s`: 16 bytes at a time | none |

Loading a mission takes about 10 s less with the first two. And for the [films and the rooms](#films-and-rooms):

| DOS | `rt/falcon/` | Difference |
|---|---|---|
| `0xB3584`, `0xB3605`: a picture of runs into the canvas, whole or cut | `draw.s`: rows of one pixel (stars) have a way of their own, short runs a jump table | the cut one unpacks no row into the buffer at `[0xFBB9C]`, which nobody else reads |
| `0xB408B`, `0xB40CA`, `0xB4110` in `0xB3CB0`: a row of such a picture in another size | `draw.s`, called at the loop's head (`natives.LOOPS`) | none |
| `0x877E0`: a line of the title's text, narrower | `draw.s`: the blank pixels at both ends are left out | none; lines cut by the canvas stay with the translation |
| `0xB453C`: a filled rectangle; `0x8FEB7`: longs of one value | `draw.s`: `movem.l` | none |
| `0x986D3`, `0x980E8`, `0x99726`: a film's palettes compared, moved, and to the display | `draw.s`, called at the loop's head | none |
| `0x8C3A4`: the first free block of a heap that is large enough; `0x8BA84`, `0x8BB34`: a block in use and back | `draw.s` | with the game's log switched on the last two are the translation |
| `0x8F2A4`: the pointer by the mouse's steps | `dos.s`: one routine for four functions and two `int386x` | none |
| `0x89600`: a picture of a film from the CD ([streams](functions/films.md#streams)) | `draw.s`: the code for the runs fits in the cache, a run's length is a jump into unrolled copies | none |
| `0xB2928`: a rectangle from canvas to page or canvas | `page.s`: to the page, where its sides are multiples of 16, in one pass with the screen; else the translation | none |

## Falcon

| File | Replaces |
|---|---|
| `rt/falcon/loader.s` | the program that is started: memory, the translated program and the PC's memory as it is at `main()`, from `TIEF030.DAT` |
| `rt/falcon/host.s` | interrupts, timer (`0x8D220`, `0x8D2BC`, `0x8D520`), keyboard, mouse INT 33h, the answers of a PC without a sound card |
| `rt/falcon/sound.s` | the Ad Lib and the Sound Blaster Pro: [Sound](#sound) |
| `rt/falcon/synth.asm` | the synthesizer in the DSP beside the flight's program |
| `rt/falcon/dos.s` | INT 21h by way of GEMDOS, the extender's INT 31h, INT 2Fh and the CD drive's answers |
| `rt/falcon/vga.s`, `page.s` | the VGA and its VESA mode 101h: 320×200 and 640×480 with 256 colours; `page.s` is there once for each size |
| `rt/falcon/load.s`, `draw.s` | slow functions of the loading, of the films and the rooms, [by hand](#by-hand) |
| `rt/falcon/view.s` | the flight's view `0x56B3D` to `0x57114`, in Falcon planes |
| `rt/falcon/test.s`, `check.s` | only with TEST and CHECK: keys and mouse from a file, pictures and a log for Hatari; whether the notes about each page are right |

**Memory:** 10.3 MB for the PC, 1.3 MB in front of it for the view (1.1 before its explosions were unpacked, 2027-01-02), 0.9 MB for three pages of 640×480, and 0.15 MB for the sound. Without room for those the
flight is in 320×200, whatever the option says; with less than 12 MB free the program says so and ends.

**Picture.** The program draws into its own page, a byte a pixel. Outside of the flight a film's picture goes from its canvas to the page and to
the screen in one pass: 16 pixels at a time are compared with what is shown, and what differs is turned into eight planes (`0xB29C8`, `0xB2928`, `page.s`).
The films and the rooms write into the page in no other way: all their states were watched on the reference PC. So while they run, every eighth of a second only a
25th of the page is compared, to be safe (`vga_idle`); as soon as something else is drawn there, or a second without such a picture has passed, the whole page.

**Drives.** C: is the folder that the program was started from, with `TIECD` and `TIE.CD` as on the PC. D: is the CD: the
first of the program's folder, its folder `CD` and the roots of all drives that has `ASTREAM\A.WRK`. The game's own CD
check runs and is satisfied by the files.

**Time.** The program's own timer runs at 250 a second from Timer A; the VGA's 70.09 retraces a second are counted out of
it, because the game waits for them.

## Sound

**RESOLVED in Hatari** for music and effects; nobody has compared them by ear, and no real Falcon has played them.

**The drivers are the player's own.** `IMUSE.EXE` holds the sound system as LX files of one object each. `IMUSE.INI` names two drivers, one for music and
one for effects. The game loads the engine, `IMUSE.ENG`, and the two with `0xB2284`, always to the same places. Translated like the program are

| | at | |
|---|---|---|
| `IMUSE.ENG` | `0x129038` | songs, their changes, the mixing of up to four effects; the game's timer calls it 125 times a second (`0x129C25`) |
| `FM2.MDR` | `0x124044` | the Ad Lib: a song's notes become writes to the chip's registers, nine voices, no drums |

What they do to the hardware ends in `sound.s`. Whatever cards the PC had, here they are an Ad Lib and a Sound Blaster Pro; a name that is missing in
`IMUSE.INI` stays so: no music, no effects, or neither. Without the DSP the game gets what a PC without a card has: music
"plays" until it is stopped or followed by another piece, effects and speech never do. (The original's answers were logged for that. Corrected 2026-12-31: asked whether
number 0 plays, it said yes, and the cockpit's effects then waited in the queue at `0xDED5C`.)

**Music.** Each register write goes to F030OPL2's decoder on the 68030 and as an event to its synthesizer on the DSP, which makes nine voices at 49,170 Hz and gives
back 24,585 samples a second. The Falcon's DMA plays them from a ring of 1.3 s in main memory.

**Effects.** The engine mixes blocks of 512 samples at 21,853 Hz, as on the PC; `sound.s` turns eight of them into nine for the ring and bends the loud ones as the engine's table does
(`0x1306AC`), with 16 bits instead of 8. Each of the nine is what the card would give on the average while one of ours lasts: the same one, or a part of two. The engine clears a buffer and adds one effect after the other, one of 11 kHz with each of its samples twice.
Here it is only noted which pieces there are, and at the block's end they go straight into the ring in one pass. A table for each pair of volumes gives both ears' values at once, and each of the loops (one effect, two of 11 kHz, more by way of a buffer) fits in the 68030's cache.
Music and effects have half of the DAC's range each, so no sum needs to be looked at. ~~The game's own effects are all of 11 kHz~~ (corrected 2027-01-01): those in flight are, but the briefing's room plays one of 22 kHz all the time. Mixed the PC's way it took 7 ms of every 23,
30 % of the 68030; now 2 ms.

**One DSP for two programs.** The flight's view uses all of its memory, and so does the synthesizer. So they take turns (`synth.asm`, [dsp-3d.md](dsp-3d.md#sound-beside-the-flight)):

- Between two pictures the DSP makes music ahead. `snd_dark` is how long it was away for the last pictures, and so much music must be there before it goes, with an eighth of a second to spare.
- A picture begins with work of the 68030. Its commands for the DSP are kept in main memory (`snd_list`) while the DSP still makes music, and go over when there is enough of it or when they are complete.
  In this scene the DSP is then away for 45 ms of a picture, not 90.
- If there is not enough, a picture waits for more, but at most 0.1 s: a longer picture needs more music, so waiting does not catch up. Then the music has a gap; the effects go on.
- A note is written for a later moment, `snd_delay` from now, which follows the music that is ahead. So a picture of any length does not move the notes against each other. Music reacts to what happens 0.1 to 0.4 s later than on the PC; effects are mixed
  into what is already there and come after 16 to 45 ms.

**What it found**

- An answer of the DSP that nobody has taken is the first sample of the next period. Before the DSP changes hands everything that was asked has to be read (`fl_settle`).
- With sound an interrupt can hold up the vertical blank's, which tells the Videl where the page is, in three bytes. `vbl` looks where the picture is before it writes them, or a frame could begin with an address made of two
  (F030TREX met that, its `OPTIMIZATION.md` 3.23h). It has not been seen here.
- The two drivers keep no more than the PC's time: a song that a film waits for goes on at the same speed, but the films do not: the logo takes 19 s here and 7 on the reference PC
  ([films and rooms](#films-and-rooms)).

## View

`0x56574` draws a picture of the flight. Its camera is the translated original; at `0x6258C` the Falcon's own view
takes over: `film/flight.s` and `flight.asm` with the same rules, tested pixel by pixel against 1,315 recorded pictures
(`functions/flight.md`, `dsp-3d.md`). Here its data come from reversed memory.

- **Three pages.** The view is drawn into planes on the page that is not shown, only where the cockpit does not cover it.
- **What else is painted** (cockpit, sight, texts, instruments, target display) comes from the translated original, a
  byte a pixel. While the native view is on, the program's page holds the colour 0xF0 wherever the view is; the program
  never uses that colour itself. The painters are nine functions, found by watching the original
  (`seam.py`); each notes in `marks` which 16 pixels it touched.
- What belongs to the cockpit goes onto all three pages; what lies in front of the view only onto the last one.
- **A picture without instruments** (the map, the [recorder's desk](functions/recorder.md)) is shown as soon as `0x56574` is done: nothing else tells that it is complete.
- **Windows** of any size work whose left edge is a multiple of 16; that is all of the game's (the view of the rear in the
  Assault Gunboat's cockpit is one).
- The translated original draws instead, into the program's page, when there is no DSP, in hyperspace (`[EB75D]`),
  and while `[EB29C]` is set.
- **The rest of the game sees** little of the drawing: its places and flags are listed in `handover.py`, and
  the view writes those too. One of them is `[EB71C]`, the clock's steps since the last tick (~~a counter of random numbers~~, corrected
  2026-12-31). What it must *not* write shows as well: DOS's arctangent `0x5C3B4` leaves the length `[EC1BC]` alone, only `0x5C0BC` sets it.

Found with it, about the original:

- `0x2E870` empties the buffer in which turned pictures are kept when a new window opens. A view that keeps its own buffer
  must do the same, or pixels of explosions of the old window appear beside planets in the new one.
- The star at the window's first pixel is never put out again, but only in windows that begin at 0,0: the star function
  adds the window's place first.

## Resolution

**RESOLVED for the reference PC and the Falcon in Hatari.** The CD's version has a second set of cockpits and pictures (`CP640`, `RES640`) and draws
the flight in 640×480 with 256 colours if the player wants it. `FOPTION.CFG` (26 bytes) has the option in its long at offset 22: 0 for
320×200, 1 for 640×480; `0x6659A` reads it, the pilot's panel writes it (`0x82E50`). The file that comes with the game says **1**, and the port leaves
that as it is. Rooms, films and briefings are in 320×200 either way.

**In DOS** the program sets VESA mode 101h (`0x56048`), asks for lines of 1,024 bytes and draws through a window of 64 KB at A0000. Both numbers are
variables: `[EB150]` is the length of a line, `[CD170]` that of a bank.

**Here** `flow.py` (`LINEAR`) puts 640 and 0x4B000 there, and changes three comparisons that ask whether a letter reaches into the next bank. Then there is one
bank, and it is the whole picture: plain memory from A0000 on. No other instruction is touched. The original does the same with these seven numbers changed: the lockstep and
the recordings compare with that.

- **One difference comes with it.** The star function counts banks as lines × bytes / bank and drops the rest: with 64 KB these are seven, so DOS has no stars from line 448 on, and the
  view goes down to 455. Here they are there.
- **One source, two programs.** `page.s`, `view.s`, `check.s` and the view (`flight.s`, `space.s`, `sprites.s`, `fview.s`, `fvars.s`, `flight.asm`) are assembled twice, with `WIDTH` and `HEIGHT`. The
  names of the second get `big_` in front, what the rest calls becomes an entry that asks `big`. Their variables lie at the same addresses: only one of them runs at a
  time.
- **The painters** (`natives.py`, `MARK`) find the note of a byte's 16 pixels with 16-bit arithmetic, which 64,000 bytes allow and 307,200 do not. `falcon.py`, `marked_twice()`, makes
  second copies with 32 bits, and asserts that each note has been found. One painter is used in 640×480 only, `0x4C994` (instruments).
- **Display.** RGB: 640×480 interlaced, VGA: 60 Hz. The Videl then takes about 17 or 42 % of the bus. A picture appears at a vertical blank when it is complete, in both sizes.

Errors that only this size showed: `bfset (a0){d0:d1}` with d1 = 0 sets 32 bits, not none (an outline's empty line, `sprites.s`); `memmove` copied one byte too many below 20 bytes; a file read of 0 bytes was
mirrored as 64 KB; the painter `0x4C994` left no notes.

## Proof

| | |
|---|---|
| **Lockstep** (`lock.py`, `play.py`, `storm.py`) | The unchanged program runs on a small PC (`pc/cpu.c`, `hw.c`), the translation on a 68030 core (Musashi), both from one function entry to the next. There the order must be the same, all registers, the stack pointer and every byte that either side wrote. Random players: rooms, flights in both sizes, every key. Longest run: 14 players, 124,743,559 entries, no difference. With the sound's drivers in it, as the program is now: 3 players of 60 s, 17,772,600 entries, no difference |
| **Led players** (`states.py`) | The same lockstep with players who know the way: every room, all states with films and talks, a tour of duty, the pilots' register, the flight recorder's desk and camera, and 105 missions flown at random. No difference, with the sound's drivers too; one of the 105, the training, ends at the [original's own crash](functions/recorder.md#goals-without-goals). With the random players 1,951 of the 2,190 functions have been run |
| **Block by block** (`blocks.py`, `pc/blocks.h`) | What no player meets. Between two blocks the translation owes the PC every register, the stack pointer and the flags that are still read, so a run may begin at any label, with any registers, flags and stack, in the memory of a flight, in which bytes that the block reads or writes are others each time. Both sides go from label to label; a call comes back at once, with anything in the registers. 73 million runs, 813 million comparisons, no difference in any of the 16,658 blocks; 181,068 of the 182,561 instructions (99.2 %) are in it. The rest is behind comparisons with a number that chance does not meet. *Does it see an error?* Of 2,002 single bits turned in the translated code it noticed 1,928; nearly all of the other 74 change nothing (a bit that the 68030 does not look at, a byte that is loaded next, `asr` for `lsr` before a byte is taken), some need one certain number |
| **Pictures in flight** (`picture.py`) | The Falcon build flies in Hatari with random keys and mouse. For some pictures its memory is taken before the drawing; the original then draws the same picture from that memory on the reference PC, and all pixels are compared. The finished program, 12 missions in both sizes: the view 129 pictures, the recorder's desk 168, map, views and pages behind the keys 206; no difference. Before that some 1,300 more. With sound: 430 pictures of all these kinds, and 232 more with the mixer as it is now, no difference. With the faster view of 2027-01-02, 12 missions in both sizes: 440 pictures and 30 more of the battle in b12m4mm at 640×480, no difference; with the faster films of the same day in the program 240 more, none either |
| **The logic in flight** (`frames.py`) | The same flights; all 10,813,440 bytes of the PC's memory are taken where one picture begins and where the next one does. The original goes on from the first on the reference PC, with the time that the Falcon took, and has to arrive at the second. This has everything in it that is written by hand. The finished program, 12 missions in both sizes: 180 steps from one picture to the next, no difference; before that 262 more; with sound 172, and 170 with the mixer as it is now, no difference. With the faster view of 2027-01-02, 12 missions in both sizes: 172 steps, no difference; with the faster films of the same day too, 182 more, none either. It finds what no picture shows: a byte that `flight.s` set to 1 where DOS has 0x40 (`0xD4055`, only ever compared with 0), and last the light's step `[0xEBF22]` (below) |
| **By hand** (`leaf.py`) | `0x4C168`, `0x8FA8C` and the copies between memory and page, each beside the original with random input: 9,000 rounds, no difference. What was added for the films and the rooms on 2027-01-02 (`leaf.py 20000`): 20,000 rounds of each, of filled areas, sizes and the copies between canvases 5,000, of whole pictures 1,000 from the CD and 3,000 on their way to the display, where page, notes and planes are compared; no difference. The mixing of the effects, 2,000 blocks of none to four voices, some with up to 39 short pieces, beside the engine's own: each value of the ring is within 3 of 32,768 |
| **Sound** (`opl.py`, `synth.py`, `compare.py`) | The decoder on the 68030: 41 series of register writes, every event as in F030OPL2. The synthesizer on the DSP: every sample is that of F030OPL2's reference, also between 1,315 pictures of the flight, whose pixels stay the same. The whole, recorded in Hatari beside the reference PC: in the flight 287 of 299 notes are the PC's at the same distance from each other (320×200 and 640×480 alike), what is missing or added lies where one song goes over into another;
  94 to 99 % of the pieces of 0.2 s are like the reference's music, with the effects above it; the PC's effects are found again with a likeness of 0.86 to 0.99, a speech's 12 pieces where they belong. With the faster films the music of the main room is no longer in pieces: 494 notes in a row are the PC's at the same distance, before at most 290 (`compare.py room`); the opening's music and effects as before |
| **The rest of the game** (`handover.py`) | Two reference PCs fly the same mission for 60 s; on the second everything that the original's drawing wrote is put back, but for what the Falcon's view writes too. ~~The memory at each picture's begin must be the same, but for the two lists of the last picture's stars: 13 missions~~ (2027-01-01: that was too much said.) In seven of twelve missions the game goes the same way to the end, and what differs is the two lists of the last picture's stars (`0xDC7E4`, `0xDD3E4`), which `view.s` fills itself when the original needs them, and some variables (`0xED2xx` to `0xED501`, `0xF4D92`, `0xF4E92`, `0xF4FAA`, `0xD4CB4`). In the other five (b4m5gm, b8m6dm, b9m1dw, hd3m, b13m5aw) the two part after 2 to 48 s. The version before the sound gives the same lines. Whether the original reads one of them or the test is at fault is open; `frames.py`, which compares the Falcon's own memory, finds nothing in the same missions |
| **Who paints** (`seam.py`) | 12 missions of 60 s each: every writer to the VGA in flight is one that the view knows |
| **Every page** (`picture.py`, CHECK) | Three pages, and notes for each about what the view and the painters left there. After each picture the page is compared with its notes: no group of 16 pixels without one, in all runs since |
| **Rooms** (`tour.py`) | The same keys on the Falcon and on the PC. What Hatari shows is the program's page, pixel for pixel, but for what changes between the moment of the picture and that of the memory (a door that moves, the line of messages: 10 of 115 pictures); what stands still is as on the PC. 13 tours, one of them switches the resolution there and back. Again with sound, 12 tours with longer waits, as fades take longer: 6 of 80 pictures, each in a small place where a text fades in, a ship turns or the briefing's map moves. With the faster films of 2027-01-02, 12 tours, 80 pictures: in 76 what Hatari shows is the page. In the other four its frame is a moment older; there the display's own memory, now saved together with the page, is compared with it: no difference. In 22 more with the faster view too, four such frames; in two of them the 16 pixels that were just being written |
| **Files** (`tour.py mission leave`) | A new pilot flies a mission and leaves: the pilot's file and `FOPTION.CFG` have the same bytes as on the PC, in both sizes |

`frames.py` leaves out, and says why: the display, the sound driver's and the interrupts' counters, return addresses (they are on the 68030's own stack), and two places where the original
stores what lay on its stack before and never looks at it: the bytes behind a message's text (`0x330CC`) and the counter `+0xD7` of a weapon that does not fire (`0x37B25`; `0x2D5AF`
asks `+0xD5` first).
It also gives the reference `[0xEBF22]` as it was before the view (2027-01-02): the light's step of the last edge with light, which `flight.s` does not leave behind. In the small picture of the target a face without light takes it along into the points of its edge (`0x58831`), where
nobody reads it: with either value all memory is the same but for these four bytes, the display too.

Hatari runs without a window in all these checks (`hatari.py`): with one, the mouse on the desktop flew along, and one step in 92 differed for that.

`picture.py` found two errors that 1,315 recorded pictures had not: the buffer above, and `bfset (a3){d0:1}`, whose
offset is all 32 bits of d0. A recording shows one picture at a time; a flight also has what the last one left.

## Differences

| | DOS | Here |
|---|---|---|
| Sound | music, effects, speech on the cards of `IMUSE.INI` | the same on an Ad Lib and a Sound Blaster Pro (~~none, the owner's decision for the first version~~, 2027-01-01); music up to 0.4 s later in flight; the synthesizer is [not exact to the chip](#unproven) |
| Resolution in flight | 320×200 or 640×480, an option | the same (~~320×200; the option has no effect yet~~, 2026-12-31); 320×200 where there is no memory for more |
| Stars in 640×480 | none below line 447 | down to the view's last line, 455 ([640×480](#resolution)) |
| Joystick | two axes, calibration | none; mouse and keyboard |
| Down, then up on the goals of a flight without goals | [a crash](functions/recorder.md#goals-without-goals) | the empty page stands still |
| Colours | 6 bits | the same 6 bits; the Falcon's palette takes them exactly |
| Pictures a second | 70 on a fast PC | [below](#speed); the game's own clock compensates, as it does on a slow PC |
| Order inside a picture | the cockpit's holes are painted from the top | a page appears when it is complete |
| Where [EB75D] or [EB29C] is set, or no DSP | | the original's code draws, slower |

## Speed

Emulated: patched Hatari, TOS 4.02, cycle-exact 68030 at 16 MHz and DSP at 32 MHz. The figures of 2027-01-01 and later are from the
binary of 2026-12-31, SHA-256 `77997245…`; earlier ones may be from that of 2026-12-28, `c01bdebf…`. The view alone takes the same time
in both: 89.7 ms in the mean at 320×200. No real Falcon has been measured.

A picture in flight takes its own time, then the game's logic runs once for the time that has passed. The view alone, over all
recordings, VGA, without sound, before and after the work of 2027-01-02 ([what was done](dsp-3d.md#built-and-measured)):

| ms a picture | mean | median | 95 % below | most |
|---|---:|---:|---:|---:|
| 320×200, before | 89.7 | 70.1 | 220 | 530 |
| after | **85.7** | **66.5** | 220 | 538 |
| 640×480, before | 174.3 | 92.8 | 518 | 1,621 |
| after | **156.1** | **86.2** | **422** | 1,492 |

The view is a quarter to a third of an ordinary picture, so the whole game gains less: see "After the view became faster" below. Mission b1m3bm, eight ships in sight,
RGB monitor, 2026-12-31:

| ms a picture | 320×200 | 640×480 |
|---|---:|---:|
| everything translated, before the native view | 728 | 1,501 |
| with the view of `flight.s` | 177 | |
| and with `times.py`, the walks through tables and what followed | **159** | **226** |
| the same on a VGA monitor | 180 | 304 |

**With sound** (2027-01-01, the same scene, RGB, nobody at the controls; the means of pictures 19 to 44 and 44 to 69 after the start):

| ms a picture | 320×200 | 640×480 |
|---|---:|---:|
| `SILENT=1`: `IMUSE.INI` names no card | 165, 171 | 244, 238 |
| music and effects | **243, 236** | **351, 324** |
| the same flight with the guns firing, silent | 195 | |
| and with sound | **318** | |

So this scene has about 4 pictures a second in 320×200 and 3 in 640×480 with sound, 6 and 4 without. The 68030 spends some 50 ms of a picture on sound: the engine 18, the synthesizer's samples into the ring 17, the decoder 9, the Ad Lib's driver 5; with the guns firing 86.
The rest of the difference follows from these: the logic has more steps to do for a longer picture. Who wants the old speed leaves the names in `IMUSE.INI` empty.

**The heaviest mission measured**, b12m4mm, among many ships and explosions, in steps of eight pictures from the start:

| ms a picture | 320×200 | 640×480 |
|---|---:|---:|
| silent | 188 to 232 | 284 to 451 |
| with sound | 310 to 616 | 484 to 678, in two of three flights then 1,000 to 2,000 for a while |
| with sound, as the effects were mixed first | 334 to 807 | |

With the share s of the sound and l of the logic a picture takes V / (1 − l − s), V being the view: where l is large already, sound costs more than its own time. In the slowest stretch (pictures 59 to 64, 1,350 ms) the sound is 19 %. Half of the time, 654 ms, is the view's, and 264 of that one
routine's that draws turned explosions and ~~unpacks~~ unpacked their whole picture each time, however small it is drawn ([since 2027-01-02 once](dsp-3d.md#built-and-measured)). The music has gaps there, as a picture can take longer than the 1.3 s of the ring; the effects go on.

Without sound, in 640×480, the view takes 70 ms, the instruments 29, bringing what was painted onto the planes 19, stars and lines 18 to 25; the
game's logic about 100 in both sizes. The logic is 134,600 PC instructions a picture, about 11 cycles each; no function has more than 6 % of it, and most of
the cycles fetch instructions from ST RAM. So the next step there is not a better translation but fewer instructions.

**After the view became faster** (2027-01-02, RGB, nobody at the controls; the mean of pictures 3 to 99, in b12m4mm with sound the steps of eight pictures as far as the flight went). "Before" was measured again with the same commands:

| ms a picture | before | after |
|---|---:|---:|
| b1m3bm, 640×480, silent | 236 | 231 |
| with sound | 339 | 334 |
| b1m3bm, 320×200, with sound | 249 | 237 |
| b12m4mm, 640×480, silent | 348 | 337 |
| b12m4mm, 640×480, with sound, pictures 3 to 50, three flights | 553 to 560 | 534 to 549 |
| the eight pictures after that, the slowest | 1,704, 1,894, 2,057 | 887, 1,654, 1,750 |
| the next eight | 1,202, 1,382, 1,504 | 1,080, 1,082, 2,072 |
| b12m4mm, 320×200, with sound, pictures 3 to 50 | 349 | 345 |
| pictures 51 to 99 | 415 to 1,563 | 408 to 644 |

So an ordinary picture is only 1 to 5 % shorter: there the view was not the largest part. In the slowest stretch of the battle two of three flights are 13 and 17 % faster; the third went another way, and so did the one at 320×200, as each picture's time decides how the battle goes on. What can be compared picture by picture is the table of the view alone. Silent and in 320×200, where there is no figure from before by the same way, it is now 164 ms in b1m3bm and 216 in b12m4mm.

### Films and rooms

`python translate/pace.py` takes the time of five routes between marks, by the program's own clock, here and on the reference PC; `pace.py cost ROUTE` the 68030's cycles of each function between them.
"Before" is the program of c4e8b0d. Hatari `77997245…`, RGB, 14 MB, 2027-01-02. Seconds:

| | PC | silent, before | now | with sound, before | now |
|---|---:|---:|---:|---:|---:|
| the logo | 6.8 | 33.3 | **16.2** | 38.6 | **19.4** |
| the title with its text | 55.7 | 197.0 | **84.5** | 226.3 | **100.4** |
| film 10, whole pictures from the CD | 24.1 | 162.8 | **75.0** | 228.5 | **105.4** |
| film 60, ships in front of a picture | 5.2 | 34.6 | **17.1** | 44.8 | **22.9** |
| menu: from the click into the combat chamber | 3.1 | 24.3 | **8.6** | 30.4 | **10.7** |
| chamber: from the click into the briefing | 1.3 | 11.9 | **8.1** | 15.3 | **11.0** |

The briefing's picture is complete 0.3 s after that, on the PC 2.2 s. Where the time went, seconds without sound, before → now:

| | logo | title | film 10 | film 60 | to the chamber | to the briefing |
|---|---:|---:|---:|---:|---:|---:|
| from canvas to canvas, page and display | 14.0 → 7.4 | 80.4 → 31.0 | 60.9 → 41.7 | 10.0 → 4.8 | 6.1 → 3.2 | 2.9 → 1.2 |
| the CD's pictures unpacked | | | 71.4 → 16.3 | | | |
| pictures of runs drawn | 6.0 → 1.8 | 40.8 → 10.5 | 0.3 → 0.0 | 8.4 → 2.7 | 7.5 → 2.7 | 0.8 → 0.5 |
| the title's text | | 34.3 → 14.7 | | | | |
| filled areas | 2.9 → 2.1 | 9.0 → 8.1 | 3.4 → 3.1 | 2.6 → 1.0 | 5.9 → 0.4 | 1.2 → 0.4 |
| colours | 2.6 → 0.1 | 1.0 → 0.0 | 8.6 → 0.5 | 2.6 → 0.1 | 1.7 → 0.1 | 0.3 → 0.0 |
| the heap | 2.2 → 1.0 | 4.5 → 2.1 | 1.2 → 0.6 | 2.6 → 1.4 | 0.4 → 0.3 | 0.3 → 0.2 |
| the mouse | 0.4 → 0.1 | 4.4 → 0.9 | 1.2 → 0.2 | 0.8 → 0.1 | 0.2 → 0.0 | 0.2 → 0.0 |
| files | 0.4 → 0.3 | 3.9 → 3.7 | 3.9 → 3.7 | 2.0 → 1.9 | 0.1 → 0.1 | 0.0 → 0.0 |
| ships in 3D, by the original's code | | | | | 0.4 → 0.4 | 4.0 → 3.8 |
| all else, translated | 4.9 → 3.5 | 18.5 → 13.4 | 11.8 → 9.0 | 5.7 → 5.2 | 1.9 → 1.4 | 2.2 → 2.0 |

- **The display.** A film's picture was compared with the one before, copied to the page, compared there with what is shown, and then turned into planes. Now one pass does it: 451 cycles for 16 pixels that are new instead of 712, 116 for those that are not. That is what the bus needs for them.
  And the whole page is no longer searched eight times a second for what nobody draws there ([Picture](#falcon)).
- **Short runs.** The skies are rows of one pixel, the ships and the CD's pictures runs of 1 to 7. What costs is not the pixels but what is done between two runs. The CD's pictures need 148 cycles a run now, not 650.
- **Each picture from the CD is brought to the page twice**, by the routine for the transitions between films (`0x904C0`); the second time nothing is new. It stays so, for what is shown must not change; it costs 29 ms of a picture's 300.
- **The title's text** is drawn narrower line by line, and 45 % of its pixels are the blank ones at both ends.
- **Little things asked often:** a film asks for the mouse 23 times a picture, each time through four functions and two software interrupts; the colours were compared one by one.

Nothing of this changes a pixel or a byte ([Proof](#proof)). What is left is mostly the bus: in film 10 each of its 251 pictures is 64,000 bytes that go through two canvases and the page before they are planes. The way into the briefing is 15 pictures of ships in 3D, which the original's code draws,
for only the flight has the DSP. Not tried: the DSP for these two; it makes the music meanwhile.

In such a room a picture can take longer than a click: the game asks for the mouse's buttons once a picture, so the layer keeps a click for it, up to a second (`mouse_now`).

## Unproven

- 239 of the 2,190 functions, 7 % of the instructions, no player has run. 143 of them nothing calls, or only others of these; among the rest are the end of a level of the training (`0x2AC74`) and parts of the C library. They are proven block by block only,
  which says that each does what the original's does, not that the layer below them (`rt/falcon/`) has all they would want from it. (~~About 550 functions, and the states 182, 183, 190 and 275~~, 2026-12-31.)
- 1,493 instructions that no run of `blocks.py` reached, unless a player did.
- Real hardware: everything above is Hatari's.
- The sound of a real OPL2. F030OPL2 is compared with its own reference only; its envelopes and vibrato go in steps of 32 samples. `SETMUSE`'s other cards (Roland, General MIDI) are not there.
- The order in which interrupts fall between instructions: in the lockstep they come at function entries only.
- 640×480 on a real monitor: interlaced on RGB, a third of the bus gone on VGA.
- `[EB75D]` and `[EB29C]` views have been compared in the lockstep, not as pictures from the Falcon.
