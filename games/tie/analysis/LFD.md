# `.LFD` / `.LFB` — the LucasArts resource container (todo P2.1)

**Status: RESOLVED (container) + RESOLVED for 8 of 15 record types;
`PANL` structure-only, `SHIP` header-only.**
Decoded 2026-08-22 from the bytes alone; every model below was validated over
**every record of that type in the whole tree** (`game/SWTieCD/TIECD`, 175
files, 2,184 records), not on samples. Regression check:

```
python3 work/lfd_audit.py game/SWTieCD/TIECD      # exit 0 == every invariant holds
```

Current output (2026-08-22):

```
files: 175   with RMAP index: 105   without: 70
DELT 370 decoded 370/370      SHIP 234  header only (234/234)
ANIM 355 decoded 355/355      MASK  70  consumer identified; encoding TBD
PLTT 296 decoded 296/296      XACT  56  (TBD)
VOIC 239 decoded 239/239      BMAP  26  (TBD)
GMID 179 decoded 179/179      FONT   5  (TBD)
FILM 149 decoded 149/149      MTRX   5  (TBD)
BLAS 103 decoded 103/103
PANL  70 structure 70/70
TEXT  27 decoded  27/27
failures: 0
```

Tools: `work/lfd.py` (container), `work/lfd_delt.py` (payload decoders),
`work/lfd_extract.py` (→ PNG), `work/lfd_audit.py` (whole-tree check).

## 1. Container — RESOLVED

A `.LFD` is a flat chain of records, each a 16-byte header followed by its
payload. There is no directory of file offsets and no alignment or padding.

```
struct LfdRecord {
    char  type[4];      // 'RMAP' 'DELT' 'ANIM' 'PLTT' 'PANL' 'MASK' 'TEXT'
                        // 'VOIC' 'BLAS' 'GMID' 'FILM' 'SHIP' 'XACT' 'BMAP'
                        // 'FONT' 'MTRX'
    char  name[8];      // zero-padded ASCII, not NUL-terminated when 8 chars
    u32le length;       // payload bytes, excluding this 16-byte header
};                      // followed by `length` payload bytes
```

**Correction (2026-08-22).** The previous reading in `data-formats.md` —
*"`[u32 "RMAP"] [ascii "resource"] [u8 version (30|50|70)]` then
`N × (type(4) + name(12) + offset(4))`"* — is **withdrawn**. The name field is
**8** bytes, the trailing u32 is a **length**, not an offset, and there is no
version byte: the `30|50|70` bytes read as a "version" were the low byte of the
first entry's length field. `RMAP` is not a header, it is an ordinary record
that happens to come first.

Verified invariants (all 175 files):

1. Records chain contiguously from offset 0; the last one ends **exactly** at EOF.
2. **105 files open with an `RMAP` record.** Its payload is the index: a copy
   of every following record's 16-byte header, in file order. Length is always
   a multiple of 16, the entry count always equals the record count, and every
   entry matches its record's `(type, name, length)` byte for byte.
3. **70 files have no `RMAP`** — all of `CP320/` and `CP640/`; they start
   straight at the first `PANL`. This is a per-directory split, not a defect.
4. `.LFB` is the same format as `.LFD` (see §7).

## 2. `PLTT` — palette range — RESOLVED (296/296)

```
u8 first, u8 last            // inclusive palette index range
u8 rgb[3][last-first+1]      // one RGB triplet per index, in order
u8 k                         // count of 4-byte trailer entries
u8 trailer[4][k]
```

Component bytes span the full `0x00..0xFF`; they are **not** stored in the
6-bit VGA DAC range. The cockpit loader at `FUN_00043B6C` shifts the loaded
palette bytes right by two before the active cockpit palette is used, so the
runtime VGA-facing values are 6-bit. The trailer semantics remain TBD.

`k` is **0 in 293 of 296** records. The three with `k > 0` are:

| record | k | trailer bytes |
|---|---|---|
| `RESOURCE/CITY.LFD` `PLTT:palace02` | 2 | `32 01 d0 d1` · `32 07 d2 d6` |
| `RESOURCE/CITY.LFD` `PLTT:flash1` | 2 | `32 01 d0 d1` · `32 07 d2 d6` |
| `RESOURCE/CREDITS.LFD` `PLTT:colors` | 1 | `32 13 8f 60` |

