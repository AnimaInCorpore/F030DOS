# Panzer General port plan

This plan is about the function-by-function port. The playable game is another route, the
translation of the whole program: [../analysis/translation.md](../analysis/translation.md).

## Slice 001: Poland map loading and viewport state

Status reviewed 2026-10-10: implementing prerequisites;
**no playable route is supported yet**. Existing DOS/JS/native fixture evidence
is scoped below. The captured tactical-screen presentation is a static display
demonstration; scenario producers, input/timers and the turn loop are not
connected. Documentation review does not rerun or promote these contracts.

Use the Node fixtures as function-level checks for the headless JavaScript
reference. Close the connected headless Poland replay before declaring
gameplay supported. The browser contract lab uses the same recovered modules.
Keep bounded lowering for measured routines and verify native performance
separately. [F030Method §4.3a](../../../method/METHOD.md#43a-use-javascript-as-the-executable-semantic-reference)

The translator/checkpoint tooling added on 2026-10-10 is recorded in
[../analysis/x86-flag-validation.md](../analysis/x86-flag-validation.md) and
[the shared implementation record](../../../method/analysis/stearcade-implementation.md).
The synthetic bench establishes no game-speed gain or gameplay support.

DOS route: original launcher, no sound, real CuteMouse `/P`, standalone Poland,
default controls/difficulty. Authority and resource identities:
`analysis/executable.md`, `analysis/scenario-route.md`, `analysis/scenario-loader.md`.
The committed input manifest is `work/routes/poland.json`; the retained DOS
execution trace and resource/state checkpoints establish reachability.
Recovered inventory: `work/re/functions.txt` (all 643 entries).

Integration point: `sub_00037E75` loads SET/STM and produces map/viewport
state, returning at vaddr `0x382DB`. The successful Poland contract now passes
JS and native m68k; complete error/configuration coverage remains open.
First complete bodies to port: `sub_00010976` (extents) and `sub_00048105`
(viewport bounds), with stable records in `analysis/functions/` and shared
DOS input/output fixtures. These are prerequisites, not independent gameplay.

| Required provider | Consumer | Evidence / readiness / next action |
|---|---|---|
| Selected DOS build, LE map | all functions | validated placement; preserve canonical sub IDs |
| QEMU, MS-DOS, CuteMouse, no-sound disk | DOS route | pinned hashes and successful fresh-disk replay in loader notes |
| `sub_00038817` / `sub_00038C91` table producers | layer readers / SET/STM | selected boot resource and six surface allocations match DOS/JS/native (2026-10-23); CRT/error/production allocation seams open |
| `sub_00039244` objective lists | scenario setup | Poland + five private cases match DOS/JS/native; 246 ordered nested layer calls match JS; GAME001 coordinate-list producer remains open |
| `sub_00037216` GAME001 loader | `sub_00037E75` / class setup | selected setup/header, country and unit slices match DOS/JS/native; a GEMDOS-backed fixture reaches map loading; full startup/configuration and outer-loader effects remain open |
| `sub_0002A980` unit naming | GAME001 unit loop | 45 DOS cases match JS/native including ordinal wrap, truncation and full virtual pointer returns |
| `sub_00037E75` SET/STM loader | geometry/rendering | 23 paired reads, globals/six arrays match JS and native; close input producers and other branches |
| `sub_00010976` | loader centering | 7 shared DOS fixtures pass JS and m68k |
| `sub_00048105` | display consumers | 5 shared DOS fixtures pass JS and m68k |
| `sub_00060907` / `sub_00060926` | loaders / unit names | 52 direct DOS cases pass JS and native; other input shapes remain unproven |
| `sub_00063375` / `sub_0006337B` / `sub_0006339F` | unit setup / simulation | 19 shared DOS RNG cases pass JS and native; boot seed producer/order open |
| `sub_0003AFF3` | final scenario unit classes | 400 class bytes, averages and final seed pass JS/native; captured record/equipment producers remain open |
| CRT strings/streams and resource allocation | both loaders | canonical inventory retained; contracts/target seams still open |
| VESA480.DLL exports 6/7/11 | drawing | 16 shared DOS fixtures pass JS and native m68k (`gfx_copy_rect`, unclipped 1:1 copies only); clip/stretch/shadow refused as `Unproven`; Videl/chunky-to-planar display path open |
| TACMAP.SHP/TGF and VESA480.DLL palette/mode exports | drawing | indirect dependencies remain required; preload/reuse and exports 0-5, 8-10, 12 contracts open |
| `sub_000484D8` direct-layer reader | `sub_000485BE` / objective lists | 11 fresh DOS cases pass JS/native, including full pointer-bearing EAX/EDX and scratch globals; wrapper and table producers have bounded fixtures; see `analysis/functions/sub_000484D8.md` |
| Input/timer initialization and callbacks | connected flow | DOS prerequisite understood; browser/m68k contracts not implemented |

No reachable dependency is excluded merely because this trace missed it.
Campaign, moves, attacks, turn completion and other scenarios remain unproven.
Audio is deferred by the measured no-sound configuration; required timing
callbacks remain in scope. No invented game-state stubs enter supported flow.

## Commands and gates

```text
python3 work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd \
  --out work/qemu_out/geometry-3 --script work/routes/poland.json \
  --seconds 60 --file-io --geometry-contracts
python3 work/check_file_io.py work/qemu_out/geometry-3
python3 tools/collect-geometry-fixtures.py work/qemu_out/geometry-3/route.json
node tests/geometry-reference.mjs
python3 tools/check-native-geometry.py --out build/geometry-native-final
python3 work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd \
  --out work/qemu_out/poland-fields-4 --script work/routes/poland.json \
  --seconds 60 --file-io --loader-state
python3 tools/collect-loader-fixture.py work/qemu_out/poland-fields-4/route.json
node tests/loader-reference.mjs
python3 tools/check-native-loader.py --out build/loader-native-final
node tests/rng-reference.mjs
python3 tools/check-native-rng.py --out build/rng-native-1
python3 work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd \
  --out work/qemu_out/poland-unit-classes-1 --script work/routes/poland.json \
  --seconds 60 --file-io --loader-state
python3 tools/collect-unit-classes-fixture.py work/qemu_out/poland-unit-classes-1/route.json
node tests/unit-classes-reference.mjs
python3 tools/check-native-unit-classes.py --out build/unit-classes-native-1
python3 work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd \
  --out work/qemu_out/draw-1 --script work/routes/poland.json \
  --seconds 60 --draw-contracts
python3 tools/collect-draw-fixtures.py work/qemu_out/draw-1/route.json
node tests/draw-reference.mjs
python3 tools/check-native-draw.py --out build/n-draw
python3 tools/check-native-rng.py --out build/n-rng-tr --translated
python3 tools/check-native-loader.py --out build/n-load-tr --translated
python3 tools/check-native-geometry.py --out build/n-geom-tr --translated
python3 work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd   --out work/qemu_out/shape-1 --script work/routes/poland.json   --seconds 60 --shape-contracts
python3 work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd \
  --out work/qemu_out/shape-2 --script work/routes/poland.json \
  --seconds 60 --shape-contracts axis_turn
python3 tools/collect-shape-fixtures.py work/qemu_out/shape-1/route.json work/qemu_out/shape-2/route.json
python3 tools/check-native-shape.py --out build/n-shape-1
python3 work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd \
  --out work/qemu_out/compose-6 --script work/routes/poland.json \
  --seconds 60 --compose-contracts
python3 tools/collect-compose-fixtures.py work/qemu_out/compose-6/route.json
python3 tools/check-native-compose.py --out build/n-comp-1
python3 tools/x86x/coverage.py --out build/x86x/coverage.txt --assemble
python3 work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd \
  --out work/qemu_out/frame-2 --script work/routes/poland.json \
  --seconds 60 --file-io
python3 tools/collect-frame-fixture.py work/qemu_out/frame-2 poland_tactical
python3 tools/check-native-frame.py --out build/n-frame-vga --monitor vga
python3 tools/check-native-frame.py --out build/n-frame-rgb --monitor rgb
```

Windows toolchain (verified 2026-10-06): set `VASM`, `VLINK` and `HATARI` to the Windows
builds in `../F030Comanche/tools/toolchain/` (`vasmm68k_mot.exe`, `vlink.exe`, `hatari.exe`)
and put `C:\msys64\ucrt64\bin` on `PATH` (the Hatari build needs its runtime DLLs). Sources
declare explicit section types (`section data,data`); an untyped section makes the
`ataritos` link fail with error 138. The checkers pass Hatari a bare `.TOS` name with
`cwd` set to the output directory; an absolute path stops the autostart. The QEMU oracle needs
`C:\Program Files\qemu` on `PATH` and `work/dos_files/ctmouse.exe` (analysis/executable.md).

Output directories must be fresh. Fixture expected values are collected from
DOS; they are never generated from JavaScript or native implementations.
The native executable is an explicitly labeled contract harness and does not
stand in for the game. Browser runtime integration begins once state producers
and consumers close; a fixture page is not the phase-4 playable deliverable.

Actual prerequisite results: 12/12 DOS fixtures equal in Node and the browser
lab at `web/index.html`; 12/12 equal in native Falcon030 Hatari, comparing all
196 canonical output bytes. Common assembly passes `-m68000` restriction.
Native result metadata, source/tool/ROM/program hashes, listing and linker map
are retained under each fresh `build/geometry-native*/` output. Emulator results
are distinct from physical hardware and from connected gameplay parity.
The two common routines occupy 188 code bytes; the linked contract harness has
632 text bytes, 780 data bytes and 218,024 BSS bytes, including its test arena
and stack. Those are measured build sizes, not a projected game budget.
The loader/string harness matches 6,779 DOS bytes. Its text is 1,586 bytes,
data 2,235,196 bytes and BSS 12,368 bytes. Data contains a deliberately sparse
2,228,224-byte fixture arena to preserve captured virtual pointer values;
this test representation is not the eventual game allocation design.
RNG native comparison passes 19 cases/152 bytes. Unit-class setup passes the
Poland boundary's 412 bytes, including the final random seed. No timing or
physical Falcon claim follows from these isolated emulator fixtures.

## Bounded x86 to 68000 translation

`tools/x86x/translate.py` emits 68000 source from recovered x86 functions through a typed rule
table (analysis/x86-translation.md). Three RNG functions, the two string helpers and the two
geometry functions (`ebp` frames, stack locals, a stack argument) are generated and pass the same
DOS fixtures as the hand-written ports in Hatari (`check-native-rng.py`, `check-native-loader.py`
and `check-native-geometry.py` with `--translated`). `tools/x86x/coverage.py` reports the
inventory coverage (2026-10-06: 344 of 643 functions implemented, 142 closed under calls, 12
DOS-validated) and, per lowering rule, whether a validated function exercises it; a rule no
fixture has exercised is `Unproven` however many functions use it (52 validated, 23 Unproven).
The static-frame compositor `sub_00014BF6` (with its present call a recorded boundary stub) passes
one connected DOS witness (316,428 bytes) in a 14 MB Hatari with the arena at the DOS virtual base
(`check-native-compose.py`); the Falcon needs RAM at `$1E0000` for this.
The clipped shape draws `sub_00058AB4` and `sub_00058F9E` with their row copies have **no
hand-written port**: their only implementation is generated, and `check-native-shape.py` compares
it with 32 DOS witnesses (23 clipped) captured by `work/probe_shape_contracts.py` from two route
runs (271,911 bytes equal). The first run of that gate found, and the fixture fixed, a wrong
`mov ah, al` rule. Generated code is derived
(under `build/`), never edited by hand, and must pass the DOS fixtures before it counts.

## Display-path demonstration (first Falcon program that shows something)

`src/target/falcon/showframe.s` is **not the game**: it shows one captured DOS frame
(the Poland tactical screen, `tests/fixtures/dos-frame-poland_tactical.*`: 640 x 480
indexed pixels from the oracle's framebuffer, palette recovered from the matching
screendump, 164 of 256 entries used) so the Falcon video path can be measured. It
selects 640 x 480 x 8 with `Setscreen` (VGA `0x1B`, or interlaced PAL `0x12B` on RGB/TV by
`Montype`), uploads the palette with `VsetRGB`, converts chunky to interleaved bitplanes
with `src/common/c2p.s` (`gfx_c2p_groups`, 68000-only, about 2.5 s a frame, unoptimized),
waits for a key and restores the previous mode.

Verified in Hatari (Falcon030, 4 MB, TOS 4.02), both monitor types: the 307,200 video bytes
equal an independent host conversion of the DOS pixels; the readback mode word and
`Physbase` match the request and the Videl base registers; all 256 Videl palette entries
equal the DOS palette (6-bit truncation). Not verified: real hardware, monitor timing
and refresh, whether the picture is stable on a physical VGA/RGB display, the interlaced
mode's visible height. The converter is far too slow for per-frame use.

## Minimum target and resources

Declared initial target is Falcon030, 68030 at 16 MHz, 4 MB ST-RAM,
RGB display; DSP is not required
by these CPU-only geometry functions. No other project target policy is changed.
Common geometry assembly is additionally restricted to 68000 instructions.
The fixture harness reserves a 209,472-byte DOS object-2 arena, an 8 KiB stack
and small fixture/results buffers. This is an isolated test allocation, not a
game memory budget. Full simultaneous resource/framebuffer and simulation
timing budgets remain open; no gameplay performance/Falcon hardware claim.

Completed SET/STM loader snapshots are now
retained in `work/qemu_out/poland-state-1` and described in the loader note.
Next close the GAME001 decoded-unit/state producers, layer-table/allocation
initialization and TACMAP/VESA480 display consumers. SET/STM successful data
consumption is implemented; copied pointer tables are isolated fixture inputs,
not connected boot. Preserve original indexed graphics and the measured viewport.
GAME001's 223 paired reads cover 447 bytes, 22 unit rows and all header fields
(analysis/scenario-fields.md). Naming/derived-unit fields, country/equipment
initialization, map-objective lists and complete parent side effects remain
open. Class setup and its random transition are now implemented prerequisites.

## Direct layer reader closure — 2026-10-10

`sub_000484D8` is now a DOS-validated prerequisite in JavaScript and native
68000 code. Eleven cases include one connected Poland witness and ten restored
private DOS experiments. The complete sparse arenas and full EAX/EDX/EBX match
in 4 MB Falcon030 Hatari (18,256,920 compared bytes); the browser contract lab
runs the same cases. See [the function record](../analysis/functions/sub_000484D8.md).
The high half of EAX retains virtual pointer bits after partial AL/AX loads.

The original schedule missed the title-screen input on this run; the retained
`work/routes/poland-layers.json` adds an 18-second title key and a 20-second
settling interval before menu input. It reaches the tactical screen and all six
expected resource opens on an unchanged disk. This is capture transport timing;
simulation/input cadence remains Unproven.

Next experiment (completed 2026-10-23 below): capture `sub_000485BE` and its indirect reader `sub_00048350`
on this route, with full register/scratch-pointer output and table producers.
This will distinguish direct and indirect layer contracts before integrating
`sub_00039244` objective-list production. No playable route is promoted.


## Layer dispatch closure — 2026-10-23

`sub_000485BE` and `sub_00048350` now have JavaScript and native 68000
counterparts. A fresh unchanged-disk Poland replay reached the tactical screen
and all six expected resource requests. Twenty-two retained DOS witnesses
(one connected wrapper call and 21 private calls) pass JavaScript and Falcon030
4 MB Hatari: 36,513,840 bytes, including sparse arenas and full EAX/EDX/EBX.
The connected call uses the direct path; indirect behavior is private-call
evidence, not proof of its live table initialization. Function records:
`analysis/functions/sub_000485BE.md` and `sub_00048350.md`.

Use `node tests/layer-dispatch-reference.mjs` and
`python3 tools/check-native-layers.py --dispatch --out build/layer-dispatch-new`.
The browser lab consumes the same fixture. Existing direct-reader fixtures
remain separate and are regression checked. No playable route is promoted.

Next discriminating measurement: capture `sub_00039244` objective-list entry,
return and nested layer requests in Poland, with the count/selector/pointer
state they consume. Retain resulting lists and identify their table producers;
then implement against DOS expectations. GAME001 decoded-unit producers and
input/timers remain required. Go-Explore-style checkpoint/archive exploration
is a candidate for later route discovery; controlled boundary experiments are
the current tool. No learned world model supplies expected behavior.

Shared preflight: DOS harness copies match. The ledger check initially found
all 14 copies missing the generator's 20-line Windows Hatari driving note;
there were no downstream-only edits. Regeneration preserves that master note
alongside this session's register-dispatch lesson.

Final regression: browser contract lab reports 118/118 results equal DOS;
existing direct-reader native gate passes 11 cases/18,256,920 bytes. The four
menu-route tests pass under `work/venv/bin/python` (system Python lacks
Capstone). Shared generated-ledger check passes all 14 copies.


## Objective lists and table initialization — 2026-10-23

Implemented `sub_00038817`, `sub_00038C91` and `sub_00039244` in JavaScript
and native 68000 code. Full contracts/differences:
`analysis/table-initialization.md` and the three canonical function records.
Fresh boot-to-Poland capture `work/qemu_out/objectives-20261023-3` is CAPTURED,
unchanged disk, no problems. It witnesses both boot producers, all 16 reads
covering TACMAP.TGF's 1,348 bytes, allocation/free ordering, and all 246 nested
layer calls in the objective builder.

Two boot cases pass JS/native (3,361,847 compared bytes); six objective cases
pass JS/native (10,048,008 bytes). Poland produces eight ten-byte records,
authored-objective side counts 1/2 and one owner-zero index. Empty maps,
borders, mixed owners and duplicate authored coordinates have private DOS
witnesses. The table dependency gate verifies 215 boot-produced count,
selector, width and pointer bytes unchanged at the connected objective entry.
This closes the measured producer edges at their function boundaries; it does
not claim a connected JS/native boot or supported gameplay.

Initialization's default selectors are read-only **object-1** bytes at offset
2708F, resolved through the executable's LE fixup, not object-2 globals.
Successful raw stream and zeroed allocation/free adapters remain explicit.
The native table gate excludes 689 released/allocator-metadata bytes while
checking every live requested payload. It does not invent DOS heap headers.
Production executable import, allocator implementation, error paths and physical
Falcon behavior remain open. Native table multiplication is scoped to maxima
below FFFF (boot is 68/51; Poland uses 17/15).

```text
node tests/table-init-reference.mjs
node tests/table-producer-chain.mjs
node tests/objectives-reference.mjs
python3 tools/check-native-layers.py --tables --out build/tables-new
python3 tools/check-native-layers.py --objectives --out build/objectives-new
```

Next discriminating measurement: recover `sub_00037216`'s decoded-unit
producers after its raw 14-byte records: capture `sub_0002A980` naming calls,
equipment-field copies, derived clears and side counters at their input/return
boundaries. Retain GAME001's authored-coordinate-list production alongside
those outputs. The successful raw GAME001 reads are already identified;
compare complete produced records rather than infer semantics from file fields.
Input/timer contracts remain a separate required provider before gameplay.

Final browser regression: 126/126 reference results equal DOS. Native checks
pass the two boot cases, six objective cases, 22 dispatcher cases and eleven
direct-reader cases. Four menu-route tests pass in the Capstone-enabled venv.
The selector constant range is protected by the disassembler known-data guard;
no new indirect seed is inferred from it.


## Decoded unit producers — 2026-10-23

The selected normal-scenario unit read/finalization loop now produces the DOS
records in JS and native 68000 code. Canonical function identity remains
`sub_00037216`: `_units` and `_unit_finalize` are explicitly bounded inline
implementation aliases, not whole-loader ports or new DOS functions.
`sub_0002A980` is a separately recovered complete naming function.
See `analysis/unit-producers.md` and the two canonical function records.

Fresh capture `work/qemu_out/unit-producers-20261023-4` is CAPTURED, unchanged
disk, no problems, tactical screen reached. It retains all 198 field reads
covering the 308 GAME001 row bytes and complete unit/counter boundaries.
Forty-five naming cases, 32 finalizers and one complete unit-loop case pass
JS/native (9,426,780 / 6,703,104 / 209,472 bytes). The unit array remains
byte-identical at the downstream class-setup entry on this same DOS run.
The browser lab now reports 204/204 results equal DOS.

Naming retains the DOS ordinal rule, 19-byte cap, untouched tail bytes and
stack-relative EDX return. Finalizers preserve primary/fallback equipment
attribute selection, exact clears and wrapping side-counter decrements.
Private cases cover additional active/reserve and campaign distinctions;
Poland's full read-loop witness has 11/11 active units and no reserves.
The optional random producer sub_0003AF00 is excluded by the measured mode-zero
configuration and remains Unproven. Complete campaign temporary destinations,
nonzero reserve read loops and error/short-read paths are not promoted.

Native aliases compare complete game memory effects; their target call ABI
does not claim equality of arbitrary inline DOS volatile registers. An explicit
binary-read adapter supplies only raw bytes and verifies request order/shape/
stream. Equipment/suffix inputs and pre-loop header state remain captured
prerequisites until their connected producers are ported. No playable route
or whole sub_00037216 verification is claimed.

```text
node tests/unit-producers-reference.mjs
python3 tools/check-native-layers.py --unit-names --out build/unit-names-new
python3 tools/check-native-layers.py --unit-finalizers --out build/unit-finalizers-new
python3 tools/check-native-layers.py --unit-records --out build/unit-records-new
```

Next discriminating measurement: identify and capture equipment/country-table
initialization and the two `sub_00038FB1` no-dialog calls immediately preceding
the unit loop. Retain complete table/pointer outputs and derived globals, then
close the remaining GAME001 header/date/difficulty/outer-loader effects.
Input/timer contracts remain required before connecting playable flow.

## Country dispatch witness — 2026-10-26

The two no-dialog `sub_00038FB1` calls now have an unchanged-disk Poland
boundary capture. Their 12 lists per side and 140 selected equipment rows are
retained; the scoped date availability rule matches every observed row.
See `analysis/country-dispatch.md`. This is partial evidence, not a native or
complete function contract. Equipment/country table producers and controlled
`sub_00038EC6` boundary cases are the next dependencies; header/date and
outer-loader effects remain open.

## Equipment and country producer evidence — 2026-10-26

`sub_000382DC` loads 425 rows from PANZEQUP.EQP and its reconstructed output
matches the whole DOS consumer-entry table. `sub_000370CE` produces the country
mapping and 168 list pointers, which also match that snapshot and the embedded
executable word stream. These are downstream checks, not direct startup
function captures. `sub_00038EC6` has 18 isolated DOS date-boundary cases,
including rollover, signed edges and the AL transition flag. See
`analysis/equipment-country-producers.md` and `analysis/functions/sub_00038EC6.md`.
Next capture the producers at startup, then port and compare their contracts;
full error behavior and the connected route remain open.

## Direct startup producer captures — 2026-10-26

The unchanged-disk route now directly captures `sub_000382DC` and then
`sub_000370CE` at entry and return before the main menu. Equipment fill,
successful open, count read, 425-row read and close are paired and retained;
the reconstructed complete equipment output matches the return snapshot.
All 168 country pointers and the mapping match the country producer's direct
entry stream and return snapshot. Four full arenas and the call boundaries are
retained in `tests/fixtures/dos-startup-producers.json`; see
`analysis/equipment-country-producers.md`. Next implement and compare the
selected producer contracts on host and native. CRT side effects, unusual
inputs and failure paths remain Unproven.

## Selected startup producer implementations — 2026-10-26

`sub_000382DC` and `sub_000370CE` now match their direct DOS witnesses in JS
and 68000 under Falcon030 Hatari: 23,282 selected output/register bytes across
two cases, including the strict successful raw stream sequence. See the
function records and `analysis/equipment-country-producers.md` for exclusions.
This supplies prerequisites only: native startup integration, input/timer
contracts, gameplay and Go-Explore replay remain open.

## Equipment availability and no-dialog dispatch — 2026-10-26

`sub_00038EC6` now matches 18 original DOS date cases on host and native,
including full observed pointer-bearing EAX. The two `sub_00038FB1` no-dialog
calls match host and native, 416,568 captured game-arena/register bytes. A
host test chains the startup producers through both calls using captured
GAME001 header bytes as an explicit seam. See `analysis/functions/sub_00038EC6.md`
and `analysis/functions/sub_00038FB1.md`. Next recover and implement the
GAME001 header producer, then connect native producers without captured
pre-loop state; input/timer and Go-Explore replay remain required.

## Go-Explore DOS pilot — 2026-10-26

A real QEMU snapshot archive now ran eight return-and-explore episodes from
the measured DOS main menu. Three coarse image cells were archived and all
three were restored with matching object-2, framebuffer and screenshot hashes;
the backing disk remained unchanged. See `analysis/go-explore.md` for inputs,
validation and limits. This is DOS exploration only: cells are not semantic
coverage, fresh-boot timeline replay is unverified, and no Falcon route has
been tested. The connected scenario header and target input route remain
prerequisites for port-side replay.

## Scenario header producer — 2026-10-26

The selected `sub_00037216` inline header range `373B9..37700` now has direct
DOS entry/exit and 25 raw stream-read witnesses. Host and native Falcon030
implementations match 150 selected output/frame bytes in the normal Poland
case. A host chain continues through both no-dialog country calls and the
unit loop, checking the independently captured unit-entry state and all 22
produced records after 223 original reads. See
`analysis/functions/sub_00037216.md`. The already-open stream, preceding
loader initialization, target chain integration, error paths, input/timing,
playable flow and Go-Explore port replay remain open.

## Native startup-to-scenario contract chain — 2026-10-26

The Falcon030 fixture now executes the header, both country dispatches and
unit loop in one native sequence, matching 42,258 DOS output bytes from 223
strict original reads. An extended fixture also executes the equipment and
country-table startup producers, matching 42,954 bytes including their mapping
and pointer table. It explicitly injects an already-open GAME001 stream and
uses a captured pre-header arena with selected pre-producer table bytes; it is
not a continuous native boot. See `analysis/functions/sub_00037216.md`.
Next close the earlier `sub_00037216` setup/open range, replace the scenario
stream seam with a target file adapter, and integrate this sequence with the
actual target startup before claiming a game route or Go-Explore port testing.

## Scenario setup and real resource seam — 2026-10-26

The selected normal `sub_00037216` setup and successful GAME001 open now have
direct DOS witnesses and host/native implementations. A Falcon030 fixture
runs startup producers, scenario setup/open, header, country dispatch and the
unit loop with a strict captured stream adapter, matching 43,477 selected DOS
bytes. The same fixture passes with actual GEMDOS reads of copied original
resources; a changed scenario byte fails the comparison. The input still
combines captured startup and scenario boundaries, and the one-stream GEMDOS
adapter is bounded. See `analysis/functions/sub_00037216.md` and
`analysis/resource-adapter.md`. Continuous target boot, broader I/O, input,
timers, connected gameplay and Go-Explore Falcon replay remain open.

## Native chain through SET/STM — 2026-10-26

A direct DOS witness now covers the scenario stream close and map-name slice
`37C50..37CB3`. A native fixture connects startup equipment/country setup,
scenario setup/open, header, country calls, unit loading, that close/name
slice and `sub_00037E75` using actual GEMDOS reads of the four original
resources. Hatari matches 46,194 selected DOS bytes, including map arrays and
viewport globals; changing a scratch SET byte fails the comparison. The input
arena and map allocation pointers are captured seams, not a connected native
boot or allocator. See `analysis/functions/sub_00037216.md` and
`analysis/resource-adapter.md`. Next close allocation/startup state production
and the remaining scenario-loader effects; input/timer, playable flow and
Go-Explore Falcon replay remain open.

## Extended native chain through objectives and classes — 2026-10-26

The resource-backed Falcon030 fixture now runs the TACMAP table and surface
producers, startup/scenario/map sequence, post-map inline update, objective
lists and unit-class setup. Hatari matches 80,197 selected DOS bytes, including
five live lookup payloads, allocation tails, map arrays, objective records,
400 class bytes and the same-run PRNG transition. A scratch TACMAP byte change
fails the comparison. The allocator replays 21 observed virtual allocation/free
operations, the seed and initial arena remain captured inputs, and the fixture
combines multiple DOS observations. See `analysis/functions/sub_00037216.md`.
Next close production allocator/seed initialization and the remaining outer
scenario-loader effects, then integrate actual boot and input/timers; no
playable route or Go-Explore Falcon test is claimed.

## RNG and input-poll boot lineage — 2026-10-26

The selected executable initializes the LCG seed to 1; the first ten original
boot calls follow the recovered transition and originate in the observed
keyboard/input polling routines. Checkpoint seeds show millions of equivalent
LCG steps before briefing, but those distances are not measured call counts.
The prior Go-Explore image-only archive merged states with different seeds.
See `analysis/rng-input-lineage.md`; the RNG-aware archive key now retains the
seed, while complete input/timer ordering and production boot remain open.

The RNG-aware Go-Explore follow-up completed eight DOS episodes from six
source cells, with nine exact snapshot restore audits and an unchanged disk.
The increased cell count includes distinct RNG states and must not be read as
new gameplay coverage. Fresh-boot timeline replay and Falcon testing remain
open; see `analysis/go-explore.md`.

## Selected no-key input poll — 2026-10-26

Eight original boot calls establish the no-key `sub_00046DD5` branch: one
keyboard-status check, one RNG transition and EAX=0. The bounded host and
native implementations match the captured seed/register results; Hatari also
passes using real GEMDOS `Cconis` for no-key status. A mocked key-present
status reaches an explicit unproven-path failure. See
`analysis/functions/sub_00046DD5.md`. Key reads, extended keys, mouse, timer
ordering and integration remain open, so this does not establish playable
input or Go-Explore Falcon replay.

## Selected ordinary and extended keyboard input — 2026-10-26

Direct DOS calls establish Space=20 and Left=4B00, including the original
one-read and zero-prefix/two-read ordering and one RNG transition. The host
and native polling implementation matches these fixtures, and a Hatari live
run injects IKBD Space/Left through GEMDOS and matches both outputs. See
`analysis/functions/sub_00046DD5.md`. Other keys, modifiers, buffering,
mouse/timer ordering, actual connected target input and Go-Explore Falcon
replay remain open.

## Selected mouse sample and poll — 2026-10-27

Eight connected DOS mouse polls and six restored original-body cases establish
the five sampled globals, output packing and RNG transition. Host and Falcon030
fixture code matches all 14 cases; the sampler-to-poll chain compares 630
captured sample/lock/output/seed/register bytes. See
`analysis/functions/sub_00046E7D.md` and `sub_00049C59.md`. The target still
lacks the mouse callback and coordinate/timing contract, and its multi-byte
lock update is not proven atomic against interrupts. Do not promote this
fixture to a supported input path until those dependencies are resolved.

## Bounded timer/mouse callback — 2026-10-27

Two connected DOS callbacks and six restored private cases establish the
selected tick, lock, button and signed-coordinate branches of `sub_00049DD7`.
Host and Falcon030 fixtures match those 512 captured state bytes. Six further
original callback→sampler→poll sequences match the sequential native chain
(510 captured state/seed/output/register bytes). See
`analysis/functions/sub_00049DD7.md`. Actual Falcon callbacks, synchronization,
cursor redraw, timer ordering and physical input remain open; this is not a
supported concurrent path or Go-Explore Falcon replay.

## Selected target arena integration — 2026-10-27

The resource-backed producer-to-objectives fixture now uses a bounded target
allocator without replaying allocation calls. Falcon030 Hatari matches 80,197
DOS-derived bytes after host-side pointer normalization, plus eight target-only
allocator metrics. See `analysis/arena-allocator.md` for its capacity, reuse
policy, verification and limitations. Continuous startup, production memory
layout and allocation/error semantics, initial state and seed production, and
playable Go-Explore remain open.

## Go-Explore fresh-boot audit — 2026-10-27

A fresh DOS boot replay of one archived timeline reproduced both visible
screens and framebuffer hashes, but neither checkpoint's RNG seed or object-2
hash. This measured wall-clock procedure is therefore not an exact replay;
see `analysis/go-explore.md`. Determine a reproducible input/clock contract and
replay it on a connected Falcon before claiming the requested Go-Explore test.

## Executable selector source — 2026-10-27

The selected native arena chain reads its table selector bytes from the
identified DOS executable through GEMDOS instead of linking fixture constants.
The same DOS-derived output comparison passes and a scratch selector mutation
fails. Target-side executable authentication and general LE loading remain
open; see `analysis/arena-allocator.md`.

## Executable country stream — 2026-10-27

The selected Falcon chain now loads the initialized country-list stream from
the identified DOS executable through GEMDOS before building the country
tables. Hatari matches 81,437 DOS-derived bytes and eight target-only metrics;
a scratch stream mutation fails. Remaining captured initialization and target
executable authentication are described in `analysis/arena-allocator.md`.

## Executable resource templates — 2026-10-27

The selected Falcon chain reads its scenario, equipment and table filename
templates from the identified executable, preserving adjacent runtime data.
Hatari matches 81,488 DOS-derived bytes and eight target-only metrics. The
fixture clears overlapping input copies and a scratch template mutation fails;
see `analysis/arena-allocator.md`. Boot and target authentication remain open.

## Reducing captured startup state — 2026-10-27

The selected native chain no longer receives 23,172 nonzero bytes of captured
runtime state in four broad regions. Hatari still matches 81,488 DOS-derived
bytes and eight target metrics when the captured seed and loader frame are
retained. Clearing the seed too changes the compared RNG outputs. See
`analysis/arena-allocator.md`; other captured inputs, seed production, continuous
boot and Falcon Go-Explore remain open.

## Synthetic loader frame — 2026-10-27

The selected native chain initializes its loader frame to zero rather than
copying the captured DOS frame. Its setup/header slices produce the checked
fields, and the 81,488-byte DOS-derived comparison remains green on Hatari.
The original prologue and full loader stack remain open; see
`analysis/arena-allocator.md`.

## Additional executable-initialized inputs — 2026-10-27

The selected Falcon startup chain loads the unit-name suffixes, map filename
template and class-assignment data from the identified executable. Hatari
matches 82,029 DOS-derived bytes and eight target-only metrics; a scratch
suffix change fails the comparison. Captured seed and other startup state,
target executable authentication and continuous boot remain open; see
`analysis/arena-allocator.md`.

## Sparse selected startup input — 2026-10-27

The selected Falcon chain now starts with 92 explicitly captured bytes and
otherwise zeroed state; the geometry definition table is loaded from the
identified executable. Hatari matches 82,149 DOS-derived bytes and eight
target-only metrics. The retained inputs still include seed, viewport, scenario,
paths and unresolved state, and the comparison is scoped to selected outputs.
See `analysis/arena-allocator.md`; boot and Falcon Go-Explore remain open.

## Selected startup stores — 2026-10-27

The selected Falcon chain now initializes the table slot and two startup words
using bounded aliases of original startup instructions, reducing captured
fixture input to 87 bytes. Hatari matches 82,150 DOS-derived bytes and eight
target-only metrics. Direct instruction evidence, downstream capture and the
unrepresented intervening work are documented in
`analysis/functions/sub_00012A82.md`; continuous boot remains open.

## Selected startup viewport allocation — 2026-10-27

A directly captured DOS boot call allocates viewport row 6 from prior bitmap and
viewport state. A bounded native alias matches that call and is now connected
to the resource-backed map chain; Hatari matches 82,151 DOS-derived bytes and
eight target-only metrics. Earlier bitmap and viewport allocations remain
captured inputs, so this is not continuous boot. See
`analysis/functions/sub_0004806D.md` and `analysis/arena-allocator.md`.

## Two selected startup viewport calls — 2026-10-27

A second direct DOS boot capture covers bitmap creation and both successive
viewport calls. The selected native chain now derives rows 5 and 6 from
captured bitmap and earlier viewport state. The two isolated Hatari checks pass,
and the resource-backed chain matches 82,152 DOS-derived bytes plus eight
target metrics. The bitmap allocation and intervening drawing call remain
unimplemented; see `analysis/arena-allocator.md`.

## Selected map-view bitmap creation — 2026-10-27

The selected Falcon chain now creates bitmap 1 in a separate 236,430-byte
backing buffer before producing both viewport records. Hatari matches 82,190
DOS-derived/normalized bytes plus eight target-only metrics; the pixel pointer
is explicitly normalized. The first bitmap and earlier viewports remain
captured, and general allocation and drawing are open. See
`analysis/functions/sub_0004772C.md` and `analysis/arena-allocator.md`.

## Selected back buffer and early viewports — 2026-10-27

The selected Falcon chain now creates the 640×480 back buffer and the first
five viewport records before creating the map bitmap and its two viewports.
Hatari matches 82,333 DOS-derived/normalized bytes plus eight target metrics;
target checks verify both bitmap buffers are cleared and their logical address
endpoints map correctly. An adjacent viewport-index byte and other inputs remain
captured, and display setup, drawing and continuous boot remain open. See
`analysis/functions/sub_0001039E.md` and `analysis/arena-allocator.md`.

## Selected startup viewport fill — 2026-10-27

The selected native startup chain now fills the map viewport between its two
viewport allocations. Four restored private DOS cases establish nonzero and
clipped fill effects; Hatari matches their pixels and registers. The connected
chain matches 82,341 DOS-derived/normalized bytes, eight target metrics, and
all 236,430 pixels from the original zero-fill capture. Other rendering and
continuous boot remain open; see `analysis/functions/sub_00048174.md`.

## Selected viewport-to-planar path — 2026-10-27

A target adapter now reads DOS-layout viewport state and resolves the target
back buffer into the existing display-copy routine. Six DOS driver captures
match 28,070 destination bytes, and the first copied screen converts to 307,200
bytes matching an independent planar encoding on Hatari. The target startup
code creates the descriptor; source pixels and most screen state are fixture
inputs. Videl output, palette, the complete game present path and continuous
boot remain open. See `analysis/viewport-present-adapter.md`.

## Selected viewport-to-Videl path — 2026-10-27

The target viewport copy and planar conversion now feed an active Videl buffer
in RGB and VGA Hatari fixtures. Both compare six DOS rectangle outputs, the
full 307,200-byte planar buffer, the Videl base and the supplied palette;
separate runs verify restoration of the original mode, screen bases and Videl
palette. The test stages DOS source pixels and uses a partly reconstructed
palette, so it does not establish game rendering or a playable boot. See
`analysis/viewport-present-adapter.md` for provenance and remaining limits.

## Resource-backed static-frame compositor — 2026-10-27

The translated selected compositor now reads RIGHT, TOP, LEFT and BOTTOM shape
files through GEMDOS. Falcon030 4 MB Hatari matches 316,428 DOS bytes, including
the entire back buffer and recorded present calls; changing a scratch RIGHT
file makes the comparison fail. The pre-compose state remains captured and
present remains a logging stub. This fixture does not establish a continuous
boot or an integrated display path; see `analysis/resource-compositor.md`.

## Selected compositor-to-screen path — 2026-10-27

The resource-backed 4 MB Falcon compositor fixture now routes its four
observed present calls through the target viewport-copy adapter. After explicit
cross-capture checks of the complete back buffer, viewport records and screen
continuity, Hatari matches the compositor and all four complete DOS screen
snapshots. The initial states are captured and the full original present and
cursor path is substituted. See `analysis/resource-compositor.md`.

## Selected resource-compositor-to-Videl path — 2026-10-27

The resource-backed compositor fixture now sends all four selected viewport
copies to active Videl in 4 MB RGB and VGA Hatari runs. The indexed DOS screens
and four independently encoded planar frames match; Videl base and supplied
palette registers also match. A fresh separate DOS palette capture covers every
index used by these screens. Captured initial state, substituted present/cursor
logic, timing and continuous boot remain open; see
`analysis/resource-compositor.md`.

The selected RGB and VGA fixtures also run target graphics startup in a scratch arena
and use its generated descriptor and viewport records with a target back
buffer. Captured initial pixels and other state remain fixture inputs; this
does not establish continuous boot.

## CAMPMAP-backed compositor input — 2026-10-27

A direct DOS trace identifies the full-screen `CAMPMAP.SHP` draw before the
selected compositor. Its complete in-memory file matches the shipped asset,
and the translated Falcon draw matches the DOS output even from a cleared
buffer. Connected RGB and VGA Hatari fixtures now generate that background,
apply 258 later DOS-derived pixel changes and match the compositor, four
indexed screens and planar outputs. Those 258 changes, remaining captured
state and continuous boot are still open; see `analysis/resource-compositor.md`.

The remaining 258 pixels are now directly traced to a selected flag shape draw.
The connected RGB and VGA Falcon fixtures read both campaign and flag shapes
and match the selected compositor and Videl witnesses without captured input
pixels. Flag viewport allocation and the surrounding startup remain open.
