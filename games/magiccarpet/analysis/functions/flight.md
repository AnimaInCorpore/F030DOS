# The player's flight: function records

Slice: from the mouse and the arrow keys to the place the picture is drawn from, for the player on the
carpet, in a level started with `CARPET.EXE -custom -level N`. Written 2026-12-31.

| Status | Functions |
|---|---|
| **Verified** in JavaScript and on the 68030 (in Hatari) | `5590`, `2a8b0` (part), `2e080`, `30e70` (part), `2fc00` (without one part), `2fa40`, `0bc0`, `61e00`, `2e420`, `2e6b0`, `2e6e0`, `2e770`, `2e8a0`, `3cc33`, `3cd7a`, `0480` (one class), `1f6e0` (part) |
| **Identified**, not ported | `22e80`, `6660`, `7270`, `2dce0`, `302c0`, `2e1d0` |

## Identity

`CARPET.EXE` of the 1994 CD, 866,133 bytes, SHA-256
`536447866b0ea94c1214451fce12a582dc96a9da8f60828f0661ef4135f1cd4f`. Names are offsets in its code object
(LE object 1); in the file add `0x4a454`, in the recorded memory `0x1e9000`. The hashes are of the bytes in the
file, before relocation. `tools/check_records.py` compares them with the file.

| Function | Range | SHA-256 | What it does |
|---|---|---|---|
| `MC94_1:22e80` | `22e80-22f8b` | `a27a4972a9a9397466d16e38ef88012099efa9072a955c3b73e22e1dcc3fee2b` | a tick and its picture |
| `MC94_1:6660` | `6660-7270` | `2ef00abca6a134a64d51dfe953fdefa9cb117cb8385f30cadd50025b422a53e8` | input |
| `MC94_1:7270` | `7270-7c8f` | `2b8aec45c50ca5714d887aa9aecd1d60db6a85e9ddb15b50186f476bee4ab2fc` | keys to the command |
| `MC94_1:5590` | `5590-5685` | `1985e4e7ad9112eb35e23d8a63c151427c546e7abfdccbd50e2f756d3758b384` | mouse to the command |
| `MC94_1:2a8b0` | `2a8b0-2bb48` | `69f4a297cdf9d40dae15dcfeda91bb394f04ea84eb8d5af4a9cea38826d0d96d` | the players' commands |
| `MC94_1:2dce0` | `2dce0-2e072` | `73cb5b412b71a111381b18dc6e17f080fa5369f8ba640283aa829e54a0599b7f` | all things, one after the other |
| `MC94_1:302c0` | `302c0-309dd` | `2a430ad28f260bc75d8e4ad751fd7f4ffc34ad3e52c0721bc72cd394e168c8ec` | the player as one of them |
| `MC94_1:30e70` | `30e70-310e5` | `e502b7d68a0eb52854cc0c790ad79310f3ecc27ef27fa079eefe937f7d6ec36a` | wanted speeds |
| `MC94_1:2fc00` | `2fc00-3023e` | `3f9efec95233220f8554691fad150eaaf3674e0c1a7e8329cfdfc05cc01713cb` | the move |
| `MC94_1:2fa40` | `2fa40-2fbf1` | `a427044d8649ed4c4856286c94cd00b25fdde92ebb0f658a2333f3cd353b3192` | walls, lowest height |
| `MC94_1:480` | `480-530` | `9a49db8e454b1e10d4ac2b6a0e55d8f1e02df49e2d44d533bde313d8737be027` | class of a cell |
| `MC94_1:bc0` | `bc0-bd6` | `77090964f77ef1f010a933074691032c9e633bc82aaf9a17c98833b459d2ca37` | calls `61e00` |
| `MC94_1:61e00` | `61e00-61f08` | `4c5eda3ffb4126d8507ab91890e10d740d157e8b6cf43ba8c2c515f39aa42df5` | height of the ground |
| `MC94_1:2e1d0` | `2e1d0-2e212` | `cc5df071b0dec8214204698cb16ca583fac768b24ca249f89341be98346116c4` | puts a thing at a place |
| `MC94_1:2e420` | `2e420-2e4a9` | `4e2570757c3d05ea09cef67a70aa381720a7d4fbcdfcb1a860ea162e4f5f2419` | moves a place |
| `MC94_1:2e6b0` | `2e6b0-2e6d7` | `b56adfc3c5a9ab12345f128ba63a47b01f92e2c4fa91f29035ac24da0a0f8336` | direction to a place |
| `MC94_1:2e6e0` | `2e6e0-2e70f` | `b37533773cf9535d6db3a45af2a949bff0566b8059fec30065f271486c5d247c` | slope to a place |
| `MC94_1:2e770` | `2e770-2e7a0` | `0fb3fca06e64c4bb86057b695baa07aee3a10a61eba8582e64b7223947380a22` | angle between directions |
| `MC94_1:2e8a0` | `2e8a0-2e8e4` | `7098fc8bcca6d3258ce3180e903d192afe7c0510463530105ca55c0a37d72b9b` | distance |
| `MC94_1:3cc33` | `3cc33-3cd7a` | `b50d580ad86f877e5794e7cede962589db226b690a9f2ac2ba4a79d07e90c739` | arctangent |
| `MC94_1:3cd7a` | `3cd7a-3cdb0` | `f6eda47b1982cc6ec75721fa539705804bfdea6f6dcaa62976b4ae70888acc06` | square root |
| `MC94_1:2e080` | `2e080-2e1c9` | `922490eefb4ead416cb9939f42d1e23dc0548a2235a68845be1b7c406170b32d` | what the picture is drawn from |
| `MC94_1:1f6e0` | `1f6e0-1ff03` | `2c17103bbf2bad073b3d4772d3428d63c922d258011e38ecadc8af97cc5c9896` | the eye, then the landscape |

