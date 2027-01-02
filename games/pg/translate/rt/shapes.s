; The shape drawing of PANZER.EXE's graphics library, written by hand in place of its translation (build.py, HAND).
; Target: MC68030.
;
; DOS: 0x58AB4 and 0x58F9E clip a shape of a file to a pane and draw it, plain and through the table of 256 colours at
; DATA+0x6E48; what is seen as a whole they give to 0x58EB8 and 0x59476, which nobody else calls.  translate/lock.py
; runs them against the original.  A shape: six longs, of them 8 x0, 0xC y0, 0x10 x1, 0x14 y1, then its lines, each a
; row of
;       0              the end of the line
;       1, n           n pixels to pass over
;       2n, c          n pixels of the colour c
;       2n+1, n bytes  n pixels
; Registers as in the translated code (emit.py): the PC's byte L is at B-L-1, so that both sides are read and written
; downwards.  A long takes two accesses on the Falcon's bus wherever it lies, three at an odd address.
; The loops are shorter than the 256 bytes of the instruction cache.
;
; The map is drawn from some fifty shapes with a run for every four or five pixels, each many times over, the windows
; beside it from a few large ones.  So a shape is kept as its solid runs, as they are to be seen: see shape_find.

LOOKUP  equ     $1e0000+$6e48

; The function's variables, below its ebp
SH_X0   equ     8                       ; the shape's edges in the bitmap
SH_Y0   equ     12
SH_X1   equ     16
SH_Y1   equ     20
SH_SHAPE equ    44
SH_LEFT equ     48                      ; the pane's
SH_TOP  equ     52
SH_RIGHT equ    56
SH_BOTTOM equ   60
SH_PIXELS equ   64
SH_WIDE equ     68
; and its arguments: a pane {bitmap, x0, y0, x1, y1}, of that {pixels, width - 1, height - 1}; the file, with the places
; of its shapes from 8 on, a long and another for each; the shape's number; x, y
SH_PANE equ     -12
SH_FILE equ     -16
SH_NUMBER equ   -20
SH_X    equ     -24
SH_Y    equ     -28

; (plain or not, its ends with -1, -2, -3, -4 and 0, the clipped lines), up to there.  The ends with -3 and -4 and behind
; the clipped lines are in the translation.  The PC takes the signs of differences: so does this, with cmp and mi
CLIP    macro
        move.l  a5,d6
        sub.l   a4,d6
        move.l  d6,4(a6)
        lea     8(a6),a4
        movem.l d1/d4-d5,88(a6)
        move.l  a5,a0
        sub.l   SH_PANE(a4),a0
        movem.l -20(a0),d0-d3/a1        ; y1, x1, y0, x0, the bitmap
        move.l  a5,a2
        sub.l   a1,a2
        movem.l -12(a2),d4-d5           ; height - 1, width - 1
        tst.l   d5
        bmi     \2
        tst.l   d4
        bmi     \2
        cmp.l   d5,d1                   ; the pane's edges in the bitmap: d3 d2 d1 d0
        ble.s   .right\@
        move.l  d5,d1
.right\@ cmp.l  d4,d0
        ble.s   .low\@
        move.l  d4,d0
.low\@ move.l  SH_X(a4),d6
        add.l   d3,d6
        move.l  SH_Y(a4),d7
        add.l   d2,d7
        tst.l   d3
        bpl.s   .left\@
        moveq   #0,d3
.left\@ tst.l   d2
        bpl.s   .top\@
        moveq   #0,d2
.top\@ cmp.l   d3,d1
        blt     \3
        cmp.l   d2,d0
        blt     \3
        move.l  SH_NUMBER(a4),d4
        lsl.l   #3,d4
        addq.l  #8,d4
        move.l  SH_FILE(a4),d5
        add.l   d5,d4
        move.l  a5,a0
        sub.l   d4,a0
        add.l   -4(a0),d5
        move.l  a5,a2
        sub.l   d5,a2                   ; the shape; its edges in the bitmap: d6 d7 d4 d5
        move.l  -20(a2),d4
        add.l   d6,d4
        add.l   -12(a2),d6
        cmp.l   d6,d4
        blt     \5
        move.l  -24(a2),d5
        add.l   d7,d5
        add.l   -16(a2),d7
        cmp.l   d7,d5
        blt     \5
        cmp.l   d3,d6
        bmi.s   .part\@
        cmp.l   d6,d1
        bmi.s   .part\@
        cmp.l   d2,d7
        bmi.s   .part\@
        cmp.l   d7,d0
        bmi.s   .part\@
        cmp.l   d3,d4
        bmi.s   .part\@
        cmp.l   d4,d1
        bmi.s   .part\@
        cmp.l   d2,d5
        bmi.s   .part\@
        cmp.l   d5,d0
        bpl     .whole\@