Their semantics are **TBD** — three samples is too thin to name the fields, and
both `CITY.LFD` names (`flash1`, `palace02`) plus the shared leading `0x32`
would make "colour-cycling range" a guess, not a reading. Left undecoded.

## 3. `DELT` — sparse paletted bitmap — RESOLVED (370/370)

```
i16 left, top, right, bottom          // inclusive bounding box, screen coords
repeat until a u16 0x0000 terminator:
    u16 v                             //  v>>1 = pixel count of this span
    i16 x, y                          //  span start, absolute screen coords
    if (v & 1) == 0:  u8 px[v>>1]                 // raw
    if (v & 1) == 1:  RLE, until v>>1 pixels emitted:
                          u8 op
                          op & 1 :  (op>>1) copies of the next byte
                          else   :  (op>>1) literal bytes follow
```

Every payload ends exactly at its terminator — no trailing bytes anywhere.
Spans are sparse: a pixel no span covers is **transparent**, and only **77 of
370** records cover their whole bounding box (the rest are cut-outs composited
over a background). Both encodings are in use: 46,637 RLE spans vs 33,593 raw.

Proof beyond the invariants: `RESOURCE/AWARDS.LFD` `DELT:medlroom`
(320×200) renders as the Imperial medal-ceremony hall, in correct colours,
using its own same-named `PLTT`.

## 4. `ANIM` — DELT sequence — RESOLVED (355/355)

```
u16 frameCount
frameCount x { u32le length; u8 delt[length]; }   // each a §3 DELT payload
```

5,467 frames total; frame counts run 1..176. Each frame carries its own
bounding box, so frames may differ in size and position.

**Two degenerate frames exist in the tree** and are data, not a decode error:
`RESOURCE/EMPIRE.LFD` and `RESOURCE/INSTALL.LFD`, both `ANIM:cursors` frame 4 —
a 10-byte payload whose box is `(15973, 15960, -27, -40)` followed immediately
by the terminator, i.e. no spans. `lfd_extract.py` skips them by name in its log.

## 5. `PANL` — cockpit panel — **STRUCTURE RESOLVED, PIXELS NOT** (70/70)

**Correction (2026-08-22). The previous reading was wrong and its images were
wrong-but-plausible** — the exact failure mode `F030Method/METHOD.md` warns
about. Withdrawn:

> ~~"No header at all; a byte stream, laid out row by row from the top left:
> `0xFD cnt val` = run of `cnt` pixels of colour `val`; `0xFE` = end of row, the
> rest of the row is transparent; anything else = one literal pixel. … no row
> ever exceeds [the screen width]. Row counts land on exactly two values per
> resolution … 190 / 201 / 457 / 481."~~

That model ignored two escape bytes, so it desynchronised on the **29,070
`0xFC` opcodes** in the tree and rendered them as pixels. The extra row in
190/201/457/481 was the desynchronisation showing up as an unterminated
remainder.

The truth comes from the blitter, **`FUN_0004977C`** (1,561 B, found by scanning
every validated function start for `cmp` against `0xFD`/`0xFE`; it is the only
one that handles both). Its row loop is literally:

```c
while ((b = *p) != 0xfe) {
    if      (b == 0xfb) { bias = p[1];              p += 3; }
    else if (b == 0xfc) { x += tbl1[p[1]]; ...      p += 2; }
    else if (b == 0xfd) { w = *(u16 *)(p + 1);      p += 3; }
    else                { w = (b & mask) | (((b >> shift) + bias) << 8); p += 1; }
    ...                                     /* emit: low byte -> width table,
                                               high byte -> colour          */
}
p++;                                        /* consume the 0xFE */
```

So the opcode set is:

| byte | size | meaning |
|---|---|---|
| `0xFB` | 3 | sets a **colour bias** added to subsequent literals |
| `0xFC` | 2 | **advances the x position** via two runtime tables (a transparent skip) |
| `0xFD` | 3 | **run**: u16 operand — low byte indexes a width table, high byte is the colour |
| `0xFE` | 1 | end of row |
| `0xFF` | 1 | **end of panel**, followed by 0–2 bytes of `0x0A` padding |
| else | 1 | **literal**, split by a mask/shift held in the panel struct into (width index, colour) |

