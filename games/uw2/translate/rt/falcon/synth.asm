; The synthesiser's channels in one pass: each operator's envelope, gain and step, and its samples at once.
; Goes into F030OPL2's kernel (translate/dsp.py) in place of its stages, loaders and modes, whose results
; these are to the last bit; what is rare stays F030OPL2's op_boundary and op_inside.
; Target: DSP56001 at 32 MHz with the Falcon's 32K words, zero wait states.
;
; Through a pass: r1 the record, r3 the channel's history (X the newer product, Y the older), n1 = 24 from
; WFBASE to the next record's TRIG, n2 = DECAY_TABLE, n5 = STATE_RELEASE, which is also the way from a
; channel's FBMUL to the next one's CONN, n7 = 12 from TRIG to the release rate.
; An operator ready to sound: a, y0 = its gain (x0 for a carrier with a modulator), x1 = its step, b = its phase, r0 = its wave, r7 -> PHASE,
; r1 -> the next record's TRIG.  A phase counts modulo 1024 only: what is above is never looked at.
;EQU
GAINS           equ     GAIN_RING       ; Y internal: a modulator's gain back into itself and onward
OP_NEXT         equ     OP_STRIDE+OPR_TRIG-OPR_WFBASE
sy_none         equ     HIST_BASE+17    ; a channel we have not got
;START
        move    #>$3ff,a
        move    a1,x:<k_3ff
        move    #>GAIN_TABLE,a          ; $200: a word times it is >> 14, and the table lies there
        move    a1,x:<k_200
;HOT
; An operator whose key is up, without tremolo and vibrato and with nothing new from the host: the usual
; one.  The others go to `slow` and come back to the end of this.  One silent already takes its step
; here too: it stays silent, and nothing else of it is heard.  28 cycles.
op_usual macro  at,slow,silent,gain
        move    r1,r7
        move    x:(r1)+,a               ; TRIG
        move    x:(r1)+,b               ; TRIGSEEN
        sub     b,a       x:(r1)+,x0    ; FLAGS; -> SL
        or      x0,a      (r1)+         ; -> STATE
at:     jne     <slow
        move    n5,x:(r1)+              ; released; -> ENV
        move    x:(r7+n7),r2            ; the rate
        move    x:(r1),b                ; ENV
        move    l:(r2+n2),x             ; x1 = the step, x0 = its lead
        add     x1,b      x:<k_200,y1
        add     x0,b      b,x:(r1)+     ; ENV; b = the attenuation the block plays
        move    x:(r1)+,x0              ; TLKSL
        add     x0,b      x:(r1)+,x1    ; INCBASE
        tfr     y1,b      b,x0          ; limited: full attenuation
        mac     x0,y1,b   x:(r1)+n1,r0  ; b1 = the gain's place; WFBASE; -> the next record's TRIG
        move    b1,r2
        move    (r7)-                   ; -> PHASE
        move    l:(r7),b10
        move    x:(r2),a                ; GAIN
        tst     a         a,gain
        jeq     <silent
        endm

; A self-modulated operator, into the modulation ring: y:GAINS its gains, r5 there.  A sample's place is
; its phase and the last two products; b carries the phase and the older of them.  9 cycles a sample.
op_feedback macro done
        move    l:(r3),y                ; y1 = the newer product, y0 = the older
        add     y0,b      y1,x0
        add     x0,b      x0,y:(r3)
        tfr     b,a       x:<k_3ff,y1
        do      x:<span_frames,done
        and     y1,a
        mac     x1,y1,b   a1,n0
        sub     y0,b      y:(r5)+,y0
        move    y:(r0+n0),x0
        mpy     x0,y0,a   y:(r5)-,y0
        mpy     x0,y0,a   a,x0          y:(r3),y0
        add     x0,b      x0,y:(r3)
        tfr     b,a       a,x:(r2)+
done:
        sub     x0,b      x0,x:(r3)
        sub     y0,b      y0,y:(r3)
        move    b10,l:(r7)
        endm

; An unmodulated operator accumulating into the mix ring, y0 = its gain.  5 cycles a sample; leaves b,
; the phase, one step ahead
op_alone macro  done
        move    x:<k_3ff,y1
        and     y1,b      #<MIX_RING,r5
        move    b1,n0
        mac     x1,y1,b
        do      x:<span_frames,done
        and     y1,b      y:(r0+n0),x0
        move    y:(r5),a
        mac     x0,y0,a   b1,n0
        mac     x1,y1,b   a,y:(r5)+
done:
        endm

