; What the films and the rooms draw with, by hand: pictures of runs, the search for room in the heap, filling.
; Target: MC68030.  translate/leaf.py compares them with DOS.
; record: analysis/translation.md#by-hand
;
; The PC's memory runs downwards here: a byte at L is at TOP-1-L, so its next byte is -(a0).

; d2.w bytes from a0 to a1, both of them downwards, none or many.  Changes d2/d7
        macro   DOWN
        move.w  d2,d7
        lsr.w   #4,d7
        beq.s   .few\@
        subq.w  #1,d7
.more\@ move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        dbra    d7,.more\@
.few\@  lsl.b   #5,d2                   ; the lower four bits, one after the other
        bcc.s   .eight\@
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
.eight\@ add.b  d2,d2
        bcc.s   .four\@
        move.l  -(a0),-(a1)
.four\@ add.b   d2,d2
        bcc.s   .two\@
        move.w  -(a0),-(a1)
.two\@  add.b   d2,d2
        bcc.s   .one\@
        move.b  -(a0),-(a1)
.one\@
        endm

; d2.w bytes, each the next one of a0, to a1.  Changes d0/d2/d7
        macro   FILL
        move.b  -(a0),d0
        move.w  d2,d7
        subq.w  #8,d7
        bcs.s   .few\@
        move.b  d0,d7                   ; four of them
        lsl.w   #8,d0
        move.b  d7,d0
        move.w  d0,d7
        swap    d0
        move.w  d7,d0
        move.w  d2,d7
        lsr.w   #2,d7
        subq.w  #1,d7
.long\@ move.l  d0,-(a1)
        dbra    d7,.long\@
        and.w   #3,d2
.few\@  subq.w  #1,d2
        bcs.s   .done\@
.byte\@ move.b  d0,-(a1)
        dbra    d2,.byte\@
.done\@
        endm

; a row's runs: d1.w bytes in all, from a0 to a1.  Each begins with its length * 2, and 1 if it is one byte again
; and again.  Most are shorter than 8 bytes: these have their own instructions, 16 bytes for each of the two kinds.  All
; of them and what leads there are in the cache together.  Changes d0-d2/d7/a2
        macro   RUNS
        moveq   #0,d2
        lea     .short\@(pc),a2
        tst.w   d1
        bne.w   .run\@
        bra.w   .row\@
        cnop    0,16
.short\@
; 1
        move.b  -(a0),-(a1)
        subq.w  #1,d1
        bne.w   .run\@
        bra.w   .row\@
        cnop    0,16
.same1\@ move.b -(a0),d0
.all1\@
        move.b  d0,-(a1)
        subq.w  #1,d1
        bne.w   .run\@
        bra.s   .out\@
.out\@  bra.w   .row\@
        cnop    0,16
; 2
        move.w  -(a0),-(a1)
        subq.w  #2,d1
        bne.w   .run\@
        bra.w   .row\@
        cnop    0,16
.same2\@ move.b -(a0),d0
.all2\@
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        subq.w  #2,d1
        bne.w   .run\@
        bra.s   .out\@
        cnop    0,16
; 3
        move.w  -(a0),-(a1)
        move.b  -(a0),-(a1)
        subq.w  #3,d1
        bne.w   .run\@
        bra.w   .row\@
        cnop    0,16
.same3\@ move.b -(a0),d0
.all3\@
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        subq.w  #3,d1
        bne.w   .run\@
        bra.s   .out\@
        cnop    0,16
; 4
        move.l  -(a0),-(a1)
        subq.w  #4,d1
        bne.w   .run\@
        bra.w   .row\@
        cnop    0,16
.same4\@ move.b -(a0),d0
.all4\@
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        subq.w  #2,d1
        bra.s   .all2\@
        cnop    0,16
; 5
        move.l  -(a0),-(a1)
        move.b  -(a0),-(a1)
        subq.w  #5,d1
        bne.w   .run\@
        bra.w   .row\@
        cnop    0,16
.same5\@ move.b -(a0),d0
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        subq.w  #3,d1
        bra.s   .all2\@
        cnop    0,16
; 6
        move.l  -(a0),-(a1)
        move.w  -(a0),-(a1)
        subq.w  #6,d1
        bne.w   .run\@
        bra.w   .row\@
        cnop    0,16
.same6\@ move.b -(a0),d0
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        subq.w  #3,d1
        bra.s   .all3\@
        cnop    0,16
; 7
        move.l  -(a0),-(a1)
        move.w  -(a0),-(a1)
        move.b  -(a0),-(a1)
        subq.w  #7,d1
        bne.w   .run\@
        bra.w   .row\@
        cnop    0,16
.same7\@ move.b -(a0),d0
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        move.b  d0,-(a1)
        subq.w  #3,d1
        bra.s   .all4\@
        cnop    0,16
.run\@  move.b  -(a0),d2                ; the rest of its word is 0
        subq.w  #2,d2
        cmp.w   #14,d2
        bcc.w   .long\@
        add.w   d2,d2
        jmp     0(a2,d2.w*8)
