# Map layer tables and allocation initialization

Status: PARTIALLY RESOLVED, 2026-10-23. Executed evidence for the selected
unpatched no-sound Poland route; successful boot contracts match JS/native.
This closes the identified producers at function boundaries, not complete boot,
CRT internals, failure handling, or a playable route.

Authority: PANZER.EXE SHA-256
`115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86`.
Function inventory: `work/re/functions.txt`. Producers are `sub_00038817`
(table resource) and `sub_00038C91` (map storage); `sub_00012A82` calls them
at vaddr 1394C and 13977. Between them it sets CC90=68 and CC8E=51.
`sub_00037E75` later overwrites the dimensions for Poland (17,15) and loads
into these already allocated arrays. Pointer identity is retained.

## Resource and executable sources

Boot opens `..\dat\tacmap.tgf`. Sixteen paired `sub_00066170` reads concatenate
exactly to all 1,348 pristine bytes of `game/DAT/TACMAP.TGF`. The resource hash
is retained in `tests/fixtures/dos-table-init.json`; no guessed parser fields
or generated expectations supply this comparison.

| File offsets | Measured consumption |
|---|---|
| 0..1 | 9 definitions, stored at 21BF and BA84[21B9] |
| 1..2 | byte at CCB4 (2); downstream meaning remains open |
| 2..4 | little-endian count 39 |
| 4..628 | 39 records of eight words; allocated/read/freed here, not decoded |
| 628..643 | fifteen per-definition flags, copied to CC92 |
| 643..943 | fifteen 20-byte label slots, copied with sub_00060907 to CA54 |
| 943..958 | fifteen element-width bytes, copied to CCA1 |
| 958..1036 | 39 words for layer 0; temporary table freed |
| 1036..1348 | eight successive 39-byte tables for layers 1..8 |

Selector defaults do **not** come from object-2 offset 2708F. The raw immediate
at instruction 38828 has an LE fixup at 38829 to **object 1, offset 2708F**.
It resolves to runtime 1A408F; shipped file bytes are at 7F333
(582A4 + 2708F). The live 15 bytes equal those shipped bytes:
`00 01 00 01 00 00 01 01 01 00 00 00 00 00 00`.
The probe captures the relocated source operand and live bytes. An initial
inspection at object-2 offset 2708F read zeros; that was the wrong object,
not evidence for an alternative selector table. JS/native consume the captured
read-only source as an explicit fixture input; production must load it from
the player's identified executable rather than embed game tables.

`sub_00038817` fills all 240 BA94 ordering bytes with FF, copies those defaults
to 21C0, then appends nine definitions to the initially zero byte at 21BE.
The routine does not clear 21BE itself. BA94[21B9*15+i] records each appended
layer. Nonzero CC92 flags and widths 1/2 trigger a zeroed count+1 allocation
and a count-element read. Nonzero selectors retain its pointer in CBEC;
zero selectors free it. Five byte tables remain (layers 1,3,6,7,8); direct
layer tables 0,2,4,5 are temporary and freed. The spare element remains zero.
Other configurations and malformed labels/counts remain Unproven.

## Map storage producer

`sub_00038C91` clears CBA0's 15 dword slots and both BE04/BE44 arrays of 16
dwords. It traverses the current BA94 order for byte[21BE] layers, allocating
only selector-zero layers of width 1/2. The selected dimensions allocate
3,588 cells per layer: layer 0 uses two bytes, layers 2/4/5 one byte each.
It then allocates two further word surfaces, storing their pointers at 17934
and CB84, and respectively BE44[21B9] and BE04[21B9]. These six allocations
are zeroed. It returns EAX=21B9*4 (4 here), **not the last allocated pointer**.
This follows the final table-index preparation and is confirmed by DOS.

The 215 count/selector/width/pointer bytes consumed by the objective builder
are byte-identical to these boot-produced outputs on the same DOS run.
`tests/table-producer-chain.mjs` checks this lineage. It is a capture-to-capture
dependency check, not a connected JS/native boot/gameplay claim.

## Capture, native boundaries and exclusions

Authoritative completed capture:
`work/qemu_out/objectives-20261023-3/route.json`, CAPTURED, no problems, unchanged
disk. Both producer boundaries are armed before boot with `-S`; candidate
runtime placement is accepted only when shipped entry/call/return bytes match
at the hit. Full object-2 snapshots, paired reads, allocator/free calls and
allocation extents are retained. Earlier runs 1/2 are exploratory evidence;
run 3 includes full nested objective calls and the temporary allocation extent.

