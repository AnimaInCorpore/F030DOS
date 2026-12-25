# Falcon fixture arena allocator

Status: PARTIALLY RESOLVED. This is a target-side allocation adapter for the
selected startup-to-objectives fixture, not a recovered DOS allocator contract.
`pg_pool_init` receives the physical arena address; the 64 KiB region at
arena offset 0x40000 is reserved for allocations represented by virtual
addresses starting at 0x220000. The adapter holds 32 allocation slots, rounds
new reservations to two bytes, clears requested bytes, and reuses the first
inactive slot large enough. Slots retain their capacity; there is no coalescing.
Invalid and repeated frees, empty or oversized requests and exhausted space
branch to the fixture error handler. These guards describe this adapter, not
observed DOS failure behavior.

The selected Falcon030 Hatari chain executes the actual table, equipment and
country producers and subsequent scenario, map, objective and class slices,
reading five shipped resources through GEMDOS. No captured allocation plan is
linked or consulted at target runtime. A host-only normalizer derives a mapping
from the captured DOS allocation sequence to the arena layout and relocates
identified pointer-bearing expectations and live allocation spans. Therefore
pointer identities are normalized, not byte-identical DOS addresses. The
comparison preserves the captured game bytes and checks 80,197 DOS-derived
bytes and eight additional target-only metric bytes. The selected execution
used 11 slots and reached a 33,076-byte high-water mark. Altering byte 1036 of
a scratch TACMAP.TGF makes the comparison fail.

The fixture combines captured boundary state, selector bytes and random seed;
it is not continuous startup. The reserved arena must not overlap other target
memory, and production layout, capacity, fragmentation, concurrent access,
error behavior and other allocation lifetimes remain Unproven. A standalone
Hatari check exercises reuse, live-block isolation and four adapter rejection
paths; its guards are not claims about the DOS CRT.

```text
python3 tools/prepare-arena-objectives-fixture.py | cmp - tests/fixtures/dos-arena-objectives-native.json
python3 tools/check-native-layers.py --arena-objectives-chain --out build/arena-objectives-new
python3 tools/check-arena-allocator.py --out build/arena-allocator-new
```

## Executable-sourced selectors — 2026-10-27

The independent-arena fixture now reads the 15 selector bytes directly from
`EXE/PANZER.EXE` with GEMDOS open, seek to file offset `7F333`, read and close.
The host checks the supplied project's original executable against the DOS
fixture authority and records the actual file copied to the isolated Hatari
run. The target reader itself neither authenticates the file nor parses LE
fixups; its hardcoded offset is supported only for the identified executable.
It reports errors through the fixture handler. This adapter is a target data
seam, not a claimed DOS function or complete production executable loader.

On Falcon030 Hatari the chain again matches 80,197 DOS-derived bytes and eight
target-only metrics. With byte `7F334` changed from 1 to 0 in a scratch copy,
the bounded chain fails without producing its output; this demonstrates use of
the file input but does not characterize DOS behavior for a modified executable.
No source asset was modified. Initial arena, seed and runtime executable identity
checking remain open.

```text
python3 tools/check-native-layers.py --arena-objectives-chain --out build/arena-exe-selectors-new
```

## Executable-sourced country stream — 2026-10-27

The selected chain also reads the original 1,240-byte country-list word stream
from executable offset `BD748` into object-2 offset `24A4` through GEMDOS.
The fixture generator checks the original binary's SHA-256 and confirms the
entire range against the directly captured startup input, then zeros that
range in the fixture's initial arena and retains the captured bytes as output
expectation. `tools/check-equipment-producer-witness.py` independently traces
this stream to initialized LE object-2 data. The table producer then traverses
the loaded stream and produces the captured country mappings and pointers.

Falcon030 Hatari matches 81,437 DOS-derived bytes and eight target-only metric
bytes, including the newly compared 1,240-byte stream. Altering its first byte
in a scratch executable causes a completed output comparison to fail. The
reader's hardcoded file offsets and lack of target-side authentication remain
explicit limitations; other captured initialization, seed and continuous boot
remain Unproven.

## Executable-sourced resource templates — 2026-10-27

The selected chain now obtains three initialized object-2 filename templates
from the identified executable through GEMDOS: scenario at `137C` (17 bytes),
equipment at `13B3` (18 bytes), and table at `1469` (16 bytes). The LE object-2
file base is `BB2A4`; the generator verifies each selected template against the
captured input and executable. The target reads one `BC620..BC71C` scratch
window and copies only those three slices into the arena, leaving intervening
runtime bytes alone. All overlapping fixture input spans are zeroed for these
slices, so no later captured overlay can restore them. The resulting template
bytes are compared to DOS evidence as output.

