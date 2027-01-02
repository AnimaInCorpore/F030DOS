; The PC's sound cards on the Falcon: an Ad Lib on the DSP, a Sound Blaster Pro's samples mixed in.
; Target: Falcon030, MC68030, DSP56001 with F030OPL2's synthesizer (translate/opl.py), DMA to the DAC.
; Record: analysis/translation.md#sound
;
; DOS: IMUSE.ENG and FM2.MDR, the engine and its driver for the Ad Lib, are translated like the game (translate/drivers.py).
; What they do to the card ends here: the Ad Lib's registers go to F030OPL2's decoder, what the engine mixes goes
; to the ring that the DMA plays.  The Sound Blaster's driver, SBPRO.WDR, is `snd_wave`.
;
; The DSP has its memory for the flight's view or for the synthesizer, not for both (rt/falcon/synth.asm).  Between two
; pictures it makes music ahead, period by period, enough for the time that the next picture takes: `snd_fold` and
; `snd_unfold`, which view.s calls.  So a register is written for a later moment, `snd_delay` from now.
;
; Three counters run with the DMA's samples, 24585 a second: `snd_played`, what it has reached; `snd_made`, up to where
; the music is in the ring; `fx_end`, up to where the effects are.  Each side adds to what the other has left there.
;
; Who runs when: the clock (host.s) and the DSP's interrupt feed the DSP at IPL 5; then, if it is due, the engine's own
; interrupt runs at IPL 3, so that the screen's retrace and all of the former come through.

RING    equ     32256                   ; samples of 2 x 16 bits: 1.3 s; a multiple of a period's and of 9
PERIOD  equ     384                     ; samples that the DSP makes at a time, 15.6 ms
EVENTS  equ     128                     ; that it takes for them: translate/opl.py
NEAR    equ     PERIOD*5+64             ; so far ahead while the DSP has nothing else to do: 81 ms
FAR     equ     RING-PERIOD*8           ; and at most
SPARE   equ     PERIOD*8                ; so much more than a picture should take in flight: some take longer
PATIENCE equ    25                      ; a picture waits for more music so long at most, in 1/250 s: a longer one needs more of it
LATE    equ     300                     ; what is not there so many samples before its time is silence
FX_NEXT equ     1100                    ; the engine mixes another block if there are less than these ahead: 45 ms
FX_FIRST equ    400                     ; where the first one begins
FX_IN   equ     512                     ; a block: so many samples of 21853 a second,
FX_OUT  equ     576                     ; of 24585
SND_TABLE equ   1024*2+FX_TABLES*1024   ; behind the ring: fx_curve and the effects' tables
FX_TABLES equ   16                      ; a power of 2
FX_MOST equ     16                      ; pieces of effects in a block
MIDDLE  equ     $4000                   ; what fx_curve gives is so much higher: both of a pair above 0
SND_MEMORY equ  RING*4+SND_TABLE

FM      equ     $124044                 ; link addresses, translate/drivers.py
ENG     equ     $129038

DSPICR  equ     $ffffa200
DSPIVR  equ     $ffffa203
DSPVEC  equ     $70                     ; an interrupt vector that nobody has
DMA_AT  equ     $ffff8909               ; where the DMA is: three bytes, every other address

; \1 = a word for the DSP; changes d2.  If it does not come or go in 20 ms the DSP has stopped.
SEND    macro
        moveq   #-1,d2
.room\@ btst    #1,HOST_STATUS.w
        dbne    d2,.room\@
        beq     snd_dead
        move.l  \1,HOST_LONG.w
        endm

; ---- the beginning and the end ------------------------------------------------------------
; Before anything else has the DSP: the flight's program for 320 x 200 with the synthesizer, and the DMA.  If there is no
; DSP, no memory for the ring, or if somebody has the sound hardware, the game has no sound card.
snd_open:
        movem.l d2-d7/a2-a6,-(a7)
        lea     flight_program,a0
        lea     flight_program_end,a1
        bsr     dsp_boot
        tst.b   dsp_on
        beq     .none
        tst.l   snd_ring
        beq     .none
        XBIOS   128,2                   ; Locksnd
        subq.l  #1,d0
        bne     .none
        move.l  snd_ring,a0
        move.w  #RING/4-1,d0
.clear  clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d0,.clear
        bsr     fx_make
        clr.w   -(a7)
        XBIOS   136,4                   ; Buffoper: what somebody else has left stops
        move.w  #1,-(a7)
        XBIOS   132,4                   ; Setmode: 16 bits, stereo
        clr.w   -(a7)
        clr.w   -(a7)
        XBIOS   133,6                   ; Settracks
        clr.w   -(a7)
        XBIOS   134,4                   ; Setmontracks
        move.w  #-1,-(a7)
        move.w  #4,-(a7)
        XBIOS   130,6                   ; Soundcmd: what goes to the DAC
        move.w  d0,snd_adder
        move.w  #2,-(a7)
        move.w  #4,-(a7)
        XBIOS   130,6                   ; the matrix only
        move.w  #1,-(a7)                ; no handshake
        move.w  #3,-(a7)                ; 25.175 MHz / 256 / 4
        clr.w   -(a7)
        move.w  #8,-(a7)                ; the DAC
        clr.w   -(a7)                   ; from the DMA
        XBIOS   139,12                  ; Devconnect
        move.l  snd_ring,a0
        pea     RING*4(a0)
        move.l  a0,-(a7)
        clr.w   -(a7)
        XBIOS   131,12                  ; Setbuffer
        move.w  sr,-(a7)
        or.w    #$700,sr
        clr.l   snd_played
        clr.l   snd_last
        clr.l   snd_made
        clr.l   fx_end
        move.l  #NEAR,d0
        move.l  d0,snd_ahead
        move.l  d0,snd_delay
        add.l   d0,d0
        move.l  d0,snd_stamp
        move.l  DSPVEC*4.w,old_dsp
        move.l  #snd_dsp,DSPVEC*4.w
        move.b  DSPIVR.w,old_ivr
        move.w  (a7)+,sr
        move.w  #3,-(a7)
        XBIOS   136,4                   ; it plays, and again from the begin
        st      snd_there
        bsr     snd_unfold
.none   movem.l (a7)+,d2-d7/a2-a6
        rts