.part\@ cmp.l   d3,d6                   ; both edges on the same side?
        bpl.s   .p1\@
        cmp.l   d3,d4
        bmi     \4
.p1\@  cmp.l   d6,d1
        bpl.s   .p2\@
        cmp.l   d4,d1
        bmi     \4
.p2\@  cmp.l   d2,d7
        bpl.s   .p3\@
        cmp.l   d2,d5
        bmi     \4
.p3\@  cmp.l   d7,d0
        bpl.s   .p4\@
        cmp.l   d5,d0
        bmi     \4
.p4\@  exg     d1,d2                   ; left is in d3
        exg     d1,d3                   ; d1 left, d3 top, d2 right, d0 bottom
        movem.l d1/d3,SH_LEFT(a4)
        move.l  d2,SH_RIGHT(a4)
        move.l  d0,SH_BOTTOM(a4)
        exg     d4,d6                   ; d4 x0, d6 x1
        move.l  d4,SH_X0(a4)
        move.l  d7,SH_Y0(a4)
        move.l  d6,SH_X1(a4)
        move.l  d5,SH_Y1(a4)
        move.l  a5,d0
        sub.l   a2,d0
        move.l  d0,SH_SHAPE(a4)
        move.l  a5,a2
        sub.l   a1,a2
        move.l  -4(a2),d0
        move.l  d0,SH_PIXELS(a4)
        cmp.l   mark_map,d0
        bne.s   .other\@
        bsr     mark_shape              ; panes.s
.other\@ move.l -8(a2),d0
        addq.l  #1,d0
        move.l  d0,SH_WIDE(a4)
        bra     \7
.whole\@ move.l a5,a0
        sub.l   a1,a0
        move.l  -4(a0),d0
        cmp.l   mark_map,d0
        bne.s   .not\@
        bsr     mark_box
.not\@ sub.l  d7,d5
        move.l  d5,d4                   ; lines - 1
        move.l  a5,a0
        sub.l   a1,a0
        move.l  -8(a0),d5
        addq.l  #1,d5                   ; a line
        muls.l  d5,d7
        add.l   d6,d7
        add.l   -4(a0),d7
        move.l  a5,a1
        sub.l   d7,a1                   ; behind the first pixel
        tst.b   shapes_on
        beq.s   .slow\@
        ifeq    \1
        moveq   #0,d0
        else
        bsr     shape_table
        endc
        bsr     shape_find
        bne.s   .slow\@
        bsr     shape_kept
        bra.s   .drawn\@
.slow\@
        ifeq    \1
        bsr     shape_plain
        else
        bsr     shape_coloured
        endc
.drawn\@ lea    124(a6),a6
        bra     \6
\2:    moveq   #-1,d0
        BACK
\3:    moveq   #-2,d0
        BACK
        endm
BACK    macro
        movem.l 88(a6),d1/d4-d5
        move.l  a4,a6
        move.l  a5,a4
        sub.l   -(a6),a4
        subq.l  #4,a6
        rts
        endm

FILL    macro                           ; d0.w pixels, 1 to 127, of the colour d1.b.  Changes d2
        move.b  d1,d2
        lsl.w   #8,d2
        move.b  d1,d2
        move.w  d2,d1
        swap    d1
        move.w  d2,d1
        lsr.w   #1,d0
        bcc.s   .f1\@
        move.b  d1,-(a1)
.f1\@   lsr.w   #1,d0
        bcc.s   .f2\@
        move.w  d1,-(a1)
.f2\@   neg.w   d0
        jmp     (.f3\@,pc,d0.w*2)
        rept    31
        move.l  d1,-(a1)
        endr
.f3\@
        endm

clip_58ab4:
        CLIP    0,L58b33,L58b3e,L58ea2,L58ead,L58e9a,L58c34
clip_58f9e:
        CLIP    1,L5901d,L59028,L59460,L5946b,L59458,L5911e

; A whole shape from its data: a2 = the shape, a1 = behind its first pixel in the bitmap, d5 = a line of that, d4 = the
; shape's lines - 1.  Changes d0-d2 d4 a0-a2; shape_coloured d1 as well
shape_plain:
        lea     -$18(a2),a0
        bra     .line
        cnop    0,4
.copy   lsr.w   #1,d0
        bcc.s   .c1
        move.b  -(a0),-(a1)
.c1     lsr.w   #1,d0
        bcc.s   .c2
        move.w  -(a0),-(a1)
.c2     neg.w   d0
        jmp     (.c3,pc,d0.w*2)
        rept    31
        move.l  -(a0),-(a1)
        endr
.c3
.next   moveq   #0,d0
        move.b  -(a0),d0
        lsr.w   #1,d0
        bcs.s   .odd
        beq.s   .end
        move.b  -(a0),d1
        FILL
        bra.s   .next
