# F030Underworld2 — Ultima Underworld II for Atari Falcon030

Reverse-engineering and porting workspace for the selected DOS *Ultima
Underworld II* build. DOS execution decides behaviour.

## Current status — 2026-12-29

**The whole game runs on the Falcon in Hatari**, from the logos to the ending, with music and effects:
the original program is translated from 286 to MC68030 code and compared with the original
step by step ([record](analysis/translation.md)). It needs the files of an installed game under
`work/extracted`, F030Arcade's tools and F030OPL2 beside this repository:

```text
python translate/falcon.py play
```

The main quest was played through by script from a new game to the ending, beside the DOS original without a difference and
in Hatari ([record](analysis/translation.md), `quest.py`). Its beginning, down to the first other world, was also played on foot, with nothing but keys and mouse (`afoot.py`).

**On a real Falcon** nobody has tried it. `python translate/falcon.py build` makes the folder `build/falcon/game/C`,
14 MB. Copy all of it into a folder on the Falcon's hard disk and start `UW2F030.PRG` there. It wants TOS 4, 4 MB with 3.7 million bytes of them free
(no MultiTOS), and an RGB or VGA monitor. What only a real machine can show: whether faces have
black bars or wrong stripes (the DSP was late), whether the music keeps its tempo while you turn, how dark the
dungeon looks, and how long loading a level takes.

Keys and mouse are those of the PC. It takes a Falcon with 4 MB. The 3D view has DOS's full resolution and its best
detail; the DSP draws the textured faces, beside the music. It makes 6 to 12 views a second in three quarters of the game's places (median 7.2) and 3 to 4
in the widest rooms: near what the original does on a 386DX at 33 MHz. Going to another level takes 8 to 10 seconds
([figures](analysis/translation.md#speed); Hatari 2.6.1-devel, commit bb1c5b80, and 86Box). It has not run on a real Falcon. The program is made on the player's computer and
cannot be published: it is derived from `UW2.EXE`.

**By hand, the opening:** logos, title sequence, both intro scenes, main menu with
keyboard and mouse, credits. Every call, palette and picture was compared with recordings of the DOS
game ([record](analysis/functions/opening.md)). Create Character leads back to the menu; music
and a run on a real Falcon are missing:

```text
python work/falcon_opening.py play
```

Older parts, as reviewed 2026-10-10: a canvas-only browser intro/display slice and a separately
assembled, Hatari-verified Falcon RGB565 presentation seam. The seam's complete
128,000-byte page matches its host fixture; this is not equality with an original
DOS game frame or proof of physical VIDEL scanout.

Browser keyboard events stop at the emulated BIOS INT 16h queue. Character creation and
the game loop are not ported by hand, and the browser has no playable 3D game.
[falcon/](falcon/README.md) is an experiment outside the port: a walk with keyboard and
mouse through a level's 3D view in Hatari, with its items, creatures, furniture and doors, but
with placeholder movement and no game in it.

The executable rebuilds byte-identically with a whole-file classification audit;
standard GR archives and several other asset families have exact rebuild
evidence. The original DOS route reaches character creation and gameplay.
Semantic function/VM recovery and connected menu/gameplay contracts remain open.

[PORTING.md](PORTING.md) owns the roadmap, fixture commands and fidelity
boundaries. [AGENTS.md](AGENTS.md) owns detailed findings; the shared
[method](../../method/METHOD.md) governs new slices. This status review did
not rerun the original or target captures. Generated game assets and emulator
outputs are not new source changes.
