# DOS Go-Explore pilot — PARTIALLY RESOLVED

The goal is to use Go-Explore input paths to test the Falcon port against the
shipped DOS executable. This pilot runs **only the DOS oracle**. There is no
connected playable Falcon route yet, and these results are not Falcon tests or
claims of game coverage.

`work/go_explore.py` boots the hashed unpatched executable using the recorded
no-sound menu inputs and a private qcow2 overlay backed by the source raw HDD.
It archives coarse 16x12 quantized RGB screenshot cells, picks among the least
visited cells, restores the chosen named QEMU `savevm` snapshot, then explores
two seeded input actions. Every return checks the stopped object-2 memory,
framebuffer and screenshot against the snapshot observation; every archived
cell, including an unselected final cell, receives an additional restore audit.
The archive records action kinds, timing parameters, source cell, parent
input timeline, observations, tool/build hashes and disk identity. The source
HDD hash is checked after QEMU stops. Snapshot overlay and images remain in
regenerable `work/qemu_out/`; they are not modifications to supplied assets.

Run `work/qemu_out/go-explore-pilot-20261026-final/archive.json` is CAPTURED:
seed 11, eight episodes, three coarse cells, three audited restores, and an
unchanged source disk. The initial coarse fingerprint matches the earlier
Poland-route main-menu checkpoint. `qemu-img info` confirms all three named
snapshots persist in the overlay. The first interrupted pilot is not evidence;
the second exploratory pilot was superseded by this run with explicit action
timing metadata and an audit of every saved snapshot.

The cell representation is a deliberately lossy image fingerprint: cursor,
animation or palette differences may split cells, and different semantic
states may merge. Three cells therefore do not mean three distinct game
states, and this run does not show new executed-code coverage. Screen and
object-2 hash equality is a bounded restore check, not a proof that all guest
RAM, devices or disk contents match. Exploration time uses host wall-clock
sleeps, so the stored paths are candidates rather than verified deterministic
replays. No execution-coverage plugin was enabled in this pilot.

```text
python3 work/go_explore.py --hdd work/qemu_out/pg-merged.hdd --out work/qemu_out/go-explore-new --episodes 8 --seed 11
python3 tools/check-go-explore-archive.py work/qemu_out/go-explore-pilot-20261026-final/archive.json
```

Next verify a fresh-boot replay of each archived timeline, introduce a
meaningful game-state/coverage cell and per-cell execution coverage, and replay
verified paths on the Falcon once its startup/input route exists. Keep
observed DOS outcomes as authority; do not infer port behavior from screenshots.

## RNG-aware cells — 2026-10-26

The screenshot-only pilot actually merged different future-relevant states:
episode 0's coarse screen key matched its source while the DOS LCG seed
changed. `tools/analyze-go-explore-rng.py` verifies the object-2 capture hashes
and reports each episode's equivalent LCG distance. These are mathematical
distances, not proven observed call counts. The separately captured first ten
boot RNG calls originate in keyboard/input polling; see
[rng-input-lineage.md](rng-input-lineage.md).

The explorer's current cell key combines the quantized screen fingerprint
with the exact four-byte seed. Run
`work/qemu_out/go-explore-rng-aware-20261026/archive.json` retained nine such
cells for eight episodes and restored every snapshot with matching screen,
framebuffer and object-2 hashes; only three coarse screen fingerprints were
present. Exact seed identity prevents that observed merge but grows the
archive rapidly and still omits other state. The initial strict least-visited
selection followed a single newly-created chain; the explorer now uses
inverse-visit weighted selection so older cells retain a chance of selection.
No statement about semantic coverage or deterministic fresh-boot replay
follows from these counts. This remains DOS exploration, not a Falcon test.

The weighted follow-up
`work/qemu_out/go-explore-rng-aware-20261026-weighted/archive.json` completed
eight episodes from six source cells, retaining nine seed-aware cells and two
coarse screen fingerprints. All nine restore audits passed and the source disk
remained unchanged. This shows the selection revisited older cells in this
small run; it is not evidence of broader gameplay coverage. Run the archive
checker and RNG analyzer with that path to reproduce the audit summary.

## Fresh-boot timeline audit — 2026-10-27

`work/replay_go_explore.py` starts a new QEMU guest from a private overlay,
checks executable and source-disk identity, replays the archive's startup keys
and a selected cell's actions with their recorded wall-clock delays, and records
observations at the initial and destination checkpoints. It never loads a VM
snapshot. The audit records the tool, QEMU and archive hashes and verifies that
the source disk remains unchanged. It reproduces the original pilot's timing
scheme, including recorded action settle times; intervening snapshot capture
and restore timing is not reconstructed. This is an audit of this wall-clock
replay procedure, not a proof that every possible replay strategy fails.

For `cell001` in the weighted RNG-aware archive, both checkpoints had matching
coarse screen, full screenshot and framebuffer hashes. At the initial checkpoint
DOS seed bytes were `b305037b` in the archive and `e5381d55` in the fresh run;
at the destination they were `a10f42ec` and `210a42f5`. The object-2 hashes and
seed-aware cell keys also differed at both checkpoints. The audit completed with
`DIFFERENT`, and the source disk hash stayed unchanged. Matching visible output
therefore does not establish reproducible game state or Falcon equivalence. The
observed divergence is consistent with the measured timing-dependent RNG poll
lineage, but this audit alone does not identify the exact first divergence.

```text
python3 work/replay_go_explore.py --archive work/qemu_out/go-explore-rng-aware-20261026-weighted/archive.json --hdd work/qemu_out/pg-merged.hdd --cell cell001 --out work/qemu_out/go-explore-fresh-replay-new
```

Further work needs a clock/input synchronization or an execution-based replay
contract, and a direct check of the earliest differing state. Do not classify
this wall-clock path as deterministically replayable based on its screenshot.

### Object-state differences

The retained object-2 captures can narrow the checkpoint differences, though
not their first occurrence. `tools/compare-go-explore-replay.py` verifies both
raw capture hashes against the archive and audit, then emits all differing
byte ranges. At the initial checkpoint 43 of 209,472 bytes differ; at the
destination 38 differ. The original timer dword at object offset `21BA`
(see `analysis/executable.md` and `functions/sub_00049DD7.md`) is respectively
2834 versus 2838 and 2901 versus 2905: the fresh run is four ticks ahead at
both observations. The seed dword at `74F0` also differs at both checkpoints.
Other changed offsets are retained as raw ranges in the generated report and
have not been attributed. Correlation with the timer does not prove which
change caused the seed divergence, and no intermediate snapshots exist for
this pair of runs. A deliberately altered scratch capture was rejected by the
hash check.

```text
python3 tools/compare-go-explore-replay.py work/qemu_out/go-explore-rng-aware-20261026-weighted/archive.json work/qemu_out/go-explore-fresh-replay-20261027/audit.json > work/qemu_out/go-explore-fresh-replay-20261027/object-diff.json
```
