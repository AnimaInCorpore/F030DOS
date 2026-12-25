# Scenario 1 callback and update implementation

The source executable and profile are pinned in
[the startup route](../startup-route.md). The initializer at EIP
`0x4193F0` calls 21 subsystem slots in each of four phases. Its 84 dispatches
contain 24 empty handlers and 60 calls to 14 distinct functions.

The independent JavaScript is in `jsFrontier/initialization.mjs` and
`jsFrontier/update.mjs`. The function contracts compare captured inputs
with independently computed memory. The scenario replay still ends before
the first cockpit. Full startup, graphics, and the connected F2/F1 route
remain open.

## Initialization contracts

The current corpus contains one registry-reset case and 60 callback cases.
Fifty-five cases pass, including 54 callback invocations. Six invocations
remain unresolved. These totals include branches that return without writes.

| DOS identity | Implemented contract and remaining boundary |
|---|---|
| `sub_004192F0` and its 13 setters | Clears the 512-byte registry and executes the setters' constant stores. Binding values come from the player's code window. The decoder handles only the observed straight-line forms and stops on an unknown form. |
| `sub_0041934C` | Resolves the subsystem table and event slot, handles an empty target, and calls the independent function implementation. All 84 initializer target selections match DOS. |
| `sub_004193F0` | Runs the registry reset, establishes the random and clock state, and dispatches phases 1–4. Its independently computed state matches DOS up to the first call to `sub_00433FBB`, where its scenario-data dependency remains unresolved. |
| `sub_004395AC` | The four observed calls return with their cleanup condition clear. The nonzero path requires `sub_0043798C`. |
| `sub_0041D264` | Copies the sentinel-terminated source list, executes the code's constant binding stores, resets controls, and initializes its flags. All four phase calls match. |
| `sub_0043EC44` | Initializes the clock-derived state and scenario byte on phase 1. Other observed phases return without writes. |
| `sub_0041B74C`, `sub_0041AEF8`, and `sub_0041D444` | Reset state, select the mutually exclusive control group, copy the scenario name from local game data, and apply the source character-class table. Scenario 1's four calls match. Other scenario-specific hooks remain open. |
| `sub_00420F6C` and `sub_0041E414` | Reset state on phase 1 and register events on phase 2. Later observed phases return without writes. |
| `sub_0041C7C0` and `sub_0041747C` | Reset the subsystem counters and record arrays, including the 700-entry array, with the observed store widths. All phase calls match. |
| `sub_0043E5D8` | The observed nonzero arguments return without game-data writes. The separate zero-argument setup remains open. |
| `sub_00413E60` and `sub_00413DC4` | Allocate the 32-byte event node, serialize its fields, and insert it using the source's comparison order and signed subtraction result. |
| `sub_0047777C` | Implements the allocator's existing-free-list search and block split/consume paths. The observed event allocations match both payload and heap bookkeeping. Heap extension remains unresolved. Additional allocation sizes and the consume-whole-block branch need separate witnesses. |

The conventional-memory heap participates in these allocations alongside
extended-memory data. Tests compare both captured arenas, including
allocator metadata. Each callback case starts from its own observed
pre-state. Callback outputs are read only by the comparison tool.
The contract covers memory effects. Full x86 register and EFLAGS parity
remains open.

The initializer input is aligned to its first executed instruction. A
pending IRQ can run between the debugger's entry breakpoint and that
instruction. The preparation tool advances the captured memory through
those pre-entry IRQ stores before saving the initializer input. This keeps
the interrupt's writes in the input phase, with every compared byte retained.

The six unresolved invocations are scenario-data setup in
`sub_00433FBB`, two calls to world/object setup in `sub_004405E4`,
object-list setup in `sub_0042B4CC`, phase-3 generation through
`sub_0042D548`, and event processing through `sub_00414444`.

## Update contracts

`sub_00419608` implements the phase-3 subsystem pass and unsigned
elapsed-time quotient, accumulator update, phase-10 pass, and object-update
handoff. Seven isolated DOS cases validate the clock and control-state
effects with callback channels disabled. They cover zero elapsed time,
the divisor boundary, multiple intervals, and 32-bit subtraction wrap.

`sub_004194B0` implements the descending object pass, byte counter
decrement, zero reload, and phase-5 dispatch. Five isolated DOS cases use
an empty handler and cover inactive objects, decrement, byte wrap, and
reload to zero or a nonzero period. The object address calculation is
`sub_00453A54`.

The object-event handoff in `sub_0041958C` is implemented, with its
nonempty callback path awaiting witnesses. The JavaScript caller supplies
an explicit memory offset for the source function's temporary argument
record. Its stack placement and full-register ABI remain open.

The isolated update collector enters the real DOS routines, disables their
callback channels for these cases, and suspends IRQ delivery during each
call. It records these diagnostic changes in the fixture. Heap and global
memory are compared in full. CPU stack frames are outside that comparison.
The experiments establish the isolated arithmetic and traversal contracts.
The normal connected scenario acceptance gate still requires all 11
checkpoints.

## Reproduce locally

Build `tools/trace_initializer.c` against the plugin header/API exported
by the installed QEMU. The tested Windows build uses API 7 and an import
library for `qemu-system-i386.exe`. The local build inputs and DLL are
under ignored `work/oracle/init-trace-tools/`.

From `games/frontier`, run the collectors and independent checks.

```powershell
python -B tools/capture_initializer.py --out work/oracle/callbacks-next --plugin work/oracle/init-trace-tools/trace_initializer-public.dll
python -B tools/prepare_initializer_contracts.py --capture work/oracle/callbacks-next --out work/oracle/initializer-contracts-next
node tools/check_initialization.mjs work/oracle/initializer-contracts-next/initializer-contracts.json
python -B tools/capture_update_contracts.py --out work/oracle/clock-next
node tools/check_update.mjs work/oracle/clock-next/update-contracts.json
python -B tools/capture_update_contracts.py --function objects --out work/oracle/objects-next
node tools/check_update.mjs work/oracle/objects-next/update-contracts.json
```

Each output directory must be new. The baseline initializer collector
completes and checks the normal 11-point DOS route. The two update
collectors stop after their isolated experiments. Their output contains
diagnostic function contracts rather than normal scenario checkpoints.
All memory, code, traces, and fixtures stay under ignored `work/oracle/`.
