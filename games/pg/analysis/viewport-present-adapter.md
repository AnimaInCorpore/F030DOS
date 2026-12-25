# Falcon viewport-to-planar adapter

Status: PARTIALLY RESOLVED. `pg_present_viewport` in
`src/target/falcon/viewport-present.s` is a target-only display adapter, not a
DOS function or a port of the complete `sub_000481AB`/`sub_0004A485` path.
It reads a little-endian object-2 viewport record, resolves the selected
back-buffer descriptor and its target virtual pixel pointer, constructs the
native descriptor and rectangle expected by `gfx_copy_rect`, and copies the
selected rectangle to a 640×480 chunky screen buffer. Its ABI takes the arena,
chunky screen, viewport index and destination bounds; it returns zero on
success or -1 for refused inputs. It preserves the other target registers.

The supported fixture domain is the captured back buffer, valid viewport index,
639×479 inclusive descriptor bounds, no shadow, and an unclipped 1:1 copy.
Other bitmap identities, clipped or stretched copies, shadow buffers and
invalid requests remain Unproven; refusal is target behavior, not a claim about
DOS failure semantics. The adapter's logical-to-physical mapping depends on
`startup-bitmap.s`; target virtual pointers are platform representations, not
DOS pointer equality. No Videl mode switch, palette programming, display timing,
interrupt synchronization or physical video output is implemented here.

The test begins with `sub_0001039E_graphics` constructing the target back-buffer
descriptor and backing storage. It stages six source rectangles from the
original `VESA480.DLL` export-11 captures in `tests/fixtures/dos-draw.json`
(PANZER.EXE SHA-256 `115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86`),
constructs corresponding DOS-layout viewport bounds, and calls the adapter.
Falcon030 4 MB Hatari matches all 28,070 captured destination bytes. The
fixture data supplies the source pixels; it does not execute the original game
renderer or claim the selected startup chain produced those pixels.

After the first copy, the fixture converts the whole chunky screen with
`gfx_c2p_groups`. All 307,200 planar bytes match an independent host encoding
of a synthetic screen: the captured first destination rectangle on an otherwise
zero background. This checks the target copy-to-planar data path; it is not a
DOS planar capture or evidence of the Videl output. Two target-only rejection
checks (out-of-range viewport and unequal rectangle spans) return -1 and leave
the entire chunky screen unchanged. Performance, real-hardware behavior, the
complete present path and playable boot remain Unproven.

```text
python3 tools/check-native-viewport-present.py --out build/viewport-present-new
node tests/draw-reference.mjs
```

## Active Videl path and restoration — 2026-10-27

`src/target/falcon/videl-adapter.s` now connects the tested target chunky
buffer to XBIOS mode setup, `gfx_c2p_groups`, an aligned physical video buffer,
and `VsetRGB`. The fixture uses `sub_0001039E_graphics` to create the back
buffer, stages the six original driver source rectangles, presents them through
`pg_present_viewport`, and converts the first resulting synthetic screen into
the active Videl buffer. It is still a fixture, not a continuous game or a
port of the game's complete present path.

Falcon030 4 MB Hatari runs pass for RGB and VGA monitors. Each matches 28,070
DOS-captured rectangle output bytes and all 307,200 active-buffer planar bytes
against independent host encoding; the XBIOS physical base agrees with the
Videl base registers, and all 256 hardware palette slots match the supplied
fixture values after Videl's six-bit truncation. The palette comes from the
Poland tactical screenshot: 164 entries correspond to observed indices, while
the others are synthetic zero and are not claimed as recovered DOS colors.
Every pixel index in the displayed synthetic screen is among the observed
indices. The background outside the captured rectangle is synthetic zero.

The adapter saves the preexisting mode, physical/logical screen bases and
Videl palette, and restores them on `pg_videl_end`. Separate RGB and VGA
Hatari runs verify the before/after values returned by XBIOS for all 256
palette entries, mode and both bases. The active-display debugger tests stop
before restoration; the restoration tests are separate runs. The adapter
accepts the tested RGB and VGA monitor types and refuses others. Palette
transitions during game execution, refresh synchronization, other palettes,
actual physical display behavior and gameplay remain Unproven. The converter
is not yet performance-qualified for a real-time game.

```text
python3 tools/check-native-viewport-videl.py --out build/viewport-videl-rgb-new --monitor rgb
python3 tools/check-native-viewport-videl.py --out build/viewport-videl-vga-new --monitor vga
python3 tools/check-native-viewport-videl.py --out build/viewport-videl-restore-rgb-new --monitor rgb --restore
python3 tools/check-native-viewport-videl.py --out build/viewport-videl-restore-vga-new --monitor vga --restore
```

## Resource-rendered compositor input — 2026-10-27

A separate selected 4 MB fixture now feeds this adapter pixels produced by the
translated compositor reading the original four shape resources, then invokes
`pg_videl_show` after each selected viewport copy. Four DOS indexed screen
snapshots and four independently encoded planar frames match in both RGB and
VGA Hatari runs; final Videl base and palette registers also match the supplied
values. The compositor, screen and palette evidence come from separate DOS
captures, with checked shared indexed state and observed palette coverage.
Full present/cursor behavior, actual hardware and continuous gameplay remain
Unproven. See `analysis/resource-compositor.md` for the full boundary.
