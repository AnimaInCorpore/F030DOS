; The stars: 256 places on each of three planes through the cube round the eye, which flight.asm finds.
; Target: MC68030.  Record: flight.md#space.
;
; The original finds a star's place free if the picture shows space there or another star, and takes the old ones
; away afterwards.  Here the order is turned round, so that one test does for both, and there are two pages.

; Before a frame is drawn: a4 = the page, d0.w = which of the two: its old stars are space again
stars_clear:
        lea     stars_old,a0
        tst.w   d0
        beq.s   .first
        lea     STARS_MOST*4+4(a0),a0
.first  move.w  space_colour,d1
        move.l  (a0)+,d0
        bra.s   .next
.star   move.l  (a0)+,d2
        move.w  d1,(a4,d2.l)
.next   subq.l  #1,d0
        bpl.s   .star
        rts

; Once: a list for the DSP of the original's 256 stars, a2 = room for 258 longs
stars_begin:
        move.l  a2,-(sp)
        moveq   #1,d0                   ; Y
        move.l  d0,(a2)+
        move.l  #D_STARS,(a2)+
        lea     star_table,a0
        move.w  #256-1,d1
.star   moveq   #0,d0
        move.b  1(a0),d0                ; how bright
        swap    d0
        move.b  (a0),d0                 ; its cell, two words each
        add.w   d0,d0
        add.w   #D_ST_CELLS,d0
        move.l  d0,(a2)+
        addq.l  #2,a0
        dbra    d1,.star
        move.l  (sp)+,a2
        move.w  #256,d0
        bra     load

; DOS: 0x4D9F8; record: flight.md#space
; a4 = the page with the picture, d0.w = which of the two: the DSP says where the stars are.  Uses all.
stars:  lea     stars_old,a2
        tst.w   d0
        beq.s   .first
        lea     STARS_MOST*4+4(a2),a2
.first  lea     HOST_STATUS.w,a6
        lea     HOST_LONG.w,a5
        SEND    #DO_STARS
        moveq   #16,d0                  ; how many steps in a row
        moveq   #0,d1
        move.w  star_stride,d1
        add.w   d1,d0
        subq.w  #1,d0
        divu.w  d1,d0
        and.l   #$ffff,d0
        SEND    d0
        swap    d1
        lsl.l   #2,d1
        SEND    d1
        moveq   #0,d0
        move.b  star_light+1,d0
        swap    d0
        SEND    d0
        lea     view_axes+12,a0         ; ahead, right, down
        bsr.s   .axis
        lea     view_axes,a0
        bsr.s   .axis
        bsr.s   .axis
        move.l  a2,a0
        addq.l  #4,a2
        lea     colours_flat+$fc*2,a1
        moveq   #0,d1
        move.w  space_colour,d2
        bra.s   .next
        cnop    0,16
.star   move.w  d0,d1                   ; where
        swap    d0                      ; how bright
        add.l   d1,d1
        cmp.w   (a4,d1.l),d2
        bne.s   .dark
        move.w  (a1,d0.w*2),(a4,d1.l)
        move.l  d1,(a2)+
.dark   moveq   #0,d1
.next   btst    #0,(a6)
        beq.s   .next
        move.l  (a5),d0
        cmp.l   #$ffff00,d0             ; END
        bne.s   .star
        move.l  a2,d0                   ; how many there are now
        sub.l   a0,d0
        lsr.l   #2,d0
        subq.l  #1,d0
        move.l  d0,(a0)
        rts
.axis   moveq   #3-1,d2
.part   move.w  (a0)+,d0
        ext.l   d0
        SEND    d0
        dbra    d2,.part
        rts