## Evidence

`tools/record_flight.py` starts the original in DOSBox Staging 0.83.1 and leads four of its calls through a small
recorder of its own. Before a tick this sets the mouse's place and the arrow keys from a list; it keeps the player's state before and after
`2a8b0`, `30e70` and `2fc00`. All else is the original at work.

| Recording | Ticks | Of them flown | What it has |
|---|---:|---:|---|
| `level1`, `level2`, `level5`, `level9` | 1,160 each | 1,073, 1,160, 1,160, 378 | all controls at random; pushes from others (1 and 9) |
| `level2walls` | 1,160 | 1,160 | the same, 15 % of the cells made into walls: 452 ticks into one, 287 along it |

Not flown: the player was dead (`302c0` does not call the move then). The counts differ a little from recording to recording,
as the game's own dangers do.

| Check (`make -C bench check-flight`) | Result, 2026-12-31 |
|---|---|
| JavaScript, function by function against DOS | 5,800 commands and views, 4,931 speeds and moves, 5,753 eyes: none differs |
| JavaScript on its own, only what others do to the player taken from the recording | none of 4,931 ticks differs; up to 1,160 in a row |
| 68030, the same two checks in Hatari | none differs |
| Models of the landscape and the things on it against 112 pictures of the original in flight | see [landscape.md](../landscape.md), [sprites.md](sprites.md) |

A tick of the 68030's takes 0.26 to 0.33 ms (Hatari 2.6.1-devel, F030Arcade's build, git `6754f703`; 16 MHz Falcon,
cycle-exact). Nothing has run on a physical Falcon.

The recordings hold data of the game and stay in `build/`; `make -C bench flights` makes them again.

## Units and state

Places are words, 256 a cell, and wrap. Directions: 2048 a circle, 0 towards smaller y, growing to the right. Slopes: positive leads
**down**. "/ n" is rounded towards 0. The player is a thing (size not needed here) with an extension; the numbers are the offsets:

