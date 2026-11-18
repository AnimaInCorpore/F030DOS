# A pilot bot for the port

N/A - target harness. It plays the Falcon port under Hatari the way a player
would, to find what the attract replay cannot: live input, mission outcomes,
the campaign's progression and the saved roster.

- `hbot.py` starts Hatari (the F030Arcade build; 060/EmuTOS/TT-RAM by
  default) with a control FIFO. Keys go in as IKBD scancodes, always written
  in hex (`0x01`): a one-character argument is taken as a character, so
  `keydown 1` presses "1", not Esc. State comes out through the debugger:
  one `parse` of a script of `savebin`s, run between emulation steps, reads
  the flight state, all 130 object slots, the target latch, ammunition,
  screen and menu variables by symbol. `symbol()` names an address through
  the disassembler, which is how object state handlers are told apart.
- `pilot.py` flies one mission. It steers by bearing, sets the collective
  notch (E/D, `00001BA6`) for the terrain ahead, routes around ground the
  terrain follow cannot climb (byte(2h + 1) near the altitude ceiling), locks
  with Tab, fires the weapon for the target (Stinger and the locked gun at
  helicopters; the wingman's and own Hellfires and rockets at ground units),
  drops flares when an enemy shell is near, and defends from the ground
  against the patrol helicopters, which in the original too ignore a landed
  helicopter and destroy a hovering one. It can use the game's own KYLE
  cheat column (`00026012`; Fix Damage `00026B49`, Reload `00026B88`) and
  counts every use, so a win with repairs is never reported as a clean one.
- `campaign.py` boots the game and plays the mission list in order: it reads
  the row colours (`screen_mission_ink`: blue flown, green next, orange
  locked), flies the first green mission, ends a won one with Alt+A, and
  records each result in `results.json`.

```sh
python3 work/bot/campaign.py build/bot-campaign 10 2400 [campaign-row]
```

The campaign row is the campaign's place on the campaign screen: 0 is
`0.MIS` ("Comanche Training"), 1 is `1.MIS` ("Operation Maximum Overkill").
Without it the bot takes the campaign the roster opens on.

The roster is the staged `release/68060/COMANCHE.NAM`, so progress carries
from one run to the next exactly as a player's does; a rebuild restages it.

## Mission start against the original

`start_state.py` starts any mission on the port and saves its state at the end
of the first object pass; `../trace_mission_start.py` does the same on the
original in QEMU; `compare_start.py` compares the two (see "Every mission of
both campaigns starts as the original's" in `docs/PORTING-PLAN.md`).

```sh
python3 work/trace_mission_start.py --campaign 0 --mission 7 --out /tmp/dos-c0m7.json
python3 work/bot/start_state.py 0 7 /tmp/port-c0m7 /tmp/dos-c0m7.json
python3 work/bot/compare_start.py /tmp/dos-c0m7.json /tmp/port-c0m7/start.json /tmp/pairs.json
```

The DOS dumps are captures of the original and stay out of the repository.

## On Windows: `fsession.py` and the menu sweep

`hbot.Session` needs `--cmd-fifo`, which Hatari builds only with Unix domain
sockets; the Windows (MSYS2 UCRT64) build of F030Arcade's Hatari has neither
the FIFO nor `--control-socket`, and its readline debugger console reads the
Windows console, not a pipe. `fsession.Session` keeps hbot's interface
(`state`, `tap`, `chord`, `shot`, `close`) on the one channel left, the
debugger's breakpoint scripts:

- a trace breakpoint on `input_poll` (every frame, in the attract, the menus
  and flight) runs `cmd.ini`, which Hatari re-reads on every hit; one job is
  written there, and its last line overwrites the file with a constant ROM
  byte (a space at `$E004F6` in EmuTOS 512 KB), so each job runs exactly once
  and the space is its acknowledgement - one job, one game frame;
- a key goes in as a raw IKBD byte: `d0` = the scancode (bit 7 release), PC =
  the `bsr process_scan` at `input_poll+$26` (checked at start-up), so
  `process_scan` sees exactly what the IKBD interrupt would deliver;
- pictures come from a second channel at `publish_screen`, because at
  `input_poll` the flight frame is not the one the Videl shows (no cockpit,
  no options bar in captures taken there);
- `--parse prg:` arms the breakpoints once the program's symbols are loaded,
  and `--parse term:` leaves a marker when the program ends through GEMDOS,
  which tells a clean exit from a hang.

```sh
python3 work/bot/menu_sweep.py <release/68060> <out-dir> [ABC]
```

`menu_sweep.py` works every main-menu line, the mission flow and every
options-bar line once (run A), leaves a second flight through the bar's Exit
to DOS (B) and the program through the main menu's (C), and writes
`results.json` and `sweep.log` with a screenshot per item. It restores
`COMANCHE.NAM` and `COMANCHE.MNU` after each run. See "Every menu option
worked once" in `docs/PORTING-PLAN.md` for the result of 2026-10-19.

## Headless 68060 gameplay retest (2026-11-15)

The rule-based `Pilot` ran on the Windows `fsession` breakpoint channel
against Comanche `8fd6ed5`, with one private GEMDOS drive per test. The
CPU-only image ran with DSP off. The OPL2 image linked F030OPL2 `2dd7267`
and ran with DSP emulation. The symbol builds had the same TEXT, DATA and
relocations as their corresponding stripped releases. The campaign tests
created a new pilot through the roster menu or reused a copy of the staged
roster for repeat DUI Enforcement attempts.

| Training mission | CPU only | OPL2 |
|---|---|---|
| Oil Tank Holiday | Won, all 20 goals, three KYLE reloads, no damage | Won, all 20 goals, two KYLE reloads, no damage |
| DUI Enforcement | Four timeouts, 0 of 8 goals on each attempt | Four timeouts, 0, 0, 3 and 3 goals out of 8 (three 150-second attempts, then one 200-second attempt) |
| Wing Leader, cheats disabled | Timed out, 5 of 18 goals, hull 3/30 | Timed out, 1 of 18 goals, hull 30/30 |

In the first paired DUI run, both bots repeatedly pursued tank slot 25.
It retained all 20 HP. Within
40 map cells, the CPU-only bot was at least 56 altitude units above the tank
and the OPL2 bot at least 73. The game marked the tank targetable in 13 of
533 and 10 of 215 close observations respectively. In the 200-second
OPL2 run, the bot held a lock on slot 25 at 131 cells as its HP byte
changed from 20 to 196, and the slot went inactive 31 iterations later.
That run killed three tanks with Hellfires and debriefed with the full hull.

The 150-second cutoff yielded 2,475 flight iterations in 6,542 emulated VBLs
on CPU only and 1,605 in 4,279 on OPL2. The guest rates were close for this
pair, at 0.378 and 0.375 iterations per VBL. The bot's wall-clock steering
timers and time limits therefore gave the two emulations different input
cadences and flight budgets. These runs exercise live controls, combat and
debrief, with different routes through each mission. The OPL2 host reported
zero protocol errors, including 5,828 periods from the first flight checkpoint
to the Oil Tank Holiday debrief checkpoint. Wing Leader reached a clean
GEMDOS exit on both images.

## PPO on the menus (`ppo_menu.py`)

`ppo_menu.py` trains Stable-Baselines3 PPO on `fsession` to find a published
frame that is a horizontal shift of the previous one while a list screen or
the options bar is up (a user report: "sometimes the screen moves a bit to the
left when the menu is visible and an entry is selected; short, then back").
First run, 2026-10-19: about 55 minutes and 11 program sessions on the 68060
OPL2 image under the F030Arcade Hatari (build-ucrt64), stopped by the user
before its 4096 steps finished - no shift found. A deterministic frame-by-frame
probe of main-menu and options-bar selections found none either. The one
mechanism in the port that moves the presented picture is the screen shake
(`shake_present`, up to three pixels left for about ten timer ticks after a
hit or a near explosion, also while the bar is open, as the original's CRTC
pan does); whether the report is that remains unconfirmed. The run killed
mid-session leaves `SWEEP.TOS`/`sweep*.ini` in the release directory and may
have saved `COMANCHE.MNU`/`COMANCHE.NAM` - restore them after an interrupted
run.