.odd    bne     .copy
        move.b  -(a0),d0
        sub.l   d0,a1
        bra.s   .next
.end    sub.l   d5,a2
        move.l  a2,a1
        dbra    d4,.next
        rts
.line   move.l  a1,a2
        bra     .next

shape_coloured:
        move.l  a3,-(a7)
        lea     -$18(a2),a0
        lea     B-LOOKUP-256,a3         ; the colour c is at 255-c here
        moveq   #0,d1
        bra     .line
        cnop    0,4
.copy   move.w  d0,d2
        lsr.w   #2,d2
        and.w   #3,d0
        neg.w   d0
        jmp     (.c1,pc,d0.w*8)
        cnop    0,4
.c0     rept    4
        move.b  -(a0),d1
        not.b   d1
        move.b  (a3,d1.w),-(a1)
        endr
.c1     dbra    d2,.c0
.next   moveq   #0,d0
        move.b  -(a0),d0
        lsr.w   #1,d0
        bcs.s   .odd
        beq.s   .end
        move.b  -(a0),d1
        not.b   d1
        move.b  (a3,d1.w),d1
        FILL
        moveq   #0,d1
        bra     .next
.odd    bne     .copy
        move.b  -(a0),d0
        sub.l   d0,a1
        bra     .next
.end    sub.l   d5,a2
        move.l  a2,a1
        dbra    d4,.next
        move.l  (a7)+,a3
        rts
.line   move.l  a1,a2
        bra     .next

; The clipped lines of 0x58AB4 (d7 = 0) and 0x58F9E (d7 not 0): the pane, the shape's edges and the bitmap are in the
; function's variables, below its ebp.  Changes d0 d2 d3 d6 d7 a0-a2; ebx, esi and edi come back from the stack then.
shape_rows:
        tst.b   shapes_on
        beq     .slow
        movem.l d7/a3,-(a7)
        move.l  a5,a2
        sub.l   SH_SHAPE(a4),a2
        move.l  SH_WIDE(a4),d5
        move.l  SH_Y1(a4),d4
        sub.l   SH_Y0(a4),d4            ; lines - 1
        moveq   #0,d0
        tst.l   d7
        beq.s   .find
        bsr     shape_table
.find   bsr     shape_find
        movem.l (a7)+,d7/a3             ; the flags stay
        beq     shape_kept_rows
.slow   movem.l a3-a4,-(a7)
        move.l  d7,-(a7)
        move.l  a5,a0
        sub.l   SH_SHAPE(a4),a0
        lea     -$18(a0),a0
        move.l  SH_Y0(a4),d1            ; the lines above the pane
        bra.s   .above
.pass   moveq   #0,d0
        move.b  -(a0),d0
        lsr.w   #1,d0
        bcc.s   .even
        beq.s   .one
        sub.l   d0,a0
        bra.s   .pass
.even   beq.s   .passed
.one    subq.l  #1,a0
        bra.s   .pass
.passed addq.l  #1,d1
.above  cmp.l   SH_TOP(a4),d1
        blt.s   .pass
        move.l  SH_Y1(a4),d4            ; the last line
        cmp.l   SH_BOTTOM(a4),d4
        ble.s   .low
        move.l  SH_BOTTOM(a4),d4
.low    sub.l   d1,d4
        blt     .none
        move.l  SH_WIDE(a4),d5
        muls.l  d5,d1
        add.l   SH_PIXELS(a4),d1
        move.l  a5,a2
        sub.l   d1,a2                   ; the bitmap's column 0
        move.l  SH_X0(a4),d0
        move.l  a2,a1
        sub.l   d0,a1
        move.l  a2,d3
        sub.l   SH_LEFT(a4),d3          ; behind the first pixel that is seen
        move.l  a2,d6
        sub.l   SH_RIGHT(a4),d6
        subq.l  #1,d6                   ; the last one
        move.l  a1,a2
        lea     B-LOOKUP-256,a3
        tst.l   (a7)
        bne     .table

        cnop    0,4
.next   moveq   #0,d0
        move.b  -(a0),d0
        lsr.w   #1,d0
        bcs.s   .odd
        beq.s   .end
        move.b  -(a0),d1                ; pixels of one colour
        move.l  a1,d2
        sub.l   d0,a1
        cmp.l   d3,d2
        bls.s   .f1
        move.l  d3,d2
.f1     move.l  a1,d7
        cmp.l   d6,d7
        bhs.s   .f2
        move.l  d6,d7
.f2     sub.l   d7,d2
        bls.s   .next                   ; none of them is seen
        move.l  d7,a4
        subq.w  #1,d2
.fill   move.b  d1,(a4)+
        dbra    d2,.fill
        bra.s   .next
