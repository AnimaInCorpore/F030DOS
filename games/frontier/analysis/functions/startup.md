# Independent startup functions

Status on 2026-11-18. The source is the English v1.06 shareware DOS build
pinned in [the startup route](../startup-route.md). The implementation
in `jsFrontier/startup.mjs` executes host-independent JavaScript against
explicit source memory. Its function names retain DOS EIP identities.

## Keyboard handler sub_0044FB78

The implemented range runs from entry through the checkpoint at
`0x44FC79`, before the PIC acknowledgement. The input is the Set 1 scan
read from port `0x60`, the byte read from port `0x61`, and the source
memory spans captured at entry. The logical device records the two
port-`0x61` acknowledgement writes. The source-derived translation table
remains in the private inputs.

The range updates the raw scan, extended-prefix flag, key-state array,
last-key flag and action latch. A break scan updates the key-state array
and leaves the action latch alone. A make scan uses both shift-key states
and the translation table, then respects the inhibit byte and the unmapped
action. The queue consumer can clear the latch between calls. Each contract
starts with its own observed pre-state, which includes the effects of
intervening DOS calls.

The six route witnesses cover make and break for `1`, F2, and F1.
`check_startup.mjs` compares all bytes of the memory arena after each
call with the captured output spans and checks for writes elsewhere.
The implemented scope ends before PIC acknowledgement, register restore,
and function return. Full-register and flags contracts remain open.
Extended scans, inhibited actions, and shift combinations have decoded
branches in JavaScript and still need separate DOS witnesses.

## IRQ0 increment inside sub_0044FFAC

`sub_0044FFAC_increment` implements the inline instruction at
`0x44FFDB`, using a 32-bit unsigned increment of DS:`0x5015DC`.
It emits the observed before/after record. The checkpoint fixture covers
the transition from zero to one. The remaining interrupt handler, interrupt
scheduling, and EFLAGS remain outside this boundary.

## Random-state function sub_004539F4

The function reads the two dwords at DS:`0x644BC8` and `0x644BCC`,
rotates and mixes them using 32-bit arithmetic, writes both states, and
returns the new first state in EAX. The collected trace contains 153
ordered calls with the two input dwords and observed output dwords.
JavaScript matches EAX, EDX, and the complete memory arena. ECX is computed
from the recovered arithmetic and needs a separate register witness.
The capture does not establish EFLAGS or the unobserved caller ABI.

## Numbered-start branch

`numberedStart` models EIP `0x43C72F–0x43C740` in the DOS main loop.
It masks the action to a byte and uses the local source table for actions
`1` through `5`. Other actions retain the previous selection. The
scenario-1 fixture validates the selected argument at the initializer call.
The source selection table is supplied as private input data.

## Connected route boundary

`jsFrontier/scenario1.mjs` composes the inline timer increment, two
keyboard calls, and numbered selection. Starting from the captured timer
and pre-input memory, it reproduces the first four ordered checkpoints.
The full DOS boot and the flow between those starting boundaries remain
to be implemented. The separate [initialization and update implementation](initialization.md)
checks the recovered registry, dispatch, callback, and clock contracts.

The runner saves these independently computed checkpoints and an
`unsupported.json` record under ignored `work/oracle/`. The all-11
comparison fails at `first_cockpit`, where the full
`sub_004193F0` initializer, its callback dispatches, update functions,
renderer, and palette producer are still needed. F2/F1 have function-level
input coverage. The connected view-change route remains open.

## Reproduce

From `games/frontier`, capture fresh private witnesses with the DOS
oracle, then run the independent checks.

```powershell
python -B tools/capture_startup_contracts.py --out work/oracle/startup-contracts-next --memory-trace work/oracle/scenario1-memory-474ac8e9
node tools/check_startup.mjs work/oracle/startup-contracts-next/startup-contracts.json
node tools/replay_cockpit.mjs --source-inputs work/oracle/startup-contracts-next/startup-inputs.json
```

The final command currently exits nonzero at checkpoint 5. Its source-input
file contains starting state and table bytes only. The oracle expectation,
rendered frames, and captured memory writes are checked by the harness.
They are excluded from the JavaScript runtime's input file.