snd_close:
        tst.b   snd_there
        beq     .rts
        sf      snd_there
        move.w  sr,-(a7)
        or.w    #$700,sr
        sf      snd_open_now
        move.b  #0,DSPICR.w
        move.b  old_ivr,DSPIVR.w
        move.l  old_dsp,DSPVEC*4.w
        move.w  (a7)+,sr
        clr.w   -(a7)
        XBIOS   136,4
        move.w  snd_adder,-(a7)
        move.w  #4,-(a7)
        XBIOS   130,6
        XBIOS   129,2                   ; Unlocksnd
.rts    rts

; a0 = the flight's program, a1 = its end: the DSP begins with it and the synthesizer.  `dsp_on` says whether it runs.
dsp_boot:
        bsr     dsp_start
        tst.b   dsp_on
        beq     .rts
        lea     synth_program,a0
.block  cmp.l   #synth_program_end,a0
        bhs     .all
        bsr     dsp_next
        bra     .block
.all    moveq   #0,d0                   ; there are no more blocks
        bsr     dsp_send
        moveq   #0,d0
        bsr     opl_dec_begin
        clr.l   opl_dec_count           ; the DSP's tables have it
        clr.l   opl_dec_first
.rts    rts
; the next word of a program at (a0)+
dsp_next:
        moveq   #0,d0
        move.b  (a0)+,d0
        swap    d0
        move.w  (a0)+,d0
        tst.b   dsp_on
        bne     dsp_send
        rts
; a word from the DSP -> d0, 0 if there is none
dsp_get:
        moveq   #-1,d1
.wait   btst    #0,HOST_STATUS.w
        dbne    d1,.wait
        beq     .dead
        move.l  HOST_LONG.w,d0
        and.l   #$ffffff,d0
        rts
.dead   sf      dsp_on
        moveq   #0,d0
        rts

; A flight begins: its program, a0 to a1, in place of the other size's, or anew.  The synthesizer stays as it is, folded
; up until `snd_unfold`.  If the DSP has stopped it begins again with everything.
dsp_flight:
        movem.l a2-a3,-(a7)
        move.l  a0,a2
        move.l  a1,a3
        tst.b   dsp_on
        beq     .boot
        bsr     snd_fold
        moveq   #16,d0                  ; synth.asm, `other`
        bsr     dsp_send
        bsr     dsp_get
        cmp.l   #$4f4b21,d0
        bne     .boot
        move.l  #DSP_WORDS,d0           ; what the DSP itself loads at the start is a block now
        bsr     dsp_send
        moveq   #2,d0
        bsr     dsp_send
        moveq   #0,d0
        bsr     dsp_send
        move.l  a2,a0
        lea     DSP_WORDS*3(a2),a1
.first  bsr     dsp_next
        cmp.l   a1,a0
        blo     .first
        moveq   #0,d0
        bsr     dsp_send
        bsr     dsp_get
        cmp.l   #"TIE",d0
        bne     .boot
        lea     DSP_WORDS*3(a2),a0
.rest   bsr     dsp_next
        cmp.l   a3,a0
        blo     .rest
        moveq   #0,d0
        bsr     dsp_send
        tst.b   dsp_on
        bne     .done
.boot   move.l  a2,a0
        move.l  a3,a1
        bsr     dsp_boot
.done   movem.l (a7)+,a2-a3
        rts

; ---- the DSP for a picture ----------------------------------------------------------------
; A picture begins with what the 68030 has to do for it: until then the DSP is free, and goes on with the music if there is
; not enough of it.  The commands for it are kept in `snd_list` (fview.s, `fl_listed`), and go to it when it has enough, or
; when they are complete.  `snd_dark` is for how long it is then away, `snd_build` for how long the 68030 needs for the list.
; Keeps all registers.
snd_list_start:
        move.l  snd_played,snd_began
        clr.l   snd_list_at
        tst.b   snd_open_now
        beq     .rts
        move.l  #snd_list,snd_list_at
        move.l  #snd_cuts,snd_cuts_at
        clr.l   snd_stars_at
.rts    rts

; The list is complete.  Keeps all registers.
snd_listed:
        movem.l d0-d1,-(a7)
        move.l  snd_played,d0
        move.l  d0,snd_listed_at
        sub.l   snd_began,d0
        move.l  snd_build,d1
        bsr     snd_most
        move.l  d0,snd_build
        movem.l (a7)+,d0-d1
        rts
; d0 = the larger one of d0 and d1, which gets less by 1/16.  Changes d1.
snd_most:
        move.l  d1,-(a7)
        lsr.l   #4,d1
        sub.l   d1,(a7)
        move.l  (a7)+,d1
        cmp.l   d1,d0
        bge     .rts
        move.l  d1,d0
.rts    rts

; Is there music until the picture is done?  Greater or equal.  Changes d0
snd_enough:
        move.l  snd_began,d0
        add.l   snd_build,d0            ; then the list should be complete,
        sub.l   snd_played,d0
        bpl     .more
        moveq   #0,d0
.more   add.l   snd_dark,d0             ; and that long it takes from then on
        add.l   snd_played,d0
        sub.l   snd_made,d0
        neg.l   d0
        rts

; The DSP is wanted for something else.  It has to have music for the time that this took lately.  Keeps all registers.
snd_fold:
        tst.b   snd_open_now
        bne     .open
        rts
.open   movem.l d0-d1,-(a7)
        move.l  ticks,d1
        add.l   #PATIENCE,d1
.wait   bsr     snd_enough
        bge     .enough
        cmp.l   ticks,d1                ; it is not fast enough, then
        bpl     .wait
.enough
        ifd     TEST
        move.l  ticks,d0
        add.l   #PATIENCE,d0
        sub.l   d1,d0
        add.l   d0,snd_waited
        endc
        st      snd_hold                ; it gets no more to do
.last   tst.b   snd_asked
        bne     .last                   ; the interrupts take what it has
        sf      snd_open_now
        moveq   #18,d0
        bsr     dsp_send
        move.l  snd_played,snd_dark_at
        movem.l (a7)+,d0-d1
        rts

; It is free again.  Keeps all registers.
snd_unfold:
        tst.b   snd_there
        beq     .rts
        tst.b   snd_open_now
        bne     .rts
        tst.b   dsp_on
        bne     .on
.rts    rts
.on     movem.l d0-d7/a0-a6,-(a7)
        moveq   #17,d0
        bsr     dsp_send
        move.b  #DSPVEC,DSPIVR.w        ; TOS may have changed it
        move.w  sr,d7
        or.w    #$700,sr
        bsr     snd_where
        move.w  d7,sr
        tst.b   snd_flies
        beq     .room
        move.l  snd_played,d0           ; how long was that, with a complete list?
        move.l  snd_dark_at,d1
        cmp.l   snd_listed_at,d1
        bpl     .late
        move.l  snd_listed_at,d1