.long\@ addq.w  #2,d2
        lsr.w   #1,d2
        bcs.w   .wide\@
        sub.w   d2,d1
        DOWN
        moveq   #0,d2
        tst.w   d1
        bne.w   .run\@
        bra.w   .row\@
.wide\@ sub.w   d2,d1
        FILL
        moveq   #0,d2
        tst.w   d1
        bne.w   .run\@
.row\@
        endm

; DOS: 0xB3584(esi = a picture, ecx = x, edx = y): all of it is within the canvas.  A row: words, bytes * 2 and 1 if
; there are runs, x, y; 0 behind the last.  The stars are rows of one pixel, several in a line.  Changes d0-d3
F_b3584:
        movem.l d4-d5/a4,-(a7)
        move.l  a5,a0
        sub.l   d4,a0
        moveq   #0,d4
        move.w  PC-1-$fbbf6,d4          ; the canvas's line
        mulu.l  d4,d3
        add.l   d2,d3
        add.l   PC-3-$fbbe4,d3
        move.l  a5,a4
        sub.l   d3,a4
        moveq   #2,d5
.next   move.w  -(a0),d1
        cmp.w   d5,d1
        beq.s   .first
.other  move.w  d1,d2
        beq     .end
        moveq   #0,d0
        move.w  -(a0),d0
        move.l  a4,a1
        sub.l   d0,a1
        move.w  -(a0),d0
        mulu.w  d4,d0
        sub.l   d0,a1
        lsr.w   #1,d1
        bcs     .runs
        move.w  d1,d2
        DOWN
        bra     .next
; one pixel: a1 = the line's start, d3 = its y
.first  move.l  -(a0),d0                ; y and x
        move.l  d0,d3
        swap    d3
.line   move.w  d3,d1
        mulu.w  d4,d1
        move.l  a4,a1
        sub.l   d1,a1
.at     neg.w   d0
        move.b  -(a0),-1(a1,d0.w)
        move.w  -(a0),d1
        cmp.w   d5,d1
        bne.s   .other
        move.l  -(a0),d0
        move.l  d0,d1
        swap    d1
        cmp.w   d3,d1
        beq.s   .at
        move.w  d1,d3
        bra.s   .line
.runs   RUNS
        bra     .next
.end    movem.l (a7)+,d4-d5/a4
        rts

; DOS: 0xB3605(esi = a picture, cx = x, dx = y): what is within the clip [0xFBBF2], [0xFBBEA], [0xFBBEC], [0xFBBEE].
; The original unpacks a row's runs into the buffer at [0xFBB9C] first and copies from there; nobody else reads
; that.  Changes d0-d3
F_b3605:
        movem.l d4-d6/a4,-(a7)
        move.w  d2,PC-1-$d3370
        move.w  d3,PC-1-$d3372
        move.l  a5,a0
        sub.l   d4,a0
        move.l  a5,a4
        sub.l   PC-3-$fbbe4,a4          ; the canvas
        move.w  d2,a2
        move.w  d3,a3
; the rows above the clip, as long as there is none within (DOS: 0xB3739)
.above  move.w  -(a0),d1
        beq     .end
        move.w  -(a0),d5
        add.w   a2,d5                   ; x
        move.w  -(a0),d3
        add.w   a3,d3                   ; y
        cmp.w   PC-1-$fbbea,d3
        bge     .row
        lsr.w   #1,d1
        bcs.s   .over
        moveq   #0,d0
        move.w  d1,d0
        sub.l   d0,a0
        bra     .above
.over   bsr     .skip
        bra     .above

.next   move.w  -(a0),d1
        cmp.w   #2,d1
        beq     .dots
.other  tst.w   d1
        beq     .end
        move.w  -(a0),d5
        add.w   a2,d5
        move.w  -(a0),d3
        add.w   a3,d3
.row    cmp.w   PC-1-$fbbee,d3
        bge     .end
        ext.l   d3
        moveq   #0,d0
        move.w  PC-1-$fbbf6,d0
        mulu.l  d0,d3
        move.l  a4,a1
        sub.l   d3,a1
        ext.l   d5
        moveq   #0,d6                   ; bytes to the left of the clip
        moveq   #0,d0
        move.w  PC-1-$fbbf2,d0
        cmp.l   d0,d5
        bge.s   .left
        move.l  d0,d6
        sub.l   d5,d6
        move.l  d0,d5
.left   sub.l   d5,a1
        moveq   #0,d4
        move.w  PC-1-$fbbec,d4
        sub.l   d5,d4                   ; the room up to its right edge
        moveq   #0,d0
        move.w  d1,d0
        lsr.w   #1,d0
        tst.l   d4
        ble     .out
        sub.l   d6,d0
        ble     .out                    ; all of it is to the left
        cmp.l   d4,d0
        bge.s   .room
        move.l  d0,d4                   ; the bytes to be seen
.room   lsr.w   #1,d1
        bcs.s   .runs
        sub.l   d6,a0
        sub.l   d4,d0                   ; to the right of them
        move.w  d4,d2
        DOWN
        sub.l   d0,a0
        bra     .next
.runs   tst.l   d6
        bne     .part
        cmp.w   d4,d1
        bne     .part
        move.l  a2,-(a7)
        RUNS
        move.l  (a7)+,a2
        bra     .next