Verified over all 70 records: the walk consumes each payload exactly, every one
ends on `0xFF` (there are exactly 70 `0xFF` bytes in all PANL payloads — one
each), and the row counts are exactly

| | 189 rows | 200 rows | 456 rows | 480 rows |
|---|---|---|---|---|
| `CP320/` | 28 | 9 | – | – |
| `CP640/` | – | – | 26 | 7 |

**200 and 480 are the screen heights**, which the wrong model never produced.

**Pixels are not decodable statically.** A literal's split into width and colour
uses a mask and shift held in the panel struct (`param_2 + 0x7884` / `+ 0x788D`),
and both `0xFC` and the emit path index tables at linear `0x1B854` and `0x1BA54`
that the game **builds at run time** — reading those addresses out of the file
yields code, not a table. `decode_panl()` therefore returns the **token stream**,
not pixels, and `lfd_extract.py` no longer renders PANL at all (the tree now
extracts 5,835 PNGs, down from 5,905). Recovering the pixels needs either the
init code that fills those tables or a runtime dump — i.e. P3.2.

The standalone `CP320/*.PNL` / `CP640/*.PNL` files remain a separate format
(P2.2); they were never covered here.

## 6. Other resolved record types

- **`TEXT` (27/27)** — `u16 blockCount`, then per block `u16 length` + that many
  bytes of NUL-separated strings. 317 blocks, 2,303 strings across the tree.
  `RESOURCE/TITLE.LFD` `TEXT:title` is the opening crawl (1 block, 19 lines,
  starting `At the battle of Yavin`); `RESOURCE/BATTLE1.LFD` `TEXT:battle1` is
  10 blocks (`Battle One` / `Battle One Cutscene` / `AFTERMATH OF HOTH` / …).
- **`VOIC` (239/239) and `BLAS` (103/103)** — plain **Creative Voice File**
  (`.VOC`). All 342 carry the `Creative Voice File\x1a` magic, version
  **0x010A**, data offset **26**; blocks seen are type 1 (sound data, 346), 6
  and 7 (repeat / end-repeat, 14 each) and the type-0 terminator. `VOIC` and
  `BLAS` are byte-identically structured — the type tag distinguishes use
  (speech vs. blaster SFX by directory), not format. Sample-rate bytes are
  165, 166, 161 and 211.
- **`GMID` (179/179)** — `MIDI` magic + `u32be` payload length, then chunks:
  `MDpg` (LucasArts/iMUSE, 179), `MThd` (179), `MTrk` (187). The chunk walk ends
  exactly on the payload end in every record. The **4 standalone `.GMD` files**
  (`RESOURCE/BATTLE.GMD`, `CLOAKTST.GMD`, …) are the same format and also walk
  clean, so `.GMD` is resolved with `GMID`.

## 6b. `FILM` — the scene sequencer — **RESOLVED** (framing 149/149; meanings from the code)

The block list answers §9's old open question "which palette belongs to which
image": a FILM *is* the set of resources one scene plays. How the player runs
it is in [functions/film.md](functions/film.md).

```
u16 version        // 4 in all 149 records
u16 frameCount
u16 blockCount
(blockCount+1) x {
    char type[4]; char name[8]; u32le length;   // NOTE: length INCLUDES this
                                                // 16-byte header, unlike the
                                                // LFD container's records
    u16 typeCode;                               // VIEW=2 VOIC=5 PLTT=4
                                                // DELT=ANIM=CUST=3 END=1
    u16 opCount;
    u16 opBytes;                                // all ops together
    opCount x { u16 lenBytes; u16 opcode; i16 args[(lenBytes-4)/2]; };
}
```

Opcode 3 is a time: the operations after it belong to that film frame. Opcode 2
ends the block. The last block is always `END` (typeCode 1, no ops). Invariants,
checked over all 149 records / 2,939 blocks / 26,266 ops with 0 failures
(`python work/film.py census`, `lfd_delt.decode_film`): `opBytes` is the rest of
the block; the lengths tile it; every block ends on its only op 2; times never
go down; **every opcode has one fixed argument count**. Block census: DELT 880,
ANIM 842, VOIC 591, PLTT 452, VIEW 149 (always exactly one, always first), END
149, CUST 25. 524 of the 9,775 times are at or beyond their film's frame count.

