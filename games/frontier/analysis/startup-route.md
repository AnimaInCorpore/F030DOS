# DOS startup through the first controllable cockpit

Status on 2026-11-18. The headless DOS fixture reaches the first cockpit presentation after start `1` and verifies the `F2` and `F1` view changes. The QEMU run uses a PIT mode-encoding workaround described below. Headless JavaScript and Falcon replay remain open. See the [slice template](../../../method/templates/port-slice.md) and [connected-flow gate](../../../method/METHOD.md#connected-game-flow-acceptance-gate).

## Build and environment

- Selected game is the Elite Club English v1.06 shareware floppy release. The [mirror](https://ffeartpage.com/files.htm) supplies `firstenc.zip`, SHA-256 `0f5c34aa3899e2af518be6ca1d01922fff877a9eb61efc79e02d83dfe4fb4c2f`. Its `firstenc/game/FIRSTENC.DAT` is 2,101,248 bytes, SHA-256 `86f2d54feac4701c4bb4b45d6551edd9ecc63fbd839d3745962b745daf73830d`. The shipped batch file renames it to `FIRSTENC.EXE` during launch. Keep the archive, extracted media, disk and raw captures under ignored `work/oracle/`.
- QEMU 11.1.0 (`ge470268ff4`) on Windows, TCG PC/486, 16 MiB RAM, standard VGA, no NIC, MS-DOS 6.22 with HIMEM and DOS loaded high. No game setup or audio device was added. The initial capture disk hash is in `work/oracle/startup-01/run.json`. DOS media used `Disk1.img` (`b88030401122d234ea6aafba3cfed7de2b7b1782700a67be5498edca6f9fec5d`) and `Disk2.img` (`e1d48a415495a17d65316d5328a91d7df0910fb1e42b0b07e7dbf8a4b4df305a`).
- First boot without HIMEM reached the shareware prompt but failed with `32rtm error: Couldn't initialize DPMI32VM.OVL`. The builder now boots once to expand the DOS files, then sets up HIMEM and the shipped game launcher for subsequent cold boots. [Builder](../tools/build_dos_oracle.py)
- Independent visual check used DOSBox Staging 0.82.2 (`5e2ba`), SVGA S3 and normal CPU core, with a byte-identical copy of the payload launched as `FIRSTENC.EXE` in the game directory. The animated title rendered there. This run used DOSBox's built-in DOS. Interactive tracing ended during the intro when the user stopped Computer Use.

## Reproduce the first trace

Extract the [shareware ZIP](https://ffeartpage.com/b2/firstenc.zip) into `work/oracle/media`. The builder uses the shared tools in `method/`, MS-DOS 6.22 floppies found by the shared helper or supplied with `--floppies`, and the host QEMU and mtools installations. Run from `games/frontier` and use a fresh output directory.

```powershell
python -B tools/build_dos_oracle.py
python -B tools/capture_dos_startup.py --out work/oracle/startup-02 `
  --trace-range 0x80415000..0x8047f000 --shot 2:dos_boot --shot 3.5:shareware_prompt `
  --key 4:y --shot 7:startup --shot 10:intro_candidate --key 11:1 `
  --shot 14:after_start --key 15:f2 --shot 16:after_f2 --key 17:f1 --shot 18:after_f1
```

The runner stores the command and disk hash, ordered QMP events, CPU registers, virtual mappings, QEMU's RGB screendump, a physical VGA aperture sample and optional filtered TCG blocks. It uses wall-clock scheduling for discovery. The exact fixture below uses separate guest checkpoints and captures the VGA DAC alongside the aperture. [Discovery runner](../tools/capture_dos_startup.py) · [F030Method address and capture guidance](../../../method/dos/trace/README.md)

## Baseline checkpoints before the PIT workaround

| Checkpoint | Observation in `work/oracle/startup-01` |
|---|---|
| DOS boot and shareware prompt | QEMU screenshots show the DOS boot and publisher launcher. `Y` was injected at 4 s. |
| Game initialization and intro loop | CPL 3, CS base `0x80015000`, paging enabled. First traced game block at guest linear `0x80425000` matches the executable bytes at file offset `0xE00`. Intro-loop landmarks `0x804516E5` and `0x8045171B` execute before the numbered selection. QEMU's game screenshots are black and the sampled aperture is zero. DOSBox independently displays the animated title. |
| Numbered start | Following QMP `1`, the trace enters the ASCII `0x31`–`0x35` branch, loads a scenario argument at `0x80451739`, drains input at `0x8045177E` and `0x8045178D`, and calls linear address `0x8042E3F0` from `0x804517B0`. It returns to `0x804517B5`. The later [initializer trace](scenario-1-initializer.md) verifies the argument at callee entry and identifies the matching JJFFE alias `FUNC_000147`. |
| Post-start wait | Post-start register captures at 14, 16 and 18 s all land at EIP `0x0043C7C9` (linear `0x804517C9`). The DOS loop tests signed dword `DS:0x005015DC` against `2` at `0x43C7CD`. The taken branch repeats the wait. |

JJFFE's listing positions are candidate aliases. In the checked code window, guest EIP minus `0x400000` gives the corresponding listing position, and the first file-byte anchor above provides a relocation check. Validate each entry against the pinned DOS image and loaded bytes before assigning shared function IDs. In particular, JJFFE's listing resumes with a timer call at position `0x3C7CD`, where the DOS executable has the counter wait. [JJFFE intro and transition](../third_party/jjffe/ffe.asm#L68443) · [JJFFE initializer](../third_party/jjffe/ffe.asm#L14912)

## Timer and first cockpit capture

The setup at DOS EIP `0x44FED9` installs the interrupt `08h` handler at `0x44FFAC`. The handler increments `DS:0x005015DC` at `0x44FFDB` (guest linear `0x80464FDB` on this boot). A GDB single-step captured the dword changing from `0` to `1` at that instruction. The gameplay loop waits until the counter is at least `2`, then clears it at `0x43C7D8` before updating. The timer handler also calls a slower update on every fourth tick through `0x45000D` during this route.

The game writes the mode word `0x3E` to port `0x43`, then `0x0B` and `0x17` to port `0x40`, giving channel 0 divisor `0x170B` (5,899). Both `0x3E` and `0x36` select mode 3 on the Intel 8254 (`x11`). The installed QEMU produced a single game timer increment with `0x3E`, then the counter stopped. QEMU's userspace PIT source stores the three mode bits directly and handles `7` through the one-shot default case. The exact runner uses QMP to write `0x36` and reload the same divisor once at the first timer interrupt. The disk, game instructions and counter receive no debugger writes. [Intel 8254 data sheet](https://www.scs.stanford.edu/25sp-cs212/pintos/specs/8254.pdf) · [QEMU PIT mode decode](https://github.com/qemu/qemu/blob/master/hw/timer/i8254.c) · [QEMU transition logic](https://github.com/qemu/qemu/blob/master/hw/timer/i8254_common.c)

| Checkpoint | Evidence |
|---|---|
| Start selection | Pressing `1` passes scenario argument `1` at EIP `0x43C7B0`. The initializer returns to `0x43C7B5`. The resulting cockpit shows Merlin at altitude and speed zero. The equipment view identifies the ship as an Eagle long range fighter. |
| First update and presentation | The first hit at `0x43C7D6` confirms the counter passed the gate. The return from the gameplay screen update at `0x458384` lands at `0x43C8F9`. The loop's update byte at `EBX+0x0E` is `2` on its first hit. |
| Input and response | The keyboard handler at `0x44FC79` sees F2 make `0x3C` and queues action `0xF2`. The equipment view appears. F2 break `0xBC` is observed before F1 make `0x3B`, which queues action `0xF1`. The front view returns, and the displayed reticle crop matches the first cockpit byte for byte. |

## Repeatable DOS fixture

[Cockpit fixture v1](../fixtures/cockpit-v1.json) contains 11 ordered F030Method checkpoints. The runner hashes the executable in the boot disk and checks the reference profile and QEMU version. It uses QEMU TCG `icount` with `shift=6,sleep=off` and a fixed virtual RTC. The fixture profiles this oracle configuration. It makes no physical 486 timing claim.

The launcher starts at its BIOS keyboard read, and start `1` is sent at the intro presentation checkpoint. At the cockpit presentation return (`0x43C8F9`), the runner captures guest update `2` and queues F2. It captures the equipment view at update `4`, releases F2 and queues F1. It captures the restored view at update `6`, then releases F1. Scans enter the emulated i8042 while the VM is paused. The runner verifies the IRQ1 latch and the guest update byte, with no wall-clock key delays. The timer accumulator that feeds the update gate is retained in `route.json` as diagnostic state. It can differ within the same guest update, so the fixture compares the update byte, state bytes, input events and full video pairs.

At each frame checkpoint, with the CPU stopped, `.indexed` stores all 64,000 physical VGA Mode 13h indices from `A0000` in row order. `.dac-rgb6` stores the 256 DAC entries in index order as 768 bytes, with one byte each for red, green and blue in the range `0`–`63`. The runner reads the hardware DAC through ports `0x3C7` and `0x3C9`. It checks that the indexed frame and DAC, using this QEMU build's RGB expansion and 2× scanout, reproduce every pixel of the `.ppm` capture. The reference JSON stores the expected SHA-256 of each complete binary. Locally generated raw frames and palettes stay under `work/oracle/`.

```powershell
python -B tools/capture_first_cockpit.py --reference fixtures/cockpit-v1.json `
  --out work/oracle/cockpit-next
```

Use a fresh output directory. The runner uses F030Method's QMP helper and [Comanche's GDB protocol helper](../../comanche/work/rsp.py) at `8fd6ed5131aeab287fcd17d91931e788e6dc6c22` by default. It writes the observed `fixture.json`, F030Method `comparison.json` and diagnostic `route.json`. A mismatch exits with an error. [Exact capture runner](../tools/capture_first_cockpit.py)

Two fresh boots matched all 11 checkpoints, including all six framebuffer and palette hashes. [First comparison](../work/oracle/cockpit-fixture-check-01/comparison.json) · [Second comparison](../work/oracle/cockpit-fixture-check-02/comparison.json)

### Run the DOS replay from JavaScript

From the repository root, run the Node driver with the local oracle disk,
QEMU, Python, and `games/frontier/fixtures/cockpit-v1.json` in place.

```powershell
node games/frontier/tools/replay_cockpit.mjs --oracle
```

The driver boots the original executable in QEMU and uses the DOS capture
driver to deliver start `1`, F2, and F1 at the recorded guest boundaries.
Node compares the identity and all 11 ordered checkpoints with the pinned
fixture and independently hashes the raw indexed frames and palettes.
It reports the first failed checkpoint or frame check and exits nonzero
on failure. New captures go under ignored `work/oracle/cockpit-node-*/`.
Use `--capture <directory>` to check a saved capture without booting QEMU.
Use `--oracle` for the DOS reference. The default mode runs the independent
JavaScript implementation. Its [current startup contracts](functions/startup.md)
reproduce a four-checkpoint prefix from captured starting inputs and leave
the first cockpit and connected F2/F1 view changes open. The all-11 gate
exits nonzero at the first missing checkpoint.

### Verify a saved capture offline

From `games/frontier`, pass the output directory of a completed capture and
the local reference fixture.

```powershell
python -B tools/capture_first_cockpit.py --verify-capture work/oracle/cockpit-fixture-check-01 --reference fixtures/cockpit-v1.json
```

The verifier checks the recorded identity, rebuilds the 11 ordered checkpoints
from the route record, and compares them with both the saved fixture and the
reference. It checks the indexed frames and RGB6 palettes against the raw
files and confirms that their expansion matches the QEMU screen dumps. It
also verifies that the reticle region changes on F2 and returns on F1. The
command reads local evidence without starting QEMU or writing output files.
It verifies capture integrity. Connected startup replay and native parity
still require executable implementations and their own comparisons.

## Active dependency closure

| Requirement | Provider and validation |
|---|---|
| Boot and launch | DOS 6.22, HIMEM, shareware wrapper and extender. Cold launch, executable hash and first protected-mode block observed. Extend file-address mapping before attributing later calls. |
| Input dispatch and start state | Numbered-range branch, scenario argument `1`, input drain, and initializer entry and return observed. The [scenario 1 trace](scenario-1-initializer.md) records the initializer's inputs, writes, and which fields the first update consumes. |
| Timing and presentation | Counter writer and IRQ source traced. Captures align at the gameplay presentation return at updates 2, 4 and 6, with exact VGA display bytes and palette entries. Physical timing remains unmeasured. |
| First controllable state | First cockpit frame captured. The keyboard IRQ and reversible equipment-view change are verified. Flight control itself belongs to the next slice. |
| Headless JavaScript and native implementations | Reuse the ordered DOS fixture at updates 2, 4 and 6. Share canonical DOS function IDs across both. Compare input consumption, state, full indexed frames and palette at the same guest phase. Profile the native cockpit on the provisional target in [the porting plan](../PORTING.md). |
