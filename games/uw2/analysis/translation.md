# The whole game on the Falcon: UW2.EXE translated

Written 2026-12-27, the 3D view in 16-bit colours and on the DSP added 2026-12-28. DOS image `work/extracted/D3/UW2.EXE`, SHA-256
`b07d9fde7bfb8a44e0c75388ad1bbbcd99207841f056f711a78ea51af90ea120`. All addresses are file
offsets in it, unless a segment is given.

**What it is.** The program's 286/386 code is translated to MC68030 code by `translate/`, function
by function and instruction by instruction; DOS, BIOS, VGA, timer, keyboard, mouse, expanded memory
and sound card are replaced by a layer written for the Falcon; the loops that take the time are
written by hand. It is the original's logic, not a rewrite of it.

**It departs from METHOD.md §4.3a:** there is no semantic JavaScript reference and no function record
for the translated code. In their place the original program itself runs beside the translation, and every write
of the two is compared (the lockstep test below). So this route shows that the program behaves as in DOS, not
that anybody has understood each function.

**Status: the game runs from the logos to the end in Hatari.** Creating a character, walking,
fighting, talking, trading, magic, the map, saving and restoring, all levels, both kinds of sound, the ending
and leaving to the desktop work. It has not run on a real Falcon.

```text
python translate/falcon.py play         build it from the player's files and start it in Hatari
python translate/play.py 1 20000000     random play, translation beside the original
python translate/tour.py 1 12 13 14     levels 12 to 14: people, triggers, things
python translate/drvlock.py             the sound driver, call by call
python translate/views.py 1 faces 5 9   the view as the DSP draws it beside DOS's, levels 5 and 9
python translate/texels.py 1 4000       random faces through the DSP's program, each pixel beside the exact place
python translate/route.py lock 1 fair   from the bedroom down the stairs through the sewers and back, with the walking keys
python translate/afoot.py 1             the story's beginning as a player plays it, with keys and mouse alone
python translate/survey.py 1            how fast the view turns at 45 places all over the game
python translate/storm.py 1             a mouse in constant motion everywhere on the Falcon: no byte of it may be lost
python translate/compare.py scene talk  the same keys in DOS and in Hatari, every screen of the two
python translate/box86.py table         how fast the original is on emulated PCs of its time
```

Nothing that `translate/` makes may be committed or published: `uw2.s` and `UW2F030.DAT` are derived
from the player's `UW2.EXE`. With F030OPL2's synthesiser in it, the program is under GPL-3.0.

## Contents

