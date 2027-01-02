# F030PanzerGeneral — Panzer General for the Atari Falcon030

SSI's *Panzer General* (1994) on the Falcon, from the supplied six-disk DOS
archive: the whole game, translated from the player's own `PANZER.EXE`, and a
second route that recovers and ports it function by function.

The ZIP and its floppy images in `assets/` are immutable local reference
material. The installed game tree belongs under `game/` and is derived from
those images; generated listings, DOS images and probes belong under `work/`.

## Current status — 2027-01-02

**The game is playable on the Falcon in Hatari**, from the credits to the
desktop: all menus, the scenarios, the map with movement, fights, purchases and
refitting, the computer's turns, the campaign, saving and loading, in 640×480
with 256 colours on a VGA monitor or a television, with music and sound effects.
**It needs 14 MB and has never run on a real Falcon.** It is slow: choosing a unit takes
1.2 s, moving it 2.4 s and the computer's first turn in Poland 5.8 s, on average one and a half times as long as the original on a 386DX/16
and twice as long as on a 386DX/33 ([figures](analysis/translation.md#speed); both sides emulated, Hatari and 86Box).

```text
python translate/falcon.py play
```

builds it from the installed game in `game/` and starts it in Hatari. The result is
`build/falcon/game/C/PG`: the player's game folder with `EXE/PGF030.PRG`,
`EXE/PGF030.DAT` and `EXE/OPLDATA.BIN` added; copied to a Falcon's hard disk, `PGF030.PRG` starts it.
**Undo is the PC's Escape, Help is F1.** The folder contains the game and a translation
of its program: it is for its owner's use and never to be published.

It is a translation of the program's 386 code and of its two sound drivers to 68030 code,
checked beside the running original, not a rewrite. The DSP plays the music with the
synthesizer of [F030OPL2](https://github.com/AnimaInCorpore/F030OPL2), which must lie beside this
repository; a program built with it is under GPL-3.0. Which of music and effects are on is read from
the game's `SOUND.CFG`, as its own set-up writes it. How it works, what was tested and what is
unproven is in [analysis/translation.md](analysis/translation.md). It needs Python
with numpy, gcc, and the tools and the patched Hatari of F030Arcade.

## The second route: function by function

No playable route is supported here. The JavaScript reference and native m68k
harnesses pass retained DOS contracts for geometry, the successful Poland
SET/STM loader and strings, RNG/unit classes, direct layer reads, and bounded drawing/composition.
A Falcon display demonstration presents a captured Poland tactical screen;
it does not execute a connected scenario or turn loop. The browser is a contract
lab, not a playable game.

On this route GAME001 state producers, initialization/input/timers, movement, attacks, turn
completion and campaign flow remain open. The bounded translator (`tools/x86x`, another
tool than `translate/`) uses
shared conservative flag analysis, source-PC maps and checkpoint diagnostics;
its synthetic cycle reduction does not establish a game-speed gain or new
supported functions. See [docs/PORTING-PLAN.md](docs/PORTING-PLAN.md),
[analysis/x86-flag-validation.md](analysis/x86-flag-validation.md) and the
shared [implementation record](../../method/analysis/stearcade-implementation.md).

## First setup

Verify the outer ZIP member CRCs, preserve all six disk images and keep the
patch disk separate from the base distribution. Extract the FAT12 images
without flattening their boundaries, then record the archive, disk and
extracted-file hashes in `analysis/`. Establish the selected executable and
build variant from the shipped installer/launcher before disassembling; do not
silently mix patched and unpatched executables or resource trees.

The shared method and generated technique ledger are authoritative:
[`../F030Method/METHOD.md`](../../method/METHOD.md) and
[`analysis/cross-project.md`](analysis/cross-project.md).

## DOS oracle

The shared QEMU/MS-DOS harness is in `work/`; the per-game builder is configured
for the recovered unpatched tree. The game requires a DOS mouse driver to
install its startup timer callback. Stage the pinned CuteMouse binary using
the identity and recipe in [analysis/executable.md](analysis/executable.md#driver-identity-and-staging),
then run with the DOS-generated no-sound configuration:

```text
python3 work/build_dos_hdd.py --use-no-sound --run-game --hold --no-boot
python3 work/run_qemu.py --timeout 28 --key 8:spc --key 12:spc --key 16:spc --shot 26
```

This reaches the original game's main menu. `--without-mouse` reproduces the
previous SSI splash stall; `--out` selects a separate working disk. The project
has begun the JavaScript reference and native Falcon port with geometry,
the successful Poland SET/STM loader and its string helpers, validated
against shared DOS fixtures; see [the port plan](docs/PORTING-PLAN.md).

The original can also enter the standalone Poland scenario through captured
keyboard/PS/2 input. See [the scenario route](analysis/scenario-route.md) for
its replay schedule, tactical-map checkpoints and measured resource requests.

The builder was seeded by
`python ../F030Method/dos/sync.py --init F030PanzerGeneral`. Its shared files
are synchronized from `../F030Method/dos/`; do not edit those copies directly.

## First port contracts

`node tests/geometry-reference.mjs` checks 12 captured DOS fixtures against
the JavaScript functions. `python3 tools/check-native-geometry.py --out
build/geometry-native-new` builds a 68000-restricted native contract executable
and checks the same outputs in 4 MB Falcon030 Hatari. Use a fresh output path.
The native toolchain is pinned by content hashes in the result metadata; the
default provider is F030Arcade's macOS vasm/vlink, overridable with VASM/VLINK.

`node tests/loader-reference.mjs` checks the Poland loader's globals, six
arrays and all 23 reads, plus 52 direct string contracts. Run
`python3 tools/check-native-loader.py --out build/loader-native-new` for the
same DOS outputs under 4 MB Falcon030 Hatari. This is an isolated contract
harness; GAME001 decoding, initialization and rendering integration remain open.
The scenario unit-class routine and DOS random-state helpers also have native
and JavaScript counterparts. `node tests/rng-reference.mjs` and
`node tests/unit-classes-reference.mjs` check their shared DOS fixtures;
`tools/check-native-rng.py` and `tools/check-native-unit-classes.py` run the
native checks with a fresh `--out` directory. Final seed equality is checked
alongside class bytes, so later simulation consumes the same random state.

`node tests/layers-reference.mjs` checks 11 fresh DOS direct-layer cases,
including pointer bits retained in the return registers. Run
`python3 tools/check-native-layers.py --out build/layers-native-new` for complete
sparse arena/register equality in Falcon030 Hatari. The wrapper and indirect reader add 22 DOS cases checked by
`node tests/layer-dispatch-reference.mjs` and
`python3 tools/check-native-layers.py --dispatch --out build/layer-dispatch-new`.
Table initialization and objective-list production now have selected DOS/JS/native
contracts: `node tests/table-init-reference.mjs`,
`node tests/table-producer-chain.mjs`, and `node tests/objectives-reference.mjs`.
Run the native checker with `--tables` or `--objectives` and a fresh `--out`.
See [the producer evidence](analysis/table-initialization.md) for the explicit
stream/allocator boundaries. Selected decoded unit production now also matches DOS: run
`node tests/unit-producers-reference.mjs` for 45 naming cases, 32 finalizers
and the complete 22-unit Poland read loop. Native checker flags are
`--unit-names`, `--unit-finalizers` and `--unit-records`. See
[the bounded unit contracts](analysis/unit-producers.md). Equipment/header
producers and connected gameplay remain open.

Serve the repository root with `python3 -m http.server 8087 --bind 127.0.0.1`
and open `/web/` for the browser contract lab. It checks the reference; it is
not the playable phase-4 deliverable. Original assets remain local and pristine.

## Layout

```text
assets/       supplied ZIP, local and ignored
game/         exact extracted/install tree, derived and ignored
analysis/     measured media, executable and runtime notes
re/           evidence-carrying disassembly seeds
work/         shared DOS oracle plus per-game build/listing/scratch files
translate/    the whole game: translator, reference PC, Falcon layer, tests
```
