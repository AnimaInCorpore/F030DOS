# AGENTS.md — Descent

Read [README.md](README.md) and [FEASIBILITY.md](FEASIBILITY.md) first. The root
[AGENTS.md](../../AGENTS.md) and its publication rules apply.

- **Never publish** anything from `assets/` or `build/`: disc image, released source, level data,
  pictures, videos and recorded flights all come from the game. Do not copy further passages of the
  released source into this directory; `logic/prepare.py` changes the player's own copy.
- **Replacements must give the original's answers.** `logic/walls.c` and `logic/rays.c` are checked
  against the original's functions question by question, and the Falcon against the PC after every
  step. A faster version that differs in one bit is a fault, not a trade-off.
- **Pictures:** `make -C bench check` after every change to `bench.s`, `dsp.asm` or `convert.py`.
  When a texture was shaded must not show in any pixel. Check the played flights, too
  (`run.py --check --disk ../build/fight/4_all`): the calm fly-through has hidden faults.
- **Flight demo:** `make -C flight check` after every change in `flight/`, or to `convert.py` or
  `refrender.py`. `FLIGHT.TOS` must stay free of game data; everything of the game is in `FLIGHT.DAT`.
- **Quality stays:** the owner wants speed without a loss of picture quality.
- **Figures** go into `FEASIBILITY.md` with what they leave out. They are Hatari's; keep them apart
  from any measurement on a real Falcon.
- The drawing loops must fit the 68030's 256-byte instruction cache; an assertion in `bench.s` stops
  the build. The sizes in `bench.s` (`PATH_BYTES`, `LIGHT_BYTES`) are known to `tools/light.py`, too.