.late   sub.l   d1,d0
        move.l  d0,d1
        lsr.l   #2,d1
        add.l   d1,d0
        add.l   #PERIOD,d0              ; somewhat more the next time
        move.l  snd_dark,d1
        bsr     snd_most
        cmp.l   #FAR-SPARE,d0
        bls     .fits
        move.l  #FAR-SPARE,d0
.fits   move.l  d0,snd_dark
        add.l   snd_build,d0
        add.l   #SPARE,d0
        cmp.l   #FAR,d0
        bls     .near
        move.l  #FAR,d0
.near   cmp.l   #NEAR,d0
        bge     .ahead
.room   move.l  #NEAR,d0
.ahead  move.l  d0,snd_ahead
        or.w    #$700,sr
        sf      snd_hold
        st      snd_open_now
        st      snd_serving
        move.w  #$2500,sr
        bsr     snd_serve
        sf      snd_serving
        move.w  d7,sr
        movem.l (a7)+,d0-d7/a0-a6
        rts

; A flight's pictures begin, or end: how long the DSP will be away.
snd_flight:
        st      snd_flies
        move.l  #150*24585/1000,snd_dark
        move.l  #100*24585/1000,snd_build
        move.l  #250*24585/1000+SPARE,snd_ahead
        rts
snd_rooms:
        sf      snd_flies
        clr.l   snd_dark
        clr.l   snd_build
        move.l  #NEAR,snd_ahead
        rts

; ---- interrupts ---------------------------------------------------------------------------
; The DSP has a period ready.
snd_dsp:
        move.b  #0,DSPICR.w
        bra     snd_now
; The clock comes here when it has done its own (host.s).  If the engine is not due and the DSP is at work there is
; nothing to do; and if it is not it can wait for some of these.
snd_clock:
        tst.b   snd_due
        bne     snd_now
        tst.b   snd_asked
        beq     .idle
        btst    #0,HOST_STATUS.w
        bne     snd_now
        rte
.idle
        addq.b  #1,snd_idle
        btst    #1,snd_idle
        bne     snd_now
.not    rte
snd_now:
        movem.l d0-d7/a0-a6,-(a7)
        move.w  15*4(a7),d6             ; who was interrupted
        sf      snd_idle
        tst.b   snd_serving
        bne     .out
        st      snd_serving
        move.w  #$2500,sr               ; the keyboard cannot wait
        bsr     snd_serve
        sf      snd_serving
        move.w  #$2700,sr
        tst.b   snd_due
        beq     .out
        tst.b   snd_engine
        bne     .out                    ; it is at work
        st      snd_engine
        move.l  a7,snd_stack_was        ; TOS may have been interrupted: its stack is small
        lea     snd_stack,a7
        and.w   #$0700,d6
        cmp.w   #$0300,d6
        bhs     .level
        move.w  #$0300,d6
.level  or.w    #$2000,d6
.tick   subq.b  #1,snd_due
        bsr     snd_time
        move.w  d6,-(a7)
        move.w  d6,sr
        move.l  #TOP,a5
        move.l  #TOP-ANCHOR,a4
        lea     snd_pc_stack,a6
        move.l  PC-3-$fb838,a0
        jsr     (a0)
        move.w  #$2700,sr
        move.w  (a7)+,d6
        tst.b   snd_due
        bne     .tick
        move.l  snd_stack_was,a7
        sf      snd_engine
.out    movem.l (a7)+,d0-d7/a0-a6
        rte

; How far the DMA is.  Changes d0-d1/a0
snd_where:
        lea     DMA_AT.w,a0
.again  move.b  (a0),d0
        lsl.w   #8,d0
        move.b  2(a0),d0
        swap    d0
        move.b  4(a0),d0
        lsl.w   #8,d0                   ; its lowest bits do not matter
        moveq   #0,d1
        move.b  (a0),d1
        lsl.w   #8,d1
        move.b  2(a0),d1
        swap    d1
        move.b  4(a0),d1
        lsl.w   #8,d1
        cmp.l   d0,d1
        bne     .again
        lsr.l   #8,d0                   ; the address
        sub.l   snd_ring,d0
        lsr.l   #2,d0
        cmp.l   #RING,d0
        bhs     .rts                    ; it has not begun
        move.l  d0,d1
        sub.l   snd_last,d1
        bpl     .on
        add.l   #RING,d1
.on     move.l  d0,snd_last
        add.l   d1,snd_played
.rts    rts

; The moment for what the engine does now.  The delay follows `snd_ahead` slowly: 1/16 faster or slower.  At IPL 7.
; Changes d0-d2
snd_time:
        move.l  snd_played,d0
        move.l  d0,d1
        sub.l   snd_timed,d1
        move.l  d0,snd_timed
        lsr.l   #4,d1
        cmp.l   #64,d1
        bls     .step
        moveq   #64,d1
.step   move.l  snd_ahead,d2
        sub.l   snd_delay,d2
        bmi     .less
        cmp.l   d1,d2
        bls     .to
        move.l  d1,d2
        bra     .to
.less   neg.l   d1
        cmp.l   d1,d2
        bge     .to
        move.l  d1,d2
.to     add.l   d2,snd_delay
        add.l   snd_delay,d0
        add.l   d0,d0                   ; the synthesizer's own samples, 49170 a second
        cmp.l   snd_stamp,d0
        bmi     .rts                    ; time does not go back
        move.l  d0,snd_stamp
.rts    rts

; ---- the DSP makes music ------------------------------------------------------------------
; At IPL 5, with `snd_serving`.  Changes d0-d5/a0-a3.
snd_serve:
        bsr     snd_where
        ifd     TEST
        move.l  snd_made,d0
        sub.l   snd_played,d0
        cmp.l   snd_least,d0
        bge     .more
        move.l  d0,snd_least
.more
        endc
        tst.b   snd_asked
        beq     .next
        btst    #0,HOST_STATUS.w
        beq     .wait
        bsr     snd_take
