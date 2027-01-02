; What is drawn into the panes of bitmaps, apart from the shapes (shapes.s): the library's copy from one to another,
; written by hand in place of its translation (build.py, HAND), and which parts of the map's bitmap were drawn on.
; Target: MC68030.
;
; Registers as in the translated code (emit.py): the PC's byte L is at B-L-1, so that a picture's last pixel lies lowest.
; a5 = B, a3 = B-A3L; d6 d7 a0-a2 are free.

; A pane is {bitmap, x0, y0, x1, y1} and a bitmap {pixels, width - 1, height - 1}: number k is at -4*k-4.

; ---- marks ---------------------------------------------------------------------------------
; The game draws the whole map for each click: its ground (ground.s), the units on it, and then copies it to the
; screen.  Mostly next to nothing of that has changed.  So each rectangle that is drawn in the map's bitmap is marked,
; in squares of 32 by 8 pixels: two longs for 8 lines, a bit for 32 columns in each, 31 the first.
;       the first long: the bitmap is not the kept ground there
;       the second: it may be another picture than the screen has there
; ground.s copies the ground only where the first is set, and the screen's driver the map where the second is.
; Who writes to the map's bitmap: the shapes, the fill 0x5A948, the copy 0x5AA27, the letters 0x5C5EB, the scaled
; shapes 0x595A9, and ground.s itself.  Another one would be found by lock.py, as the next ground would leave its pixels.
; The screen's columns of 32 pixels are the marks': mark_off is where the map's first pixel is in them.
; An interrupt, the pointer's, may draw and mark, too: a mark is set and taken away by one instruction, and taken away
; before what it stands for is read.
MARK_ROWS equ   480/8

; The map's bitmap: d0 = the PC's address of its pixels, d1, d2 = width - 1, height - 1, 639 and 479 at most.  If it is
; another one than before it is marked as a whole.  Changes d0-d7 a0
mark_begin:
        cmp.l   mark_map,d0
        bne.s   .new
        cmp.l   mark_wide,d1
        bne.s   .new
        cmp.l   mark_high,d2
        bne.s   .new
        rts
.new    clr.l   mark_map
        movem.l d1-d2,mark_wide
        moveq   #8,d4
        add.l   d2,d4
        and.w   #$fff8,d4
        add.l   #marks,d4
        move.l  d4,mark_end
        move.l  d0,mark_map
; The whole map.  Changes d0-d7 a0
mark_all:
        lea     marks,a0
        moveq   #2*MARK_ROWS-1,d0
.clear  clr.l   (a0)+
        dbra    d0,.clear
        movem.l mark_wide,d4-d5
        moveq   #0,d6
        moveq   #0,d7

; A rectangle of it: d6 d7 d4 d5 = x0 y0 x1 y1, inside.  Changes d0-d3 a0
mark_box:
        bsr.s   mark_bits
.row    or.l    d3,(a0)+
        or.l    d3,(a0)+
        dbra    d1,.row
        rts
; -> a0 = its first marks, d1 = rows - 1, d3 = the bits
mark_bits:
        move.l  mark_off,d0
        move.l  d0,d1
        add.l   d6,d0
        add.l   d4,d1
        lsr.l   #5,d0
        lsr.l   #5,d1
        moveq   #-1,d2
        lsr.l   d0,d2
        move.l  #$80000000,d3
        asr.l   d1,d3
        and.l   d2,d3                   ; its columns
        moveq   #-8,d0
        and.l   d7,d0
        lea     marks,a0
        add.l   d0,a0
        move.l  d5,d1
        sub.l   d0,d1
        lsr.l   #3,d1                   ; its rows - 1
        rts

; The same, but where it reaches out of the map it is cut, and there may be nothing of it.  Changes d0-d7 a0
mark_cut:
        bsr.s   mark_clip
        bpl.s   mark_box
        rts
; The same for what is drawn on the screen over the map: only the screen's marks
mark_over:
        bsr.s   mark_clip
        bmi.s   .out
        bsr.s   mark_bits
.row    addq.l  #4,a0
        or.l    d3,(a0)+
        dbra    d1,.row