.out    lsr.w   #1,d1
        bcs.s   .out_runs
        moveq   #0,d0
        move.w  d1,d0
        sub.l   d0,a0
        bra     .next
.out_runs
        bsr     .skip
        bra     .next
.end    movem.l (a7)+,d4-d6/a4
        rts
; rows of one pixel: a1 = the line at the clip's left edge, d4 = its y in the picture, d5 = the edge's x there,
; d6 = the clip's width, d2 = 2
.dots   move.w  PC-1-$fbbf2,d5
        move.w  PC-1-$fbbec,d6
        sub.w   d5,d6
        bgt.s   .some
        moveq   #0,d6
.some   sub.w   a2,d5
        moveq   #2,d2
        move.l  -(a0),d0                ; y and x
        move.l  d0,d4
        swap    d4
.line   move.w  d4,d7
        add.w   a3,d7
        cmp.w   PC-1-$fbbee,d7
        bge     .end
        ext.l   d7
        moveq   #0,d1
        move.w  PC-1-$fbbf6,d1
        mulu.l  d1,d7
        move.l  a4,a1
        sub.l   d7,a1
        moveq   #0,d1
        move.w  PC-1-$fbbf2,d1
        sub.l   d1,a1
.dot    sub.w   d5,d0
        cmp.w   d6,d0
        bhs.s   .past_dot
        neg.w   d0
        move.b  -(a0),-1(a1,d0.w)
.on     move.w  -(a0),d1
        cmp.w   d2,d1
        bne     .other
        move.l  -(a0),d0
        move.l  d0,d7
        swap    d7
        cmp.w   d4,d7
        beq.s   .dot
        move.w  d7,d4
        bra.s   .line
.past_dot
        subq.l  #1,a0
        bra.s   .on
; a part of a row's runs: d1.w bytes in all, less d6 at the left, of the others d4
.part   moveq   #0,d2
        move.b  -(a0),d2
        lsr.w   #1,d2
        scs     d3                      ; the same byte again and again
        sub.w   d2,d1
        sub.w   d2,d6
        bcs.s   .in                     ; some of them are to be seen
        tst.b   d3
        beq.s   .past
        subq.l  #1,a0
        bra.s   .part
.past   sub.l   d2,a0
        bra.s   .part
.in     move.w  d6,d0
        neg.w   d0                      ; so many, d2 before them,
        sub.w   d0,d2
        moveq   #0,d6
        moveq   #0,d5                   ; and d5 behind
        sub.w   d0,d4
        bcc.s   .wide
        add.w   d4,d0
        sub.w   d4,d5
        moveq   #0,d4
.wide   tst.b   d3
        bne.s   .fill
        sub.l   d2,a0
        move.w  d0,d2
        DOWN
        sub.l   d5,a0
        bra.s   .more
.fill   move.w  d0,d2
        FILL
.more   tst.w   d4
        bne     .part
        bsr     .skip                   ; the rest of the row is to the right
        bra     .next
; past d1.w bytes' runs
.skip   tst.w   d1
        beq.s   .rts
.past_run
        moveq   #0,d2
        move.b  -(a0),d2
        lsr.w   #1,d2
        bcs.s   .one
        sub.l   d2,a0
        sub.w   d2,d1
        bne.s   .past_run
.rts    rts
.one    subq.l  #1,a0
        sub.w   d2,d1
        bne.s   .past_run
        rts

; DOS: 0x8C3A4(eax = a heap, edx = bytes): the first block that is free and large enough, its number, or 0xFFFF.
; [[0xD2F84] + 0x102]: eight bytes for each block: its address, the next one's number, 1 if it is used.
; Changes d3
F_8c3a4:
        move.l  a5,a0
        sub.l   d0,a0                   ; the heap
        move.l  PC-3-$d2f84,d7
        move.l  a5,a1
        sub.l   d7,a1
        move.l  a5,a2
        sub.l   -4-$102(a1),a2          ; the blocks
        moveq   #0,d0
        move.w  -2-$c(a0),d0            ; the first one
.block  cmp.w   #$ffff,d0
        beq.s   .rts
        move.l  d0,d7
        neg.l   d7
        btst    #0,-1-6(a2,d7.l*8)
        bne.s   .used
        move.w  -2-4(a2,d7.l*8),d0
        cmp.w   #$ffff,d0
        beq.s   .last
        neg.l   d0
        move.l  -4(a2,d0.l*8),d0        ; it ends where the next one begins
.size   sub.l   -4(a2,d7.l*8),d0
        cmp.l   d0,d3
        bgt.s   .small
        move.l  d7,d0
        neg.l   d0
.rts    rts
.last   move.l  -4-4(a0),d0             ; it ends with the heap
        add.l   -4-8(a0),d0
        bra.s   .size
.small  moveq   #0,d0
.used   move.w  -2-4(a2,d7.l*8),d0
        bra.s   .block

; DOS: 0x8FEB7(eax = to, ecx = longs, edx = what to fill them with): eax = behind them, ecx = 0
F_8feb7:
        move.l  d0,d7
        sub.l   #$a0000,d7
        cmp.l   #640*480,d7
        bhs.s   .else
        st      past_film                ; the display's page: what the film does not show by itself
