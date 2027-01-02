# Project: Star Wars TIE Fighter (1995) — Decode, Disassemble + Prove, Understand, Port

**Goal:** fully analyze the DOS game *Star Wars: TIE Fighter (Collectors CD-ROM,
1995)* — code and data — and port its observable behaviour to the Atari
Falcon030. Byte-exact reconstruction is evidence for a recovered encoding, not
the definition of port fidelity.

## Mandatory function-level port policy

The hashed shipped DOS executable and its captured execution are the sole
behavioural authority. Reassembly, decompiler output, a recovered source tree,
the JavaScript reference, and 68000 code are evidence or implementations; none
may overrule DOS. For every function represented in browser or target code,
maintain the `METHOD.md` §4.2 function record: DOS identity and evidence,
recovered contract and fixtures, JavaScript/target symbols, and an explicit
difference ledger against DOS. Record and prove even “no difference”; an
unresolved difference is `Unproven` and cannot enter a supported path.

**Exception, recorded in `analysis/translation.md`:** the machine-translated code has no JavaScript reference and no record for each
function. The original itself runs beside it, and every register and every byte written is compared; an instruction without a
proven translation stops the build. What is written by hand, for the Falcon or to be faster, follows the policy above.

Use the connected headless JavaScript replay as the reference gate
(`METHOD.md` §4.3a). Land its DOS-validated fixtures before or with each
supported native slice, and run the same contracts on the target. Optimize
within verified function or subsystem boundaries and retain source IDs,
observable state and side effects. A browser adapter, when in scope, uses
the same core and runner.

## Implementation-source links

Every JavaScript/browser and 68000/m68k function source that implements or exposes a recovered DOS function must carry an adjacent comment or docstring linking to the durable function record and naming the disassembled DOS function symbol plus canonical range/entry (for example, `DOS: FUN_0000_1234; record: <stable-function-record>`). Use the same stable function ID in both implementation sources; a separate map or file-level comment is not enough. Code with no DOS counterpart must say `N/A - platform replacement` or `Target artefact` at the definition.


## Workspace

