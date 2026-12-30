; The engine's textured polygons: lines of floors and ceilings, columns of walls.
; They replace the loops of 0xEE14 (0xEE84 to 0xF026) and 0xFAE0 (0xFB36 to 0xFC15) with what
; those call: 0xF09F, 0xDCE5; 0xFC75, 0xFC26, 0xE570.  Everything the program keeps in memory
; is there afterwards, so lock.py compares it like translated code.
; a2 = the engine's data (0x5FDE, where [off] is a byte at $7fff-off(a2), a word at $7ffe-off, a
; long at $7ffc-off), a3 = the picture's segment, a5 = the frame; all d and a0-a1 are free.
; Target: MC68030.

ROWS    equ     $473c0+$95c             ; 0x372C:0x095C, where each line of the picture begins
PICTURE equ     $4d240                  ; the 3D view is drawn there: 0x372C:0x0958 names the segment
SHADES  equ     $166c0                  ; the engine's segment, 256 bytes for each brightness at 0x6D3E

RCPS    equ     1024
        cnop    0,4
sp_rcp: dc.l    0                       ; 65536 / n
RN      set     1
        rept    RCPS-1
        dc.l    65536/RN
RN      set     RN+1
        endr

; (\1 << 16) / \2 -> d0, as `rol eax,16; movsx edx,ax; sub ax,ax; idiv`.  Changes d6
PERSP   macro
        move.l  $7ffc-\1(a2),d0
        move.w  d0,d6
        swap    d0
        ext.l   d0
        exg     d0,d6
        swap    d0
        clr.w   d0
        divs.l  $7ffc-\2(a2),d6:d0
        bvc.s   .d\@
        bsr     sp_ovf
.d\@:
        endm

; a quotient that does not fit: DOS goes to its own INT 0 (rt_ovfl)
sp_ovf: jsr     rt_ovfl
        rts

; limit the word at \1 to d7 - 1 when it is not below d7
LIMIT   macro
        cmp.w   $7ffe-\1(a2),d7
        bhi.s   .l\@
        move.w  d7,$7ffe-\1(a2)
        subq.w  #1,$7ffe-\1(a2)
.l\@:
        endm

; \1 (long) = \1 + \2
STEPBY  macro
        move.l  $7ffc-\2(a2),d0
        add.l   d0,$7ffc-\1(a2)
        endm

; the y (or x, \1 = $0c) at which vertex d0 stands -> d0.w.  Changes d7
VERTEX  macro
        lsl.w   #5,d0
        add.w   -6(a5),d0
        move.w  #$7ffc-\1,d7
        sub.w   d0,d7
        moveq   #$41,d0
        add.l   (a2,d7.w),d0
        swap    d0
        endm

; from the loop's head: both next vertices lie behind this line -> eq.  \1 = place in a vertex, \2 = line
EDGES   macro
        move.w  $7ffe-$cf52(a2),d0
        subq.w  #1,d0
        bpl.s   .a\@
        add.w   -8(a5),d0
.a\@:   VERTEX  \1
        move.w  d0,d5
        move.w  $7ffe-$cf54(a2),d0
        addq.w  #1,d0
        cmp.w   -8(a5),d0
        bcs.s   .b\@
        moveq   #0,d0
.b\@:   VERTEX  \1
        cmp.w   d0,d5                   ; the nearer one
        ble.s   .c\@
        move.w  d0,d5
.c\@:   cmp.w   $7ffe-\2(a2),d5
        endm

; ---- lines --------------------------------------------------------------------------------
; DOS: 0xEE84, the head of the loop over the lines of a polygon
x_0ee84:
        cmp.w   #$4925,$7ffe-$cf42(a2)  ; 0xDCE5 draws them
        bne     .translated
        cmp.w   #1,$7ffe-$cf44(a2)
        beq     .translated
        EDGES   $10,$cf5a
        ble     .translated             ; a vertex: the translated code goes on to the next edge
        move.w  $7ffe-$cf58(a2),d0
        cmp.w   d0,d5
        ble.s   .until
        move.w  d0,d5
.until  move.w  d5,-(a7)                ; up to here without another look
.at     move.l  #G-PICTURE-$7fff,a3     ; the translation loads it where it needs it
        GREL    .at+2
.again  bsr     quick_lines
.line   move.b  $7fff-$cf31(a2),d0
        tst.w   $7ffe-$ccf0(a2)
        beq     .affine
        moveq   #5,d0
        move.b  d0,$7fff-$cf30(a2)
        PERSP   $cfb0,$cf78
        move.l  d0,$7ffc-$cf6c(a2)
        PERSP   $cfac,$cf74
        move.l  d0,$7ffc-$cf60(a2)
        PERSP   $cfb8,$cf78
        move.l  d0,$7ffc-$cf70(a2)
        PERSP   $cfb4,$cf74
        move.l  d0,$7ffc-$cf64(a2)
        bra.s   .clip
.affine move.b  d0,$7fff-$cf30(a2)

.clip   tst.w   $7ffe-$cf5e(a2)         ; DOS: 0xF09F
        bpl.s   .left
        clr.l   $7ffc-$cf5c(a2)
.left   tst.w   $7ffe-$cf6a(a2)
        bpl.s   .right
        clr.l   $7ffc-$cf68(a2)
.right  move.w  $7ffe-$2472(a2),d7
        add.w   d7,d7
        LIMIT   $cf5e
        LIMIT   $cf6a
        move.w  $7ffe-$2470(a2),d7
        add.w   d7,d7
        LIMIT   $cf5a

        bsr     sp_line

        STEPBY  $cf5c,$cf84
        STEPBY  $cf74,$cf9c
        STEPBY  $cf7c,$cfa4
        STEPBY  $cf68,$cf90
        STEPBY  $cf78,$cfa0
        STEPBY  $cf80,$cfa8
        tst.w   $7ffe-$ccf0(a2)
        beq.s   .flat
        STEPBY  $cfac,$cf88
        STEPBY  $cfb4,$cf8c
        STEPBY  $cfb0,$cf94
        STEPBY  $cfb8,$cf98
        bra.s   .next
.flat   STEPBY  $cf60,$cf88
        STEPBY  $cf64,$cf8c
        STEPBY  $cf6c,$cf94
        STEPBY  $cf70,$cf98
.next   move.w  $7ffe-$cf5a(a2),d0
        addq.w  #1,d0
        move.w  d0,$7ffe-$cf5a(a2)
        cmp.w   (a7),d0
        blt     .again
        addq.l  #2,a7
        cmp.w   $7ffe-$cf58(a2),d0
        blt     x_0ee84
        addq.l  #4,a7
        jmp     L0f027
.translated
        rts

; DOS: 0xDCE5, one line: from x [cf5c] to [cf68], texture ([cf60], [cf64]) to ([cf6c], [cf70]),
; brightness [cf7c] to [cf80], every other point half a step brighter
x_0dce5:
        addq.l  #4,a7                   ; back to its caller
