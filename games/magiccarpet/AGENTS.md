# F030MagicCarpet — working rules

## Goal

Disassemble and understand the DOS game *Magic Carpet* (Bullfrog Productions,
1994; Magic Carpet Plus distribution, 1995) well enough to port its observable
behaviour to an Atari Falcon030. A part is ported once its functions are recovered and recorded; the
rest stays reverse engineering.

## Source and derived data

- `assets/Magic_Carpet_Plus_1995.zip` is the supplied source archive. Never
  modify it.
- `game/` is an exact, reproducible archive extraction and remains a pristine
  reference tree.
- `work/` contains regenerable listings, DOS images, probes and scratch.
- `analysis/` contains measured facts and one document per format or runtime
  component. Record `RESOLVED`, `IDENTIFIED`, `PARTIALLY RESOLVED` or `TBD`.

## Disassembly rules

1. Parse the MZ header and all six MZ relocations before widening code
   coverage.
2. Keep the 16-bit MZ loader image (`0x60..0x2992`) separate from the appended
   Watcom LE payload (`0x2998..EOF`). Do not feed the LE payload to a 16-bit
   decoder or assume that its file offset is its protected-mode address.
3. Treat `CARPET.EXE`, `HIDDEN.EXE` and `SELECT.EXE` as separate linked
   variants. Use `CARPET.EXE` as the primary target; compare the other two
   only when a difference is measured.
4. Add indirect targets to `re/seeds.txt` only with evidence and a note in the
   relevant analysis document.
5. A re-encodable byte range is evidence of encoding, not automatically
   evidence that the range is code; guard proven data and LE tables.
6. Run the original under the DOS oracle and compare observations with static
   analysis before naming game subsystems.

The shared method and technique ledger are authoritative:
`../../method/METHOD.md` and `analysis/cross-project.md`.

## Mandatory function-level port policy

When porting starts, the hashed shipped DOS executable and its captured
execution are the sole behavioural authority. Reassembly, decompiler output,
a recovered source tree, the JavaScript reference, and 68000 code are evidence or
implementations; none may overrule DOS. For every function represented in
browser or target code, maintain the `METHOD.md` §4.2 function record: DOS
identity and evidence, recovered contract and fixtures, JavaScript/target symbols,
and an explicit difference ledger against DOS. Record and prove even “no
difference”; an unresolved difference is `Unproven` and cannot enter a
supported path.

Use the connected headless JavaScript replay as the reference gate
(`METHOD.md` §4.3a). Land its DOS-validated fixtures before or with each
supported native slice, and run the same contracts on the target. Optimize
within verified function or subsystem boundaries and retain source IDs,
observable state and side effects. A browser adapter, when in scope, uses
the same core and runner.

## Implementation-source links

Every JavaScript/browser and 68000/m68k function source that implements or exposes a recovered DOS function must carry an adjacent comment or docstring linking to the durable function record and naming the disassembled DOS function symbol plus canonical range/entry (for example, `DOS: FUN_0000_1234; record: <stable-function-record>`). Use the same stable function ID in both implementation sources; a separate map or file-level comment is not enough. Code with no DOS counterpart must say `N/A - platform replacement` or `Target artefact` at the definition.


## Current next steps

As of 2026-12-31. The port's first slice is the player's flight in a level started with
`-custom -level N` (`analysis/functions/flight.md`); its target is the 1994 CD's `CARPET.EXE`, which
DOSBox Staging runs with a mouse. The second is what stands on the ground (`analysis/functions/sprites.md`), standing still so far. After a change to
`src/`, `jsCarpet/flight.mjs` or `bench/`, run `make -C bench check-flight` and `make -C bench check` for levels 1, 2, 5 and 9.

1. The things: `MC94_1:2dce0` and the handlers it calls, first what levels 1 and 2 need, each with a recording as in
   `tools/record_flight.py`. `LAND.DAT` has the things as they stand at the level's start.
2. The films inside the pictures (`sprites.md#3be50`): memory is nearly full, all steps would take 0.8 to 1 MB.
3. What is open in the flight's records: being pulled, damage, death, and the rate of ticks.
4. The route from the menus into a level, which `-custom` skips. The mouse driver that stopped the QEMU runs
   is no obstacle in DOSBox.
5. Kept from 2026-10-10: the LE map and fixups of the Plus build are resolved; demand loading and the
   meaning of one internal fixup are not. Do not reintroduce guessed flat origins.

## Cross-port documentation rule

When a change or investigation establishes a confirmed finding, correction,
tool/workflow lesson, or other fact that can help more than this repository,
update the authoritative shared documentation in the same session and
regenerate any derived copies. Always do this; do not leave transferable
findings only in chat, code, or generated output. Keep project-specific details
in the local canonical document and upstream the reusable rule with its
evidence, scope, and status.
