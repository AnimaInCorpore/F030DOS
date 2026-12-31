; Flat pictures - explosions, shots, glows, planets - turned and scaled into the back
; buffer, 16 bits a pixel, and what the DSP gets of them: from where to where they go in each line.
; Target: MC68030.  Records: flight.md#sprites, #turned, #space.
;
; The original draws a picture and then looks at each point around it to find its borders.  Here they
; are kept while it is drawn: for each line the stretches that are painted, with the same result.

GAPS_MOST       equ     2048            ; stretches of a picture beside each line's first
INSIDE          equ     16              ; its lines go at most so far beside its corners
RUNS_MOST       equ     1024            ; in one line of a picture, which has at most 320 columns

; A stretch of a line: from, up to; -> the next one, bytes in `gaps`
Q_FROM          equ     0
Q_TO            equ     2
Q_NEXT          equ     4
Q_BYTES         equ     8

; The line a3 is painted from d5.w up to d6.w.  Uses a0 only when it is another stretch: it stays.
        macro   STRETCH
        cmp.w   Q_TO(a3),d5
        bgt.s   .new\@
        cmp.w   (a3),d6
        blt.s   .new\@
        cmp.w   (a3),d5
        bge.s   .from\@
        move.w  d5,(a3)
.from\@ cmp.w   Q_TO(a3),d6
        ble.s   .to\@
        move.w  d6,Q_TO(a3)
        bra.s   .to\@
.new\@  move.l  a0,-(sp)
        bsr     stretch_new
        move.l  (sp)+,a0
.to\@
        endm

; Where a picture has what it needs once it is prepared
U_ROWS          equ     8               ; -> its lines
U_COLOURS       equ     $c              ; -> the 16-bit colour for each number, never 0
U_W             equ     $10
U_H             equ     $12
U_X             equ     $14             ; the hot spot, from its upper left corner; the second one with - before it
U_Y             equ     $16
U_MASK          equ     $18             ; how a run's byte is divided
U_SHIFT         equ     $1a

; Target artefact: a0 = a type's pictures as they are in the file: in d0 -> a list of prepared ones, both in the file's place;
; their colours go to `pool`.  Record: flight.md#sprites for the format.
pictures_make:
        movem.l d3-d7/a2-a6,-(sp)
        move.l  a0,a6
        LEL     (a6),d6                 ; where all their colours are, bytes, and how many
        LEL     4(a6),d7
        move.w  d7,d0
        add.w   d0,d0
        bsr     pool_take
        move.l  a1,a5
        lea     (a6,d6.l),a0
        lea     picture_colours,a2
        bra.s   .next_colour
.colour moveq   #0,d0
        move.b  (a0)+,d0
        move.w  (a2,d0.w*2),d0
        bne.s   .there
        moveq   #1,d0
.there  move.w  d0,(a1)+
.next_colour
        dbra    d7,.colour
        LEL     $10(a6),d0
        lea     (a6,d0.l),a4            ; the list
        LEL     $18(a6),d5
        move.l  a4,d7
        bra.s   .next
.picture
        LEL     (a4),d0
        lea     (a6,d0.l),a3
        move.l  a3,(a4)+
        LEL     $c(a3),d1
        add.l   d0,d1
        sub.l   d6,d1
        lea     (a5,d1.l*2),a1
        LEL     8(a3),d0
        lea     (a3,d0.l),a0            ; the hot spot, its lines behind it
        LEL     $20(a3),d3              ; its format
        LE      $10(a3),d1
        LE      $14(a3),d2
        move.l  a1,U_COLOURS(a3)
        lea     U_W(a3),a1
        move.w  d1,(a1)+
        move.w  d2,(a1)+
        LE      (a0),d0
        move.w  d0,(a1)+
        LE      4(a0),d0
        neg.w   d0
        move.w  d0,(a1)+
        lea     picture_formats,a2
        moveq   #0,d0
        move.b  (a2,d3.w),d0
        move.w  d0,(a1)+
        move.b  9(a2,d3.w),d0
        move.w  d0,(a1)+
        lea     $10(a0),a0
        move.l  a0,U_ROWS(a3)
.next   dbra    d5,.picture
        move.l  d7,d0
        movem.l (sp)+,d3-d7/a2-a6
        rts

; Before the first picture of a frame.  A picture can touch lines beside its box, and what is noted there stays until the
; next frame: so its entries in `gaps` are not used for another picture in the same frame.
pictures_begin:
        move.w  #Q_BYTES,gap_free
        lea     lines,a0
        move.l  #$7fff8000,d0
        moveq   #0,d1
        moveq   #VIEW_H/3-1,d2
.empty  rept    3
        move.l  d0,(a0)+
        move.l  d1,(a0)+
        endr
        dbra    d2,.empty
        rts

; DOS: 0x107D4, 0x4B8A4, 0x10720; record: flight.md#sprites
; The flat pictures from the farthest to the nearest
sprites_draw:
        movem.l d3-d7/a2-a6,-(sp)
        bra     .next
.one    lea     sprites,a0              ; of those equally far the last one first
        lea     sprites_drawn,a1
        move.w  sprites_n,d0
        moveq   #-1,d1
.look   tst.b   (a1)+
        bne.s   .less
        cmp.l   I_Z(a0),d1
        bgt.s   .less
        move.l  I_Z(a0),d1
        move.l  a0,a2
        lea     -1(a1),a3
.less   lea     I_BYTES(a0),a0
        subq.w  #1,d0
        bne.s   .look
        st      (a3)
        move.w  (a2),d0                 ; where it is, for the order
        move.w  d0,surface_of
        bsr     object_place
        sub.l   camera,d0
        sub.l   camera+4,d1
        sub.l   camera+8,d2
        movem.l d0-d2,away
        moveq   #0,d0
        move.w  I_ID(a2),d0
        and.w   #$7fff,d0
        move.w  d0,d4
        lsr.w   #7,d0                   ; its type
        and.w   #$7f,d4                 ; and which picture
        lea     pictures,a0
        move.l  (a0,d0.w*4),d3
        beq.s   .next
        mulu.w  #T_BYTES,d0
        lea     types,a0
        moveq   #0,d2
        move.w  T_RADIUS(a0,d0.l),d2
        move.l  I_Z(a2),d1
        lsr.l   #8,d1
        bne.s   .there
        moveq   #0,d2                   ; so near that it is one point
        bra.s   .size
