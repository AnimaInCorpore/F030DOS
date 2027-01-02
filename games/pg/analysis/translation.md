# The whole game on the Falcon: PANZER.EXE translated

Written 2026-12-31. DOS image `game/EXE/PANZER.EXE`, unpatched (hash in [executable.md](executable.md)). Addresses are the
vaddrs of the port's `sub_` names; in the PC's memory the code lies 0x16D000 higher, the data object at 0x1E0000. The two sound
drivers `game/EXE/A32SBFM.DLL` and `A32SBDG.DLL` (hashes in `translate/drivers.py`) follow as 0x74000 and 0x78000.

**What it is.** The program's 32-bit code is translated to MC68030 code by `translate/`, function by function and
instruction by instruction, and so are the game's own drivers for music and effects. DOS, its extender, the display driver,
timer, sound card, keyboard and mouse are replaced by a layer written for the Falcon; the loops that draw a shape, the map's ground and what the computer looks for most are written by hand. It is
the original's logic, not a rewrite of it.

**It departs from METHOD.md §4.3a and this port's `AGENTS.md`**, as the owner decided for this route: there is no semantic
JavaScript reference and no function record for the translated code. In their place the original program itself runs
beside the translation and every write of the two is compared ([the proof](#proof)). So this route shows that the program
behaves as in DOS, not that anybody has understood each function. The bounded translator of
[x86-translation.md](x86-translation.md) is a different tool and goes on by its own rules.

**Status: PARTIALLY RESOLVED. The game runs from the credits to the desktop in Hatari**: menus, the list of scenarios, the
map with movement, fights, purchases and refitting, the computer's turns, the campaign with its briefings, saving and
loading, with music and sound effects. It needs a Falcon with 14 MB. It has not run on a real Falcon.

```text
python translate/falcon.py play              build it from the player's files and start it in Hatari
python translate/lock.py [-s] [ROUTE]        the translation beside the original, 34 ways through the game; -s: with sound
python translate/blocks.py 20000 1000        every block of the code beside the original's from the same random state
python translate/blocks.py errors 1200       and whether that sees an error
python translate/hatari.py ROUTE SECONDS     such a way on the Falcon, with pictures; MONITOR=rgb for a television,
                                             SOUND=1 records, SWITCH=0, 8 or 9 is another choice in the game's set-up
python translate/compare.py qemu             the reference PC beside what QEMU gave
python translate/compare.py pictures         the way to the Poland map in DOS and on the Falcon, picture by picture
python translate/compare.py memory FUNC      all of the game's memory on the two when a function is first entered
python translate/compare.py sound ROUTE SECONDS   music and effects: what the cards are told, and what is heard
python translate/screen.py [map] [N [SEED]]  the copy to the Falcon's planes beside a model, with interrupts in the middle of it; map: only what is marked
python translate/ground.py [panes] [N [SEED]] the map's ground beside the original's from one random map to the next; panes: copies, fills, letters, shapes
python translate/mouse.py                    mouse and keys as the bytes of the Falcon's keyboard processor
python translate/box86.py table              the same clicks timed on the Falcon and, with the original, on five PCs in 86Box
```

Nothing that `translate/` makes may be committed or published: `pg.s`, `falcon.s` and `PGF030.DAT` are derived from the
player's `PANZER.EXE` and drivers. The synthesizer is F030OPL2's, from its checkout beside this repository, so the program is under GPL-3.0.

[Translation](#translation) · [By hand](#by-hand) · [Falcon](#falcon) · [Sound](#sound) · [Proof](#proof) · [Faults found](#faults) ·
[Differences](#differences) · [Speed](#speed) · [Unproven](#unproven)

## Translation

| File | |
|---|---|
| `image.py` | the program as it lies in memory, fixups applied |
| `flow.py` | follows the code from the entry, `re/seeds.txt`, the fixups, the drivers' tables and the switch tables: 941 functions, 106,127 instructions, 5,324 of them in the drivers |
| `drivers.py` | the two sound drivers as the game loads them, always to the same places |
| `live.py` | what each instruction reads and writes, and which registers and flags are still read after it, over the whole program |
| `emit.py` | the 68030 source; within a block it follows known values, addresses in a0–a2 and the flags |
| `build.py`, `falcon.py` | source and program for the lockstep, and for the Falcon |

**Memory is reversed.** The PC's byte at linear address L is the host's byte at B − 1 − L. A long at L then has the
68030's byte order at B − L − 4, so no access swaps bytes, and every pointer keeps the value it has on the PC.

**Registers.** d0–d5 are eax ebx ecx edx esi edi; a4 is B − ebp, a6 is B − esp but for a distance known in each block; a5 is
B, a3 a point in the variables most used. d6, d7 and a0–a2 are free everywhere. a7 is the 68030's own stack and has the return
addresses; where DOS has one there is a hole.

**Flags** come from the 68030 where they agree and are made only where they are read. A register that a function saves
and that none of its callers goes on to use is not saved.

**Calls through a pointer** go to the function's address on the PC: there, in the reversed memory, lies a jump to its translation.

**Not translated** are ten instructions, each a stop with its address (`rt_bad`): `iret` and `retf` at the end of interrupt
handlers that the Falcon has its own for, and `lsl`, `sidt` and `int 3` that are for other DOS extenders.

## By hand

| Place | |
|---|---|
| `0x58AB4`, `0x58F9E` with `0x58EB8`, `0x59476` | a shape is clipped and drawn, plain or through a table of colours: `rt/shapes.s` |
| the loop at `0x5C756` | the pixels of a letter: `rt/shapes.s` |
| `0x11448` with `0x10A64` | the map's ground, all hexes that can be seen: `rt/ground.s` |
| `0x5AA27` | a copy from one picture to another: `rt/panes.s` |
| the beginnings of `0x5A948`, `0x595A9`, `0x5C5EB` | a fill, a scaled shape and a letter also mark where they draw: `rt/panes.s` |
| the beginnings of `0x67E50`, `0x6B929` | reading from a file is counted: `rt/ground.s` |
| `0x485BE`, `0x4874F`, `0x48DFE`, `0x4D211` | what the map has at a hex; the next hex in a direction; how far two are apart; the class of a unit: `rt/plan.s` |
| the heads of thirteen loops through the units (`LOOPS` in `build.py`) | on to the next unit that counts: `rt/plan.s` |
| `0x6BC17` | the library's fill: `rt/plan.s` |
| `0x6C78E`, `0x6DE92` | an interrupt from C; the way back to the text screen: `rt/falcon/dos.s`, `video.s` |
| `0x651F3` | the timer interrupt of the sound library, which calls the game's own clocks: `rt/falcon/host.s` |
| `A32SBFM.DLL` + `0x13B6`, `A32SBDG.DLL` + `0x338` | a register of the Ad Lib with its waits; a wait for the screen's retrace: `rt/falcon/sound.s` |
| the nine entries of `LIB/DRV/VESA480.DLL` that the program calls (0, 1, 2, 5–9, 11) | [display-driver.md](display-driver.md): `rt/falcon/video.s` |

`build.py` puts them in (`HAND`, `MORE`, `AGAIN`, `LOOPS`). The shapes, the letters, the ground, the copies and the planning run in the lockstep like translated code. The rest is the layer that the lockstep replaces by the
reference PC, and is looked at on the Falcon.

**Shapes are kept as solid runs.** The game draws the whole map for each click, from some fifty shapes with a run for every four or five pixels.
`shapes.s` keeps such a shape as lists of solid pixels between gaps, the colours already looked up, and draws from that. 1 MB is for this (`loader.s`); when it is full, all
are forgotten and kept anew. Without that memory, and for an interrupt that comes in the middle, the shapes are drawn from the original, as before.

- *Is the shape still the same?* Shapes come from files. So a 32-bit sum of all its bytes is made and compared when the game has read from a file since, otherwise one of its first 32 bytes, where its size is: that
  for each drawing, while the map is drawn (`0x14AEF`) once for each shape and map. In all 34 ways nothing writes to a shape or to the colours while that function runs. A shape that changes
  without changing its sum would be drawn as it was, and so would one whose later bytes are written without a file; the lockstep has seen neither.
- *What is kept:* on the map each shape, elsewhere one that comes a second time, and none that needs more than 64 KB.
- *In the tests* there are only 192 KB, so that they are forgotten now and then there, too.

**The map's ground is kept.** For each click the game clears the map's bitmap and draws the 117 hexes in view on it, each with its ground, what else is there and its line, plain or darkened; the units come after that. Of the nine times that it does so
in the clicks that are measured below, six make the picture that is there already and three darken or lighten some forty hexes. `ground.s` keeps the finished ground in a picture of its own and with it, for each hex, what was
drawn there.

- *What has changed* is found by making that list anew: shape, darkened or not, line, flag. Around each hex that differs a rectangle is drawn again, with everything that reaches into it in the original's order, as the hexes overlap.
- *All is drawn again* when something changes that all hexes share: the map's place, its zoom, the table of colours, the shapes' files, the size of the picture, or when a file was read. Of the files only those count that
  are read beyond the first megabyte, where the shapes are. Each move reads its noise into the sound driver's buffer below that, and with sound on this alone made the whole ground new.
- *What is not as the game has it* (two layers of ground, a pane that is only a part of its bitmap) goes on in the translation.
- *Memory:* another 300 KB behind the shapes' megabyte. Without them the translation draws the ground.

**Marks say where the map was drawn on.** The ground then has to get into the map's bitmap and the bitmap to the screen, 300 KB each time. `panes.s` has two bits for each 32×8 pixels of it: the bitmap is not the kept ground there; it may differ
from the screen there. Whatever draws in the bitmap sets both: shapes, letters, fills, copies and the ground itself. The ground is copied only where the first is set, and the display driver copies the map only where the second is.
What is drawn on the screen over the map, a menu or the pointer, sets the second as well.

**The computer's planning looks for units.** To learn who stands on a hex the game goes through all 200 records of a side, six times for the six hexes around one, and the compiler left every variable of it in
memory: some twenty of its instructions for each record, and most records are empty.

- *The loop stays, its head skips.* There a search of four instructions goes on to the next unit at that hex, or the next that there is, and only for that one the translated body runs. So what the body does is not
  written a second time. What the loop leaves behind for others to read (a pointer, edx, the upper half of eax) is set as by the last record, or that record still goes through the body.
- *What the map has at a hex* went through three functions. The usual case, a byte inside the map, is done at once; all others go on in the translation.

## Falcon

| File | |
|---|---|
| `loader.s` | `PGF030.PRG`: gets the memory and reads the translated program and the PC's memory at `main()` from `PGF030.DAT` |
| `host.s` | start and end, clock, mouse; after a crash the registers as text |
| `video.s` | the display driver, 640×480 in 256 colours |
| `dos.s` | DOS and DPMI by way of GEMDOS |
| `sound.s` | the Sound Blaster and the Ad Lib that the drivers see; `../../opl.py` puts F030OPL2's register decoder and stream host beside it |
| `test.s` | only for the tests: keys, mouse and pictures from a file, each at its time |

**Start.** The PC's memory is taken when `main()` is entered, so the extender's and the C library's start do not run on
the Falcon. The program is assembled for one place and moved to where the memory is.

**Picture.** The game writes into its own bitmaps and hands rectangles to the driver. Here each group of 16 pixels is compared with a copy of the screen, a byte a pixel, and what is
not as before goes there and at once, as the Falcon's eight planes, to the screen. Groups of which a rectangle has only a part, and those of a copy that interrupts another one,
get a mark instead, and the vertical blank turns the marked ones into planes; when that took several blanks, the game has as many and one more for itself before the next. Of the map, whose bitmap goes to the screen as a whole for each click, only
the squares are looked at that were drawn on since ([By hand](#by-hand)). On a VGA monitor
the mode is 640×480, on a television or RGB monitor 768×480 interlaced with the picture in its middle.

**Clock.** Timer A comes 256 times a second and counts the PC's clock with it. At the rate that the game has set it calls the sound
library's functions as that library does. An interrupt that comes late is made up for, up to 150 ms; none was lost in the runs below.

**Input.** TOS reads the keyboard, so letters are where the country has them. **Undo is Escape; Help is F1.** The mouse's packets are
counted here, a count a pixel, and written to the three words where the game's own real-mode program leaves them on the PC.

**Files** are the player's own, in the game's folders. Of `SOUND.CFG` the player's two choices count, music and effects, as the game's
own set-up writes them; for the card the answer is always the Sound Blaster with FM music. The file on the disk stays as it is.

<a name="sound"></a>
## Sound

**The drivers are the player's own**, translated like the program. `A32SBFM.DLL` turns the XMIDI songs into register writes for the
Ad Lib's chip; `A32SBDG.DLL` gives the effects to the Sound Blaster, block by block. Both and the library in the program run
at the original's 120 interrupts a second.

**Music.** Each register write goes to F030OPL2's decoder and on to its synthesizer on the DSP, which plays nine voices at 49,170 Hz. When a song changes all
its instruments at once the 68030 needs 55 to 70 ms for what the PC does in a few. So a write is heard 62 ms after its interrupt was due, not
after it was done: a late interrupt does not move a note, and a chord begins together.

**Effects.** `sound.s` is the card: ports, DMA, its interrupt at the end of a block. It makes 192 samples for each of the DSP's periods of 15.6 ms, in
straight lines between those of the card; the DSP mixes them with the music.

**The DSP is kept busy.** It calculates up to a period ahead. In dense music it needs more than 15.6 ms for some periods, and then each wait for the
68030 is a gap that can be heard. Two things together ended that (13 late periods of 2,211 before, none after, the same 48 s):

- the samples are ready before the DSP asks, and go over in one piece (7 left);
- the DSP calls the 68030 by the host port's interrupt when it is ready for a period, and when it has taken the first word. Before, that waited for the
  next tick of Timer A, up to 3.9 ms. The timer still does the same, so a machine on which that interrupt fails plays on as before.

**Without the DSP** (another program has it, or `OPLDATA.BIN` is missing) the game gets the "no sound" that its own set-up writes, and runs on.

## Proof

**The reference PC** (`translate/pc/cpu.c`, `hw.c`) runs the player's unchanged `PANZER.EXE`: a 386, DOS/4GW's calls, DOS,
VESA, timer, Sound Blaster with its FM chip, keyboard and mouse. Time is counted in instructions, so a run repeats exactly. It is written for this, so it is
itself compared with what QEMU gave (`compare.py qemu`): the picture of the Poland map has 0 of 307,200 pixels different, 162 of
its 164 colours are the same and the two others are those that change with the clock; the unit table has the same SHA-256
([equipment-country-producers.md](equipment-country-producers.md)); the six files on the way there are opened in the same order
([scenario-route.md](scenario-route.md)).

**Lockstep** (`pc/lock.c`, `lock.py`). The original runs on it, the translation on a 68030 (Musashi) in the same process.
Both go from one event to the next: the entry of a function, an INT, a port, a call of the display driver. At each the
order must be the same, the registers that are still read, and every byte either has written. What the translation leaves
to the machine only the reference does, and its result is copied over.

| Ways (`route.py`) | |
|---|---|
| `turn`, `fight`, `monkey1`–`monkey6` | Poland: a move, three turns with fights, somebody who clicks everywhere |
| `poland` … `berlin` | ten scenarios, the computer against itself |
| `campaign1`–`campaign3`, `through` | the campaigns; one given away: ten turns, its end, what follows |
| `shop1`–`shop4`, `refit` | buying, placing, replacements, every button of a unit's menu |
| `saves`, `custom`, `menu1`–`menu3`, `busy1`, `busy2` | saving, loading and quitting; the settings; the menus; much of all of it |

All 34 pass twice, silent and with sound, where every byte to and from the cards counts as well: no difference in 121 million events, 26.4 billion
instructions of the original and 2.5 billion bytes compared, more than 200 minutes of play. Five of them leave the game; both sides do so at the same place.

**Every block** (`pc/blocks.h`, `blocks.py`). What no player of these ways meets is run all the same. A run begins at any
label with random registers, flags and stack, in the memory of the Poland map, and goes from label to label; a call comes back
at once. At each label these have to agree: registers and flags that are still read, the stack pointer, every byte written, the
registers put away, ebp at calls and returns, the port of an `in` or `out`. What need not agree is filled with rubbish, differently on both sides: registers
that nobody reads, the stack below its pointer, arguments that are used up.

So that a run also gets behind conditions, the original first goes alone, up to three times, and shows which bytes it reads and
writes. What it reads gets other values, often a number that the code there compares with, or what was read just before. What it
writes gets rubbish, or a missing write of what is there already would not show; a write that only the translation makes is wrong
whatever it writes. Pointers to functions get
the addresses of real ones. It is counted how often each block is passed and each conditional jump taken and not taken, and a
label gets more runs until both have come often enough.

22.4 million runs with 310 million comparisons, the drivers' code included, showed no difference (`blocks.py 20000 1000 17`). They reach 103,617 instructions;
with the ways above it is **105,519 of 106,127 (99.4 %)**. Of 15,580 ways out of a conditional jump 14,811 were gone fifty times or more,
256 less often and 513 never. Where the code written by hand does not call what the original calls, the original is followed through those calls.
`panes.s` looks at a picture's address before the original has looked at its size; with a picture at a random address it then reads beyond the memory. Such runs are thrown away, as they are when the original does it: 2,100 of them.

**Does it see an error?** `blocks.py errors` turns one bit of the translation at a time. Of 1,200 it noticed
1,136 in the last run and 1,145 in another, which planted others; of those that looked as if they mattered four more with a hundred times as many runs. The rest are of kinds that change nothing the program does: the next instruction overwrites the
register, that bit of the instruction means nothing, the other condition is always the same there, a variable that nobody reads again. In earlier runs some did
change something, and each showed what the test had not looked at.
The last of these was an ebp that `0x5D19B` put away wrongly. The test gave each caller the right ebp after a call, as every function gives it back, but did not look whether the function had done so where nobody in the original reads it; the caller's end in the
translation does, as it takes the stack from it. Now ebp has to be right at each call, each return and each jump to another function, or neither side may have touched it. Of 180 errors planted only in the code that handles ebp 179 are noticed; the other one stores a value more than it should, in a place not yet in use.

That covers what is translated. In `rt/plan.s` 300 errors of a bit were planted in the same way, and each of the 1,392 possible ones in `0x4874F`, whose cases at the map's edges come up seldom. What was not noticed there, with up to
200 times as many runs, changes nothing either, would need a map of 256 rows or columns, or lets a search stop earlier than it should, and then the translated loop goes on by itself.

**The ground and the marks** (`ground.py`) are too long for the block test, as the original needs two million instructions for one map. Here `0x11448` is called as a whole on both sides, with the same memory, again and again: between two calls
hexes, light, flags, lines, colours, the map's place, its zoom, the size of its bitmap or a shape change at random, and something is drawn over the ground as the units are. Every byte of the picture and every register that is read has to agree. So the one draws
everything and the other only what it takes for changed. The marks for the screen are followed, too: what they say may differ is copied from the map now and then, and after that the copy must be the whole map. 950 maps from four seeds showed no difference.
`ground.py panes` does the same for copies, fills, letters and shapes, plain and scaled, in small bitmaps with random edges: 17,000 without a difference. In the lockstep the ways with sound have the kept ground, and there `0x11448` is one step; the silent ones run without that memory, so that the translated function is compared as well, event by event.

Of 200 errors of a bit planted in `ground.s` and `panes.s` 172 were noticed in 50 maps, and two more in up to 200. The others mean nothing in their instruction, copy or draw more than they need to, leave the same value or the same picture, or concern the screen, which `screen.py` tests: there 51 of 75 were noticed, and the others copy too much.

**On the Falcon** the layer itself is at work, so there it is looked at from outside:

| | |
|---|---|
| `compare.py pictures` | eight screens from the menu to a move in Poland: every pixel the game has drawn has DOS's colour number. In two of them 88 and 66 pixels look different, as three of the 256 colours change with the clock (the frame around a unit's strength, a mark beside it). The monitor shows all eight as the game has drawn them |
| `compare.py memory` | `1b21a`, when the map is first entered: 2,209 of 2.9 million bytes differ (1,609 before there was sound); none of them is in a picture. The clock and what comes of it (random numbers, colours that cycle, the table for a fade between them); the timer of the sound library, which is replaced, with its interrupt stack; what the two drivers keep about the song, which is at another place, and which half of its buffer a sample is at; old interrupt vectors and the jumps to the translated drivers; selectors, segments and handles of DPMI and DOS; the variables of `VESA480.DLL`, which the game loads but which does not run here; on the stack return addresses, saved `ebp` and what a driver's call leaves in the upper bytes of eax; below the stack's pointer what the copies written by hand do not put there |
| `compare.py sound` | below |
| `screen.py` | the copy to the planes on Musashi, random rectangles in 450 rounds from three seeds, in two of three rounds another copy that comes as an interrupt after any number of instructions: copy and planes are as they should be. With a mistake put in on purpose (two planes swapped, an edge a pixel short, a mark missing after an interrupt, two places) it reports a difference each time. `screen.py map` draws in the map's bitmap, marks it and has it copied as a whole or in part, with menus over it, stretched and as an interrupt, also when it moves: in 1,110 rounds the screen was as if all of it had been copied each time |
| `mouse.py` | the pointer stops at the edges and reaches a button, clicks and keys go through the menus to the map: 7 of 7 |
| `hatari.py` | without a window, as a mouse that passes over one moves the pointer in the game; `turn`, `fight`, `saves`, `campaign1` and `monkey1` run to their end; `through` leaves the game where the original does. `shop1` buys and places as the original does, then goes another way: the message YOU MAY NOT PLACE HERE goes away by itself after a second or so, and if it is still there it takes the next click. The Falcon needs longer for a click than the route waits on the PC; with 0.4 s more for each of them the original does the same as the Falcon with each of the next clicks. `turn` also on a television, with each choice of music and effects, and without the DSP |

**What is heard.** `compare.py sound` records the emulator and plays the same way on the reference PC.

- *Registers:* the first 10,897 writes to the music chip, 23.2 s of the title, are the same in the same order. Then a key comes at another moment of the song.
- *Music:* an exact model of the chip plays the original's writes. Each three seconds of that are found in the recording at the same distance, to a hundredth of a second,
  with a likeness of 0.78 to 0.95; at any other place it is 0.00. The rest of the way to 1 is F030OPL2, which does not follow the chip exactly, and the recording.
- *Effects:* each block is looked for in pieces of 1/15 s. The click, a speech and the sound of a moving unit are there, whole and in step, as often as the game has played them.
- *Time:* in 11 runs with sound (`fight`, `saves`, `monkey1`, `campaign1` and `through`, the clicks of [Speed](#speed) twice on a VGA monitor and once on a television, the pictures, the memory, a recording of `turn`) none of 255,793 periods of the DSP,
  66 minutes, came late. Of the PC's clock no interrupt was lost once the game wanted them, but for one on the television, 1/256 s in which the game had its interrupts off; the version before had that, too. Earlier versions were also run with each choice of music and effects.

<a name="faults"></a>
## Faults found

The block test found six that all 34 ways had passed over. Five are rules of the translator that were wrong for a kind of code,
not one place; the last is in a loop written by hand:

- a function that saves ebp and whose callers do not read it did not get it back, though the translation's own epilogue
  takes the stack from it (`0x6D6AE`);
- `shr r, cl` left the flags of the instruction before it (`0x700FC`);
- `adc al, ah` lost the carry while ah was fetched (`0x7061F`);
- before a jump through a pointer, what the function there reads was taken for unread (`0x71ABA`);
- `rep movsw` with the target one byte above the source has to go word by word;
- the clipped shapes counted their lines with a subtraction and looked at its sign, which is wrong when the difference does
  not fit into a long. No shape of the game is that high.

While the planning was written by hand, the block test found one more, which `turn` and `fight` had passed over: one of the thirteen searches looked at the byte beside the one that the original's loop tests (`0x42652`).

<a name="differences"></a>
## Difference ledger

| | DOS | Here |
|---|---|---|
| Music | the card's FM chip | F030OPL2's synthesizer, whose envelopes and vibrato go in steps of 32 frames; every note 62 ms after its interrupt was due |
| Effects | the card, at 8,000 or 10,989 Hz | the same samples with straight lines between them, mixed by the DSP; heard 55 to 77 ms after the game has given the order (`turn`, six blocks in the recording) |
| The player's choices in `SOUND.CFG` | music, effects, both or none, for many cards | the four choices; the card is always the shipped one. "Effects only" runs the music as well, but nobody hears it, as the drivers would lie at other addresses |
| Speech after the credits | lasts as long as the picture beside it is drawn | the same, so about seven seconds here |
| Colours | 6 bits each for red, green, blue | the same |
| When a change shows | while it is being drawn | at a vertical blank; after a large one the next follows up to nine blanks later |
| Shapes | any height | the hand-written loops count to 65,535 lines, far more than any shape has |
| Keyboard | US places | as the country's TOS has them |
| Random numbers | the seed comes from the clock | the same, from the Falcon's |

<a name="speed"></a>
## Speed

In Hatari v2.6.1-devel, F030Arcade's patched cycle-exact build, 16 MHz 68030, VGA. This is an emulator, not a Falcon.

**Against PCs of the time.** The original `PANZER.EXE` in 86Box 6.0, the same clicks at the same places (`box86.py table`; the PCs 2027-01-01, the Falcon 2027-01-02). Seconds from the press of the button
until the game has done what it has to do; where a click came several times, the median. With music and effects.

| | **Falcon** | 386DX/16 | 386DX/33 | 386DX/40 | 486DX/33 | 486DX2/66 |
|---|---:|---:|---:|---:|---:|---:|
| the list of scenarios | **1.5** | 0.6 | 0.4 | 0.4 | 0.3 | 0.3 |
| choosing a unit (7 times) | **1.2** | 0.8 | 0.5 | 0.5 | 0.4 | 0.3 |
| leaving its menu (6 times) | **1.0** | 1.2 | 0.8 | 0.7 | 0.6 | 0.5 |
| moving it by one hex | **2.4** | 2.0 | 1.3 | 1.2 | 1.0 | 0.7 |
| the other side's first turn in Poland | **5.8** | 3.2 | 2.4 | 2.1 | 1.8 | 1.4 |

On average (geometric mean of the five) the Falcon takes 1.5 times as long as a 386DX/16, 2.1 times as long as a 386DX/33, 2.8 times as long as a 486DX/33 and 3.6 times
as long as a 486DX2/66. Of the PCs a second run gave the same medians within 0.05 s. The Falcon's column is the mean of two runs: their medians are within 0.05 s, the move took 2.34 and 2.53 s, the other side's turn 5.85 and 5.71.

- *The PCs:* an OPTi 495SX board with 128K of cache, 8 MB, ET4000AX with the game's own UNIVBE, Sound Blaster Pro, FreeDOS. Neither side waits for a disk; with a hard disk
  of 1994 (86Box's `1994_4500rpm`) a 386DX/33 took the same time but for up to 0.1 s more at the list of scenarios.
- *Both sides are emulated.* 86Box counts cycles from tables and is good for a comparison, not to the cycle. No real PC and no real Falcon was measured.
- *What is measured:* while the game computes or draws it does not ask for keys. A time ends with the last pause in its asking that is longer than 0.15 s. The way from the
  list to the map is not in the table, as the song fades there for 2.4 s. In the other side's turn a space is pressed every 0.25 s, for what is told meanwhile.
- *Pictures* after the clicks show the same menus on all six, and that the unit that was moved can move again.

On the Falcon alone, without sound: 1.2, 0.9, 0.8, 1.6 and 4.7 s. On a television with sound: 1.2, 0.8, 0.8, 1.8 and 4.6 s, as its picture takes less of the memory's time than the monitor's.

**Drawing was made faster** on the same day; before, the Falcon's column was 1.8, 2.3, 3.5, 6.8 and 8.7 s, after it 1.5, 1.8, 2.4, 4.9 and 8.3 s. The time went neither into the translated functions nor into the order of the bytes but into the bus: under
640×480 in 256 colours an aligned long costs 17 cycles, one at an odd address 25. So less is written and read:

- the picture is turned into planes where it is compared, not in a second pass ([Picture](#falcon));
- shapes are drawn from their solid runs ([By hand](#by-hand));
- a copy or a clear that begins at an odd address does one byte first, and long clears use `movem.l`;
- clipping a shape and the pixels of a letter are written by hand.

*The Blitter does not help here.* On an area of 500×480 bytes, each loop in the instruction cache: it clears in 62.5 ms, the 68030 with `movem.l` in 53; it copies in 125 ms, the 68030 with `move.l` in 110. On a television it
is 45 against 37.5 and 89.5 against 77.5. Keeping the bus for itself it also holds up the interrupts of the sound.

**Then the other side's turn,** from 8.3 to 6.0 s. A profile of it (Hatari's, by function) showed the game's own planning in front: who stands on which hex, and what the map has there ([By hand](#by-hand)). That
went from 2.1 s to 0.8 in this turn. The sound library's clock interrupt now saves only the registers it needs when nothing is due, and looks for the timers that run with a loop of two instructions; that and the library's fill
made the other clicks faster, too.

**Then moving a unit,** from 4.7 to 2.4 s, and leaving a unit's menu from 2.3 to 1.0. Here the map's picture was most of it: a move draws it several times, and for six of nine such drawings in these clicks it was the same picture again, which nobody had counted before.

- The finished ground is kept, and only hexes that have changed are drawn again ([By hand](#by-hand)): the move took 3.6 s then.
- The ground is copied to the map, and the map to the screen, only where something was drawn since; and the library's copy between pictures is written by hand.
- Each move reads its noise from a file, and with sound on that made the kept ground count as out of date every time. Now only what is read to where the shapes are does.
- Whether a kept shape is still the same is seen from its first 32 bytes, unless a file was read since.

*What is left* of a move, in a profile with sound: 0.9 s for the sound, 0.5 for the picture's planes, 0.4 for copies, 0.3 for shapes, 0.1 for letters, 0.6 spread over many functions. Of choosing a unit it is 0.5 s for the sound, 0.35 for the planes and 0.35 for the shapes.
In the other side's turn no single part stands out any more; there the planes, shapes and sound had taken about a second each before this.

Music costs about 28 % of the 68030 in the title's song, which has many notes: half of it for the synthesizer's decoder and the DSP, a third for the game's own driver.
Each of these clicks makes the original draw the whole map anew, with the hexes in reach shaded, and a move does it several times. Where the game changes the song it waits until the old one has faded away, 2.4 s, in DOS as here.
The figures were taken with `hatari.py`'s test build.

<a name="unproven"></a>
## Unproven

- a real Falcon, and there above all the interrupt of the DSP's host port, which only Hatari has shown to work;
- how the music sounds beside a real Sound Blaster: it was compared with a model of the chip, by a program, not by ear;
- other sound cards ([audio.md](audio.md)): the game's drivers for them are not translated;
- less than 14 MB: the game takes 2.7 MB behind its data, the PC's memory here is 5 MB and the program 1.4 MB. Another 1 MB is for the shapes and 0.3 MB for the map's ground, if there is as much. With 4.25 MB for the PC the
  original gives up files that it otherwise keeps. An earlier test build left the game only that much, which was not intended, and `turn`, `fight`,
  `saves` and `monkey1` ran to their end in it;
- the screen's share of the memory on a real machine: the mode is TOS's own, 640x480 in 256 colours ($1B), but Hatari's model of the
  bus says that it wants 160 longs a line and gets 153. Hatari shows the whole picture all the same;
- 587 instructions that neither the ways nor the block test nor `ground.py` have run, none of them in the sound drivers: 534 in the libraries, mostly for other extenders and
  video cards and for the end of the program; 53 in the game. Of these 17 are calls of the display driver, where the test of a block ends,
  20 are for shapes in which something passed over is followed by more of it or by the line's end, which none of the
  game's 3,582 shapes has, and 16 lie behind comparisons that the random numbers did not meet;
- a whole campaign to its end, and the game between two people for more than some turns.
