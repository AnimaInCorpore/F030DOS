; The shape drawing of PANZER.EXE's graphics library, written by hand in place of its translation (build.py, HAND).
; Target: MC68030.
;
; DOS: 0x58EB8 and 0x59476 draw a whole shape, plain and through the table of 256 colours at DATA+0x6E48; 0x58AB4 and
; 0x58F9E clip it first, their loops from 0x58C34 and 0x5911E on are here.  translate/lock.py runs them against the
; original.  A shape: six longs, of them 8 x0, 0xC y0, 0x14 y1, then its lines, each a row of
;       0              the end of the line
;       1, n           n pixels to pass over
;       2n, c          n pixels of the colour c
;       2n+1, n bytes  n pixels
; Registers as in the translated code (emit.py): the PC's byte L is at B-L-1, so that both sides are read and written
; downwards.  A long takes two accesses on the Falcon's bus wherever it lies, three at an odd address.
; The loops are shorter than the 256 bytes of the instruction cache.

LOOKUP  equ     $1e0000+$6e48

SETUP   macro                           ; (pane, shape, x, y) -> a0 behind the first token, a1 the first pixel, d5 a line, d4 lines - 1
        move.l  a5,a0
        sub.l   -4(a6),a0               ; {bitmap, x0, y0, x1, y1}
        move.l  a5,a1
        sub.l   -4(a0),a1               ; {pixels, width - 1, height - 1}
        move.l  -8(a1),d5
        addq.l  #1,d5
        ble     .none
        move.l  a5,a2
        sub.l   -8(a6),a2
        move.l  -16(a2),d0
        move.l  -24(a2),d4
        sub.l   d0,d4                   ; lines - 1
        blt     .none                   ; not bmi: the difference may be too large for a long
        add.l   -16(a6),d0
        add.l   -12(a0),d0
        muls.l  d5,d0
        add.l   -12(a2),d0
        add.l   -12(a6),d0
        add.l   -8(a0),d0
        add.l   -4(a1),d0
        move.l  a5,a1
        sub.l   d0,a1
        lea     -$18(a2),a0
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

        cnop    0,4
f58eb8: movem.l d1/d4-d5,-(a7)
        SETUP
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
        bra.s   .none
.line   move.l  a1,a2
        bra     .next
.none
L58f77: moveq   #0,d0
        movem.l (a7)+,d1/d4-d5
        rts

        cnop    0,4
f59476: movem.l d1/d4-d5/a3,-(a7)
        SETUP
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
        bra.s   .none
.line   move.l  a1,a2
        bra     .next
.none
L595a1: moveq   #0,d0
        movem.l (a7)+,d1/d4-d5/a3
        rts

; The clipped lines of 0x58AB4 (d7 = 0) and 0x58F9E (d7 not 0): the pane, the shape's edges and the bitmap are in the
; function's variables, below its ebp.  Changes d0 d2 d3 d6 d7 a0-a2; ebx, esi and edi come back from the stack then.
SH_X0   equ     8
SH_Y0   equ     12
SH_Y1   equ     20
SH_SHAPE equ    44
SH_LEFT equ     48
SH_TOP  equ     52
SH_RIGHT equ    56
SH_BOTTOM equ   60
SH_PIXELS equ   64
SH_WIDE equ     68
shape_rows:
        movem.l a3-a4,-(a7)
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