.there  divu.l  d1,d2
        moveq   #0,d0
        move.w  I_SIZE(a2),d0
        mulu.l  d0,d2
        lsr.l   #8,d2
        cmp.l   #$400,d2
        bls.s   .size
        move.w  #$400,d2
.size   move.l  d3,a0
        move.l  (a0,d4.w*4),a0
        move.w  I_X(a2),d0
        move.w  I_Y(a2),d1
        move.w  I_ANGLE(a2),d3
        bsr     image
.next   lea     sprites_drawn,a1        ; is one left?
        move.w  sprites_n,d0
        beq.s   .done
        subq.w  #1,d0
.left   tst.b   (a1)+
        dbeq    d0,.left
        beq     .one
        move.w  sprites_n,d0            ; none: for the next frame
        lea     sprites_drawn,a1
        subq.w  #1,d0
.clear  clr.b   (a1)+
        dbra    d0,.clear
.done   movem.l (sp)+,d3-d7/a2-a6
        rts

; ------------------------------------------------------------- planets

; DOS: 0x11C90; record: flight.md#space
; Places on a cube round the eye, 16 steps along each axis, for `stars` too; then the planets
sky:    movem.l d3-d7/a2-a6,-(sp)
        lea     view_axes,a2            ; 0, 6, 12: right, down, ahead
        lea     far_1,a1                ; three lists of 16 places
        moveq   #3-1,d7
.list   moveq   #0,d6
.step   move.w  (a2),d0                 ; i * v >> 5
        muls.w  d6,d0
        asr.l   #5,d0
        move.w  d0,(a1)+
        move.w  6(a2),d0
        muls.w  d6,d0
        asr.l   #5,d0
        move.w  d0,(a1)+
        move.w  12(a2),d0
        muls.w  d6,d0
        asr.l   #5,d0
        move.w  d0,(a1)+
        clr.w   (a1)+
        addq.w  #1,d6
        cmp.w   #16,d6
        bne.s   .step
        addq.l  #2,a2
        dbra    d7,.list
        tst.w   sky_on
        beq     .done
        clr.l   away                    ; what it is in the original does not matter: they are behind everything
        clr.l   away+4
        move.l  #$100000,away+8
        movem.w view_axes+6,d0
        movem.w view_axes,d1
        bsr     atan
        neg.w   d0
        move.w  d0,d6                   ; the angle of two sides
        moveq   #0,d7                   ; planets until now
        lea     far_1,a2
        lea     far_1+2*16*8,a3
        lea     view_axes+2,a4
        lea     planet_counts,a5
        bsr.s   .side
        move.w  d6,-(sp)
        movem.w view_axes+8,d0
        movem.w view_axes+2,d1
        bsr     atan
        neg.w   d0
        move.w  d0,d6
        lea     far_1+16*8,a2
        lea     far_1+2*16*8,a3
        lea     view_axes,a4
        lea     planet_counts+8,a5
        bsr.s   .side
        move.w  (sp)+,d6
        lea     far_1+16*8,a2
        lea     far_1,a3
        lea     view_axes+4,a4
        lea     planet_counts+4,a5
        bsr.s   .side
.done   movem.l (sp)+,d3-d7/a2-a6
        rts
; a2, a3 = the places along two axes, a4 = the third axis, a5 = how many planets on both of its sides
.side   move.w  (a5),d5
        tst.w   12(a4)
        bpl.s   .before
        add.w   d5,d7                   ; those behind
        move.w  2(a5),d5
        bsr.s   .planets
        bra.s   .sided
.before bsr.s   .planets
        add.w   2(a5),d7
.sided  rts
.next_planet
        lea     planet_sides,a0
        move.b  (a0,d7.w),d4
        lea     in_sky,a1
        moveq   #7,d0
        and.w   d4,d0
        lea     (a2,d0.w*8),a0
        moveq   #$70,d0
        and.w   d4,d0
        lsr.w   #1,d0
        lea     (a3,d0.w),a6
        moveq   #0,d3
.part   move.w  (a4,d3.w),d0
        ext.l   d0
        asr.l   #2,d0
        tst.w   12(a4)
        bpl.s   .ahead
        neg.l   d0
.ahead  move.w  (a0)+,d1
        ext.l   d1
        btst    #3,d4
        beq.s   .one
        neg.l   d1
.one    add.l   d1,d0
        move.w  (a6)+,d1
        ext.l   d1
        tst.b   d4
        bpl.s   .two
        neg.l   d1
.two    add.l   d1,d0
        move.l  d0,(a1)+
        addq.w  #6,d3
        cmp.w   #18,d3
        bne.s   .part
        tst.l   d0
        bmi.s   .hidden
        lea     planet_types,a0
        moveq   #0,d3
        move.b  (a0,d7.w),d3
        bsr.s   planet
.hidden addq.w  #1,d7
.planets
        dbra    d5,.next_planet
        rts

; DOS: 0x125D4, 0x1BB70; record: flight.md#space
; `in_sky` = where it is, d3.w = its type, d6.w = its angle
planet: movem.l in_sky,d0-d2
        tst.l   d0
        bpl.s   .right
        neg.l   d0
.right  cmp.l   d2,d0
        bgt.s   .none
        tst.l   d1
        bpl.s   .down
        neg.l   d1
.down   cmp.l   d2,d1
        bgt.s   .none
        lea     pictures,a0
        move.l  (a0,d3.w*4),d3
        beq.s   .none
        movem.l d5-d7/a2-a5,-(sp)
        move.l  in_sky,d0
        move.l  in_sky+8,d1
        bsr     divide
        add.w   #VIEW_CX,d0
        move.w  d0,d4
        move.l  in_sky+4,d0
        move.l  in_sky+8,d1
        bsr     divide
        add.l   rise,d0
        neg.w   d0
        add.w   #VIEW_H-VIEW_CY,d0
        move.w  d0,d1
        move.l  d3,a0
        move.l  (a0),a0
        move.w  d4,d0
        move.w  #$100,d2
        move.w  d6,d3
        bsr.s   image
        movem.l (sp)+,d5-d7/a2-a5