.odd    beq.s   .skip
        move.l  a1,d2
        move.l  a0,d1
        sub.l   d2,d1                   ; from a pixel to its place in the shape
        sub.l   d0,a1
        sub.l   d0,a0
        cmp.l   d3,d2
        bls.s   .c1
        move.l  d3,d2
.c1     move.l  a1,d7
        cmp.l   d6,d7
        bhs.s   .c2
        move.l  d6,d7
.c2     sub.l   d7,d2
        bls.s   .next
        move.l  d7,a4
        add.l   d7,d1
        exg     d1,a0
        lsr.w   #1,d2
        bcc.s   .c3
        move.b  (a0)+,(a4)+
.c3     lsr.w   #1,d2
        bcc.s   .c5
        move.w  (a0)+,(a4)+
        bra.s   .c5
.c4     move.l  (a0)+,(a4)+
.c5     dbra    d2,.c4
        move.l  d1,a0
        bra.s   .next
.skip   move.b  -(a0),d0
        sub.l   d0,a1
        bra     .next
.end    sub.l   d5,a2
        move.l  a2,a1
        sub.l   d5,d3
        sub.l   d5,d6
        dbra    d4,.next
.none   addq.l  #4,a7
        movem.l (a7)+,a3-a4
        rts

        cnop    0,4
.table  moveq   #0,d0
        move.b  -(a0),d0
        lsr.w   #1,d0
        bcs.s   .todd
        beq.s   .tend
        moveq   #0,d1
        move.b  -(a0),d1
        not.b   d1
        move.b  (a3,d1.w),d1
        move.l  a1,d2
        sub.l   d0,a1
        cmp.l   d3,d2
        bls.s   .t1
        move.l  d3,d2
.t1     move.l  a1,d7
        cmp.l   d6,d7
        bhs.s   .t2
        move.l  d6,d7
.t2     sub.l   d7,d2
        bls.s   .table
        move.l  d7,a4
        subq.w  #1,d2
.tfill  move.b  d1,(a4)+
        dbra    d2,.tfill
        bra.s   .table
.todd   beq.s   .tskip
        move.l  a1,d2
        move.l  a0,d1
        sub.l   d2,d1
        sub.l   d0,a1
        sub.l   d0,a0
        cmp.l   d3,d2
        bls.s   .t3
        move.l  d3,d2
.t3     move.l  a1,d7
        cmp.l   d6,d7
        bhs.s   .t4
        move.l  d6,d7
.t4     sub.l   d7,d2
        bls.s   .table
        move.l  d7,a4
        add.l   d7,d1
        exg     d1,a0
        moveq   #0,d0
        subq.w  #1,d2
.t5     move.b  (a0)+,d0
        not.b   d0
        move.b  (a3,d0.w),(a4)+
        dbra    d2,.t5
        move.l  d1,a0
        bra     .table
.tskip  move.b  -(a0),d0
        sub.l   d0,a1
        bra     .table
.tend   sub.l   d5,a2
        move.l  a2,a1
        sub.l   d5,d3
        sub.l   d5,d6
        dbra    d4,.table
        bra     .none

; ---- shapes that are kept ------------------------------------------------------------------
; Under its address, its table and the bitmap's width a shape is kept as one list for all its lines, downwards in memory
; as the pixels are.  A word of it is added to the pixel's address, then comes
;       $8000+c                         one pixel of the colour c
;       (63-n)*2+odd, n bytes           n pixels, 2 to 62; odd: they begin an odd way from the shape's corner
;       (64+3)*2+odd                    the end
; so that the longs can go to even addresses.  Before it is used the shape is compared with what was kept by a sum over
; all its bytes, if the game has read from a file since, and else by one over its first: a shape comes from a file.  That
; is done each time, but only once while 0x14AEF draws the map.  What is not a part of the map is kept when it comes for
; the second time.
KEPT_TABLES equ 8
KEPT_HEADS equ  256
KEPT_MOST equ   62                      ; pixels in one piece
KEPT_ROOM equ   256                     ; more than what a token, the end and an entry need
KEPT_BYTES equ  $10000                  ; no larger ones
KEPT_FIRST equ  32                      ; the first bytes: the size and the place are in them
        rsreset
EN_NEXT rs.l    1
EN_SHAPE rs.l   1                       ; its host address, 0: not valid any more
EN_KEY  rs.l    1                       ; the table's number, the bitmap's width
EN_EPOCH rs.l   1                       ; when it was compared
EN_BYTES rs.l   1                       ; the shape's bytes
EN_SUM  rs.l    1
EN_READS rs.l   1                       ; file_reads then
EN_HEAD rs.l    1                       ; the sum of its first bytes
EN_LIST rs.l    1                       ; behind the list's first word, 0: it cannot be kept
EN_END  rs.l    1                       ; its last word
EN_SIZE rs.w    0