.at     move.l  #G-PICTURE-$7fff,a3
        GREL    .at+2
sp_line:
        move.l  $7ffc-$cf60(a2),d0
        move.l  $7ffc-$cf64(a2),d1
        move.l  $7ffc-$cf7c(a2),d2
        move.l  d0,$7ffc-$ccb0(a2)
        move.l  d1,$7ffc-$ccb4(a2)
        move.l  d2,$7ffc-$ccbc(a2)
        moveq   #$41,d3
        move.l  d3,d4
        add.l   $7ffc-$cf68(a2),d3
        swap    d3
        move.w  d3,$7ffe-$ccc8(a2)
        add.l   $7ffc-$cf5c(a2),d4
        swap    d4
        move.w  d4,$7ffe-$ccc6(a2)
        move.w  d4,$7ffe-$ccc4(a2)
        move.l  $7ffc-$cf6c(a2),d6
        move.l  $7ffc-$cf70(a2),d7
        move.l  d6,d5
        or.l    d7,d5
        or.l    d0,d5
        or.l    d1,d5
        bpl.s   .there
        rts
.there  movem.l a2-a6,-(a7)
        moveq   #0,d5
        move.w  $7ffe-$cf5a(a2),d5
        add.w   d5,d5
        neg.l   d5
.at     lea     G-(ROWS+1),a0
        GREL    .at+2
        move.w  (a0,d5.l),d5
        add.w   d4,d5                   ; di
        sub.w   d4,d3                   ; points before the last
        neg.w   d5
        add.w   #$7fff,d5
        lea     1(a3,d5.w),a6           ; for -(a6)
        tst.w   d3
        ble     .last

        cmp.w   #RCPS,d3
        bcc     .far
        move.l  sp_rcp(pc,d3.w*4),d5
        move.w  d3,-(a7)
        ; how much each point adds
        move.l  d6,d4
        eor.l   d0,d4
        swap    d4
        tst.w   d4
        beq.s   .du
        sub.l   d0,d6
        muls.l  d5,d4:d6
        move.w  d4,d6
        swap    d6
        move.l  d6,d4
        bra.s   .du1
.du     moveq   #0,d4
.du1    move.l  d4,$7ffc-$cca0(a2)
        neg.l   d4
        move.l  d4,a5
        move.l  d7,d4
        eor.l   d1,d4
        swap    d4
        tst.w   d4
        beq.s   .dv
        sub.l   d1,d7
        muls.l  d5,d4:d7
        move.w  d4,d7
        swap    d7
        move.l  d7,d4
        bra.s   .dv1
.dv     moveq   #0,d4
.dv1    move.l  d4,$7ffc-$cca4(a2)
        move.w  $7ffe-$ccec(a2),d6
        lsl.l   d6,d1
        lsl.l   d6,d4
        neg.l   d4
        move.l  d4,a4
        move.l  $7ffc-$cf80(a2),d6
        sub.l   d2,d6
        muls.l  d5,d4:d6
        move.w  d4,d6
        swap    d6
        move.l  d6,$7ffc-$ccac(a2)
        lsl.l   #8,d6
        move.l  d6,d5                   ; brightness for two points
        lsl.l   #8,d2
        move.l  d2,d7
        move.w  $7ffe-$cf5e(a2),d4
        move.w  $7ffe-$cf5a(a2),d6
        eor.w   d4,d6
        lsr.w   #1,d6
        bcs.s   .odd
        add.l   #$800000,d7
        bra.s   .even
.odd    add.l   #$800000,d2
.even   not.l   d0                      ; memory runs downwards, so the texture's address does
        not.l   d1
        move.w  $7ffe-$cce8(a2),d3
        move.w  $7ffe-$ccea(a2),d4
        moveq   #0,d6
        move.w  d3,d6
        add.w   d4,d6                   ; the greatest place in the texture
        move.l  g_gsb,a0
        lea     $7fff(a0),a0
        sub.l   d6,a0
        swap    d3
        clr.w   d3
        swap    d4
        clr.w   d4
        move.w  (a7)+,d6
        movem.l d2/d5/d7,-(a7)          ; brightness of the even points, its step, the odd points
        move.w  d6,-(a7)
        lsr.w   #1,d6
        beq     .single

; d6 = pairs to go: as many as have the same two brightnesses
.pairs  move.w  d6,-(a7)
.fewer  subq.w  #1,d6
        beq.s   .one
        moveq   #0,d5
        move.w  d6,d5
        muls.l  4+4(a7),d5              ; how far the brightness gets
        move.l  4(a7),d2
        move.l  d2,d7
        add.l   d5,d7
        eor.l   d2,d7
        cmp.l   #$1000000,d7
        bcc.s   .half
        move.l  4+8(a7),d2
        move.l  d2,d7
        add.l   d5,d7
        eor.l   d2,d7
        cmp.l   #$1000000,d7
        bcs.s   .one
.half   lsr.w   #1,d6
        addq.w  #1,d6
        bra.s   .fewer
.one    move.w  d6,d5                   ; pairs - 1
        bsr     shade_rows
        moveq   #0,d2
        move.w  d5,-(a7)

.pair   move.l  d0,d6
        move.l  d1,d7
        and.l   d3,d6
        and.l   d4,d7
        add.l   d7,d6
        swap    d6
        move.b  (a0,d6.w),d2
        not.b   d2
        move.b  (a1,d2.w),-(a6)
        add.l   a5,d0
        add.l   a4,d1
        move.l  d0,d6
        move.l  d1,d7
        and.l   d3,d6
        and.l   d4,d7
        add.l   d7,d6
        swap    d6
        move.b  (a0,d6.w),d2
        not.b   d2
        move.b  (a3,d2.w),-(a6)
        add.l   a5,d0
        add.l   a4,d1
        dbra    d5,.pair

        moveq   #1,d5
        add.w   (a7)+,d5
        move.w  (a7)+,d6
        sub.w   d5,d6
        move.l  2+4(a7),d2
        muls.l  d5,d2
        add.l   d2,2(a7)
        add.l   d2,2+8(a7)
        tst.w   d6
        bne     .pairs
.single move.w  (a7)+,d6
        lsr.w   #1,d6
        bcc.s   .done
        subq.l  #4,a7                   ; shade_rows expects two words there
        bsr     shade_rows
        addq.l  #4,a7
        moveq   #0,d2
        move.l  d0,d6
        move.l  d1,d7
        and.l   d3,d6
        and.l   d4,d7
        add.l   d7,d6
        swap    d6
        move.b  (a0,d6.w),d2
        not.b   d2
        move.b  (a1,d2.w),-(a6)
        add.l   a5,d0
        add.l   a4,d1