[Translation](#how-the-code-is-translated) · [By hand](#what-is-written-by-hand) ·
[Hardware](#the-falcon-under-it) · [3D view](#the-3d-view-in-16-bits) · [Proof](#the-proof) · [Differences](#difference-ledger) ·
[Speed](#speed) · [Unproven](#unproven)

## How the code is translated

| File | |
|---|---|
| `image.py` | the program as it lies in memory: resident units, the 174 overlay units at fixed places, relocations, the Ad Lib driver `DM02.ADV` as one unit more |
| `patches.py` | 25 places where the code uses a return address or the stack pointer as data, rewritten in x86 first, and the driver's macros; the bytes there are checked |
| `flow.py` | follows the code from the entry, the overlay stubs and the relocations: about 147,500 instructions in 1,925 functions |
| `state.py` | two data flows over the whole program: what DS, ES, SS, BP and constants are before each instruction, and which registers, bases and flags are still read after it |
| `emit.py`, `peep.py` | the 68030 source, and a pass that does not compute an address twice |
| `known.py` | a last pass over the text: what a register still has is not loaded again, and a branch to a branch goes to its end |
| `asmunits.py`, `natives.py` | what the hand-written modules of the original need to be told, and which functions are replaced |

**Memory is reversed.** Linear address L of the PC is host address G − L. A word or long then has
the 68030's byte order at host address G − L − 1 or − 3, so no access swaps bytes. Pointers, structures, files and
overlapping copies stay as they are on the PC.

**Registers:** d0–d5 are AX BX CX DX SI DI; a4 is DGROUP, a2 DS, a3 ES, each at the segment's offset
0x7FFF, so that one `(d16,An)` reaches all of it; a5 is the frame, a6 the next free word of the original's
stack, a7 the 68030's own stack with the return addresses. d6 d7 a0 a1 are free everywhere. The
original's stack keeps its addresses: where DOS has a return address there is a hole.

**Segments** have a number (`g_ds`, `g_es`) and a base (a2, a3); each is only set when something still
reads it. **Flags** come from the 68030 where they agree, and are made only where they are read.
**Overlays** are not loaded: every unit has its place, a stub is a direct call.

**Code that changes itself:** the drawing module and the 3D engine write constants (21 instructions),
jump conditions (4), an addition or subtraction, one of two versions of a function and whole loops into
their code. The translation keeps those as data, or has a loop by hand. Listing every write that can
reach a code segment showed no others. **Expanded memory:** a
segment between 0xE000 and 0xEFFF gets its base from the page that is mapped there.

## What is written by hand

Every routine names its DOS address where it is defined; those files are the list.

| File | DOS | |
|---|---|---|
| `rt/spans.s` | `0xEE84`, `0xF09F`, `0xDCE5`, `0xFB36`, `0xFC75`, `0xFC26`, `0xE570` | textured polygons: lines and columns |
| `rt/pictures.s` | `0x22BDD`, `0x8A12` (and `0x8A44`, `0x8A76`, `0x8AA8`), `0x8AEB6`, `0x8AFB5`, `0x8160F`, `0x81A44`, `0x81D65`, `0x81B66`, `0x81E8E` | pictures into video memory, fades, the decoder of the cutscenes |
| `rt/draw.s` | `0x3E49`, `0x3ED8`, `0x4A71`, `0x4AFA`, `0x4BA4`, `0x954D`, `0x2510D`, `0x25134`; `0x8D33`, `0x8BC8`, `0x8AB7` | sprites and panels, for which UW2 writes code while it runs; rows of pictures, plane by plane in DOS |
| `rt/fast.s` | `0x92059`; `0x91B90`, `0x91DCC`, `0x925E7` | unpacking LZSS; packing it, which leaving a level and saving wait for |
| `rt/calls.s` | `0xD051`, `0xA143`, `0xE2BF` | what the engine does when a quotient does not fit; the functions called through far pointers most often |
| `rt/engine.s` | `0xA796`, `0xA89D`, `0xAEB8`, `0xB065`, `0xB109`, `0xB702`, `0xCE48`, `0x110FE`; `0xAAF3`, `0xD0EA` to `0xD106`, `0xD170`, `0xD178`, `0xD26F` to `0xD282`, `0xD2EE`, `0xD337`; `0x1129E` | the 3D engine's most frequent commands: corners, faces, where a texture is |
| `rt/scene.s` | `0x22D09`, `0x2338A`, `0x233FF`, `0x23A7A`, `0x23BEE`, `0x23E92`, `0x2C2F9`, `0x2C3AC`, `0x2C4C2`, `0x301DA`, `0x30CC5`, `0x30D08`, `0x3257E`, `0x32A64` | the compiled code that finds what is seen and makes the engine's list |
| `rt/moves.s` | `0x33BFA`, `0x2A8F0` with `0x2A83A`, `0x2A782`, `0x2A579`; the loops of `0x2B179`; `0x15DF5` | how things and creatures move, what they run into |
| `rt/late.s` | `0x1E76B`, `0x1F367` | the pointer over the view; the rest is ours: [below](#the-3d-view-in-16-bits) |
| `rt/view16.s`, `rt/things16.s`, `rt/engine.s` | `0x2FD68`, `0x3D32`, `0x3D48`, `0x3D79`, `0x3DB4`, `0x3DD8`, `0x3E49`, `0x4019`, `0x404C`, `0x4263`, `0x436E`, `0x49ED`, `0x8FA6`, `0x8FAC`, `0x9499`, `0x94DC`, `0xE345` with what it calls, `0x8B00F`, `0x8B052` | the same view in 16-bit pixels: [below](#the-3d-view-in-16-bits) |
| `rt/natives.s` | `0x14A2B`, `0x14A45` to `0x14A5C`, `0x14AF3` to `0x14B34` | the C library's long arithmetic |

Most are **short cuts**: called at the head of a loop, they do as much as they can and leave
registers and memory as the original has them when it is there again, or at the loop's end. What they
cannot do, the translated loop does. So each stays inside a proven function, and the lockstep test compares it like
translated code.

## The Falcon under it

| File | Replaces |
|---|---|
| `rt/falcon/host.s` | start and end, timer (`0x25691`, AIL's timer functions), INT 9 `0x2475E`, mouse INT 33h |
| `rt/falcon/vga.s` | the VGA in 320×200 with 256 colours, four planes, any start address, split and pan; palette with 6 bits a colour |
| `rt/falcon/vga16.s` | the same in 16-bit pixels, while the game is played |
| `rt/falcon/faces.asm` | nothing: the DSP's program for textured faces |
| `rt/falcon/synth.asm`, `rt/falcon/dec.s` | nothing: the busiest parts of F030OPL2's synthesiser and of its register decoder, written anew |
| `rt/falcon/dos.s` | INT 21h by way of GEMDOS, INT 67h, `intdosx`, `findfirst`, `sscanf`'s core |
| `rt/falcon/ail.s` | the sound library's driver functions `0x25BC0` to `0x25E9D` |
| `rt/falcon/loader.s` | memory, the program's place, the data |

**Picture.** The game writes a byte a pixel into `v_vram` and marks blocks of 32 pixels. Menus of the start, cutscenes and
fades of the palette are shown in eight planes: each vertical blank turns the marked and visible blocks into them.
A page the game shows appears when that is done. While the game is played the screen has 16-bit pixels
(`vga16.s`): the marked blocks go through the table of the 256 colours into four pages, or three where the memory is short, and the 3D view is drawn there directly.
The game writes panels anew that have not changed, so a block is compared with a copy of what was shown before anything is converted.

**Input.** The keyboard processor's keys become scan codes in the ring that `0x245D8` empties; the mouse counts
mickeys as INT 33h does. The game's own code turns them into moves and clicks. A byte must be fetched within 1.3 ms, before the next one comes, so whatever talks to the synthesiser, its next 16 ms as well as a single register write, runs at a level that lets
the keyboard in, and a flag keeps the timer's other work away from it meanwhile. Where a byte was lost all the same,
the handler waits for a pause and lets go of every key: what follows may belong to anything, and a mouse's way that is taken for a key would stay held down.

**Time.** Timer A gives the game's timer functions their calls at the rates they ask for.

**Sound.** `UW.CFG` decides, as in DOS. Music: the Ad Lib driver is translated like the game, and
the DSP plays its register writes with F030OPL2's synthesiser at 49,170 Hz. Two parts of that are written anew here, as they decide how much is left
for the picture: the channels in one pass instead of stage by stage (`synth.asm`; 21 recordings are the same to the last bit), and the 68030's
decoder, which visits only operators that something was written to (`dec.s`; 2.3 to 2.5 times as fast, and `opl.py check` finds the same events
in 40 random streams). Effects: the Sound Blaster
driver's two buffers, resampled to a quarter of that and mixed in by the DSP. If the file is missing the program takes both, where the DOS game would be silent.
The voices of the opening exist only as text in this edition.

**Memory.** The game gets 640 K, 97 pages of expanded memory (at least 65), 256 K for video memory and as
much for its planes, and 192 K for pictures. If 72 pages of expanded memory are left after that, the screen gets a fourth page of 126 K; with 4 MB it always did. A Falcon with 4 MB is enough: in Hatari
start, conversation, inventory, seven worlds and sound ran with 4 MB as with 14.

## The 3D view in 16 bits

The view keeps DOS's size, 208×128 pixels in full resolution, and by default the game's best detail, Very High. DOS draws it with a byte a
pixel into its own memory, upside down, and copies it. Here nothing is drawn as bytes and converted: each pixel is written once,
in its final colour, into a hidden one of four pages. The next view is begun while up to two before it still wait for the DSP's last pixels or for the vertical blank;
with three pages only one may (`p16_older`), as a page is free only when no such view is on it.

**Textured faces are the DSP's** (`rt/falcon/faces.asm`), which plays the music at the same time and needs about half of itself
for that. It gets a face with the corners the engine has, then cuts off what is outside of the view, projects, finds the
brightness of the corners, follows the edges, maps the texture with regard to depth, lights it and returns finished
pixels. The 68030 has already gone on with the next face, and takes the pixels when a packet is ready: between its own
work, and from the timer's interrupt.

- **Memory:** eight textures of 64×64 texels, or two of 32 columns in the place of one. Six lie three to a word, a byte each,
  and two more in bytes that the table of shades and the synthesiser's waves leave free. The texture that will most likely not be
  needed for the longest time makes room; the view before tells. A face the DSP has no room for is drawn by the 68030
  (`view16.s`) in the same way.
- **Which texture is where** goes by its address, and once in a view by a few of its texels, as the game loads others into the same pages. Those
  of paintings, tables and doors it unpacks to one place, each just before its face. They are told apart by their texels every time.
- **Depth:** DOS divides at the ends of short pieces of a line and goes evenly between them. The DSP does the same with pieces whose length follows from
  how far the texture would be off, so near and steep faces get short ones. Against an exact calculation it is nearer than DOS.
- **No test for each word:** the pixels come as an unbroken stream by the host port. The DSP answers a word within 6 to 10 of its clocks,
  but later when long instructions and the synthesiser's interrupt come together. So its program has no long chains of them where pixels are fetched, and the
  68030's loops take a little longer for a word than they could.
- **If one comes too late all the same**, the 68030 has read a word twice. The first words of an entry are what two neighbouring pixels
  hardly are, so it sees that, drops the rest of that packet and goes on at the next. Pixels are missing then, so the view is
  drawn once more, by the event the game itself sets when something moves (`x_1e272`). After eight such packets, each soon after the last, it changes to a loop with
  a test for each word (`.careful`), which cannot lose any: turning on level 17 is 6.6 instead of 8.6 views a second with it.
- **Black lines:** where a line is at its darkest from end to end and all of the texture is black there, the DSP sends one entry instead of the pixels.
- **The synthesiser** is F030OPL2's, with parts it does not need here taken out when it is built, and its channels as above (`dsp.py`).

**The 68030 draws the rest** into the same page, in the engine's order: objects and creatures with their see-through
colours, plain and shaded areas, the pointer, darkness and other tints of the whole view. **It does not wait for the faces before them** (`rt/late.s`):
what comes over a face goes into a list with that face's number, and whoever takes the face's last pixels draws it then. So the
ornament at the top, which the game draws last in every view, no longer keeps the program until the DSP is through, and the next view begins meanwhile. Objects stay unpacked in a pool of
the memory that is free; with 4 MB there may be none, and they are unpacked each time.

**Whoever wants the view as bytes gets it.** The game reads the picture back to put the pointer over it, to open a menu, to
fade. A flag for each block of 32 pixels says that it is on the page and not in the VGA's memory; the first look at the block
brings it back (`v_fetch`). When the game draws the scene once more in the old way, to find the thing under the pointer or
before a fade, the old way it is.

**Fades at a change of level** (`0x8B00F`, `0x8B052`): DOS darkens its picture twelve times, each time from the last. Here each of the twelve is drawn
from the unchanged picture through one table, and the game's own function (`0x35290`) puts the ornament over it, as it does in DOS. Twelve steps take about half a second.

## The proof

**The reference PC** (`translate/pc/cpu.c`, `hw.c`) runs the player's unchanged `UW2.EXE`:
processor, DOS, VGA, EMS, timer, keyboard, mouse. Time is counted in instructions, so a run repeats exactly.

**Lockstep** (`pc/lock.c`, `lock.py`). The original runs on it, the translation on a 68030 (Musashi)
in the same process. Both go from one event to the next: the entry of a function, an INT, IN or OUT.
At each the order must be the same, and so must every byte either has written, video memory included.
What the translation leaves to the machine (DOS, ports) only the reference does; its result is
copied over. Before that, the registers and segments that it reads must agree. Afterwards only what it
changed is copied, and what a C function may destroy is filled with rubbish.

| Test | Reaches |
|---|---|
| `play.py SEED N` | a new game with random keys, mouse moves, clicks, drags |
| `tour.py SEED PLACE…` | a level: up to 6 conversations, 8 places of play, 25 triggers, 25 things |
| … `items` | every kind of thing from 0x80 to 0x17F, used on the ground and from the pack |
| … `spells`, `death` | all 69 spells of the table `0x2700:0`, what enchanted things do, and dying on 6 levels |
| … `scenes` | all cutscenes: 0 to 10, 24 to 32 and the opening's (octal 403) |
| … `talks0` to `talks3` | the 102 conversations of `CNV.ARK`, each twice, with random answers, quest flags and trades |
| … `story` | the 219 events of `SCD.ARK`, each on its own level |
| … `later` | events that fail and are put off to a later hour; in the file as it was sold none can |
| … `ending` | the real ending: the talk that sets quest `0x8F`, the film, the page of deeds, the credits, the menu |
| … `pack` | 50 things of all kinds made, taken, worn, combined, opened, dropped, used, traded; sleep |
| … `map` | the map opened from the pack on ten levels: notes, eraser, pages, the gem of the worlds, then on to the next level |
| … `options` | save, restore, music, sound, detail, sleep |
| … `sound` | any of these, or `play.py`, with the Ad Lib and Sound Blaster drivers loaded and their interrupts running |
| `drvlock.py` | each call of the music driver: memory, results, every register of the card |
| `fuzz.py SEED LEVEL [SECONDS]` | single C functions that play has not reached or not wholly, called again and again from one state with noted and changed arguments and variables |
| `views.py SEED [LEVEL…]` | the 16-bit view as the 68030 draws it, where the DSP has no room, beside DOS's |
| `views.py SEED faces [LEVEL…]` | the same with the DSP's program, in the DSP of the neighbouring Hatari |
| `texels.py SEED N` | random faces through the DSP's program: which texel each pixel has, beside an exact calculation |
| `route.py lock SEED` | a connected way through levels 1 to 4 and back with the walking keys, by seven stairways; every write compared |
| `route.py falcon SEED fair` | the same with keys and mouse on the Falcon, in Hatari, at the speed the game has there |
| `afoot.py SEED` | the story's beginning on foot: things, people, keys, hidden switches, fights, sleep, saving and restoring by the screen, down to the first other world; every write compared |
| `afoot.py SEED falcon` | the same on the Falcon, in Hatari |
| `quest.py SEED` | the main quest in its order, from the first talk to the ending and the menu, in one session; every write compared |
| `quest.py SEED falcon` | the same story in Hatari, led by `live.py` while it runs; compared is nothing but the quest flags and clocks |
| `live.py film [small]` | in Hatari: every refresh of the screen while walking, fighting, looking and turning, with 14 MB or 4: views that stay for one refresh only, and pages taken while a view was on its way to them |
| `compare.py both LEVEL X Y [N [DETAIL]]` | in Hatari: each view drawn twice, as bytes by the translation and in 16 bits, and compared |
| `compare.py scene NAME` | the same keys and clicks in DOS and in Hatari, and every finished screen of the two; also whether the screen has 16 bits |

**Result, 2026-12-27, before the 16-bit view:** 202 runs with different seeds, 10,000 million events, agree: 193 to their end and nine up to a place where the
original itself stops or overruns its stack. 37 of them ran with the sound drivers. The translator changed in small ways between
them; the last two sets of 16, with sound, ran with it as it is now. No difference is open. Together
they executed 117,602 of the 147,127 translated instructions (80 %) and 1,640 of 1,923 functions.

**Result, 2026-12-28, with the 16-bit view and the DSP:** 81 more runs of the lockstep test, 7,226 million events, agree: 80 to
their end, one up to a "Divide error" of the original at `0x24BBA`. The last 24 of them, 4,505 million, ran with the program before `fuzz.py`'s finds were mended. No difference is open.

**Result, 2026-12-29:** talks, spells, panels, items, the pack, the map, options, death, the story's scenes, the ending, events put off, random play and the
connected way once more: 18 runs with new seeds, ten with sound, 2,009 million events. 16 agree to their end and two up to where the original itself fails: its own error D014
when it leaves a level after the test had let the wrong creatures talk, and conversation 44, whose stack runs over (ledger). Two more agree up to where the random player quit.
After `0x8A12` was written by hand (below) all of these ran again, with other seeds: 18 runs, 1,504 million events, no difference. That is the program as it is now.

- *The whole game in one session, 2026-12-28:* `tour.py SEED sound` with all 47 levels where one can stand and the ending, one after the other without a new start: talks, triggers, things,
  random play, 1,120 to 1,200 s by the PC's clock. Four such sessions, three with sound, agree to their end: 476, 531, 503 and 508 million events. Two more, 151 and 71 million, agree up to
  where the random player opened the options and quit. In a first try of the third, after 321 million events, a creature on level 52 took another way than in DOS: a local that DOS never sets
  (`0x177C9`, ledger). No other run had shown it.
- *The same on the Falcon, in Hatari:* all 49 levels with sound, ten saves and restores, nine sessions: 7,233 and 7,332 views with 14 MB, 7,381, 7,995, twice 8,383 and 8,356 with 4 MB and, with the program as it is now, 9,274 with 14 MB and 8,928 with 4 MB, in
  1,670 to 2,010 s. 16 bits throughout, talks aside, 3 to 8 torn packets each, whose views were drawn once more, and the picture of every level looked at. Another one stood in a talk from level 11 on, as nobody answered the goblin,
  and counts only that far.
- *Functions called one by one, by `fuzz.py`:* what play reaches is 119,611 of the 146,754 instructions that are translated and compared (82 %), and 1,653 of 1,920 functions. With
  some 25,000 direct calls from 18 states it is **130,856 (89 %) and 1,886**. Every write is compared here too. Each kind of difference was looked at: two were the translation's (both below, addresses
  that go round at 64 KB), and the rest came from arguments no caller passes. Those show by the original reading a byte that already was another one on the other side.
- *A connected way, by `route.py lock`:* from the bedroom through the castle, a talk, down to level 2, back up, through the cellar's door with its key, down to levels 3 and 4, and
  back to the bedroom; doors opened by hand, saved and restored twice. Once without and once with sound, 916 million events, no difference. Here
  the walker's health is refilled, and locks open as if they had every key.
- *A connected way without any help, by `route.py lock SEED fair`:* a new character walks all of the castle and the sewers that is open without a key, down and up by
  three stairways, talks to people, saves and restores twice and ends in the bedroom. Nothing in the game's memory is touched. Five walks, two of them with sound, went the whole way,
  with never less than 33 of 35 points of health; two more ended early, as the walker's script lost its way. All seven agree, 3,575 million events.
  On the Falcon, in Hatari, the whole way twice with sound: 3,180 s and 13,819 views with 14 MB, 3,418 s and 14,703 views with 4 MB, 4 torn packets each, 34 points of health at each change of level. ("Never less than 34" stood here, but nobody had looked in between: `live.py` left the walker's watch over it out, until 2026-12-29.) Once more with 4 MB after the keyboard was let in while the sound is sent: 2,300 s, 10,031 views, 4 torn; with the registers' writes mended too, seed 3 with 14 MB, 2,357 s, 9,875 views, 4 torn, and seed 4 with 4 MB, 2,135 s, 10,184 views, 8 torn, this one watched all the way and never below 35 points.
- *The story's beginning as a player plays it, by `afoot.py`:* out of bed, the gear in the closet next door and its hidden switch, on with the clothes, Lord British's meeting, Dupre's key out of the pack into the cellar's door, the
  sewers, the wall that must be looked at before it shows its button, the gate, past the floor that sinks, down the pit, through the water and to the great gem's open face: the first other world, act 2. All by keys and clicks at what the screen shows; the script reads the
  game's memory to know where it is, but writes nothing. Rats, worms and slugs are fought with the dagger, wounds slept off, and who is killed goes on from the saved game. Beside DOS five seeds, 2 and 4 with sound: 151, 290, 168, 268 and 265 million events, no difference. On the Falcon, in
  Hatari, with sound: 1,899 s and 7,052 views with 14 MB, 2,294 s and 8,557 views with 4 MB; with the program as it is now, seeds 1, 3, 4 and 5 (3 and 4 with 4 MB), 1,868 to 2,507 s, 6,824 to 10,680 views, 4 to 8 torn. None of those beside DOS was killed; on the Falcon seeds 3 and 5 were, once each,
  and went on from the saved game to the end. Before the script stopped at once with a death, two runs had ended there: its clicks at doors chose Create Character in the main menu.
- *The main quest from its beginning to its end, by `quest.py`:* one session from a new character to the ending, the page of deeds, the credits and the main menu, in the order the game wants it: Lord
  British's meeting, the way through the sewers, the Prison Tower, the eight gems, Zoranthus, Mystell and Altara, the Listener, what happens in the castle meanwhile, Patterson, the staff and the eight lines, Loth's horn, the air daemon,
  Mors Gotha's book, her attack and the ritual. Seven sessions, seeds 1 and 5 without sound and 1, 2, 4 and twice 3 with it, the last with the program as it is now, 199 to 222 million events and 470 to 504 s by the PC's clock each: no difference. Each step is checked in the game's own quest flags and in
  its clocks 1 (acts, 0 to 16), 2 (gems, 0 to 8) and 3 (the daemon, 0 to 6). What stands for a player's time and skill is set by hand: one is carried to where a step takes place, health is filled up, fights are one blow of the game's damage
  function (the Listener is struck with the dagger, but weakened before: `0x85574` lets nobody else's blow kill it, and it runs away then), and "Get", "use" and "cast" are called as the mouse would have them called. So it proves the story's code, not that a player finds or survives the way.
- *The same story on the Falcon, in Hatari, by `quest.py SEED falcon`:* five sessions with sound, all to the ending, the page of deeds, the credits and the main menu: seed 1 with 14 MB (3,060 s), seeds 2 and 3 with 4 MB (2,888 and 3,061 s), and with the program as it is now
  seed 4 with 14 MB in 1,966 s and seed 5 with 4 MB in 1,909 s; what is gone is some 10 s at each of about 110 changes of place (Fades, below). None, 2, 1 and 1 torn packets in the last four. The flags and clocks are the same after every step, and the picture after each chapter was looked at.
  Two tries stopped earlier through the script: at a few views a second it turned past its aim, and struck or clicked beside it.
- *Against DOS, by `views.py`:* more than 28,000 views on all 48 levels, 460,000 textured faces. The 68030 never lost its place in the DSP's stream, and in the last
  130,000 faces, where that was checked, the DSP never had an old texture. On most levels the worst view has less than 1 % of its pixels in another colour. The larger ones are the edges of texels, a pixel or two beside
  DOS's, on glaring walls close by or seen along: up to 8,750 of 26,624 on level 57. On levels 41, 42 and 65 DOS leaves out whole walls (ledger).
- *On the Falcon, by `compare.py both`:* 348 views at 29 places on 28 levels, with the same picture; with the program as it is now 120 more at 13 places, some at the lower details:
  at most 979 of 26,624 pixels in another colour, on level 33's walls. After the fourth page 50 more at six places: at most 1,390, on level 33's ceiling seen along.
- *Screens, by `compare.py scene`:* the first room, another world, a conversation, saving and restoring, the four details, the keys F1 to F10, a
  restored game: pointer, things in the hand, menus and text agree. A still view has the same 182 other pixels in each picture at Very High, 21, 3 and 0 at High, Medium and Low; on level 9 they are 429. What differs: the phase of animations and of the panel that turns over, the new
  character's random values, and single texels.
- *Random play:* nine runs of 60 rounds (420 to 521 s of Falcon time; four with 4 MB, five with 14 MB; six with sound; the last two with the program as it is now), with keys, clicks,
  walking, saving, restoring, dying and changes of level, ran to their end. The screen had 16 bits throughout, cutscenes and dreams aside.
  Four more (458 to 515 s) did so as well, with one packet torn in all of them.
- *Every refresh, by `live.py film`:* with 14 MB, with 4 MB and with three pages no view stayed for one refresh only, and no page was taken too early.
- *VGA monitor:* new game, turning, saving, restoring and level 9 are right, with 16 bits.
- *Sound while the DSP draws:* 13 s of walking and turning on level 17, recorded: no flat stretch longer than 31 samples of 44,100 a second and no
  jump above 1,934 of 32,767, so the synthesiser does not run dry; the same after the keyboard was let in while the sound and the registers are sent: 7 samples and 2,306.
- *A mouse in constant motion, by the real way, `storm.py`:* some 100 bytes a second through the emulated keyboard processor, with sound, during the opening, character creation, walking, clicks on the panels, saving and restoring, 22 talks, 21 changes of level,
  looking, using and fighting, and the function keys. The test version counts the bytes that came and those that the chip reports as lost: three times with 14 MB and three times with 4 MB, 7,217 s and 726,846 bytes, none lost, no key left held.
- *Real buttons:* the eight command buttons and walking and turning with the right button held, by the emulated keyboard processor instead of the script's short way behind it: the same moves. The game's clock runs at 256.0 ticks a second, and a turn takes as many of them as in DOS.

Not compared byte by byte, because it exists on the Falcon only: `rt/falcon/`. It was checked in Hatari with keys and mouse
from a script (`translate/hatari.py`): pictures of the menus, character creation, all four
detail levels, conversation, inventory, saving and restoring, seven worlds, quitting; the music's register
writes against the reference, and effects against the samples in the game's files (correlation 0.975
to 0.999). Random play, 60 to 90 rounds each with saving, restoring, dying and changing levels, ran to its end four
times (440 to 718 s of Falcon time, with 4 MB and 14 MB, with sound and without).

**Saved games go both ways.** One made on the reference PC, with the map in the pack, was restored on the Falcon, where the
map then opened and took a note. Three made on the Falcon were restored on the reference PC in lockstep, and both sides
agreed from there on.

**The ending** was also played on the Falcon, from a conversation to the main menu, with 4 MB and sound.

### What the tests found

| Fault | Found by |
|---|---|
| Texture places were ORed; a mask of a picture whose height is no power of two overlaps (0x0DA0) | lockstep, ice level |
| The last pixel of a line shifted fraction bits into such a mask (0x0AFE); DOS shifts the whole part alone, `0xDED0` | `items` |
| A quotient that does not fit is counted by the engine's handler (`0xD06F`); then the sprite is not drawn (`0xD432`). The replacement did not count | `tour.py 0 5` |
| `0x2D108` leaves a byte unset for things that lie still, and `0x2D5AC` decides by it whether a hit has an effect: DOS's own fault, now in the ledger | using everything on level 17 |
| Where effects were stopped to play another sound, `0x2035A` asks a flag that `0x1F955` forgets to clear: DOS's own fault, now in the ledger | the runs with `sound` |
| `0x4019` draws plain areas also when the thing under the pointer is looked for; the short cut did not | `play.py` after the engine's commands were done by hand |
| `[0x2688]` turns the light of a face off (`0xF111`, `0xE6C6`): forgotten in the 16-bit view | `views.py`, level with bright walls |
| Texture pieces were too long on steep faces: waves in walls seen along | comparing with an exact calculation, not with DOS, which has waves of its own |
| A place in the sprites' pool was taken from the wrong row, and its hidden address changed | only on the Falcon: `views.py` had no pool, so what it tested was not what ran. It has one now |
| A table showed a cabinet: two small textures share a slot, and one was read again after the game had put something else there | `compare.py both` at one place, in 4 of 10 runs |
| The view's upper line stayed black: 1/z is cut off, so a line number of 127 became 126.9999 | `compare.py scene`. The same 190 pixels were in every picture, and I had taken them for the frame |
| Coloured noise around the pointer over a still view: `lea` of a variable that holds an address | `compare.py scene`; the code runs on the Falcon only |
| After a restored game the view was drawn in the old way, at 2 views a second instead of 4.5: the game changes to its other video page then, and the 16-bit screen knew only one | `compare.py scene options`: at the start 182 pixels differed as always, after restoring none did. Nothing was wrong to see |
| **A grey patch of 32 by 32 pixels on a wall.** Where a line had 33, 65 or 129 pixels and a block of it ended with the last one, its end was 128 / 128 of the way, and 1 is -1 on the DSP | the picture of the worst view of `views.py`. Mostly it is a single line, and the mean over 5 x 5 pixels had passed those for texels. `texels.py` looks at each pixel: 2,611 of 1.9 million were wrong, now 27 |
| **A painting showed another one's picture:** two are unpacked to the same place within one view | the same, level 17. The check of what the DSP has against the game's memory at each face finds none in 100,000 faces since |
| Now and then the picture stood for 0.7 s: before a texture is replaced, the 68030 waited until the number of faces done was *equal* to the last that needed it, and a packet can end two | the cycle profile of a turn, once in 20 views |
| **Black bars in walls that stayed as long as the view stood still.** The 68030 had read a word before the DSP had supplied it, in 8 to 10 % of all faces: 657 of 8,162 in a walk on level 17 | a newer emulator, and a picture of a still view looked at. The same program loses nothing in Hatari a305097b and 544 of 5,310 faces since commit a2513572, whose bus runs in whole clocks as measured on real Falcons. The mean over 5 x 5 pixels had taken thin ones for texels, the count of other pixels had varied from picture to picture, and nobody counted the torn packets. Every run in Hatari does now |
| Ceilings and floors turned blue at the details Medium and High: a plain area that waits for the faces before it had lost its colour | `compare.py scene options`, looked at. All speed work had been checked at Very High only |
| The pointer darkened with the view in a fade, as it lies on the page; DOS draws the scene anew before | the steps of the fade beside DOS's |
| A creature took another way: the search for one adds to a cost that DOS has not set (`0x165CF` from `0x177C9` and `0x170BB`) | the third session through the whole game, after 321 million events |
| After a talk the screen was black for 3.4 s instead of 0.3: a picture of the whole screen came out of the EMS byte by byte through `rt_v_movsb_paged` and `rt_v_put` (`0x8A12`, one loop for each plane). By hand it is 1.6 s, and from the start to a new character's first view 18 s less | one black picture among 55 of a session on the Falcon, asked after until it was explained. Lockstep does not see it: it compares what is written, not how long that takes |
| At the map's first row and column the neighbour's cell lies before the segment's begin. DOS's address goes round at 64 KB, that of the loops by hand did not (`0x2A8F0`, `0x2B179`). No creature can stand there | `fuzz.py` |
| **Fragments of views, for a refresh or two while turning.** A plain wall close by is drawn sooner than the DSP sends its pixels, so two views were on their way; the page of the older one counted as free and was drawn over, 3 to 44 times in some 140 views on seven levels | one picture among those of the story's chapters. Hatari's fast mode shows every sixth refresh only, and random play had looked at finished views. With `--frameskips 0` and a counter for such pages it was plain; since the fourth page there are none |
| Each change of level took 9 s to darken and lighten the view instead of one: the short cut for fades refused whenever `[0x2C4D]` was set, which it always is while one plays | a black line in one compared picture. The line is DOS's own (ledger), but why was it there for seconds? A profile of these seconds then showed the old way at work |
| **Keys that nobody pressed, and that stayed held down,** once a mouse moved while the sound played: walking and turning then stopped for good. The synthesiser's next 16 ms were sent with all interrupts shut out, at times for longer than the 1.3 ms that a byte of the keyboard waits; one of the mouse's three got lost, and its way was taken for a key. Seven in 170 s of walking under a mouse in constant motion; now none in 230 s, nor with the old sender in 250 s, where the handler's new care alone had to do. Counted in every situation of the game, a byte was still lost now and then, some seven in 280,000, always within a register write of the music (`opl_host_write`), which had the same fault; no key was left held by them. Since that is mended too: none in 727,000 | a run on foot that stood still in a closet, with a key down that no script had pressed: most likely somebody's mouse had crossed its window. Every script until then had put its keys and moves behind the interrupt handler, and no test had a mouse |
| `g_ds` was not stored at `0x22BC8`, as nobody told the translator that a short cut reads it: panels in wrong pixels | **a picture on the Falcon.** Lockstep had refreshed the value after each interrupt and so hid it for days |

## Difference ledger

| Where | DOS | Here |
|---|---|---|
| `0x18A15`, `0x27336`, `0x1C772`, `0x835F0`, `0x2CCD3`, `0x1F955`, `0x177C9`, `0x170BB` | read locals they have not set: what earlier calls left on the stack | the value seen most often in DOS (`emit.py`, `UNSET`) |
| `0x17A60` | for steps behind the end of a creature's path, which are never used, reads up to 0x342 bytes in front of a table. That can be `DGROUP:0`, the end of the last overlay's stub, which changes when DOS loads that overlay | the same place, other bytes |
| `0x96B33` | Esc at a typed question copies the answer from a null pointer, so it reads `DGROUP:0` in the same way | the same place, other bytes |
| `0x13CA3`, `0x81193`, `0x2735D` … | read unset bytes whose value changes nothing | not set either |
| Division by nothing outside the engine | "Divide error", the program ends. Seen at `0x87A51`: a trap on level 69 divides by a number that some tiles keep as 0, when it is fired out of turn; and at `0x24BBA`, with a thing the `pack` test had made | goes on with the dividend |
| `0x243BC` | the engine's error prints a number and ends | the same text by way of GEMDOS |
| exit `0x1184C` | flushes the C library's streams | the game has none open there |
| `UW.CFG` missing | no sound | music and effects |
| Volume and place of an effect | `DD01.ADV` ignores both, `DD02.ADV` sets the Sound Blaster Pro's mixer | both count, as with `DD02.ADV`, but both sides get their mean |
| Processor test `0x24300`, joystick `0x2452D` | looks | 386, none |
| Overlays | loaded into a buffer, which takes time | none |
| 3D view, colours | 6 bits each of red, green, blue | 5, 6, 5: 16-bit pixels |
| 3D view, textured faces | the place in the texture is exact at the ends of short pieces, with 8 bits of a fraction | nearer to the exact place, so single texels at their edges differ: in the first room 182 of 26,624 pixels have clearly another colour |
| `0xD470`, `0xD526` and the two like them: a face's edge is cut at the view's border and the new corner's depth is exactly 0 | the whole face is missing for this view (`0xDAA5`): up to three quarters of the picture stay black | drawn. 7 of 15,154 faces, in 4 of 1,422 views on five levels |
| Fades of the view | wait for the retrace in each step, picture from picture | twelve pictures as fast as they come, about 0.5 s |
| Lightening the view | its top line and the last 46 pixels of the one below stay black until the next view: `0x8B052` copies 0x6800 bytes, 128 times 208, but the lines lie 210 apart | there from the first step |
| Pointer | copied from the screen and back while a view is shown | the same, the copy is made from the page |
| Speed | as fast as the PC | as fast as the Falcon; the timer's rates are DOS's |

In both, a trap on level 57 begins a conversation anew when it ends (`0x87D09` calls `0x7BE50` inside itself). Answered at random it
nested 87 deep, until the stack had grown into the program's data; the lockstep test stops there. Many conversations call themselves for each question, and their stack has 2,048 words (`0x74EDF`). After some
forty questions in one talk it runs over the texts behind it; in conversation 44 the list of answers then went on into a text, 13 were put into a table for ten (`0x4902`), over their own number (`0x4916`), and
the 22nd "answer" lay in the overlay manager's tables, the first place where the two differed. The tests stop before that. Passing out (`0x9BC2A` with -2) waits at `0x331F6` until the player lies still, which never
happens while something worn keeps them flying. When the game shifts the attitude of the creatures around, the loop at `0x7EC86` takes
every moving object for a creature: a missile in flight gets the attitude's bits into its position (`0x7ED21`)
and lands 64 tiles away, outside the level's grid. Lists read there can be endless (`0xA3F63` to `0xA40D2`). It
happened once, on level 52, in 10,000 million events.

## Speed

Views a second in full resolution, 208×128, with music and effects. `compare.py speed`, Hatari 2.6.1-devel, commit bb1c5b80 of our
fork, cycle-exact 68030 at 16 MHz, DSP at 32 MHz, TOS 4.02, 14 MB, RGB; walking and then turning for equal times,
measured by the clock after the view has become bright. 2026-12-28; Very High is the mean of two runs, which differ by up to 7 %:

| Place | Very High: walking | turning | High | | Medium | | Low | |
|---|---|---|---|---|---|---|---|---|
| the first room | - | 5.6 | - | 5.4 | - | 5.2 | - | 5.4 |
| level 1 (46,32), a corridor | 11.0 | 11.9 | 11.1 | 12.6 | 11.9 | 12.4 | 10.7 | 12.2 |
| level 17 (44,33) | 8.6 | 8.4 | 8.8 | 8.6 | 8.8 | 7.8 | 8.0 | 7.4 |
| level 57 (31,15) | 7.1 | 6.2 | 6.0 | 6.0 | 6.0 | 5.8 | 6.0 | 5.0 |
| level 5 (29,26), a wide cave | 8.2 | 2.9 | 8.4 | 3.0 | 7.6 | 2.8 | 7.6 | 2.4 |

With the program as it is now (four pages, quick fades; two sets, 2026-12-29) Very High gives - / 5.4, 11.1 / 11.2, 8.5 / 8.2, 7.0 / 6.2 and 8.8 / 3.0, and 6.4 / 7.4 on level 9 (31,32): the same within the scatter. With the keyboard let in while the music's registers are written, two sets on 2026-12-30: - / 5.4, 11.0 / 11.4, 8.6 / 8.1, 7.0 / 6.1, 8.4 / 2.7, 6.4 / 7.2: it costs nothing.
The scatter is the game's: its random numbers begin with the clock, so each run has another character, who walks farther or less far. At level 5 (29,26) three of 20 do not reach the cave and turn at 7.1. Runs of the same second are equal.
With `CLOCK=n` among the defines of `falcon.make` a test's clock stands still, and every run is the same.

**All over the game** (`survey.py`, 2026-12-30, the same Hatari): 132 places chosen at random on all 48 levels that have ground, turning at Very High with music and effects, 87 of them with 14 MB and 45 with 4: the median is 7.2 views a second.
6 % of the places are under 4, 24 % under 6, 61 % under 8, 86 % under 10; the slowest makes 3.2, the fastest 11.5. Led by a script, four places of the table above gave the table's figures within some 5 %. ("About 6 to 12 in most
places, about 3 in a wide cave" stood here, from six places. It is true of three quarters of the game; the slow quarter is not one cave, but wide rooms on many levels: 5, 7, 13, 15, 17, 44, 51, 58, 71, 72.)
Two things looked like slow places and are none: a tile that takes one elsewhere, as the view is darkened and lightened then, and a creature's blow, for which the game draws two more views in the same pass of its loop.

The other details gain nothing and may lose: the plain areas they put in the
place of textures are drawn by the 68030, while the DSP's textures cost it hardly anything. With polygons by the
68030 in bytes, level 1 (40,47) had made 1.8 turning.

**Against PCs of the time.** The original at Very High on the same walk for the same time, with a Sound Blaster Pro and an ET4000AX, in 86Box
(`box86.py table`; walking / turning, 2026-12-28, a second set within 8 % of the first):

| Place | **Falcon** | 386DX/16 | 386DX/33 | 386DX/40 | 486DX/33 | 486DX2/66 |
|---|---|---|---|---|---|---|
| the first room | **- / 5.6** | - / 2.9 | - / 6.7 | - / 8.0 | - / 10.9 | - / 19.8 |
| level 1 (46,32) | **11.0 / 11.9** | 4.6 / 4.7 | 8.9 / 9.8 | 10.8 / 11.4 | 15.1 / 16.1 | 26.3 / 27.6 |
| level 17 (44,33) | **8.6 / 8.4** | 4.3 / 4.2 | 8.5 / 7.5 | 9.7 / 9.3 | 13.6 / 12.3 | 24.0 / 22.3 |
| level 57 (31,15) | **7.1 / 6.2** | 3.9 / 3.8 | 7.7 / 7.4 | 9.3 / 8.8 | 12.4 / 12.3 | 22.9 / 22.2 |
| level 5 (29,26) | **8.2 / 2.9** | 4.6 / 2.4 | 8.5 / 4.1 | 10.1 / 5.5 | 13.6 / 6.7 | 23.6 / 12.9 |

On average (geometric mean of the nine) the Falcon does 97 % of a 386DX/33, 80 % of a 386DX/40 and 59 % of a 486DX/33: better in corridors, worse where many faces are seen. Both sides are emulated.
86Box counts cycles from tables and is good for a comparison, not to the cycle; no real PC and no real Falcon was measured.

**The emulator's version changes nothing here.** The same program on Hatari a305097b, from before the bus ran in whole clocks, gives the same figures within
the scatter of single runs: 5.8, 10.7 / 11.9, 8.6 / 8.4, 7.2 / 6.8, 8.5 / 3.0. It does change what the DSP's stream needs: see "Black bars" above.

**Ten a second everywhere is out of reach this way.** Where few faces are seen it is reached. Elsewhere the time is spread over some hundred
functions that decide what is seen, build the engine's list and move the creatures. Turning in the cave, a view with some 90 faces takes 5.7 million cycles: 12 % go into taking
the pixels from the DSP, hardly any of it waiting, 4.2 % into handing it the faces, and no other function has more than 3.9 %. The ten largest at half their time would
make 3.2 views of 2.9. A bound for all of it: if the translated code, 39 % of the time in the cave and 35 % on level 57, cost nothing at all, turning would make 4.8 views a second instead of 2.9, and 9.5 instead of 6.2.

**What is left to gain without touching the picture is little** (cycle profiles of five seconds of turning with music and effects, 2026-12-29, the same Hatari; shares of the 68030's time):

| | first room | level 57 (31,15) | level 17 (44,33) | level 5 (29,26), at first | the cave behind it |
|---|---|---|---|---|---|
| views a second in these five seconds | 5.6 | 7.2 | 10.0 | 9.8 | 2.6 to 2.9 |
| taking the pixels from the DSP | 20.8 % | 19.8 % | 36.0 % | 23.2 % | 11.9 % |
| the empty view | 4.5 % | 6.0 % | 8.2 % | 8.0 % | 2.3 % |
| textures for the DSP | 6.2 % | 0.1 % | 0.1 % | - | - |
| sound: driver, timer, register writes | 5.8 % | 8.8 % | 5.4 % | 6.9 % | 13.4 % |
| what only the test build does | 1.0 % | 1.4 % | 1.0 % | 1.1 % | 2.0 % |

- *The pixels* take 14.9 cycles each, four of them the pause without which words get lost, and a view has hardly more of them than it has places (27,200 for 26,624).
- *The empty view* goes as fast as the memory. To leave out what faces will cover, somebody would have to know that before. Walls come in columns, floors in lines, and the 68030 draws
  creatures between them; to keep count of every pixel looks dearer for the DSP than what it saves. Not tried.
- *The caches* are both on, as TOS 4.02 leaves them. Without write allocate (bit 13 of `CACR`) turning is no faster: 7.6 against 7.7 on level 17 (44,33), 7.2 against 7.2 on level 9 (31,32), the same walk each time.
- *The sound driver* is spread over many instructions. Its four busiest functions by hand would give about 2 % by their counts, less than two runs differ by. Not done.
- *The translated code* is 39 % of the time in the cave and 35 % on level 57. By kind of instruction, in the cave: what the PC's instructions do in memory 14.1 % and in registers 9.1 %, branches, calls and frames 7.2 %, places in the
  reversed memory 4.2 %, segments 3.2 %, flags kept over other instructions 0.4 %. The last three are what the translation adds. Without any of them, which cannot be, the cave would make 3.1 views of 2.9.
- *Waiting for the DSP* was 5 to 8 % on level 17, up to 180 ms at a time. In eight such waits the DSP sent two to three whole views each, 17 to 20 a second, made of the 14 faces at most that its list holds:
  the 68030 has little to do where a few near walls fill the view, and is ahead there. On level 57 it waited for 0.2 % of the time. To wait for one free place in the list instead of all moved the waiting to
  the next place and gained nothing (79 views in 8 s, 82 before), so it is not in.

A change of level takes 8 to 10 s: about half a second each to darken and to lighten the view, the rest for packing and loading (30 s before `0x91B90` was written by hand). To another place on
the same level it is 3 s. Saving takes 8 s, restoring 4 s.

**Playing pixels into memory by the sound's DMA would not help.** What they cost the 68030, in cycles for a 16-bit pixel (Hatari, measured before its bus ran in whole clocks):

| | DMA off | playing | playing and recording |
|---|---|---|---|
| host port to the page | 16.6 | 16.9 | 17.7 |
| memory to the page, `move.l` | 14.6 | 18.7 | 21.0 |
| memory to the page, `movem.l` | 10.6 | 13.3 | 14.7 |
| filling | 5.7 | 6.3 | 7.1 |

A buffer that the DMA has filled must still be copied to where the lines belong, and that costs what the host port costs.

## Unproven

- The story as a person plays it, behind its beginning. Down to the first other world a script plays it on foot, with fights of the game's own strength (`afoot.py`). From there on `quest.py` goes through all of its steps in one go, but is carried from place to place and wins with one blow. The side quests were
  run only in parts: all conversations, events, things and levels. Nobody has played it by hand for long.
- A real Falcon: contrast of the picture, speed, the DSP host port's timing, the CODEC, disk access.
- The hardware layer has no counterpart that it could be compared with byte by byte.
- The DSP's stream without a test for each word is timed for Hatari's host port. A real one can be late more
  often. The 68030 then notices, draws the view again and at last tests each word; this was tried in Hatari with loops that are too fast on
  purpose: eight torn packets, then none in 15,000 faces.
- 14,622 of the translated instructions (10 %) have never run beside the original, 1,108 of them in 30 functions that never ran at all. Some cannot matter: joystick
  support (`0x1DDA6` to `0x1E240`), as here there is no joystick, a writer of `uwpic000.gif` (`0x8A2F0`) that
  nothing calls, and ten functions without a caller. The rest are rare branches, spread over all units; a fault there would show only when a player gets there.
- What `fuzz.py` alone has reached ran for a few thousand events at most, and from invented arguments. That is less than play proves.
- The other music drivers are not translated: `UW.CFG` with any number but 0 gives Ad Lib and Sound Blaster.