.none   rts

; ------------------------------------------------------------- one picture

; DOS: 0x48530, 0x486F8; record: flight.md#turned
; a0 = a prepared picture, d0.w, d1.w = where its hot spot is, counted from below, d2.w = its size,
; d3.w = its angle; `away`, `surface_of` = where it is in the world and whose it is.  Uses all.
image:  move.l  a0,a4
        move.w  d0,image_x
        move.w  d1,image_y
        move.w  d2,image_size
        move.w  d3,d0
        cmp.w   way_angle,d0
        beq.s   .way
        bsr     way_make
.way    movem.w U_W(a4),d4-d7
        exg     d4,d6                   ; d4, d5: the hot spot, d6, d7: its size
        exg     d5,d7
        lea     corners,a3
        bsr     .corner
        add.w   d6,d4
        bsr     .corner
        sub.w   d7,d5
        bsr     .corner
        sub.w   d6,d4
        bsr     .corner

        movem.w corners,d0-d7           ; the box around it, two larger
        move.l  d0,a0                   ; least and most x
        move.l  d0,a1
        cmp.l   d2,a0
        ble.s   .x1
        move.l  d2,a0
.x1     cmp.l   d4,a0
        ble.s   .x2
        move.l  d4,a0
.x2     cmp.l   d6,a0
        ble.s   .x3
        move.l  d6,a0
.x3     cmp.l   d2,a1
        bge.s   .x4
        move.l  d2,a1
.x4     cmp.l   d4,a1
        bge.s   .x5
        move.l  d4,a1
.x5     cmp.l   d6,a1
        bge.s   .x6
        move.l  d6,a1
.x6     move.l  d1,a2                   ; and y
        move.l  d1,a3
        cmp.l   d3,a2
        ble.s   .y1
        move.l  d3,a2
.y1     cmp.l   d5,a2
        ble.s   .y2
        move.l  d5,a2
.y2     cmp.l   d7,a2
        ble.s   .y3
        move.l  d7,a2
.y3     cmp.l   d3,a3
        bge.s   .y4
        move.l  d3,a3
.y4     cmp.l   d5,a3
        bge.s   .y5
        move.l  d5,a3
.y5     cmp.l   d7,a3
        bge.s   .y6
        move.l  d7,a3
.y6     subq.l  #2,a0
        addq.l  #2,a1
        moveq   #VIEW_H-1-2-128,d0
        add.l   #128,d0
        sub.l   a3,d0                   ; its first line
        move.l  #VIEW_H-1+2,d1
        sub.l   a2,d1                   ; its last one
        move.l  a0,d2
        move.l  a1,d3
        tst.l   d1
        bmi     .outside
        tst.l   d3
        bmi     .outside
        cmp.l   #VIEW_H,d0
        bge     .outside
        cmp.l   #VIEW_W,d2
        bge     .outside
        moveq   #INSIDE,d4              ; is it well within the view?
        cmp.l   d4,d0
        blt.s   .partly
        cmp.l   d4,d2
        blt.s   .partly
        cmp.l   #VIEW_H-INSIDE,d1
        bgt.s   .partly
        cmp.l   #VIEW_W-INSIDE,d3
        sle     d4
        bra.s   .known
.partly moveq   #0,d4
.known  move.b  d4,image_inside
        tst.l   d0
        bpl.s   .top
        moveq   #0,d0
.top    cmp.l   #VIEW_H-1,d1
        ble.s   .low
        move.l  #VIEW_H-1,d1
.low    tst.l   d2
        bpl.s   .left
        moveq   #0,d2
.left   cmp.l   #VIEW_W-1,d3
        ble.s   .right
        move.l  #VIEW_W-1,d3
.right  movem.w d0-d3,image_box         ; the last line and the last column are left out
        lea     lines,a0                ; nothing is painted on its lines yet
        lea     (a0,d0.w*8),a0
        sub.w   d0,d1
        beq     .outside                ; no lines
        move.l  #$7fff8000,d2
        moveq   #0,d3
        move.w  d1,d0
.empty  move.l  d2,(a0)+                ; and on the last one
        move.l  d3,(a0)+
        dbra    d0,.empty
        bsr     copy_turned

        lea     lines,a0                ; its borders
        move.w  image_box,d0
        lea     (a0,d0.w*8),a4
        moveq   #0,d4
        move.w  image_box+2,d4
        sub.w   d0,d4
        subq.w  #1,d4
        movem.w image_box+4,d5-d6
        lea     more,a5
        move.l  a4,a0
        move.w  d4,d7
.line   move.w  Q_NEXT(a0),d0
        beq.s   .simple
        bsr     line_sort
.simple move.w  Q_FROM(a0),d0
        move.w  Q_TO(a0),d1
        cmp.w   d5,d0
        bge.s   .from
        move.w  d5,d0
.from   cmp.w   d6,d1
        ble.s   .to
        move.w  d6,d1
.to     cmp.w   d0,d1
        bgt.s   .painted
        move.w  d6,d0                   ; none
        move.w  d6,d1
.painted
        move.w  d0,(a0)
        move.w  d1,Q_TO(a0)
        addq.l  #Q_BYTES,a0
        dbra    d7,.line

        moveq   #0,d3
        move.l  away+8,d0
        asr.l   #5,d0
        cmp.w   #$8000,d0
        bne.s   .somewhere
        moveq   #1,d3
.somewhere
        SEND    #DO_PICTURE
        SEND    d3
        moveq   #0,d0
        move.w  surface_of,d0
        SEND    d0
        lea     away,a0
        moveq   #3-1,d1
.away   move.l  (a0)+,d0
        asr.l   #5,d0
        ext.l   d0
        lsl.l   #8,d0
        SEND    d0
        dbra    d1,.away
        moveq   #0,d0
        move.w  image_box,d0
        SEND    d0
        moveq   #1,d0
        add.w   d4,d0
        SEND    d0
        moveq   #2-1,d2
.border move.l  a4,a0
        move.w  d4,d1
