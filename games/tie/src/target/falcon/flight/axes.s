; Angles, axes and places in the view.  Target: MC68030.
; Records: flight.md#arithmetic, #angles, #rotation, #camera, #projection.

; Three words at \1 (it goes on) with \2, \3, \4: 1.15 in the upper word of d0.  Uses d1.
ROW             macro
                move.w  (\1)+,d0
                muls.w  \2,d0
                move.w  (\1)+,d1
                muls.w  \3,d1
                add.l   d1,d0
                move.w  (\1)+,d1
                muls.w  \4,d1
                add.l   d1,d0
                HELD    d0
                endm

; DOS: 0x5C258, 0x5C2C0; record: flight.md#angles
; d0.l, d1.l = a right-angled corner's two sides, without a sign: its angle in d0.w,
; the length in d1.l.
corner: movem.l d3-d5,-(sp)
        moveq   #0,d5
        cmp.l   d1,d0
        beq.s   .same
        bhi.s   .long
        exg     d0,d1
        moveq   #1,d5
.long   move.l  d0,d4
        cmp.l   #$1000000,d0
        bhs.s   .ready
        lsl.l   #8,d0
        lsl.l   #8,d1
        cmp.l   #$1000000,d0
        bhs.s   .ready
        lsl.l   #8,d0
        lsl.l   #8,d1
.ready  clr.w   d0
        swap    d0
        divu.l  d0,d1
        moveq   #0,d2
        move.b  d1,d2
        lsl.w   #8,d2                   ; between two entries
        lsr.w   #8,d1
        bra.s   .look
.same   move.l  d0,d4
        moveq   #0,d2
        move.w  #$100,d1
.look   lea     corner_angles,a0
        lea     (a0,d1.w*2),a0
        move.w  2(a0),d3
        sub.w   (a0),d3
        mulu.w  d2,d3
        swap    d3
        add.w   (a0),d3
        tst.w   d5
        beq.s   .wide
        neg.w   d3
        add.w   #$4000,d3
.wide   lea     corner_lengths,a0
        move.w  (a0,d1.w*2),d1
        move.w  d4,d0
        mulu.w  d1,d0
        add.l   #$8000,d0
        clr.w   d0
        swap    d0
        move.l  d4,d2
        clr.w   d2
        swap    d2
        mulu.w  d2,d1
        add.l   d0,d1
        add.l   d4,d1
        move.w  d3,d0
        movem.l (sp)+,d3-d5
        rts

; DOS: 0x5C3B4; record: flight.md#angles
; d0.w = y, d1.w = x: their angle in d0.w
atan:   movem.w d0-d1,-(sp)
        ext.l   d0
        bpl.s   .up
        neg.l   d0
.up     ext.l   d1
        bpl.s   .right
        neg.l   d1
.right  exg     d0,d1
        bsr     corner
        tst.w   (sp)+
        bpl.s   .above
        neg.w   d0
.above  tst.w   (sp)+
        bpl.s   .done
        neg.w   d0
        add.w   #$8000,d0
.done   rts

; DOS: 0x5C0BC; record: flight.md#angles
; d0.l, d1.l, d2.l = a place: which way it lies in d0.w ([a]) and d1.w ([b]), how far off in d2.l
angles: movem.l d3-d6,-(sp)
        move.l  d0,d3
        move.l  d1,d4
        move.l  d2,d5
        tst.l   d0
        bpl.s   .x
        neg.l   d0
.x      tst.l   d1
        bpl.s   .y
        neg.l   d1
.y      bsr     corner
        tst.l   d4
        bpl.s   .north
        neg.w   d0
.north  tst.l   d3
        bpl.s   .east
        neg.w   d0
        add.w   #$8000,d0
.east   move.w  #$4000,d6
        sub.w   d0,d6                   ; b
        move.l  d1,d0
        move.l  d5,d1
        bpl.s   .z
        neg.l   d1
.z      bsr     corner
        move.l  d1,d2
        tst.l   d5
        bpl.s   .over
        neg.w   d0
.over   neg.w   d0
        add.w   #$4000,d0
        move.w  d6,d1
        movem.l (sp)+,d3-d6
        rts

