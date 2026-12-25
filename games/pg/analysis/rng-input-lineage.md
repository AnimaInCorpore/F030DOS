# RNG boot and input-poll lineage — PARTIALLY RESOLVED

Selected executable SHA-256
`115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86`.
A boot-armed DOS probe on the unchanged-disk Poland route
`work/qemu_out/rng-boot-20261026/route.json` captures the first ten
`sub_0006337B` entry/return pairs, their caller instructions and complete
registers. The run is CAPTURED, reaches the tactical screen and reports no
problems. `tests/fixtures/dos-rng-lineage.json` retains the observations and
checkpoint identities.

The LE initialized object-2 bytes at offset `74F0` are `01 00 00 00`. The
first observed call enters with that exact value; all ten measured calls
form a continuous chain under the recovered LCG and return its observed
15-bit result. Six first calls are from vaddr `46EBD` in `sub_00046E7D`,
which samples input state through `sub_00049C59`; four are from `46E0D` in
`sub_00046DD5`, which polls the keyboard. Both caller bodies execute the RNG
call unconditionally along these observed entries. The boot probe also kept a
breakpoint on `sub_0006339F` throughout the route and observed no call to that
entry. This does not exclude another writer, an alternative RNG invocation,
or unobserved paths, and the first ten calls alone do not establish the full
boot ordering.

Because the LCG multiplier is 1 modulo 4 and the increment is odd, it has a
full 2^32 period. The collector calculates an **equivalent** transition
distance from initial value 1, not a measured call count. For this run the
main-menu, scenario-menu and briefing snapshots have distances 7,884,132,
8,210,773 and 8,990,023; the class entry equals the briefing seed and its
exit is 33 transitions later. The numeric distances can depend on emulation
speed and user timing. Do not set the Falcon seed from elapsed wall time or
skip input polls to reproduce one captured seed: the timing, callback and
complete random-call ordering remain separate required contracts.

The prior screenshot-only Go-Explore pilot shows a practical consequence:
episode 0 returned to the same coarse screenshot cell while its RNG state
changed from `8C246A75` to `E5E4ADF9` (249,788 equivalent transitions). Thus
screen equality did not preserve even this known piece of game state; neither
the distance nor the image alone establishes semantic equivalence. The
RNG-aware archive uses the full seed in addition to the coarse screenshot key.
This distinguishes these states but may create many cells and does not prove
that the remaining game state is equivalent.

```text
work/venv/bin/python work/drive_menu.py --hdd work/qemu_out/pg-merged.hdd --out work/qemu_out/rng-boot-new --script work/routes/poland-layers.json --seconds 120 --time-scale 1.3 --rng-boot --loader-state
python3 tools/collect-rng-lineage.py work/qemu_out/rng-boot-20261026/route.json | cmp - tests/fixtures/dos-rng-lineage.json
python3 tools/analyze-go-explore-rng.py work/qemu_out/go-explore-pilot-20261026-final/archive.json
```

Next capture input polling and timer ordering at the DOS route's consumer
boundaries, implement the corresponding target semantics, and compare seed
transitions under replayed input. A continuous boot and Go-Explore replay on
the Falcon remain open.

## Direct no-key polling witness — 2026-10-26

Eight connected boot calls to `sub_00046DD5` now retain the keyboard-check and
RNG boundaries in order. Each observed check returns zero, advances the RNG
once and returns EAX=0. The scoped branch matches JS and native, including a
Hatari run using GEMDOS `Cconis` for actual no-key status. Key-present handling
was initially unimplemented; the two bounded follow-up witnesses below now
cover Space and Left. See [the function record](functions/sub_00046DD5.md).

## Key-present calls — 2026-10-26

Connected DOS captures now establish a Space poll and a Left-arrow zero-prefix
extended poll, each followed by exactly one RNG transition. A live Hatari
fixture sends those IKBD events through GEMDOS and obtains the same returned
values and captured seed transitions. This is only a two-key mapping witness;
see [sub_00046DD5](functions/sub_00046DD5.md) for timing and scope limits.
