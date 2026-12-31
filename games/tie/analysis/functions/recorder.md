# The flight recorder, and the way from state to state

Written 2026-12-31. DOS image and addresses as in [film.md](film.md): `Z_TIE__.EXE`, link addresses. The whole game on the
Falcon runs this code translated ([translation.md](../translation.md)); nothing here is written anew but the view.

**Status: PARTIALLY RESOLVED.** Resolved: when it records, how the desk is reached, its files' names, its keys, how it
draws. TBD: what the files hold.

## Recorder

Inside a flight `C` starts and stops the camera; only then is there something to see afterwards.

| Step | Where |
|---|---|
| The flight ends (`Q`, or by itself) with a film | `0x55F7A` asks "Do you want to view your flight recorder film (Y/N)?" and waits for Y or N |
| Y | `0x47CF4`, the desk |
| Film room, state 140 | lists the saved films; one of them leads to state 290 |
| State 290 | `0x55A60(1)`, the flight's function with 1: the desk with that film. Without `start.rpy` the program ends itself ("missing: start.rpy") |

**Files**, in the program's folder: `start.rpy`, `savegame.rpy`, `input.spl` are the flight being recorded; saving at
the desk makes `NAME.clp`.

**Desk.** `[0xEB6C4]` is not 0 while it is there; the map sets it too. Keys, as on the buttons: `R` rewind, `P` play, `A` advance,
`S` save, `E` exit, `F` follow or free, `T` track, `C` camera.

With `[0xEB6C4]` set a picture has no instruments, and it differs in what belongs to the cockpit:

- `0x56270` draws by `0x56574` alone, without `0x3FB04` after it. So the picture is ready when `0x56574` returns.
- The target's little frame (`0x603EC`) is left out.
- The object that the camera sits in is drawn.

**Falcon:** `view.s` (`view_ready`), `sprites.s` (`fl_pointer`). **Difference:** none. Two errors were found here by
`translate/picture.py` with `WHAT=desk`: such a picture came up to an eighth of a second late, and had the target's frame.

## States

`0x672D5` is the game: a loop over `[0xD2F48]`, the number of the next state, which a click on a door stores (`0x9F15C`). Whoever stores
another number there goes anywhere, which is how `translate/states.py` visits every room, talk and film.

- States that are only a film have an entry in the table at `0xD0C02`; the state after it is in `0xD0CB0`.
- `[0xFB3F6]` is the pilot's battle. It is −1 without one; states 390 and 400 to 411 then read through a wild pointer. Nobody gets there without a battle.
- A mission whose file is missing makes the game ask for the CD and wait for a key (`0x226D0`, `0x8E681`).

## Goals without goals

RESOLVED, an error of the original. `0x2AD90` shows the mission's goals. It keeps the list's height less one line in di; a flight without goals,
as the training (`TRAIN.TIE`), has 0 − 9 = −9 there. "Down" may then move the list one line *below* its place, and the next "up" moves it by
−9 lines: `0x4D250` takes that for 65,527 lines and calls `memmove` (`0x8FA8C`) with a length of −20,904,640 bytes, unsigned nearly 4 GB. The program is lost.

**Falcon:** such a list does not move (`translate/natives.py`, `MEND`). **Difference:** this crash.
