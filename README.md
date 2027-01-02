# F030DOS

DOS games ported to the Atari Falcon030. Each port starts from the shipped DOS
executable: its functions are recovered, their behaviour is measured on the
original running in an emulator (the DOS oracle) and checked in a headless
JavaScript replay. The native 68030 and DSP56001 implementations run the same
fixtures on their declared targets. A browser build uses that reference when
the port declares browser support. The original's data is read from the player's own
copy at run time; none of it is part of this repository. Only Descent starts
from released source code instead of the executable, and so far it is a
feasibility study.

This project is developed with AI coding agents (Claude Code): much of the
analysis, tools, runtimes and documentation was written by them under the
author's direction. Correctness is checked against the DOS original rather
than taken on trust. The [shared development method](method/METHOD.md)
describes the evidence and validation required for each port.

**Status: preview.** None of the games is complete. Licence: the Comanche
port (`games/comanche`) is GPL-3.0-or-later ([its COPYING](games/comanche/COPYING)),
which lets its 68060 build carry F030OPL2's GPL music synthesiser; the licence
covers the port, not the original game. No licence has been chosen for the
rest yet: it is published for reading, all rights reserved. What
`games/descent/logic` derives from Parallax's released source may be used for
non-commercial purposes only ([details](games/descent/README.md#source-and-licence)). How the
repository was screened is in [docs/PUBLICATION.md](docs/PUBLICATION.md).

| game | directory | state |
|---|---|---|
| Comanche: Maximum Overkill (1992) | [games/comanche](games/comanche/README.md) | CPU attract, menus, briefing, live flight, combat and debrief; all 20 mission starts equal the original's; the DSP draws the high-detail terrain on a stock 68030; music through F030OPL2 in a 68060 build; not certified, never run on a real Falcon |
| F29 Retaliator (1990) | [games/f29](games/f29/README.md) | DSP/blitter scene renderer, flight-state core, custom menu and HUD; original presentation and missions not reproduced |
| Pool of Radiance (1988) | [games/por](games/por/README.md) | title image matches the host expansion at 4 MB and 14 MB; layout, text, dungeon view and scripts open |
| Wing Commander (1990) | [games/wc1](games/wc1/README.md) | title, opening, mission loading, cockpit, fighters, cannon combat and damage; campaign, navigation and missiles unfinished, depth merge unproven |
| Ultima Underworld II (1993) | [games/uw2](games/uw2/README.md) | whole game on the Falcon in Hatari with music and effects, translated from the DOS program and compared with it in lockstep, its 3D view textured by the DSP; opening also ported by hand; no run on a real Falcon yet |
| Panzer General (1994) | [games/pg](games/pg/README.md) | the whole game on the Falcon in Hatari, translated from the player's executable and compared with the running original in everything it writes: menus, scenarios, campaign, the computer's turns, purchases, saving, in 640x480, with music and effects; needs 14 MB; never run on a real Falcon; a second route recovers and ports it function by function |
| Ultima Underworld (1992) | [games/uw](games/uw/README.md) | byte-exact executable rebuild, asset recovery, DOS gameplay route; no port slice yet |
| TIE Fighter CD (1995) | [games/tie](games/tie/README.md) | the whole game on the Falcon in Hatari, translated from the player's executable and checked beside the original instruction for instruction: registration, all rooms, films, briefing, flight in 640x480 or 320x200 with the DSP in 256 colours, debriefing, saving; with music and effects; a busy scene has about 3 or 4 pictures a second, 4 or 6 without sound; every compared picture as in DOS; without joystick; needs 14 MB; never run on a real Falcon |
| Falcon 3.0 (1995) | [games/falcon3](games/falcon3/README.md) | DOS overlay loader, dispatch, reload and eviction recovered; no runtime |
| Links 386 CD (1995) | [games/links386](games/links386/README.md) | P3/EXP recovery and startup loader; DOS execution blocked by an emulator defect |
| Lands of Lore (1994) | [games/lol](games/lol/README.md) | startup/resource analysis, EMC2 script framing, palette blend; no port slice yet |
| Magic Carpet (1994) | [games/magiccarpet](games/magiccarpet/README.md) | LE/fixup recovery, screen/font/sprite formats; the player's [flight](games/magiccarpet/analysis/functions/flight.md) ported and equal to recordings of the original, over the [landscape](games/magiccarpet/FEASIBILITY.md) of four levels with its [trees, people and creatures](games/magiccarpet/analysis/functions/sprites.md), standing still, at 11 to 14 pictures a second in Hatari, 8 to 9 over a dense wood; without spells and sound; not playable |
| IndyCar Racing (1994) | [games/icr](games/icr/README.md) | install/track layout, DOS practice driving, textured-span hot loop identified; no runtime |
| Frontier: First Encounters (1995) | [games/frontier](games/frontier/PORTING.md) | first cockpit and view changes verified in the DOS oracle; JavaScript and Falcon replay open |
| Descent (1995) | [games/descent](games/descent/README.md) | feasibility study: level 1 drawn by DSP and 68030 at 256x200, the original's released game logic compiled and timed; together 4.85 pictures a second in Hatari with moving light, without objects, cockpit and sound; about 7.8 calculated for a prototype in which the DSP draws, with which level 1 can be flown through; not playable. A small [flight demo](games/descent/flight/README.md) through part of level 1, drawn by 68030 code that the DSP writes |

The states follow F030Method's review of 2026-10-10 and each port's own
README; they are measured in the patched Hatari of F030Arcade, not on a real
Falcon. None of the games is complete.

## Download

[Release 0.2-preview](https://github.com/AnimaInCorpore/F030DOS/releases/tag/v0.2-preview):
`F030DOS-0.2-preview.zip` with the Falcon programs of Comanche, F29
Retaliator, Pool of Radiance and Wing Commander and a `README.TXT` (what each
game needs from your copy, each game's state, the licences, SHA-256 sums).
Comanche comes twice: `COMANCHE.TOS` for a 14 MB Falcon030 (sound effects),
and `COMAN060.TOS` with `OPLDATA.BIN` for a CT60/CT63 68060 with TT-RAM,
with the music; `COMANCHE.TXT` is its installation guide and key list, and
`COPYING.TXT` its licence (GPL-3.0-or-later).

**You need the original games.** No game data is included, and none of the
programs works without its game's files: Comanche uses the DOS game's
directory as installed from its three disks (on a PC or in DOSBox),
unchanged; F29, Pool of Radiance and Wing Commander need their original
files converted or unpacked on a computer with this repository first (see
each game's README). `README.TXT` says which files go where. Requirements: a Falcon030 with 14 MB of RAM and an RGB or VGA monitor.
Comanche, Pool of Radiance and Wing Commander were checked against their
games' files and contain none of them; F29's program could not be checked
(its game files were not at hand), and `README.TXT` says so. Nothing in it
has run on a real Falcon yet. The earlier
[0.1-preview](https://github.com/AnimaInCorpore/F030DOS/releases/tag/v0.1-preview)
is still listed.

## Where development happens

Develop the ports in `games/` and the shared method in `method/`. The
publication inventory records the commits imported from the former standalone
repositories. Register new files in either directory with
`python3 tools/publication.py register <path> ...` and run
`make check` before committing. Keep these files local:

- game media, disk images and DOS installation media;
- extracted, unpacked or converted game data, string dumps and recorded
  traces or captures of the original;
- disassembly and decompiler output of the game program, data tables copied
  from it, Ghidra projects and reassembly output;
- vendored third-party trees and binaries (toolchains, ROMs, DOS extenders,
  manuals).

[docs/publication-inventory.json](docs/publication-inventory.json) records the
decision and the reason for every path of every imported commit.

## Layout

    games/<game>/        port source, tools and documentation
    method/              shared policy, technique ledger, DOS-oracle harness and validation
    tools/publication.py register and verify publishable source
    tools/release.py     packs a release
    docs/                publication status and inventory; go-explore.md, the testing method
    Makefile             build / run / release

## Requirements

- macOS or Linux with `make`, `bash` and Python 3. Comanche's build also needs
  the `capstone` module (`python3 -m pip install capstone`); pass `PYTHON=` if
  it is installed for another Python.
- A checkout of [F030Arcade](https://github.com/AnimaInCorpore/F030Arcade)
  next to this one (`../F030Arcade`, or pass `ARCADE=`): its `third_party/`
  provides vasm, vlink, the DSP56000 assembler, the TOS images and the
  patched Hatari that every run, screenshot and measurement uses.
- Your own copy of each game, placed as the port's README describes (usually
  `games/<game>/assets/`, which is ignored).

## Build and run

```sh
make list                 # the ports, their programs and what they need
make f29                  # games/f29/release/f29.tos and 3d.lod
make run-f29              # run it in the patched Hatari
make comanche             # needs games/comanche/assets/extracted/comanche_hdd and re/unpacked (see its README)
make comanche060          # the 68060 image with the music; links ../F030OPL2 (OPL2= to override)
make por                  # por.tos; make -C games/por data falcon-data converts your copy into PORCACHE
make wc1                  # wc1.tos; make -C games/wc1 data unpacks your disks into WC1DATA
make descent              # Descent's benchmark and game logic; needs its disc image and released source (see its README)
make run-descent          # a played flight through level 1 in a Hatari window
make run-descent-flight   # fly through level 1 yourself; needs its disc image and ../F030TREX
```

## Release

```sh
make release VERSION=0.2-preview  # release/F030DOS-0.2-preview/ and its .zip
```

Put each game's files where its README says first (`games/<game>/assets/`,
or the extracted folders the port names), so the check below can run; a game
whose files are absent is packed with "not checked" in `README.TXT`.

`tools/release.py` builds the ports that have a Falcon program, checks each is
a TOS executable, compares it with the game files present locally (any
32-byte block of the game inside a program stops the release; blocks with
fewer than 8 distinct byte values and counting sequences are ignored) and writes a
`README.TXT` with what each player has to supply, each game's state and the
SHA-256 of every file. No game data is packed. Comanche goes in twice:
`COMANCHE.TOS` (68030) and `COMAN060.TOS` with `OPLDATA.BIN` (68060, music
through F030OPL2, which must be a clean checkout next to this one). Both are
GPL-3.0-or-later, so the archive also carries `COPYING.TXT` and `README.TXT`
names the F030DOS and F030OPL2 commits they were built from. A port's player
guide goes in as plain text: Comanche's `docs/PLAYING.md` as `COMANCHE.TXT`.

Then tag `v<version>` and attach the zip to a GitHub release (`gh release
create v<version> release/F030DOS-<version>.zip`) with short notes: what is
new, what is fixed, and how it was measured. Update the Download section
above in the same commit as the tag.

## Checking changes for publication

```sh
make status                                     # import provenance and development location
python3 tools/publication.py register <path>      # screen new port or method source
python3 tools/publication.py stage                # index candidates and repository-owned paths
make check                                       # mechanical publication checks
```