synth_channels:
        move    #>OP_BASE+OPR_TRIG,r1
        move    #<HIST_BASE,r3
        move    #>CH_BASE+CHR_CONN,a
        move    a1,x:<render_ch
        move    #<OP_NEXT,n1
        move    #>DECAY_TABLE,n2
        move    #<STATE_RELEASE,n5
        move    #<OPR_RATE_A+3-OPR_TRIG,n7
        do      x:<channel_count,sy_done
; ---- the modulator
        op_usual sy_at_mod,sy_slow_mod,sy_silent_mod,y0
sy_mod:
        move    x:<render_ch,r5
        move    #<MOD_RING,r2
        move    x:(r5)+,a               ; CONN
        tst     a         x:(r5)+n5,x0  ; FBMUL; -> the next channel's CONN
        jne     sy_add
        tfr     x0,a      r5,x:<render_ch
        tst     a         #<GAINS,r5
        jeq     <sy_plain
        mpy     x0,y0,a   #<1,x0
        mpy     x0,y0,a   a,y:(r5)+     ; back into itself: gain * 2^(fb - 16)
        move    a,y:(r5)-               ; onward: gain >> 7
        op_feedback sy_fb_done
; ---- the carrier it modulates: 7 cycles a sample
sy_carrier:
        op_usual sy_at_car,sy_slow_car,sy_silent_car,x0
sy_car:
        move    #<MOD_RING,r2
        move    x:<k_3ff,y1
        move    x:(r2)+,a
        add     b,a       #<MIX_RING,r5
        and     y1,a
        mac     x1,y1,b   a1,n0
        move    x:(r2)+,a
        do      x:<span_frames,sy_serial_done
        add     b,a
        and     y1,a      y:(r0+n0),y0
        mac     x1,y1,b   a1,n0
        move    y:(r5),a
        mac     x0,y0,a
        move    x:(r2)+,a a,y:(r5)+
sy_serial_done:
sy_ahead:                               ; the phase is one step too far
        mac     -x1,y1,b
sy_next:                                ; the channel is done but for its carrier's phase
        move    (r3)+
        move    b10,l:(r7)
sy_done:
        rts

; An unmodulated operator into the modulation ring: 4 cycles a sample
sy_plain:
        move    #<1,x0
        mpy     x0,y0,a
        move    a,y0                    ; gain >> 7
        move    x:<k_3ff,y1
        and     y1,b
        move    b1,n0
        mac     x1,y1,b
        do      x:<span_frames,sy_plain_done
        and     y1,b      y:(r0+n0),x0
        mpy     x0,y0,a   b1,n0
        mac     x1,y1,b   a,x:(r2)+
sy_plain_done:
        mac     -x1,y1,b
        move    b10,l:(r7)
        jmp     <sy_carrier

; A silent modulator: its phase goes on, its products are forgotten, and the carrier sounds alone
sy_silent_mod:
        move    x:<render_ch,r5
        move    x:<silent_step,y0
        mac     x1,y0,b   (r5)+n5
        move    x:<k_3ff,y1
        and     y1,b      (r5)+
        clr     a         r5,x:<render_ch
        move    b10,l:(r7)
        move    a10,l:(r3)
sy_unmodulated:
        op_usual sy_at_alone,sy_slow_alone,sy_silent,y0
sy_alone:
        op_alone sy_alone_done
        jmp     <sy_ahead

; Silent carriers.  The products of a modulator that has none back are forgotten with the carrier it modulates
sy_silent_car:
        move    x:<render_ch,r5
        nop
        move    (r5)-n5
        move    x:(r5),a                ; FBMUL
        tst     a
        jne     <sy_silent
        move    a10,l:(r3)
sy_silent:
        move    x:<silent_step,y0
        move    x:<k_3ff,y1
        mac     x1,y0,b
        and     y1,b
        jmp     <sy_next
;EMIT
; The mix ring, and this block's PCM if there is any, doubled and limited, as stereo into the SSI ring:
; 4 cycles a sample, or 3
emit_block_stream:
        move    x:<out_pointer,r2
        move    #<MIX_RING,r5
        move    x:<master_gain,y0
        move    x:<pcm_present,a
        tst     a         y:(r5)+,y1
        jeq     <ebm_silent
        move    x:<pcm_read,r1
        mpyr    y0,y1,a   y:(r5)+,y1
        move    x:(r1)+,x0
        add     x0,a      x:(r1)+,x0
        asl     a
        do      x:<span_frames,ebm_done
        move    a,x:(r2)+
        mpyr    y0,y1,a   a,x:(r2)+     y:(r5)+,y1
        add     x0,a      x:(r1)+,x0
        asl     a