.done   movem.l (a7)+,d2/d5/d7
        movem.l (a7),a2-a3
        not.l   d0
        not.l   d1
        move.l  d0,$7ffc-$ccb0(a2)
        move.l  d1,$7ffc-$ccb4(a2)
        move.l  d2,$7ffc-$ccbc(a2)
        move.l  d7,$7ffc-$ccc0(a2)

.last   move.w  $7ffe-$ccec(a2),d6
        move.w  $7ffe-$cf72(a2),d7
        lsl.w   d6,d7
        and.w   $7ffe-$ccea(a2),d7
        move.w  $7ffe-$cf6e(a2),d6
        and.w   $7ffe-$cce8(a2),d6
        add.w   d7,d6
        neg.w   d6
        add.w   #$7fff,d6
        move.l  g_gsb,a0
        moveq   #0,d2
        move.b  $7fff-$cf82(a2),d2
        lsl.w   #8,d2
        move.b  (a0,d6.w),d2
        add.w   #$6d3e,d2
        neg.l   d2
.at2    lea     G-SHADES,a0
        GREL    .at2+2
        move.b  (a0,d2.l),-(a6)
        movem.l (a7)+,a2-a6
        rts
.far    illegal

; a1 and a3 = where the bytes for two brightnesses (longs at 8(a7) and 16(a7), whole in the
; highest byte) end.  Changes d2 d6 d7
shade_rows:
.at     lea     G-(SHADES+255),a1
        GREL    .at+2
        move.l  a1,a3
        move.w  #$6d3e,d7
        moveq   #0,d2
        move.b  8(a7),d2
        lsl.w   #8,d2
        add.w   d7,d2
        sub.l   d2,a1
        moveq   #0,d2
        move.b  8+8(a7),d2
        lsl.w   #8,d2
        add.w   d7,d2
        sub.l   d2,a3
        rts

; ---- most lines -----------------------------------------------------------------------------
; All lines of a run but the last are drawn from here; the last one goes the long way, which
; leaves every cell as DOS does.  A line that needs more care ends the run: the long way
; draws it, and comes back.  The values that are stepped lie side by side:
        rsreset
QL_XL   rs.l    1                       ; left and right end
QL_XR   rs.l    1
QL_UL   rs.l    1                       ; texture times 1/z there
QL_VL   rs.l    1
QL_UR   rs.l    1
QL_VR   rs.l    1
QL_ZL   rs.l    1                       ; 1/z
QL_ZR   rs.l    1
QL_BL   rs.l    1                       ; brightness
QL_BR   rs.l    1
QL_STEP rs.l    10                      ; what is added from line to line, in the same order
Q_MU    rs.l    1                       ; masks for u and v, in the high word
Q_MV    rs.l    1
Q_TEX   rs.l    1                       ; the texture's highest place, for ~u and ~v
Q_PIC   rs.l    1
Q_SHADE rs.l    1
Q_ROW   rs.l    1                       ; where the next line's offset is
Q_W     rs.w    1                       ; points in a line, lines
Q_H     rs.w    1
Q_SHIFT rs.w    1
Q_Y     rs.w    1                       ; the line, and how many more
Q_LEFT  rs.w    1
Q_LAST  rs.w    1                       ; the last point's place in the texture
Q_REST  rs.w    1                       ; pairs to go
Q_ODD   rs.l    1                       ; where the line begins: the first word
Q_SIZE  rs.w    0

QIN     macro                           ; the value before this line's, and the step
        move.l  $7ffc-\1(a2),d0
        move.l  $7ffc-\2(a2),d1
        sub.l   d1,d0
        move.l  d0,(a1)+
        move.l  d1,QL_STEP-4(a1)
        endm
QOUT    macro
        move.l  (a1)+,$7ffc-\1(a2)
        endm
; brightness \1 (whole part in the high word) -> \2 = its row of the shade table, for ~texel.
; Changes d6
QROW    macro
        move.l  \1,d6
        lsr.l   #8,d6
        and.l   #$ff00,d6
        move.l  Q_SHADE(a2),\2
        sub.l   d6,\2
        endm

; 4(a7) = the line to stop before; [cf5a] and all that is stepped move on
quick_lines:
        move.w  4(a7),d5
        move.w  $7ffe-$cf5a(a2),d4
        bmi.s   .no
        move.w  $7ffe-$2470(a2),d3
        add.w   d3,d3
        cmp.w   d5,d3
        blt.s   .no
        sub.w   d4,d5
        subq.w  #1,d5
        cmp.w   #3,d5
        blt.s   .no
        tst.w   $7ffe-$ccf0(a2)
        bne.s   .go
.no     rts
.go     movem.l a2/a4-a6,-(a7)
        lea     sp_box,a1
        QIN     $cf5c,$cf84
        QIN     $cf68,$cf90
        QIN     $cfac,$cf88
        QIN     $cfb4,$cf8c
        QIN     $cfb0,$cf94
        QIN     $cfb8,$cf98
        QIN     $cf74,$cf9c
        QIN     $cf78,$cfa0
        QIN     $cf7c,$cfa4
        QIN     $cf80,$cfa8
        lea     sp_box,a1
        move.w  d4,Q_Y(a1)
        move.w  d5,Q_LEFT(a1)
        bsr     quick_common
        move.w  d4,d0
        add.w   d0,d0
.at     move.l  #G-(ROWS-1),a0
        GREL    .at+2
        ext.l   d0
        sub.l   d0,a0
        move.l  a0,Q_ROW(a1)
        lea     $7fff(a3),a0
        addq.l  #1,a0
        move.l  a0,Q_PIC(a1)
        move.l  a1,a2

.line   movem.l (a2),d0-d7
        lea     QL_STEP(a2),a1
        add.l   (a1)+,d0
        add.l   (a1)+,d1
        add.l   (a1)+,d2
        add.l   (a1)+,d3
        add.l   (a1)+,d4
        add.l   (a1)+,d5
        add.l   (a1)+,d6
        add.l   (a1)+,d7
        movem.l d0-d7,(a2)
        move.l  d0,a5
        move.l  d2,d0                   ; no sign, not large, and 1/z not small: no quotient
        or.l    d3,d0                   ; overflows
        or.l    d4,d0
        or.l    d5,d0
        cmp.l   #$800000,d0
        bcc     .odd
        move.w  #$100,d0
        ext.l   d0
        cmp.l   d0,d6
        blt     .odd
        cmp.l   d0,d7
        blt     .odd

        moveq   #0,d0                   ; the texture at both ends
        swap    d2
        move.w  d2,d0
        clr.w   d2
        divu.l  d6,d0:d2
        moveq   #0,d0
        swap    d3
        move.w  d3,d0
        clr.w   d3
        divu.l  d6,d0:d3
        moveq   #0,d0
        swap    d4
        move.w  d4,d0
        clr.w   d4
        divu.l  d7,d0:d4
        moveq   #0,d0
        swap    d5
        move.w  d5,d0
        clr.w   d5
        divu.l  d7,d0:d5

        moveq   #$41,d6
        move.l  a5,d0
        bpl.s   .left
        moveq   #0,d0
        move.l  d0,(a2)                 ; it stays so