; DOS: 0x14AEF, the map, begins (build.py, MORE); nothing but the flags changes
shapes_begin:
        addq.l  #1,shapes_epoch
        clr.w   shape_now               ; the table may be another one
        st      shapes_map
        rts

; The number of the table at LOOKUP -> d0.  Changes d1
shape_table:
        move.w  shape_now,d0
        bne.s   .out
        movem.l a0-a2,-(a7)
.again  lea     shape_tables,a1
        moveq   #1,d0
        bra.s   .in
.table  lea     B-LOOKUP-256,a0
        move.l  a1,a2
        moveq   #63,d1
.long   cmpm.l  (a0)+,(a2)+
        dbne    d1,.long
        beq.s   .found
        lea     256(a1),a1
        addq.w  #1,d0
.in     cmp.w   shape_ntables,d0
        bls.s   .table
        cmp.w   #KEPT_TABLES,d0
        bls.s   .new
        clr.w   shape_ntables           ; too many of them: from the start
        bsr     shapes_forget
        bra.s   .again
.new    move.w  d0,shape_ntables
        lea     B-LOOKUP-256,a0
        moveq   #63,d1
.copy   move.l  (a0)+,(a1)+
        dbra    d1,.copy
.found  move.w  d0,shape_now
        movem.l (a7)+,a0-a2
.out    rts

; Changes d1 a0
shapes_forget:
        lea     shape_heads,a0
        move.w  #KEPT_HEADS-1,d1
.head   clr.l   (a0)+
        dbra    d1,.head
        move.l  shape_high,shape_at
        rts

; What is kept of a shape: d0 = the table's number, 0 without one; a2 = the shape, d5 = a line of the bitmap, d4 = the
; shape's lines - 1 -> eq, a2 = the entry, and nothing else may use them until the caller sets shapes_on; or ne.
; Changes d0-d3 d6 d7, a2 if it is eq
shape_find:
        sf      shapes_on               ; an interrupt that draws does it without this
        move.l  a2,d1
        move.l  d1,d6
        lsr.l   #5,d6
        add.w   d1,d6
        add.w   d0,d6
        and.w   #KEPT_HEADS-1,d6
        move.l  d5,d2
        swap    d0
        clr.w   d0
        add.l   d0,d2
        tst.b   shapes_map
        bne.s   .map
        addq.l  #1,shapes_epoch         ; to be compared each time
.map    move.l  a3,-(a7)
        lea     shape_heads,a3
        lea     (a3,d6.w*4),a3
        move.l  (a3),d7
        bra.s   .in
.next   move.l  (a2),d7                 ; EN_NEXT
.in     move.l  d7,a2
        tst.l   d7
        beq.s   .none
        cmp.l   EN_SHAPE(a2),d1
        bne.s   .next
        cmp.l   EN_KEY(a2),d2
        bne.s   .next
        move.l  shapes_epoch,d3
        cmp.l   EN_EPOCH(a2),d3
        beq.s   .good
        move.l  a0,-(a7)
        move.l  d1,a0
        move.l  file_reads,d3
        cmp.l   EN_READS(a2),d3
        bne.s   .all
        bsr.s   shape_head
        move.l  (a7)+,a0
        cmp.l   EN_HEAD(a2),d0
        beq.s   .same
        bra.s   .another
.all    move.l  EN_BYTES(a2),d6
        bsr.s   shape_sum
        move.l  (a7)+,a0
        cmp.l   EN_SUM(a2),d0
        beq.s   .same
.another
        clr.l   EN_SHAPE(a2)            ; another shape lies there now
        tst.b   shapes_map
        bne.s   .make
        bra.s   .cannot                 ; perhaps the next time
.none   tst.b   shapes_map
        bne.s   .make
        lea     shape_seen-shape_heads(a3),a2
        cmp.l   (a2),d1
        beq.s   .make
        move.l  d1,(a2)
        bra.s   .cannot
.make   bsr     shape_make
.same   move.l  shapes_epoch,EN_EPOCH(a2)
        move.l  file_reads,EN_READS(a2)
.good   move.l  EN_SHAPE(a2),d1
        tst.l   EN_LIST(a2)
        beq.s   .cannot
        move.l  (a7)+,a3
        moveq   #0,d0
        rts
.cannot move.l  (a7)+,a3
        move.l  d1,a2
        st      shapes_on
        moveq   #1,d0
        rts

; The sum of the first bytes of the shape a0, whose entry is a2 -> d0.  Changes d6 d7 a0
shape_head:
        moveq   #KEPT_FIRST,d6
        cmp.l   EN_BYTES(a2),d6
        bls.s   shape_sum
        move.l  EN_BYTES(a2),d6