**Framing correction (2026-12-29).** ~~"`chunkCount x { u16 time; u16 lenBytes;
u16 opcode; u16 params[(lenBytes-6)/2] }; u16 terminator; // 2`"~~ (2026-08-22)
is **withdrawn**. It was one word off: its "time" was the last argument of the op
before (`opBytes` for the first one), and its "terminator" was the opcode of the
last op, 2. It tiled every record too, because a shift by one word keeps all
lengths. What settles it is the player: `0xA8C70` compares the word after
opcode 3 with the film's frame counter, and the handlers read exactly the
arguments that this framing gives them. Two things that the old reading left
open follow from it:

- ~~"The one-word over-read"~~ does not exist. No handler reads past its op.
- ~~`FILM:scene2_f`'s `VIEW` block "has two end markers"~~: it has one op 17,
  which takes no arguments, and one op 2.

The withdrawn reading before that one (opcode first, then the length) had the two
words of each op the wrong way round.

### The operations

Meanings are from the handlers; "proven" is what a recording of DOS confirmed
([functions/film.md](functions/film.md)).

| op | count | args | blocks | what it does | target | status |
|---|---|---|---|---|---|---|
| 2 | 2,939 | 0 | all | end | – | proven |
| 3 | 9,775 | 1 | all | film frame of the ops that follow | – | proven |
| 4 | 1,102 | 4 | ANIM CUST DELT | place: x, y, and 256ths of both | actor `+0x30..36`, `0x928EC` | proven |
| 5 | 1,015 | 4 | ANIM DELT | speed a frame: x, y, 256ths | `+0x38..3E`, `0x933D8` | proven |
| 6 | 1,406 | 1 | ANIM DELT | layer; the highest is at the back | `+0x44`, `0x92C2C` | proven |
| 7 | 1,176 | 2 | ANIM DELT | state, 256ths: the picture of an ANIM | `+0x4A/4C`, `0x92DE0` | proven |
| 8 | 1,629 | 2 | ANIM DELT | speed of the state | `+0x4E/50`, `0x92EEC` | proven |
| 9 / 10 | 183 / 115 | 1 | ANIM CUST DELT | two variables | `+0x5A` / `+0x5C` | code only |
| 11 | 131 | 4 | ANIM DELT | clip window: left, top, right, bottom | `+0x18`, `0x9ABB0` | proven |
| 12 | 2 | 4 | DELT | speed of the clip window's sides | `+0x20`, `0x9ABB0` | code only |
| 13 | 3,857 | 1 | ANIM CUST DELT | show (not 0) or hide | `+0x46` bit 0, `0x91710` / `0x91770` | proven |
| 14 | 156 | 2 | ANIM DELT | flip x, flip y | `+0x47` bits 0 and 1, `0x932CC` | code only |
| 15 | 794 | 1 | PLTT | the record's colours are to come | `0x9A270` | proven |
| 16 | 0 | – | VIEW | a range of one colour | `0x9A358` | code only, never used |
| 17 | 1 | 0 | VIEW | black, then the film's own palette | – | code only |
| 18 | 365 | 2 | VIEW | transition: of the image, of the colours | `0xA7CD8` | types (2, 2) and (2, 5) proven |
| 19 / 20 / 23 / 24 | 34 / 63 / 16 / 217 | 1 | VOIC | sound | see below | TBD |
| 25 | 815 | 4 | VOIC | sound | | TBD |
| 28 | 475 | 7 | VOIC | sound | | TBD |

### The dispatch

Two jump tables in `XFILM.C`, each reached via the LE fixup index
(`work/audit_fixups.py --target=1:<obj1 offset>`): `0xA882C` for opcodes 4..14
(index `[op+2] - 4`, limit 10) and `0xA8A70` for 19..28 (`- 0x13`, limit 9).
Two more 4-entry tables (`0xA7D78`, `0xA8258`) dispatch the typeCode 2..5.
Opcodes 15 to 18 are handled in the PLTT and VIEW step functions.