.left   move.l  d0,Q_ODD(a2)            ; its whole part counts for the pattern
        add.l   d6,d0
        add.l   d6,d1
        swap    d0
        swap    d1
        move.w  Q_W(a2),d6
        cmp.w   d6,d0
        bcc     .odd
        cmp.w   d6,d1
        bcc     .odd
        moveq   #0,d6
        move.l  Q_ROW(a2),a1
        move.w  -(a1),d6
        move.l  a1,Q_ROW(a2)
        add.w   d0,d6
        move.l  Q_PIC(a2),a6
        sub.l   d6,a6

        sub.w   d0,d1                   ; points before the last
        ble     .short
        lea     sp_rcp,a1
        move.l  (a1,d1.w*4),a3
        move.l  d4,a4
        move.l  d5,a1
        move.l  d4,d6
        eor.l   d2,d6
        swap    d6
        tst.w   d6
        beq.s   .du
        sub.l   d2,d4
        move.l  a3,d7
        muls.l  d7,d6:d4
        move.w  d6,d4
        swap    d4
        neg.l   d4
        bra.s   .du1
.du     moveq   #0,d4
.du1    move.l  d4,a5
        move.l  d5,d6
        eor.l   d3,d6
        swap    d6
        tst.w   d6
        beq.s   .dv
        sub.l   d3,d5
        move.l  a3,d7
        muls.l  d7,d6:d5
        move.w  d6,d5
        swap    d5
        bra.s   .dv1
.dv     moveq   #0,d5
.dv1    move.w  Q_SHIFT(a2),d0
        lsl.l   d0,d3
        lsl.l   d0,d5
        neg.l   d5
        movem.l Q_MU(a2),d4/d7/a0       ; and Q_TEX
        move.l  a1,d6
        clr.w   d6                      ; the last point: DOS shifts the whole part alone, 0xDED0,
        lsl.l   d0,d6                   ; and a mask may have bits below it (0x0AFE)
        and.l   d7,d6
        move.l  a4,d0
        and.l   d4,d0
        add.l   d0,d6
        swap    d6
        move.w  d6,Q_LAST(a2)
        move.l  d5,a4
        not.l   d2
        not.l   d3

        lea     QL_BL(a2),a1            ; brightness
        move.l  (a1)+,d0
        move.l  (a1)+,d5
        add.l   QL_STEP-4(a1),d5
        add.l   QL_STEP-8(a1),d0
        move.l  d5,-(a1)
        move.l  d0,-(a1)
        move.w  d1,-(a7)
        cmp.l   d5,d0
        ble.s   .up
        exg     d0,d5
.up     sub.l   #$400,d0                ; rounding: a little lower than the lower one
        move.l  d5,d6
        eor.l   d0,d6
        add.l   d6,d6
        swap    d6
        tst.w   d6
        bne     .slope

        ; all points have the same two rows
        move.l  (a1),d5
        move.w  Q_ODD(a2),d6
        add.w   Q_Y(a2),d6
        lsr.w   #1,d6
        bcc.s   .plus
        add.l   #$8000,d5
        QROW    d5,a1
        sub.l   #$8000,d5
        bra.s   .second
.plus   QROW    d5,a1
        add.l   #$8000,d5
.second QROW    d5,a3
        lsr.w   #1,d1
        beq.s   .tail
        move.w  d1,d5
        subq.w  #1,d5
        moveq   #0,d1
        bsr     quick_pairs
.tail   move.w  (a7)+,d1
        lsr.w   #1,d1
        bcc.s   .final
.oddone moveq   #0,d1
        move.l  d2,d0
        and.l   d4,d0
        and.l   d7,d3
        add.l   d3,d0
        swap    d0
        move.b  (a0,d0.w),d1
        not.b   d1
        move.b  (a1,d1.w),-(a6)
.final  move.l  QL_BR(a2),d0
        QROW    d0,a1
        moveq   #0,d1
        swap    d4
        swap    d7
        add.w   d7,d4                   ; as the texture's place is taken from its end
        sub.w   Q_LAST(a2),d4
        move.b  (a0,d4.w),d1
        not.b   d1
        move.b  (a1,d1.w),-(a6)
.next   addq.w  #1,Q_Y(a2)
        subq.w  #1,Q_LEFT(a2)
        bne     .line
        ; the last line's values, as if stepped there
        move.l  a2,a1
        moveq   #9,d1
.step   move.l  QL_STEP(a1),d0
        add.l   d0,(a1)+
        dbra    d1,.step
.out    move.l  a2,a1
        move.w  Q_Y(a1),d0
        movem.l (a7)+,a2/a4-a6
        move.w  d0,$7ffe-$cf5a(a2)
        QOUT    $cf5c
        QOUT    $cf68
        QOUT    $cfac
        QOUT    $cfb4
        QOUT    $cfb0
        QOUT    $cfb8
        QOUT    $cf74
        QOUT    $cf78
        QOUT    $cf7c
        QOUT    $cf80
.at3    move.l  #G-PICTURE-$7fff,a3
        GREL    .at3+2
        rts
.odd    move.l  QL_STEP+QL_BL(a2),d0
        add.l   d0,QL_BL(a2)
        move.l  QL_STEP+QL_BR(a2),d0
        add.l   d0,QL_BR(a2)
        bra.s   .out

        ; one point: the right end
.short  move.w  Q_SHIFT(a2),d0
        clr.w   d5
        lsl.l   d0,d5
        and.l   Q_MU(a2),d4
        and.l   Q_MV(a2),d5
        add.l   d5,d4
        swap    d4
        move.w  d4,Q_LAST(a2)
        lea     QL_BL(a2),a1
        move.l  QL_STEP(a1),d0
        add.l   d0,(a1)+
        move.l  QL_STEP(a1),d0
        add.l   d0,(a1)
        movem.l Q_MU(a2),d4/d7/a0
        bra     .final

        ; the rows change along the line.  B = brightness of the points without the half, in
        ; halves the row of either changes when B passes one
.slope  move.l  4(a1),d6
        sub.l   (a1),d6
        move.l  (a1),d5
        lea     sp_rcp,a1
        move.l  (a1,d1.w*4),d0
        muls.l  d0,d0:d6
        move.w  d0,d6
        swap    d6                      ; for two points, as brightness times 256 for one
        lsl.l   #8,d6
        lsl.l   #8,d5
        lsr.w   #1,d1
        move.w  d1,Q_REST(a2)
        beq     .rowed
