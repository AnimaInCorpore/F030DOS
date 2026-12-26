# Walking through Underworld II's levels on a Falcon

An experiment beside the port, not a part of it, and not the game: a level's floors,
walls and ceilings, steered with the keyboard. Target artefact: nothing here has a DOS
counterpart, and none of it may enter the supported port path.

**Placeholders, not the original's rules:** speed and turning, the walker's size, one
step of height to climb, falling, all keys, the lens and height of the eye, light, the
ceiling's texture (entry 15 of the level's list). Keys go straight to the walk, not through
the DOS input contract. Missing: doors, objects, creatures, water that is not floor,
the panel, sound, everything else.

| Key | |
|---|---|
| Up, down, W, S | walk |
| Left, right, Q, E | turn |
| A, D, comma, full stop | step aside |
| Left shift | run |
| Esc | back to the desktop |

```
python -B build.py walk --play                        the castle; builds it if it is not there
python -B build.py ice --level 24 --play              another slot of LEV.ARK
python -B build.py castle-full --size 256x240 --play --full   the largest picture, Hatari in full screen
python -B build.py small --tables --memory 4 --play   for 4 MB
python -B build.py p0 --path 160 --check              a test along a fixed way
python -B build.py k0 --keys 160 --steps 16 --check   and one with keys from a list
```

`--play` starts a program that is already there as it is. `--clock 32` gives Hatari a
68030 twice as fast as a Falcon's. F11 switches between window and full screen.

On the castle's test way it makes 22 pictures a second at 176x112 in Hatari and 8.3 at
256x240; the figures are in [falcon-3d.md](../../uw/analysis/falcon-3d.md). It has never run on a
real Falcon.

| File | |
|---|---|
| `walk.s` | the 68030's part: motion, which tiles show, their corners and triangles |
| `walk_dsp.inc` | the DSP takes new corners and triangles for every picture |
| `level.py` | tiles, textures and tables from the local game files (`work/extracted`) |
| `check.py` | compares every picture of a test with rays through the level, and the way with the walls |
| `build.py` | builds, runs and checks |

The renderer comes from [Underworld I's experiment](../../uw/falcon/README.md), which
also says what has to be installed. The output goes to `games/uw2/build/falcon`. It
holds game data: never commit or publish it.