The sound handlers: 19 `0xA8AC9` (calls `0x95874`, `0x95898`), 20 `0xA8AEA`
(`0x958BC`), 21 `0xA8AF5` (`0x958E0`) and 22 `0xA8B03` (`0x95900`), which never
occur in the data, 23 `0xA8C01` (`0x95AAC`), 24 `0xA8C1E` (no call), 25
`0xA8B16` (`0x95874/898/8E0/900`), 28 `0xA8B73` (the same four, `0x95920`,
`0x95940`); 26 and 27 point at the default `0xA8C25`.

Every callee opens with the trace call `FUN_0009F20C(1)`, the (file, line)
logger of `functions.md` §5c.

### Applied: palette selection (§9 item 7, now largely answered)

`lfd_extract.py` uses a record's FILM to decide which `PLTT`s are live for it,
falling back to "every PLTT in the file" only when no FILM references it.
**593 of 725 DELT+ANIM records (82 %) are referenced by a FILM; in the files
that actually have more than one palette — where the choice matters — it is
470 of 545 (86 %).** A same-named `PLTT` is still applied last, since
frame-accurate ordering needs the opcodes.

Known limitation, unfixed on purpose: a record in **no** FILM still gets every
palette in its file merged, which renders wrong where a file holds many —
`RESOURCE/AWARDS.LFD` `DELT:trnships` is the clear case (9 palettes; no FILM in
the tree references it). Pairing it with `PLTT:trnshps` on the strength of the
similar name would be a guess, so it is left visibly wrong.

## 6c. `SHIP` — 3-D models — **HEADER RESOLVED, geometry TBD** (2026-08-22)

234 records in `RESOURCE/`, `RES320/` and `RES640/` `SPECIES*.LFD`, but only
**78 unique models** (§8). Sizes 509 B (`ASTROID1`) to 32,577 B.

Header, every field verified across all 78 unique records:

```
0x00 u16  length      // == record length - 2, in all 78 (self-describing)
0x02 u16  0x0100      // identical in all 78
0x04 u16  0           // all 78
0x06 u16  0           // all 78
0x08 u16  spanX
0x0A u16  spanY
0x0C u16  spanZ
0x0E u16  spanMax     // == max(spanX, spanY, spanZ), all 78
0x10 u32  ?           // semantics unknown -- see below
0x14 i16  minX, minY, minZ, maxX, maxY, maxZ    // bounding box
0x20 u8   ?           // observed 1..39
0x21 u8   ?           // observed 1..5
0x22 u16  ?           // 0 in 72 records, 2 in 6
```

The spans are **unsigned**: `spanX == (maxX - minX) & 0xFFFF` holds in all 78,
and the `& 0xFFFF` is load-bearing — the seven capital ships (`ESCRT`, `INTERD`,
`LTCAL`, `CRUSB`, `DREAD`, …) have extents past 32,767, e.g. `ESCRT` spans
40,998 stored as `-24538`. Reading them as `i16` fails on exactly those seven.

**A rejected reading, recorded so it is not re-derived:** `u32@0x10` is exactly
`128 * spanMax` in **49 of 78** records, which looks like a scale or radius —
but across the other 29 the ratio runs from 35.0 to 512.0, so it is *not* that
relation. The field is left unnamed.

