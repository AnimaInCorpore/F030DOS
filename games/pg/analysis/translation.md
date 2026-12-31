# The whole game on the Falcon: PANZER.EXE translated

Written 2026-12-31. DOS image `game/EXE/PANZER.EXE`, unpatched (hash in [executable.md](executable.md)). Addresses are the
vaddrs of the port's `sub_` names; in the PC's memory the code lies 0x16D000 higher, the data object at 0x1E0000.

**What it is.** The program's 32-bit code is translated to MC68030 code by `translate/`, function by function and
instruction by instruction. DOS, its extender, the display driver, timer, keyboard and mouse are replaced by a layer
written for the Falcon; the loops that draw a shape are written by hand. It is the original's logic, not a rewrite of it.

**It departs from METHOD.md §4.3a and this port's `AGENTS.md`**, as the owner decided for this route: there is no semantic
JavaScript reference and no function record for the translated code. In their place the original program itself runs
beside the translation and every write of the two is compared ([the proof](#proof)). So this route shows that the program
behaves as in DOS, not that anybody has understood each function. The bounded translator of
[x86-translation.md](x86-translation.md) is a different tool and goes on by its own rules.

**Status: PARTIALLY RESOLVED. The game runs from the credits to the desktop in Hatari**: menus, the list of scenarios, the
map with movement, fights, purchases and refitting, the computer's turns, the campaign with its briefings, saving and
loading. **It is silent.** It needs a Falcon with 14 MB. It has not run on a real Falcon.

```text
python translate/falcon.py play              build it from the player's files and start it in Hatari
python translate/lock.py [ROUTE ...]         the translation beside the original, 34 ways through the game
python translate/blocks.py 20000 1000        every block of the code beside the original's from the same random state
python translate/blocks.py errors 1200       and whether that sees an error
python translate/hatari.py ROUTE SECONDS     such a way on the Falcon, with pictures; MONITOR=rgb for a television
python translate/compare.py qemu             the reference PC beside what QEMU gave
python translate/compare.py pictures         the way to the Poland map in DOS and on the Falcon, picture by picture
python translate/compare.py memory FUNC      all of the game's memory on the two when a function is first entered
python translate/mouse.py                    mouse and keys as the bytes of the Falcon's keyboard processor
```

Nothing that `translate/` makes may be committed or published: `pg.s`, `falcon.s` and `PGF030.DAT` are derived from the
player's `PANZER.EXE`.

[Translation](#translation) · [By hand](#by-hand) · [Falcon](#falcon) · [Proof](#proof) · [Faults found](#faults) ·
[Differences](#differences) · [Speed](#speed) · [Unproven](#unproven)

## Translation

| File | |
|---|---|
| `image.py` | the program as it lies in memory, fixups applied |
| `flow.py` | follows the code from the entry, `re/seeds.txt`, the fixups and the switch tables: 821 functions, 100,803 instructions |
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
| `0x58EB8`, `0x59476`; the loops of `0x58AB4` and `0x58F9E` | a shape's lines, plain and through a table of colours, whole and clipped: `rt/shapes.s` |
| `0x6C78E`, `0x6DE92` | an interrupt from C; the way back to the text screen: `rt/falcon/dos.s`, `video.s` |
| `0x651F3` | the timer interrupt of the sound library, which calls the game's own clocks: `rt/falcon/host.s` |
| the nine entries of `LIB/DRV/VESA480.DLL` that the program calls (0, 1, 2, 5–9, 11) | [display-driver.md](display-driver.md): `rt/falcon/video.s` |

The shapes run in the lockstep like translated code. The rest is the layer that the lockstep replaces by the
reference PC, and is looked at on the Falcon.

## Falcon

| File | |
|---|---|
| `loader.s` | `PGF030.PRG`: gets the memory and reads the translated program and the PC's memory at `main()` from `PGF030.DAT` |
| `host.s` | start and end, clock, mouse; after a crash the registers as text |
| `video.s` | the display driver, 640×480 in 256 colours |
| `dos.s` | DOS and DPMI by way of GEMDOS |
| `test.s` | only for the tests: keys, mouse and pictures from a file, each at its time |

**Start.** The PC's memory is taken when `main()` is entered, so the extender's and the C library's start do not run on
the Falcon. The program is assembled for one place and moved to where the memory is.

**Picture.** The game writes into its own bitmaps and hands rectangles to the driver. Here they go into a copy of the screen, a
byte a pixel, and each group of 16 pixels that changes gets a mark. The vertical blank turns the marked groups into the Falcon's
eight planes; when that took several blanks, the game has as many and one more for itself before the next. On a VGA monitor
the mode is 640×480, on a television or RGB monitor 768×480 interlaced with the picture in its middle.

**Clock.** Timer A stands for the PC's timer at the rate the game sets, and calls its functions as the sound library does.

**Input.** TOS reads the keyboard, so letters are where the country has them. **Undo is Escape; Help is F1.** The mouse's packets are
counted here, a count a pixel, and written to the three words where the game's own real-mode program leaves them on the PC.

**Files** are the player's own, in the game's folders. `SOUND.CFG` is answered with the "no sound" that the game's own set-up
writes; the file on the disk stays as it is.

## Proof

**The reference PC** (`translate/pc/cpu.c`, `hw.c`) runs the player's unchanged `PANZER.EXE`: a 386, DOS/4GW's calls, DOS,
VESA, timer, keyboard and mouse. Time is counted in instructions, so a run repeats exactly. It is written for this, so it is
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

All 34 pass: no difference in 51.3 million events, 12.4 billion instructions of the original and 1.4 billion bytes compared,
105 minutes of play. Five of them leave the game; both sides do so at the same place. They reach 65,251 of the 100,803 instructions.

**Every block** (`pc/blocks.h`, `blocks.py`). What no player of these ways meets is run all the same. A run begins at any
label with random registers, flags and stack, in the memory of the Poland map, and goes from label to label; a call comes back
at once. At each label these have to agree: registers and flags that are still read, the stack pointer, every byte written, the
registers put away, the port of an `in` or `out`. What need not agree is filled with rubbish, differently on both sides: registers
that nobody reads, the stack below its pointer, arguments that are used up.

So that a run also gets behind conditions, the original first goes alone, up to three times, and shows which bytes it reads and
writes. What it reads gets other values, often a number that the code there compares with, or what was read just before. What it
writes gets rubbish, or a missing write of what is there already would not show; a write that only the translation makes is wrong
whatever it writes. Pointers to functions get
the addresses of real ones. It is counted how often each block is passed and each conditional jump taken and not taken, and a
label gets more runs until both have come often enough.

20.2 million runs with 296 million comparisons showed no difference (`blocks.py 20000 1000 17`). They reach 98,577 instructions;
with the ways above it is **100,237 of 100,803 (99.4 %)**. Of 14,644 ways out of a conditional jump 14,011 were gone fifty times or more,
169 less often and 464 never.

**Does it see an error?** `blocks.py errors` turns one bit of the translation at a time. Of 1,200 it noticed
1,125 in the last run. The other 75 were looked at one by one, and none changes what the program does: the next instruction overwrites the
register, that bit of the instruction means nothing, the other condition is always the same there. In earlier runs some did, and each showed
something the test had not looked at.

**On the Falcon** the layer itself is at work, so there it is looked at from outside:

| | |
|---|---|
| `compare.py pictures` | eight screens from the menu to a move in Poland: what the game has drawn is DOS's pixel for pixel in seven; in the eighth 88 pixels differ, the marker that blinks. The monitor shows what the game has drawn, but for the marker's colours in one, which changed at that moment |
| `compare.py memory` | `1b21a`, when the map is first entered: 1,609 of 2.9 million bytes differ, in 68 places, all looked at. The clock and what comes of it (random numbers, colours that cycle, the table for a fade between them); the timer of the sound library, which is replaced, with its interrupt stack; old interrupt vectors; selectors, segments and handles of DPMI and DOS; the variables of `VESA480.DLL`, which the game loads but which does not run here; on the stack return addresses, saved `ebp` and what a driver's call leaves in the upper bytes of eax |
| `mouse.py` | the pointer stops at the edges and reaches a button, clicks and keys go through the menus to the map: 7 of 7 |
| `hatari.py` | without a window, as a mouse that passes over one moves the pointer in the game; `turn`, `fight`, `saves`, `campaign1` and `monkey1` run to their end; `through` and `shop1` leave the game where the original does. `turn` also on a television |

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

<a name="differences"></a>
## Difference ledger

| | DOS | Here |
|---|---|---|
| Sound | music and effects | none, as with the game's own "No Sound" |
| Colours | 6 bits each for red, green, blue | the same |
| When a change shows | while it is being drawn | at a vertical blank; after a large one the next follows up to nine blanks later |
| Shapes | any height | the hand-written loops count to 65,535 lines, far more than any shape has |
| Keyboard | US places | as the country's TOS has them |
| Random numbers | the seed comes from the clock | the same, from the Falcon's |

<a name="speed"></a>
## Speed

In Hatari v2.6.1-devel, F030Arcade's patched cycle-exact build, 16 MHz 68030, VGA. This is an emulator, not a Falcon.

| After a click, until the game waits for the next | |
|---|---:|
| the list of scenarios; starting one | 1.3 s |
| the briefing | 0.4 s |
| the map | 1.1 s |
| choosing a unit | 1.8 to 2.0 s |

Choosing a unit is the slowest thing a player does all the time: the original draws the whole map anew with the hexes in
reach shaded, and most of that time is already in the loops written by hand. The figures were taken with
`hatari.py`'s test build; how long the original took on a PC of 1994 has not been measured.

<a name="unproven"></a>
## Unproven

- a real Falcon;
- sound: the drivers are Miles AIL's, loaded by the game ([audio.md](audio.md));
- less than 14 MB: the game takes 2.7 MB behind its data, the PC's memory here is 5 MB and the program 1.4 MB;
- 566 instructions that neither the ways nor the block test have run: 523 in the libraries, mostly for other extenders and
  video cards and for the end of the program; 43 in the game. Of these 17 are calls of the display driver, where the test of a block ends,
  and 22 are for shapes in which something passed over is followed by more of it or by the line's end, which none of the
  game's 3,582 shapes has;
- a whole campaign to its end, and the game between two people for more than some turns.