.group  move.l  d5,d0                   ; pairs until then
        and.l   #$7fffff,d0
        tst.l   d6
        beq.s   .all
        bmi.s   .falls
        neg.l   d0
        add.l   #$800000-1,d0
        divu.l  d6,d0
        addq.l  #1,d0
        bra.s   .most
.falls  neg.l   d6
        divu.l  d6,d0
        neg.l   d6
        addq.l  #1,d0
        bra.s   .most
.all    move.l  #$7fff,d0
.most   moveq   #0,d1
        move.w  Q_REST(a2),d1
        cmp.l   d1,d0
        bls.s   .fits
        move.l  d1,d0
.fits   sub.w   d0,Q_REST(a2)
        bsr     .rows
        move.l  d0,d1
        muls.l  d6,d1
        add.l   d1,d5
        movem.l d5/d6,-(a7)
        move.w  d0,d5
        subq.w  #1,d5
        moveq   #0,d1
        bsr     quick_pairs
        movem.l (a7)+,d5/d6
        tst.w   Q_REST(a2)
        bne     .group
.rowed  move.w  (a7)+,d1
        lsr.w   #1,d1
        bcc     .final
        bsr.s   .rows
        bra     .oddone
; the rows of brightness d5 (whole part in the highest byte): a1 for even, a3 for odd points
.rows   movem.l d0/d5/d6,-(a7)
        lsr.l   #8,d5
        move.w  Q_ODD(a2),d0
        add.w   Q_Y(a2),d0
        lsr.w   #1,d0
        bcc.s   .rplus
        QROW    d5,a3
        add.l   #$8000,d5
        QROW    d5,a1
        bra.s   .rout
.rplus  QROW    d5,a1
        add.l   #$8000,d5
        QROW    d5,a3
.rout   movem.l (a7)+,d0/d5/d6
        rts

; d5 + 1 pairs of points: d2 d3 = ~u ~v, d4 d7 their masks, a5 a4 what is added, a0 the texture,
; a1 a3 the rows, a6 just behind the first point's byte.  d1.w = 0; changes d0 d5 d6
quick_pairs:
.pair   move.l  d2,d0
        move.l  d3,d6
        and.l   d4,d0
        and.l   d7,d6
        add.l   d6,d0
        swap    d0
        move.b  (a0,d0.w),d1
        not.b   d1
        move.b  (a1,d1.w),-(a6)
        add.l   a5,d2
        add.l   a4,d3
        move.l  d2,d0
        move.l  d3,d6
        and.l   d4,d0
        and.l   d7,d6
        add.l   d6,d0
        swap    d0
        move.b  (a0,d0.w),d1
        not.b   d1
        move.b  (a3,d1.w),-(a6)
        add.l   a5,d2
        add.l   a4,d3
        dbra    d5,.pair
        rts

; what stays for a run: a1 = sp_box.  Changes d0-d1/a0
quick_common:
        move.w  $7ffe-$2472(a2),d0
        add.w   d0,d0
        move.w  d0,Q_W(a1)
        move.w  $7ffe-$2470(a2),d0
        add.w   d0,d0
        move.w  d0,Q_H(a1)
        move.w  $7ffe-$ccec(a2),Q_SHIFT(a1)
        moveq   #0,d0
        moveq   #0,d1
        move.w  $7ffe-$cce8(a2),d0
        move.w  $7ffe-$ccea(a2),d1
        move.l  g_gsb,a0
        lea     $7fff(a0),a0
        sub.l   d0,a0
        sub.l   d1,a0
        move.l  a0,Q_TEX(a1)
        swap    d0
        swap    d1
        move.l  d0,Q_MU(a1)
        move.l  d1,Q_MV(a1)
.at     move.l  #G-(SHADES+255+$6d3e),a0
        GREL    .at+2
        move.l  a0,Q_SHADE(a1)
        rts

; ---- columns ------------------------------------------------------------------------------
; DOS: 0xFB36, the head of the loop over the columns of a wall
x_0fb36:
        cmp.w   #1,$7ffe-$cf44(a2)
        beq     .translated
        EDGES   $0c,$ccc4
        ble     .translated
        move.w  $7ffe-$d024(a2),d0
        cmp.w   d0,d5
        ble.s   .until
        move.w  d0,d5
.until  move.w  d5,-(a7)
.at     move.l  #G-PICTURE-$7fff,a3
        GREL    .at+2
.column bsr     quick_columns
        bsr     sp_column
        STEPBY  $d010,$cf84
        STEPBY  $cf60,$cf88
        STEPBY  $cf64,$cf8c
        STEPBY  $cf74,$cf9c
        STEPBY  $cf7c,$cfa4
        STEPBY  $d014,$cf90
        STEPBY  $cf6c,$cf94
        STEPBY  $cf70,$cf98
        STEPBY  $cf78,$cfa0
        STEPBY  $cf80,$cfa8
        move.w  $7ffe-$ccc4(a2),d0
        addq.w  #1,d0
        move.w  d0,$7ffe-$ccc4(a2)
        cmp.w   (a7),d0
        blt     .column
        addq.l  #2,a7
        cmp.w   $7ffe-$d024(a2),d0
        blt     x_0fb36
        addq.l  #4,a7
        jmp     L0fc16
.translated
        rts

; ---- most columns: as quick_lines ------------------------------------------------------------
        rsreset
QC_YB   rs.l    1                       ; bottom and top
QC_YT   rs.l    1
QC_VB   rs.l    1                       ; v times 1/z there, u times 1/z at the top
QC_VT   rs.l    1
QC_UT   rs.l    1
QC_ZT   rs.l    1
QC_ZB   rs.l    1
QC_UB   rs.l    1                       ; only its sign counts
QC_BB   rs.l    1                       ; brightness
QC_BT   rs.l    1
; 4(a7) = the column to stop before; [ccc4] and all that is stepped move on
quick_columns:
        move.w  4(a7),d5
        move.w  $7ffe-$ccc4(a2),d4
        bmi.s   .no
        move.w  $7ffe-$2472(a2),d3
        add.w   d3,d3
        cmp.w   d5,d3
        blt.s   .no
        sub.w   d4,d5
        subq.w  #1,d5
        cmp.w   #3,d5
        blt.s   .no
        tst.w   $7ffe-$2688(a2)
        bne.s   .go
.no     rts
.go     movem.l a2/a4-a6,-(a7)
        lea     sp_box,a1
        QIN     $d010,$cf84
        QIN     $d014,$cf90
        QIN     $cf64,$cf8c
        QIN     $cf70,$cf98
        QIN     $cf6c,$cf94
        QIN     $cf78,$cfa0
        QIN     $cf74,$cf9c
        QIN     $cf60,$cf88
        QIN     $cf7c,$cfa4
        QIN     $cf80,$cfa8
        lea     sp_box,a1
        move.w  d4,Q_Y(a1)              ; here the column
        move.w  d5,Q_LEFT(a1)
        bsr     quick_common
        clr.w   Q_MU(a1)                ; u's mask as a long
        move.w  $7ffe-$cce8(a2),Q_MU+2(a1)
        moveq   #0,d0
        move.w  $7ffe-$cce8(a2),d0
        add.l   d0,Q_TEX(a1)            ; the highest place of column 0