.x      moveq   #0,d0
        move.w  (a0),d0
        lsl.l   #8,d0
        SEND    d0
        addq.l  #Q_BYTES,a0
        dbra    d1,.x
        addq.l  #Q_TO,a4
        dbra    d2,.border
        lea     more,a0
        move.l  a5,d1
        sub.l   a0,d1
        lsr.l   #3,d1
        SEND    d1
        bra.s   .more_next
.more   SEND    (a0)+
        SEND    (a0)+
.more_next
        dbra    d1,.more
.outside
        rts

; DOS: 0x4905C; record: flight.md#turned
; d4.w, d5.w = a place in the picture, from its hot spot: where that is in the view, to a3 on.  Uses d0-d3.
.corner move.w  image_size,d2
        move.w  d4,d0
        bpl.s   .cx
        neg.w   d0
.cx     mulu.w  d2,d0
        add.l   #$80,d0
        lsr.l   #8,d0                   ; a
        move.w  d5,d1
        bpl.s   .cy
        neg.w   d1
.cy     mulu.w  #$11a,d1
        add.l   #$80,d1
        lsr.l   #8,d1
        mulu.w  d2,d1
        add.l   #$80,d1
        lsr.l   #8,d1                   ; b
        move.w  way_cos,d2
        mulu.w  d0,d2                   ; across: a cos + b sin
        move.w  way_cos_minus,d3
        eor.w   d4,d3                   ; the sign of x, and of the cosine
        bpl.s   .h1
        neg.l   d2
.h1     move.l  d2,-(sp)
        move.w  way_sin,d2
        mulu.w  d1,d2
        move.w  way_sin_minus,d3
        eor.w   d5,d3
        bpl.s   .h2
        neg.l   d2
.h2     add.l   (sp)+,d2
        add.l   #$8000,d2
        swap    d2
        add.w   image_x,d2
        move.w  d2,(a3)+
        mulu.w  way_sin,d0              ; down: a sin - b cos
        move.w  way_sin_minus,d3
        eor.w   d4,d3
        bpl.s   .v1
        neg.l   d0
.v1     mulu.w  way_cos,d1
        move.w  way_cos_minus,d3
        eor.w   d5,d3
        bmi.s   .v2
        neg.l   d1
.v2     add.l   d1,d0
        add.l   #$8000,d0
        swap    d0
        move.w  d0,d3
        bpl.s   .v3
        neg.w   d0
.v3     mulu.w  #$e9,d0
        add.l   #$80,d0
        lsr.l   #8,d0
        tst.w   d3
        bpl.s   .v4
        neg.w   d0
.v4     add.w   image_y,d0
        move.w  d0,(a3)+
        rts

; A line of `lines` at a0 with more than one stretch, d0.w = its second: in order, the first in a0, the others
; to `more` at a5, line and x.  d5.w, d6.w = the box.  Uses d0-d3, a1-a3.
line_sort:
        movem.l d4/d7/a4,-(sp)
        lea     sorted,a2
        move.l  (a0),(a2)+
        lea     gaps,a1
.next   lea     (a1,d0.w),a3            ; all into one list by where they begin
        move.l  (a3),d1
        move.w  Q_NEXT(a3),d0
        move.l  a2,a4
.before cmp.l   #sorted,a4
        beq.s   .here
        cmp.l   -(a4),d1
        bge.s   .behind
        move.l  (a4),4(a4)
        bra.s   .before
.behind addq.l  #4,a4
.here   move.l  d1,(a4)
        addq.l  #4,a2
        tst.w   d0
        bne.s   .next
        lea     sorted,a1
        move.w  (a1)+,d1                ; the stretch until now
        move.w  (a1)+,d2
        move.l  a0,d3
        sub.l   #lines,d3
        lsr.l   #3,d3
        moveq   #0,d4                   ; the line's first is still to come
        bra.s   .more
.stretch
        move.w  (a1)+,d7
        cmp.w   d2,d7
        bgt.s   .apart
        cmp.w   (a1),d2
        bge.s   .in
        move.w  (a1),d2
.in     addq.l  #2,a1
        bra.s   .more
.apart  bsr.s   .put
        move.w  d7,d1
        move.w  (a1)+,d2
.more   cmp.l   a2,a1
        blo.s   .stretch
        bsr.s   .put
        tst.w   d4
        bne.s   .done
        move.w  d6,(a0)                 ; all of it is outside
        move.w  d6,Q_TO(a0)
.done   movem.l (sp)+,d4/d7/a4
        rts
.put    cmp.w   d5,d1
        bge.s   .from
        move.w  d5,d1
.from   cmp.w   d6,d2
        ble.s   .to
        move.w  d6,d2
.to     cmp.w   d1,d2
        ble.s   .no
        tst.w   d4
        bne.s   .other
        moveq   #1,d4
        move.w  d1,(a0)
        move.w  d2,Q_TO(a0)
.no     rts
.other  moveq   #0,d0
        move.l  d3,(a5)+
        move.w  d1,d0
        lsl.l   #8,d0
        move.l  d0,(a5)+
        moveq   #0,d0
        move.l  d3,(a5)+
        move.w  d2,d0
        lsl.l   #8,d0
        move.l  d0,(a5)+
        rts

; DOS: 0x48D88, 0x491C4, 0x48EF0; record: flight.md#turned
; d0.w = an angle: how the lines of a picture go when it is turned by it.  Uses d0-d2, a0-a1.
; The original makes a table of a turned line, a point for each column of the view or, when it is steep, for each line.
; Its point k is (0x8000 + k * way_slope) >> 16 aside, and that is as fast to follow.
way_make:
        movem.l d3-d7,-(sp)
        move.w  d0,way_angle
        move.w  d0,way_sin_minus        ; bit 15
        move.w  d0,d1
        add.w   #$4000,d1
        move.w  d1,way_cos_minus
        moveq   #0,d7                   ; how many of up and back
        moveq   #1,d1
        tst.w   d0
        bpl.s   .up
        moveq   #-1,d1
        addq.w  #1,d7
.up     move.w  d1,way_sv
        move.w  d0,d3
        and.w   #$7fff,d3               ; a
        move.w  d3,d1                   ; back: a >= 0x4000 or up, not both
        add.w   d1,d1
        eor.w   d0,d1
        moveq   #1,d2
        tst.w   d1
        bpl.s   .ahead
        moveq   #-1,d2
        addq.w  #1,d7