; DOS: 0x287F4 and in 0x2759C; record: flight.md#rotation
; d0.w, d1.w, d2.w = an axis, d3.w = an angle: the matrix that turns about it goes to `turner`.
; It uses d3.
        macro   PAIR                    ; two words: what their product gives, in d0
        move.w  \1,d0
        muls.w  \2,d0
        move.l  d0,d1
        add.l   d1,d1
        swap    d1
        muls.w  d7,d1
        and.l   d3,d0
        add.l   d1,d0
        endm
        macro   HOLD                    ; d2.l: 1.15 to the matrix
        HELD    d2
        swap    d2
        move.w  d2,\1(a1)
        endm

turning:
        movem.l d4-d7/a2-a5,-(sp)
        move.w  d0,d4
        move.w  d1,d5
        move.w  d2,d6
        move.w  d3,d0
        bsr     sine
        move.w  d0,d7
        move.w  d3,d0
        bsr     cosine
        moveq   #15,d2
        moveq   #-$80,d3                ; 32 bits less the lower 15
        lsl.l   #8,d3
        move.w  d4,d1                   ; the sine by each of the axis's parts, * 2^15
        muls.w  d7,d1
        and.l   d3,d1
        move.l  d1,a2
        move.w  d5,d1
        muls.w  d7,d1
        and.l   d3,d1
        move.l  d1,a3
        move.w  d6,d1
        muls.w  d7,d1
        and.l   d3,d1
        move.l  d1,a4
        ext.l   d0
        move.l  d0,d1
        lsl.l   d2,d1
        move.l  d1,a5                   ; the cosine the same
        moveq   #0,d3
        move.w  #$7fff,d7
        sub.w   d0,d7
        tst.w   d0
        bpl.s   .front
        moveq   #-1,d3
        move.w  d0,d7
        neg.w   d7
.front  lea     turner,a1
        PAIR    d4,d4
        move.l  d0,d2
        add.l   a5,d2
        HOLD    0
        PAIR    d4,d5
        move.l  d0,d2
        add.l   a4,d2
        HOLD    2
        sub.l   a4,d0
        move.l  d0,d2
        HOLD    6
        PAIR    d4,d6
        move.l  d0,d2
        sub.l   a3,d2
        HOLD    4
        add.l   a3,d0
        move.l  d0,d2
        HOLD    12
        PAIR    d5,d5
        move.l  d0,d2
        add.l   a5,d2
        HOLD    8
        PAIR    d5,d6
        move.l  d0,d2
        add.l   a2,d2
        HOLD    10
        sub.l   a2,d0
        move.l  d0,d2
        HOLD    14
        PAIR    d6,d6
        move.l  d0,d2
        add.l   a5,d2
        HOLD    16
        movem.l (sp)+,d4-d7/a2-a5
        rts

; DOS: 0x287F4; record: flight.md#rotation
; `axes` are turned about d0.w, d1.w, d2.w by the angle d3.w
turn:   tst.w   d3
        beq.s   .not
        movem.l d4-d7/a2,-(sp)
        bsr     turning
        lea     axes,a2
        moveq   #3-1,d7
.axis   movem.w (a2),d4-d6
        lea     turner,a0
        moveq   #3-1,d3
.part   move.w  (a0)+,d0
        muls.w  d4,d0
        move.w  4(a0),d1
        muls.w  d5,d1
        add.l   d1,d0
        move.w  10(a0),d1
        muls.w  d6,d1
        add.l   d1,d0
        HELD    d0
        swap    d0
        move.w  d0,(a2)+
        dbra    d3,.part
        dbra    d7,.axis
        movem.l (sp)+,d4-d7/a2
.not    rts

; DOS: 0x263AC, 0x264DC; record: flight.md#rotation
; a3 = an object, d4.w = [E2DA0]: its axes from its angles, and its matrix of them
axes_make:
        lea     axes,a2
        move.w  O_A(a3),d0
        move.w  O_B(a3),d1
        bsr     heading
        clr.b   O_AHEAD_OLD(a3)
        lea     O_AHEAD(a3),a0
        lea     axes+6,a1
        moveq   #3-1,d1
.ahead  move.w  (a1)+,d0
        neg.w   d0
        move.w  d0,(a0)+
        dbra    d1,.ahead
        movem.w axes+12,d0-d2
        move.w  d4,d3
        bsr     turn
        movem.w axes+6,d0-d2
        move.w  O_ROLL(a3),d3
        bsr     turn
        clr.b   O_TURNS(a3)
        lea     axes,a0
        lea     O_R0(a3),a1
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        lea     O_R1(a3),a1
        moveq   #3-1,d1
.back   move.w  (a0)+,d0
        neg.w   d0
        move.w  d0,(a1)+
        dbra    d1,.back
        addq.l  #O_R2-O_R0,a1
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        rts