.next   tst.b   snd_open_now
        beq     .silent
        tst.b   snd_hold
        bne     .silent
        move.l  snd_made,d0
        move.l  d0,d1
        sub.l   snd_played,d0
        add.l   #PERIOD,d0
        cmp.l   snd_ahead,d0
        bgt     .rts
        tst.b   snd_engine
        beq     .ask
        add.l   #PERIOD,d1              ; all that the engine writes now is for `snd_stamp`, and a new song is 16 ms of work:
        add.l   d1,d1                   ; the music stops before that,
        cmp.l   snd_stamp,d1
        ble     .ask
        cmp.l   #LATE+2*PERIOD,d0       ; if there is time
        bge     .rts
.ask    bsr     snd_ask
        bra     .wait
.silent move.l  snd_made,d0
        sub.l   snd_played,d0
        cmp.l   #LATE,d0
        bge     .rts
        bsr     snd_silence
        bra     .silent
.wait   move.l  snd_made,d0             ; it is busy; is it too late?
        sub.l   snd_played,d0
        cmp.l   #LATE,d0
        bge     .in_time
        bsr     snd_silence
        bra     .wait
.in_time
        move.b  #1,DSPICR.w             ; its word is an interrupt
.rts    rts

; The next period, with what happens in it.  Changes d0-d3/a0
snd_ask:
        lea     snd_events,a0
        move.l  snd_made,d0
        add.l   d0,d0
        move.l  d0,d1
        add.l   #2*PERIOD,d1
        move.l  #EVENTS,d2
        bsr     opl_dec_take
        moveq   #15,d1
        SEND    d1
        SEND    d0
        move.w  d0,d3
        add.w   d3,d3
        lea     snd_events,a0
        bra     .next
.word   SEND    (a0)+
.next   dbra    d3,.word
        st      snd_asked
        rts
snd_dead:
        sf      dsp_on
        sf      snd_open_now
        sf      snd_asked
        rts

; \1 = a count of samples in d0 -> a1 = its place in the ring.  Changes d0-d1
PLACE   macro
        moveq   #0,d1
        divu.l  #RING,d1:d0
        move.l  snd_ring,a1
        lea     (a1,d1.l*4),a1
        endm

; What lies from `snd_made` to the end of its period and has no effects yet is from the last time: d4.l = how many samples
; do have some.  Changes d0-d1/d3-d4/a1
snd_rest:
        move.l  fx_end,d4
        sub.l   snd_made,d4
        bpl     .some
        moveq   #0,d4
.some   cmp.l   #PERIOD,d4
        blt     .part
        move.l  #PERIOD,d4
        rts
.part   move.l  snd_made,d0
        add.l   d4,d0
        PLACE
        move.w  #PERIOD-1,d3
        sub.w   d4,d3
.zero   clr.l   (a1)+
        dbra    d3,.zero
        rts
snd_silence:
        addq.l  #1,snd_gaps
        move.l  snd_made,d0             ; after a long time without interrupts
        sub.l   snd_played,d0
        bpl     .there
        move.l  snd_played,d0
        add.l   #PERIOD-1,d0
        divu.l  #PERIOD,d0
        mulu.l  #PERIOD,d0
        move.l  d0,snd_made
.there  bsr     snd_rest
        add.l   #PERIOD,snd_made
        rts

; \1 = a sample that is added to (a1)+
MORE_OF macro
        add.w   \1,(a1)+
        bvc.s   .in\@
        bsr     fx_clip
.in\@
        endm

; The period that it has made, to the ring, for both ears.  Changes d0-d5/a0-a2
WORDS   equ     16                      ; the DSP gives these faster than they can be read here
snd_take:
        sf      snd_asked
        move.b  #0,DSPICR.w
        move.l  fx_end,d4
        sub.l   snd_made,d4
        bgt     .mix
        move.l  snd_made,d0
        PLACE
        lea     HOST_WORD.w,a2
        moveq   #PERIOD/WORDS-1,d3
.store  moveq   #-1,d2
.a      btst    #0,HOST_STATUS.w
        dbne    d2,.a
        beq     snd_dead
        rept    WORDS
        move.w  (a2),d0
        move.w  d0,(a1)+
        move.w  d0,(a1)+
        endr
        dbra    d3,.store
        bra     .done
.mix    bsr     snd_rest
        move.l  snd_made,d0
        PLACE
        lea     HOST_WORD.w,a2
        moveq   #PERIOD/WORDS-1,d3
.add    moveq   #-1,d2
.b      btst    #0,HOST_STATUS.w
        dbne    d2,.b
        beq     snd_dead
        rept    WORDS
        move.w  (a2),d0
        MORE_OF d0
        MORE_OF d0
        endr
        dbra    d3,.add
.done   add.l   #PERIOD,snd_made
        addq.l  #1,snd_periods
        rts

; the sum in front of (a1) did not fit
fx_clip:
        tst.w   -2(a1)
        bmi     .most
        move.w  #$8000,-2(a1)
        rts
.most   move.w  #$7fff,-2(a1)
        rts

; ---- the Ad Lib ---------------------------------------------------------------------------
; The drivers' functions here have their arguments at -4(a6), -8(a6) and so on, as longs, and keep all registers but d0.
SHADOW  equ     PC-(FM+$2fac)           ; what the driver knows of the registers

; DOS: FM2.MDR+A1A: a register becomes this value, if it is not that already
F_124a5e:
        movem.l d1-d2/d6-d7/a0-a1,-(a7)
        move.l  -4(a6),d1
        move.l  -8(a6),d2
        lea     SHADOW,a0
        sub.l   d1,a0
        moveq   #0,d0
        move.b  (a0),d0
        cmp.l   d0,d2
        bne     snd_write
        movem.l (a7)+,d1-d2/d6-d7/a0-a1
        rts
; DOS: FM2.MDR+A89: in any case
F_124acd:
        movem.l d1-d2/d6-d7/a0-a1,-(a7)
        move.l  -4(a6),d1
        move.b  -8+3(a6),d2
        lea     SHADOW,a0
        sub.l   d1,a0
snd_write:
        move.b  d2,(a0)
        move.w  sr,-(a7)
        or.w    #$700,sr                ; the DSP's interrupt reads what is written here
        ifd     TEST
        bsr     test_write
        move.l  snd_made,d0
        tst.b   snd_asked
        beq     .made
        add.l   #PERIOD,d0
.made   add.l   d0,d0
        cmp.l   snd_stamp,d0
        ble     .early
        addq.l  #1,snd_late
.early
        endc
        move.l  snd_stamp,d0
        bsr     opl_dec_write
        move.w  (a7)+,sr
        movem.l (a7)+,d1-d2/d6-d7/a0-a1
        rts
; DOS: FM2.MDR+E4E, a wait
F_124e92: moveq #0,d0
        rts