Falcon030 Hatari matches 81,488 DOS-derived bytes and eight target-only metric
bytes. Changing the equipment template in a scratch executable causes a
resource-open failure and no fixture output; this is target behavior for a
modified file, not a DOS error contract. The same target-side authentication,
file-layout, captured initial-state and continuous boot limitations apply.

## Reduction of captured runtime input — 2026-10-27

The selected chain's input generator now clears object-2 ranges
`3000..74EF`, `74F4..BA83`, `2A000..2FFFF` and `3006C..3323F` in every
fixture input span. This removes 23,172 nonzero bytes from the composed source
capture across 72,788 bytes, while retaining the separately captured 108-byte
loader frame and seed at `74F0..74F3`. The latter is essential: an initial
trial that also cleared the seed changed the recorded pre-class seed and final
RNG output, producing eight compared-byte mismatches. Restoring just that seed
returns the Falcon030 comparison to 81,488 DOS-derived bytes and eight
target-only metrics.

This is a selected-route sensitivity experiment, not proof that the cleared
state is unnecessary for other scenarios, real boot or unrepresented routines.
Substantial captured state remains in other ranges, and no seed-producing or
continuous boot path is claimed. The cleared areas are outside the explicitly
compared game-owned outputs except for the separately retained frame and seed;
this result must not be read as complete object-2 equivalence.

## Zero-initialized selected loader frame — 2026-10-27

The selected chain no longer supplies the captured 108-byte loader-frame input.
The fixture's arena clearing initializes its synthetic frame at `30000..3006B`
to zero; setup/header then fill the fields used by the represented downstream
slices. The four compared frame spans at offsets `48`, `54`, `58`, and `5C`
contain ten DOS-derived bytes in total. Falcon030 Hatari still matches all
81,488 DOS-derived bytes and eight target-only metrics. The separately captured
seed remains necessary. This supersedes the preceding section's statement that
the frame input is retained.

This establishes only the selected producer chain and checked outputs. The
synthetic frame is fixture memory, not the recovered DOS prologue or a complete
native loader stack; unobserved frame bytes, other paths, interrupts and whole
function register/flag behavior remain Unproven. Initial arena state outside
cleared regions and seed production remain captured seams.

## Additional executable-initialized inputs — 2026-10-27

The selected target fixture now reads three additional slices of initialized
object-2 data from the identified executable: the 16-byte ordinal suffix
strings at `C18`, the 15-byte scenario map filename template at `13A4`, and
512 bytes beginning at `2C13`, consumed by class assignment. The fixture
generator checks each slice against the captured input and executable, removes
all overlapping captured input copies, and adds the DOS-captured bytes to the
output comparison. The map template is copied from the existing scratch window;
the other two ranges use GEMDOS seeks and exact-length reads. Adjacent state is
not loaded from the executable. Their meaning and use outside the selected
scenario remain Unproven.

Falcon030 Hatari matches 82,029 DOS-derived bytes and eight target-only metrics.
Changing the first suffix byte in a scratch executable causes a completed
comparison to fail. The target reader remains tied to this executable's file
layout and does not authenticate it; the other captured initial state and seed
remain seams. This is not continuous boot or a full executable loader.

## Sparse selected input — 2026-10-27

The selected independent-arena fixture now starts from zeroed memory and 92
explicit captured input bytes in 14 slices, plus a one-byte zero sentinel used
to size the arena. The previous full captured arena and other input overlays
are no longer emitted into the native fixture. The remaining slices include the
four-byte seed at `74F0`, scenario `28EED`, viewport row `28EE8`, layer index
`21B9`, both path prefixes, country-dispatch pointer-state bytes, and several
geometry, string-tail and other state bytes whose producers remain unresolved.
These are retained captured seams, not defaults for a supported boot.

The 120-byte geometry definition table at `21D6` is now read through GEMDOS
from executable file offset `BD47A`; its bytes are checked against the captured
input and included in the output comparison. The selected Falcon030 run matches
82,149 DOS-derived bytes and eight target-only metrics. An earlier sparse trial
without geometry and pointer state differed at 24 compared bytes; after loading
the geometry table and retaining the country state, omitting viewport row
`28EE8` still changed five compared geometry bytes. Restoring that captured
row produced the passing result. Other inputs may be necessary even when their
absence did not affect these outputs; this is not a complete dependency proof,
full object-2 comparison, boot sequence, or support for alternative routes.

