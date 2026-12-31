# F030PanzerGeneral — working rules

## Goal

Disassemble and understand the DOS *Panzer General* (1994) build well enough
to port its observable behaviour to an Atari Falcon030. The DOS executable and
captured execution remain the authority; no port is claimed until the runtime
model is grounded.

## Source and derived data

- `assets/` contains the supplied ZIP and floppy images. Never modify them.
- `game/` is the exact extracted/install tree and is derived.
- `work/` contains regenerable listings, DOS images, probes and scratch.
- `analysis/` contains measured facts and one document per format or runtime
  component. Record `RESOLVED`, `IDENTIFIED`, `PARTIALLY RESOLVED` or `TBD`.

## Disassembly rules

1. Verify the outer archive and preserve disk boundaries before extraction.
2. Keep the patch disk, patched executable and patched resources separate from
   the base distribution until their relationship is measured.
3. Establish the game executable from the launcher/install path, not a guessed
   filename or size.
4. Parse the executable container and relocations before widening code
   coverage.
5. Add indirect targets to `re/seeds.txt` only with evidence and a note in the
   relevant analysis document.
6. Treat a re-encodable byte range as encoding evidence, not automatically as
   code; guard proven data regions.
7. Run the original under the DOS oracle and compare observations with static
   analysis before naming game subsystems.

The shared method and technique ledger are authoritative:
`../../method/METHOD.md` and `analysis/cross-project.md`.

## Port policy

When porting starts, the hashed shipped DOS executable and captured execution
are the sole behavioural authority. Reassembly, decompiler output, browser
models and 68000 code are evidence or implementations; none may overrule DOS.
For every represented function, maintain the `METHOD.md` §4.2 function record,
including DOS identity/evidence, recovered contract and fixtures, implementation
symbols, and an explicit difference ledger. Unresolved differences are
`Unproven` and cannot enter a supported path.

Use the connected headless JavaScript replay as the reference gate
(`METHOD.md` §4.3a). Land its DOS-validated fixtures before or with each
supported native slice, and run the same contracts on the target. Optimize
within verified function or subsystem boundaries and retain source IDs,
observable state and side effects. A browser adapter, when in scope, uses
the same core and runner.

**The whole-program translation (`translate/`) is the owner's exception to the two
paragraphs above**: no function records and no JavaScript reference. Its gates are
the lockstep with the unchanged original (`translate/lock.py`, all routes), every
block from random states (`translate/blocks.py`, with `errors` after each change of
the test itself) and the Falcon beside the reference PC (`translate/compare.py`,
`mouse.py`, `hatari.py`). Run them after each change of the translator; a change of the
Falcon layer only needs the last. Details: `analysis/translation.md`.

## Cross-port documentation rule

When a change establishes a transferable technique, correction or workflow
lesson, update `../../method/gen_cross_project.py` in the same session and
regenerate the copies. Keep project-specific facts in `analysis/`.