Canonical fixtures: `dos-table-init.json` (two boot cases) and
`dos-objectives.json` (six cases). They retain source/disk/QEMU/probe/collector
hashes and the common route hash. Raw binary streams and zeroed allocations are
explicit target/test adapters; they do not supply decoded state. Tests check
all 39 non-fill adapter calls, path/read shapes/handles, allocation sizes,
free pointers, return EAX, table/global writes, and every live allocation byte.
The ordinary string-copy helpers are existing DOS-validated implementations.

A freed 624-byte temporary allocation is subdivided into later tables; the
13-byte gaps between the observed 40-byte payloads contain DOS allocator
metadata. Comparing the obsolete whole extent first failed at virtual 372821.
Do not make a port write copied heap bookkeeping to hide that difference.
The fixture explicitly lists transient allocation extents, excludes their
released bytes, and restores comparison for **every live requested payload**.
The native comparison excludes 689 bytes across the two sparse arenas;
3,361,847 game-owned/unchanged arena and register bytes compare. Native adapter
calls are strict replay of measured allocation identities; physical memory
placement is relocated as in the layer-reader contracts. Heap implementation,
CRT globals, stack locals and physical Falcon timing are outside this gate.

JS: `web/reference/table-init.mjs`. Native: `src/common/table-init.s`.
Native adapters: `src/target/falcon/table-fixture-adapters.s` (N/A harness).
Native result: `build/table-init-native-20261023-complete2/result.json`.
MC68000-restricted source, Falcon030 16 MHz/4 MB RGB, TOS 4.02, no DSP, Hatari.
No real-hardware or performance certification. Native cell multiplication is
scoped to maxima below FFFF; the measured 68/51 producer satisfies this.

```text
work/venv/bin/python work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd --out work/qemu_out/objectives-new --script work/routes/poland-layers.json --seconds 100 --objective-contracts
python3 tools/collect-table-init-fixtures.py work/qemu_out/objectives-new/route.json
python3 tools/collect-objective-fixtures.py work/qemu_out/objectives-new/route.json
node tests/table-init-reference.mjs
node tests/table-producer-chain.mjs
node tests/objectives-reference.mjs
python3 tools/check-native-layers.py --tables --out build/tables-native-new
python3 tools/check-native-layers.py --objectives --out build/objectives-native-new
```

Next: close GAME001 decoded-unit/name/equipment producers and input/timer
contracts before integrating a supported playable route. Table producer success
is no license to silently supply missing producer state or error behavior.

The 15 selector bytes at vaddr 3708F..3709E are now an explicit known-data
guard in `tools/re/disasm_le.py`; no indirect code seed was added. The guard
check is retained under `build/objective-data-guard/`.

2026-10-23 unit follow-up: selected decoded unit/name/finalization production
is now recorded in `unit-producers.md`; its earlier next-step text is historical.
Equipment/country and remaining outer-loader producers are still open.

## Resource-backed extended native fixture — 2026-10-26

The selected `sub_00038817` and `sub_00038C91` now run at the front of the
native startup-to-objectives/classes fixture. TACMAP.TGF is read through the
GEMDOS adapter; the selector defaults are checked against executable bytes.
The 21 measured allocation/free operations are enforced by a fixture-only
adapter which supplies their captured virtual identities and zeroes the
requested extents. The combined test matches all five live lookup payloads,
selected initialized globals, zeroed allocation tails, map arrays and later
objective/class outputs. A scratch change to TACMAP.TGF byte 1036 fails the
comparison. See `functions/sub_00037216.md` for the full chain and exclusions.
This does not establish a production heap or startup integration.

## Independent target allocation fixture — 2026-10-27

The selected resource-backed producer chain also runs with a 64 KiB target
arena allocator instead of allocation-call replay. Its DOS expectations are
relocated by a host-only pointer normalizer; 80,197 DOS-derived bytes and eight
target allocator metric bytes match on Falcon030 Hatari. See
`analysis/arena-allocator.md` for the comparison boundary, memory requirements,
negative checks and remaining Unproven production contracts.

The independent-arena fixture now obtains the selected 15 selector bytes through
an actual GEMDOS read from the shipped executable's file offset `7F333`, rather
than embedding the captured bytes. See `analysis/arena-allocator.md` for the
bounded adapter, authority check, negative witness and remaining limitations.

The selected native chain reads the table filename template from initialized
executable object-2 data as well as its selector bytes; fixture input overlays
are cleared for the loaded template. See `analysis/arena-allocator.md`.
