# Resource-backed static-frame compositor

Status: PARTIALLY RESOLVED. The shipped unpatched PANZER.EXE SHA-256 is
`115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86`.
The direct DOS `sub_00014BF6` witness in `tests/fixtures/dos-compose.json`
contains four observed shape calls and a complete 640×480 back buffer before
and after composition. The captured headers identify `game/DAT/RIGHT.SHP`,
`TOP.SHP`, `LEFT.SHP`, and `BOTTOM.SHP`. The fixture generator verifies each
captured header and available in-file sprite prefix against the corresponding
original resource before constructing its input. Three prior 128 KiB capture
windows include bytes beyond the ends of their files; those extra captured
bytes are not treated as file contents.

The translated compositor and shape routines run in Falcon030 Hatari with
4 MB RAM, using `src/target/falcon/compose-resource-fixture.s`. This fixture
opens, reads the exact file length, and closes each of the four files through
GEMDOS into its observed DOS virtual address. It still supplies the captured
pre-compose back buffer, arena windows and image addresses. The comparison
matches 316,428 bytes: 307,200 back-buffer pixels, 9,216 bytes in three arena
windows and 12 bytes of present-call log/count. A scratch RIGHT.SHP with byte
`100` flipped causes one output-byte mismatch; no supplied asset or derived
game file was changed. Source SHA-256s and tool identities are in the result
record.

The `sub_000481AB` present boundary is still a logging stub; the separate
viewport-to-Videl test is not called by this compositor fixture. The test has
one connected DOS witness, not a continuous Falcon boot or game. Fixed RAM
ranges and DOS virtual pointer placement are fixture-only, and a 4 MB emulator
pass does not establish a production memory layout or physical-hardware budget.
Resource loader error behavior, input, palette changes, timing, unobserved shape
branches and real display integration remain Unproven. The raw files replace
captured shape payloads, not the original game's full shape-loading producer.

```text
work/venv/bin/python tools/check-native-compose-resources.py --out build/compose-resources-new
```

## Selected compositor-to-screen path — 2026-10-27

The compositor and present fixtures came from separate DOS runs. Before joining
them, `tools/check-native-compose-present.py` verifies the complete compositor
back buffer equals the original back buffer at each of the first four present
entries, all four viewport records and the descriptor match, the call order is
4/3/2/1, and the original screen before each later call equals the preceding
screen after it. It independently checks that each recorded driver call is a
1:1 copy of its viewport to the matching screen coordinates. These comparisons
prove this selected cross-capture lineage, not equivalence of unrelated state.

The 4 MB Falcon030 fixture now invokes `pg_present_viewport` at the four
compositor present boundaries instead of only logging them. The original four
shape resources are read through GEMDOS, the pre-compose back buffer and the
first present-entry screen remain captured inputs, and the screen is a target
chunky buffer. For each boundary, the fixture temporarily normalizes the DOS
bitmap pointer for the target adapter and restores it afterward. Hatari matches
316,428 compositor bytes and four complete DOS screen snapshots (1,228,800
bytes); the separately written final screen also matches the fourth snapshot.
A scratch RIGHT.SHP mutation changes one compositor byte and one pixel in
each of the four screen snapshots. The full
`sub_000481AB`/`sub_0004A485` cursor and driver path is substituted, the
separate Videl fixture is not invoked, and interrupt safety of the temporary
pointer change is Unproven. This remains a mixed-capture selected fixture, not
continuous boot, physical display output or gameplay.

```text
work/venv/bin/python tools/check-native-compose-present.py --out build/compose-present-new
```

## Selected compositor-to-Videl path — 2026-10-27

A fresh unchanged-disk DOS route `present-palette-20261027` captured eight
present-entry indexed framebuffers and simultaneous QEMU RGB screendumps. The
collector validates each image and framebuffer extent, the screenshot hashes,
the 4/3/2/1 call sequence repeated twice, and a consistent index-to-color
mapping across the captures. `tests/fixtures/dos-present-palette.json` records
109 observed indices and source hashes. All 109 indices used across the four
selected composed screens occur in this palette evidence; the other 147
palette entries are unproven and are supplied as zero. The palette observation
is a further DOS run, separate from the compositor and present witnesses.

The resource-backed 4 MB Falcon030 fixture now converts the target chunky screen
into its active Videl buffer after each of the four viewport copies. RGB and VGA
Hatari runs match 316,428 compositor bytes, four complete DOS indexed screens
(1,228,800 bytes) and four 307,200-byte planar buffers against independent host
conversions. The final XBIOS physical base matches the Videl base registers;
all 256 Videl palette slots match the supplied table after six-bit truncation.
This does not claim that synthetic unused entries reproduce DOS, or that the
palette was identical at every point in the other two captures. Changing byte
`100` in a scratch RIGHT.SHP changes one indexed screen pixel and one planar
byte in each of the four frames.

