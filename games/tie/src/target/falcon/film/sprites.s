; The flight's flat pictures: explosions, bolts, planets, galaxies: turned and scaled into
; the back buffer, a byte a pixel, from the farthest to the nearest; and the frame round
; a target that is too far away to be seen.
; Target: MC68030.  Record: analysis/functions/flight.md#turned, reference:
; browser/tie-flight.js.  a5, a6 and the FL_ names as in flight.s.
;
; Where a picture has pixels goes to the DSP, which knows what is in front of it.  The
; pixels themselves are put onto the page by fview.s: `fl_cover` has a bit for each one.

ACROSS_MOST     equ     4096            ; of a line of a picture

; DOS: 0x48D88, 0x491C4, 0x48EF0; record: flight.md#turned
; `wayOf`: d0.w = an angle: FL_WAY.  The reference has a table of all points of the line;
; its other axis is ($8000 + the point's number * the slope) / 65536.
fl_way_of:
        lea     FL_WAY(a6),a1
        tst.w   WY_KNOWN(a1)
        beq.s   .make
        cmp.w   WY_ANGLE(a1),d0
        bne.s   .make
        rts
.make   movem.l d3-d7/a2,-(sp)
        move.l  a1,a2
        st      WY_KNOWN(a2)
        move.w  d0,WY_ANGLE(a2)
        move.w  d0,d3
        moveq   #0,d1
        moveq   #0,d2
        tst.w   d3
        bpl.s   .up
        moveq   #1,d1
.up     move.w  d1,WY_UP(a2)
        move.w  d1,WY_SINMINUS(a2)
        move.w  d3,d0
        add.w   #$4000,d0
        bpl.s   .cos
        moveq   #1,d2
.cos    move.w  d2,WY_COSMINUS(a2)
        move.w  d3,d4                   ; a
        and.w   #$7fff,d4
        moveq   #0,d0
        cmp.w   #$4000,d4
        blo.s   .left
        moveq   #1,d0
.left   eor.w   d1,d0
        move.w  d0,WY_LEFT(a2)
        move.w  #$2200,d7               ; from here on it is steep
        tst.w   FL_ASPECT(a6)
        bne.s   .limit
        move.w  #$2000,d7
.limit  move.w  d4,d0
        bsr     .corner
        move.w  d0,d5                   ; b
        bsr     fl_arch
        move.w  d0,WY_SIN(a2)
        move.w  d5,d0
        add.w   #$4000,d0
        bsr     fl_arch
        move.w  d0,WY_COS(a2)
        moveq   #0,d6
        move.w  FL_WIDTH(a6),WY_N(a2)
        cmp.w   d7,d5
        blo.s   .flat
        moveq   #1,d6
        neg.w   d5
        add.w   #$4000,d5
        move.w  FL_HEIGHT(a6),WY_N(a2)
.flat   move.w  d6,WY_STEEP(a2)
        move.w  d5,d0
        move.w  d6,d1
        bsr     .table
        move.w  d0,WY_SLOPE(a2)
        move.w  d5,d0
        add.w   #$4000,d0
        bsr     fl_arch
        move.w  d0,WY_SCALE(a2)
        move.w  WY_N(a2),d0
        subq.w  #1,d0
        mulu.w  WY_SLOPE(a2),d0
        add.l   #$8000,d0
        swap    d0
        move.w  d0,WY_LAST(a2)
        move.w  WY_UP(a2),d0            ; which way a line begins from the last one: an even
        add.w   WY_LEFT(a2),d0          ; number of the three is back
        add.w   d6,d0
        and.w   #1,d0
        move.w  d0,WY_ONWARD(a2)
        move.w  d4,d0                   ; and from one line to the next
        add.w   #$4000,d0
        and.w   #$7fff,d0
        bsr     .corner
        moveq   #0,d1
        cmp.w   d7,d0
        blo.s   .flat_down
        moveq   #1,d1
        neg.w   d0
        add.w   #$4000,d0
.flat_down
        move.w  d1,WY_DOWN(a2)
        bsr     .table
        move.w  d0,WY_PART(a2)          ; t2
        clr.w   WY_MORE(a2)
        tst.w   FL_ASPECT(a6)
        beq.s   .both
        move.w  WY_DOWN(a2),d1
        cmp.w   d1,d6
        beq.s   .same
.both   mulu.w  WY_SLOPE(a2),d0
        add.l   #$800000,d0
        bra.s   .stretch
.same   move.w  d3,d1                   ; $2000 to $5fff and $a000 to $dfff
        sub.w   #$2000,d1
        and.w   #$7fff,d1
        cmp.w   #$4000,d1
        bhs.s   .even
        moveq   #0,d1
        move.w  d0,d1
        beq.s   .all
        move.l  #$1000000,d0
        divu.l  d1,d0
        move.w  d0,d1
.all    move.w  d1,d0
        lsl.w   #8,d0
        move.w  d0,WY_PART(a2)
        lsr.w   #8,d1
        move.w  d1,WY_MORE(a2)
        moveq   #0,d0
        move.w  WY_SLOPE(a2),d0
        swap    d0
        bra.s   .stretch
.even   move.w  #$100,WY_PART(a2)
        move.w  #$100,WY_MORE(a2)
        move.w  WY_SLOPE(a2),d0
        mulu.w  #27,d0
        lsl.l   #8,d0
        lsl.l   #3,d0
.stretch
        clr.w   d0                      ; / 2^24
        swap    d0
        lsr.w   #8,d0
        move.w  d0,WY_STRETCH(a2)
        movem.l (sp)+,d3-d7/a2
        rts
.corner cmp.w   #$4000,d0
        blo.s   .is
        neg.w   d0
        add.w   #$8000,d0
.is     rts
.table  lsr.w   #6,d0                   ; the slope for d0 = an angle, d1 = 1: a steep one
        lea     dosr-$c7676,a0
        tst.w   FL_ASPECT(a6)
        beq.s   .read
        lea     dosr-$c7564,a0
        tst.w   d1
        beq.s   .read
        lea     dosr-$c7788,a0
.read   neg.w   d0
        move.w  -2(a0,d0.w*2),d0
        rts

; DOS: 0x4905C; record: flight.md#turned
; `spot`: d0.w = x, d1.w = y of a point of the picture, d2.w = the size: how far it is
; from the hot spot on the screen, d0.w and d1.w, as FL_WAY turns it.
fl_spot:
        movem.l d3-d7,-(sp)
        moveq   #0,d6                   ; the signs of x and y
        moveq   #0,d7
        tst.w   d0
        bpl.s   .x
        neg.w   d0
        moveq   #1,d6
.x      mulu.w  d2,d0
        add.l   #$80,d0
        asr.l   #8,d0
        move.w  d0,d3                   ; a
        tst.w   d1
        bpl.s   .y
        neg.w   d1
        moveq   #1,d7
.y      tst.w   FL_ASPECT(a6)
        beq.s   .square
        mulu.w  #$11a,d1
        add.l   #$80,d1
        asr.l   #8,d1
        bra.s   .high
.square and.l   #$ffff,d1
.high   mulu.w  d2,d1
        add.l   #$80,d1
        asr.l   #8,d1
        move.w  d1,d4                   ; b
        lea     FL_WAY(a6),a0
        move.w  d3,d0
        mulu.w  WY_COS(a0),d0
        cmp.w   WY_COSMINUS(a0),d6
        beq.s   .h1
        neg.l   d0
.h1     move.w  d4,d1
        mulu.w  WY_SIN(a0),d1
        cmp.w   WY_SINMINUS(a0),d7
        beq.s   .h2
        neg.l   d1
.h2     add.l   d1,d0
        add.l   #$8000,d0
        swap    d0
        move.w  d3,d1
        mulu.w  WY_SIN(a0),d1
        cmp.w   WY_SINMINUS(a0),d6
        beq.s   .v1
        neg.l   d1
.v1     move.w  d4,d2
        mulu.w  WY_COS(a0),d2
        cmp.w   WY_COSMINUS(a0),d7
        bne.s   .v2
        neg.l   d2
.v2     add.l   d2,d1
        add.l   #$8000,d1
        swap    d1
        tst.w   FL_ASPECT(a6)
        beq.s   .done
        tst.w   d1
        smi     d2
        bpl.s   .down
        neg.w   d1
.down   mulu.w  #$e9,d1
        add.l   #$80,d1
        asr.l   #8,d1
        tst.b   d2
        beq.s   .done
        neg.w   d1
.done   movem.l (sp)+,d3-d7
        rts

; DOS: 0x48530; record: flight.md#turned
; `image`: a0 = a picture, its hot spot at d0.w, d1.w (counted from below), d2.w = its
; size, d3.w = its angle; it is FL_SURFACEOF's, and FL_W from the camera.
fl_image:
        movem.l d3-d7/a2-a4,-(sp)
        move.l  a0,a2
        move.w  d0,d4
        move.w  d1,d5
        move.w  d2,d6
        move.w  d3,d0
        bsr     fl_way_of
        move.l  -$c-4(a2),d0               ; its colours: 0x48E68
        neg.l   d0
        lea     (a2,d0.l),a0
        move.l  -$28-4(a2),d1
        lea     dosr-$d5e78,a1
        bra.s   .colours
.colour move.b  -(a0),-(a1)
.colours
        subq.l  #1,d1
        bpl.s   .colour
        move.l  -8-4(a2),d0
        neg.l   d0
        lea     (a2,d0.l),a3            ; its hot spot
        move.w  -2(a3),d3
        move.w  -4-2(a3),d7
        neg.w   d7
        lea     FL_CORNERS(a6),a4
        bsr.s   .spot
        move.w  -$10-2(a2),d0
        add.w   d0,d3
        bsr.s   .spot
        move.w  -$14-2(a2),d0
        sub.w   d0,d7
        bsr.s   .spot
        move.w  -$10-2(a2),d0
        sub.w   d0,d3
        bsr.s   .spot
        move.l  -$20-4(a2),d3
        lea     -$10(a3),a0
        movem.w FL_CORNERS(a6),d0-d1
        move.w  d6,d2
        bsr.s   fl_copy_turned
        bsr     fl_outline
        movem.l (sp)+,d3-d7/a2-a4
        rts
.spot   move.w  d3,d0
        move.w  d7,d1
        move.w  d6,d2
        bsr     fl_spot
        add.w   d4,d0
        move.w  d0,(a4)+
        add.w   d5,d1
        move.w  d1,(a4)+
        rts

; DOS: 0x4977C, 0x48F34, 0x49D98, 0x49ECC, 0x49F44 and the eight directions from 0x49F9C
; to 0x4B8A3; record: flight.md#turned
; `copyTurned`: d0.w, d1.w = where the first corner is, d2.w = the size, d3.l = the
; format, a0 = the runs: the picture's runs along the turned lines into the back buffer.
; Point k of a line is at main0 + k on the axis along which the line goes, x or, if it
; is steep, y, and at FL_SP_OTHER + FL_SP_WAY * ($8000 + k * slope) / 65536 on the other.
fl_copy_turned:
        movem.l d3-d7/a2-a4,-(sp)
        lea     FL_WAY(a6),a2
        move.l  a0,a3
        neg.l   d3
        lea     dosr-$c788d-1,a0
        move.b  (a0,d3.l),d4
        and.w   #31,d4
        move.w  d4,FL_SP_SHIFT(a6)
        lea     dosr-$c7884-1,a0
        moveq   #0,d4
        move.b  (a0,d3.l),d4
        move.w  d4,FL_SP_BITS(a6)
        mulu.w  WY_SCALE(a2),d2         ; how far a pixel and a line of it go
        clr.w   d2
        swap    d2
        move.l  d2,d3
        tst.w   WY_STEEP(a2)
        beq.s   .pixel
        tst.w   FL_ASPECT(a6)
        beq.s   .pixel
        mulu.w  #$e9,d3
        lsr.l   #8,d3
.pixel  move.w  d3,FL_SP_PIXEL(a6)
        move.w  WY_STRETCH(a2),d3
        mulu.w  d2,d3
        lsr.l   #8,d3
        add.l   d2,d3
        tst.w   WY_DOWN(a2)
        bne.s   .line_steps
        tst.w   FL_ASPECT(a6)
        beq.s   .line_steps
        mulu.l  #$11a,d3
        lsr.l   #8,d3
.line_steps
        move.w  d3,FL_SP_LINE(a6)
        clr.b   FL_SP_ACC(a6)
        clr.w   FL_SP_PART(a6)
        move.w  #1,FL_SP_HOLD(a6)
        moveq   #1,d3                   ; the ways along x and up along y
        tst.w   WY_LEFT(a2)
        beq.s   .su
        moveq   #-1,d3
.su     moveq   #1,d4
        tst.w   WY_UP(a2)
        beq.s   .sv
        moveq   #-1,d4
.sv     move.w  FL_WIDTH(a6),d2         ; a line up in the buffer is one back
        muls.w  d4,d2
        neg.w   d2
        move.w  d3,FL_SP_MAJOR(a6)
        move.w  d2,FL_SP_MINOR(a6)
        move.w  FL_HEIGHT(a6),FL_SP_LIMIT(a6)
        move.w  d3,FL_SP_MOVE(a6)       ; along y then
        tst.w   WY_STEEP(a2)
        beq.s   .axes
        exg     d0,d1                   ; d0, d3: the axis along the line, d1, d4: the other
        exg     d3,d4
        move.w  FL_SP_MAJOR(a6),d5
        move.w  d2,FL_SP_MAJOR(a6)
        move.w  d5,FL_SP_MINOR(a6)
        move.w  FL_WIDTH(a6),FL_SP_LIMIT(a6)
        move.w  d3,d5
        neg.w   d5
        move.w  d5,FL_SP_MOVE(a6)
.axes   move.w  d4,FL_SP_WAY(a6)
        move.w  WY_N(a2),d5
        moveq   #0,d6                   ; `lap`
        move.w  WY_LAST(a2),d7          ; what a whole line goes on the other axis
        addq.w  #1,d7
        cmp.w   d3,d4
        beq.s   .laps
        neg.w   d7
.laps   tst.w   d0                      ; onto the part of the line that is in the view
        bpl.s   .right
        add.w   d5,d0
        add.w   d7,d1
        sub.w   d3,d6
        bra.s   .laps
.right  cmp.w   d5,d0
        blt.s   .there
        sub.w   d5,d0
        sub.w   d7,d1
        add.w   d3,d6
        bra.s   .right
.there  muls.w  d5,d6
        tst.w   d3
        bpl.s   .i
        neg.w   d0
        add.w   d5,d0
        subq.w  #1,d0
.i      move.w  d0,d2                   ; the point there
        mulu.w  WY_SLOPE(a2),d2
        add.l   #$8000,d2
        swap    d2
        muls.w  d4,d2
        sub.w   d2,d1
        move.w  d1,FL_SP_OTHER(a6)
        add.w   d6,d0
        move.w  d0,FL_SP_I(a6)
        moveq   #0,d0                   ; where point 0 is in the buffer
        tst.w   d3
        bpl.s   .main
        move.w  d5,d0
        subq.w  #1,d0
.main   ext.l   d1
        tst.w   WY_STEEP(a2)
        beq.s   .base
        exg     d0,d1
.base   move.w  FL_HEIGHT(a6),d2        ; d0 = x, d1 = y from below
        subq.w  #1,d2
        sub.w   d1,d2
        muls.w  FL_WIDTH(a6),d2
        add.l   d0,d2
        add.l   FL_BACK(a6),d2
        move.l  d2,FL_SP_BASE(a6)
        move.w  FL_SP_MOVE(a6),d0       ; what that is from line to line
        muls.w  FL_SP_MINOR(a6),d0
        muls.w  d4,d0
        move.l  d0,FL_SP_DOWN(a6)
        moveq   #0,d0
        move.w  FL_SP_PIXEL(a6),d0
        lsl.l   #8,d0
        move.l  d0,FL_SP_STEP(a6)
        bsr     .gone
        beq     .done

.line   cmp.b   #$ff,-1(a3)             ; a line of the picture: `fl_points` gets its points,
        beq     .done                   ; $ff where it has none
        moveq   #0,d0
        move.w  FL_SP_LINE(a6),d0
        moveq   #0,d1
        move.b  FL_SP_ACC(a6),d1
        add.l   d1,d0
        move.b  d0,FL_SP_ACC(a6)
        lsr.l   #8,d0
        move.w  d0,FL_SP_COUNT(a6)
        lea     fl_points,a1            ; behind the point where the next run begins
        st      (a1)+
        moveq   #0,d3                   ; the parts of a point
        moveq   #0,d4                   ; what is added to a colour
        move.w  FL_SP_SHIFT(a6),d5
        move.w  FL_SP_BITS(a6),d6
        move.l  FL_SP_STEP(a6),d7
        moveq   #0,d0                   ; it often begins and ends with nothing
        cmp.b   #$fc,-1(a3)
        bne.s   .first
        subq.l  #1,a3
        move.b  -(a3),d0
        addq.w  #1,d0
        mulu.w  FL_SP_PIXEL(a6),d0
        lsl.l   #8,d0
        move.w  d0,d3
        swap    d0
        add.w   d0,a1
        st      -1(a1)
.first  move.w  d0,FL_SP_FIRST(a6)
.run    moveq   #0,d0
        move.b  -(a3),d0
        cmp.b   #$fb,d0
        bhs.s   .code
        move.w  d0,d1
        lsr.w   d5,d1
        add.b   d4,d1
        and.w   d6,d0
        bne.s   .long
        move.l  d7,d0
.paint  move.b  d1,-1(a1)               ; its first point was the last one's last
.go     add.w   d0,d3
        swap    d0
        moveq   #0,d2
        addx.w  d2,d0
        subq.w  #1,d0
        bmi.s   .run
.point  move.b  d1,(a1)+
        dbra    d0,.point
        bra.s   .run
.long   addq.w  #1,d0
        mulu.w  FL_SP_PIXEL(a6),d0
        lsl.l   #8,d0
        bra.s   .paint
.code   cmp.b   #$fd,d0
        blo.s   .other
        bhi.s   .end
        move.b  -(a3),d0
        move.b  -(a3),d1
        bra.s   .long
.other  cmp.b   #$fc,d0
        bne.s   .add
        move.b  -(a3),d0                ; nothing there
        cmp.b   #$fd,-1(a3)
        bhi.s   .rest
        addq.w  #1,d0
        mulu.w  FL_SP_PIXEL(a6),d0
        lsl.l   #8,d0
        moveq   #-1,d1
        bra.s   .go
.add    move.b  -(a3),d4
        subq.l  #1,a3
        bra.s   .run
.rest   subq.l  #1,a3
.end    sub.l   #fl_points,a1
        move.w  a1,FL_SP_LENGTH(a6)
        move.w  FL_SP_COUNT(a6),d7

.again  move.w  FL_SP_I(a6),d0          ; `drawLine`: from this point, d0, to this one, d1
        move.w  d0,d1
        add.w   FL_SP_LENGTH(a6),d1
        lea     fl_points,a1
        move.w  FL_SP_FIRST(a6),d2
        add.w   d2,d0
        add.w   d2,a1
        tst.w   d0
        bpl.s   .begins
        sub.w   d0,a1
        moveq   #0,d0
.begins move.w  WY_N(a2),d2
        subq.w  #1,d2
        cmp.w   d2,d1
        ble.s   .ends
        move.w  d2,d1
.ends   cmp.w   d0,d1
        ble     .nothing
        move.w  WY_SLOPE(a2),d4
        move.w  d1,d3                   ; are both in the view, on the other axis?
        mulu.w  d4,d3
        add.l   #$8000,d3
        swap    d3
        move.w  d0,d2
        mulu.w  d4,d2
        add.l   #$8000,d2
        swap    d2
        move.w  FL_SP_OTHER(a6),d5
        tst.w   FL_SP_WAY(a6)
        bmi.s   .back_way
        add.w   d5,d3
        add.w   d2,d5
        bra.s   .both
.back_way
        neg.w   d3
        add.w   d5,d3
        sub.w   d2,d5
.both   move.w  FL_SP_LIMIT(a6),d6
        cmp.w   d6,d3
        bhs     .clip
        cmp.w   d6,d5
        bhs     .clip
.visible                                ; d2 = its step and the part of one, swapped
        sub.w   d0,d1
        subq.w  #1,d1
        move.w  FL_SP_MAJOR(a6),a4
        move.w  a4,d3
        muls.w  d0,d3
        move.l  FL_SP_BASE(a6),a0
        add.l   d3,a0
        move.w  FL_SP_MINOR(a6),d5
        move.w  d5,d3
        muls.w  d2,d3
        add.l   d3,a0
        swap    d2
.pixel_of
        move.b  (a1)+,d3
        bmi.s   .hole
        move.b  d3,(a0)
.hole   add.w   a4,a0
        add.w   d4,d2
        dbcs    d1,.pixel_of
        bcc.s   .drawn
        add.w   d5,a0
        dbra    d1,.pixel_of
.drawn  tst.w   FL_SP_COUNT(a6)
        beq     .line
        move.w  FL_SP_MOVE(a6),d0       ; the next line
        add.w   d0,FL_SP_OTHER(a6)
        move.l  FL_SP_DOWN(a6),d0
        add.l   d0,FL_SP_BASE(a6)

        tst.w   FL_SP_HOLD(a6)          ; `nextLine`: where it begins on its way
        beq.s   .moves
        clr.w   FL_SP_HOLD(a6)
        bra     .stays
.moves  moveq   #1,d2
        move.w  WY_PART(a2),d0
        add.w   d0,FL_SP_PART(a6)
        bcs.s   .carry
        tst.w   WY_MORE(a2)
        beq.s   .stays
        bra.s   .step
.carry  tst.w   WY_MORE(a2)
        beq.s   .step
        moveq   #2,d2
.step   move.w  WY_N(a2),d5
        move.w  FL_SP_I(a6),d0
        bra.s   .low
.lower  add.w   d5,d0
.low    tst.w   d0
        bmi.s   .lower
        bra.s   .high
.higher sub.w   d5,d0
.high   cmp.w   d5,d0
        bge.s   .higher
        move.w  WY_SLOPE(a2),d4
        tst.w   WY_ONWARD(a2)
        beq.s   .back
        add.w   d2,FL_SP_I(a6)
        move.w  d0,d1
        addq.w  #1,d1
        cmp.w   d5,d1
        bhs.s   .hold
        bra.s   .behind
.back   sub.w   d2,FL_SP_I(a6)
        subq.w  #1,d0
        bmi.s   .hold
.behind mulu.w  d4,d0                   ; is the point behind it on another line?
        add.w   #$8000,d0
        add.w   d4,d0
        bcc.s   .stays
.hold   move.w  #1,FL_SP_HOLD(a6)
.stays  subq.w  #1,d7
        bne     .again
        bra     .line
.done   movem.l (sp)+,d3-d7/a2-a4
        rts
.nothing
        bsr.s   .gone
        bne     .drawn
        bra.s   .done

.gone   move.w  FL_SP_OTHER(a6),d0      ; Z: this line is outside, and all that follow
        move.w  WY_LAST(a2),d1
        muls.w  FL_SP_WAY(a6),d1
        add.w   d0,d1
        cmp.w   d0,d1
        bge.s   .order
        exg     d0,d1
.order  tst.w   FL_SP_MOVE(a6)
        bmi.s   .falls
        cmp.w   FL_SP_LIMIT(a6),d0
        slt     d0
        tst.b   d0
        rts
.falls  tst.w   d1
        spl     d0
        tst.b   d0
        rts

.clip   movem.w d0-d1,-(sp)             ; between which of its steps the line is in the
        moveq   #0,d6                   ; view: from point d6 to point d3, which is left out
        move.w  WY_N(a2),d3
        subq.w  #1,d3
        and.l   #$ffff,d4
        beq     .out
        move.w  FL_SP_OTHER(a6),d0
        move.w  FL_SP_LIMIT(a6),d1
        subq.w  #1,d1
        tst.w   FL_SP_WAY(a6)
        bmi.s   .up
        sub.w   d0,d1                   ; - other, limit - 1 - other
        neg.w   d0
        bra.s   .steps
.up     move.w  d0,d2                   ; other - limit + 1, other
        sub.w   d1,d2
        move.w  d0,d1
        move.w  d2,d0
.steps  tst.w   d1
        bmi.s   .out
        cmp.w   WY_LAST(a2),d0
        bgt.s   .out
        tst.w   d0
        ble.s   .from
        ext.l   d0
        swap    d0
        sub.l   #$8001,d0
        add.l   d4,d0
        divu.w  d4,d0
        move.w  d0,d6
.from   cmp.w   WY_LAST(a2),d1
        bge.s   .part
        ext.l   d1
        addq.l  #1,d1
        swap    d1
        sub.l   #$8001,d1
        add.l   d4,d1
        divu.w  d4,d1
        subq.w  #1,d1
        move.w  d1,d3
.part   movem.w (sp)+,d0-d1
        cmp.w   d3,d1
        ble.s   .until
        move.w  d3,d1
.until  cmp.w   d6,d0
        bge.s   .since
        sub.w   d0,a1                   ; the first of its points
        add.w   d6,a1
        move.w  d6,d0
.since  cmp.w   d0,d1
        ble     .nothing
        move.w  d0,d2
        mulu.w  d4,d2
        add.l   #$8000,d2
        swap    d2
        bra     .visible
.out    addq.l  #4,sp
        bra     .nothing

; DOS: 0x486F8; record: flight.md#turned
; `outline`: FL_CORNERS: where the picture has pixels in the back buffer: a surface of
; its own, for the DSP and in `fl_cover`.  What is found gets its colours, from $40 on,
; and is not found again.
fl_outline:
        movem.l d3-d7/a2-a5,-(sp)
        lea     FL_CORNERS(a6),a0
        movem.w (a0)+,d0-d1             ; left, top; right, bottom
        move.w  d0,d2
        move.w  d1,d3
        moveq   #3-1,d6
.corner movem.w (a0)+,d4-d5
        cmp.w   d0,d4
        bge.s   .left
        move.w  d4,d0
.left   cmp.w   d2,d4
        ble.s   .right
        move.w  d4,d2
.right  cmp.w   d1,d5
        ble.s   .top
        move.w  d5,d1
.top    cmp.w   d3,d5
        bge.s   .low
        move.w  d5,d3
.low    dbra    d6,.corner
        subq.w  #2,d0
        addq.w  #2,d2
        move.w  FL_HEIGHT(a6),d4
        subq.w  #1,d4
        neg.w   d1
        add.w   d4,d1
        subq.w  #2,d1
        neg.w   d3
        add.w   d4,d3
        addq.w  #2,d3
        bmi     .none
        cmp.w   d4,d1
        bgt     .none
        tst.w   d2
        bmi     .none
        cmp.w   FL_WIDTH(a6),d0
        bge     .none
        cmp.w   d4,d3
        ble.s   .bottom
        move.w  d4,d3
.bottom tst.w   d1
        bpl.s   .above
        moveq   #0,d1
.above  move.w  FL_WIDTH(a6),d4
        subq.w  #1,d4
        cmp.w   d4,d2
        ble.s   .side
        move.w  d4,d2
.side   tst.w   d0
        bpl.s   .box
        moveq   #0,d0
.box    move.l  FL_LIST_AT(a6),a4
        move.l  a4,a0
        moveq   #-2,d4
        move.l  d4,(a0)+
        clr.l   (a0)+
        moveq   #0,d4
        move.w  FL_SURFACEOF(a6),d4
        move.l  d4,(a0)+
        lea     FL_W(a6),a1
        moveq   #3-1,d5
.place  move.l  (a1)+,d4
        asr.l   #5,d4
        lsl.l   #8,d4
        move.l  d4,(a0)+
        dbra    d5,.place
        clr.l   (a0)+
        ext.l   d1
        move.l  d1,(a0)+
        sub.w   d1,d3
        ext.l   d3
        move.l  d3,(a0)+
        move.w  d1,d4                   ; its first line
        mulu.w  FL_WIDTH(a6),d4
        move.l  FL_BACK(a6),a3
        add.l   d4,a3
        move.w  d1,d4
        mulu.w  #LINE_MASK,d1
        lea     fl_cover,a2
        add.l   d1,a2
        move.w  d0,d5                   ; left
        move.w  d2,d6                   ; right
        moveq   #$40,d7
        lea     fl_groups,a5
        ifeq    LINE_LONGS-2
        lea     (a5,d4.w*8),a5
        else
        lea     (a5,d4.w*4),a5
        endc
        bra     .next
.line   cmp.l   #fl_list_most,a0
        bhs     .full
        move.w  d3,-(sp)
        move.l  a0,-(sp)                ; how many pairs
        addq.l  #4,a0
        moveq   #0,d3
        lea     (a3,d6.w),a4            ; the end
        lea     (a3,d5.w),a1
        bsr     .skip
        bra.s   .pair
.more   bsr     .skip
        cmp.l   a4,a1
        bhs.s   .ends
.pair   addq.l  #1,d3
        move.l  a1,d0
        sub.l   a3,d0
        move.w  d0,d1                   ; from here
        lsl.l   #8,d0
        move.l  d0,(a0)+
        bsr     .use
        move.l  a1,d0
        sub.l   a3,d0
        move.w  d0,d2
        lsl.l   #8,d0
        move.l  d0,(a0)+
        move.w  d1,d0                   ; the groups that it has something in
        lsr.w   #4,d0
        ifeq    LINE_LONGS-2
        moveq   #0,d4
        move.w  d0,d4
        move.w  d2,d0
        add.w   #15,d0
        lsr.w   #4,d0
        sub.w   d4,d0                   ; so many
        beq.s   .no_group               ; a line without a pixel: 0 would be 32 to `bfset`
        cmp.w   #32,d0
        bls.s   .groups
        bfset   (a5){d4:32}
        add.w   #32,d4
        sub.w   #32,d0
.groups bfset   (a5){d4:d0}
.no_group
        else
        moveq   #-1,d4
        lsr.l   d0,d4
        move.w  d2,d0
        add.w   #15,d0
        lsr.w   #4,d0
        move.l  d3,-(sp)
        moveq   #-1,d3
        lsr.l   d0,d3
        eor.l   d3,d4
        move.l  (sp)+,d3
        or.l    d4,(a5)
        endc
        bsr     fl_mark_cover
        cmp.l   a4,a1
        blo.s   .more
.ends   move.l  (sp)+,a1
        move.l  d3,(a1)
        move.w  (sp)+,d3
        add.w   FL_WIDTH(a6),a3
        lea     LINE_MASK(a2),a2
        addq.l  #LINE_SIZE,a5
.next   dbra    d3,.line
        lea     dosr-$e8000,a5
        move.l  FL_LIST_AT(a6),a4
        move.l  a0,FL_LIST_AT(a6)
        move.l  a0,d0
        sub.l   a4,d0
        lsr.l   #2,d0
        move.l  d0,4(a4)
        move.l  a4,a0
        bsr     fl_emit
.none   movem.l (sp)+,d3-d7/a2-a5
        rts
.full   REFUSE  8                       ; no room in the list
        bra.s   .none
.skip   move.l  a4,d1                   ; four at a time as long as each is $40 or more
        subq.l  #4,d1
        move.l  #$80808080,d2
.four   cmp.l   d1,a1
        bhi.s   .single
        move.l  (a1)+,d0
        move.l  d0,d4
        add.l   d4,d4
        or.l    d0,d4
        and.l   d2,d4
        cmp.l   d2,d4
        beq.s   .four
        subq.l  #4,a1
.single
        cmp.l   a4,a1
        bhs.s   .there
.skips  cmp.b   (a1)+,d7
        bhi.s   .back
        cmp.l   a4,a1
        blo.s   .skips
.there  rts
.back   subq.l  #1,a1
        rts
.use    move.l  a0,-(sp)
        lea     dosr-$d5e78-256,a0      ; from its last colour to its first
        moveq   #0,d0
        bra.s   .test
.uses   move.b  (a1),d0
        cmp.b   d7,d0
        bhs.s   .used
        not.b   d0
        move.b  (a0,d0.w),(a1)+
.test   cmp.l   a4,a1
        blo.s   .uses
.used   move.l  (sp)+,a0
        rts

; Target artefact: d1.w to d2.w: these pixels of the line a2 in fl_cover are a flat
; picture's.  Changes d0-d2.
fl_mark_cover:
        cmp.w   d1,d2
        ble.s   .none
        movem.l d3-d4/a0,-(sp)
        subq.w  #1,d2
        moveq   #-1,d3
        moveq   #15,d0
        and.w   d1,d0
        lsr.w   d0,d3
        moveq   #-1,d4
        not.w   d2
        moveq   #15,d0
        and.w   d2,d0
        lsl.w   d0,d4
        not.w   d2
        lsr.w   #4,d1
        lsr.w   #4,d2
        lea     (a2,d1.w*2),a0
        sub.w   d1,d2
        bne.s   .apart
        and.w   d4,d3
        or.w    d3,(a0)
        bra.s   .done
.apart  or.w    d3,(a0)+
        moveq   #-1,d3
        bra.s   .next
.whole  move.w  d3,(a0)+
.next   subq.w  #1,d2
        bne.s   .whole
        or.w    d4,(a0)
.done   movem.l (sp)+,d3-d4/a0
.none   rts

; ----------------------------------------------------------------- all the pictures

; DOS: 0x107D4, 0x4B8A4, 0x10720; record: flight.md#sprites
; `pictures`: the flat pictures from the farthest to the nearest.
fl_pictures:
        movem.l d3-d7/a2-a3,-(sp)
        lea     fl_order,a0             ; what lies behind goes behind
        move.w  FL_SPRITES_N(a6),d7
        beq     .none
        moveq   #0,d6
.sort   move.w  d6,d0
        lsl.w   #4,d0
        lea     FL_SPRITES(a6),a1
        lea     (a1,d0.w),a1
        move.l  12(a1),d1
        move.w  d6,d0
        bra.s   .test
.shift  move.l  -4(a0,d0.w*4),a2
        cmp.l   12(a2),d1
        bge.s   .here
        move.l  a2,(a0,d0.w*4)
        subq.w  #1,d0
.test   tst.w   d0
        bne.s   .shift
.here   move.l  a1,(a0,d0.w*4)
        addq.w  #1,d6
        cmp.w   d7,d6
        blo.s   .sort
        lea     (a0,d7.w*4),a3
.next   move.l  -(a3),a2
        bsr.s   fl_picture
        subq.w  #1,d7
        bne.s   .next
.none   movem.l (sp)+,d3-d7/a2-a3
        bra     fl_pointer

; DOS: 0x107D4, 0x10720; record: flight.md#sprites
; `picture`: a2 = an entry of FL_SPRITES.
fl_picture:
        moveq   #0,d0
        move.w  (a2),d0
        move.w  d0,FL_SURFACEOF(a6)
        move.w  d0,d1
        and.w   #$ff00,d1
        cmp.w   #$3800,d1
        beq.s   .shot
        and.w   #$ff,d0                 ; [E38BC + 88 * the number]: a part's is somewhere else
        mulu.w  #OBJECT,d0
        lea     RG-OBJECTS-OB_X(a5),a0
        sub.l   d0,a0
        bsr     fl_place_at
        bra.s   .place
.shot   and.w   #$ff,d0
        mulu.w  #SHOT,d0
        lea     RG-SHOTS-2(a5),a0
        sub.l   d0,a0
        moveq   #0,d0
        move.w  -(a0),d0
        lsl.l   #8,d0
        moveq   #0,d1
        move.w  -(a0),d1
        lsl.l   #8,d1
        moveq   #0,d2
        move.w  -(a0),d2
        lsl.l   #8,d2
.place  sub.l   FL_CAM(a6),d0
        sub.l   FL_CAM+4(a6),d1
        sub.l   FL_CAM+8(a6),d2
        movem.l d0-d2,FL_W(a6)
        move.w  2(a2),d3
        and.w   #$7fff,d3
        lsr.w   #7,d3                   ; its type
        moveq   #0,d5
        move.l  12(a2),d4               ; its size
        bpl.s   .far
        neg.l   d4
.far    lsr.l   #8,d4
        beq.s   .size
        move.w  d3,d0
        bsr     fl_radius_of
        divu.l  d4,d0
        mulu.w  4(a2),d0
        lsr.l   #8,d0
        cmp.l   #$400,d0
        bls.s   .small
        move.w  #$400,d0
.small  move.w  d0,d5
.size   move.w  2(a2),d2
        and.w   #$7f,d2
        move.w  d3,d0
        bsr     fl_picture_at
        move.w  d5,d2
        movem.w 6(a2),d0-d1
        move.w  10(a2),d3
        bra     fl_image

; d0.w = a type, d2.w = which of its pictures: a0 = the picture.
fl_picture_at:
        move.w  d2,-(sp)
        mulu.w  #TYPE,d0
        lea     dosr-TYPES-4,a0
        neg.l   d0
        move.w  -2(a0,d0.l),d0
        bsr     fl_resource
        move.l  -$10-4(a0),d0
        neg.l   d0
        lea     (a0,d0.l),a1
        move.w  (sp)+,d2
        neg.w   d2
        sub.l   -4(a1,d2.w*4),a0
        rts

; ----------------------------------------------------------------------- the target

; DOS: 0x603EC; record: flight.md#target
; `pointer`: a frame round the target when it is too far away to be seen well; none at
; the map and at the recorder's desk.
fl_pointer:
        move.w  RG-2-$eb16a(a5),d0
        cmp.w   #-1,d0
        beq.s   .not
        tst.w   RG-2-$eb6c4(a5)
        bne.s   .not
        tst.b   RG-1-$eb168(a5)
        beq.s   .not
        move.b  RG-1-$e2da6(a5),d1
        beq.s   .is
        cmp.b   #$13,d1
        beq.s   .is
.not    rts
.is     movem.l d3-d7/a2,-(sp)
        move.w  d0,d7
        move.w  RG-2-$eb160(a5),d1
        mulu.w  #OBJECT,d1
        lea     RG-OBJECTS(a5),a2
        sub.l   d1,a2
        bsr     fl_place
        movem.l d0-d2,-(sp)
        movem.l (sp)+,d3-d5
        lea     -OB_X(a2),a0
        bsr     fl_place_at
        sub.l   d0,d3
        sub.l   d1,d4
        sub.l   d2,d5
        move.l  d3,d0
        move.l  d4,d1
        move.l  d5,d2
        bsr     fl_angles
        moveq   #4,d6
        cmp.l   #$80000,d2
        blt.s   .scale
        moveq   #8,d6
.scale  move.l  RG-4-$eb158(a5),d0
        THERE   d0
        cmp.l   d0,a2
        beq.s   .player
        REFUSE  9                       ; a player who is somewhere else
        bra     .none
.player asr.l   d6,d3
        asr.l   d6,d4
        asr.l   d6,d5
        tst.b   -OB_OLD-1(a2)
        beq.s   .known
        move.w  -OB_A-2(a2),d0
        move.w  -OB_B-2(a2),d1
        bsr     fl_heading
        move.w  -OB_ROLL-2(a2),d0
        moveq   #0,d1
        bsr     fl_rolled
.known  lea     -OB_R0(a2),a0
        bsr     .along
        move.l  d0,FL_T(a6)
        lea     -OB_R2(a2),a0
        bsr     .along
        move.l  d0,FL_T+4(a6)
        lea     -OB_R1(a2),a0            ; how far
        bsr     .along
        move.l  d0,FL_T+8(a6)
        ble     .none
        move.l  FL_T(a6),d0
        move.l  FL_T+8(a6),d1
        bsr     fl_divide
        moveq   #0,d1
        move.w  FL_CX(a6),d1
        add.l   d1,d0
        bmi     .none
        move.w  FL_WIDTH(a6),d1
        cmp.l   d1,d0
        bgt     .none
        move.w  d0,d3
        move.l  FL_T+4(a6),d0
        neg.l   d0
        move.l  FL_T+8(a6),d1
        bsr     fl_project_y
        tst.l   d0
        bmi     .none
        moveq   #0,d1
        move.w  FL_HEIGHT(a6),d1
        cmp.l   d1,d0
        bgt     .none
        move.w  d0,d4
        moveq   #0,d0                   ; how large it is
        cmp.w   #$20,d7
        bhs.s   .thing
        move.w  d7,d0
        mulu.w  #OBJECT,d0
        lea     RG-OBJECTS-OB_EXT(a5),a0
        neg.l   d0
        move.l  -4(a0,d0.l),d0
        THERE   d0
        move.l  d0,a0
        moveq   #0,d0
        move.b  -1(a0),d0
        mulu.w  #236,d0
        lea     dosr-$c7b98,a0
        sub.l   d0,a0
        move.w  -(a0),d2
        and.w   #31,d2
        move.w  -(a0),d0
        move.w  -(a0),d1
        add.w   d1,d0
        move.w  -(a0),d1
        add.w   d1,d0
        ext.l   d0
        divs.w  #3,d0
        ext.l   d0
        lsl.l   d2,d0
        bra.s   .big
.thing  move.w  d7,d1
        lea     RG-OBJECTS-OB_TYPE(a5),a0
        cmp.w   #$3800,d1
        blo.s   .object
        sub.w   #$3800,d1
        lea     RG-SHOTS-1(a5),a0
        mulu.w  #SHOT,d1
        bra.s   .type
.object mulu.w  #OBJECT,d1
.type   neg.l   d1
        move.b  -1(a0,d1.l),d0
        bsr     fl_radius_of
.big    asr.l   d6,d0
        move.l  RG-4-$eb13c(a5),d1
        mulu.l  d1,d0
        divu.l  FL_T+8(a6),d0
        moveq   #5,d1
        cmp.w   #$0013,dosr-2-$cd180
        beq.s   .mode
        moveq   #10,d1
.mode   cmp.w   d1,d0
        bgt     .none
        move.l  RG-4-$eb148(a5),d5        ; the frame's own size
        divu.w  #$30,d5
        move.l  RG-4-$eb14c(a5),d6
        divu.w  #$30,d6
        move.w  d5,d0
        lsr.w   #1,d0
        sub.w   d0,d3
        move.w  d6,d0
        lsr.w   #1,d0
        sub.w   d0,d4
; DOS: 0x447F8, 0x58140; record: flight.md#target
; `frame`: d3.w, d4.w = its corner, d5.w, d6.w = its size: four upright edges.
        move.w  d6,d0
        add.w   d4,d0
        bmi     .none
        move.w  d5,d0
        add.w   d3,d0
        bmi     .none
        cmp.w   FL_WIDTH(a6),d3
        bge     .none
        cmp.w   FL_HEIGHT(a6),d4
        bge     .none
        move.l  FL_LIST_AT(a6),a0
        move.l  a0,a1
        clr.l   (a0)+
        move.l  #FC_POSTS,(a0)+
        move.l  #$200,(a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        move.l  #FD_FLAT+FD_CODES+2*$ce,(a0)+
        clr.l   (a0)+
        move.w  d4,d1                   ; the outer ones
        move.w  d6,d2
        bsr.s   .lines
        move.w  d3,d0
        bsr.s   .post
        move.w  d4,d1                   ; the inner ones
        addq.w  #1,d1
        move.w  d6,d2
        subq.w  #2,d2
        bsr.s   .lines
        move.w  d3,d0
        addq.w  #1,d0
        bsr.s   .post
        add.w   d5,d3
        cmp.w   FL_WIDTH(a6),d3
        bgt.s   .send
        move.w  d3,d0
        bsr.s   .post
        addq.w  #1,d3
        cmp.w   FL_WIDTH(a6),d3
        bgt.s   .send
        move.w  d4,d1
        move.w  d6,d2
        bsr.s   .lines
        move.w  d3,d0
        bsr.s   .post
.send   move.l  a0,FL_LIST_AT(a6)
        sub.l   a1,a0
        move.l  a0,d0
        lsr.l   #2,d0
        subq.l  #1,d0
        move.l  d0,(a1)
        move.l  a1,a0
        bsr     fl_emit
.none   movem.l (sp)+,d3-d7/a2
        rts
.lines  tst.w   d1                      ; d1 = the first line, d2 = how many
        bpl.s   .in
        add.w   d1,d2
        moveq   #0,d1
.in     rts
.post   tst.w   d2
        ble.s   .in
        tst.w   d0
        bpl.s   .x
        moveq   #0,d0
.x      and.l   #$ffff,d0
        move.l  d0,(a0)+
        moveq   #0,d0
        move.w  d1,d0
        move.l  d0,(a0)+
        move.w  d2,d0
        move.l  d0,(a0)+
        addq.l  #1,8*4(a1)
        rts
.along  move.w  -(a0),d0                ; three products, each shifted by itself
        muls.w  d3,d0
        add.l   d0,d0
        swap    d0
        ext.l   d0
        move.w  -(a0),d1
        muls.w  d4,d1
        add.l   d1,d1
        swap    d1
        ext.l   d1
        add.l   d1,d0
        move.w  -(a0),d1
        muls.w  d5,d1
        add.l   d1,d1
        swap    d1
        ext.l   d1
        add.l   d1,d0
        rts