; DOS: FM2.MDR+D8C and IMUSE.ENG+24DF: how fast is the PC?  Only their waits ask for it
F_124dd0:
F_12b517: rts
; DOS: FM2.MDR+FA2 and IMUSE.ENG+2222: a selector with which the code can be written to: it has worked
F_124fe6:
F_12b25a: moveq #0,d0
        rts
; DOS: IMUSE.ENG+228D, OUT; +22A8 and +22C4, _dos_setvect and _dos_getvect
F_12b2fc: moveq #0,d0
        moveq   #0,d3
F_12b2c5:
F_12b2e0: rts
; DOS: IMUSE.ENG+B7E, the measurement's interrupt
F_129bb6: illegal
; DOS: IMUSE.ENG+C67, +C90, +CCD, +E15, +E41: numbers and messages on a second, monochrome display.  N/A
F_129c9f:
F_129cc8:
F_129d05:
F_129e4d:
F_129e79: rts

; ---- the Sound Blaster --------------------------------------------------------------------
; DOS: SBPRO.WDR: 0 it begins, 1 it ends, 2 what it is, 3 is it there, 4 a buffer to be filled, if it wants one.
; A buffer: where it goes, samples, samples for each ear, channels, 0, stereo, 1.
SB_INFO equ     ENG+$cccc               ; the engine's: what it is told of the card
SB_MIX  equ     ENG+$cce8               ; and where it mixes
VOICES  equ     ENG+$ccbc               ; the effects that it plays
snd_wave:
        move.l  -4(a6),d0
        beq     .begin
        subq.l  #4,d0
        beq     .buffer
.none   moveq   #0,d0
        rts
.begin  clr.l   PC-3-(SB_INFO+$10)
        move.l  #1,PC-3-(SB_INFO+$14)   ; stereo
        rts
.buffer tst.l   PC-3-VOICES
        beq     .none
        move.l  fx_end,d0
        sub.l   snd_played,d0
        cmp.l   #FX_NEXT,d0
        bge     .none
        move.l  #TOP-fx_mix_end,PC-3-SB_MIX     ; the PC's addresses, which can be anywhere here
        move.l  #TOP-fx_buffer_end,d0
        rts

; The last argument comes first in memory.
        dc.l    1,1,0,2,FX_IN,2*FX_IN,1
fx_buffer_end:

; The mixing.  The engine clears a buffer and has each effect added to it, one of 11 kHz with each of its samples twice.  Here it is
; only noted which ones there are (`fx_list`), and F_130db1 makes them all at once, without the buffer if there is one, or
; two of 11 kHz.  The program's own are of both kinds: the briefing's room hums at 22 kHz.
        rsreset
FX_FROM rs.l    1                       ; the samples, downwards,
FX_LEFT rs.l    1                       ; both ears' tables,
FX_RIGHT rs.l   1
FX_AT   rs.w    1                       ; the first place of 512; bit 15: of 22 kHz
FX_MANY rs.w    1                       ; how many samples
FX_PIECE rs.b   0
; DOS: IMUSE.ENG+7CE3: (to, from, the left volume's table, the right one's, how many)
F_130d1b:
        moveq   #0,d0
        bra     fx_note
; DOS: IMUSE.ENG+7D29: the same, each sample twice
F_130d61:
        moveq   #1,d0
fx_note:
        movem.l d1/a0-a1,-(a7)
        cmp.w   #FX_MOST,fx_pieces
        bne     .room
        bsr     fx_gather
.room   move.w  fx_pieces,d1
        addq.w  #1,fx_pieces
        lsl.w   #4,d1                   ; * FX_PIECE
        lea     fx_list,a1
        add.w   d1,a1
        move.l  a5,d1
        sub.l   -8(a6),d1
        move.l  d1,(a1)+
        lea     -256(a5),a0             ; the byte for 255, for the others follow
        move.l  a0,d1
        sub.l   -12(a6),d1
        move.l  d1,(a1)+
        move.l  a0,d1
        sub.l   -16(a6),d1
        move.l  d1,(a1)+
        move.l  #fx_mix_end,d1
        sub.l   a5,d1
        add.l   -4(a6),d1
        lsr.l   #2,d1
        tst.b   d0
        bne     .twice
        st      fx_fine
        bset    #15,d1
.twice  move.w  d1,(a1)+
        move.l  -20(a6),d1
        move.w  d1,(a1)
        movem.l (a7)+,d1/a0-a1
        rts

; What is noted goes into the buffer.  A pair of samples is one number there, 65536 * right + left, both 512 higher, and so is
; what is added to it: if the left one is below 0 that is taken from the right one, and comes back with the next that is above.
fx_gather:
        movem.l d0-d4/a0-a4,-(a7)
        st      fx_fine
        tst.b   fx_begun
        bne     .begun
        st      fx_begun
        lea     fx_mix_end,a4
        move.l  #512<<16+512,d0
        move.w  #FX_IN/4-1,d1
.clear  move.l  d0,-(a4)
        move.l  d0,-(a4)
        move.l  d0,-(a4)
        move.l  d0,-(a4)
        dbra    d1,.clear
.begun  lea     fx_list,a0
        move.w  fx_pieces,d4
        clr.w   fx_pieces
        bra     .next
.piece  move.l  FX_LEFT(a0),a2
        move.l  FX_RIGHT(a0),d1
        bsr     fx_table
        lea     fx_mix_end,a4
        move.l  FX_FROM(a0),a2
        move.w  FX_MANY(a0),d2
        moveq   #0,d0
        move.w  FX_AT(a0),d0
        bclr    #15,d0
        bne     .once
        lsl.w   #2,d0
        sub.l   d0,a4
        moveq   #0,d0
        bra     .twice
.two    move.b  -(a2),d0
        move.l  (a3,d0.w*4),d1
        add.l   d1,-(a4)
        add.l   d1,-(a4)
.twice  dbra    d2,.two
        bra     .done
.once   lsl.w   #2,d0
        sub.l   d0,a4
        moveq   #0,d0
        bra     .in
.one    move.b  -(a2),d0
        move.l  (a3,d0.w*4),d1
        add.l   d1,-(a4)
.in     dbra    d2,.one
.done   lea     FX_PIECE(a0),a0
.next   dbra    d4,.piece
        movem.l (a7)+,d0-d4/a0-a4
        rts