; The sum of the d6 bytes before a0 -> d0.  Changes d6 d7 a0
shape_sum:
        sub.l   d6,a0
        move.l  d6,d0                   ; their number, too
        move.l  d6,d7
        lsr.l   #4,d7
        bra.s   .in
.long   rept    4
        add.l   (a0)+,d0
        rol.l   #5,d0
        endr
.in     dbra    d7,.long
        and.w   #15,d6
        moveq   #0,d7
        bra.s   .byte
.b      move.b  (a0)+,d7
        add.l   d7,d0
        rol.l   #5,d0
.byte   dbra    d6,.b
        rts

; Draw the entry a2, a1 = behind the shape's first pixel in the bitmap.  Changes d0-d2 a0-a2
shape_kept:
        move.l  EN_LIST(a2),a0
        moveq   #1,d2
        move.l  a1,d1
        and.w   d1,d2
        move.l  EN_END(a2),a2           ; the end is not to be taken for an odd one
        move.w  d2,d1
        add.w   #(64+3)*2,d1
        move.w  d1,(a2)
        bra.s   .run

        cnop    0,4
.one    move.b  d0,-(a1)
.run    adda.w  -(a0),a1
        move.w  -(a0),d0
        bmi.s   .one
        eor.w   d2,d0
        lsr.w   #1,d0
        bcs.s   .odd
.even   lsr.w   #1,d0
        bcc.s   .byte
        lsr.w   #1,d0
        bcs.s   .l1
        move.w  -(a0),-(a1)
.l1     jmp     (.a,pc,d0.w*2)
.a      rept    15
        move.l  -(a0),-(a1)
        endr
        bra.s   .run
        bra.s   .done                   ; d0 was 16
.byte   lsr.w   #1,d0
        bcs.s   .l2
        move.w  -(a0),-(a1)
.l2     jmp     (.b,pc,d0.w*2)
.b      rept    15
        move.l  -(a0),-(a1)
        endr
        move.b  -(a0),-(a1)
        bra     .run
.odd    move.b  -(a0),-(a1)
        addq.w  #1,d0
        bra     .even
.done   st      shapes_on
        rts

; Draw the entry a2 clipped; the rest as in shape_rows.  In it: a0 the list, a1 the pixel, a3 the lowest address of this
; line, d3 behind the first pixel of it that is seen, d6 the last one, d5 a line, d4 lines still to come
shape_kept_rows:
        movem.l a3-a4,-(a7)
        move.l  EN_LIST(a2),a0
        move.l  SH_Y0(a4),d1
        move.l  SH_BOTTOM(a4),d4
        muls.l  d5,d1
        add.l   SH_PIXELS(a4),d1
        move.l  a5,d3
        sub.l   d1,d3                   ; the line's column 0
        move.l  d3,d6
        move.l  d3,a1
        sub.l   SH_X0(a4),a1            ; the corner
        sub.l   SH_LEFT(a4),d3
        sub.l   SH_RIGHT(a4),d6
        subq.l  #1,d6
        move.l  a1,a3
        move.l  SH_TOP(a4),d2
        sub.l   SH_Y0(a4),d2            ; lines above the pane
        ble.s   .low
        move.l  d2,d1
        muls.l  d5,d1
        sub.l   d1,a3
        sub.l   d1,d3
        sub.l   d1,d6
        sub.l   SH_TOP(a4),d4           ; lines that are seen, - 1, or more
        bra.s   .above
.low    sub.l   SH_Y0(a4),d4
        sub.l   d5,a3
        bra     .next

.skip   subq.l  #1,a1
.above  adda.w  -(a0),a1
        move.w  -(a0),d0
        cmp.l   a3,a1
        bls.s   .there
        tst.w   d0
        bmi.s   .skip
        lsr.w   #1,d0
        moveq   #63,d1
        sub.w   d0,d1
        bmi     .end
        sub.l   d1,a0
        sub.l   d1,a1
        bra.s   .above
.there  sub.l   d5,a3
        bra.s   .have

        cnop    0,4
.out    subq.l  #1,a1
.next   adda.w  -(a0),a1
        move.w  -(a0),d0
.have   cmp.l   a3,a1
        bls.s   .line
.in     tst.w   d0
        bmi.s   .one
        lsr.w   #1,d0
        moveq   #63,d1
        sub.w   d0,d1
        bmi.s   .end
        move.l  a1,d2
        move.l  a0,a2
        sub.l   a1,a2                   ; from a pixel to its place in the list
        sub.l   d1,a1
        sub.l   d1,a0
        cmp.l   d3,d2
        bls.s   .c1
        move.l  d3,d2
.c1     move.l  a1,d7
        cmp.l   d6,d7
        bhs.s   .c2
        move.l  d6,d7
.c2     sub.l   d7,d2
        bls.s   .next                   ; none of them is seen
        move.l  d7,a4
        add.l   d7,a2
        lsr.w   #1,d7
        bcc.s   .c3
        move.b  (a2)+,(a4)+
        subq.w  #1,d2
