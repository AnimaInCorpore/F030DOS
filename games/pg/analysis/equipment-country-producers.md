# Equipment and country-table producers — PARTIALLY RESOLVED

The executable static code identifies `sub_000382DC` as an equipment table
producer and `sub_000370CE` as the country mapping/list pointer producer.
Their outputs were first checked at the entry to `sub_00037216` in the
unchanged-disk Poland route `work/qemu_out/country-dispatch-20261026/route.json`.
A subsequent direct entry/return capture is recorded below.
The executable SHA-256 is
`115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86`.

## Equipment

At `382EA..382F6`, `sub_000382DC` clears `57E4` bytes at object-2 offset
`179B0`. It constructs `\\dat\\panzequp.eqp` relative to the configured path,
opens it, reads a little-endian word count and reads that many 50-byte items
into the cleared array, then closes the stream. For each row, it sets +40 to 1
when unsigned byte +20 is greater than 10 and different from 15; otherwise it
leaves the byte as read. The installed `game/DAT/PANZEQUP.EQP` SHA-256 is
`139ff355d8c709a05a1b5401cdc93136b5e58c388fb450879d545285c437d645`.
It has count 425, exactly 21,250 row bytes, and no trailing bytes. Reconstructing
this selected success case matches all 22,500 table bytes in the DOS consumer
snapshot, including the cleared remainder. Its output SHA-256 is
`49043371b1ec68974343ab343bc4b778a11894f9c1b071695e496ea425137515`.

## Country data

`sub_000370CE` sets the 24 mapping bytes at `1067C..10693` to
`00050c00000006040d080b0002050003000a000700000109`. It walks a word stream at
`24A4`, writes each list start to the pointer table at `F23C`, advances over
words to the `FFFF` list terminator, and stops when the next list begins with
`FFFE`. Its inner index wraps after 12 pointers per group. In the selected DOS
snapshot there are 168 list pointers in 14 groups, and all point to the exact
list starts. The 1,240 bytes through the final `FFFE` match the executable's
initialized object-2 data. The pointer table is runtime data; its observed
pointers use object-2 base `1E0000` in this DOS run. Entries outside these
observed pointers and malformed streams are not covered.

The verification below checks executable/resource identity, snapshot digest,
complete table reconstruction, mapping, all list pointers and embedded stream
lineage. It does not prove startup call order, initial-state independence,
file error behavior, read/close side effects, registers or native target code.

```text
python3 tools/check-equipment-producer-witness.py work/qemu_out/country-dispatch-20261026/route.json
```

The downstream comparison alone does not establish a direct execution witness;
the subsequent capture below supplies that separate evidence.

## Direct startup boundaries — 2026-10-26

A fresh direct boot capture `work/qemu_out/startup-producers-20261026/route.json`
is CAPTURED, has no problems, leaves the disk unchanged, and reaches the
Poland tactical screen. It observes `sub_000382DC` entry and return first,
followed by `sub_000370CE` entry and return. The producer arguments, returns,
full object-2 arenas at all four boundaries, and the equipment producer's
fill/open/read/close call pairs are retained in
`tests/fixtures/dos-startup-producers.json`. The complete arenas are zlib
compressed and include stack and unrelated runtime changes; they are not
claimed as solely producer-owned effects.

For `sub_000382DC`, the original fills `57E4` bytes at DOS address `1F79B0`
with zero, opens `..\\dat\\panzequp.eqp`, reads one 2-byte count, reads 425
items of 50 bytes from the same stream and closes it successfully. The two
read outputs together equal the installed resource exactly. Replaying the
static post-processing on these captured read bytes matches all 22,500 bytes
at the direct function return. EBX, ECX, EDX, ESI, EDI, EBP and ESP equal the
entry values at return. Other object-2 bytes also changed during this function,
including string/CRT and runtime state; this capture does not ascribe each
change to an individual callee or rule out timer effects.

For `sub_000370CE`, the entry stream traverses to 168 `FFFF`-terminated lists
and a final `FFFE`. All 168 return pointers equal the corresponding entry
stream addresses and the 24 mapping bytes match the documented constants.
Outside the pointer table and mapping, no captured byte below `32D00` changed;
stack bytes above that boundary do change. The same preserved registers and
ESP match entry at return. These comparisons prove the selected successful
startup calls only, not error paths, alternative data, register semantics in
other machine states, or any target implementation.

```text
work/venv/bin/python work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd --out work/qemu_out/startup-producers-new --script work/routes/poland-layers.json --seconds 120 --time-scale 1.3 --startup-producers
python3 tools/collect-startup-producer-fixtures.py work/qemu_out/startup-producers-20261026/route.json > tests/fixtures/dos-startup-producers.json
```

The selected implementations and comparisons are described below. Failures
and short reads remain Unproven without independent DOS cases.

## Host and native selected paths

The direct fixtures now drive host implementations in
`web/reference/startup-producers.mjs` and common 68000 implementations in
`src/common/startup-producers.s`. The strict stream adapter replays the captured
successful raw I/O; no decoded equipment rows are supplied as a substitute.
The native comparison masks unrelated DOS CRT, stack and timer state and checks
23,282 bytes of selected game-owned output and return registers across two
cases on Falcon030 4 MB Hatari. Function identities, interfaces and difference
ledgers are in [sub_000382DC](functions/sub_000382DC.md) and
[sub_000370CE](functions/sub_000370CE.md). No integrated boot or error-path
claim follows.

```text
node tests/startup-producers-reference.mjs
python3 tools/prepare-startup-native-fixtures.py | cmp - tests/fixtures/dos-startup-native.json
python3 tools/check-native-layers.py --startup --out build/startup-producers-new
```

## Country stream on the target — 2026-10-27

The independent-arena Falcon chain reads the country word stream directly from
the selected executable through GEMDOS, then constructs the country tables.
The input fixture zeros the stream and compares all 1,240 loaded bytes against
the direct DOS capture; a scratch stream mutation fails the comparison. See
`analysis/arena-allocator.md` for the execution result and limitations.

The selected native chain reads the equipment filename template from the
identified executable, as described in `analysis/arena-allocator.md`, instead
of supplying its captured value in the fixture arena.

On 2026-10-27 the retained direct capture was recollected byte-for-byte and
the host producer and native-fixture generation checks were rerun successfully.
The direct capture remains a single successful startup route; it does not cover
file failures or alternative country streams.