ebm_done:
        move    (r1)-
        move    (r1)-
        move    r1,x:<pcm_read
        jmp     <ebm_store
ebm_silent:
        mpyr    y0,y1,a   y:(r5)+,y1
        asl     a
        do      x:<span_frames,ebm_store
        move    a,x:(r2)+
        mpyr    y0,y1,a   a,x:(r2)+     y:(r5)+,y1
        asl     a
ebm_store:
        move    r2,x:<out_pointer
        rts
;COLD
; What op_usual does not do, by op_boundary, or op_inside in a span that begins within a block
sy_slow_mod:
        jsr     op_slow
        jne     <sy_mod
        jmp     <sy_silent_mod
sy_slow_car:
        move    #<sy_none,r2            ; the modulator has sounded already: its products stay
        jsr     op_slow_car
        move    y0,x0
        jne     <sy_car
        jmp     <sy_silent_car
sy_slow_alone:
        move    #<sy_none,r2
        jsr     op_slow_car
        jne     <sy_alone
        jmp     <sy_silent

; Both operators into the mix.  With products back into itself the modulator goes through the ring
sy_add:                                 ; x0 = FBMUL, r5 -> the next channel's CONN
        tfr     x0,a      r5,x:<render_ch
        tst     a         #<GAINS,r5
        jeq     sy_add_plain
        mpy     x0,y0,a
        move    a,y:(r5)+
        move    y0,y:(r5)-
        move    #<MOD_RING,r2
        op_feedback sy_add_fb_done
        move    #<MOD_RING,r2
        move    #<MIX_RING,r5
        nop
        move    x:(r2)+,x0 y:(r5),a
        do      x:<span_frames,sy_add_done
        add     x0,a      x:(r2)+,x0
        move    a,y:(r5)+
        move    y:(r5),a
sy_add_done:
        jmp     <sy_unmodulated
sy_add_plain:
        op_alone sy_add_plain_done
        mac     -x1,y1,b
        move    b10,l:(r7)
        jmp     <sy_unmodulated

; A span that an event starts inside a block: every operator by op_inside
bb_inside:
        move    #>sy_inside,r0
        jsr     bb_patch
        jsr     synth_channels
        move    #>sy_usual,r0
        nop
bb_patch:
        movem   p:(r0)+,x0
        movem   x0,p:sy_at_mod
        movem   p:(r0)+,x0
        movem   x0,p:sy_at_car
        movem   p:(r0)+,x0
        movem   x0,p:sy_at_alone
        movem   p:(r0)+,x0
        movem   x0,p:op_boundary
        movem   p:(r0)+,x0
        movem   x0,p:op_boundary+1
        rts
sy_inside:
        jmp     <sy_slow_mod
        jmp     <sy_slow_car
        jmp     <sy_slow_alone
        jmp     >op_inside
sy_usual:                               ; what stands there otherwise
        jne     <sy_slow_mod
        jne     <sy_slow_car
        jne     <sy_slow_alone
        move    x:(r1)+,a
        move    x:(r1)+,b
;SLOW
; r7 -> TRIG.  A key-on clears the products at r2
op_slow:
        move    r3,r2
op_slow_car:
        move    r7,r1
        move    #>DECAY_TABLE,r0
        move    x:<k_200,y1
;TAIL
; b = the attenuation but for TLKSL, r1 -> TLKSL's next: what op_usual ends with, and tremolo and vibrato
ob_total:
        add     x0,b      x:(r1)+,a     ; INCBASE; -> WFBASE
        jclr    #1,n4,ob_no_tremolo
        move    x:<tremolo_value,x0
        add     x0,b
ob_no_tremolo:
        tfr     y1,b      b,x0
        mac     x0,y1,b
        move    b1,r2
        jclr    #2,n4,ob_no_vibrato
        move    x:<vibrato_offset,n1
        nop
        move    x:(r1+n1),x0            ; the delta of this LFO position
        add     x0,a                    ; a1 wraps, as the host's sum does
ob_no_vibrato:
        move    #<OP_NEXT,n1
        move    a1,x1
        move    x:(r1)+n1,r0            ; WFBASE; -> the next record's TRIG
        move    (r7)-                   ; -> PHASE
        move    l:(r7),b10
        move    x:(r2),a                ; GAIN
        tst     a         a,y0
        rts
ob_idle:                                ; r1 -> ENV: silent, but the phase goes on
        move    #>$7fffff,b
        move    (r1)+
        move    x:(r1)+,x0              ; TLKSL
        jmp     <ob_total