`0x20`/`0x21` look like counts (part count and level-of-detail count would fit
the ranges, and `TIEFTR` has 3/2 against `ASTROID1`'s 1/1) — **not recorded as
fact**, since nothing in the data pins them.

### Geometry: not decoded, deliberately

Past 0x24 this is a real 3-D model format and none of the cheap structural
probes closed it. What was tried and what it showed:

- Scanning for runs of `i16` triples inside the model bounding box (i.e. a flat
  vertex array) finds only fragments — 5 triples in all of `XWING` (8,986 B),
  41 across `TIEFTR` in six short runs. So vertices are **not** stored as one
  flat `i16` triple array in model space; they are per-part, or in a local
  space, or not `i16` triples at all.
- The 24-byte block at 0x08 (spans + `0x10` + bbox) **recurs** later in the
  record — in `ASTROID1` at 0x2E, with 8 extra bytes before the repeated bbox —
  so parts carry their own bounds in the same shape as the header.
- No plausible offset table sits right after the header (the u16s at 0x24 are
  not increasing in-range offsets).

Decoding this faithfully wants the model renderer in `Z_TIE__.EXE` — now
reachable, since the Ghidra pipeline works (`analysis/functions.md`). Guessing a
vertex/face layout that merely produces plausible-looking geometry is exactly
what `F030Method/METHOD.md` forbids.

## 7. `.LFB` — the twins question — ANSWERED

There are exactly **2** `.LFB` files, both in `RESOURCE/`, and the standing
"15/16-bit colour depth" hypothesis is **refuted**:

- `EMPEROR.LFB` is **byte-identical** to `EMPEROR.LFD` (428,163 B, md5 equal).
- `SCENE10.LFB` (202,584 B) is `SCENE10.LFD` (206,124 B) **minus one record** —
  the LFD's `FILM:sece_f`. Every other record is byte-identical; only `RMAP`
  differs, exactly as dropping one entry requires.

So `.LFB` is the same container with the same record types — a content variant,
not a depth variant.

## 8. `RES320/` vs `RES640/` — ANSWERED

**Three-way (added 2026-08-22).** `RES320` and `RES640` agree on **all 78**
`SHIP` records and all 18 shared `XACT` records — but `RESOURCE/SPECIES*.LFD` is
**not** just a third copy: **26 of its 78 `SHIP` records differ** from the
`RES320`/`RES640` version (52 are byte-identical), and it holds no `XACT` at
all. So the model set the game loads depends on which directory it reads, and
`RESOURCE/` is its own variant — worth pinning before any port trusts one copy.

`SPECIES2.LFD` and `SPECIES3.LFD` are **byte-identical** between the two
resolution directories. `SPECIES.LFD` differs in exactly **10 of 88** records:

- all **59 `SHIP` records are byte-identical** — the 3-D ship data is
  resolution-independent;
- **18 of 28 `XACT` records are byte-identical**;
- the remaining **10 `XACT` records are differently named per resolution** and
  the 640 versions are consistently much larger, e.g. `BOOM_NLR` 22,197 B
  (RES320) vs `BOOM_N1A` 67,723 B (RES640), `XPLO01` 9,009 vs `XPLO01A` 26,230,
  `EMBER`/`SPARK`/`ZAP`/`HIT`/`SURFHI` likewise.

So the split is purely the resolution-dependent effect sprites; everything else
is shared.

## 9. Open — next pass

1. **`MASK` (70)** — the companion to `PANL` (same name, same file), 8–4,691 B.
   **Consumer identified 2026-08-26; encoding still TBD.** Measurements only,
   deliberately
   not turned into a model after the §5 lesson: splitting each payload at `0xFF`
   bytes gives groups whose sums cluster on the **screen widths** — 320 occurs
   1,220× across `CP320/` and 640 occurs 1,028× across `CP640/` — but with a
   long tail (384, 256, 224, 128, 64 …), groups-per-record ranging 0–80+, and
   **5 records containing no `0xFF` at all**. Suggestive, not sufficient.

   **`MASK` is not the `PANL` encoding** — tested directly: run the §5 opcode
   walk over the MASK payloads and **62 of 70 hit `0xFF` on the first byte**
   (0 rows, payload unconsumed); 5 more consume without ever seeing `0xFF`.
   A clean exclusion.

   **Where the consumer is *not*** (checked, so the next pass need not
   re-tread):
   - `FUN_0004977C` (the PANL blitter) has exactly **one** caller,
     `FUN_00048530` — a coordinate set-up calling a 2-D rotation helper
     (`FUN_0004905C`) four times and the blitter once. No second byte stream.
   - `FUN_000356B0` compares `0xFD`/`0xFE`/`0xFF` but is unrelated game logic
     (sentinels in a lookup table, not an RLE).
   - `FUN_0004C280` (8-bit) and `FUN_0004E71C` (16-bit) are **two more
     PANL-family renderers**, not MASK consumers — see below.

   **The loader is positional for the cockpit trio, and its MASK consumer is now
   identified.** Two findings from
   pulling that thread:

   - **All 70 cockpit files are exactly `PANL, MASK, PLTT`, in that order, with
     all three records sharing one name** (70/70) — a measurement, and it stands.
   - ~~"which is why no tag comparison for `PANL`, `MASK` or `PLTT` exists
     anywhere in the image"~~ — **too strong, corrected 2026-08-23.** A `PLTT`
     string *is* present and *is* referenced: `work/string_xrefs.py` shows
     `FUN_00043B6C` referencing `.LFD`, `CP640\` and **`PLTT`**, i.e. the
     cockpit path builder. `PANL`/`MASK`/`RMAP` still do not appear as literals,
     so the loader is not doing a general tag lookup — but the flat "no tag
     comparison exists" claim was wrong, and `FUN_00043B6C` is the **loader-side
     MASK-path lead**, sitting exactly in the loader region the earlier search
     was circling.
   - The direct consumer is `FUN_00044008` (file 0x71808). `FUN_00043710`
     loads EAX from its resource table's second slot at obj2-relative
     `0x1592E + 0x0E*index`; `FUN_00043B6C` writes the three slots in the
     positional order `PANL, MASK, PLTT`, and the call is at file `0x711CF`.
     The consumer decodes the MASK stream row by row: a leading byte is kept,
     non-zero bytes advance the row span, `0x00` introduces a 255-byte escape,
     and on widths other than 320 a second `0x00`/`0xFF` form extends the span
     by another 256 bytes. Its non-zero mode reverses each decoded row. This is
     enough to identify the consumer and wire contract, but not yet enough to
     assign a complete standalone MASK format because the caller supplies the
     active dimensions and mode flag.
   - The LFD record lookup itself is `FUN_00097020` in **XRES.C** (324 B): it
     starts at offset `(count + 2) * 0x10`, walks `offset += length + 0x10`
     testing each record via `FUN_000972A8`, and returns the matched record's
     offset and its length from header `+0x0C`. Generic — it hands back bytes
     and never interprets them.

   So the MASK consumer is now identified, while the standalone payload contract
   remains open. Every `0xFD`/`0xFF`-touching function outside this path has now
   been read and excluded.

### Two more PANL renderers — the opcode set confirmed a third time

`FUN_0004C280` (448 B, 8-bit) and `FUN_0004E71C` (736 B, 16-bit) run the same
opcode set as §5 straight into the VGA framebuffer (`_DAT_00007A04`, `0xA0000`,
with a per-row pointer table at `0x1BC94`): bytes `< 0xFB` are literals, `0xFB`
sets the colour bias, `0xFC`/`0xFD` are runs, and **`0xFF` returns**. They make
the literal split concrete, with the shift/mask hardcoded rather than taken from
the panel struct:

```c
colour = (b >> 2) + bias;      /* FUN_0004C280 */
count  = (b & 3) + 1;
```

Both take a flag that, when set, writes the **bias colour instead of the
literal's** — i.e. the same geometry drawn as a flat silhouette. Decompiled:
`work/ghidra_export/panl_blit8.c`, `panl_blit16.c`. Callers: `0x4C221`/`0x4C254`
and `0x4E6C0`/`0x4E6ED`.

**Correction (same day).** ~~"it means the `0xFC`/literal width semantics are
recoverable after all for these two variants"~~ — **withdrawn.** These two do
*not* draw the LFD `PANL` records, so it buys nothing for §5. Their encoding is
related but **not identical**:

| | `FUN_0004977C` (LFD `PANL`) | `FUN_0004C280` / `FUN_0004E71C` |
|---|---|---|
| `0xFB` | **3** bytes | **2** bytes |
| `0xFC` | **2** bytes | **3** bytes (colour, count; drawn as `c`,`c+1` dither) |
| `0xFD` | 3 bytes | 3 bytes |
| `0xFE` | end of row | falls through to a row-index increment |
| `0xFF` | end of panel | `return` |

The LFD `PANL` payloads tile exactly **only** under the `FUN_0004977C` sizes
(`FB=3, FC=2`), and only those sizes give the exact 189/200/456/480 row counts —
so the cockpit records are drawn by `FUN_0004977C`, and **PANL pixels stay
blocked** on the tables it builds at run time. What the 8/16-bit pair does give
is the literal split in concrete form (`colour = (b>>2) + bias`,
`count = (b&3) + 1`, with `param_1` acting as a **transparent colour key**),
which is the shape `FUN_0004977C`'s mask/shift almost certainly takes.

### The renderer dispatch table — linear `0xC1EA4`

Neither draw wrapper has a direct caller; they are reached through a **39-entry
function-pointer table** in obj2 at linear `0xC1EA4`, which is **3 blocks of
13** — display mode × primitive. Blocks 0 and 1 are 8-bit (differing in one
slot); block 2 diverges from slot 7 onward into the 16-bit routines
(`0x4E6C0`, `0x4EE14`, `0x4F190`, `0x4F2D8`, `0x4F450`, `0x4F528`). **Slot 7 of
each block is the panel draw** — `0x4C224` for 8-bit, `0x4E6C0` for 16-bit.

Note `0x4C224`: the table points there while Ghidra starts that function at
`0x4C221`. The fixup target is authoritative — another case of fixup targets
being better function seeds than Ghidra's own starts (`functions.md` §5b).

The standalone `CP320/*.PNL` / `CP640/*.PNL` files end on `0xFF` under **both**
models but with data still trailing, in all 18 files — consistent with them
being **multi-image containers** rather than a single stream. Still P2.2.
2. ~~**`FILM` chunk opcodes**~~ — **RESOLVED 2026-12-29** for the image, palette
   and view operations (§6b, [functions/film.md](functions/film.md)); a
   recording of DOS proves the ones that `logo_f` uses. Residual: the sound
   operations 19–28, and the ones marked "code only".
3. **`SHIP` geometry** — header resolved (§6c), the model data past 0x24 is
   not. Needs the renderer in `Z_TIE__.EXE` — and note the module map
   (`functions.md` §5c) does **not** help here: all 38 named modules are the
   "X" presentation library, so the 3-D engine is somewhere in the 2,742
   functions with no source-name anchor. Feeds any port that draws ships.
4. **`XACT` (56)** — resolution-dependent effect sprites (§8).
5. **`BMAP` (26)**, **`FONT` (5)**, **`MTRX` (5)** — `FONT:font6` of
   `RESOURCE/EMPIRE.LFD` starts `20 00 60 00 08 00 06 00 04 00 00 00` then a
   run of small values that look like per-glyph widths, consistent with first
   char 0x20 and 0x60 glyphs — **unverified**, listed as a starting point only.
6. **PLTT component range** — **resolved for the cockpit path.** The source
   components are full `0x00..0xFF` values, while the loader converts them for
   the 6-bit VGA DAC.
   `FUN_00043B6C` is that palette-load routine: it shifts the loaded PLTT bytes
   right by two before handing the palette to the active renderer. The source
   records remain full `0x00..0xFF` component bytes; VGA-facing values are
   `0..0x3F`. The three non-zero PLTT trailer records still need their field
   semantics.
7. ~~**Which palette belongs to which image**~~ — **answered by `FILM`**, §6b:
   86 % of the ambiguous records now resolve from the block list instead of the
   name heuristic. Residual: records in no FILM (§6b). Frame-accurate ordering is
   known now (operation 15, item 2) but `lfd_extract.py` does not use it.

## 10. Extraction

```
python3 work/lfd_extract.py <out_dir> <file.lfd> [more...]
python3 -c "import sys; sys.path.insert(0,'work'); import lfd, lfd_extract; \
            lfd_extract.main('/tmp/lfdall', list(lfd.iter_lfd('game/SWTieCD/TIECD')))"
```

The whole tree yields **5,835 PNGs** (370 DELT + 5,465 ANIM frames; 2 empty ANIM
frames skipped, §4). **PANL is not rendered** — its pixels are not statically
decodable (§5). Output is RGBA, uncovered pixels
alpha 0. Names are `<dir>_<file>_<record>[_<frame>].png` — the directory and
the extension are both part of the name because `CP320`/`CP640` and
`EMPEROR.LFD`/`.LFB` repeat record names.