| Path | Content |
|---|---|
| `Star Wars TIE Fighter (Collectors CD-ROM) (1995).zip` | Source ROM (433 MB). **Never modify.** |
| `game/SWTieCD/TIECD/` | Extracted game (the runtime directory; game expects `C:\TIECD`). **Reference copy — keep pristine.** |
| `game/SWTieCD/cd/SWTIECD.BIN/.cue` | 623 MB CD image (distribution only; game runs from folder copy). |
| `img/` | Built emu images: **`tie.hdd`** (256 MB, MBR + FAT16, boots DOS 6.22, `C:\TIECD` populated — build with `work/build_dos_hdd.py`); `bootprep.img` (genuine DOS 6.22 bootable floppy). `tie-dos.img` is **superseded** (superfloppy, no partition table — that was the `DIR C:` bug). See `analysis/qemu-boot.md`. |
| `Microsoft MS-DOS 6.22 Plus Enhanced Tools (3.5).7z` | Genuine MS-DOS 6.22 install floppies (WinWorld). Extracted to `img/Microsoft MS-DOS 6.22 Plus Enhanced Tools (3.5)/`. |
| `analysis/` | Notes, dumps, format docs (`analysis/<topic>.md`). |
| `work/` | Tools: decoders, the DOS oracle, the checks of the port; modified/reassembled copies for testing. |
| `browser/` | The headless JavaScript reference (`tie-film.js`, `tie-title.js`, `tie-scene.js`, `tie-register.js`, `tie-menu.js`, `tie-tech.js`, `tie-flight.js`); checked by `work/film_check.mjs`, `work/title_check.mjs`, `work/films_check.mjs`, `work/register_check.mjs`, `work/menu_check.mjs`, `work/tech_check.mjs` and `work/flight_check.mjs`. |
| `src/target/falcon/` | The Falcon program `TIE.TOS` (`film/`: the LucasArts logo, the title, the animations, the registration, the main menu, the Tech Room with its 3D ships and the flight's view; `ship.asm`, `stream.asm` and `flight.asm` for the DSP); built by `work/falcon_film.py`, the DSP's parts by `work/ship_dsp.py`, tested by it, `work/stream_dsp.py` and `work/flight_dsp.py`; the flight's view by `work/falcon_flight.py`. `flight/`: a second version of that view, a trial in 16-bit colours which the game does not use: whole frames of the flight, `flight.asm` for the DSP, the rest for the 68030 (list: `analysis/functions/flight.md` §68030), so far in a trial of their own, `trial.s`; `work/flight16_dsp.py`, `work/falcon_flight16.py`. |
| `translate/` | **The whole game for the Falcon:** `Z_TIE__.EXE` translated to the 68030 (`emit.py`), the layer for the Falcon below it (`rt/falcon/`), the reference PC (`pc/`) and the checks (`storm.py`, `states.py`, `blocks.py`, `picture.py`, `frames.py`, `leaf.py`, `tour.py`). Its output is derived from the player's file and is never committed. `analysis/translation.md`. |
| `C:\Users\sasch\Tools\86Box\` | 86Box 6.0 emulator; `roms\` (see its `README.md`), `86box.starter.ini`. |

## Conventions

- `game/` is the untouched reference; all patched/reassembled variants live in `work/`.
- One doc per format/component in `analysis/`; verified header bytes must be quoted, not guessed.
- **Update the docs as you work:** every new finding (format, tool quirk, workflow, next
  steps) goes into the right `analysis/*.md` (status/plan → `analysis/todo.md`) immediately —
  never leave results only in the chat log. Tool-usage lessons go into the doc for that
  tool (QEMU/GDB → `qemu-boot.md`, extender/loader → `DOS4GW-loader.md`/`extender-eval.md`).
- **Mark status explicitly:** every format/code finding carries `RESOLVED` / `PARTIALLY
  RESOLVED` / `IDENTIFIED` / `TBD`. A resolved item records its invariant(s) and the
  verification scope (which files, how many checked). Corrections stay in the doc, dated,
  with the old (wrong) reading quoted (cf. the 9-byte→11-byte thunk-record correction).
- **Record regeneration commands:** every derived artifact (sweep, dump, image) is listed
  in `work/README.md` with the exact command + inputs that produce it.
- **Cross-project lessons:** the transferable methods across the sibling
  projects in the `../../method/README.md` manifest are collected in
  [`analysis/cross-project.md`](analysis/cross-project.md) — read it before
  inventing a method. Generated by `../../method/gen_cross_project.py`; edit
  the body there so all copies stay in sync, and upstream transferable
  findings from here the same way. The port-side phase playbook
  (decode → disassemble+prove → understand → port) is
  `../../method/METHOD.md`. In particular F29
  Retaliator (`../F030F29`) is the strongest source on x86 real-mode
  disassembly strategy (`docs/X86DISASSEMBLE.md`, `docs/RE-WORKFLOW.md`).
  Sibling project `../F030Underworld` (UW1, same
  toolchain) is the mature reference — its `analysis/ghidra.md` (Ghidra 12.1.3 +
  GhidraDosToolbox workflow, patched MZ loader, headless pipeline), `analysis/functions.md`
  (verified-anchor naming method) and `analysis/data-formats.md` (status-board format,
  mirrored here in `analysis/data-formats.md`) are directly reusable. UW1 cites TIE's
  `qemu-boot.md` lessons back — keep both directions updated.
- Verify reassembled output byte-for-byte against `game/` where applicable.
- DOSBox Staging is the dynamic oracle since 2026-12-29 (`work/dos_oracle.py`); 86Box remains for hardware questions.

## Boot chain (verified)

```
run.bat          menu: picks sound (SB16 / MT-32 / SC-55) via CONFIG -set, copies IMUSE.INI, runs TIE.EXE
  └─ TIE.EXE     plain 16-bit Watcom launcher (31 KB, entry 0x110C; the "DOS4G
                 hybrid / 32-bit image @ 0x39EC" reading is withdrawn 2026-08-21 —
                 `analysis/32bit/P1.5-launchers.md`)
       ├─ "Loading TIE-Fighter CD.  Please wait...."; probes \astream\a.wrk
       ├─ detvesa (DETVESA.EXE VESA detection; SciTech UNIVBE prompt block if none)
       └─ exec z_tie2__.exe (args incl. /trebla marker)
            └─ Z_TIE2__.EXE  12 KB Watcom 16-bit guard (genuine MZ): without /trebla →
               "You must run TIE.EXE for TIE-Fighter CD"; else execs dos4gw.exe +
               z_tie__.exe (args /trebla /320; env DOS4GPATH/PATH)
                 └─ Z_TIE__.EXE  THE GAME (see layout below)
                      └─ its own CD check → "ERROR #3: You must insert TIE-Fighter CD"
```

**Chain verified end to end on `img/tie.hdd` (2026-08-20)**: DOS boots, `C:` is
recognised, TIE.EXE reads `c:\tie.cd`, Z_TIE2__ clears its `/trebla` guard, DOS4GW
loads the 32-bit image — and only then does the game's *own* CD detection fail.
`ERROR #3` / `You must insert` appear **only in `Z_TIE__.EXE`** (tree-wide grep),
at img+`0x0A983E`/`0x0A98BF`. It is not the MSCDEX `INT 2F/AX=1500h` check (that
immediate does not occur in the image) and not `CDROM.CFG` (deleting it, as the
disc's `SUPPORT\INSTALL.BAT` does, changes nothing). See `analysis/qemu-boot.md`.

Other executables: `BOOTTIE.EXE` (LucasArts boot-disk maker, Borland C++), `TIEAUTO.EXE`
(auto-launch helper), `INSTALL.EXE`/`INSTLOW.EXE`/`Z_INST__.EXE` (installer),
`IMUSE.EXE` (Interactive Music Environment runtime; `IMUSE.INI` is an IMUSE device table:
FM4.MDR, SB16.WDR, ROLAND.MDR, GUSMIDI.MDR …), `DOS4GW.EXE`, `UVCONFIG.EXE`.
`/trebla` = anti-double-launch marker token passed TIE.EXE → Z_TIE2__ → Z_TIE__
(same check inside game image: "You must run TIE.EXE for the game.\n" @ img+0x0A981A);
`/320` = resolution arg (320×200).
Config: `CDROM.CFG` = `0 8202`, `FOPTION.CFG` = `2`, `INSTALL.CFG` = `2`.
`TIE.CD` = 8 bytes `C:\TIECD`, read by TIE.EXE from the literal path **`c:\tie.cd`**;
on the CD it lives at the **root**, not inside `TIECD\` (so: `game/SWTieCD/TIE.CD`).
Without it TIE.EXE runs the CD installer instead of the game — verified 2026-08-20.

## `Z_TIE__.EXE` — the game (1,031,495 B, MZ stub + standard Watcom LE)

**Master doc: `analysis/ztie.md`** (uwexe-style: identity, layout, address
mapping, open questions, artifacts). Re-resolved 2026-08-21
(`work/audit_headers.py` / `audit_fixups.py` — the "DOS4G OLX hybrid /
private header" model is withdrawn, old readings quoted in
`analysis/DOS4G-header.md`). Essentials:

- **MZ stub** (10.7 KB Watcom 16-bit, entry file 0x36E) + real `e_lfanew` =
  0x2A50 → **standard LE module**: obj1 (code) base 0x10000, file
  `0x3D800..0xE8800`; obj2 (data) base 0xC0000, file `0xE8800..0xFBD47`
  (+ 0x32470 B BSS). Entry obj1+0x7B4E4 → linear **0x8B4E4**, file 0xB8CE4
  (Watcom C/C++32 CRT). Data pages end exactly at EOF.
- **Fixups are the xref index**: 27,438 records, 100 % 32-bit-offset/internal;
  `python work/audit_fixups.py --target=OBJ:OFF` lists every source site
  (raw operands in the file are unrelocated — immediate scans cannot work).
  The old "11-byte thunk records / vector table / entry-stub pair" were all
  fixup-record and header structures misread.
- Functions: `analysis/32bit/functable_v2.txt` (4,030 fns, 84.6%; addresses
  valid as file offsets — runtime column superseded); string pools
  img+`0x0A9800..0x0AB600` (startup/CD/IMUSE: `/trebla`, `You must run TIE.EXE…`),
  img+`0x0B9000..0x0BE000` (scene .WRK paths), `.TFR`/`__temp__.tfr` @ 0x0BACE4
  (`img+X` = file 0x3F000+X, a pure file-offset alias).

## Data formats — status board: **`analysis/data-formats.md`**

One-line status per area (detail, verified bytes, invariants, and open questions
live in the status board — keep this list in sync with it):

- **Resolved:** `STRINGS.DAT` (695 strings; `analysis/STRINGS.DAT.md` + `.txt` +
  `decode_strings.py`), `.PAL` (raw RGB triplets), **`.LFD`/`.LFB` container + 10 of its
  15 record types** (P2.1, 2026-08-22 — master doc `analysis/LFD.md`, tools
  `work/lfd*.py`): records are `{char type[4]; char name[8]; u32le length;}` + payload,
  105 files carry an `RMAP` index record and the 70 in `CP320/`+`CP640/` do not; verified
  over 175 files / 2,184 records with 0 failures (`python3 work/lfd_audit.py
  game/SWTieCD/TIECD`). `DELT`/`ANIM`/`PLTT`/`TEXT` decoded at all-records scope
  (whole tree → 5,835 PNGs); **`PANL` structure only** — the old pixel model was
  withdrawn 2026-08-22 as plausible-but-wrong (`LFD.md` §5), `VOIC`+`BLAS` are standard Creative VOC v1.10, `GMID` (and
  the standalone `.GMD`) standard `MIDI`+`MDpg`/`MThd`/`MTrk`; **`FILM`** 149/149 (the
  scene sequencer — its block list pairs a `PLTT` with a `DELT`, resolving 86 % of the
  ambiguous cases; operations are `{len, opcode, args}`, corrected 2026-12-29, and what
  the image, palette and view operations mean is resolved, `LFD.md` §6b; the sound ones
  are TBD). `.LFB` = same container
  (depth hypothesis refuted); RES320 vs RES640 differ only in 10 `XACT` sprites.
  `SHIP` 234/234 with its geometry (78 unique models; spans must be read unsigned;
  `analysis/renderer.md`, `work/ship.py`), `FONT` 5/5 (`analysis/functions/menu.md`).
  `RESOURCE/SPECIES*.LFD` is a third model variant, not a copy (26 of 78 `SHIP` records
  differ from `RES320`/`RES640`, which agree on all 78).
  **`.WRK`** (`ASTREAM`): streams of whole pictures, 25 files (`analysis/functions/films.md`; ~~audio~~, corrected 2026-12-30). `.TFR`: a pilot's
  record, in part (`analysis/functions/register.md`; ~~high scores~~).
  Still TBD there: `MASK`, `XACT`, `BMAP`, `MTRX` and the
  `FILM` sound operations (`LFD.md` §9).
- **Identified (container verified, records TBD):** `.TIE` missions (76×; briefing text
  @ ~0x15), `.FNT` 8×8 fonts.
- **Observed (TBD):** `.PNL`/`.INT` cockpit UI, custom `.ICO`/`.ANI`/`.FLC`,
  `.LBM` (assumed standard, unverified).
- Config/media dirs: `MT32/`, `SB16/`, `SC55/IMUSE.INI` (IMUSE variants copied by
  `run.bat`); `CREDITS.TXT`; backups `SCENE11.BAK`/`TIESPCH2.BAK`; stray `TEMP.FLC`.

## Toolchain (Windows-native)

| Tool | Status | Use |
|---|---|---|
| Rizin (`rz-*`) | **macOS: 0.9.1** (Homebrew, installed 2026-08-22) · Windows: 0.8.2. **Three 0.8.2 gotchas do NOT apply to 0.9.1** (re-tested): `-c` *does* parse `;`-chained commands, `aa` does *not* hang on a raw binary (`rizin -q -b 32 -c 'aa; afl~?'` returns in seconds), and `iz`'s vaddr column is no longer garbage (paddr == vaddr on a raw file). New 0.9.1 gotcha: `iz`/`rz-bin -z` on a headerless file fail with `failed to init section header` / `No binary object currently selected` — use **`rz-bin -zz`** (9,202 strings on `work/z_tie_32.raw`) or `rz-bin -F any -z`. | disassembly; LE/DOS4G loader; script via `rizin -c` |
| Python 3 + capstone 5.0.7 | installed | scripting, format decoders, quick disasm |
| 86Box 6.0 (`C:\Users\sasch\Tools\86Box\`) | installed, **BIOS ROMs in place** (§86Box test machine; still missing: `mt32-rom.sfs`, DOS image) | dynamic testing: 486DX2-66 + S3 Trio64 (no sound card set up; the sound is compared on the reference PC of `translate/pc`) |
| DOSBox Staging 0.83.1 (`AppData\Local\Programs\DOSBox Staging\dosbox.exe`; 0.82.2 has no HTTP interface) | installed | **the dynamic oracle: the game runs in it, CD check included** (`work/dos_oracle.py`, `work/dos_capture.py`; `analysis/qemu-boot.md` §DOSBox Staging) |
| ffmpeg | installed | FLI/FLC decode experiments |
| 7-Zip (`C:\Program Files\7-Zip\7z.exe`, not on PATH) | installed | archives (used for `work/cd_probe`) |
| ImHex | **to install** | hex edit / verification aid |
| Ghidra 12.1.3 (Windows `C:\tools\ghidra_12.1.3_PUBLIC`; **macOS Homebrew `/opt/homebrew/Cellar/ghidra/12.1.3/libexec`**, headless at `libexec/support/analyzeHeadless`, needs `JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home` since openjdk is keg-only; `brew` links only `ghidraRun`/`pyghidraRun`, so `which ghidra` finds nothing) | installed, **no PyGhidra on either host** (`.py` postScripts fail headlessly — use `.java`; re-confirmed on macOS 2026-08-22) | decompiler for the 32-bit image, per-object Raw Binary x86-32 import (`analysis/functions.md`); GhidraDosToolbox (shared w/ UW1, patched) is 16-bit-real-mode-only and not used for TIE's 32-bit object. **The function table is not reproducible across runs** — the macOS rebuild gave 3,529 functions vs the Windows run's 3,186 (`functions.md` §5b) |
| MSYS2 `C:\msys64\mingw64\bin` — gcc 16.2, **gdb 17.2**, binutils 2.47 (objdump/strings/as/ld) | installed | objdump+strings / **interactive debugging** (gdb 16/32-bit x86) / reassembly |
| QEMU 11.1.0 `C:\Program Files\Qemu\` (`qemu-system-i386`, `qemu-img`) | installed | dynamic oracle with GDB stub (`-s` → `gdb target remote :1234`), raw disk images shared with 86Box. **Windows build is stripped: no `-soundhw` (audio), and the serial sink is a no-op** (chardev `file:` stays 0 bytes) → observe headless via files written to the image or GDB memory. See `analysis/qemu-boot.md`. |
| nasm (macOS `/opt/homebrew/bin`; Windows `C:\msys64\mingw64\bin`, not on the default PATH) | installed | **reassembly ratchet** (`work/ratchet16.py`, `analysis/reassembly.md`) — MZ stub byte-exact at 83.5 % net, the 700 KB 32-bit object at **93.2 % net** (data-guarded; earlier ungarded figures were inflated), and the **whole EXE reassembles byte-identically at 99.9 % emitted from source** (only 1,154 B of headers copied; obj2 emitted typed via `work/type_obj2.py` — `work/build_ztie.py`); keystone turned out unnecessary |
| ZRDX (`work/zrdx`) + DOS/32A v9.12 (`work/dos32a`, prebuilt `binw/dos32a.exe` + `sb.exe` binder, Apache-like license) | installed (source clones) | evaluated as DOS4GW replacements — **both rejected as drop-ins** (see `analysis/extender-eval.md`); best template for the custom mini-DOS4G-OLX loader; dos32a.exe usable as on-target DPMI host |

Ghidra workflow (corrected 2026-08-21 — the old "one blob at 0x3F000" reading
is superseded): import **per object at its own base** — obj1 (code) Raw Binary
x86-32 at linear `0x10000` from file `0x3D800`, obj2 (data) at `0xC0000` from
file `0xE8800` — seed function starts from the sweep+fixup seed list, decompile,
name from verified anchors only. No GhidraDosToolbox needed (16-bit-real-mode
only, doesn't apply to this 32-bit flat object); **this install has no
PyGhidra**, so postScripts must be plain `.java`, not `.py`. Full pipeline,
regeneration commands and the first applied naming pass: `analysis/functions.md`.
Naming-method precedent (verified anchors only): `../uw/analysis/functions.md`.

## 86Box test machine

See `C:\Users\sasch\Tools\86Box\roms\README.md` + `86box.starter.ini`:
486DX2-66, 8 MB, S3 Trio64 (VESA), DOS with `himem.sys`, `C:\TIECD` = `game\SWTieCD\TIECD`.
~~No sound card in the first implementation (user decision).~~ The owner asked for sound on
2026-12-31 and the Falcon has it (`analysis/translation.md` §Sound); this machine has no card yet:
add SB16 when it is needed (86Box supports it; this QEMU build doesn't).
**ROMs in place** (VOGONS Vintage Driver Library, vogonsdrivers.com): 4× 486 BIOS images
(Phoenix WinPro 486e, Award SIS 486G, FIC 486 VIP ×2). Missing: `mt32-rom.sfs` (mt32.com), DOS image.
First-boot checklist: VESA detected → main menu (320×200) → cutscene (`A.WRK`) →
mission `B1M1FM.TIE`. (Audio checks deferred with the sound card.)

## QEMU headless boot & diagnostics (verified lessons)

**These runs are without a sound card** (the first implementation had none, by the owner's decision;
superseded 2026-12-31) — QEMU: pass no sound device (the build doesn't support `-soundhw` anyway); 86Box: start
the machine without SB16/MT-32. Note: `run.bat` has **no "no-sound" option** (only
SB16 / MT-32 / SC-55 via `CONFIG -set` + IMUSE.INI copy) — for a silent first run, exec
`TIE.EXE` directly, or pick option 1 (SB16, `mididevice=default`) with no card present
and see whether the game/IMUSE degrades gracefully. Fallback if the game refuses to start
without a sound driver: attach an SB16 (86Box or DOSBox Staging, since this QEMU build
has no audio).

Full byte-level detail + probe sources: `analysis/qemu-boot.md`. Key gotchas that cost
hours, verified against QEMU 11.1.0 (Windows) + MSYS2 gdb 17.2:

- **This QEMU build is stripped**: no `-soundhw sb16` ("invalid option"), and the
  **serial sink is a no-op** — `-serial file:` and modern `-chardev file,id=… -serial
  chardev:…` both leave the file at **0 bytes** even after ~1000 executed `out 0x3F8`
  (confirmed via GDB: EIP parks at the `jmp $` right after the OUT). **Headless
  observation = write files to the image** (`ECHO … > A:\LOG.TXT` in AUTOEXEC.BAT),
  then read offline with `mtype`; or inspect memory via GDB.
- **Working images** (in `img/`): **`tie.hdd`** = 256 MB, MBR + FAT16 partition at
  LBA 63, genuine DOS 6.22 boot record — **boots to `C:` with `C:\TIECD` populated**
  (`work/build_dos_hdd.py`); `bootprep.img` = genuine DOS 6.22 Disk1 (bootable floppy).
  **Floppy `A:` boots** under SeaBIOS *and* the two genuine 486 BIOSes
  (`-bios roms/phoenix_winpro486e_103.bin`, `-bios roms/award_sis486g_fullyes.bin`);
  AUTOEXEC batches run and write files.
- **~~`C:` (IDE) is NOT recognized by DOS~~ RESOLVED 2026-08-20.** The old reading
  ("rejection is DOS-side; suspect CHS truncation or `AH=48`") was wrong. Real cause:
  `tie-dos.img` was a **superfloppy** — FAT at LBA 0 with *no MBR partition table* —
  and DOS assigns drive letters to partitions enumerated from that table, so a
  partitionless fixed disk gets no letter. Its BPB was also broken (`rootent=0`,
  `total32` > the drive's CHS size). Fixed by building a real partitioned disk; the
  five invariants are asserted at build time in `work/dosimg.py`. See
  `analysis/qemu-boot.md`.
- **Headless runs end themselves**: `C:\QUIT.COM` writes to QEMU's isa-debug-exit
  port (0xF4) → exit code 21. This supersedes the `probe*.com` / `sendkey` work.
- **mformat's boot sector is QEMU-incompatible** (hangs at `rep movsw`, `0x7c4f`, CX=256
  never decrements). Use a genuine DOS 6.22 boot sector instead.
- **mtools gotchas**: `mtype`/`mcat` on a **missing** file dump the raw image (looks like
  content but is the image) — verify existence with `mdir` first. `mcopy -o` to overwrite.
  `mformat -F -i img` (no drive letter) works despite broken MTOOLSRC.
- **GDB without a target executable mis-decodes** 16-bit real-mode code as x86-64. Trust
  raw byte dumps + explicit register reads, not GDB's disassembly.
- **Parked machine state** = EIP `0xFF53` (SeaBIOS region) with a blank text screen =
  boot-failed/halted.
- **GDB timing**: always pass `-s` (opens :1234). `-S` halts at reset (needs `continue`).
  Boot/failure happens in seconds; a late attach is fine *if the machine has parked*, but
  attaching with `-s` while the machine is mid-boot can perturb the boot (one run parked
  mid-boot and the batch never ran).
- **QMP `sendkey`** (`-qmp tcp:127.0.0.1:4444,server=on,wait=off`,
  `human-monitor-command sendkey <k>`) works but is **timing-sensitive** — interactive
  FDISK keying is unreliable (keys get eaten by the `A:\` prompt).
- **Hand-assembled 16-bit COM** (raw bytes, no header; all regs zero at entry) is a good
  probe vehicle for INT 13 / INT 21 file I/O. Watch inline-opcode correctness (one attempt
  had a bad `FBC1` = #UD).
- **Resolved:** DOS rejected `C:` because the old image was a superfloppy with
  no partition table. The current MBR + FAT16 `tie.hdd` boots and exposes `C:`;
  see `analysis/qemu-boot.md`. Do not revive the superseded probe task.

## Next steps

**Full plan: `analysis/todo.md`** (P1 static → P2 data decoders → P3 dynamic oracle →
P4 reassembly). Game-image master doc: **`analysis/ztie.md`** (open questions §7 =
the P3.2 checklist). Data-format status board: **`analysis/data-formats.md`**.
Those local labels support the shared method: P2 establishes decoded inputs,
P1/P4 supply disassembly proof, P3 supplies runtime understanding, and a
Falcon implementation must still pass the shared Port gate.
Derived-artifact index + regeneration commands: **`work/README.md`**. Keep this section
thin — detail lives in those docs (avoid drift between the two).

**Done:** LFD container + 8 record types + PANL structure (P2.1–d, `analysis/LFD.md`);
**source-module map + (file,line) anchors** — 38 C modules from the image's assert
strings (0 overlapping spans, 787 of 3,529 functions attributed) and **1,286 (file,
line) pairs** from the trace logger at 0x9F20C, validated by 0.2 % out-of-order pairs
(`analysis/functions.md` §5c, `work/module_map.py --lines`); extender eval (→ mini-loader plan, `analysis/extender-eval.md`); STRINGS.DAT
(decoded); LE/DOS4G header + DOS4GW ground truth (P1.1, `analysis/DOS4GW-loader.md`);
32-bit functable v2 (P1.2, 4,030 fns / 84.6%); TIE.EXE + Z_TIE2__ mapped (P1.5);
DETVESA LE audit (P1.7); `C:` drive fix (P3.1) + DOS/32A retest (P3.3) — boot oracle
works end to end in QEMU up to the game's own (fully traced) CD check, and the game itself
runs in DOSBox Staging (P3.2, 2026-12-29); **the LucasArts logo, first port slice**
(P5.1, `analysis/functions/film.md`: recording of DOS, `browser/tie-film.js` and
`src/target/falcon/film/` agree on every picture and palette); **the main menu** with its mouse
(P5.3, `analysis/functions/menu.md`); **the Tech Room** with all 66 ships, drawn by the DSP in every
frame, by the 68030 where there is none (P5.4 in part, `analysis/functions/tech.md`); **the registration** of the
pilots with their `.TFR` files (P5.4 in part, `analysis/functions/register.md`); **the title and all animations** (P5.2, `analysis/functions/title.md`,
`films.md`), the CD's streams decoded by the DSP; `SHIP` geometry and `FONT`; **recorded flights** with every
pixel of the view explained (`work/dos_flight.py`, `analysis/renderer.md` §In flight); **the flight view's reference in
JavaScript**, the same steps and pixels as DOS in 1,315 frames (P5.5, `analysis/functions/flight.md`); **the flight's view on the Falcon** with the
DSP, 1,314 of these pixel for pixel, from the memory of the recordings (`work/falcon_flight.py`, `analysis/dsp-3d.md` §Scene); **a second version of it in 16-bit colours**, a trial: 266 recorded frames right
from the game's state alone (`work/falcon_flight16.py`, `analysis/dsp-3d.md` §The trial in 16-bit colours); **the whole game** by translation, all rooms and
the flight in 320×200 and 640×480 with its briefing and debriefing, checked beside the original (P5.4, P5.5 but for speed, `analysis/translation.md`), **with its music and sound effects** from the game's own drivers; Ghidra
per-object import pipeline + naming: **804 of 3,528 functions (22.8 %)** — 786 from the
source-module map, 18 hand-verified (P1.3 partial, `analysis/functions.md` §4b).

**Next (suggested order):** a real Falcon ∥ speed of the game's logic and of the opening's films ∥ joystick ∥ **P1.3 continuation** (semantic naming from string-xref
anchors + FILM-opcode module reads + obj2 typing, `analysis/functions.md` §6) ∥ **P2.1d** LFD record
types still open — `MASK` → `XACT`/`BMAP`/`MTRX`
(`analysis/LFD.md` §9; P2.1 and P2.1b are done). The ATAPI-driver route is not needed
for DOSBox Staging and still needs sign-off for QEMU. P1.4/P1.6 and P4.2 (byte-exact harness) can slot in anytime;
P4.1 (CD image check) gates 86Box testing.

## Cross-port documentation rule

When a change or investigation establishes a confirmed finding, correction,
tool/workflow lesson, or other fact that can help more than this repository,
update the authoritative shared documentation in the same session and
regenerate any derived copies. Always do this; do not leave transferable
findings only in chat, code, or generated output. Keep project-specific details
in the local canonical document and upstream the reusable rule with its
evidence, scope, and status.