.ahead  move.w  d2,way_su
        move.w  d3,d0
        bsr     .folded
        move.w  d0,d4                   ; b
        bsr     arch
        move.w  d0,way_sin
        move.w  d4,d0
        add.w   #$4000,d0
        bsr     arch
        move.w  d0,way_cos
        move.w  d4,d0
        bsr     .slope
        move.w  d2,d5                   ; steep
        move.w  d2,way_steep
        move.w  d1,d6
        move.w  d1,way_slope
        add.w   #$4000,d0
        bsr     arch
        move.w  d0,way_scale
        move.w  d3,d0                   ; and from one line to the next
        add.w   #$4000,d0
        and.w   #$7fff,d0
        bsr     .folded
        bsr     .slope
        move.w  d2,way_down
        move.w  d1,way_part
        clr.w   way_more
        cmp.w   d5,d2
        beq.s   .alike
        mulu.w  d6,d1
        add.l   #$800000,d1
        rol.l   #8,d1
        and.w   #$ff,d1
        bra.s   .stretch
.alike  move.w  way_angle,d0
        add.w   d0,d0                   ; from 0x2000 to 0x6000, from 0xa000 to 0xe000
        sub.w   #$4000,d0
        cmp.w   #$8000,d0
        bhs.s   .flat
        moveq   #0,d2
        move.w  d1,d2
        move.l  #$1000000,d0
        divu.l  d2,d0
        and.l   #$ffff,d0
        lsl.l   #8,d0
        move.w  d0,way_part
        swap    d0
        move.w  d0,way_more
        move.w  d6,d1
        lsr.w   #8,d1
        bra.s   .stretch
.flat   move.w  #$100,way_part
        move.w  #$100,way_more
        moveq   #0,d1
        move.w  d6,d1
        mulu.w  #27,d1
        moveq   #11,d0
        lsl.l   d0,d1
        rol.l   #8,d1
        and.w   #$ff,d1
.stretch
        move.w  d1,way_stretch
        subq.w  #1,d7                   ; onward: one of up and back, or steep, not both
        seq     d7
        tst.w   d5
        sne     d0
        eor.b   d0,d7
        ext.w   d7
        move.w  d7,way_onward
        move.w  #VIEW_W-1,d0            ; how far aside its last point is
        tst.w   d5
        beq.s   .last
        move.w  #VIEW_H-1,d0
.last   mulu.w  d6,d0
        add.l   #$8000,d0
        swap    d0
        move.w  d0,way_last
        movem.l (sp)+,d3-d7
        rts
.folded cmp.w   #$4000,d0               ; within a quarter
        blo.s   .in
        neg.w   d0
        add.w   #$8000,d0
.in     rts
.slope  lea     slopes_flat,a0          ; d0.w, folded: the slope in d1.w, steep in d2.w; d0 from the nearer axis
        moveq   #0,d2
        cmp.w   #$2200,d0
        blo.s   .sloped
        moveq   #1,d2
        neg.w   d0
        add.w   #$4000,d0
        lea     slopes_steep,a0
.sloped move.w  d0,d1
        lsr.w   #6,d1
        move.w  (a0,d1.w*2),d1
        rts

; ------------------------------------------------------------- its points

; DOS: 0x4977C, 0x48F34, 0x49D98, 0x49ECC, 0x49F44 and the eight directions from 0x49F9C to 0x4B8A3;
; record: flight.md#turned
; a4 = the picture, `corners` = where its first corner is, `image_size`: its lines along the turned ones into
; the back buffer.  A line has a point in each column (or in each line of the view, when it is steep: that is `ahead`), and goes
; `aside` as it does.  Uses all.
copy_turned:
        move.l  U_ROWS(a4),a5
        move.l  U_COLOURS(a4),copy_colours
        move.w  U_MASK(a4),copy_mask
        move.w  U_SHIFT(a4),copy_shift
        move.w  image_size,d0
        mulu.w  way_scale,d0
        swap    d0
        move.w  way_stretch,d2          ; from one of its lines to the next, * 256
        mulu.w  d0,d2
        lsr.l   #8,d2
        add.w   d0,d2
        tst.w   way_down
        bne.s   .down
        mulu.w  #$11a,d2
        lsr.l   #8,d2
.down   move.w  d2,copy_line
        move.w  way_su,d4               ; which way it goes
        move.w  way_sv,d5
        movem.w corners,d2-d3
        tst.w   way_steep
        beq.s   .flat
        mulu.w  #$e9,d0
        lsr.l   #8,d0
        exg     d2,d3
        exg     d4,d5
        move.w  #VIEW_H,copy_n
        move.w  #VIEW_W,copy_wide
        move.w  d4,d1                   ; the next line lies on this side
        neg.w   d1
        bra.s   .placed
.flat   move.w  #VIEW_W,copy_n
        move.w  #VIEW_H,copy_wide
        move.w  d4,d1
.placed move.w  d1,copy_move
        move.w  d0,copy_pixel           ; from one of its columns to the next, * 256
        move.w  d4,copy_ahead
        move.w  d5,copy_aside
        moveq   #0,d1
        move.w  way_last,d1
        addq.w  #1,d1
        eor.w   d4,d5
        bpl.s   .same_way
        neg.l   d1
.same_way
        moveq   #0,d6
        move.w  copy_n,d6
        move.l  d6,d0
        tst.w   d4
        bpl.s   .right
        neg.l   d0
.right  moveq   #0,d7                   ; into the view, a whole line at a time
        bra.s   .low
.lower  add.l   d6,d2
        add.l   d1,d3
        sub.l   d0,d7
.low    tst.l   d2
        bmi.s   .lower
        bra.s   .high
.higher sub.l   d6,d2
        sub.l   d1,d3
        add.l   d0,d7
.high   cmp.l   d6,d2
        bge.s   .higher
        tst.w   d4
        bpl.s   .from_first
        neg.l   d2
        add.l   d6,d2
        subq.l  #1,d2
.from_first
        add.l   d2,d7
        move.l  d7,copy_i               ; which of the line's points is the picture's first
        mulu.w  way_slope,d2
        add.l   #$8000,d2
        swap    d2
        tst.w   copy_aside
        bpl.s   .aside
        neg.w   d2