; DOS: 0x26258; record: flight.md#rotation
; a3 = an object: its axes, or those it keeps while it does not turn; then as they are
; seen, and the light.  Uses d3-d6, a2.
orient: tst.b   O_TURNS(a3)
        beq.s   .kept
        moveq   #0,d4
        bsr     axes_make
        bra.s   seen
.kept   lea     axes,a1
        lea     O_R0(a3),a0
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        lea     O_R1(a3),a0
        moveq   #3-1,d1
.front  move.w  (a0)+,d0
        neg.w   d0
        move.w  d0,(a1)+
        dbra    d1,.front
        addq.l  #O_R2-O_R0,a0
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
; DOS: 0x265F8; record: flight.md#rotation
seen:   lea     view_axes,a2
        lea     in_view,a1
        moveq   #4-1,d2
        tst.w   in_world
        bne.s   .axis
        moveq   #3-1,d2
        move.l  light,in_view+18
        move.w  light+4,in_view+22
.axis   movem.w (a2)+,d4-d6             ; `light` is behind the three
        lea     axes,a0
        rept    3
        ROW     a0,d4,d5,d6
        swap    d0
        move.w  d0,(a1)+
        endr
        dbra    d2,.axis
        move.b  #2,object_new
        rts

; DOS: 0x26140; record: flight.md#camera
; a3 = the object that it is on, or one with its angles; d4.w, d5.w, d6.w = [E2DA0], tilt, pan
look:   bsr     axes_make
        lea     axes+6,a0               ; front and up are turned round
        moveq   #6-1,d1
.round  neg.w   (a0)+
        dbra    d1,.round
        movem.w axes+12,d0-d2
        movem.w d0-d2,-(sp)
        movem.w axes,d0-d2
        move.w  d5,d3
        bsr     turn
        movem.w (sp)+,d0-d2
        move.w  d6,d3
        bsr     turn
        lea     axes,a0
        lea     view_axes,a1
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        move.l  6(a0),(a1)+             ; up, then front
        move.w  10(a0),(a1)+
        move.l  (a0)+,(a1)+
        move.w  (a0)+,(a1)+
        rts

; DOS: 0x59D20, 0x59D68, 0x59DB0; record: flight.md#camera
; d0.l, d1.l, d2.l = a place in the world: `away` is where it lies from the camera, `place` where in the view,
; d2.l = how deep.  Uses d3-d6.
to_view:
        sub.l   camera,d0
        sub.l   camera+4,d1
        sub.l   camera+8,d2
        movem.l d0-d2,away
        lea     view_axes,a0
        lea     place,a1
        moveq   #3-1,d6
.axis   FAR15   d0,(a0)+,d3,d5
        FAR15   d1,(a0)+,d4,d5
        add.l   d4,d3
        FAR15   d2,(a0)+,d4,d5
        add.l   d4,d3
        move.l  d3,(a1)+
        dbra    d6,.axis
        move.l  d3,d2
        rts

; DOS: 0x5ACC4; record: flight.md#projection
; d0.l = across, d1.l = how deep: where that is on the picture, from its middle, in d0
divide: move.l  d3,-(sp)
        move.l  d0,d3
        bpl.s   .right
        neg.l   d0
.right  move.l  d0,d2
        clr.w   d2
        swap    d2
        lsr.w   #8,d2                   ; * 256 with 64 bits, and a half
        lsl.l   #8,d0
        add.w   #128,d0
        cmp.l   d1,d2
        bhs.s   .far
        divu.l  d1,d2:d0
.sign   tst.l   d3
        bpl.s   .done
        neg.l   d0
.done   move.l  (sp)+,d3
        rts
.far    move.l  #$7fffff00,d0
        bra.s   .sign

; DOS: 0x5AD60; record: flight.md#projection
; the same from above down, in the window
project_y:
        bsr.s   divide
        move.l  d0,d2
        bpl.s   .down
        neg.l   d0
.down   move.l  d0,d1                   ; 0x31F68 with [EB72C]
        mulu.w  #ASPECT,d0
        add.l   #$8000,d0
        clr.w   d0
        swap    d0
        clr.w   d1
        swap    d1
        mulu.w  #ASPECT,d1
        add.l   d1,d0
        tst.l   d2
        bpl.s   .placed
        neg.l   d0
.placed add.l   #VIEW_CY,d0
        add.l   rise,d0
        rts