The target fixture starts from captured pre-compose state and screen, reads
shapes through GEMDOS, substitutes the selected present-copy boundary, and
converts the full screen after each copy. It leaves the active display for
debugger inspection; the Videl adapter's separate restoration tests are not
repeated in this combined fixture. Full original present/cursor behavior,
intermediate timing, palette transitions, real-time performance, physical
hardware and continuous game boot remain Unproven.

```text
python3 tools/collect-present-palette.py work/qemu_out/present-palette-20261027/route.json | cmp - tests/fixtures/dos-present-palette.json
work/venv/bin/python tools/check-native-compose-videl.py --out build/compose-videl-rgb-new --monitor rgb
work/venv/bin/python tools/check-native-compose-videl.py --out build/compose-videl-vga-new --monitor vga
```

## Target-produced graphics state — 2026-10-27

In further selected RGB and VGA Hatari fixtures, target graphics startup runs in a
scratch arena and supplies bitmap 0's descriptor, five viewport records and
four selector globals to the captured pre-compose arena. The compositor uses
the target's allocated back-buffer storage, initially populated with the DOS
captured pixels. The four shape files are read through GEMDOS. The resulting
316,428 compositor bytes, four DOS indexed screens and four planar frames match
their selected witnesses. The descriptor temporarily switches between the
target physical address and the logical address used by the present adapter;
it is normalized to the DOS address for the final comparison.

The fixture generator poisons all 124 selected descriptor, viewport and
selector bytes in its captured input windows before target startup replaces
them. This checks that those fields do not depend on their captured values;
the other pre-compose state and the initial pixels still come from DOS.

This is a mixed-capture fixture: other object state, the initial pixels and
screen, and the observed palette remain inputs. Scratch startup followed by
copying selected fields does not establish original boot ordering, interrupt
safety, full present/cursor behavior, timing, or physical hardware behavior.

```text
work/venv/bin/python tools/check-native-compose-startup-videl.py --out build/compose-startup-videl-rgb-new --monitor rgb
work/venv/bin/python tools/check-native-compose-startup-videl.py --out build/compose-startup-videl-vga-new --monitor vga
```

## Direct caller capture — 2026-10-27

The unchanged-disk `compose-caller-20261027` DOS route records two calls to
the compositor. Their return addresses correspond to calls at `163AE` and
`14BAA`, respectively, and both present in order 4/3/2/1. The first call's
307,200-byte pre-compose bitmap matches the existing selected compositor
fixture byte-for-byte (SHA-256
`becafd9c63acbe03d2d7751978635f20bfd4a4f33127fc637145d41150b5d65d`).
The checker verifies the route and executable identities and the encoded call
targets. Static code immediately before the first call includes calls to
`sub_0004736D`; their individual pixel effects and the complete producer of
the pre-compose bitmap are not established by this capture.

```text
python3 tools/check-compose-caller.py
```

The follow-up unchanged-disk `compose-lineage-20261027` route captures the
full back buffer at twelve selected instruction boundaries between `1611D`
and `163AE`. Its `163AE` bitmap matches the compositor-entry bitmap and the
existing fixture. All 307,200 bytes are already identical at `1611D` and
remain identical at `163AE`. Five observed individual call/return pairs in
that interval also leave the back buffer unchanged. This does not imply that
those calls had no effects on other bitmaps or game state. The missing back
buffer producer therefore precedes this observed interval.

In the subsequent `compose-lineage-earlier-20261027` unchanged-disk route,
25 boundaries include the entry to `sub_00015857`. Its entire bitmap matches
the bitmap at `163AE`; the captured stack-frame relationship links that entry
to the later `1611D` observation. Eleven paired calls also leave that bitmap
unchanged at their boundaries. Equality at these points does not rule out
intermediate writes or effects on other state. The producer must be sought
before this observed function entry.

The fresh `compose-lineage-caller-20261027` route also captures the entry
stack. Its return address identifies the actual direct caller as `14078`;
the checker verifies the shipped call instruction targets `15857`. The full
entry bitmap again matches `163AE`. Earlier setup calls near `1404F..1406D`
are candidates for subsequent measurement, not yet established producers.
In `compose-lineage-upstream-20261027`, the complete bitmap at `14063`,
immediately before a call to `sub_0002AB08`, also matches the compositor
entry, and the `14063`/`14068` call boundaries match each other. The probe was
armed at the briefing checkpoint, so it did not observe the earlier setup
calls at `1404F` and `1405E` in that run.