## Selected original startup stores — 2026-10-27

The native chain now executes two bounded aliases of original
`sub_00012A82` inline stores to initialize table slot `21B9` and words
`1DDA4/1DDA6`, instead of supplying those five bytes from captured input.
Their instruction bytes are checked against the shipped executable, and their
values match a hash-checked downstream DOS table-producer entry. The stores
are grouped in the fixture although the original executes intervening startup
work; other effects and timing are Unproven. See
`analysis/functions/sub_00012A82.md` for identity and difference ledger.

The fixture now has 87 captured input bytes plus its one-byte arena sentinel.
Falcon030 Hatari matches 82,150 DOS-derived bytes and eight target-only metrics.
The scenario selection byte, viewport row, seed, path prefixes and other
unresolved inputs remain captured, and no continuous startup is claimed.

## Selected startup viewport allocation — 2026-10-27

A fresh unchanged-disk DOS boot capture brackets the startup call to
`sub_0004806D` and its following store to `28EE8`. Bitmap 1 already exists;
viewport rows 0–5 are occupied, so the call creates row 6 and stores 6. The
new bounded native alias reproduces its selected state and return values:
Falcon030 Hatari compares 1,231 DOS state bytes plus 12 return-register bytes.
See `analysis/functions/sub_0004806D.md` and `sub_00047FA4.md` for evidence,
function contracts and differences.

The resource-backed chain now invokes this alias before loading the map rather
than injecting the viewport row. It matches 82,151 DOS-derived bytes plus eight
target-only metrics. To reproduce the earlier bitmap and viewport allocation
state it now supplies 132 captured input bytes (plus the arena sentinel), up
from 87; those allocations and an adjacent index from a later snapshot remain
explicit seams. The chain mixes captured boundaries and groups startup work;
it does not prove the actual native boot or bitmap allocator. Other branches,
input/timer behavior and Go-Explore Falcon testing remain open.

```text
python3 tools/collect-startup-viewport-fixture.py work/qemu_out/viewport-boot-20261027-2/route.json | cmp - tests/fixtures/dos-startup-viewport-native.json
python3 tools/check-native-layers.py --startup-viewport --out build/startup-viewport-new
python3 tools/prepare-arena-objectives-fixture.py | cmp - tests/fixtures/dos-arena-objectives-native.json
python3 tools/check-native-layers.py --arena-objectives-chain --out build/arena-viewport-chain-new
```

## Two selected viewport allocations — 2026-10-27

The direct `viewport-prefix-20261027` DOS boot capture brackets bitmap 1
creation, the first viewport call and return, and the second call and store.
It confirms bitmap 1's descriptor is created before the viewport calls;
rows 0–4 are occupied at the first call, which returns row 5 and stores it at
`CCB6`; the next returns row 6 and stores `28EE8`. Each call has a standalone
Falcon030 fixture comparing 1,231 DOS state bytes plus 12 register bytes.

The resource-backed target chain now runs both selected viewport calls from
captured bitmap 1 and five earlier occupied pointers. It matches 82,152
DOS-derived bytes and eight target-only metrics. It skips the original
intervening `sub_00048174` drawing call: the compared viewport and bitmap
descriptor tables agree in the snapshots around that call, but its other effects
are not represented. Bitmap 1 creation, its 555×426-byte backing allocation,
the first five viewport producers, full startup ordering and input remain open.
The chain still mixes captures and is not continuous boot.

```text
python3 tools/collect-startup-viewport-first-fixture.py work/qemu_out/viewport-prefix-20261027/route.json | cmp - tests/fixtures/dos-startup-viewport-first-native.json
python3 tools/check-native-layers.py --startup-viewport-first --out build/startup-viewport-first-new
python3 tools/check-native-layers.py --startup-viewport --out build/startup-viewport-second-new
python3 tools/prepare-arena-objectives-fixture.py | cmp - tests/fixtures/dos-arena-objectives-native.json
python3 tools/check-native-layers.py --arena-objectives-chain --out build/arena-two-viewports-new
```

## Selected map-view bitmap creation — 2026-10-27

The fresh DOS prefix capture brackets the startup bitmap creation with inputs
20/20/574/445 and returned index 1. The selected native chain now creates the
555×426 map-view bitmap, clears a distinct 236,430-byte target backing buffer,
writes its descriptor, bounds, owner and caller index, and then runs both
selected viewport allocations. Its DOS pixel address `277E90` is compared as
target virtual address `230000`; `pg_bitmap_address` maps that virtual range to
the actual target buffer. This is a bounded representation, not DOS pointer
identity or a general allocator. The buffer lies outside the table arena.

