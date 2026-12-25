# Scenario 1 initializer and first cockpit frame

The English v1.06 shareware executable and oracle profile are pinned in the
[startup route](startup-route.md). Two fresh QEMU 11.1.0 boots
(`v11.1.0-12130-ge470268ff4`) passed all 11 cockpit fixture checkpoints and
agreed on 1,903,487 ordered memory accesses from the scenario call through
the first presentation. The trace ends at that presentation. The oracle
then continues through the F2 and F1 fixture checkpoints.

## Initializer inputs and writes

The live call at EIP `0x43C7B0` targets EIP `0x4193F0`, which resolves
to linear `0x8042E3F0` with CS base `0x80015000`. The caller puts the
32-bit scenario number `1` at `[SS:ESP]`. On callee entry that argument
is at `[SS:ESP+4]`, following return EIP `0x43C7B5`. The callee takes
it at `0x4193F6`, and the caller removes it on return. The target was
decoded from the live call. JJFFE's `FUNC_000147` is a matching alias.

Two inherited memory inputs are the active-context pointer at
DS:`0x64A3B0` and update byte at DS:`0x644BB2`. The initializer path
reads them at `0x43BD14` and `0x43A202` respectively before any
recorded store to those addresses. The local snapshots retain the
registers, stack, and 512 bytes of game state at the call, callee entry,
return, first update gate, and first presentation.

The call-to-return interval logged 146,652 loads and 101,744 stores. In
the inspected game data window DS:`0x500000–0x8FFFFF`, 18,672 stores
touched 34,869 distinct bytes. The interval includes descendant calls,
interrupts, and stores that leave the existing value unchanged. The
full local log retains each access in order.

## State consumed before the first frame

Fields are DS offsets and instructions are EIP offsets. The observed
reads were matched to the last store to the corresponding bytes.

| State | Observed producer and consumer |
|---|---|
| Clock at `0x644BA4` and `0x644BA8` | The initializer writes both dwords at `0x41941E` and `0x419428`. The update reads the upper dword and advances the lower one at `0x43C804–0x43C807`. It passes the resulting pair and the context pointer at `0x64A3B0` to `0x4194B0` from `0x43C894–0x43C8A1`. |
| Accumulator at `0x644BAC` | The initializer clears it at `0x41943E`. The update reads it at `0x419642` as a difference from the low clock dword and writes it back at `0x41965D`. |
| Object slot at `0x653AAC` | The first update reads initializer-written fields `+0xA8`, `+0xAC`, `+0xBA`, `+0xBE`, `+0xC2`, and flag byte `+0x14C` at `0x437264–0x4372B3`. It reads the old `+0xA8` and `+0xAC` pair before replacing it. The observed branch calls a transform through the dispatch slot at `0x5016E8`. The full semantics of these fields remain open. |
| State at `0x644BC4` (word) and `0x644BC6` (byte) | The initializer path clears them at `0x440803` and `0x440810`. The update reads them at `0x46F170` and `0x46F17B` before rewriting the byte later in the same update. |
| Flag at `0x644BB1` and random state at `0x644BC8` and `0x644BCC` | The initializer path sets the flag and seeds both dwords. The update branches on the surviving flag at `0x41D95A` and reads the random state at `0x4539F4` and `0x4539FA` before advancing it. The individual pixel effects of these fields remain open. |
| Update byte at `0x644BB2` and presentation flag at `0x644BB0` | The update byte is inherited as `1` and increments to `2` at `0x43C7E7`. The update writes the presentation flag at `0x442AD5`. The branches at `0x43C8C6` and `0x43C8DF` read that new value. |

The PIT counter at `0x5015DC` is a separate timing dependency. The IRQ0
handler writes it at `0x44FFDB` during the call interval. After return the
caller reads it at `0x43C7CD` and clears it when the update gate passes.

## First indexed frame

The first update derives three dwords at `0x644BDC–0x644BE7` through
`0x45AA24`, `0x45AA2A`, and `0x45AA2F`. The scene path consumes the
same three values at `0x45B3B9`, `0x45B3C2`, and `0x45B3CB`.

The present call at `0x43C8F4` enters `0x458384` and returns at
`0x43C8F9`. Within that call, `0x47113F` reads 16,000 dwords from
DS:`0x65766C` (linear `0x8066C66C`) and writes them consecutively to
the VGA aperture at `0xA0000`. Both sequences match every byte of the saved
indexed frame. Every byte read by the copy had been written after the
initializer returned. This places frame generation in the update and
presentation paths.

A separate diagnostic run changed only the low clock dword after the
initializer returned. The first presentation still occurred at update
`2`, with 25,438 changed framebuffer bytes and 154 changed palette
components. This establishes a visible dependency on the initialized
clock value. The baseline captures and fixture are unchanged. The memory
trace records the indexed copy and leaves VGA port-write provenance open.

A second diagnostic changed only the dword at `0x653B66` after return.
The consumer at `0x437297` read the replacement, and the first indexed
frame and palette still matched the baseline byte for byte. This
distinguishes a confirmed update input from a visible effect for this
particular change and frame.

## Local evidence

Under ignored `games/frontier/work/oracle/`, the raw captures are in
`scenario1-memory-7a640e44/` and `scenario1-memory-474ac8e9/`. Both have
the ordered memory log, live code window, stack and state snapshots, and
`first-frame-dependencies.json`. The second run adds an explicit callee
entry marker. The separate clock and object diagnostics are in
`scenario1-clock-probe-efcfe0c5/` and `scenario1-slot-probe-7aa6872e/`.

The local `init-trace-tools/` directory holds the QEMU TCG plugin, capture
wrapper, and comparison script. The plugin records virtual instruction
and memory addresses, access direction, width, and value. The wrapper
reuses the pinned cockpit oracle. Both baseline captures use a read-only
disk snapshot and read guest state through the debugger. [QEMU TCG plugin API](https://www.qemu.org/docs/master/devel/tcg-plugins.html)

From `games/frontier`, capture into a fresh directory and compare against
the retained baseline.

```powershell
python -B work/oracle/init-trace-tools/run_init_trace.py work/oracle/scenario1-memory-next
python -B work/oracle/init-trace-tools/verify_dependencies.py work/oracle/scenario1-memory-474ac8e9 work/oracle/scenario1-memory-next
```