.out    rts
mark_clip:                              ; mi: nothing
        tst.l   d6
        bpl.s   .left
        moveq   #0,d6
.left   tst.l   d7
        bpl.s   .top
        moveq   #0,d7
.top    cmp.l   mark_wide,d4
        ble.s   .right
        move.l  mark_wide,d4
.right  cmp.l   mark_high,d5
        ble.s   .low
        move.l  mark_high,d5
.low    cmp.l   d6,d4
        blt.s   .none
        cmp.l   d7,d5
        blt.s   .none
        moveq   #0,d0
        rts
.none   moveq   #-1,d0
        rts

; A shape that is cut by its pane, from clip_58ab4 and clip_58f9e, if its bitmap is the map's: the edges are in the
; function's variables.  Changes nothing but the flags
mark_shape:
        movem.l d0-d7/a0,-(a7)
        move.l  SH_X0(a4),d6
        move.l  SH_Y0(a4),d7
        move.l  SH_X1(a4),d4
        move.l  SH_Y1(a4),d5
        cmp.l   SH_LEFT(a4),d6
        bge.s   .left
        move.l  SH_LEFT(a4),d6
.left   cmp.l   SH_TOP(a4),d7
        bge.s   .top
        move.l  SH_TOP(a4),d7
.top    cmp.l   SH_RIGHT(a4),d4
        ble.s   .right
        move.l  SH_RIGHT(a4),d4
.right  cmp.l   SH_BOTTOM(a4),d5
        ble.s   .low
        move.l  SH_BOTTOM(a4),d5
.low    bsr     mark_cut
        movem.l (a7)+,d0-d7/a0
        rts

; 0x5A948 begins, the fill: its pane is the first argument.  Changes d6 d7 a0
mark_fill:
        move.l  a5,a0
        sub.l   -4(a6),a0
        move.l  a5,d6
        sub.l   -4(a0),d6
        exg     d6,a0                   ; the bitmap, and the pane
        move.l  -4(a0),d7
        cmp.l   mark_map,d7
        bne.s   .out
        movem.l d0-d5,-(a7)
        move.l  d6,a0
        movem.l -20(a0),d2-d5           ; y1, x1, y0, x0
        move.l  d5,d6
        move.l  d4,d7
        move.l  d3,d4
        move.l  d2,d5
        bsr     mark_cut
        movem.l (a7)+,d0-d5
.out    rts

; 0x595A9 begins, a shape in another size: the same, unless it is the shape's own.  Then it goes on with the others
mark_scaled:
        tst.l   -$1c(a6)
        bne     mark_fill
        cmp.l   #$10000,-$20(a6)
        bne     mark_fill
        cmp.l   #$10000,-$24(a6)
        bne     mark_fill
        rts

; 0x5C5EB begins, a letter: pane, x, y, file of letters, the letter's number.  Changes d6 d7 a0
mark_letter:
        move.l  a5,a0
        sub.l   -4(a6),a0
        move.l  a5,d6
        sub.l   -4(a0),d6
        exg     d6,a0
        move.l  -4(a0),d7
        cmp.l   mark_map,d7
        bne.s   .out
        movem.l d0-d5,-(a7)
        move.l  d6,a0
        move.l  -8(a0),d6
        add.l   -8(a6),d6
        move.l  -12(a0),d7
        add.l   -12(a6),d7
        move.l  a5,a0
        sub.l   -16(a6),a0              ; the file: its height at 8, and from $10 on where the letters are
        moveq   #-1,d5
        add.l   -12(a0),d5
        add.l   d7,d5
        move.l  -20(a6),d4
        neg.l   d4
        move.l  -$14(a0,d4.l*4),d4      ; its first long is its width
        neg.l   d4
        moveq   #-1,d0
        add.l   -4(a0,d4.l),d0
        move.l  d6,d4
        add.l   d0,d4
        bsr     mark_cut
        movem.l (a7)+,d0-d5
.out    rts