.at     move.l  #G-(ROWS+1),Q_ROW(a1)
        GREL    .at+2
        lea     $7fff(a3),a0
        move.l  a0,Q_PIC(a1)
        move.w  $7ffe-$cefc(a2),d0
        neg.w   d0
        move.w  d0,Q_REST(a1)           ; from line to line
        move.l  a1,a2

.column movem.l (a2),d0-d7
        lea     QL_STEP(a2),a1
        add.l   (a1)+,d0
        add.l   (a1)+,d1
        add.l   (a1)+,d2
        add.l   (a1)+,d3
        add.l   (a1)+,d4
        add.l   (a1)+,d5
        add.l   (a1)+,d6
        add.l   (a1)+,d7
        movem.l d0-d7,(a2)
        or.l    d2,d7                   ; as there
        or.l    d3,d7
        or.l    d4,d7
        cmp.l   #$800000,d7
        bcc     .odd
        move.w  #$100,d7
        ext.l   d7
        cmp.l   d7,d5
        blt     .odd
        cmp.l   d7,d6
        blt     .odd

        lsl.l   #8,d7
        add.l   d7,d0                   ; a line more at both ends
        bmi     .odd
        sub.l   d7,d1
        bpl.s   .top
        moveq   #0,d1
.top    move.l  d1,Q_ODD(a2)
        moveq   #$41,d7
        add.l   d7,d0
        add.l   d7,d1
        swap    d0
        swap    d1
        move.w  Q_H(a2),d7
        cmp.w   d7,d0
        bcc     .below
.bottom cmp.w   d7,d1
        bcc     .odd

        divu.l  d5,d4                   ; the texture's column
        and.l   Q_MU(a2),d4
        move.l  Q_TEX(a2),a0
        sub.l   d4,a0
        moveq   #0,d7                   ; v at both ends
        swap    d3
        move.w  d3,d7
        clr.w   d3
        divu.l  d5,d7:d3
        moveq   #0,d7
        swap    d2
        move.w  d2,d7
        clr.w   d2
        divu.l  d6,d7:d2

        move.w  Q_SHIFT(a2),d6
        move.w  Q_MV(a2),d4
        move.l  d2,d7
        swap    d7
        lsl.w   d6,d7                   ; the whole part alone, as at 0xE7F1
        not.w   d7
        and.w   d4,d7                   ; the last point's place

        moveq   #0,d5                   ; DOS begins at the line before rounding, 0xE5E1
        sub.w   Q_ODD(a2),d5
        add.w   d5,d5
        move.l  Q_ROW(a2),a1
        move.w  (a1,d5.w),d5
        add.w   Q_Y(a2),d5
        swap    d5
        clr.w   d5
        swap    d5
        move.l  Q_PIC(a2),a6
        sub.l   d5,a6
        move.w  Q_REST(a2),a5

        sub.w   d1,d0                   ; points before the last
        ble     .short
        move.l  d2,d5
        eor.l   d3,d5
        swap    d5
        tst.w   d5
        beq.s   .dv
        sub.l   d3,d2
        lea     sp_rcp,a1
        move.l  (a1,d0.w*4),d1
        muls.l  d1,d5:d2
        move.w  d5,d2
        swap    d2
        lsl.l   d6,d2
        neg.l   d2
        bra.s   .dv1
.dv     moveq   #0,d2
.dv1    move.l  d2,a4
        move.l  d3,d1
        lsl.l   d6,d1
        not.l   d1

        lea     QL_BL(a2),a1            ; brightness
        move.l  (a1)+,d3                ; bottom
        move.l  (a1)+,d5                ; top
        add.l   QL_STEP-4(a1),d5
        add.l   QL_STEP-8(a1),d3
        move.l  d5,-(a1)
        move.l  d3,-(a1)
        move.l  d3,d2
        swap    d2
        swap    d5
        cmp.w   d2,d5
        bne     .slope                  ; one brightness at both ends: it stays
        swap    d5
        move.w  Q_ODD(a2),d6
        add.w   Q_Y(a2),d6
        lsr.w   #1,d6
        bcc.s   .plus
        add.l   #$8000,d5
        QROW    d5,a1
        sub.l   #$8000,d5
        bra.s   .second
.plus   QROW    d5,a1
        add.l   #$8000,d5
.second QROW    d5,a3
        move.w  d0,-(a7)
        lsr.w   #1,d0
        beq.s   .tail
        move.w  d0,d5
        subq.w  #1,d5
        moveq   #0,d2
        bsr     quick_down
.tail   move.w  (a7)+,d0
        lsr.w   #1,d0
        bcc.s   .final
.oddone moveq   #0,d2
        swap    d1
        and.w   d4,d1
        move.b  (a0,d1.w),d2
        not.b   d2
        move.b  (a1,d2.w),(a6)
        add.l   a5,a6
.final  move.l  QL_BL(a2),d0
        QROW    d0,a1
        moveq   #0,d2
        move.b  (a0,d7.w),d2
        not.b   d2
        move.b  (a1,d2.w),(a6)
        addq.w  #1,Q_Y(a2)
        subq.w  #1,Q_LEFT(a2)
        bne     .column
        move.l  a2,a1
        moveq   #9,d1
.step   move.l  QL_STEP(a1),d0
        add.l   d0,(a1)+
        dbra    d1,.step
.out    move.l  a2,a1
        move.w  Q_Y(a1),d0
        movem.l (a7)+,a2/a4-a6
        move.w  d0,$7ffe-$ccc4(a2)
        QOUT    $d010
        QOUT    $d014
        QOUT    $cf64
        QOUT    $cf70
        QOUT    $cf6c
        QOUT    $cf78
        QOUT    $cf74
        QOUT    $cf60
        QOUT    $cf7c
        QOUT    $cf80
.at3    move.l  #G-PICTURE-$7fff,a3
        GREL    .at3+2
        rts
;       the bottom is not on the picture: the last line, but with the fraction it has
.below  move.w  QC_YB(a2),d0
        addq.w  #1,d0
        cmp.w   d7,d0
        bcc.s   .cut
        move.w  d7,d0                   ; only rounding took it there: DOS draws that line
        bra     .bottom
.cut    move.w  d7,d0
        subq.w  #1,d0
        swap    d0
        move.w  QC_YB+2(a2),d0
        add.l   #$41,d0
        swap    d0
        bra     .bottom