Arming at the earlier `poland_selected` checkpoint captures both sides of
those calls in `compose-lineage-setup-20261027`. The scenario loader call at
`1404F` changes no back-buffer pixels. The call at `1405E` to `sub_00053283`
changes 306,983 pixels; its return bitmap is byte-identical to the later
compositor entry. This identifies the interval to investigate, not the exact
writer or all resource dependencies. See `functions/sub_00053283.md`.

```text
python3 tools/check-compose-lineage.py work/qemu_out/compose-lineage-20261027/route.json
python3 tools/check-compose-lineage.py work/qemu_out/compose-lineage-earlier-20261027/route.json
python3 tools/check-compose-lineage.py work/qemu_out/compose-lineage-caller-20261027/route.json
python3 tools/check-compose-lineage.py work/qemu_out/compose-lineage-upstream-20261027/route.json
python3 tools/check-compose-lineage.py work/qemu_out/compose-lineage-setup-20261027/route.json
```

## CAMPMAP source draw — 2026-10-27

The directly observed `5349F` call draws index 0 of `CAMPMAP.SHP` at (0,0)
through `sub_00058AB4` into the full 640×480 back-buffer viewport. In the
unchanged-disk `compose-lineage-resource-20261027` route, all 146,648 bytes
of the in-memory shape equal the installed file (SHA-256
`6fb0c62756e36e2207cf9859b680c7b79fd4ad4e61f799ee4b57b9fd4e93b518`).
This draw changes 306,983 pixels, and its immediate return bitmap differs
from the caller's later function-return bitmap in 258 pixels. Those later
differences and the complete effects of `sub_00053283` remain Unproven.

The translated shape routine in `src/target/falcon/campmap-fixture.s` reads
the original file via GEMDOS and matches all 307,200 bytes of the DOS
post-draw bitmap on Falcon030 4 MB Hatari. Both captured pre-draw pixels and
an independently cleared buffer produce the same expected output for this
selected call. The fixture does not compare the original return registers,
timing or other state and does not establish general shape behavior.

```text
python3 tools/check-compose-lineage.py work/qemu_out/compose-lineage-resource-20261027/route.json
work/venv/bin/python tools/check-native-campmap.py --out build/campmap-captured-new
work/venv/bin/python tools/check-native-campmap.py --out build/campmap-zero-new --zero-input
```

The connected RGB and VGA compositor fixtures now use this target draw after
target graphics startup. They read CAMPMAP and the four frame shapes through
GEMDOS, apply the 258 observed later pixel changes as explicit sparse fixture
input, and run the translated compositor through the selected target present
adapter to active Videl. Both compare 316,428 compositor bytes, four complete
DOS indexed screens and four planar frames. The former 307,200-byte captured
pre-compose bitmap is no longer supplied; the input includes 258 pixel values
and their offsets instead. Other object state, initial screen and palette
remain captured inputs. The 258 changes, original present/cursor behavior,
timing, interrupts and continuous game boot remain Unproven.

```text
work/venv/bin/python tools/check-native-compose-campmap-videl.py --out build/compose-campmap-rgb-new --monitor rgb
work/venv/bin/python tools/check-native-compose-campmap-videl.py --out build/compose-campmap-vga-new --monitor vga
```

## Replacing the 258-pixel seam — 2026-10-27

The unchanged-disk `compose-residual-shape-20261027` route watches pixel
(350,133) and records its write in the original row-copy routine, with the
caller returning to `53706`. The full-bitmap capture around the original
`53701` call to `sub_00058AB4` shows that this single draw changes exactly the
258 residual pixels and produces the later function-return bitmap byte for
byte. It uses a temporary clip `(340,127,360,140)`, sprite index 15 and
position `(-20,-36)`. The 144 captured header/table bytes and the 87-byte
selected sprite match the installed `FLAGS.SHP`; other file bytes were not
directly compared with DOS memory.

The selected connected 4 MB Falcon030 fixture now draws CAMPMAP and the flag
from shipped resources through GEMDOS before the four frame shapes, instead
of supplying either a full captured pre-compose bitmap or the 258-pixel patch.
RGB and VGA Hatari match 316,428 compositor bytes, four complete DOS indexed
screens and four independently encoded planar frames, along with the tested
Videl base and supplied palette. The flag clip and arguments are fixture
constants derived from this one DOS call; the original viewport allocation,
remaining captured object and initial screen state, present/cursor behavior,
palette timing and continuous boot remain Unproven.

```text
python3 tools/check-compose-lineage.py work/qemu_out/compose-residual-shape-20261027/route.json
python3 tools/check-compose-pixel-writer.py work/qemu_out/compose-residual-shape-20261027/route.json
work/venv/bin/python tools/check-native-compose-campaign-videl.py --out build/compose-campaign-rgb-new --monitor rgb
work/venv/bin/python tools/check-native-compose-campaign-videl.py --out build/compose-campaign-vga-new --monitor vga
```