.aside  sub.w   d2,d3
        move.w  d3,copy_from            ; where point 0 is, aside
        moveq   #0,d0                   ; where it begins ahead
        tst.w   d4
        bpl.s   .ahead
        move.w  copy_n,d0
        subq.w  #1,d0
.ahead  move.w  d0,copy_begin
        move.w  way_last,d0             ; how far it reaches to both sides
        moveq   #0,d1
        tst.w   copy_aside
        bpl.s   .reach
        neg.w   d0
        exg     d0,d1
.reach  move.w  d1,copy_least
        move.w  d0,copy_most
        clr.w   copy_fraction
        move.w  #1,copy_hold
        clr.l   copy_down
        bsr     .gone
        bne     .done

        moveq   #0,d0                   ; how many of the line's points 1, 2, 3 ... of its columns take, * 65536 and turned round:
        move.w  copy_pixel,d0           ; the fraction is above, so that `add` and `addx` go one on
        lsl.l   #8,d0
        moveq   #0,d1
        lea     widths,a0
        move.w  copy_mask,d2
.width  add.l   d0,d1
        move.l  d1,d3
        swap    d3
        move.l  d3,(a0)+
        dbra    d2,.width
        move.w  U_W(a4),d0              ; and a whole row
        mulu.w  copy_pixel,d0
        lsr.l   #8,d0
        addq.l  #2,d0
        move.l  d0,copy_most_points

.row    cmp.b   #$ff,(a5)               ; a line of the picture
        beq     .done
        move.l  copy_down,d0
        move.l  d0,d1
        moveq   #0,d2
        move.w  copy_line,d2
        add.l   d2,d0
        move.l  d0,copy_down
        lsr.l   #8,d0
        lsr.l   #8,d1
        sub.w   d1,d0
        move.w  d0,copy_count           ; so many of the view's
        clr.l   copy_end                ; nobody has looked at it yet

.again  tst.b   image_inside
        beq.s   .looked
        tst.l   copy_end
        bne.s   .within
        bsr     .parse
.within move.l  a5,-(sp)
        lea     runs+4,a4
        move.w  way_slope,d2
        move.w  copy_i+2,a5
        move.w  #$7fff,a6
        move.w  (a4)+,d0
        move.w  (a4)+,d3
        beq.s   .none
        cmp.l   copy_end,a4
        bhs.s   .none
        bsr     .begin
.none   move.l  (sp)+,a5
        tst.w   copy_count
        beq.s   .row
        move.w  copy_move,d0
        add.w   d0,copy_from
        bsr     .next_line
        subq.w  #1,copy_count
        bne.s   .within
        bra     .row
.looked move.w  copy_from,d0            ; is anything of this line in the view?
        move.w  d0,d1
        add.w   copy_most,d1
        bmi.s   .unseen
        add.w   copy_least,d0
        cmp.w   copy_wide,d0
        bge.s   .unseen
        move.l  copy_i,d2
        moveq   #0,d3
        move.w  copy_n,d3
        cmp.l   d3,d2
        bge.s   .unseen
        add.l   copy_most_points,d2
        bmi.s   .unseen
        tst.l   copy_end
        bne.s   .parsed
        bsr     .parse
.parsed move.l  a5,-(sp)
        bsr     .line
        move.l  (sp)+,a5
.unseen tst.w   copy_count
        beq.s   .rowed
        move.w  copy_move,d0
        add.w   d0,copy_from
        bsr     .gone
        bne.s   .done
        bsr     .next_line
        subq.w  #1,copy_count
        bne     .again
.rowed  tst.l   copy_end
        bne     .row
        moveq   #0,d0                   ; to the next one, unseen
        moveq   #-5,d1
.over   move.b  (a5)+,d0
        cmp.b   d1,d0                   ; $fb
        blo.s   .over
        beq.s   .over_two
        addq.b  #2,d0
        beq     .row                    ; $fe
        addq.b  #1,d0
        beq.s   .over_two               ; $fd
        addq.l  #1,a5
        bra.s   .over
.over_two
        addq.l  #2,a5
        bra.s   .over
.done   rts

; A row of the picture at a5: `runs` gets where the colour changes, a point of the line and the 16-bit colour from there on,
; 0 where nothing is painted.  A run also has the point that the next one begins on, as long as that does not
; paint it.  Runs that others hide are not in the list.  Uses all but a6.
.parse  lea     widths,a2
        lea     runs+4,a4
        moveq   #-1,d2                  ; where the last change is
        clr.w   -2(a4)                  ; nothing is painted from there
        move.l  copy_colours,a1
        moveq   #0,d3                   ; the place, turned round
        moveq   #0,d4                   ; added to a colour
        move.w  copy_shift,d5
        moveq   #-5,d6                  ; $fb
        move.w  copy_mask,d7
        moveq   #0,d0
        moveq   #0,d1
        bra.s   .piece
        cnop    0,16
.change move.w  d3,d2
        move.w  d3,(a4)+
        move.w  (a1,d1.w*2),(a4)+
        add.l   (a2,d0.w*4),d3
        moveq   #0,d0
        addx.l  d0,d3
.piece  move.b  (a5)+,d0
        cmp.b   d6,d0
        bhs.s   .special
        move.b  d0,d1
        lsr.b   d5,d1
        add.b   d4,d1
        and.w   d7,d0
        cmp.w   d2,d3
        bne.s   .change
        move.w  (a1,d1.w*2),-2(a4)
        add.l   (a2,d0.w*4),d3
        moveq   #0,d0
        addx.l  d0,d3
        bra.s   .piece
.special
        beq.s   .base
        cmp.b   #$fd,d0
        blo.s   .skip
        beq.s   .long
        bsr.s   .ends
        move.l  a4,copy_end
        rts
.base   move.b  (a5)+,d4                ; the lower byte is enough
        addq.l  #1,a5
        moveq   #0,d0
        bra.s   .piece
.skip   moveq   #0,d0
        move.b  (a5)+,d0
        bsr.s   .wide
        move.l  d3,a0
        add.l   d0,d3
        moveq   #0,d0
        addx.l  d0,d3
        cmp.w   a0,d3
        beq.s   .piece                  ; the next one begins on the last one's last point
        exg     a0,d3
        bsr.s   .ends
        exg     a0,d3
        bra     .piece
