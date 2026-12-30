# Publication status

Prepared 2026-10-14 from the committed HEADs of the thirteen F030 DOS port
repositories and F030Method; `sources` in
[publication-inventory.json](publication-inventory.json) names the imported
commit of each. F030WC1 was added the same day at the owner's request, after
its working tree got a first commit (disks and build trees ignored); this
reverses the earlier "publication skipped" decision recorded in F030Method.

Status: **public** since 2026-10-14, at the owner's decision, with release
`v0.1-preview` (tagged at d32bd12); `v0.2-preview` followed on 2026-10-18 with
Comanche's 68060 music build under its new licence. The rights review below (blocker 1) was the
owner's call and was not done item by item. License: `games/comanche` is
GPL-3.0-or-later since F030Comanche 2e71c63 (2026-10-18, the owner's decision,
so the 68060 build with F030OPL2's GPL music can be released); it covers the
port's own work, not the original game, and not the third-party tools the
development repository keeps (its README lists them). Everything else: none
chosen; all rights reserved.

## Preparation

Since 2026-11-18, F030DOS has housed the ports under `games/` and the shared
method under `method/`. The inventory retains the former standalone
repositories' provenance. Register new files in either directory before
staging them. Local recovery backups retain the standalone histories and
private data. Descent followed on 2026-12-30 from its standalone repository,
commit c87667d: 30 candidates, no file failed the screen.

- The initial import created a fresh history from the development repositories'
  commits on 2026-10-14. The consolidation brought later screened source and
  working changes into the same tree.
- The first import screened 3,105 committed paths: 842 candidates, 1,793
  local-only and 470 excluded, recorded per path with the reason. The
  decisions are screening results, not legal findings. WC1 added 52
  candidates; none of its committed files failed the screen.
  - Local-only by location: `game/`, `assets/`, `img/`, captures and recorded
    fixtures, Ghidra projects and exports, reassembly output, extracted or
    unpacked data, listings, vendor toolchains (DOSBox, Hatari and vasm
    binaries, TOS ROMs), build output, and every binary or non-text format
    (MS-DOS 6.22 floppies, manuals as PDF, LFD/ARC/LZH game files).
  - Excluded by content: text with more than 400 lines of x86 code, decompiler
    output, more than 64 lines of literal data, a 512-element numeric array, a
    long hexadecimal payload, oversized generated text, string dumps of the
    game program; vendored DOS/32A and ZRDX extender sources (own licenses).
  - Comanche's `reference/` (a copy of F29's documents) and PanzerGeneral's
    DOS-recorded `tests/fixtures/` and register trace are local-only.
- One content screen was overridden after review: `games/f29/src/sincos.s`, a
  computed table (all 4,500 longs equal `round(sin(2*pi*i/3600)*2^31)` within
  257, float32 rounding; F29's own table is 1,024 words).
- Comanche, F29, POR and WC1 build from this copy. Comanche's, F29's and
  WC1's programs built here are byte-identical to the ones built in their
  development repositories (2026-10-14).

## Open items

1. **Provenance and rights review.** Analysis documents, function records and
   the ports' sources quote addresses, constants and short code fragments of
   the originals by design (every routine cites the DOS routine it came
   from). Whether that is acceptable, and where the limit lies, is an owner
   decision; the mechanical screen only removes the bulk forms.
2. **Comanche: resolved for the release check.** The first version of this
   entry said `comanche.tos` carried about 3.5 KB of `COMANCHE.EXE`; that was
   only what the 32-byte block check could see. Measured on the generated
   source it was about 90 KB: 13 KB copied verbatim from the executable
   (sine, menu font, menu and debrief text, roster defaults, bearing tables),
   9 KB of sprite ramps, and 69 KB computed from `HIGH.DTL`. Since F030Comanche
   d9047fd/16cae99 (2026-10-14) all of it, and six small tables the sources
   carried, is read from the player's `COMANCHE.EXE` (LZEXE-unpacked on the
   Falcon) and `.DTL` at startup; the program shrank from 142,892 to 52,833
   bytes, and a Hatari dump shows all 44 loaded tables byte-identical to the
   former ones. The JS reference's two extracted tables (blocker 4) remain.
3. **WC1: resolved for the release check.** Since F030WC1 98493d2
   (2026-10-14) the title text, `get_right_shape()`'s frame/flip rows and the
   explosion debris sets are read from the player's `WC.EXE`; `wc1.tos`
   contains no 32-byte block of it. Smaller transcribed DGROUP tables remain
   in `src/resources.c` (cockpit lights, canned title sequences, the
   EXPLOSION1 animation, Hornet hardpoints; listed in
   `games/wc1/analysis/wcexe.md`) and are part of the rights review.
4. **Regeneration gaps.** Comanche's JS reference uses two tables extracted
   from the DOS image (`jsComanche/object-bearing.js`, `sine-q31.js`), which
   are excluded; the reference needs a generator that reads the player's copy.
   PanzerGeneral's contract tests need their DOS-recorded fixtures.
5. **Dependencies.** Builds need F030Arcade's `third_party/` (vasm, vlink,
   ASM56000, TOS images, patched Hatari); F030Arcade's own publication is in
   review. Comanche's build needs Python `capstone`; Descent's assembles one
   file of F030TREX (public).
6. **Historical references.** Older records may name the former standalone
   repositories when citing a path or revision from before consolidation.

7. **Descent: derived from released source.** `games/descent/logic` is partly
   derived from Parallax's source release, which stays local. Its licence allows
   derivative works for non-commercial, revenue-free use only. `rays.c` follows
   `FVI.C` closely, some 45 lines word for word; the other files are listed in
   [the port's README](../games/descent/README.md#source-and-licence). The
   mechanical screen does not detect this.

## Checks

```sh
python3 tools/publication.py check            # the index
python3 tools/publication.py check --history  # every commit
python3 tools/publication.py check --ready    # also fails until status is approved-for-publication
```