.else   move.l  a5,a1
        sub.l   d0,a1
        move.l  d2,d7
        lsl.l   #2,d7
        add.l   d7,d0
        move.l  d2,d7
        lsr.l   #4,d2
        beq.s   .few
.many   rept    16
        move.l  d3,-(a1)
        endr
        subq.l  #1,d2
        bne.s   .many
.few    moveq   #15,d2
        and.l   d2,d7
        beq.s   .rts
.long   move.l  d3,-(a1)
        subq.l  #1,d7
        bne.s   .long
.rts    moveq   #0,d2
        rts

; the \1st pixel below a1 from that at d7 below a0, and on by the step: d6 and d2 / 65536.  14 bytes
        macro   GLYPH
        tst.b   -1(a0,d7.l)
        beq.s   .not\@
        move.b  d3,-\1(a1)
.not\@  add.w   d2,d0
        subx.l  d6,d7
        endm

; DOS: 0x877E0(eax = a picture 320 wide, dx and bx = from where in it, cx and [esp+4] = the step there less one, whole
; and in 65536ths, [esp+8] and [esp+12] = to where in the canvas, [esp+16] = how many, [esp+20] = the colour): one line
; of the title's text, narrower: where the picture is not 0 the colour.  Nearly half of a line is its blank margin:
; what is blank at its two ends is left out.  Changes d0-d3
F_877e0:
        cmp.w   #8,d2
        bhs     T_877e0
        move.w  -14(a6),d7
        subq.w  #1,d7
        cmp.w   #640,d7
        bhs     T_877e0                 ; none, or more than there is room for
        movem.l d4-d6,-(a7)
        move.l  d0,d4
        muls.w  #320,d1
        add.l   d1,d4
        ext.l   d3
        add.l   d3,d4                   ; the first pixel
        move.l  a5,a0
        sub.l   PC-3-$fbbcc,a0
        moveq   #0,d0
        move.w  -2(a0),d0               ; the canvas
        move.w  d0,-(a7)
        bsr     F_8ba84
        move.l  a5,a1
        sub.l   d0,a1
        move.w  -10(a6),d0
        muls.w  #320,d0
        move.w  -6(a6),d1
        ext.l   d1
        add.l   d1,d0
        sub.l   d0,a1
        move.l  a5,a0
        sub.l   d4,a0
        moveq   #0,d0
        move.w  d2,d0                   ; how far in the picture, in 65536ths
        move.w  d2,d6
        addq.w  #1,d6
        swap    d6
        move.w  -2(a6),d6               ; the step
        move.w  -14(a6),d1              ; pixels
        moveq   #0,d5
        move.w  d1,d5
        subq.w  #1,d5
        mulu.l  d6,d5
        add.l   d0,d5
        clr.w   d5
        swap    d5
        addq.w  #1,d5                   ; so many of the picture's
; the blank ones at the left
        move.l  a0,a2
        move.w  d5,d4
        addq.w  #3,d4
        lsr.w   #2,d4
        move.w  d4,d2
        subq.w  #1,d4
.left   tst.l   -(a2)
        dbne    d4,.left
        beq     .out                    ; all of it is blank
        subq.w  #1,d2
        sub.w   d4,d2                   ; blank longs
        cmp.w   #3,d2
        blo.s   .right
        lsl.w   #2,d2
        swap    d2
        clr.w   d2
        sub.l   d0,d2
        add.l   d6,d2
        subq.l  #1,d2
        divu.l  d6,d2                   ; so many that are not drawn: the next one begins at that long or behind it
        sub.w   d2,d1
        ble     .out
        sub.w   d2,a1
        mulu.l  d6,d2
        add.l   d2,d0
; and at the right
.right  move.l  a0,a2
        sub.w   d5,a2
        move.w  d5,d2
        lsr.w   #2,d2
        move.w  d2,d4
        beq.s   .draw
        subq.w  #1,d4
.blank  tst.l   (a2)+
        dbne    d4,.blank
        subq.w  #1,d2
        sub.w   d4,d2                   ; blank longs
        cmp.w   #3,d2
        blo.s   .draw
        lsl.w   #2,d2
        sub.w   d2,d5
        moveq   #0,d2
        move.w  d5,d2
        swap    d2
        sub.l   d0,d2
        bls     .out
        add.l   d6,d2
        subq.l  #1,d2
        divu.l  d6,d2
        cmp.w   d1,d2
        bhs.s   .draw
        move.w  d2,d1
.draw   move.l  d0,d7
        clr.w   d7
        swap    d7
        neg.l   d7                      ; from the first pixel, backwards in this memory
        move.w  d6,d2
        clr.w   d6
        swap    d6
        move.b  -17(a6),d3
        subq.w  #1,d1                   ; 16 at a time, the first time as many as are left
        moveq   #15,d4
        and.w   d1,d4
        eor.w   #15,d4
        add.w   d4,a1
        lsr.w   #4,d1
        move.w  d4,d5
        lsl.w   #4,d5
        add.w   d4,d4
        sub.w   d4,d5
        jmp     .pixels(pc,d5.w)