.long   moveq   #0,d0
        move.b  (a5)+,d0
        move.b  (a5)+,d1
        bsr.s   .wide
        cmp.w   d2,d3
        beq.s   .long_same
        move.w  d3,d2
        move.w  d3,(a4)+
        addq.l  #2,a4
.long_same
        move.w  (a1,d1.w*2),-2(a4)
        add.l   d0,d3
        moveq   #0,d0
        addx.l  d0,d3
        bra     .piece
; behind the last point of what is painted nothing is
.ends   tst.w   -2(a4)
        beq.s   .ended
        move.w  d3,d2
        addq.w  #1,d2
        move.w  d2,(a4)+
        clr.w   (a4)+
.ended  rts
; d0 + 1 columns, turned round
.wide   addq.w  #1,d0
        mulu.w  copy_pixel,d0
        lsl.l   #8,d0
        swap    d0
        rts

; Z clear if this line and all that follow are beside the view
.gone   move.w  copy_from,d0
        move.w  d0,d1
        add.w   copy_least,d0
        add.w   copy_most,d1
        tst.w   copy_move
        bmi.s   .backwards
        cmp.w   copy_wide,d0
        bge.s   .is_gone
        moveq   #0,d0
        rts
.backwards
        tst.w   d1
        bmi.s   .is_gone
        moveq   #0,d0
        rts
.is_gone
        moveq   #1,d0
        rts

; where the next line begins on its way
.next_line
        tst.w   copy_hold
        beq.s   .moving
        clr.w   copy_hold
        rts
.moving moveq   #1,d2
        move.w  way_part,d0
        add.w   d0,copy_fraction
        bcs.s   .whole
        tst.w   way_more
        bne.s   .step
        rts
.whole  tst.w   way_more
        beq.s   .step
        moveq   #2,d2
.step   move.l  copy_i,d0               ; the same point within the line
        moveq   #0,d1
        move.w  copy_n,d1
.up     tst.l   d0
        bpl.s   .not_below
        add.l   d1,d0
        bra.s   .up
.not_below
        cmp.l   d1,d0
        blt.s   .point
        sub.l   d1,d0
        bra.s   .not_below
.point  move.w  d0,d1                   ; whether the line goes aside between this point and the next one
        mulu.w  way_slope,d1
        add.l   #$8000,d1
        tst.w   way_onward
        beq.s   .to_first
        add.l   d2,copy_i
        addq.w  #1,d0
        cmp.w   copy_n,d0
        beq.s   .hold
        add.w   way_slope,d1
        bcs.s   .hold
        rts
.to_first
        sub.l   d2,copy_i
        tst.w   d0
        beq.s   .hold
        cmp.w   way_slope,d1
        blo.s   .hold
        rts
.hold   move.w  #1,copy_hold
        rts

; What `runs` has of a line, as far as it is in the view; its last point there is left out.  Uses all.
.line   move.w  way_slope,d2
        sub.l   a5,a5                   ; from this point
        move.w  copy_n,a6               ; up to this one
        subq.w  #1,a6
        move.w  copy_from,d3
        move.w  copy_wide,d1
        move.w  d3,d0
        add.w   copy_least,d0
        bmi.s   .clipped
        move.w  d3,d0
        add.w   copy_most,d0
        cmp.w   d1,d0
        blt.s   .open
.clipped
        tst.w   copy_aside
        bmi.s   .less
        move.w  d3,d0                   ; it grows: first where it is 0, then where it is `wide`
        neg.w   d0
        bsr     .point_at
        move.w  d0,a5
        move.w  d1,d0
        sub.w   d3,d0
        bsr     .point_at
        bra.s   .cut
.less   move.w  d3,d0
        sub.w   d1,d0
        addq.w  #1,d0
        bsr     .point_at
        move.w  d0,a5
        move.w  d3,d0
        addq.w  #1,d0
        bsr     .point_at
.cut    subq.w  #1,d0
        move.w  d0,a6
.open   lea     runs+4,a4
        move.l  a5,d0                   ; the points counted as in `runs`
        sub.l   copy_i,d0
        move.l  a6,d1
        sub.l   copy_i,d1
        move.w  d1,a6
        move.w  copy_i+2,a5
        cmp.w   a6,d0
        bge     .line_done
.behind move.l  copy_end,d6
        subq.l  #4,d6
.find   cmp.l   d6,a4                   ; the first that is painted there
        bhs     .line_done
        addq.l  #4,a4
        cmp.w   (a4),d0
        bge.s   .find
        move.w  -2(a4),d3
        beq.s   .find
        cmp.w   -4(a4),d0
        bge.s   .begin
        move.w  -4(a4),d0
        cmp.w   a6,d0
        bge     .line_done
; d0.w = a point, d3.w = its colour, a4 -> the next change
.begin  move.w  d0,d7
        add.w   a5,d7                   ; the line's point
        move.w  d7,d1
        mulu.w  d2,d1
        add.l   #$8000,d1
        move.l  d1,d5
        swap    d5
        tst.w   copy_aside
        bpl.s   .to_right
        neg.w   d5
.to_right
        add.w   copy_from,d5            ; aside
        tst.w   copy_ahead
        bpl.s   .forward
        neg.w   d7
.forward
        add.w   copy_begin,d7           ; ahead
        move.l  back_buffer,a0
        tst.w   way_steep
        bne     .steep
        neg.w   d5                      ; d7 = x, d5 = the line
        add.w   #VIEW_H-1,d5
        lea     lines,a3
        lea     (a3,d5.w*8),a3
        mulu.w  #LINE,d5
        add.l   d5,a0
        lea     (a0,d7.w*2),a0
        move.w  d7,d5
        move.w  #LINE,a2                ; to the next line
        moveq   #Q_BYTES,d7
        tst.w   copy_aside
        bmi.s   .downwards
        move.w  #-LINE,a2
        moveq   #-Q_BYTES,d7
.downwards
        tst.w   copy_ahead
        bmi.s   .leftwards
        move.l  a0,a1                   ; d5 = x of a1, where this stretch begins
.right_run
        move.w  (a4),d4                 ; up to where
        cmp.w   a6,d4
        ble.s   .right_all
        move.w  a6,d4