; DOS: IMUSE.ENG+21AB, memset: the engine clears the buffer for each block, here `fx_gather` does if it is needed
F_12b1e3:
        move.l  a5,d0
        sub.l   -4(a6),d0
        cmp.l   #fx_mix_end,d0
        bne     T_12b1e3
        rts
; DOS: IMUSE.ENG+7C88 and +7CB3: for a card with one channel
F_130cc0:
F_130ceb: illegal

; DOS: IMUSE.ENG+7D79: what is mixed goes to the card's buffer, through a table that bends the loud ones.  Here
; eight of its samples become nine of the ring's.  Each is what the card gives on the average while one of ours lasts: the same
; one, or a part of two.  Of 11 kHz alone (`fx_coarse`) the card would hold each for two of its samples.
F_130db1:
        movem.l d1-d7/a0-a3,-(a7)
        move.l  #512<<16+512,d6         ; from here on both are above 0
        move.w  sr,d7
        or.w    #$500,sr
        move.l  fx_end,d5               ; where this block begins
        move.l  snd_played,d0
        add.l   #FX_FIRST,d0
        move.l  d5,d1
        sub.l   d0,d1
        bpl     .goes_on
        addq.l  #8,d0                   ; the first one for some time
        divu.l  #9,d0
        mulu.l  #9,d0
        move.l  fx_end,d1
        move.l  d0,d5
        bra     .from
.goes_on
        move.l  d5,d1
.from   move.l  d5,d4
        add.l   #FX_OUT,d4              ; and where it ends
        move.l  d4,fx_end
        move.l  snd_made,d0             ; behind the music and the last block nothing of this time is there yet
        move.l  d0,d2
        sub.l   d1,d2
        bpl     .later
        move.l  d1,d0
.later  move.l  d4,d3
        sub.l   d0,d3
        ble     .clean
        PLACE
        move.l  snd_ring,a2
        add.l   #RING*4,a2
.zero   clr.l   (a1)+
        cmp.l   a2,a1
        bne     .same
        move.l  snd_ring,a1
.same   subq.l  #1,d3
        bne     .zero
.clean  move.w  d7,sr
        move.l  d5,d0
        PLACE
        tst.b   fx_fine
        bne     .fine
        bsr     fx_coarse
        bra     .mixed
.fine   bsr     fx_finer
.mixed
        movem.l (a7)+,d1-d7/a0-a3
        moveq   #0,d0
        rts

; What is in `fx_list` -> (a1), the ring.  d6 = what makes both of a pair positive.  The effects have half of the DAC's range
; and the music the other half (synth.asm), so the sums fit.  Four samples become nine.  A pair of the ring is one number, too,
; 65536 * left + right: with what is there already the left one may come out one too high or too low.  Each of the loops is
; in the 68030's cache as a whole.  Changes d0-d7/a0-a3
; the next pair to \1, both MIDDLE higher, from one effect, from two (by way of d3), and from the buffer
ONE     macro
        move.b  -(a0),d0
        move.l  (a3,d0.w*4),\1
        endm
BENT    macro
        move.w  (a2,d3.w*2),\1
        swap    \1
        swap    d3
        move.w  (a2,d3.w*2),\1
        endm
TWO     macro
        move.b  -(a0),d0
        move.l  (a3,d0.w*4),d3
        move.b  -(a4),d0
        add.l   (a5,d0.w*4),d3
        add.l   d6,d3
        BENT    \1
        endm
MORE    macro
        move.l  -(a0),d3
        BENT    \1
        endm
HALF    macro                           ; d3 = (d3 + \1) / 2, both; d4 = all bits but the one that would change sides
        add.l   \1,d3
        and.l   d4,d3
        lsr.l   #1,d3
        endm
FOUR    macro
        cnop    0,16
.four\@ \1     d1
        \1     d2
        move.l  d1,d3                   ; a quarter of it, three of the next
        HALF    d2
        HALF    d2
        sub.l   d5,d3
        sub.l   d5,d1
        add.l   d1,(a1)+
        add.l   d1,(a1)+
        add.l   d3,(a1)+
        \1     d1
        move.l  d2,d3
        HALF    d1
        sub.l   d5,d3
        sub.l   d5,d2
        add.l   d2,(a1)+
        add.l   d3,(a1)+
        \1     d2
        move.l  d2,d3                   ; three quarters and one
        HALF    d1
        HALF    d1
        sub.l   d5,d3
        sub.l   d5,d1
        sub.l   d5,d2
        add.l   d1,(a1)+
        add.l   d3,(a1)+
        add.l   d2,(a1)+
        add.l   d2,(a1)+
        cmp.l   a6,a1
        bne.s   .in\@
        move.l  snd_ring,a1
.in\@   dbra    d7,.four\@
        endm
fx_coarse:
        movem.l a4-a6,-(a7)
        move.w  fx_pieces,d7
        clr.w   fx_pieces
        moveq   #0,d5                   ; pieces that are not a whole block
        lea     fx_list,a0
        move.w  d7,d2
        bra     .seen
.see    cmp.w   #FX_IN/2,FX_MANY(a0)
        beq     .whole
        addq.w  #1,d5
.whole  lea     FX_PIECE(a0),a0
.seen   dbra    d2,.see
        move.l  fx_curve,a6             ; the ring ends there
        lea     fx_list,a0
        tst.w   d7
        beq     .out
        subq.w  #1,d7
        tst.w   d5
        bne     .buffer
        cmp.w   #1,d7
        bhi     .buffer
        beq     .two
        move.l  FX_LEFT(a0),a2
        move.l  FX_RIGHT(a0),d1
        addq.l  #1,d1
        bsr     fx_table
        move.l  FX_FROM(a0),a0
        bsr     fx_numbers
        FOUR    ONE
        bra     .out
.two    bsr     .table
        bsr     .second                 ; if this one is made it may take the first one's place,
        move.l  a3,a5
        bsr     .table                  ; which is then made again in the next
        move.l  FX_PIECE+FX_FROM(a0),a4
        move.l  FX_FROM(a0),a0
        bsr     fx_numbers
        FOUR    TWO
        bra     .out
.second lea     FX_PIECE(a0),a0
        bsr     .table
        lea     -FX_PIECE(a0),a0
        rts
.table  move.l  FX_LEFT(a0),a2
        move.l  FX_RIGHT(a0),d1
        bra     fx_table
; Else by way of a buffer with a place for each of 256
.buffer lea     fx_mix_end,a4
        move.w  #FX_IN/8-1,d0
