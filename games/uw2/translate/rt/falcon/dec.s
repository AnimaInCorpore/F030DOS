; The register decoder's busy half for the Falcon build.  Goes into F030OPL2's decoder (translate/opl.py)
; in place of its flush, updates and emission: the same events in the same order, which translate/pc/dec.c
; checks.  It visits marked operators only, reckons vibrato and rates only when what they come from has
; changed, and compares with the shadow before it calls anything.
; Target artefact: no DOS counterpart.
;
; Within: a6 the decoder, d5 the operator, a0 its registers, a1 its channel's, a2 its shadow words,
; d4 the marked operators not yet done.  An event takes d0 d2 a3.
;WRITE
; In: d0.l = frame, d1.w = register, d2.b = value.  Changes d0-d2 d6-d7 a0-a1.
opl_dec_write
        movem.l d3-d5/a2-a3/a6,-(sp)
        lea     dec,a6
        moveq   #0,d3
        move.b  d1,d3                   ; register
        lea     S_IMAGE(a6),a0
        add.w   d3,a0
        cmp.b   (a0),d2                 ; what it holds: nothing changes
        beq.s   .out
        move.b  d2,(a0)
        cmp.l   S_BLOCK(a6),d0
        beq.s   .same
        bsr     flush
        move.l  d0,S_BLOCK(a6)
.same   moveq   #0,d4
        move.b  d2,d4                   ; value
        moveq   #$1f,d0
        and.w   d3,d0
        move.b  slot_of(pc,d0.w),d5     ; the operator, or -1
        ext.w   d5
        move.w  d3,d0
        lsr.w   #4,d0
        move.w  .cases(pc,d0.w*2),d0
        jsr     .cases(pc,d0.w)
.out    movem.l (sp)+,d3-d5/a2-a3/a6
        rts
.cases  dc.w    w_00-.cases,w_none-.cases,w_20-.cases,w_20-.cases,w_40-.cases,w_40-.cases,w_60-.cases,w_60-.cases
        dc.w    w_80-.cases,w_80-.cases,w_a0-.cases,w_b0-.cases,w_c0-.cases,w_none-.cases,w_e0-.cases,w_e0-.cases
slot_of dc.b    0,2,4,1,3,5,-1,-1,6,8,10,7,9,11,-1,-1
        dc.b    12,14,16,13,15,17,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1
;FLUSH
; Every marked word, operator by operator.  Keeps d0-d3 a0
flush
        move.l  S_DIRTYINC(a6),d4
        or.l    S_DIRTYENV(a6),d4
        or.l    S_DIRTYSLOT(a6),d4
        bne.s   .some
        rts
.some   movem.l d0-d3/a0,-(sp)
        moveq   #0,d5
.next   lsr.l   #1,d4
        bcs.s   .this
        beq     .done
        addq.w  #1,d5
        bra.s   .next
.this   lea     S_SLOT(a6,d5.w*8),a0
        lea     (a0,d5.w*4),a0          ; * SL_SIZE
        move.w  d5,d0
        lsr.w   #1,d0
        lea     (a6,d0.w*4),a1
        add.w   d0,d0
        add.w   d0,a1                   ; * CR_SIZE
        lea     S_CHAN(a1),a1
        move.w  d5,d0
        lsl.w   #7,d0
        lea     S_SHOP(a6),a2
        add.w   d0,a2
        move.l  S_DIRTYINC(a6),d0
        btst    d5,d0
        beq.s   .rates
        move.l  CR_FNUM(a1),d0          ; F-number and octave
        move.b  SL_MULT(a0),d0
        tst.b   S_VIBSHIFT(a6)
        beq.s   .deep
        bset    #7,d0
.deep   cmp.l   K_INC*4(a2),d0
        beq.s   .rates
        move.l  d0,K_INC*4(a2)
        bsr     increments
.rates  move.l  S_DIRTYENV(a6),d0
        btst    d5,d0
        beq.s   .slot
        bsr     envelope
.slot   move.l  S_DIRTYSLOT(a6),d0
        btst    d5,d0
        beq.s   .step
        bsr     slot