.odd    move.l  QL_STEP+QL_BL(a2),d0
        add.l   d0,QL_BL(a2)
        move.l  QL_STEP+QL_BR(a2),d0
        add.l   d0,QL_BR(a2)
        bra     .out
.short  lea     QL_BL(a2),a1
        move.l  QL_STEP(a1),d0
        add.l   d0,(a1)+
        move.l  QL_STEP(a1),d0
        add.l   d0,(a1)
        bra     .final

        ; the rows change along the column: as in quick_lines
.slope  swap    d5
        move.l  d3,d6
        sub.l   d5,d6
        lea     sp_rcp,a1
        move.l  (a1,d0.w*4),d3
        muls.l  d3,d3:d6
        move.w  d3,d6
        swap    d6
        lsl.l   #8,d6
        lsl.l   #8,d5
        move.w  d0,-(a7)
        lsr.w   #1,d0
        move.w  d0,Q_LAST(a2)
        beq     .rowed
.group  move.l  d5,d0
        and.l   #$7fffff,d0
        tst.l   d6
        beq.s   .all
        bmi.s   .falls
        neg.l   d0
        add.l   #$800000-1,d0
        divu.l  d6,d0
        addq.l  #1,d0
        bra.s   .most
.falls  neg.l   d6
        divu.l  d6,d0
        neg.l   d6
        addq.l  #1,d0
        bra.s   .most
.all    move.l  #$7fff,d0
.most   moveq   #0,d2
        move.w  Q_LAST(a2),d2
        cmp.l   d2,d0
        bls.s   .fits
        move.l  d2,d0
.fits   sub.w   d0,Q_LAST(a2)
        bsr     .rows
        move.l  d0,d2
        muls.l  d6,d2
        add.l   d2,d5
        movem.l d5/d6,-(a7)
        move.w  d0,d5
        subq.w  #1,d5
        moveq   #0,d2
        bsr     quick_down
        movem.l (a7)+,d5/d6
        tst.w   Q_LAST(a2)
        bne     .group
.rowed  move.w  (a7)+,d0
        lsr.w   #1,d0
        bcc     .final
        bsr.s   .rows
        bra     .oddone
.rows   movem.l d0/d5/d6,-(a7)
        lsr.l   #8,d5
        move.w  Q_ODD(a2),d0
        add.w   Q_Y(a2),d0
        lsr.w   #1,d0
        bcc.s   .rplus
        QROW    d5,a3
        add.l   #$8000,d5
        QROW    d5,a1
        bra.s   .rout
.rplus  QROW    d5,a1
        add.l   #$8000,d5
        QROW    d5,a3
.rout   movem.l (a7)+,d0/d5/d6
        rts

; d5 + 1 pairs of points down the picture: d1 = ~v, d4.w its mask, a4 what is added, a0 the
; texture's column, a1 a3 the rows, a6 the first point, a5 to the next.  d2.w = 0; changes d5 d6
quick_down:
.pair   move.l  d1,d6
        swap    d6
        and.w   d4,d6
        move.b  (a0,d6.w),d2
        add.l   a4,d1
        not.b   d2
        move.b  (a1,d2.w),(a6)
        add.l   a5,a6
        move.l  d1,d6
        swap    d6
        and.w   d4,d6
        move.b  (a0,d6.w),d2
        add.l   a4,d1
        not.b   d2
        move.b  (a3,d2.w),(a6)
        add.l   a5,a6
        dbra    d5,.pair
        rts

        cnop    0,4
sp_box: ds.b    Q_SIZE

; DOS: 0xFC75 with 0xFC26 and 0xE570, one column of a wall
x_0fc75:
        addq.l  #4,a7
.at     move.l  #G-PICTURE-$7fff,a3
        GREL    .at+2
sp_column:
        move.l  $7ffc-$d010(a2),d0
        add.l   #$10000,d0
        move.l  d0,$7ffc-$cfe4(a2)
        bpl.s   .low
        clr.l   $7ffc-$cfe4(a2)
.low    move.l  $7ffc-$d014(a2),d0
        sub.l   #$10000,d0
        move.l  d0,$7ffc-$cfe0(a2)
        bpl.s   .high
        clr.l   $7ffc-$cfe0(a2)
.high   move.w  $7ffe-$2470(a2),d7
        add.w   d7,d7
        LIMIT   $cfe6
        LIMIT   $cfe2
        move.w  $7ffe-$2472(a2),d7
        add.w   d7,d7
        LIMIT   $ccc4
        PERSP   $cf6c,$cf78
        move.l  d0,$7ffc-$cfe8(a2)
        move.l  d0,$7ffc-$cf10(a2)
        move.l  d0,d3
        PERSP   $cf60,$cf74
        move.l  d0,$7ffc-$cfec(a2)
        move.l  d0,d4
        PERSP   $cf70,$cf78
        move.l  d0,$7ffc-$cff0(a2)
        move.l  d0,$7ffc-$cf14(a2)
        move.l  d0,d1
        PERSP   $cf64,$cf74
        move.l  d0,$7ffc-$cff4(a2)
        move.l  d0,d7
        move.l  $7ffc-$cf80(a2),d2
        move.l  d2,$7ffc-$cff8(a2)
        move.l  d2,$7ffc-$cf1c(a2)
        move.l  $7ffc-$cf7c(a2),$7ffc-$cffc(a2)
        move.l  $7ffc-$cf78(a2),$7ffc-$d000(a2)
        move.l  $7ffc-$cf74(a2),$7ffc-$d004(a2)
        ; DOS: 0xE570
        moveq   #$41,d0
        move.l  d0,d6
        add.l   $7ffc-$cfe4(a2),d0
        swap    d0
        move.w  d0,$7ffe-$cf26(a2)
        add.l   $7ffc-$cfe0(a2),d6
        swap    d6
        move.w  d6,$7ffe-$cf24(a2)
        move.w  d6,$7ffe-$cf5a(a2)
        sub.w   d6,d0                   ; points before the last
        move.l  d3,d5
        or.l    d4,d5
        or.l    d1,d5
        or.l    d7,d5
        bpl.s   .there
        rts
.there  movem.l a2-a6,-(a7)
        moveq   #0,d5
        move.w  $7ffe-$cfe2(a2),d5
        add.w   d5,d5
        neg.l   d5
.at     lea     G-(ROWS+1),a0
        GREL    .at+2
        move.w  (a0,d5.l),d5
        add.w   $7ffe-$ccc4(a2),d5
        neg.w   d5
        add.w   #$7fff,d5
        lea     (a3,d5.w),a6
        move.l  d3,d5
        swap    d5
        and.w   $7ffe-$cce8(a2),d5
        move.w  d5,$7ffe-$cf2c(a2)
        tst.w   d0
        ble     .last
        cmp.w   #RCPS,d0
        bcc     .far
        lea     sp_rcp(pc),a0
        move.l  (a0,d0.w*4),d5
        move.w  d0,-(a7)
        move.l  d4,d6                   ; across the texture: only noted
        eor.l   d3,d6
        swap    d6
        tst.w   d6
        beq.s   .du
        sub.l   d3,d4
        muls.l  d5,d6:d4
        move.w  d6,d4
        swap    d4
        bra.s   .du1