.clear  move.l  d6,-(a4)
        move.l  d6,-(a4)
        move.l  d6,-(a4)
        move.l  d6,-(a4)
        dbra    d0,.clear
.piece  bsr     .table
        move.l  FX_FROM(a0),a2
        lea     fx_mix_end,a4
        moveq   #0,d0
        move.w  FX_AT(a0),d0
        add.w   d0,d0
        sub.l   d0,a4
        moveq   #0,d0
        move.w  FX_MANY(a0),d2
        move.w  d2,d3
        and.w   #3,d2
        lsr.w   #2,d3
        bra     .rest
.odd    move.b  -(a2),d0
        move.l  (a3,d0.w*4),d1
        add.l   d1,-(a4)
.rest   dbra    d2,.odd
        bra     .fours
.add    rept    4
        move.b  -(a2),d0
        move.l  (a3,d0.w*4),d1
        add.l   d1,-(a4)
        endr
.fours  dbra    d3,.add
        lea     FX_PIECE(a0),a0
        dbra    d7,.piece
        lea     fx_mix_end,a0
        bsr     fx_numbers
        FOUR    MORE
.out    movem.l (a7)+,a4-a6
        rts
fx_numbers:
        move.l  fx_curve,a2
        moveq   #0,d0
        move.l  #$fffeffff,d4
        move.l  #MIDDLE<<16+MIDDLE,d5
        move.w  #FX_IN/8-1,d7
        rts

; The same with one of 22 kHz at least: eight become nine.
PLAIN   macro
        move.l  -(a0),\1
        endm
MIX     macro                           ; \2 = (\1 + \2) / 2, both
        add.l   \1,\2
        and.l   d4,\2
        lsr.l   #1,\2
        endm
OUT     macro
        sub.l   d5,\1
        add.l   \1,(a1)+
        endm
EIGHT   macro
        cnop    0,16
.eight\@
        \1     d1
        move.l  d1,d3
        OUT     d3
        \1     d2                      ; an eighth of the one before, seven of this one
        MIX     d2,d1
        MIX     d2,d1
        MIX     d2,d1
        OUT     d1
        \1     d1                      ; two and six
        MIX     d1,d2
        MIX     d1,d2
        OUT     d2
        \1     d2                      ; three and five
        MIX     d2,d1
        move.l  d1,d3
        MIX     d2,d3
        MIX     d3,d1
        OUT     d1
        \1     d1                      ; four and four
        MIX     d1,d2
        OUT     d2
        \1     d2                      ; five and three
        move.l  d2,d3
        MIX     d1,d3
        MIX     d3,d1
        MIX     d3,d1
        OUT     d1
        \1     d1                      ; six and two
        move.l  d1,d3
        MIX     d2,d3
        MIX     d2,d3
        OUT     d3
        \1     d2                      ; seven and one
        move.l  d2,d3
        MIX     d1,d3
        MIX     d1,d3
        MIX     d1,d3
        OUT     d3
        OUT     d2
        cmp.l   a6,a1
        bne.s   .in\@
        move.l  snd_ring,a1
.in\@   dbra    d7,.eight\@
.end\@
        ifgt    .end\@-.eight\@-240
        fail    the loop is longer than the cache
        endc
        endm
fx_finer:
        movem.l a4-a6,-(a7)
        move.l  fx_curve,a6             ; the ring ends there
        lea     fx_list,a0
        tst.b   fx_begun
        bne     .buffer
        cmp.w   #1,fx_pieces
        bne     .buffer
        cmp.w   #FX_IN,FX_MANY(a0)
        bne     .buffer
        clr.w   fx_pieces
        move.l  FX_LEFT(a0),a2
        move.l  FX_RIGHT(a0),d1
        addq.l  #1,d1
        bsr     fx_table
        move.l  FX_FROM(a0),a0
        bsr     fx_numbers
        EIGHT   ONE
        bra     .out
.buffer bsr     fx_gather
        sf      fx_begun
        bsr     fx_numbers
        lea     fx_mix_end,a0
        move.w  #FX_IN/4-1,d0
.bend   rept    4
        move.l  -(a0),d3
        BENT    d1
        move.l  d1,(a0)
        endr
        dbra    d0,.bend
        lea     fx_mix_end,a0
        EIGHT   PLAIN
.out    sf      fx_fine
        movem.l (a7)+,a4-a6
        rts

; a2, d1 = the left ear's table and the right one's (+ 1: as the ring has it, bent, else as the mix has it)
; -> a3 = both for each byte of a sample.  Changes d0-d3/a2/a4
fx_table:
        lea     fx_keys,a4
        moveq   #FX_TABLES-1,d0
.look   cmp.l   (a4)+,a2
        bne.s   .not
        cmp.l   (a4),d1
        beq     .there
.not    addq.l  #4,a4
        dbra    d0,.look
        subq.w  #1,fx_next
        and.w   #FX_TABLES-1,fx_next
        move.w  fx_next,d0
        lea     fx_keys+FX_TABLES*8,a4
        move.w  d0,d2
        lsl.w   #3,d2
        sub.w   d2,a4
        move.l  a2,-8(a4)
        move.l  d1,-4(a4)
        bsr     .there
        movem.l a3/a5,-(a7)
        lea     256(a2),a2              ; the byte for 0
        bclr    #0,d1
        move.l  d1,a5
        lea     256(a5),a5
        bne     .bent
        move.w  #256-1,d2
.raw    move.b  -(a2),d0
        extb.l  d0
        move.b  -(a5),d3
        extb.l  d3
        swap    d3
        clr.w   d3
        add.l   d0,d3
        move.l  d3,(a3)+
        dbra    d2,.raw
        bra     .made
.bent   move.l  fx_curve,a4
        add.l   #512*2,a4
        move.w  #256-1,d2
.bend   move.b  -(a2),d0
        ext.w   d0
        move.w  (a4,d0.w*2),d3
        swap    d3
        move.b  -(a5),d0
        ext.w   d0
        move.w  (a4,d0.w*2),d3
        move.l  d3,(a3)+
        dbra    d2,.bend
.made   movem.l (a7)+,a3/a5
        rts
.there  move.l  fx_curve,a3             ; d0 = how many keys follow
        add.l   #1024*2+FX_TABLES*1024-1024,a3
        move.w  d0,d2
        swap    d2
        clr.w   d2
        lsr.l   #6,d2                   ; * 1024
        sub.l   d2,a3
        rts