; The next rectangle that is marked, as high as its columns go on, and its marks away.  a0 = a row's first long (\1 = 0:
; what the screen does not have yet, then) or its second (\1 = 1) -> d0 d1 d2 d3 = x0 y0 x1 y1, a0 for the next time; ne,
; or eq: there is none.  Changes d4-d7 a1
MARK_TAKE macro
.row\@  cmp.l   mark_end,a0
        bcc.s   .none\@
        move.l  (a0),d4
        bne.s   .some\@
        addq.l  #8,a0
        bra.s   .row\@
.none\@ moveq   #0,d0
        rts
.some\@ bfffo   d4{0:32},d0             ; the first column
        lsl.l   d0,d4
        not.l   d4
        bfffo   d4{0:32},d2             ; as many
        add.l   d0,d2                   ; the one behind them
        moveq   #-1,d5
        lsr.l   d0,d5
        moveq   #-1,d6
        lsr.l   d2,d6
        eor.l   d6,d5                   ; their bits
        move.l  d5,d6
        not.l   d6
        move.l  a0,a1
.more\@ and.l   d6,(a1)+
        ifeq    \1
        or.l    d5,(a1)+
        else
        addq.l  #4,a1
        endc
        cmp.l   mark_end,a1
        bcc.s   .last\@
        move.l  (a1),d7
        and.l   d5,d7
        cmp.l   d5,d7
        beq.s   .more\@
.last\@ move.l  #marks+4*\1,d4
        move.l  a0,d1
        sub.l   d4,d1                   ; eight bytes for eight lines
        move.l  a1,d3
        sub.l   d4,d3
        subq.l  #1,d3
        cmp.l   mark_high,d3
        ble.s   .low\@
        move.l  mark_high,d3
.low\@  lsl.l   #5,d0
        sub.l   mark_off,d0
        bpl.s   .left\@
        moveq   #0,d0
.left\@ lsl.l   #5,d2
        sub.l   mark_off,d2
        subq.l  #1,d2
        cmp.l   mark_wide,d2
        ble.s   .right\@
        move.l  mark_wide,d2
.right\@ moveq  #1,d4
        rts
        endm
mark_ground:
        MARK_TAKE 0
mark_screen:
        MARK_TAKE 1

; ---- 0x5AA27 -------------------------------------------------------------------------------
; A pane's picture into another pane, so that the pixel sx, sy of the one comes to dx, dy of the other; or a colour
; where it would be.  Arguments: the pane it is from, sx, sy, the pane it goes to, dx, dy, and a colour or -1.
; -> eax = 0, -1: a bitmap is empty, -2: a pane is, -3: there is nothing of the picture to be seen; ecx and edx as the
; original leaves them.
; Where the two do not touch in memory all goes upwards.  Else it is the original's order: the lines from the top if sy >
; dy, and in a line from the left if sx > dx, first what is more than whole longs, as bytes.
f5aa27: movem.l d1/d4-d5/a3-a4,-(a7)
        move.l  a5,a0
        sub.l   -4(a6),a0
        bsr     pane_box
        bne     .out
        movem.l d0-d1/d4-d7,-(a7)
        move.l  a5,a0
        sub.l   -16(a6),a0
        bsr     pane_box
        bne     .out1
        move.l  -8(a6),a3
        sub.l   -20(a6),a3              ; sx - dx
        move.l  -12(a6),a4
        sub.l   -24(a6),a4              ; sy - dy
        add.l   a4,d0                   ; as places in the first pane: where both are
        add.l   a3,d1
        add.l   a4,d4
        add.l   a3,d5
        move.l  d0,d3
        cmp.l   (a7),d0
        ble.s   .low
        move.l  (a7),d0
.low    cmp.l   4(a7),d1
        ble.s   .right
        move.l  4(a7),d1
.right  cmp.l   8(a7),d4
        bge.s   .top
        move.l  8(a7),d4
.top    cmp.l   12(a7),d5
        bge.s   .left
        move.l  12(a7),d5
