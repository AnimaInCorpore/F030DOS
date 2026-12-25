; The terrain marcher for a 68060 (TARGET_CPU=68060 builds only; empty for a
; 68030, whose marcher is render_terrain_ring in render.s).
;
; It draws exactly what render_terrain_ring draws: the same map cells, the same
; byte-wrapped page index, the same strict unsigned horizon test, the same
; spans on the same rows, the same archived silhouettes, at both details. Only
; the mechanism differs, and only for reasons in the 68060 user's manual,
; section 10. The proof and the figures are in
; docs/PERFORMANCE-2026-12-25-68060-terrain.md.
;
; What the 68030 loop costs a 68060, and what this one does instead:
;
;   BFEXTU is 6 cycles and pairs with nothing. The two cells come from MOVE,
;     AND, LSR and OR, one cycle each, two per cycle.
;   A register written and then used in an address waits 2 cycles (3 for a .W
;     or *8 index). The loop works on two columns at a time - the next one's
;     map index is formed while this one's height and page row are read - so
;     no sample waits: 7 cycles before cache misses.
;   ring_maprow is 4 KB of an 8 KB data cache. It is not used here.
;   A walk along the map's Y axis meets a new cache line at every row. The maps
;     are also kept turned over (march_columns_height), and a frame reads the
;     copy whose rows run along its lateral walk.
;   Each span solved its clip and its address again. Here every column keeps
;     the address its next span starts from, and the first row still to paint.
;
; The file links late (tools/build-run.sh): its code would push the 16-bit
; branches between the older modules out of range.

        include "inc/comanche.s"
        include "inc/cpu.s"
        include "dsp/proto.inc"
        include "inc/colbase.s"

        ifeq TARGET_CPU-68060

        global  render_terrain_060, march_map_columns
        xref    render_target, margin_left, margin_right, render_page_anchor
        xref    original_height_map, original_colour_map, player_altitude
        xref    flight_palette, backdrop_dy, terrain_lowres, ring_silhouette
        xref    ring_steps, ring_a_table, ring_b_table, ring_page2_table
        xref    flt_x, flt_y, view_sin, view_cos

MARCH_CENTRE    = TERRAIN_COLS/2-1              ; the first half covers 95..0
MARCH_MAP_BYTES = 1024*1024                     ; a colour's distance from its height
; Both the mask of a coordinate's ten cell bits and, in its low six bits, the
; shift count 10: AND takes the whole register, LSR the count. The two low bits
; it lets through are shifted out with the fraction.
MARCH_CELL      = $ffc0000a

; A column's record in march_cols, reached from the walking horizon pointer:
; a5 holds march_cols - 8*march_hz, so (a5,a3.l*8) is the record of the column
; whose horizon byte is at a3.
MC_LIMIT        = 0                             ; .w first page row above the surface
MC_NEXT         = 2                             ; .w first page row still to paint
MC_BELOW        = 4                             ; .l the surface address one row below it

; The registers of a sweep:
;   d0/d7 map index of this sample and of the next, in turn
;   d1    page row; bits 8-31 are zero between samples
;   d2    the next sample's low-axis coordinate; scratch while painting
;   d3/d4 MARCH_CELL and the shift 12
;   d5/d6 the 10.22 position, low and high index axis, one step ahead
;   a0    this ring's doubled page plus the bias
;   a1/(sp) the lateral step on the low and the high axis; 4(sp) the sweep's end
;   a2    scratch while painting
;   a3    the horizon, a4 the height map, a5 march_cols (above), a6 march_pal32

; Start a sweep: d0 = the first sample's map index, the rest one step on.
MARCH_START macro
        move.l  d5,d2
        move.l  d6,d0
        lsr.l   d3,d2
        and.l   d3,d0
        add.l   a1,d5
        or.l    d2,d0
        add.l   (sp),d6
        lsr.l   d4,d0
        move.l  d5,d2
        endm