The standalone Falcon030 check compares 1,111 selected state bytes (four
normalized pointer bytes) and 12 returned register bytes; a target-only check
scans the entire buffer for zero and checks its translation endpoints. The
resource-backed chain matches 82,190 DOS-derived/normalized bytes plus eight
target-only metrics. The capture did not inspect the original allocation's
pixel contents. Bitmap 0 and the first five viewport records remain captured;
the intervening DOS drawing call, general allocation/free, physical memory
budget, target display integration and continuous boot remain Unproven. See
`analysis/functions/sub_0004772C.md`, `sub_00047878.md` and `sub_0005758D.md`.

```text
python3 tools/collect-startup-bitmap-fixture.py work/qemu_out/viewport-prefix-20261027/route.json | cmp - tests/fixtures/dos-startup-bitmap-native.json
python3 tools/check-native-layers.py --startup-bitmap --out build/startup-bitmap-new
python3 tools/prepare-arena-objectives-fixture.py | cmp - tests/fixtures/dos-arena-objectives-native.json
python3 tools/check-native-layers.py --arena-objectives-chain --out build/arena-bitmap-chain-new
```

## Selected back buffer and earlier viewports — 2026-10-27

The fresh `backbuffer-boot-20261027` DOS route directly captures first bitmap
creation, full viewport row 0 and four later strip calls returning rows 1–4.
The target combined graphics alias now initializes the record tables, creates
a 640×480 back buffer, and produces these five viewport records before the
selected map bitmap and its two viewports. It reserves a second 307,200-byte
physical buffer with target logical range `270000..2BAFFF`, separate from the
map bitmap and table pool. DOS pointer `21CB5D` is normalized to `270000`.
The standalone check compares 148 selected state bytes and no registers; a
target-only check scans the full back buffer for zero and verifies translation
endpoints. Original pixel contents are not compared.

The connected Falcon030 chain matches 82,333 DOS-derived/normalized bytes and
eight target-only metrics. It no longer injects bitmap 0 or the first five
viewport pointers. One later captured viewport-index byte is deliberately
applied after graphics setup as a fixture seam; it has no represented producer.
The fixture regroups selected startup calls and omits original display setup,
drawing and intervening work. It does not establish real boot, general heap or
framebuffer behavior, memory budget on physical hardware, or gameplay. See
`analysis/functions/sub_0001039E.md` and `sub_000476CD.md`.

```text
python3 tools/collect-backbuffer-fixture.py work/qemu_out/backbuffer-boot-20261027/route.json | cmp - tests/fixtures/dos-backbuffer-native.json
python3 tools/check-native-layers.py --backbuffer-boot --out build/backbuffer-boot-new
python3 tools/check-native-layers.py --startup-bitmap --out build/startup-bitmap-new
python3 tools/prepare-arena-objectives-fixture.py | cmp - tests/fixtures/dos-arena-objectives-native.json
python3 tools/check-native-layers.py --arena-objectives-chain --out build/arena-backbuffer-chain-new
```

## Selected viewport fill — 2026-10-27

A fresh unchanged-disk DOS boot capture brackets the zero-color viewport-5
fill and retains all 236,430 original bitmap bytes before and after. Both are
zero. Four restored, interrupt-masked private calls of the unchanged DOS body
provide nonzero interior, clipped, empty and whole-rectangle cases on an 8×7
bitmap; their pixel and register outputs match the native implementation in
Hatari (272 compared bytes). See `analysis/functions/sub_00048174.md` and
`sub_0005A948.md` for evidence and differences.

The resource-backed chain now executes the selected full-map zero fill between
its viewport allocations. It compares the captured DOS EAX/EDX results and
checks all 236,430 target pixels against the original all-zero output. Hatari
matches 82,341 DOS-derived/normalized state bytes plus eight target-only arena
metrics, in addition to that full pixel check. The source route captured an
already-zero bitmap, so the private cases are needed to demonstrate writes.
Other fills, display output, remaining startup inputs and continuous boot are
not established.

```text
python3 tools/collect-startup-fill-fixture.py work/qemu_out/startup-fill-private-20261027-2/route.json | cmp - tests/fixtures/dos-startup-fill-native.json
python3 tools/check-native-layers.py --startup-fill --out build/startup-fill-new
python3 tools/prepare-arena-objectives-fixture.py | cmp - tests/fixtures/dos-arena-objectives-native.json
python3 tools/check-native-layers.py --arena-objectives-chain --out build/arena-startup-fill-new
```