.c3     move.w  d2,d1
        lsr.w   #2,d1
        bra.s   .c5
.c4     move.l  (a2)+,(a4)+
.c5     dbra    d1,.c4
        btst    #1,d2
        beq.s   .c6
        move.w  (a2)+,(a4)+
.c6     btst    #0,d2
        beq.s   .next
        move.b  (a2)+,(a4)+
        bra.s   .next
.one    cmp.l   d3,a1
        bhi.s   .out
        cmp.l   d6,a1
        bls.s   .out
        move.b  d0,-(a1)
        bra.s   .next
.line   sub.l   d5,a3
        sub.l   d5,d3
        sub.l   d5,d6
        subq.l  #1,d4
        bmi.s   .end
        cmp.l   a3,a1
        bls.s   .line
        bra.s   .in
.end    movem.l (a7)+,a3-a4
        st      shapes_on
        rts

; Keep the shape: d1 = where it is, d2 = the key, a3 = the head of its chain, d4 = lines - 1, d5 = a line -> a2.
; Changes d0-d3 d6 d7.
; In it: a0 the shape, a3 the list, a2 the second word of the piece that is being made, d2 that piece's pixels, d3 where
; we are and a1 the end of the piece before, both from the corner, a4 the table or 0, a5 the shape's address
        rsreset
SM_KEY  rs.l    1
SM_HEAD rs.l    1
SM_WIDE rs.l    1
SM_LINE rs.l    1                       ; where the line begins, from the corner
SM_LINES rs.w   1
SM_SIZE rs.w    0
shape_make:
        movem.l d4-d5/a0-a1/a4-a5,-(a7)
        lea     -SM_SIZE(a7),a7
        move.l  d2,SM_KEY(a7)
        move.l  a3,SM_HEAD(a7)
        move.l  d5,SM_WIDE(a7)
        move.w  d4,SM_LINES(a7)
        move.l  d1,a5
.again  sub.l   a4,a4
        tst.w   SM_KEY(a7)
        beq.s   .plain
        lea     B-LOOKUP-256,a4
.plain  lea     -$18(a5),a0
        move.l  shape_at,a3
        move.w  SM_LINES(a7),d4
        clr.l   SM_LINE(a7)
        moveq   #0,d2
        moveq   #0,d3
        sub.l   a1,a1
        cmp.l   #$7ff,SM_WIDE(a7)
        bhi     .never
.token  move.l  a3,d0
        sub.l   shape_low,d0
        cmp.l   #KEPT_ROOM,d0
        blt     .full
        moveq   #0,d0
        move.b  -(a0),d0
        lsr.w   #1,d0
        bcs.s   .odd
        beq.s   .eol
        moveq   #0,d7                   ; pixels of one colour
        move.b  -(a0),d7
        move.l  a4,d6
        beq.s   .fill
        not.b   d7
        move.b  (a4,d7.w),d7
.fill   bsr.s   .piece
.f      move.b  d7,-(a3)
        dbra    d5,.f
        tst.w   d0
        bne.s   .fill
        bra.s   .token
.odd    beq.s   .skip
.copy   bsr.s   .piece
        move.l  a4,d6
        bne.s   .mapped
.c      move.b  -(a0),-(a3)
        dbra    d5,.c
        bra.s   .copied
.mapped moveq   #0,d7
.m      move.b  -(a0),d7
        not.b   d7
        move.b  (a4,d7.w),-(a3)
        dbra    d5,.m
.copied tst.w   d0
        bne.s   .copy
        bra.s   .token
.skip   bsr     .close
        moveq   #0,d0
        move.b  -(a0),d0
        add.l   d0,d3
        bra.s   .token
.eol    bsr     .close
        move.l  shape_at,d6
        sub.l   a3,d6
        cmp.l   #KEPT_BYTES,d6
        bhi     .never
        sub.l   SM_LINE(a7),d3
        cmp.l   SM_WIDE(a7),d3          ; wider than the bitmap: shape_kept_rows could not tell the lines
        bgt     .never
        move.l  SM_LINE(a7),d3
        add.l   SM_WIDE(a7),d3
        move.l  d3,SM_LINE(a7)
        dbra    d4,.token
        clr.w   -(a3)
        move.w  #(64+3)*2,-(a3)
        move.l  a3,d1                   ; its last word,
        move.l  shape_at,d2             ; its first
        bra     .entry

; d0 pixels are to come: d5 + 1 of them go to the piece now, the others stay in d0.  Changes d6
.piece  cmp.w   #KEPT_MOST,d2
        bne.s   .room
        bsr.s   .close