.pixels
        GLYPH   1
        GLYPH   2
        GLYPH   3
        GLYPH   4
        GLYPH   5
        GLYPH   6
        GLYPH   7
        GLYPH   8
        GLYPH   9
        GLYPH   10
        GLYPH   11
        GLYPH   12
        GLYPH   13
        GLYPH   14
        GLYPH   15
        GLYPH   16
        lea     -16(a1),a1
        dbra    d1,.pixels
.out    moveq   #0,d0
        move.w  (a7)+,d0
        bsr     F_8bb34
        movem.l (a7)+,d4-d6
        lea     -20(a6),a6
        rts

; DOS: 0xB453C, a case of 0xB4528's list(esi = it: words, 0, x, y, width, height, colour): a rectangle.  The films clear
; their whole canvas with it.  Changes d0-d3
F_b453c:
        addq.l  #4,a6
        move.l  a5,a0
        sub.l   d4,a0
        moveq   #12,d7
        add.l   d7,d4
        moveq   #0,d3
        move.w  PC-1-$fbbf6,d3          ; the canvas's line
        subq.l  #2,a0
        moveq   #0,d0
        move.w  -(a0),d0                ; x
        move.w  -(a0),d1                ; y
        mulu.w  d3,d1
        add.l   d0,d1
        add.l   PC-3-$fbbe4,d1
        move.l  a5,a1
        sub.l   d1,a1
        moveq   #0,d1
        move.w  -(a0),d1                ; the width
        moveq   #0,d2
        move.w  -(a0),d2                ; the height
        move.w  -(a0),d0
        move.b  d0,d7
        lsl.w   #8,d0
        move.b  d7,d0
        move.w  d0,d7
        swap    d0
        move.w  d7,d0
        move.l  d0,a2
        sub.l   d1,d3                   ; from a line's end to the next one
        bne.s   .line
        mulu.l  d2,d1                   ; whole lines: all of them are one
        moveq   #1,d2
.line   move.l  d1,d7
        beq.s   .next
        cmp.l   #16,d7
        blo.s   .few
        moveq   #3,d5
        move.l  a1,d0
        and.l   d0,d5                   ; up to a whole long
        move.l  a2,d0
        sub.l   d5,d7
        bra.s   .in
.odd    move.b  d0,-(a1)
.in     dbra    d5,.odd
        sub.l   #64,d7
        blo.s   .rest
.many   rept    16
        move.l  d0,-(a1)
        endr
        sub.l   #64,d7
        bhs.s   .many
.rest   add.w   #64,d7
.few    subq.w  #4,d7
        blo.s   .last
.long   move.l  d0,-(a1)
        subq.w  #4,d7
        bhs.s   .long
.last   addq.w  #4,d7
        beq.s   .next
.byte   move.b  d0,-(a1)
        subq.w  #1,d7
        bne.s   .byte
.next   sub.l   d3,a1
        subq.l  #1,d2
        bne.s   .line
        bra     L_b452c

