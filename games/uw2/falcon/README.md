# Walking through Underworld II's levels on a Falcon

An experiment beside the port, not a part of it, and not the game: a level with its
items, creatures, furniture and doors, steered with keyboard and mouse. Target artefact:
nothing here has a DOS counterpart, and none of it may enter the supported port path.

**Placeholders, not the original's rules:** speed and turning, the walker's size, one
step of height to climb, falling, all keys, the mouse, looking up and down, the lens and height of the eye, light, the
ceiling's texture (entry 15 of the level's list). Keys go straight to the walk, not through
the DOS input contract. What is solid and how high comes from the game's `COMOBJ.DAT`, how
close one gets does not; creatures are narrower than there, for they stand still and would
close corridors. Every door opens, locked or not, from 1.5 tiles away, and a leaf swings through
the walker. The eye ducks under low ceilings.

**Missing:** creatures only move their limbs, nothing can be taken or used but doors, no
traps, no water that is not floor, no panel, no sound, no game. Ghosts, hanging ice and the
shadows under creatures show in flat purple; the original probably blends those colours.

| Key | |
|---|---|
| Up, down, W, S | walk |
| Left, right, Q, E | turn |
| Mouse | turn, look up and down |
| A, D, comma, full stop | step aside |
| Space, mouse button | open or close the door ahead |
| Left shift | run |
| Esc | back to the desktop |

```
python -B build.py walk --play                        the castle; builds it if it is not there
python -B build.py ice --level 24 --play              another slot of LEV.ARK
python -B build.py castle-full --size 256x240 --play --full   the largest picture, Hatari in full screen
python -B build.py small --tables --memory 4 --play   for 4 MB
python -B build.py p0 --path 160 --check              a test along a fixed way
python -B build.py k0 --keys 160 --steps 16 --check   and one with keys from a list
python -B build.py m0 --keys 160 --look --check       with mouse moves as well
python -B build.py v0 --things 60 --check             pictures of things, doors in all positions
python -B build.py g0 --keys 160 --door 0 --check     into a closed door, open it, go through
python -B build.py a0 --keys 220 --at 20 --check      against something solid
python -B build.py e0 --path 160 --empty --run        the tiles alone
```

`--play` starts a program that is already there as it is. `--clock 32` gives Hatari a
68030 twice as fast as a Falcon's. F11 switches between window and full screen, AltGr+M
frees the mouse, AltGr+Q ends Hatari. `--mouse 0.5` builds a program that turns twice as
far with the mouse as the usual 0.25 degrees a step.

On the castle's test way it makes 18.6 pictures a second at 176x112 in Hatari and 7.5 at
256x240, in front of crowded rooms fewer; the figures are in
[falcon-3d.md](../../uw/analysis/falcon-3d.md). It has never run on a real Falcon.

| File | |
|---|---|
| `walk.s` | the 68030's part: motion, which tiles show, their corners and triangles |
| `walk_things.s` | the same for what stands in the tiles, and the doors |
| `walk_dsp.inc` | the DSP takes new corners and triangles for every picture, some see-through |
| `level.py` | tiles, textures and tables from the local game files (`work/extracted`) |
| `objects.py` | items, creatures, models and doors from the local game files |
| `things.py` | cuts and sorts them into a tree for each tile |
| `check.py` | compares every picture of a test with rays through the level, and the way with the walls |
| `build.py` | builds, runs and checks |

The renderer comes from [Underworld I's experiment](../../uw/falcon/README.md), which
also says what has to be installed. The output goes to `games/uw2/build/falcon`. It
holds game data: never commit or publish it.
