; The colours: 768 bytes a palette, six bits a channel, as the game has them.
; Target: MC68030.  Record: film.md#palettes, #transitions

palette_copy:                           ; a0 -> a1
        moveq   #COLOURS/16-1,d0
.copy   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d0,.copy
        rts

; DOS: 0x97B00 ff. and 0x9A270; record: film.md#palettes
; a0 = a PLTT record, a1 = the palette that it goes into
palette_load:
        moveq   #0,d0
        moveq   #0,d1
        move.b  (a0)+,d0
        move.b  (a0)+,d1
        sub.w   d0,d1                   ; colours less one
        lea     (a1,d0.w*2),a1
        add.w   d0,a1
.entry  moveq   #2,d2
.channel
        move.b  (a0)+,d0
        lsr.b   #2,d0
        move.b  d0,(a1)+
        dbra    d2,.channel
        dbra    d1,.entry
        rts

; DOS: 0xA7D00, 0x9F9F8, 0x9FA94, 0x9FB60; record: film.md#transitions
; A crossfade of the colours under a plain picture goes on over the following
; film frames; anything else runs inside this one.
transition:
        move.w  #16,image_steps         ; type 2, the only one that is proven
        clr.w   image_n
        move.w  #16,colour_steps
        clr.w   colour_n
        move.w  asked_colour,d0
        move.w  d0,colour_type
        cmp.w   #5,d0
        sne     image_inside
        rts

; DOS: 0x9FB94; record: film.md#transitions
; One step of a change of colours in `current`; returns whether what the
; display has to show, `dac`, is changed by it.
colour_step:
        movem.l d3-d4/a3,-(sp)
        moveq   #0,d0
        move.w  colour_type,d1
        beq     .done
        move.w  colour_n,d0
        move.w  colour_steps,d2
        cmp.w   #5,d1
        beq.s   .cross
        move.w  d2,d3
        lsr.w   #1,d3
        cmp.w   #1,d1
        beq.s   .instant
        lea     old,a0                  ; 2: to black, and from black
        lea     black,a1
        cmp.w   d3,d0
        blt.s   .half
        move.l  a1,a0
        lea     target,a1
        sub.w   d3,d0
        sub.w   d3,d2
        move.w  d2,d3
.half   move.w  d3,d2
        bra.s   .mix
.instant
        cmp.w   d3,d0
        bne.s   .after
        lea     target,a0
        lea     current,a1
        bsr     palette_copy
        bra.s   .after
.cross  lea     old,a0
        lea     target,a1
.mix    ext.l   d0                      ; 0x9A7A0, 0x9A904, 0x9AA3C
        lsl.l   #8,d0
        divu.w  d2,d0
        bne.s   .level
        moveq   #1,d0
.level  lea     current,a2
        move.w  #COLOURS-1,d4
.channel
        moveq   #0,d1
        moveq   #0,d2
        move.b  (a0)+,d1
        move.b  (a1)+,d2
        sub.w   d1,d2
        beq.s   .same
        muls.w  d0,d2
        bpl.s   .up
        add.w   #255,d2                 ; round to zero
.up     asr.w   #8,d2
        add.w   d2,d1
.same   move.b  d1,(a2)+
        dbra    d4,.channel
.after  move.w  colour_n,d0
        addq.w  #1,d0
        move.w  d0,colour_n
        cmp.w   colour_steps,d0
        bls.s   .goes_on
        clr.w   colour_type
.goes_on
        lea     current,a0
        lea     dac,a1
        move.w  #COLOURS/4-1,d1
        moveq   #0,d0
.compare
        move.l  (a0)+,d2
        cmp.l   (a1)+,d2
        beq.s   .next
        move.l  d2,-4(a1)
        moveq   #1,d0
.next   dbra    d1,.compare
.done   movem.l (sp)+,d3-d4/a3
        rts