.left   cmp.l   d5,d1
        blt     .nothing
        cmp.l   d4,d0
        blt     .nothing
        sub.l   d4,d0                   ; lines - 1
        sub.l   d5,d1
        addq.l  #1,d1                   ; pixels a line
        movem.l d0-d1,-(a7)

        move.l  d4,d2                   ; the first pixels: here
        muls.l  8+16(a7),d2
        add.l   d5,d2
        add.l   8+20(a7),d2
        sub.l   a4,d4                   ; and there
        sub.l   a3,d5
        move.l  d4,d3
        muls.l  d6,d3
        add.l   d5,d3
        add.l   d7,d3
        move.l  -4(a1),d7
        cmp.l   mark_map,d7
        bne.s   .unmarked
        movem.l d0-d6,-(a7)
        move.l  d5,d6
        add.l   -8(a0),d6
        move.l  d4,d7
        add.l   -12(a0),d7
        move.l  d6,d4
        add.l   d1,d4
        subq.l  #1,d4
        move.l  d7,d5
        add.l   d0,d5
        bsr     mark_cut
        movem.l (a7)+,d0-d6
.unmarked
        move.l  d6,a2                   ; a line there
        cmp.l   #255,-28(a6)
        bls     .fill
        move.l  8+16(a7),d4             ; and here
        move.l  d0,d5                   ; do they touch?
        muls.l  d4,d5
        add.l   d1,d5
        add.l   d2,d5                   ; behind it here
        cmp.l   d5,d3
        bcc.s   .apart
        move.l  d0,d5
        muls.l  d6,d5
        add.l   d1,d5
        add.l   d3,d5                   ; and there
        cmp.l   d5,d2
        bcs     .touch
.apart  muls.l  d0,d4                   ; the last line, its last pixel: it lies lowest
        add.l   d4,d2
        add.l   d1,d2
        move.l  a5,a0
        sub.l   d2,a0
        muls.l  d0,d6
        add.l   d6,d3
        add.l   d1,d3
        move.l  a5,a1
        sub.l   d3,a1
        move.l  8+16(a7),a3             ; from the end of a line to the next one
        sub.l   d1,a3
        sub.l   d1,a2
        bsr     pane_lines
.done   addq.l  #8,a7
        moveq   #0,d0
        moveq   #0,d2
        moveq   #0,d3
.out1   lea     6*4(a7),a7
.out    movem.l (a7)+,d1/d4-d5/a3-a4
        rts
.nothing moveq  #-3,d0
        bra.s   .out1

.fill   muls.l  d0,d6
        add.l   d6,d3
        add.l   d1,d3
        move.l  a5,a1
        sub.l   d3,a1
        sub.l   d1,a2
        move.b  -25(a6),d3
        move.b  d3,d2
        lsl.w   #8,d3
        move.b  d2,d3
        move.w  d3,d2
        swap    d3
        move.w  d2,d3
.fline  move.w  d1,d4
        move.w  a1,d2
        btst    #0,d2
        beq.s   .feven
        move.b  d3,(a1)+
        subq.w  #1,d4
.feven  move.w  d4,d2
        lsr.w   #2,d2
        bra.s   .fl
.flong  move.l  d3,(a1)+
.fl     dbra    d2,.flong
        btst    #1,d4
        beq.s   .fnoword
        move.w  d3,(a1)+
.fnoword btst   #0,d4
        beq.s   .fnobyte
        move.b  d3,(a1)+
.fnobyte add.l  a2,a1
        dbra    d0,.fline
        bra     .done

.touch  move.l  d4,d5                   ; d4 and d6 = from a line to the next, in memory
        neg.l   d4
        neg.l   d6
        cmp.w   #0,a4
        bgt.s   .down                   ; the lines from the top
        muls.l  d0,d5                   ; or from below
        add.l   d5,d2
        move.l  a2,d5
        muls.l  d0,d5
        add.l   d5,d3
        neg.l   d4
        neg.l   d6
.down   cmp.w   #0,a3
        bgt.s   .left1
        add.l   d1,d2                   ; a line from its end
        add.l   d1,d3
.left1  move.l  a5,a0
        sub.l   d2,a0
        move.l  a5,a1
        sub.l   d3,a1
        move.w  d1,d2
        lsr.w   #2,d2                   ; longs
        and.w   #3,d1                   ; bytes
        cmp.w   #0,a3
        bgt.s   .from
.tline  move.l  a0,a2
        move.l  a1,a3
        move.w  d1,d5
        bra.s   .tb