; DOS: 0x8BA84(ax = a block's number) -> eax = where it is, or 0; one more is in use, [0xD2F8C].  The original writes a
; line into its log if [0xD2F4A] is more than 2.
F_8ba84:
        cmp.w   #2,PC-1-$d2f4a
        bgt     T_8ba84
        tst.w   d0
        beq.s   .none
        move.l  a5,a0
        sub.l   PC-3-$d2f84,a0
        move.l  a5,a1
        sub.l   -4-$102(a0),a1
        move.w  #$fff,d7
        and.w   d0,d7
        subq.w  #1,d7
        and.l   #$ffff,d7
        neg.l   d7
        and.l   #$f000,d0
        lsr.w   #8,d0
        neg.l   d0
        move.l  -4(a0,d0.l),d0
        add.l   -4(a1,d7.l*8),d0
        addq.w  #1,PC-1-$d2f8c
        rts
.none   moveq   #0,d0
        rts
; DOS: 0x8BB34(ax = a block's number): one less is in use
F_8bb34:
        move.w  PC-1-$d2f4a,d7
        ext.l   d7
        cmp.w   #2,d7
        bgt     T_8bb34
        tst.w   d0
        beq.s   .none
        subq.w  #1,PC-1-$d2f8c
.none   move.l  d7,d0
        rts

; DOS: 0xB408B, 0xB40CA and 0xB4110 in 0xB3CB0, a picture of runs in another size(ax = [esp+0x5C] / 256): dx pixels from
; [esp] on to eax, or so often the one in bl, each of them as often as [0xFDF48 + cx] says: its column's width.
; They run in the frame of 0xB3CB0 (natives.LOOPS).  Changes d0-d3
scaled_same:
        tst.w   d3
        bgt.s   .some
        moveq   #1,d3                   ; none counts as one there
.some   bsr     scaled
.pixel  move.b  -(a2),d7
        ble.s   .none
.put    move.b  d1,-(a1)
        subq.b  #1,d7
        bne.s   .put
.none   dbra    d3,.pixel
        sub.l   a1,a3
        add.l   a3,d0
        rts
scaled_row:
        tst.w   d3
        bgt.s   .some
        moveq   #1,d3
.some   move.l  a5,a0
        sub.l   -4(a6),a0
        moveq   #0,d7
        move.w  d3,d7
        add.l   d7,-4(a6)
        bsr     scaled
.pixel  move.b  -(a0),d1
        move.b  -(a2),d7
        ble.s   .none
.put    move.b  d1,-(a1)
        subq.b  #1,d7
        bne.s   .put
.none   dbra    d3,.pixel
        sub.l   a1,a3
        add.l   a3,d0
        rts
; a1 = a3 = to, a2 = the widths, d3 = pixels - 1
scaled: move.w  d2,d7
        ext.l   d7
        move.l  #PC+1-$fdf48,a2
        sub.l   d7,a2
        add.w   d3,d2
        move.l  a5,a1
        sub.l   d0,a1
        move.l  a1,a3
        subq.w  #1,d3
        rts

; ---- the CD's streams --------------------------------------------------------------------------------------
; DOS: 0x89600(eax = the picture before, edx = what the file says, ebx = the new one, over the one before): 40 x 25
; blocks of 8 x 8 pixels, each of them the same, moved, moved in part, or runs of four kinds (films.md#streams).  In
; the end the new picture is the one before, too.  Changes d0-d1/d3
; record: analysis/functions/films.md#streams
F_89600:
        movem.l d0-d2/d4-d6,-(a7)
        move.l  a5,a0
        sub.l   d3,a0                   ; what the file says
        move.l  a5,a1
        sub.l   d1,a1                   ; the new picture
        sub.l   d0,d1
        move.l  d1,d4                   ; from there to the one before, in this memory
        move.l  #25<<16+40,d3           ; rows of blocks, blocks
        bra     .block
; The runs.  They and what leads to them fit into the cache.  a1 = the next pixel, a2 = from there to where the picture
; before has it, d5 = pixels to the end of the block's line, d6 = lines behind this one; most runs have 1 to 7 pixels
        cnop    0,16
.op     moveq   #0,d0
        move.b  -(a0),d0
        lsr.w   #1,d0
        bcs.s   .odd
; 0: new pixels
.new    cmp.w   d5,d0
        bhs.s   .new_row
        sub.w   d0,d5
        subq.w  #4,d0
        bcs.s   .new_few
        move.l  -(a0),-(a1)
        neg.w   d0
        jmp     .new_end(pc,d0.w*2)
.new_few neg.w  d0
        jmp     .new_end-8(pc,d0.w*2)
        move.b  -(a0),-(a1)
        move.b  -(a0),-(a1)
        move.b  -(a0),-(a1)
.new_end bra.s  .op
.odd    lsr.w   #1,d0
        bcs.s   .had
        beq     .run
; 1: they stay
.keep   cmp.w   d5,d0
        bhs.s   .keep_row
        sub.w   d0,d5
        sub.w   d0,a1
        bra.s   .op
.keep_row
        sub.w   d5,d0
        sub.w   d5,a1
        lea     -312(a1),a1
        moveq   #8,d5
        dbra    d6,.keep
        bra     .done
; 3: from the picture before
.had    cmp.w   d5,d0
        bhs.s   .had_row
        sub.w   d0,d5
        subq.w  #4,d0
        bcs.s   .had_few
        move.l  -4(a1,a2.l),-(a1)
        neg.w   d0
        jmp     .had_end(pc,d0.w*4)
.had_few neg.w  d0
        jmp     .had_end-16(pc,d0.w*4)
        move.b  -1(a1,a2.l),-(a1)
        move.b  -1(a1,a2.l),-(a1)
        move.b  -1(a1,a2.l),-(a1)
.had_end bra    .op
; to the end of the line, and on
.new_row
        sub.w   d5,d0
        btst    #3,d5
        bne.s   .new_line
        neg.w   d5
        jmp     .new_on(pc,d5.w*2)
.new_line
        move.l  -(a0),-(a1)
        move.l  -(a0),-(a1)
        bra.s   .new_on
        rept    7
        move.b  -(a0),-(a1)
        endr
.new_on lea     -312(a1),a1
        moveq   #8,d5
        subq.w  #1,d6
        bmi     .done
        tst.w   d0
        bne     .new
        bra     .op
.had_row
        sub.w   d5,d0
        btst    #3,d5
        bne.s   .had_line
        neg.w   d5
        jmp     .had_on(pc,d5.w*4)
.had_line
        move.l  -4(a1,a2.l),-(a1)
        move.l  -4(a1,a2.l),-(a1)
        bra.s   .had_on
        rept    7
        move.b  -1(a1,a2.l),-(a1)
        endr
.had_on lea     -312(a1),a1
        moveq   #8,d5
        subq.w  #1,d6
        bmi     .done
        tst.w   d0
        bne     .had
        bra     .op
.done   lea     2560-8(a1),a1           ; from the line below the block to the next block
.next   subq.w  #1,d3
        beq     .row
.block  move.w  -(a0),d0
        cmp.w   #$7ffd,d0
        bge.s   .special
        move.l  d4,a2
        sub.w   d0,a2
        moveq   #8,d5
        moveq   #7,d6
        bra     .op
.special
        sub.w   #$7ffe,d0
        bmi.s   .moved
        bne.s   .mask
        subq.l  #8,a1                   ; $7ffe: the same
        bra.s   .next
; $7ffd: moved
.moved  move.l  d4,a2
        sub.w   -(a0),a2
        moveq   #7,d6
.line   move.l  -4(a1,a2.l),-(a1)
        move.l  -4(a1,a2.l),-(a1)
        lea     -312(a1),a1
        dbra    d6,.line
        bra.s   .done
; $7fff: moved, but for the pixels whose bits are set.  The original looks for $0b where it means $b0, and with these
; four bits leaves the other pixel as it is, too
.mask   move.l  d4,a2
        sub.w   -(a0),a2
        moveq   #7,d6
.bits   move.b  -(a0),d0
        move.b  d0,d1
        and.b   #$f0,d1
        cmp.b   #$b0,d1
        bne.s   .right
        or.b    #$f0,d0
.right  cmp.b   #$ff,d0
        beq.s   .none
PIXEL   set     1
        rept    8
        lsr.b   #1,d0
        bcs.s   *+8
        move.b  -PIXEL(a1,a2.l),-PIXEL(a1)
PIXEL   set     PIXEL+1
        endr
.none   lea     -320(a1),a1
        dbra    d6,.bits
        bra     .done
; 1 by itself: how many, and the colour
.run    move.b  -(a0),d0
        move.b  -(a0),d1
        move.b  d1,d2
        lsl.w   #8,d1
        move.b  d2,d1
        move.w  d1,d2
        swap    d1
        move.w  d2,d1
.fill   cmp.w   d5,d0
        bhs.s   .fill_row
        sub.w   d0,d5
        bra.s   .left
.pixel  move.b  d1,-(a1)
.left   dbra    d0,.pixel
        bra     .op
.fill_row
        sub.w   d5,d0
        subq.w  #1,d5
.to_end move.b  d1,-(a1)
        dbra    d5,.to_end
.whole  lea     -312(a1),a1
        moveq   #8,d5
        subq.w  #1,d6
        bmi     .done
        cmp.w   d5,d0
        blo.s   .fill
        move.l  d1,-(a1)
        move.l  d1,-(a1)
        subq.w  #8,d0
        bra.s   .whole
.row    lea     -2560+320(a1),a1
        sub.l   #1<<16,d3
        add.w   #40,d3
        cmp.l   #40,d3
        bne     .block
        movem.l (a7)+,d0-d2/d4-d6
        move.l  d1,d3
        move.l  #320*200,d1
        bra     F_b0aa1

; ---- palettes ---------------------------------------------------------------------------------------------
; A film makes a palette for each of its pictures: three loops over 256 colours of three bytes (natives.LOOPS).
; They run in the frame of the function that they belong to, at a6, and leave its counter at the end.
; A palette: its first and its last colour at 0x34 and 0x36; its colours are elsewhere.

; the part of a run of colours that two palettes have: d0.l = the first one's number in a0's, d1.l = behind the last,
; d3.l = from there to its number in a1's.  d0 to d1 afterwards, less or equal: none
        macro   BOTH
        move.w  -2-$34(a0),d7
        ext.l   d7
        cmp.l   d7,d0
        bge.s   .one\@
        move.l  d7,d0
.one\@  move.w  -2-$34(a1),d7
        ext.l   d7
        sub.l   d3,d7
        cmp.l   d7,d0
        bge.s   .two\@
        move.l  d7,d0
.two\@  move.w  -2-$36(a0),d7
        ext.l   d7
        addq.l  #1,d7
        cmp.l   d7,d1
        ble.s   .three\@
        move.l  d7,d1
.three\@
        move.w  -2-$36(a1),d7
        ext.l   d7
        addq.l  #1,d7
        sub.l   d3,d7
        cmp.l   d7,d1
        ble.s   .four\@
        move.l  d7,d1
.four\@
        endm
; \1 = where colour \2.l of the palette \1 is, its colours at the PC's address \3.  Changes d7
        macro   COLOUR
        move.w  -2-$34(\1),d7
        ext.l   d7
        neg.l   d7
        add.l   \2,d7
        move.l  a5,\1
        sub.l   d7,\1
        sub.l   d7,\1
        sub.l   d7,\1
        sub.l   \3,\1
        endm

; DOS: 0x986D3 in 0x98388(esi, edi = palettes, ax, dx = the first colours, [ebp-4] = ax, [ebp-8] = how many):
; [ebp-12] = 0 if there is another one.  Changes d0-d3
palette_same:
        move.w  -18(a6),d1
        ext.l   d1
        move.w  -22(a6),d2
        ext.l   d2
        add.l   d2,d1                   ; behind the last
        ext.l   d0
        ext.l   d3
        sub.l   d0,d3
        move.l  d1,-(a7)
        tst.w   -14(a6)
        beq     .done
        move.l  a5,a0
        sub.l   d4,a0
        move.l  a5,a1
        sub.l   d5,a1
        BOTH
        sub.l   d0,d1
        ble     .done
        add.l   d0,d3
        COLOUR  a0,d0,-12(a6)
        COLOUR  a1,d3,-8(a6)
        move.w  d1,d2
        add.w   d2,d1
        add.w   d2,d1                   ; bytes
        move.w  d1,d2
        lsr.w   #2,d2
        beq.s   .bytes
        subq.w  #1,d2
.long   move.l  -(a0),d0
        cmp.l   -(a1),d0
        dbne    d2,.long
        bne.s   .other
.bytes  and.w   #3,d1
        beq.s   .done
        subq.w  #1,d1
.byte   move.b  -(a0),d0
        cmp.b   -(a1),d0
        dbne    d1,.byte
        beq.s   .done
.other  clr.l   -16(a6)
.done   move.l  (a7)+,d0
        rts

; DOS: 0x980E8 in 0x97E58([ebp-24] = the palette that they come from, [ebp-12] = where they go; ax, dx = the numbers
; there, ecx = 1, or -1 from the last one on; [ebp-8] = the first ax, [ebp-4] = how many).  Changes d0-d3
palette_move:
        move.w  -22(a6),d1
        ext.l   d1
        ext.l   d0
        ext.l   d3
        sub.l   d0,d3
        move.l  d1,d0
        move.w  -26(a6),d7
        ext.l   d7
        add.l   d7,d1                   ; d0 to d1, whichever way
        move.l  d1,-(a7)
        move.l  a5,a0
        sub.l   -8(a6),a0
        move.l  a5,a1
        sub.l   -20(a6),a1
        BOTH
        sub.l   d0,d1
        ble     .done
        add.l   d0,d3
        COLOUR  a0,d0,-16(a6)
        COLOUR  a1,d3,-4(a6)
        move.w  d1,d0
        add.w   d0,d1
        add.w   d0,d1                   ; bytes
        move.w  d1,d0
        lsr.w   #2,d0
        and.w   #3,d1
        tst.w   d2
        bmi.s   .back
        bra.s   .in
.long   move.l  -(a0),-(a1)
.in     dbra    d0,.long
        bra.s   .in1
.byte   move.b  -(a0),-(a1)
.in1    dbra    d1,.byte
        bra.s   .done
.back   moveq   #0,d2                   ; onto themselves, to a higher place: from their end
        move.w  d0,d2
        lsl.l   #2,d2
        add.w   d1,d2
        sub.l   d2,a0
        sub.l   d2,a1
        bra.s   .in2
.up     move.b  (a0)+,(a1)+
.in2    dbra    d1,.up
        bra.s   .in3
.up4    move.l  (a0)+,(a1)+
.in3    dbra    d0,.up4
.done   move.l  (a7)+,d0
        rts

; DOS: 0x99726 in 0x99430: what the display is to get of a palette, as far as it has it: from the first colour that is
; new.  ax, [ebp-12] = its first and last colour, bx = the first one to look at, [ebp-16] = bx, edi = [ebp-4] = how
; many, cx = its place in the display; [ebp-24] = its colours, [ebp-40] = the display's.
; esi = how many are new, [ebp-20] = where, [ebp-28] = from where.  Changes d0-d3/d5
palette_new:
        ext.l   d0                      ; the palette's first
        ext.l   d1
        ext.l   d2
        sub.l   d1,d2                   ; from one's number to the other's
        move.w  -38(a6),d3
        ext.l   d3
        move.w  -26(a6),d7
        ext.l   d7
        add.l   d7,d3
        move.l  d3,-(a7)                ; behind the last
        move.w  -30(a6),d7
        ext.l   d7
        addq.l  #1,d7
        cmp.l   d7,d3
        ble.s   .last
        move.l  d7,d3
.last   cmp.l   d0,d1
        bge.s   .first
        move.l  d0,d1
.first  sub.l   d1,d3                   ; so many
        ble     .none
        move.l  d1,d5
        sub.l   d0,d5
        move.l  d5,d7
        add.l   d7,d5
        add.l   d7,d5
        add.l   -20(a6),d5              ; the PC's address of the first one
        move.l  a5,a0
        sub.l   d5,a0
        add.l   d1,d2                   ; its place in the display
        move.l  d2,d7
        add.l   d7,d7
        add.l   d2,d7
        add.l   -4(a6),d7
        move.l  a5,a1
        sub.l   d7,a1
.same   move.w  -2(a0),d7
        cmp.w   -2(a1),d7
        bne.s   .new
        move.b  -3(a0),d7
        cmp.b   -3(a1),d7
        bne.s   .new
        subq.l  #3,a0
        subq.l  #3,a1
        addq.l  #3,d5
        addq.l  #1,d2
        subq.l  #1,d3
        bne.s   .same
.none   moveq   #0,d4
        bra.s   .done
.new    move.w  d2,-22(a6)
        move.l  d5,-16(a6)
        move.l  d3,d4
        move.w  d3,d0
        add.w   d3,d3
        add.w   d0,d3
        move.w  d3,d0
        lsr.w   #2,d0
        and.w   #3,d3
        bra.s   .in
.long   move.l  -(a0),-(a1)
.in     dbra    d0,.long
        bra.s   .in1
.byte   move.b  -(a0),-(a1)
.in1    dbra    d3,.byte
.done   move.l  (a7)+,d1
        rts
