# Decoded unit producers

Status: PARTIALLY RESOLVED, 2026-10-23. Selected Poland record production
matches original DOS in JavaScript and native 68000 code. The whole scenario
loader and playable game remain unsupported.

Authority is the unpatched PANZER.EXE SHA-256
`115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86`.
Keep the canonical function records separate:
[sub_0002A980](functions/sub_0002A980.md) owns the complete naming helper;
[sub_00037216](functions/sub_00037216.md) owns the explicitly bounded inline
unit-loop and finalizer aliases. No function or indirect seed was invented.

## Measured closure

A fresh unchanged-disk route reaches the tactical screen in
`work/qemu_out/unit-producers-20261023-4/route.json`: CAPTURED, no problems,
six expected scenario resource requests. Mode 2A66=0 and campaign flag 2B3F=0
exclude the optional sub_0003AF00 random call. The full sub_00037216 entry/exit,
all paired stream reads and string calls are captured alongside the unit probe.

- 45 naming cases: 22 real Poland calls plus 23 private calls. They establish
  ordinal selection, byte wrap, truncation, preserved bytes after NUL and full
  virtual pointer returns, including the stack-relative EDX.
- 32 finalizers: 22 real active records plus ten private active/reserve cases.
  They establish equipment attribute fallback, exact derived clears, campaign
  distinctions and wrapping counter decrements.
- One complete normal-scenario unit-loop witness: all 198 field reads equal
  the 308 pristine GAME001 bytes at file 139..447. Starting from the captured
  pre-loop state, both implementations produce all 22 complete unit records
  and the same counters; they also preserve every inactive record byte.
- All 19,600 unit-array bytes at the loop exit equal sub_0003AFF3's input on
  the same DOS run. The collector checks the class-entry snapshot hash and
  retains this consumer identity. Existing class/RNG contracts remain separate.
- GAME001's authored-coordinate array equals the captured 80-byte producer
  output at 11B3C. This verifies its raw source lineage; it does not port the
  preceding scenario-header code by implication.

## Capture safeguards and failed measurements

`work/probe_unit_producers.py` verifies shipped/runtime boundary bytes. It
checks record pointers against side/slot layout in the connected route and
records full caller registers. Connected post-read observations are at 378B7
and 37B58, after a read-only compare / register clear; the represented semantic
ranges still start at 378B3 and 37B56. Raw reads are independently paired by
the loader probe. Private inline calls start at the original range starts and
stop before the original loop branch; private names use the original RET.

Private experiments mask interrupts and restore every patched unit/equipment/
mode/counter byte, the private stack/frame/spills and original registers.
Private RAM F00000..F00500 is saved and restored in the 16 MB DOS machine.
The naming helper's virtual temporary is entry ESP-64 and is retained as an
input, so host/native stack addresses cannot accidentally supply expectations.

Runs 1..3 are failed capture experiments, not accepted fixture sources. The
first combined probe shared a read-return address with the stream collector;
the stream collector handled it first, losing the unit observation. The next
attempts exposed active string and read-return breakpoints interrupting private
calls. The final probe places connected observations after the read boundary
and suspends **all six interfering loader hooks**, restoring them before the
connected scenario resumes. These were harness stops, not evidence of a game
failure or grounds to fit a port to an incomplete capture.

## Verification and explicit boundaries

Canonical fixtures are `dos-unit-names.json`, `dos-unit-finalizers.json` and
`dos-unit-producer-chain.json`. All expected bytes originate in DOS. The
collector verifies the selected executable, unchanged disk, complete route,
raw resource bytes, entry/exit identities, register preservation for the naming
function and the downstream unit-consumer identity. Original resources remain
local and pristine.

JS and native symbols are recorded in the linked function records. Naming
compares full EAX/EDX/EBX plus whole sparse arenas. Inline aliases compare
complete arenas and documented game memory effects; they do not falsely claim
that a target function return reproduces arbitrary inline volatile registers.
The binary stream is a named test/target adapter, not fabricated decoded state.
The optional random producer is an unresolved external symbol; the native
harness fails if it executes.

Falcon030 16 MHz, 4 MB, RGB, TOS 4.02 Hatari, no DSP, `-m68000` common code:

| Contract | Cases | Compared bytes |
|---|---:|---:|
| Naming | 45 | 9,426,780 |
| Inline finalization | 32 | 6,703,104 |
| Complete selected unit loop | 1 | 209,472 |

Native source/tool/ROM/program/fixture hashes, assembler listings, linker maps,
comparison masks and outputs are in `build/unit-*-native-20261023-final/`.
These are isolated contract executables, not the game or a full memory budget.
No physical Falcon, complete boot, timing or performance claim follows.
The browser contract lab includes these cases and reports 204/204 results equal
DOS. The native checker also retains existing layer/table/objective modes.

```text
work/venv/bin/python work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd --out work/qemu_out/unit-producers-new --script work/routes/poland-layers.json --seconds 120 --time-scale 1.3 --unit-producers --loader-state
python3 tools/collect-unit-producer-fixtures.py work/qemu_out/unit-producers-new/route.json
node tests/unit-producers-reference.mjs
python3 tools/check-native-layers.py --unit-names --out build/unit-names-new
python3 tools/check-native-layers.py --unit-finalizers --out build/unit-finalizers-new
python3 tools/check-native-layers.py --unit-records --out build/unit-records-new
```

Next discriminating measurement: capture successful equipment/country-table
initialization and sub_00038FB1's no-dialog route, which supplies the state
immediately before the unit loop. Then close the remaining GAME001 header,
date/difficulty and outer-loader side effects. Input/timers are still required
before a playable route. Do not replace those producers with fixture values.