.right_all
        sub.w   d0,d4
        ble.s   .right_ends
        add.w   d4,d0
        subq.w  #1,d4
.right_point
        move.w  d3,(a0)+
        add.w   d2,d1
        dbcs    d4,.right_point
        bcs.s   .right_aside
.right_next
        addq.l  #2,a4
        move.w  (a4)+,d3
        bne.s   .right_run
        subq.l  #4,a4                   ; nothing here
.right_ends
        bsr.s   .right_noted
        cmp.w   a6,d0
        blt     .behind
.line_done
        rts
.right_aside
        bsr.s   .right_noted
        add.l   a2,a0
        move.l  a0,a1
        add.l   d7,a3
        dbra    d4,.right_point
        bra.s   .right_next
.right_noted                            ; the line a3 from d5 up to a0
        move.l  a0,d6
        sub.l   a1,d6
        beq.s   .right_none
        lsr.w   #1,d6
        add.w   d5,d6
        STRETCH
        move.w  d6,d5
.right_none
        rts

.leftwards
        addq.l  #2,a0
        move.l  a0,a1
        move.w  d5,d6                   ; d6 = x behind a1
        addq.w  #1,d6
.left_run
        move.w  (a4),d4
        cmp.w   a6,d4
        ble.s   .left_all
        move.w  a6,d4
.left_all
        sub.w   d0,d4
        ble.s   .left_ends
        add.w   d4,d0
        subq.w  #1,d4
.left_point
        move.w  d3,-(a0)
        add.w   d2,d1
        dbcs    d4,.left_point
        bcs.s   .left_aside
.left_next
        addq.l  #2,a4
        move.w  (a4)+,d3
        bne.s   .left_run
        subq.l  #4,a4
.left_ends
        bsr.s   .left_noted
        cmp.w   a6,d0
        blt     .behind
        rts
.left_aside
        bsr.s   .left_noted
        add.l   a2,a0
        move.l  a0,a1
        add.l   d7,a3
        dbra    d4,.left_point
        bra.s   .left_next
.left_noted
        move.l  a1,d5
        sub.l   a0,d5
        beq.s   .left_none
        lsr.w   #1,d5
        neg.w   d5
        add.w   d6,d5
        STRETCH
        move.w  d5,d6
.left_none
        rts

.steep  neg.w   d7                      ; d5 = x, d7 = the line
        add.w   #VIEW_H-1,d7
        lea     lines,a3
        lea     (a3,d7.w*8),a3
        mulu.w  #LINE,d7
        add.l   d7,a0
        lea     (a0,d5.w*2),a0
        move.w  #LINE,a1                ; from line to line
        move.w  #Q_BYTES,a2
        tst.w   copy_ahead
        bmi.s   .falls
        move.w  #-LINE,a1
        move.w  #-Q_BYTES,a2
.falls  move.w  copy_aside,d7           ; to the next column
.steep_run
        move.w  (a4),d4
        cmp.w   a6,d4
        ble.s   .steep_all
        move.w  a6,d4
.steep_all
        sub.w   d0,d4
        ble.s   .steep_ends
        add.w   d4,d0
        subq.w  #1,d4
.steep_point
        move.w  d3,(a0)
        cmp.w   Q_TO(a3),d5             ; most are beside those of the line before
        beq.s   .grows
        bgt.s   .another
        cmp.w   (a3),d5
        bge.s   .there
        move.w  d5,d6
        addq.w  #1,d6
        cmp.w   (a3),d6
        bne.s   .new
        move.w  d5,(a3)
.there  add.l   a1,a0
        add.l   a2,a3
        add.w   d2,d1
        bcc.s   .straight
        add.w   d7,d5
        lea     (a0,d7.w*2),a0
.straight
        dbra    d4,.steep_point
.steep_next
        addq.l  #2,a4
        move.w  (a4)+,d3
        bne.s   .steep_run
        subq.l  #4,a4
.steep_ends
        cmp.w   a6,d0
        blt     .behind
        rts
.grows  addq.w  #1,Q_TO(a3)
        bra.s   .there
.another
        move.w  d5,d6
        addq.w  #1,d6
.new    move.l  a0,-(sp)
        bsr.s   stretch_new
        move.l  (sp)+,a0
        bra.s   .there

; the first point that is at least d0.w aside, in d0.w; behind the last one if none is.  Uses d4, d5.
.point_at
        tst.w   d0
        ble.s   .at_once
        cmp.w   way_last,d0
        bgt.s   .never
        swap    d0
        clr.w   d0
        sub.l   #$8000,d0
        moveq   #0,d4
        move.w  way_slope,d4
        add.l   d4,d0
        subq.l  #1,d0
        divu.l  d4,d0
        rts
.at_once
        moveq   #0,d0
        rts
.never  move.w  copy_n,d0
        rts

; Another stretch, from d5.w up to d6.w, of the line a3, that is not beside its first.  Uses a0.
stretch_new:
        tst.w   Q_TO(a3)
        bpl.s   .painted
        move.w  d5,(a3)                 ; its first
        move.w  d6,Q_TO(a3)
        rts
.painted
        movem.l d0/a3,-(sp)
        lea     gaps,a0
        bra.s   .next
.other  lea     (a0,d0.w),a3
        cmp.w   Q_TO(a3),d5
        bgt.s   .next
        cmp.w   (a3),d6
        blt.s   .next
        cmp.w   (a3),d5
        bge.s   .from
        move.w  d5,(a3)
.from   cmp.w   Q_TO(a3),d6
        ble.s   .to
        move.w  d6,Q_TO(a3)
.to     movem.l (sp)+,d0/a3
        rts
.next   move.w  Q_NEXT(a3),d0
        bne.s   .other
        move.w  gap_free,d0
        cmp.w   #GAPS_MOST*Q_BYTES,d0
        bhs.s   .full
        move.w  d0,Q_NEXT(a3)
        lea     (a0,d0.w),a3
        move.w  d5,(a3)+
        move.w  d6,(a3)+
        clr.l   (a3)
        addq.w  #Q_BYTES,gap_free
        bra.s   .to
.full   addq.w  #1,refused              ; no room for it: what is there is not seen
        bra.s   .to
