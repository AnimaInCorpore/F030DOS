# Country dispatch and equipment availability — PARTIALLY RESOLVED

The next GAME001 prerequisite is measured on the unpatched executable
SHA-256 `115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86`.
The unchanged-disk Poland route `work/qemu_out/country-dispatch-20261026/route.json`
is CAPTURED with no problems and reaches the tactical screen. These are
observations of the two calls within `sub_00037216`, not a complete port of
`sub_00038FB1`, `sub_00038EC6`, or equipment initialization.

At `3771B`, the loader calls `sub_00038FB1` for side 0 then side 1 with EDX=0;
`37720` is the corresponding return boundary. The callee stores the selected
pointer from `F22C+side*4` at `178FC`, traverses up to five interleaved country
bytes at `1DD68+slot*2+side` until zero, maps each through `1067B`, then visits
12 word lists addressed through `F23C+group*48+list*4`, each terminated by
`FFFF`. For each word it calls `sub_00038EC6`. The latter updates byte +40 in
the 50-byte equipment row at `179B0+index*50`. With the observed zero dialog
flag, the dialog path is not taken. Bounds, malformed lists, other flags and
other countries have not been proved safe or equivalent.

The selected run visits one country per side: country 8/group 4 and country
16/group 3, with 115 and 25 distinct equipment rows respectively. The capture
retains the complete terminated lists, pointer values, full before/after rows,
date inputs and hashes in `tests/fixtures/dos-country-dispatch.json`. All 140
rows change only at +40; all other changed bytes in the captured arena occur
at or above `32D90`, in the stack area, and are not attributed to game state.
The entry/exit snapshots are whole arena files in the cited local route. The
pointer at `178FC` happens to be unchanged across each call in this run; that
is not evidence the assignment is redundant.

Static reading of `sub_00038EC6` indicates date normalization and comparisons
against equipment bytes +46, +47 and +48. For the captured date bytes
`01 09 27`, which need no normalization, the independently checked rule is:
write 0 if `year*12+month` is below `row[47]*12+row[46]`; otherwise write 2 if
year exceeds `row[48]`, or 1. All 140 DOS row outputs agree. This witness
covers neither normalization nor signed/overflow edges, return values, other
memory, or the dialog branch. It is not a supported implementation contract.

```text
work/venv/bin/python work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd --out work/qemu_out/country-dispatch-new --script work/routes/poland-layers.json --seconds 120 --time-scale 1.3 --loader-state
python3 tools/collect-country-dispatch-fixtures.py work/qemu_out/country-dispatch-20261026/route.json > tests/fixtures/dos-country-dispatch.json
python3 tests/country-dispatch-witness.py
```

Next capture the producer and lifetime of the country mapping and list pointers
and equipment rows, and obtain controlled DOS cases for `sub_00038EC6` including
normalization, boundaries, prior availability and return registers. The
connected GAME001 header/date/difficulty and outer-loader effects remain open.

## Follow-up: producer and date evidence — 2026-10-26

`sub_000370CE` and `sub_000382DC` have been identified and their output
reconstructions match the downstream DOS snapshot; see
[equipment/country producers](equipment-country-producers.md). The date helper
`sub_00038EC6` now has 18 controlled original-DOS cases, including normalization
and signed-byte boundaries; see its [function record](functions/sub_00038EC6.md).
Direct startup producer boundaries and target implementations remain open.

## Implemented selected no-dialog chain — 2026-10-26

The 18 controlled availability cases and both connected no-dialog calls now
match JS and native Falcon030 Hatari implementations. The latter compare the
captured game arena below `32D90` and EAX/EDX/EBX, excluding captured stack.
A host chain connects the startup equipment and country producers to both
calls while supplying only captured GAME001 country/date fields and selected
pointer. See [availability](functions/sub_00038EC6.md) and
[dispatcher](functions/sub_00038FB1.md) for interfaces and difference ledgers.
The header producer, input/timer integration, dialog path and gameplay remain
open; no supported full route is claimed.