.step   addq.w  #1,d5
        bra     .next
.done   clr.l   S_DIRTYINC(a6)
        clr.l   S_DIRTYENV(a6)
        clr.l   S_DIRTYSLOT(a6)
        movem.l (sp)+,d0-d3/a0
        rts

; EMIT word of the record: d1.l, if the DSP has another
EMIT    macro
        cmp.l   (\1)*4(a2),d1
        beq.s   .e\@
        move.l  d1,(\1)*4(a2)
        move.w  #OP_BASE+\1,d0
        bsr     emit_slot
.e\@
        endm

; The step a sample, and what vibrato adds to it: at half and at full depth, up and down
increments
        move.l  d4,-(sp)
        moveq   #0,d6
        move.w  CR_FNUM(a1),d6
        moveq   #0,d3
        move.b  CR_BLOCK(a1),d3
        moveq   #0,d4
        move.b  SL_MULT(a0),d4
        move.b  multiples(pc,d4.w),d4
        move.l  d6,d0
        bsr     increment
        move.l  d0,d7
        move.l  d0,d1
        EMIT    OP_INCBASE
        moveq   #7,d2                   ; the F-number's upper three bits
        move.w  d6,d0
        lsr.w   #7,d0
        and.w   d0,d2
        tst.b   S_VIBSHIFT(a6)
        beq.s   .full
        lsr.w   #1,d2
.full   move.l  d2,-(sp)
        lsr.w   #1,d2                   ; half of it
        move.l  d2,-(sp)
        move.l  d6,d0
        add.l   d2,d0
        bsr.s   .delta
        EMIT    OP_VIBDELTA+1
        move.l  d6,d0
        move.l  4(sp),d2
        add.l   d2,d0
        bsr.s   .delta
        EMIT    OP_VIBDELTA+2
        move.l  d6,d0
        move.l  (sp)+,d2
        sub.l   d2,d0
        bsr.s   .delta
        EMIT    OP_VIBDELTA+3
        move.l  d6,d0
        move.l  (sp)+,d2
        sub.l   d2,d0
        bsr.s   .delta
        EMIT    OP_VIBDELTA+4
        move.l  (sp)+,d4
        rts
.delta  moveq   #0,d1
        tst.w   d2
        beq.s   .none
        bsr.s   increment
        sub.l   d7,d0
        lsl.l   #8,d0
        asr.l   #8,d0
        move.l  d0,d1
.none   rts

; d0.l = F-number, d3 = octave, d4 = multiple -> d0.l; changes d1
increment
        lsl.l   d3,d0
        lsr.l   #1,d0
        mulu.l  d4,d0
        lsr.l   #1,d0
        and.l   #$7ffff,d0
        btst    #18,d0
        bne.s   .under
        move.l  d0,d1
        mulu.l  #INC_LO,d1
        clr.w   d1
        swap    d1
        lsl.l   #4,d0                   ; * INC_HI
        add.l   d1,d0
        rts
.under  sub.l   #$80000,d0              ; aliased: runs backwards
        neg.l   d0
        move.l  d0,d1
        mulu.l  #INC_LO,d1
        add.l   #$ffff,d1
        clr.w   d1
        swap    d1
        lsl.l   #4,d0
        add.l   d1,d0
        neg.l   d0
        rts
multiples
        dc.b    1,2,4,6,8,10,12,14,16,18,20,20,24,24,30,30

; The level with the keyboard's scaling, and the four rates
envelope
        moveq   #0,d1
        moveq   #0,d3
        move.b  CR_BLOCK(a1),d3
        moveq   #0,d2
        move.b  SL_KSL(a0),d2
        beq.s   .plain
        move.w  CR_FNUM(a1),d0
        lsr.w   #6,d0
        move.b  scaling(pc,d0.w),d1
        lsl.w   #2,d1
        moveq   #8,d0
        sub.w   d3,d0
        lsl.w   #5,d0
        sub.w   d0,d1
        bpl.s   .above
        moveq   #0,d1
.above  move.b  shifts(pc,d2.w),d2
        lsr.w   d2,d1
