; Sines, vectors and axes, for the Tech Room and the flight alike.  Target: MC68030.
; Records: flight.md#arithmetic, #angles, #rotation.  `sines` is the original's table, 513 words.

; A product of two vectors that were multiplied into d-registers, 1.15 and held
; away from the sign: flight.md#arithmetic.  The sum is \1; its upper word stays.
        macro   HELD
        add.l   \1,\1
        bvc.s   .in\@
        bmi.s   .more\@
        move.l  #$80020000,\1
        bra.s   .in\@
.more\@ move.l  #$7ffe0000,\1
.in\@
        endm

; DOS: 0x5BBE0; record: flight.md#angles
; d0.w = angle: half a turn of the sine, 0 to 0xFFFF, in d0.w.  Uses d1, a0.
arch:   move.l  d3,-(sp)
        move.w  d0,d1
        lsr.w   #6,d1
        and.w   #$1ff,d1
        lea     sines,a0
        lea     (a0,d1.w*2),a0
        move.w  (a0)+,d1
        move.w  (a0),d3
        and.w   #$3f,d0                 ; between two entries
        lsl.w   #8,d0
        lsl.w   #2,d0
        sub.w   d1,d3
        bmi.s   .falls
        mulu.w  d3,d0
        swap    d0
        add.w   d1,d0
        move.l  (sp)+,d3
        rts
.falls  neg.w   d3
        mulu.w  d3,d0
        swap    d0
        neg.w   d0
        add.w   d1,d0
        move.l  (sp)+,d3
        rts

; DOS: 0x5BBE8, 0x5BC58; record: flight.md#angles
; d0.w = angle; returns 1.15 in d0.w.  Uses d1-d2, a0.
cosine: add.w   #$4000,d0
sine:   move.w  d0,d2
        bsr.s   arch
        move.w  d0,d1
        lsr.w   #1,d0
        or.w    #$fffe,d1
        and.w   d1,d0
        tst.w   d2
        bpl.s   .done
        neg.w   d0
.done   rts

; DOS: 0x263AC; record: flight.md#rotation
; d0.w, d1.w = the two angles; right, front and up go to a2, which is kept.
heading:
        movem.l d3-d7,-(sp)
        move.w  d0,d7
        move.w  d1,d6
        neg.w   d6
        move.w  d6,d0
        bsr     cosine
        move.w  d0,d3                   ; c1
        move.w  d6,d0
        bsr     sine
        move.w  d0,d4                   ; s1
        move.w  #$c000,d0
        sub.w   d7,d0
        move.w  d0,d7
        bsr     cosine
        move.w  d0,d5                   ; c2
        move.w  d7,d0
        bsr     sine                    ; s2 in d0
        move.w  d3,(a2)
        move.w  d4,2(a2)
        clr.w   4(a2)
        move.w  d4,d1
        neg.w   d1
        muls.w  d5,d1
        add.l   d1,d1
        swap    d1
        move.w  d1,6(a2)
        move.w  d3,d1
        muls.w  d5,d1
        add.l   d1,d1
        swap    d1
        move.w  d1,8(a2)
        move.w  d0,10(a2)
        muls.w  d0,d4
        add.l   d4,d4
        swap    d4
        neg.w   d4
        move.w  d4,12(a2)
        neg.w   d3
        muls.w  d0,d3
        add.l   d3,d3
        swap    d3
        neg.w   d3
        move.w  d3,14(a2)
        neg.w   d5
        move.w  d5,16(a2)
        movem.l (sp)+,d3-d7
        rts

; DOS: inline everywhere; record: flight.md#arithmetic
; a0, a1 = two vectors of words; returns their product in d0.w.
dot:    move.w  (a0)+,d0
        muls.w  (a1)+,d0
        move.w  (a0)+,d1
        muls.w  (a1)+,d1
        add.l   d1,d0
        move.w  (a0)+,d1
        muls.w  (a1)+,d1
        add.l   d1,d0
        HELD    d0
        swap    d0
        rts