.du     moveq   #0,d4
.du1    move.l  d4,$7ffc-$cf00(a2)
        move.l  d7,d6
        eor.l   d1,d6
        swap    d6
        tst.w   d6
        beq.s   .dv
        sub.l   d1,d7
        muls.l  d5,d6:d7
        move.w  d6,d7
        swap    d7
        bra.s   .dv1
.dv     moveq   #0,d7
.dv1    move.l  d7,$7ffc-$cf04(a2)
        move.w  $7ffe-$ccec(a2),d6
        lsl.l   d6,d1
        lsl.l   d6,d7
        neg.l   d7
        move.l  d7,a4
        move.l  $7ffc-$cffc(a2),d6
        sub.l   d2,d6
        muls.l  d5,d4:d6
        move.w  d4,d6
        swap    d6
        move.l  d6,$7ffc-$cf0c(a2)
        lsl.l   #8,d6
        move.l  d6,d5
        lsl.l   #8,d2
        move.l  d2,d7
        move.w  $7ffe-$ccc4(a2),d4
        move.w  $7ffe-$cfe2(a2),d6
        eor.w   d4,d6
        lsr.w   #1,d6
        bcs.s   .odd
        add.l   #$800000,d7
        bra.s   .even
.odd    add.l   #$800000,d2
.even   move.l  d2,$7ffc-$cf1c(a2)
        move.l  d7,$7ffc-$cf20(a2)
        not.l   d1
        move.w  $7ffe-$ccea(a2),d4
        move.w  $7ffe-$cf2c(a2),d6
        add.w   d4,d6
        moveq   #0,d3
        move.w  d6,d3
        move.l  g_gsb,a0
        lea     $7fff(a0),a0
        sub.l   d3,a0
        move.w  $7ffe-$cefc(a2),d3
        neg.w   d3
        move.w  d3,a5                   ; to the next line
        move.w  (a7)+,d6
        tst.w   $7ffe-$2688(a2)
        beq     .plain
        move.w  $7ffe-$cffa(a2),d3
        sub.w   $7ffe-$cffe(a2),d3
        movem.l d2/d5/d7,-(a7)
        move.w  d6,-(a7)
        lsr.w   #1,d6
        beq     .single
        tst.w   d3
        bne.s   .pairs
        move.w  d6,-(a7)
        subq.w  #1,d6
        bra.s   .one                    ; one brightness at both ends: it stays

.pairs  move.w  d6,-(a7)
.fewer  subq.w  #1,d6
        beq.s   .one
        moveq   #0,d5
        move.w  d6,d5
        muls.l  4+4(a7),d5
        move.l  4(a7),d2
        move.l  d2,d7
        add.l   d5,d7
        eor.l   d2,d7
        cmp.l   #$1000000,d7
        bcc.s   .half
        move.l  4+8(a7),d2
        move.l  d2,d7
        add.l   d5,d7
        eor.l   d2,d7
        cmp.l   #$1000000,d7
        bcs.s   .one
.half   lsr.w   #1,d6
        addq.w  #1,d6
        bra.s   .fewer
.one    move.w  d6,d5
        bsr     shade_rows
        moveq   #0,d2
        move.w  d5,-(a7)

.pair   move.l  d1,d6
        swap    d6
        and.w   d4,d6
        move.b  (a0,d6.w),d2
        add.l   a4,d1
        not.b   d2
        move.b  (a1,d2.w),(a6)
        add.l   a5,a6
        move.l  d1,d6
        swap    d6
        and.w   d4,d6
        move.b  (a0,d6.w),d2
        add.l   a4,d1
        not.b   d2
        move.b  (a3,d2.w),(a6)
        add.l   a5,a6
        dbra    d5,.pair

        moveq   #1,d5
        add.w   (a7)+,d5
        move.w  (a7)+,d6
        sub.w   d5,d6
        tst.w   d3
        beq.s   .same
        move.l  2+4(a7),d2
        muls.l  d5,d2
        add.l   d2,2(a7)
        add.l   d2,2+8(a7)
.same   tst.w   d6
        bne     .pairs
.single move.w  (a7)+,d6
        lsr.w   #1,d6
        bcc.s   .done
        subq.l  #4,a7
        bsr     shade_rows
        addq.l  #4,a7
        moveq   #0,d2
        move.l  d1,d6
        swap    d6
        and.w   d4,d6
        move.b  (a0,d6.w),d2
        not.b   d2
        move.b  (a1,d2.w),(a6)
        add.l   a5,a6
.done   movem.l (a7)+,d2/d5/d7
        move.l  (a7),a2
        move.l  d2,$7ffc-$cf1c(a2)
        move.l  d7,$7ffc-$cf20(a2)
.end    not.l   d1
        move.l  d1,$7ffc-$cf14(a2)

.last   bsr     .texel
        tst.w   $7ffe-$2688(a2)
        beq.s   .bare
        moveq   #0,d6
        move.b  $7fff-$cffe(a2),d6
        lsl.w   #8,d6
        move.b  d2,d6
        add.w   #$6d3e,d6
        neg.l   d6
.at2    lea     G-SHADES,a0
        GREL    .at2+2
        move.b  (a0,d6.l),d2
.bare   move.b  d2,(a6)
        movem.l (a7)+,a2-a6
        rts
.far    illegal
.texel  move.w  $7ffe-$ccec(a2),d6
        move.w  $7ffe-$cff6(a2),d7
        lsl.w   d6,d7
        and.w   $7ffe-$ccea(a2),d7
        add.w   $7ffe-$cf2c(a2),d7
        neg.w   d7
        add.w   #$7fff,d7
        move.l  g_gsb,a0
        move.b  (a0,d7.w),d2
        rts

; without brightness
.plain  move.w  d6,d5
        lsr.w   #1,d5
        subq.w  #1,d5
        bcs.s   .psingle
.ppair  move.l  d1,d7
        swap    d7
        and.w   d4,d7
        move.b  (a0,d7.w),(a6)
        add.l   a4,d1
        add.l   a5,a6
        move.l  d1,d7
        swap    d7
        and.w   d4,d7
        move.b  (a0,d7.w),(a6)
        add.l   a4,d1
        add.l   a5,a6
        dbra    d5,.ppair
.psingle
        lsr.w   #1,d6
        bcc     .end
        move.l  d1,d7
        swap    d7
        and.w   d4,d7
        move.b  (a0,d7.w),(a6)
        add.l   a5,a6
        bra     .end