; One sample, 0000D9E9-0000D9FF, and the next one's map index.
; \1 this sample's index register, \2 the next one's, \3 the horizon entry,
; \4 the sample's paint block (0000D9FF's `ja` target).
; The index is Y's ten cell bits above X's ten (0000D9EE/0000D9F2), or X's
; above Y's in the turned maps. page2[bias + height] is page[(bias + height) &
; 255], 0000D9F6's byte add. The pairs, one per cycle:
;       height   | copy Y      (d1's index needs two cycles from here)
;       mask Y   | shift X
;       merge    |
;       page row | shift index (ready two cycles before the next height)
;       step X   | compare     (the compare last: ADD sets the flags too)
MARCH_SAMPLE macro
        move.b  (a4,\1.l),d1                    ; the height
        move.l  d6,\2
        and.l   d3,\2
        lsr.l   d3,d2
        or.l    d2,\2
        move.b  (a0,d1.l),d1                    ; 0000D9F9: the page row
        lsr.l   d4,\2
        add.l   a1,d5                           ; 0000DA05
        cmp.b   \3,d1                           ; 0000D9FB
        bhi     \4                              ; 0000D9FF
        endm

; Between samples, and where a paint block returns to.
MARCH_STEP macro
        move.l  d5,d2
        add.l   (sp),d6                         ; 0000DA07
        endm

; A sample that rose above its column's horizon: 0000AF50 + 0x30*column, or
; 0000F320's for low detail. The span is page rows [horizon, new row), as in
; render.s's TERRAIN_PAINT; the parts of it off the surface are dropped.
; \1 the sample's index register, \2 the horizon entry's displacement from a3,
; \3 where to return, \4 the source columns the sample owns (1, or 2).
; In: d1 = the new page row. Out: d1 = 0.
; Half of all spans are one row and most of the rest two, so the bottom and
; the top row are written without a test - the same row twice when there is
; one - and only longer spans loop.
MARCH_PAINT macro
        moveq   #0,d2
        move.b  d1,\2(a3)                       ; the new horizon
    ifeq \4-2
        move.b  d1,\2+1(a3)                     ; 0000F337's second store
    endc
        move.b  (MARCH_MAP_BYTES,a4,\1.l),d2    ; the sample's colour
        move.w  (\2)*8+MC_NEXT(a5,a3.l*8),\1
        cmp.w   (\2)*8+MC_LIMIT(a5,a3.l*8),d1
        bgt.s   .\@above
.\@in
        cmp.w   \1,d1
        ble.s   .\@none                         ; all of it below the surface
        move.w  d1,(\2)*8+MC_NEXT(a5,a3.l*8)
        sub.w   \1,d1                           ; rows
        muls.w  #-SCREEN_STRIDE,d1
        movea.l (\2)*8+MC_BELOW(a5,a3.l*8),a2
        move.l  (a6,d2.l*4),\1                  ; its RGB565 pair
        add.l   d1,(\2)*8+MC_BELOW(a5,a3.l*8)
        move.l  \1,-SCREEN_STRIDE(a2)           ; the bottom row
    ifeq \4-2
        move.l  \1,-SCREEN_STRIDE+4(a2)         ; the pair's second column
    endc
        move.l  \1,(a2,d1.l)                    ; the top row
    ifeq \4-2
        move.l  \1,4(a2,d1.l)
    endc
        addi.l  #2*SCREEN_STRIDE,d1
        bmi.s   .\@more
        moveq   #0,d1
        bra     \3
.\@more
        lea     -2*SCREEN_STRIDE(a2),a2
.\@row
        move.l  \1,(a2)
    ifeq \4-2
        move.l  \1,4(a2)
    endc
        lea     -SCREEN_STRIDE(a2),a2
        addi.l  #SCREEN_STRIDE,d1
        bmi.s   .\@row
        moveq   #0,d1
        bra     \3
.\@above
        move.w  (\2)*8+MC_LIMIT(a5,a3.l*8),d1   ; up to the surface's top row
        bra.s   .\@in
.\@none
        moveq   #0,d1
        bra     \3
        endm

; d1 = the high 32 bits of the signed product d7 * \1: what `imul` leaves in
; edx. Four unsigned 16-bit products and a correction for each negative
; operand, as cpu_muls64, without the call and the low half's bookkeeping.
; Scratch: d0, d2, d5, d6.
MARCH_HIGH macro
        move.l  \1,d2
        move.l  d7,d5
        move.l  d2,d6
        swap    d5
        swap    d6
        move.w  d2,d0
        mulu.w  d7,d0                           ; low * low
        move.w  d5,d1
        mulu.w  d2,d1
        clr.w   d0
        swap    d0
        add.l   d0,d1                           ; cannot carry
        move.w  d6,d0
        mulu.w  d7,d0
        mulu.w  d5,d6                           ; high * high
        add.l   d0,d1                           ; the middle; X = its bit 32
        moveq   #0,d0                           ; MOVEQ preserves X
        addx.w  d0,d0
        move.w  d0,d1
        swap    d1                              ; carry : middle >> 16
        add.l   d6,d1
        tst.l   d2
        bpl.s   .\@b
        sub.l   d7,d1
.\@b
        tst.l   d7
        bpl.s   .\@a
        sub.l   d2,d1
.\@a
        endm

        text
; DOS: flat 0000D950-0000F317, the 192-column marcher, and 000137F0-00015854,
;   the 96-column one, with their emitters (0000AF50, 0000F320) and the span
;   writer 00006BF0.
; DOS symbol: inside loc_0000D94C
; Record: analysis/functions/falcon-attract.md#terrain-renderer
; Port: render_terrain_ring's walk scheduled for the 68060's two pipes.
; Preserved: ring-major order, Q31 products and their truncation, both half
;   sweeps' accumulation, sampling, horizon test, spans, archived silhouettes.
; Kind: adapted - the 68060 mechanism of render_terrain_ring.
; Status: ported; every byte equal to render_terrain_ring's on replayed frames
;   at both details - see the performance note named above.
; Out: d0/d1/a0/a1 scratch, everything else preserved.
render_terrain_060
        movem.l d2-d7/a0-a6,-(sp)
        subq.l  #8,sp                           ; the high-axis step, the sweep's end

        ; 0000D98C: the page index bias, NOT(alt) >> 1 in a byte.
        moveq   #0,d0
        move.b  player_altitude,d0
        lsr.w   #1,d0
        neg.w   d0
        addi.w  #127,d0
        andi.w  #$00ff,d0
        move.w  d0,march_bias

        ; 0000D976: every column's horizon starts at page row 0.
        lea     march_hz,a0
        moveq   #TERRAIN_COLS/4-1,d0
.seed
        clr.l   (a0)+
        dbra    d0,.seed

        lea     flight_palette,a0               ; each entry as a pixel pair
        lea     march_pal32,a1
        move.w  #255,d0
.pal
        move.w  (a0)+,d1
        move.w  d1,(a1)+
        move.w  d1,(a1)+
        dbra    d0,.pal

        ; The columns' records. Page row q is screen row anchor - q - dy, dy the
        ; column's shear (render.s, TERRAIN_PAINT), and the surface keeps
        ; screen rows 0..TERRAIN_VIEW_ROWS-1: page rows anchor - dy down to
        ; anchor - dy - (TERRAIN_VIEW_ROWS-1), and none below 0.
        lea     backdrop_dy,a2
        lea     march_cols,a1
        moveq   #0,d5                           ; source column
.col
        move.w  render_page_anchor,d1
        sub.w   (a2)+,d1                        ; the highest page row kept
        COLBASE                                 ; a0 = the column's own buffer
        move.w  d1,d2
        addq.w  #1,d2
        move.w  d2,(a1)+                        ; MC_LIMIT
        move.w  d1,d2
        subi.w  #TERRAIN_VIEW_ROWS-1,d2
        bpl.s   .col_low
        moveq   #0,d2
.col_low
        move.w  d2,(a1)+                        ; MC_NEXT: the lowest one kept
        sub.w   d2,d1                           ; its screen row
        muls.w  #SCREEN_STRIDE,d1
        lea     SCREEN_STRIDE(a0,d1.l),a0
        move.l  a0,(a1)+                        ; MC_BELOW
        addq.w  #1,d5
        cmpi.w  #TERRAIN_COLS,d5
        blt     .col

        move.l  #ring_a_table,march_ap
        move.l  #ring_b_table,march_bp
        move.l  #ring_page2_table,march_page
        move.l  #ring_silhouette,march_silp
        move.w  ring_steps,march_rings          ; [0x19EE0], whatever .DTL is loaded
        move.l  flt_x,march_cx                  ; 0000D974, in the DOS 10.22
        move.l  flt_y,march_cy

        ; The lateral walk is B*cos along X and B*sin along Y. Read the maps
        ; whose rows run along the longer of the two.
        lea     original_height_map,a4
        clr.w   march_turned
        move.l  view_cos,d0
        bpl.s   .cos_up
        neg.l   d0
.cos_up
        move.l  view_sin,d1
        bpl.s   .sin_up
        neg.l   d1
.sin_up
        cmp.l   d1,d0
        bcc.s   .rows
        lea     march_columns_height,a4
        st      march_turned
.rows
        lea     march_cols,a5
        move.l  #march_hz,d0
        lsl.l   #3,d0
        suba.l  d0,a5
        lea     march_pal32,a6
        move.l  #MARCH_CELL,d3
        moveq   #12,d4

.ring
        ; 0000D99A-0000D9B7: the ring's centre accumulates; each product is
        ; truncated before it is added or subtracted.
        move.l  march_ap,a0
        move.l  (a0)+,d7                        ; A, raw 10.22
        move.l  a0,march_ap
        MARCH_HIGH view_sin
        add.l   d1,march_cx
        MARCH_HIGH view_cos
        sub.l   d1,march_cy

        ; The lateral step; low detail doubles B before the product
        ; (00013862/00013873).
        move.l  march_bp,a0
        move.l  (a0)+,d7                        ; B, raw 10.22
        move.l  a0,march_bp
        tst.w   terrain_lowres
        beq.s   .step
        add.l   d7,d7
.step
        MARCH_HIGH view_cos
        movea.l d1,a1                           ; along X
        MARCH_HIGH view_sin
        movea.l d1,a2                           ; along Y
        move.l  march_cx,d5
        move.l  march_cy,d6
        tst.w   march_turned
        beq.s   .axes
        exg     d5,d6                           ; X is the turned maps' high axis
        exg     a1,a2
.axes
        movem.l d5-d6/a1-a2,march_half          ; the second half starts here too
        move.l  march_page,a0
        lea     512(a0),a3
        move.l  a3,march_page
        adda.w  march_bias,a0
        moveq   #0,d1

        ; Two half-sweeps outward from the centre, as 0000D9B9-0000F2E5: the
        ; first takes the centre column and steps down, the second steps up
        ; before its first sample.
        move.l  a2,d0
        neg.l   d0
        move.l  d0,(sp)
        move.l  a1,d0
        neg.l   d0
        movea.l d0,a1
        lea     march_hz+MARCH_CENTRE+1,a3
        move.l  #march_hz,4(sp)
        tst.w   terrain_lowres
        bne     .low_one

        MARCH_START
.one
        MARCH_SAMPLE d0,d7,-(a3),.one1
.one1r  MARCH_STEP
        MARCH_SAMPLE d7,d0,-(a3),.one2
.one2r  MARCH_STEP
        MARCH_SAMPLE d0,d7,-(a3),.one3
.one3r  MARCH_STEP
        MARCH_SAMPLE d7,d0,-(a3),.one4
.one4r  MARCH_STEP
        MARCH_SAMPLE d0,d7,-(a3),.one5
.one5r  MARCH_STEP
        MARCH_SAMPLE d7,d0,-(a3),.one6
.one6r  MARCH_STEP
        MARCH_SAMPLE d0,d7,-(a3),.one7
.one7r  MARCH_STEP
        MARCH_SAMPLE d7,d0,-(a3),.one8
.one8r  MARCH_STEP
        cmpa.l  4(sp),a3
        bne     .one
        bra     .two_start
.one1   MARCH_PAINT d0,0,.one1r,1
.one2   MARCH_PAINT d7,0,.one2r,1
.one3   MARCH_PAINT d0,0,.one3r,1
.one4   MARCH_PAINT d7,0,.one4r,1
.one5   MARCH_PAINT d0,0,.one5r,1
.one6   MARCH_PAINT d7,0,.one6r,1
.one7   MARCH_PAINT d0,0,.one7r,1
.one8   MARCH_PAINT d7,0,.one8r,1

.two_start
        movem.l march_half,d5-d6/a1-a2
        add.l   a1,d5
        add.l   a2,d6
        move.l  a2,(sp)
        lea     march_hz+MARCH_CENTRE+1,a3
        move.l  #march_hz+TERRAIN_COLS,4(sp)
        MARCH_START
.two
        MARCH_SAMPLE d0,d7,(a3)+,.two1
.two1r  MARCH_STEP
        MARCH_SAMPLE d7,d0,(a3)+,.two2
.two2r  MARCH_STEP
        MARCH_SAMPLE d0,d7,(a3)+,.two3
.two3r  MARCH_STEP
        MARCH_SAMPLE d7,d0,(a3)+,.two4
.two4r  MARCH_STEP
        MARCH_SAMPLE d0,d7,(a3)+,.two5
.two5r  MARCH_STEP
        MARCH_SAMPLE d7,d0,(a3)+,.two6
.two6r  MARCH_STEP
        MARCH_SAMPLE d0,d7,(a3)+,.two7
.two7r  MARCH_STEP
        MARCH_SAMPLE d7,d0,(a3)+,.two8
.two8r  MARCH_STEP
        cmpa.l  4(sp),a3
        bne     .two
        bra     .archive
.two1   MARCH_PAINT d0,-1,.two1r,1
.two2   MARCH_PAINT d7,-1,.two2r,1
.two3   MARCH_PAINT d0,-1,.two3r,1
.two4   MARCH_PAINT d7,-1,.two4r,1
.two5   MARCH_PAINT d0,-1,.two5r,1
.two6   MARCH_PAINT d7,-1,.two6r,1
.two7   MARCH_PAINT d0,-1,.two7r,1
.two8   MARCH_PAINT d7,-1,.two8r,1

        ; Low detail: one sample per pair (even, odd), which owns both horizon
        ; entries and paints both columns (render.s, .low_one).
.low_one
        MARCH_START
.lone
        subq.l  #8,a3
        MARCH_SAMPLE d0,d7,6(a3),.lone1
.lone1r MARCH_STEP
        MARCH_SAMPLE d7,d0,4(a3),.lone2
.lone2r MARCH_STEP
        MARCH_SAMPLE d0,d7,2(a3),.lone3
.lone3r MARCH_STEP
        MARCH_SAMPLE d7,d0,(a3),.lone4
.lone4r MARCH_STEP
        cmpa.l  4(sp),a3
        bne     .lone
        bra     .low_two
.lone1  MARCH_PAINT d0,6,.lone1r,2
.lone2  MARCH_PAINT d7,4,.lone2r,2
.lone3  MARCH_PAINT d0,2,.lone3r,2
.lone4  MARCH_PAINT d7,0,.lone4r,2

.low_two
        movem.l march_half,d5-d6/a1-a2
        add.l   a1,d5
        add.l   a2,d6
        move.l  a2,(sp)
        lea     march_hz+MARCH_CENTRE+1,a3
        move.l  #march_hz+TERRAIN_COLS,4(sp)
        MARCH_START
.ltwo
        MARCH_SAMPLE d0,d7,(a3),.ltwo1
.ltwo1r MARCH_STEP
        MARCH_SAMPLE d7,d0,2(a3),.ltwo2
.ltwo2r MARCH_STEP
        MARCH_SAMPLE d0,d7,4(a3),.ltwo3
.ltwo3r MARCH_STEP
        MARCH_SAMPLE d7,d0,6(a3),.ltwo4
.ltwo4r MARCH_STEP
        addq.l  #8,a3
        cmpa.l  4(sp),a3
        bne     .ltwo
        bra     .archive
.ltwo1  MARCH_PAINT d0,0,.ltwo1r,2
.ltwo2  MARCH_PAINT d7,2,.ltwo2r,2
.ltwo3  MARCH_PAINT d0,4,.ltwo3r,2
.ltwo4  MARCH_PAINT d7,6,.ltwo4r,2

        ; 0000F2E5-0000F2FF: the ring's finished horizon, one row per ring.
.archive
        move.l  march_silp,a2
        lea     march_hz,a1
        moveq   #TERRAIN_COLS/16-1,d0
.save
        move.l  (a1)+,(a2)+
        move.l  (a1)+,(a2)+
        move.l  (a1)+,(a2)+
        move.l  (a1)+,(a2)+
        dbra    d0,.save
        move.l  a2,march_silp

        subq.w  #1,march_rings
        bne     .ring

        addq.l  #8,sp
        movem.l (sp)+,d2-d7/a0-a6
        rts

; Turn the two loaded maps over for the frames that walk along Y.
; resources.s calls this once per map family, after the colour map's palette
; remap - the last write to either map.
; Eight rows at a time: the rows of a map are 1024 bytes apart, so eight of
; them are as many as the data cache's four ways hold at once.
; DOS: N/A - 68060 data layout; the original has the one map.
; Port: march_columns_*[x*1024 + y] = original_*_map[y*1024 + x].
; Preserved: every byte of both maps; all registers.
; Kind: N/A - platform optimisation.
; Status: ported; compared byte by byte with the loaded maps.
march_map_columns
        movem.l d0-d1/d6-d7/a0-a3,-(sp)
        lea     original_height_map,a0
        lea     march_columns_height,a1
        bsr.s   .turn
        lea     original_colour_map,a0
        lea     march_columns_colour,a1
        bsr.s   .turn
        movem.l (sp)+,d0-d1/d6-d7/a0-a3
        rts
.turn
        moveq   #1024/8-1,d7
.band
        movea.l a0,a2
        movea.l a1,a3
        move.w  #1024-1,d6
.cell
        move.b  (a2),d0
        lsl.l   #8,d0
        move.b  1*1024(a2),d0
        lsl.l   #8,d0
        move.b  2*1024(a2),d0
        lsl.l   #8,d0
        move.b  3*1024(a2),d0
        move.b  4*1024(a2),d1
        lsl.l   #8,d1
        move.b  5*1024(a2),d1
        lsl.l   #8,d1
        move.b  6*1024(a2),d1
        lsl.l   #8,d1
        move.b  7*1024(a2),d1
        addq.l  #1,a2
        move.l  d0,(a3)
        move.l  d1,4(a3)
        lea     1024(a3),a3
        dbra    d6,.cell
        lea     8*1024(a0),a0
        addq.l  #8,a1
        dbra    d7,.band
        rts

        bss
        cnop    0,4
; The running horizon, one byte of page row per source column (0000D976).
march_hz
        ds.b    TERRAIN_COLS
; Per source column: MC_LIMIT, MC_NEXT, MC_BELOW.
march_cols
        ds.l    2*TERRAIN_COLS
; Each flight palette entry as an RGB565 pair.
march_pal32
        ds.l    256
march_half
        ds.l    4                               ; position and step of a half sweep
march_cx
        ds.l    1
march_cy
        ds.l    1
march_ap
        ds.l    1
march_bp
        ds.l    1
march_page
        ds.l    1
march_silp
        ds.l    1
march_bias
        ds.w    1
march_rings
        ds.w    1
march_turned
        ds.w    1
        even
; The maps turned over: a cell's X selects the row. The colours follow the
; heights at MARCH_MAP_BYTES, as original_colour_map follows its heights.
march_columns_height
        ds.b    MARCH_MAP_BYTES
march_columns_colour
        ds.b    MARCH_MAP_BYTES

        endc
        end
