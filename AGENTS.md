# AGENTS.md

Working agreement for AI agents (and humans) in this repository. These rules
are mandatory.

## Repository layout

- Develop the ports in `games/<game>/`. The inventory records the commits
  imported from the former standalone repositories. Their backups preserve
  the prior histories and private working data.
- Develop the shared method, tools, and documentation in `method/`.
  Regenerate the port ledgers with `python3 method/gen_cross_project.py`.
- The build entry points stay as imported: the root `Makefile` supplies the
  toolchain locations (`F030ARCADE_ROOT`, `F29_ROOTS`, `VASM`, `VLINK`,
  `HATARI`, `TOS`) instead of rewriting the ports' paths.

## What may be committed

- Only paths that `docs/publication-inventory.json` lists as `candidate`, plus
  the files this copy owns (`README.md`, `AGENTS.md`, `Makefile`,
  `.gitignore`, `tools/`, `docs/`). Use
  `python3 tools/publication.py register <path> ...` for new files under
  `games/` and `method/`.
  `python3 tools/publication.py stage` indexes candidates and repository-owned
  paths. `make check` must pass before every commit.
- Never commit game media, disk or DOS installation images, data extracted,
  unpacked or converted from a game, string dumps, traces or captures of the
  original, disassembly or decompiler output of a game program, data tables
  copied from one, build products, vendor binaries or ROMs.
- A failed content screen can be overridden only with
  `tools/publication.py accept <path> "<evidence>"` after reviewing the file,
  and only with evidence that it is not game content (for example: "computed
  table, matches round(sin(2*pi*i/3600)*2^31)"). The acceptance is bound to the
  file's hash; a changed file is screened again. Location rules (game media,
  vendor trees) are never overridden.
- The checks are engineering controls, not a rights review. They do not make
  anything publishable on their own (see `docs/PUBLICATION.md`).

## Release and publication

- `make release VERSION=<v>` packs the Falcon programs and a `README.TXT`; no
  game data. A program that carries game content stops the release; pass
  `--allow-embedded` to `tools/release.py` only with the owner's approval.
- Keep the states in `tools/release.py` and the root `README.md` in step with
  each port's README.
- A release is `make release VERSION=<v>`, a `v<v>` tag and a GitHub release
  with the zip (README.md, Release). Run it with each game's files in place so
  the embedded-content check runs; `README.TXT` names any program it could not
  check (F29 in 0.1-preview).
- Creating a release or changing the repository's visibility needs the
  owner's explicit approval each time.

## Tools and emulator

- The toolchain and emulator come from `../F030Arcade/third_party` (vasm,
  vlink, ASM56000, the TOS images, the patched Hatari). Use only the patched
  Hatari for runs, screenshots and measurements, and name the Hatari build
  beside every throughput figure; keep emulator timing apart from real-Falcon
  measurements.
- Read each port's own `AGENTS.md` before working in the port. The shared
  guidelines in `method/METHOD.md` include the headless JavaScript replay
  and native fixture gates in §4.3a.