| State | Place | State | Place |
|---|---|---|---|
| x, y, z | 48, 4a, 4c | speed aside | ext + 10 |
| direction, pitch as an angle | 1e, 20 | push: speed, direction | ext + 16, + 18 |
| speed | 7e | slope of the move | ext + 1c |
| keys | ext + 0 | pulled by | ext + 13a |
| change of roll, of pitch | ext + 4, + 6 | roll, pitch | ext + 147, + 149 |
| wanted speed, "keys used" | ext + c, + e | carried by x, y, z | ext + 198, + 19a, + 19c |

Constants are the program's longs from `0x25b384` on: 16, -80, 80, -4 for speed, and the same four for the speed aside;
lowest and usual height over the ground, 128 and 1024, are in the player's kind of thing (`0x25daf0`, + c and + a).
The sine table is floor(65536 sin + 1/2), the arctangent table trunc(atan(i / 256) * 1024 / pi): both are worked out, not copied.

## 22e80

A tick: input `6660`, commands `2a8b0`, things `2dce0` (the player's part is `302c0`: `30e70`, damage, `2fc00`), then the
picture. **One tick a picture, and no limit to the rate.** A byte of the configuration (+ 96) asks for 4 or 16 rounds of `2dce0`
a tick; it was 0. Since the view record is written in `2a8b0`, a picture shows the place *before* the tick's move.

JavaScript `tick`, 68030 `flight_tick`: these four steps only, for one player.

## 5590

Input: the mouse's place, 0 to 639 and 0 to 399. right = (x * 128 - 0xa000) / 320, up = -(y * 128 - 0x6400) / 200, each
limited to -127 to 127 and written to the command as a signed byte. Mouse up is "up" = positive, and that turns the nose **down**.

The arrow keys go through `6660` and `7270` into the command's byte 5: 1 forward, 2 back, 4 left, 8 right.

JavaScript `deflection`, 68030 `flight_deflection` and `controls` in `bench/land.s`. Differences: none for the mouse in this mode. Not
taken over: the branch for 480 lines, and doing nothing while more than one round a tick is asked for.

## 2a8b0

Part `2b9d1-2ba60`, for each player: change of roll = (2 right - roll) / 4, change of pitch = (2 up - pitch) / 4, keys copied. Then `2e080`.

JavaScript `command`, 68030 `flight_command`. Difference: none in this part. The rest of the function (other commands) is not recovered.

## 2e080

Copies x, y, z, direction, roll and the field of view to the view record. Its pitch = pitch / 2 - push / 8, and at every second tick push / 16 more: a
push shakes the view.

JavaScript `view`, 68030 `flight_view`. Difference: the field of view is a constant of the renderer.

## 30e70

Part `30e70-3104c`. Forward and back change the wanted speed by 16 as long as it is within -80 to 80; back wins over forward. Without a key **it stays**.
Right and left change the speed aside by 16, limited to -80 to 80; right wins. Without a key it goes to 0 in steps of 4.

JavaScript `steer`, 68030 `flight_steer`. Difference: none in this part. The rest of the function, spells, is not recovered.

## 2fc00

1. roll and pitch += their changes; direction += roll / 8; speed goes 16 towards the wanted speed.
2. above = z - ground - 1024, limited to -256 to 256. Flying up (nose up and ahead, or down and back): slope = -above * nose / 256, so the climb gets less towards 1024
   over the ground and turns into a descent beyond. Flying down: slope = pitch. Standing and above 1024: z -= 8. With a level nose the last slope stays.
3. `2e420` by the speed along direction and slope, then by the speed aside, level, at direction + 512, then by the push (at most 128), which fades by 4.
4. The place others carry the player by is added and cleared.
5. `2fa40`; if it finds a way, `2e1d0` puts the player there.

JavaScript `move`, 68030 `flight_move`.

| Difference | Category |
|---|---|
| part `2ff48-300a1`, pulled by another thing: **missing**. JavaScript stops there, the 68030 counts it in `flight_open`. Never seen in the recordings | unproven |
| being carried (step 4) is ported, but never seen in the recordings | unproven |
| sounds and the mood of the music (`1f8800`), a random step once in 64 ticks | not ported: neither sound nor random numbers exist yet |

## 2fa40

A cell of class `0x100` (type 8, by `0480`) is a wall. If the new place is in one, the step is tried along the axis to its left (direction & ~511), then along the one to its right, each
time (512 - angle between) * distance / 512 long, from the old place. No way on: the player stays, speed and all. At last z is at least 128 over the ground, also on the way.

JavaScript `allowed`, 68030 `flight_allowed`. Difference: `0480` is reduced to the one question; its other classes only choose sounds here.

## 480

Class of a cell by its type: a table of cases. Used here: type 8 gives `0x100`. Others are identified only.

## 61e00

Height of the ground at a place, on the triangle that is drawn there: corners times 32, the fraction rounded down. The diagonal alternates as in the picture. On the far triangle of
an odd cell it is one step short in y (255 - v): kept as it is.

JavaScript `ground`, 68030 `flight_ground`. Difference: the 68030 reads heights from its own map of longs. `0bc0` only passes the call on.

## 2e420

Moves a place: with a slope z -= sin(slope) * d, d = cos(slope) * d; then x += sin(direction) * d, y -= cos(direction) * d. Products are 16.16, cut off
downwards; d is a word in between.

JavaScript `travel`, 68030 `flight_travel`. Difference: none.

## 2e770

Angle between two directions, 0 to 1024. `2e6b0` and `2e6e0` give direction and slope from one place to another through `3cc33`, `2e8a0` the distance through `3cd7a`.

JavaScript `between`, 68030 `flight_between`; the other three are inside `allowed` and `flight_allowed`. Difference: none.

## 3cc33

Direction of a step from the arctangent table, 0 to 2048 (2048 itself can come out).

JavaScript `towards`, 68030 `flight_towards`. Difference: none.

## 3cd7a

Square root, cut off. JavaScript `root`, 68030 `flight_root`. Difference: the first guess comes from the number of bits, not from a table; the result is the same.

## 1f6e0

Part `1f6e0-1f7de`, run once a picture: **the eye keeps away from slopes.** With i = (x - 128) / 256 and j = (y - 128) / 256, both rounded down, and the heights a, b, c, d at (i, j), (i + 2, j), (i + 2, j + 2),
(i, j + 2):

- wanted x = 2 (a - b - c + d), wanted y = 2 (a + b - c - d), each limited to -100 to 100;
- the two longs at `0x25af7c` go an eighth of the way (rounded down) and are added to the eye's place. z and the angles stay.

Then `19050` draws, 128 higher than the player's z.

JavaScript `keepOff`, 68030 `flight_eye`. Difference: none in this part. The other branch, two pictures side by side at 640 pixels for both eyes, is out of
scope.

42 of 5,795 ticks were left out of the check: the ground under the eye was changed in that flight, and when is not recorded.

## Differences of the whole route, `bench/land.s`

| DOS | Falcon | Category |
|---|---|---|
| a tick a picture, at any rate | 20 ticks a second by the 200 Hz timer, at most 5 at once | platform replacement; **the rate is my choice**, the original does not say one |
| the picture shows a tick's place | place and angles between the last two ticks, by the time gone on | platform replacement: 12 to 15 pictures and 20 ticks would jerk |
| mouse by the DOS driver, 640 x 400 | the keyboard processor's packets, added up in the same 640 x 400 | platform replacement |
| - | W A S D in place of the mouse: 200 or 110 off the middle, and back to it when let go | added |
| eye up to any height | at most 8190 | the DSP's numbers; level 9's highest ground is 6816, so 1374 are left there |
| things, damage, spells, death, sound | missing | not recovered |

## Open

1. A recording in which something pulls (`2ff48-300a1`) or carries the player.
2. `302c0` around the move: damage and death.
3. The rate the original ran at on a machine of its time, to choose the ticks by.
