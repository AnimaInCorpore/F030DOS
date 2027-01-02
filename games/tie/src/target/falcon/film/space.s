; What is behind everything in the flight's view: planets and galaxies on the sides of a
; cube round the eye, and 768 stars.
; Target: MC68030.  Record: analysis/functions/flight.md#space, reference:
; browser/tie-flight.js.  a5, a6 and the FL_ names as in flight.s.

; DOS: 0x11C90; record: flight.md#space
; `sky`: places on a cube round the eye, 16 steps along each axis; then the planets.
fl_sky:
        movem.l d3-d7/a2-a4,-(sp)
        lea     FL_FAR1(a6),a0          ; i * the axis / 32
        lea     FL_VX(a6),a2
        moveq   #3-1,d7
.axis   moveq   #0,d3
        moveq   #0,d4
        moveq   #0,d5
        moveq   #16-1,d6
.step   move.l  d3,d0
        asr.l   #5,d0
        move.w  d0,(a0)+
        move.l  d4,d0
        asr.l   #5,d0
        move.w  d0,(a0)+
        move.l  d5,d0
        asr.l   #5,d0
        move.w  d0,(a0)+
        move.w  (a2),d0
        ext.l   d0
        add.l   d0,d3
        move.w  FL_VY-FL_VX(a2),d0
        ext.l   d0
        add.l   d0,d4
        move.w  FL_VZ-FL_VX(a2),d0
        ext.l   d0
        add.l   d0,d5
        dbra    d6,.step
        addq.l  #2,a2
        dbra    d7,.axis
        ifd     GAME
        tst.l   snd_list_at             ; the DSP does not know yet that it is to find them
        bne.s   .later
        endc
        bsr     fl_stars_take
.later
        tst.b   RG-1-$eb775(a5)
        beq.s   .none
        moveq   #0,d7                   ; the planet's number
        bsr     .roll
        move.w  d0,d6
        lea     dosr-$c1774,a0
        lea     FL_FAR1(a6),a2
        lea     FL_FAR3(a6),a3
        moveq   #1,d5
        bsr     .side
        lea     FL_VX+2(a6),a1
        bsr     .roll_of
        move.w  d0,d3
        exg     d3,d6
        lea     dosr-$c177c,a0
        lea     FL_FAR2(a6),a2
        lea     FL_FAR3(a6),a3
        moveq   #0,d5
        bsr     .side
        move.w  d3,d6
        lea     dosr-$c1778,a0
        lea     FL_FAR2(a6),a2
        lea     FL_FAR1(a6),a3
        moveq   #2,d5
        bsr     .side
.none   movem.l (sp)+,d3-d7/a2-a4
        rts
.roll   lea     FL_VX(a6),a1            ; - atan(VY[n], VX[n])
.roll_of
        move.w  FL_VY-FL_VX(a1),d0
        ext.l   d0
        move.w  (a1),d1
        ext.l   d1
        bsr     fl_atan
        neg.w   d0
        rts
; A side of the cube: a0 = how many are on it and on the one opposite, a2, a3 = the
; axes along it, d5 = the third one, d6.w = the angle
.side   movem.l d3-d5,-(sp)
        lea     FL_VX(a6),a4
        lea     (a4,d5.w*2),a4
        move.w  -2(a0),d3                 ; n
        move.w  -2-2(a0),d4                ; m
        move.w  d7,d5
        add.w   d3,d7
        tst.w   FL_VZ-FL_VX(a4)
        bpl.s   .front
        move.w  d7,d5                   ; those of the opposite side
        move.w  d4,d3
.front  add.w   d4,d7
        bra.s   .test
.planet move.w  d5,d0
        bsr.s   fl_planet
        addq.w  #1,d5
.test   dbra    d3,.planet
        movem.l (sp)+,d3-d5
        rts

; DOS: 0x125D4, 0x1BB70; record: flight.md#space
; `planet`: d0.w = its number, a2, a3 = the axes along its side, a4 = the third one,
; d6.w = its angle.
fl_planet:
        movem.l d3-d5/a2-a4,-(sp)
        move.w  d0,d5
        lea     dosr-$c1734-1,a0
        move.w  d5,d1
        neg.w   d1
        moveq   #0,d0
        move.b  (a0,d1.w),d0            ; how many steps along each axis, bit 3: back
        moveq   #7,d3
        and.w   d0,d3
        mulu.w  #6,d3
        add.l   d3,a2
        moveq   #$70,d3
        and.w   d0,d3
        lsr.w   #4,d3
        mulu.w  #6,d3
        add.l   d3,a3
        move.w  FL_VZ-FL_VX(a4),d4
        lea     FL_T(a6),a1
        moveq   #3-1,d3
.axis   move.w  (a4),d1                 ; and a quarter of the third axis
        addq.l  #6,a4
        asr.w   #2,d1
        tst.w   d4
        bpl.s   .front
        neg.w   d1