.tbyte  move.b  (a2)+,(a3)+
.tb     dbra    d5,.tbyte
        move.w  d2,d5
        bra.s   .tl
.tlong  move.l  (a2)+,(a3)+
.tl     dbra    d5,.tlong
        add.l   d4,a0
        add.l   d6,a1
        dbra    d0,.tline
        bra     .done
.from   move.l  a0,a2
        move.l  a1,a3
        move.w  d1,d5
        bra.s   .ub
.ubyte  move.b  -(a2),-(a3)
.ub     dbra    d5,.ubyte
        move.w  d2,d5
        bra.s   .ul
.ulong  move.l  -(a2),-(a3)
.ul     dbra    d5,.ulong
        add.l   d4,a0
        add.l   d6,a1
        dbra    d0,.from
        bra     .done

; d0.w + 1 lines of d1.w pixels from a0 to a1 upwards in memory, a3 and a2 = from the end of one to the next.  Changes
; d0 d2-d4 a0 a1
pane_lines:
        cmp.w   #8,d1
        bcc.s   .line
.byte   move.w  d1,d2
.b      move.b  (a0)+,(a1)+
        subq.w  #1,d2
        bne.s   .b
        add.l   a3,a0
        add.l   a2,a1
        dbra    d0,.byte
        rts

        cnop    0,4
.line   move.w  d1,d4
        move.w  a1,d2
        btst    #0,d2
        beq.s   .even
        move.b  (a0)+,(a1)+
        subq.w  #1,d4
.even   move.w  d4,d2
        lsr.w   #2,d2
        move.w  d2,d3
        lsr.w   #4,d3
        and.w   #15,d2
        neg.w   d2
        jmp     (.end,pc,d2.w*2)
.longs  rept    16
        move.l  (a0)+,(a1)+
        endr
.end    dbra    d3,.longs
        btst    #1,d4
        beq.s   .noword
        move.w  (a0)+,(a1)+
.noword btst    #0,d4
        beq.s   .nobyte
        move.b  (a0)+,(a1)+
.nobyte add.l   a3,a0
        add.l   a2,a1
        dbra    d0,.line
        rts

; a0 = a pane -> its part inside the bitmap, from its corner: d0 d1 d4 d5 = y1 x1 y0 x0; d6 = a line, d7 = the corner on
; the PC, a1 = the bitmap; eq, or d0 = -1, -2 as above and ne.  d2, d3 as ecx and edx
pane_box:
        move.l  a5,a1
        sub.l   -4(a0),a1
        move.l  -8(a1),d6
        addq.l  #1,d6
        ble.s   .none
        move.l  -12(a1),d2
        addq.l  #1,d2
        ble.s   .none
        movem.l -20(a0),d0-d1/d4-d5     ; y1, x1, y0, x0
        move.l  d4,d7
        muls.l  d6,d7
        add.l   d5,d7
        add.l   -4(a1),d7
        move.l  -8(a1),d3
        cmp.l   d3,d1
        ble.s   .right
        move.l  d3,d1
.right  move.l  -12(a1),d3
        cmp.l   d3,d0
        ble.s   .low
        move.l  d3,d0
.low    tst.l   d5
        bpl.s   .left
        moveq   #0,d5
.left   tst.l   d4
        bpl.s   .top
        moveq   #0,d4
.top    cmp.l   d5,d1
        blt.s   .empty
        cmp.l   d4,d0
        blt.s   .empty
        sub.l   -12(a0),d0
        sub.l   -8(a0),d1
        sub.l   -12(a0),d4
        sub.l   -8(a0),d5
        cmp.w   d0,d0
        rts
.none   moveq   #-1,d0
        rts
.empty  moveq   #-2,d0
        rts

; The variables; for the tests build.py puts them where the translation may write
PANE_VARS macro
        cnop    0,4
mark_map: dc.l  0                       ; the map's bitmap: the PC's address of its pixels, 0: not known
mark_wide: ds.l 1                       ; its width - 1
mark_high: ds.l 1                       ; its height - 1
mark_end: ds.l  1                       ; behind the last row
mark_off: dc.l  0
marks:  ds.l    2*MARK_ROWS
        endm
        ifnd    POOL
        PANE_VARS
        endc