; DOS: IMUSE.ENG+7674 makes the table: with V = 4 voices n becomes 127 V n / ((V - 1) n + 127 V).  Here the
; result has 16 bits: half of what the DAC has, the other half is the music's.
fx_make:
        move.l  snd_ring,a0
        add.l   #RING*4,a0
        move.l  a0,fx_curve
        move.w  #-512,d3
.entry  move.w  d3,d0
        bpl     .plus
        neg.w   d0
.plus   ext.l   d0
        move.l  d0,d1
        mulu.l  #127*4*128,d0
        mulu.w  #3,d1
        add.l   #127*4,d1
        divu.l  d1,d0
        tst.w   d3
        bpl     .put
        neg.w   d0
.put    add.w   #MIDDLE,d0
        move.w  d0,(a0)+
        addq.w  #1,d3
        cmp.w   #512,d3
        blt     .entry
        rts

; ---- the game loads its drivers -----------------------------------------------------------
; DOS: 0x8E185, fread; 0x8E4E7 reads the head of IMUSE.INI with it, which begins with the names of two drivers.
; Whatever cards the PC had, the Falcon has these; but who had none for music or for effects hears none.
F_8e185:
        move.l  d0,-(a7)
        bsr     T_8e185
        cmp.l   #$1fb808,(a7)+
        bne     .rts
        tst.b   snd_there
        beq     .rts
        movem.l d0-d2/a0-a2,-(a7)
        tst.b   PC-$fb808
        bne     .some
        tst.b   PC-$fb816
        bne     .some
        bsr     snd_fold                ; neither: then the DSP is the flight's alone
        bsr     snd_close
        bra     .out
.some   lea     PC+1-$fb808,a1
        lea     snd_music(pc),a0
        bsr     .name
        lea     PC+1-$fb816,a1
        lea     snd_effects(pc),a0
        bsr     .name
.out    movem.l (a7)+,d0-d2/a0-a2
.rts    rts
.name   tst.b   -1(a1)
        beq     .rts
        moveq   #14-1,d1
.char   move.b  (a0)+,-(a1)
        dbra    d1,.char
        rts
snd_music: dc.b "FM2.MDR",0,0,0,0,0,0,0
snd_effects: dc.b "SBPRO.WDR",0,0,0,0,0

; DOS: 0xB2284(name, ...) loads a driver from IMUSE.EXE and gives back its entry.  The engine and the Ad Lib's are in
; the program, translated for the places where the original has them; it uses their data there, in which the
; addresses of functions are ours.  In place of the Sound Blaster's there is `snd_wave`.
F_b2284:
        tst.b   snd_there
        beq     .silent
        move.l  -4(a6),-(a7)
        bsr     T_b2284
        move.l  a5,a0
        sub.l   (a7)+,a0
.dot    move.b  -(a0),d7                ; what kind is it?
        beq     .ours
        cmp.b   #".",d7
        bne     .dot
        cmp.b   #"W",-(a0)
        beq     .wave
.ours   lea     engine_pointers,a1
        move.l  #F_129038,d7
        cmp.l   #ENG+$100000,d0
        beq     .next
        lea     fm_pointers,a1
        move.l  #F_124044,d7
        cmp.l   #FM+$100000,d0
        beq     .next
        bsr     snd_close               ; it is not where it always was
.silent move.l  #imuse,d0
        rts
.wave   move.l  #snd_wave,d0
        rts
.pointer
        move.l  d0,a0                   ; where an address is
        move.l  (a1)+,(a0)
.next   move.l  (a1)+,d0
        bne     .pointer
        move.l  d7,d0
        rts

        cnop    0,4
        ds.l    FX_IN
fx_mix_end:
snd_events: ds.l 2*EVENTS
snd_cuts: ds.l  2*64                    ; at least QUEUE_HALF - FL_CHUNK = 80 words are between two
snd_list: ds.l  4096
snd_list_end:
snd_ring: ds.l  1                       ; from the loader, or 0
fx_curve: ds.l  1
snd_played: ds.l 1
snd_last: ds.l  1                       ; the DMA's place in the ring then
snd_made: ds.l  1
fx_end: ds.l    1
snd_ahead: ds.l 1                       ; so far the music is made
snd_delay: ds.l 1                       ; from a register's change to its sound
snd_timed: ds.l 1
snd_stamp: ds.l 1
snd_list_at: ds.l 1                     ; where the next command goes, 0: to the DSP
snd_cuts_at: ds.l 1                     ; and the next place where the DSP has to be asked how far it is
snd_stars_at: ds.l 1                    ; behind the command for the stars
snd_began: ds.l 1                       ; the picture,
snd_build: ds.l 1                       ; how long its list takes
snd_listed_at: ds.l 1                   ; and when it was complete
snd_dark_at: ds.l 1
snd_gaps: ds.l  1                       ; periods for which there was no music in time
snd_least: dc.l $7fffffff               ; the least that was ahead (TEST)
snd_dark: ds.l  1                       ; how long the DSP is away for a picture, in samples
snd_waited: ds.l 1                      ; how long the last picture had to wait for music (TEST)
snd_periods: ds.l 1                     ; that the DSP has made
snd_late: ds.l  1                       ; writes for a moment that it had made already (TEST)
base_late: ds.l 1                       ; pages for which the Videl was told only after the picture had begun (TEST; vga.s)
old_dsp: ds.l   1
snd_stack_was: ds.l 1
        ds.l    1024
snd_stack:
snd_pc_stack: ds.l 128                  ; upwards
snd_adder: ds.w 1
fx_pieces: ds.w 1                       ; so many are noted in fx_list
fx_next: ds.w   1                       ; of fx_keys, from the end: the last one that was made
fx_keys: ds.l   FX_TABLES*2             ; both ears' tables that the effects' tables are of
fx_list: ds.b   FX_MOST*FX_PIECE
snd_there: ds.b 1                       ; the game has a sound card
snd_open_now: ds.b 1                    ; the DSP has its memory for the synthesizer
snd_hold: ds.b  1                       ; but is to begin no more
snd_asked: ds.b 1                       ; it makes a period
snd_serving: ds.b 1
snd_engine: ds.b 1                      ; the engine's interrupt is at work,
snd_due: ds.b   1                       ; so many times more it should be
snd_idle: ds.b 1                       ; so many of the clock's interrupts were not needed
snd_flies: ds.b 1
fx_fine: ds.b   1                       ; in this block there is one of 22 kHz, or there are too many for `fx_list`
fx_begun: ds.b  1                       ; some are in the buffer
old_ivr: ds.b   1
        cnop    0,4
