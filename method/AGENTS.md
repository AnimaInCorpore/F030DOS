# Shared method agent guide

`method/` in F030DOS is the development home for shared policy and tools.
`METHOD.md` governs the DOS ports under `games/`. Read the relevant method
sections before changing policy or applying it to a port. Use
`DEPENDENCIES.md` for shared dependency ownership.

## Route-scoped analysis

For each slice, preserve the recovered DOS function inventory but prioritize
deep analysis by the active route's transitive dependency closure
(`METHOD.md` §0.1–§0.3). The inventory is an accountability map, not a demand to
finish whole-game analysis before delivering a slice. Do not exclude a path
because one trace missed it; tie exclusions to the selected build and
configuration, and close every dependency that can execute in supported scope.

## Executable reference

Follow `METHOD.md` §4.3a. Use the pinned source executable and captured
execution to recover contracts. Validate a connected headless JavaScript
replay against that evidence, then run the same fixtures on each declared
native target. For the DOS family the shipped DOS build is authoritative.

Optimize native code at verified function or subsystem boundaries. Keep
widths, flags, byte order, rounding and ordering explicit where the source
exposes them. Record mappings through inlining or fusion and keep native
hardware checks separate. Browser presentation is required for projects that
declare browser support and uses the same JavaScript core and runner.

## Ground-truth function IDs

Every ported function uses its canonical DOS function name as the shared ID
across records, JavaScript/m68k annotations, route manifests and fixtures
(`METHOD.md` §4.2). For stripped code, use the established disassembly symbol
tied to the hashed build and verified entry. Implementation names are aliases;
target-only adapters are explicitly N/A and must not acquire invented DOS IDs.

## Shared policy propagation

Edit canonical policy in `METHOD.md`. Put the transferable rule in
`gen_cross_project.py`, then regenerate the master and all child ledgers with
`python3 gen_cross_project.py`. Do not edit generated copies directly.
Run `python3 gen_cross_project.py --check` after propagation. Preserve existing
work and each port's local scope; shared reference policy does not change its
minimum hardware target or claim its implementation verified.
