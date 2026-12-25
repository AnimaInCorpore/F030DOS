# Frontier: First Encounters on Falcon030

Follow [F030Method §4.3a](../../method/METHOD.md#43a-use-javascript-as-the-executable-semantic-reference). Use the shipped DOS build and captured execution to recover contracts. Run the same fixtures in a connected headless JavaScript reference and on native m68k. JJFFE at `7e540341d4e09aa3c92877b87d49e7f2c143ad8d` supplies names, data-layout clues and candidate platform boundaries. Its changes require comparison with the selected DOS build before they can inform a contract.

## Delivery sequence

1. **Startup and first cockpit.** The DOS fixture captures start selection and the cockpit view change at defined guest updates. Recover the remaining initialization, input, timing and indexed-display contracts. Build the offline replay against the cockpit fixture, then run the same checkpoints on native m68k. The initial scope is headless host validation and native Falcon. [Active slice](analysis/startup-route.md) · [DOS fixture](fixtures/cockpit-v1.json)
2. **First flight.** Extend the startup fixture through launch and one controlled flight maneuver. Compare flight state, input consumption, updates and indexed output. Measure the stock Falcon before expanding the rendering or simulation scope.
3. **Docking and persistence.** Extend through a docking transition and a commander save/load round trip. Recover file formats and verify DOS compatibility with fixtures from the selected build.
4. **Remaining routes.** Add gameplay, content and audio through connected scenarios with cumulative replay. Declare extra release variants, devices and media once each has its own evidence.

## Initial target and resource checks

The independent JavaScript startup implementation and its current boundary
are recorded in [the function contracts](analysis/functions/startup.md).
The timer/input/selection prefix matches four checkpoints from captured
starting state. The first cockpit producer and connected F2/F1 route remain
open. Use `tools/replay_cockpit.mjs --oracle` to run the DOS reference.
The [initializer and update contracts](analysis/functions/initialization.md)
cover the independent registry and dispatch logic, 54 of the 60 captured
callback invocations, and isolated clock and object-timer cases. Six
initializer invocations and the cockpit producer remain open.

Use a stock 16 MHz MC68030 profile without an FPU or DSP dependency for the first feasibility test. Begin at 14 MiB ST-RAM in Hatari and determine the minimum after measuring peak usage. Select one monitor profile for bring-up and record its timing. The Falcon display refresh is a target setting. The simulation cadence, input ordering and presentation events derive from the DOS trace.

Keep the logical indexed frame at its observed size. At 320×200 an 8-bit surface is 64,000 bytes, and two packed RGB565 pages at the same dimensions would add 256,000 bytes before padding. Compare palette expansion and planar conversion if scanout cost warrants it. Budget code, live resources and converted copies, stack, scratch and buffers separately. Measure simulation, rasterization, conversion, waits and peak ST-RAM on the connected cockpit route. Report emulator and physical Falcon results separately.

Use [Comanche's VIDEL work](../comanche/docs/VIDEL.md) for a candidate display adapter. Try [Panzer General's bounded translator](../pg/tools/x86x/translate.py) only on a DOS-verified integer routine from the active route, with a per-build image/fixup adapter and shared fixtures. Handle external file encodings explicitly. Select native integer or software floating point from the recovered numeric contracts and fixture results.