.plain  moveq   #0,d0
        move.b  SL_TL(a0),d0
        add.w   d0,d0
        add.w   d0,d0
        add.w   d0,d1
        moveq   #ENV_SHIFT,d0
        lsl.l   d0,d1
        EMIT    OP_TLKSL
        tst.b   SL_KSR(a0)
        bne.s   .fine
        lsr.w   #1,d3                   ; the octave alone
        bra.s   .key
.fine   moveq   #9,d1
        sub.b   S_NTS(a6),d1
        move.w  CR_FNUM(a1),d0
        lsr.w   d1,d0
        and.w   #1,d0
        add.w   d3,d3
        or.w    d0,d3
.key    move.l  d3,d1
        ror.l   #4,d1
        or.l    SL_AR(a0),d1            ; attack, decay, -, release
        tst.b   SL_TYPE(a0)
        beq.s   .falls
        bset    #20,d1
.falls  cmp.l   K_RATE*4(a2),d1
        beq.s   .out
        move.l  d1,K_RATE*4(a2)
        moveq   #0,d1
        move.b  SL_AR(a0),d1
        bsr.s   rate
        EMIT    OP_RATE_A
        moveq   #0,d1
        move.b  SL_DR(a0),d1
        bsr.s   rate
        EMIT    OP_RATE_D
        moveq   #0,d1
        tst.b   SL_TYPE(a0)
        bne.s   .holds
        move.b  SL_RR(a0),d1
        bsr.s   rate
.holds  EMIT    OP_RATE_S
        moveq   #0,d1
        move.b  SL_RR(a0),d1
        bsr.s   rate
        EMIT    OP_RATE_R
.out    rts
; d1.l = 0-15, d3 = the key's part -> 0-63
rate    tst.w   d1
        beq.s   .never
        add.w   d1,d1
        add.w   d1,d1
        add.w   d3,d1
        cmp.w   #64,d1
        bcs.s   .never
        and.w   #3,d1
        add.w   #60,d1
.never  rts
scaling dc.b    0,32,40,45,48,51,53,55,56,58,59,60,61,62,63,64
shifts  dc.b    8,1,2,0

; Sustain level, flags, wave form, key strokes
slot
        moveq   #0,d1
        move.b  SL_SL(a0),d1
        cmp.b   #15,d1
        bne.s   .level
        moveq   #31,d1
.level  moveq   #4+ENV_SHIFT,d0
        lsl.l   d0,d1
        EMIT    OP_SL
        moveq   #0,d1
        tst.b   S_KEY(a6,d5.w)
        beq.s   .up
        moveq   #1,d1
.up     tst.b   SL_TREMOLO(a0)
        beq.s   .steady
        addq.w  #2,d1
.steady tst.b   SL_VIBRATO(a0)
        beq.s   .straight
        addq.w  #4,d1
.straight
        EMIT    OP_FLAGS
        moveq   #0,d1
        tst.b   S_WFGATE(a6)
        beq.s   .wave
        tst.b   S_WFENABLE(a6)
        beq.s   .sine
.wave   move.b  SL_WF(a0),d1
.sine   moveq   #10,d0
        lsl.w   d0,d1
        add.w   #WAVE_BASE,d1
        EMIT    OP_WFBASE
        move.l  S_TRIGGER(a6,d5.w*4),d1
        EMIT    OP_TRIG
        rts
;EMIT
emit_slot
        move.w  d5,d2
        lsl.w   #5,d2                   ; * OP_STRIDE
        add.w   d2,d0
; One event at the present frame: address d0.w, value d1.l.  Changes d2 a3
emit_raw
        move.l  opl_dec_count,d2
        cmp.l   #MAX_EVENTS,d2
        bcc.s   .full
        addq.l  #1,opl_dec_count
        add.w   d2,d2
        add.w   d2,d2
        lea     opl_dec_events,a3
        add.w   d2,a3
        lea     (a3,d2.w*2),a3          ; * EV_SIZE
        move.l  S_BLOCK(a6),(a3)+
        move.w  d0,(a3)+
        clr.w   (a3)+
        move.l  d1,(a3)
        rts
.full   move.w  #1,opl_dec_overflow
        rts
;END
