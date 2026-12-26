# Underworld's 3D view on a Falcon, textures in perspective

An experiment, not a port and not playable: it plays walks through the game's levels that
were computed on the PC. Target artefact: nothing here has a DOS counterpart. The
original corrects perspective only sideways. That, the speeds and the errors are in
[falcon-3d.md](../analysis/falcon-3d.md): 19 to 23 pictures a second at 176x112
in Hatari; never run on a real Falcon.

The renderer is the PS1 player of F030TREX, taken from commit 66daa8f of a checkout
beside this repository at build time. The files here change it:

| File | |
|---|---|
| `persp_dsp.inc` | DSP routines: planes of 1/z, U/z, V/z and a division every 16 pixels. `rows` and `planes` follow F030TREX's own routines |
| `mkdsp.py` | puts them into F030TREX's `ps1_dsp.asm` |
| `draw_persp.s` | the 68030's span loop, in the place of F030TREX's `draw_film.s`, which it follows |
| `uwfilm.py` | makes the film from the local game files (`work/expanded/DATA`) |
| `check.py` | compares dumped pictures with the exact perspective |
| `build.py` | does all of it |

```
python -B build.py l1 --check
python -B build.py l3 --level 3 --start 53,39 --pictures 240 --set 5 --reach 11.5 --check
python -B build.py l5 --level 5 --start 46,11 --pictures 240 --set 5 --reach 11.5 --check
python -B build.py l8 --level 8 --start 39,53 --pictures 240 --reach 10.5 --check
python -B build.py l1t --tables --memory 4 --run
```

`--run` times the film in Hatari, `--check` also dumps and compares the pictures,
`--affine` builds F030TREX's renderer without the change. Set `DOSBOX`, and
`F030TREX`, `HATARI` and `TOS402` if they are not in the usual places.
F030TREX's `ssi_dma4.o` has to be built. The picture has to be less than 256
pixels wide.

The output goes to `games/uw/build/falcon`. It holds game data: never commit or
publish it.