.room   tst.w   d2
        bne.s   .old
        move.l  a1,d6                   ; a new one
        sub.l   d3,d6
        move.w  d6,a2
        cmp.l   a2,d6
        bne.s   .far
        move.w  d6,-(a3)
        moveq   #1,d6
        and.w   d3,d6
        move.w  d6,-(a3)
        move.l  a3,a2
.old    moveq   #KEPT_MOST,d5
        sub.w   d2,d5
        cmp.w   d0,d5
        ble.s   .all
        move.w  d0,d5
.all    sub.w   d5,d0
        add.w   d5,d2
        ext.l   d5
        add.l   d5,d3
        subq.w  #1,d5
        rts
.far    addq.l  #4,a7
        bra.s   .never

; The piece ends, if there is one.  Changes d6
.close  tst.w   d2
        beq.s   .closed
        cmp.w   #1,d2
        beq.s   .single
        moveq   #63,d6
        sub.w   d2,d6
        add.w   d6,d6
        or.w    d6,(a2)
        bra.s   .next
.single move.w  #$8000,d6
        move.b  (a3)+,d6
        move.w  d6,(a2)
.next   move.l  d3,a1
        moveq   #0,d2
.closed rts

.full   move.l  shape_at,d0             ; once more, without the others, if there are any
        cmp.l   shape_high,d0
        beq.s   .never
        bsr     shapes_forget
        bra     .again
.never  lea     -$18(a5),a0             ; it cannot be kept: an entry without a list
        move.l  shape_at,a3
        moveq   #0,d1
        moveq   #0,d2
.entry  move.l  a3,d0
        moveq   #-4,d6
        and.l   d6,d0
        move.l  d0,a2
        lea     -EN_SIZE(a2),a2
        cmp.l   shape_low,a2
        blo.s   .full
        move.l  a2,shape_at
        move.l  SM_HEAD(a7),a3
        move.l  (a3),(a2)               ; EN_NEXT
        move.l  a2,(a3)
        move.l  a5,EN_SHAPE(a2)
        move.l  SM_KEY(a7),EN_KEY(a2)
        move.l  d2,EN_LIST(a2)
        move.l  d1,EN_END(a2)
        move.l  a5,d6
        sub.l   a0,d6
        move.l  d6,EN_BYTES(a2)
        move.l  a5,a0
        bsr     shape_sum
        move.l  d0,EN_SUM(a2)
        move.l  a5,a0
        bsr     shape_head
        move.l  d0,EN_HEAD(a2)
        lea     SM_SIZE(a7),a7
        movem.l (a7)+,d4-d5/a0-a1/a4-a5
        rts

; The pixels of a letter that has some left out, from 0x5C756 on: d2 pixels a line, d3 lines, d4 and d5 stand on
; them and on the screen.  Each is looked up in the colours at LT_COLOURS, and $ff is left out.  The stack gives ebx,
; esi and edi back behind it, and eax is made anew.
LT_COLOURS equ -32
LT_SKIP equ 0                           ; from the end of a line to the next, in the letter
LT_WIDE equ 4
LT_DOWN equ 8                           ; the same on the screen
letter_rows:
        move.l  a5,a0
        sub.l   d4,a0
        move.l  a5,a1
        sub.l   d5,a1
        move.l  a5,a2
        sub.l   LT_COLOURS(a4),a2
        moveq   #-1,d7
        moveq   #-1,d1
.pixel  move.b  -(a0),d7
        not.b   d7                      ; -1 - the pixel
        move.b  (a2,d7.l),d0
        cmp.b   d1,d0
        beq.s   .out
        move.b  d0,-(a1)
        subq.l  #1,d2
        bne.s   .pixel
        bra.s   .next
.out    subq.l  #1,a1
        subq.l  #1,d2
        bne.s   .pixel
.next   sub.l   LT_SKIP(a4),a0
        sub.l   LT_DOWN(a4),a1
        move.l  LT_WIDE(a4),d2
        subq.l  #1,d3
        bne.s   .pixel
        rts

; The variables; for the tests build.py puts them where the translation may write
SHAPE_VARS macro                        ; low, high: where the entries lie; -1
        cnop    0,4
shape_low: dc.l \1
shape_high: dc.l \2
shape_at: dc.l  \2                     ; the lowest of them
shapes_epoch: dc.l 0
shape_heads: ds.l KEPT_HEADS
shape_seen: ds.l KEPT_HEADS             ; shapes that came once
shape_tables: ds.b KEPT_TABLES*256
shape_now: dc.w 0                       ; the number of the one at LOOKUP, 0: not known
shape_ntables: dc.w 0
shapes_on: dc.b \3                      ; they are kept
shapes_map: dc.b 0                      ; the map is being drawn
        cnop    0,4
        endm
        ifnd    POOL
        SHAPE_VARS 0,0,0                ; host.s gets the memory
        endc