.front  move.w  (a2)+,d2
        btst    #3,d0
        beq.s   .one
        neg.w   d2
.one    add.w   d2,d1
        move.w  (a3)+,d2
        btst    #7,d0
        beq.s   .two
        neg.w   d2
.two    add.w   d2,d1
        ext.l   d1
        move.l  d1,(a1)+
        dbra    d3,.axis
        tst.l   d1
        bmi     .none
        move.l  FL_T(a6),d0
        bpl.s   .x
        neg.l   d0
.x      cmp.l   d1,d0
        bgt     .none
        move.l  FL_T+4(a6),d0
        bpl.s   .y
        neg.l   d0
.y      cmp.l   d1,d0
        bgt.s   .none
        move.l  FL_T(a6),d0
        bsr     fl_divide
        add.w   FL_CX(a6),d0
        move.w  d0,d3
        move.l  FL_T+4(a6),d0
        move.l  FL_T+8(a6),d1
        bsr     fl_divide
        add.w   FL_CY(a6),d0
        move.w  FL_HEIGHT(a6),d4
        sub.w   d0,d4
        move.l  #$100000,FL_W+8(a6)
        lea     dosr-$c16f4-1,a0
        move.w  d5,d1
        neg.w   d1
        moveq   #0,d0
        move.b  (a0,d1.w),d0
        moveq   #0,d2
        bsr     fl_picture_at
        move.w  d3,d0
        move.w  d4,d1
        move.w  #$100,d2
        move.w  d6,d3
        bsr     fl_image
.none   movem.l (sp)+,d3-d5/a2-a4
        rts

STAR_PLACES     equ     256             ; on each of the three planes the same ones
STARS_MOST      equ     3*STAR_PLACES
        ifeq    WIDTH-640
STAR_X          equ     $3ff            ; the bits of an x; those of a y are one less
        else
STAR_X          equ     $1ff
        endc

; DOS: 0x4D9F8; record: flight.md#space
; `stars`, its first half: the DSP finds where they are (`stars` in flight.asm) before it
; has anything else to do for the picture.
fl_stars_ask:
        lea     fl_words,a0
        lea     FL_VX(a6),a1
        moveq   #3-1,d1
.axis   move.w  FL_VZ-FL_VX(a1),d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,(a0)+
        move.w  (a1),d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,(a0)+
        move.w  FL_VY-FL_VX(a1),d0
        ext.l   d0
        lsl.l   #8,d0
        move.l  d0,(a0)+
        addq.l  #2,a1
        dbra    d1,.axis
        move.l  FL_HALF(a6),(a0)+
        moveq   #0,d0
        move.b  RG-1-$eb74b(a5),d0
        swap    d0
        move.l  d0,(a0)+
        moveq   #0,d1
        move.w  dosr-2-$c7a00,d1
        move.w  d1,d0
        mulu.w  #3,d0
        subq.l  #2,d0
        move.l  d0,(a0)+
        moveq   #15,d0
        add.w   d1,d0
        divu.w  d1,d0
        and.l   #$ffff,d0
        move.l  d0,(a0)+
        lea     fl_words-4,a0
        moveq   #FC_STARS,d0
        move.l  d0,(a0)
        moveq   #14,d0
        bsr     fl_send
        st      FL_STARS_DUE(a6)        ; not before: `fl_room` would wait for them
        ifd     GAME
        move.l  snd_list_at,snd_stars_at
        endc
        rts

; What it has found, to fl_stars: 2^16 y + 2^12 * colour from $fc on + x.  It waits until
; it is taken, and must not be asked for anything before.
fl_stars_take:
        tst.b   FL_STARS_DUE(a6)
        beq.s   .none
        sf      FL_STARS_DUE(a6)
        move.l  a2,-(sp)
        lea     fl_stars,a2
        move.w  FL_STUCK(a6),d0         ; a star that does not go out
        beq.s   .free
        subq.w  #1,d0
        ext.l   d0
        lsl.l   #8,d0
        lsl.l   #4,d0
        move.l  d0,(a2)+
.free   tst.w   FL_ASKED(a6)            ; pings from before
        beq.s   .found
        subq.w  #1,FL_ASKED(a6)
        bsr     fl_answer
        bra.s   .free
.found  bsr     fl_answer
        lea     HOST_STATUS.w,a0
        lea     HOST_LONG.w,a1
        bra.s   .next
.star   btst    #0,(a0)
        beq.s   .star
        ifeq    WIDTH-640
        move.l  (a1),d1                 ; 2^14 y there
        lsl.l   #2,d1
        lsr.w   #2,d1
        move.l  d1,(a2)+
        else
        move.l  (a1),(a2)+
        endc
.next   dbra    d0,.star
        move.l  a2,FL_STARS_AT(a6)
        move.l  (sp)+,a2
.none   rts
