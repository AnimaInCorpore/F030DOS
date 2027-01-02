; The Ad Lib's synthesizer beside the flight's program in the DSP: src/target/falcon/film/flight.asm with SOUND set.
; Target: DSP56001 at 32 MHz with the Falcon's 32K words.
;
; It stays in the DSP's memory from the game's start to its end, whichever of the flight's two programs is there
; with it, and is called by them: a period of 768 samples at 49170 Hz with what the 68030 has to say to the chip in
; it, then half as many samples of half the rate to the 68030, whose DMA sound plays them (sound.s).
;
; Two things cannot have the same memory, so they take turns.  While a picture is made the synthesizer is folded up:
; its code, its state and a quarter of a sine; the picture has all the rest.  Between two pictures it is unfolded
; (`open`): its four waves and what it works with lie where the picture was, and it makes sound ahead for the next one.
;
; What is heard is F030OPL2's OPL2: its envelopes and tables, and the channels' loops of games/uw2, all put in at
; the places <<...>> by translate/opl.py from the neighbouring checkout, whose license, GPL-3.0, is that of a program
; with it.  Here are memory, events, output and the change between the two programs.
; Target artefact: no DOS counterpart.

        opt     mu,nohdr,nomd,nointr

M_HCR           equ     $ffe8
M_HSR           equ     $ffe9
M_HRX           equ     $ffeb
M_HTX           equ     $ffeb

; ------------------------------------------------------------------ the memory
; X:$0000-$3fff is P:$4000-$7fff.  opl.py and flight.asm know these places.

; always: what there is of it while a picture is made
CODE            equ     $7840           ; P; from $7d80 to $7dff a part of the flight's
unfolded        equ     CODE-$4000+10   ; X: whether it is
QUARTER         equ     $3d00           ; X: 128: the sine's first 256 values / 256, two in a word; the code ends before it
STORE           equ     $3840           ; Y: KEPT words of the state and the tables, then the 512 of GAIN_TABLE
; unfolded: X and Y from PLACE to STORE, and GAIN_TABLE with what is in front of it
PLACE           equ     $2a40
WAVES           equ     PLACE           ; Y: 3584: the four waves, which share what is the same in them
OP_BASE         equ     PLACE+1         ; X: 18 operators; the phase's fraction stands before each one
CH_BASE         equ     OP_BASE+576     ; X: 9 channels
MINE            equ     CH_BASE+72      ; X: the scalars, and the channels' last products, X and Y
MY_HIST         equ     MINE+48
TAIL            equ     MY_HIST+20      ; X: the last TAPS samples of the period before, and three more words
STEPS           equ     TAIL+13         ; X: 64 times a step and its lead: DECAY_TABLE, as it is between two periods
ATTACK_TABLE    equ     STEPS+128       ; X: 64
VIB_TABLE       equ     ATTACK_TABLE+64 ; X: 8
KEPT            equ     VIB_TABLE+8-PLACE
CHANGED         equ     STEPS-PLACE     ; so many of them change
THEIR_RAW       equ     PLACE+KEPT      ; X: the flight's, of where GAIN_TABLE is
PCM             equ     THEIR_RAW+672   ; X: PERIOD / 2
THEIR_P         equ     PCM+384         ; X: what the flight has in the internal memories
THEIR_X         equ     THEIR_P+256
THEIR_Y         equ     THEIR_X+96
GAIN_TABLE      equ     $0200           ; X: 512: the multiplier that finds a place in it is the same number; in front
LOUDER          equ     GAIN_TABLE-160  ; of it what is louder than loud: pc/opl.cpp
HOT             equ     $0100           ; P internal, up to $01ff, while the synthesizer is at work

        include 'oplrttab.inc'
OP_STRIDE       equ     32
CH_STRIDE       equ     8
EVENT_OPS       equ     $0400           ; an event's address from here on is an operator's, or behind those a channel's
BLOCK_FRAMES    equ     OPL_BLOCK_FRAMES
PERIOD_BLOCKS   equ     OPL_PERIOD_BLOCKS
PERIOD          equ     BLOCK_FRAMES*PERIOD_BLOCKS
TAPS            equ     10
QUEUE_SIZE      equ     1024            ; the flight's

MOD_RING        equ     $0040           ; X internal
HIST_BASE       equ     $0030           ; L internal
MIX_RING        equ     $0000           ; Y internal
GAIN_RING       equ     $0020           ; Y internal
FIR             equ     $0028           ; Y internal: 7, a place for a modulo of 8
DECAY_TABLE     equ     $0080           ; L internal: the flight's SPANS, in X, and a part of its empty LINE
WIDE            equ     $00c0           ; X internal: TAPS samples and a block's, at the whole rate
THEIR_CLEAR     equ     $0011           ; X internal: what an empty LINE is full of

;<<RECORDS>>
GAINS           equ     GAIN_RING
OP_NEXT         equ     OP_STRIDE+OPR_TRIG-OPR_WFBASE
sy_none         equ     HIST_BASE+9     ; a channel we have not got

        org     x:$0000,x:MINE
frame_index     dc      0
event_read      dc      0
event_count     dc      0
block_end       dc      0
span_frames     dc      0
silent_step     dc      0
control_tick    dc      0
out_pointer     dc      0               ; in WIDE
tremolo_phase   dc      0
vibrato_phase   dc      0
tremolo_value   dc      0
vibrato_offset  dc      0
render_ch       dc      0
k_3ff           dc      $3ff
k_200           dc      GAIN_TABLE
k_sixty         dc      60
        org     x:$0010,x:MINE+$10      ; the 68030's decoder knows where this one is
tremolo_shift   dc      4
k_attack_done   dc      ATTACK_DONE
k_env_silent    dc      ENV_SILENT
k_env_off       dc      ENV_OFF
channel_count   dc      9
master_gain     dc      $7fffff
c_block         dc      BLOCK_FRAMES
c_one           dc      1
c_eighth        dc      $004000         ; * 2^-9
pcm_pointer     dc      PCM
        org     x:$002f,x:MINE+$2f
rhythm_on       dc      0               ; nobody has it here
        org     x:MY_HIST
        dup     20
        dc      0
        endm
        org     x:TAIL
        dup     TAPS
        dc      0
        endm
their_n         ds      1
their_6         ds      1
their_20        ds      1

; ------------------------------------------------------------------- the entries
        org     p:CODE
        jmp     >period                 ; what the flight's program calls
        jmp     >begun
        jmp     >other
        jmp     >open
        jmp     >fold
        dc      0                       ; `unfolded`

; The flight's program is new.
begun   clr     a
        move    a1,x:>unfolded
        rts

; A picture's memory becomes ours.  Changes a, b, x, y, r0-r5
open    move    x:>unfolded,a
        move    #>1,x0
        tst     a       x0,x:>unfolded
        jne     >op_done
        move    #>HOT,r1                ; the flight's part of the internal memory that `period` takes away
        move    #>THEIR_P,r0
        do      #256,op_their_p
        movem   p:(r1)+,x0
        move    x0,x:(r0)+
op_their_p
        move    #>LOUDER,r1
        move    #>THEIR_RAW,r0
        do      #672,op_their_raw
        move    x:(r1)+,x0
        move    x0,x:(r0)+
op_their_raw
        move    #>STORE,r5
        move    #>PLACE,r0
        do      #KEPT,op_kept
        move    y:(r5)+,x0
        move    x0,x:(r0)+
op_kept
        move    #>GAIN_TABLE,r0
        do      #512,op_gain
        move    y:(r5)+,x0
        move    x0,x:(r0)+
op_gain
        move    x:>GAIN_TABLE,x0
        move    #>LOUDER,r0
        rep     #160
        move    x0,x:(r0)+
; the sine's positive half: up, and down again
        move    #>QUARTER,r0
        move    #>WAVES,r1
        move    #>WAVES+511,r2
        move    #>$0fff00,x1
        do      #128,op_quarter
        move    x:(r0)+,a
        tfr     a,b
        rep     #4
        lsr     a
        and     x1,a
        move    a1,y:(r1)+
        move    a1,y:(r2)-
        rep     #8
        lsl     b
        and     x1,b
        move    b1,y:(r1)+
        move    b1,y:(r2)-
op_quarter
; the first wave is that and its negative, the third that twice, the second that and nothing
        move    #>WAVES,r0
        move    #>WAVES+$200,r1
        move    #>WAVES+$400,r2
        move    #>WAVES+$600,r3
        move    #>WAVES+$800,r4
        move    #>$ffff00,x1
        clr     b
        do      #512,op_half
        move    y:(r0)+,a
        move    a1,y:(r2)+
        move    a1,y:(r3)+
        not     a       b1,y:(r4)+
        and     x1,a
        move    a1,y:(r1)+
op_half
; the last: its first quarter and nothing, twice
        move    #>WAVES,r0
        move    #>WAVES+$a00,r1
        move    #>WAVES+$b00,r2
        move    #>WAVES+$c00,r3
        move    #>WAVES+$d00,r4
        do      #256,op_done
        move    y:(r0)+,a
        move    a1,y:(r1)+
        move    a1,y:(r3)+
        move    b1,y:(r2)+
        move    b1,y:(r4)+
op_done
        rts

; And theirs again.
fold    move    x:>unfolded,a
        clr     b
        tst     a       b1,x:>unfolded
        jeq     >fo_done
        move    #>PLACE,r0
        move    #>STORE,r5
        do      #CHANGED,fo_kept
        move    x:(r0)+,x0
        move    x0,y:(r5)+
fo_kept
        move    #>THEIR_RAW,r0
        move    #>LOUDER,r1
        do      #672,fo_done
        move    x:(r0)+,x0
        move    x0,x:(r1)+
fo_done
        rts

; Another program for the flight: a word says that it can come.  Then it comes as it is loaded at the start: how many
; words, where, 0 X, 1 Y, 2 P; 0 ends it, and it starts.
other   movep   #0,x:<<M_HCR
        jclr    #1,x:<<M_HSR,*
        movep   #>$4f4b21,x:<<M_HTX
ot_next jsr     >ot_word
        tst     a
        jeq     >$0000
        move    a1,x1
        jsr     >ot_word
        move    a1,x0
        jsr     >ot_word
        move    a1,r0
        do      x1,ot_block
        jsr     >ot_word
        jset    #0,x0,ot_y
        jset    #1,x0,ot_p
        move    a1,x:(r0)+
        jmp     >ot_put
ot_y    move    a1,y:(r0)+
        jmp     >ot_put
ot_p    movem   a1,p:(r0)+
ot_put  nop
ot_block
        jmp     >ot_next
ot_word jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,a
        rts

; r6 = the number of events in the flight's queue, m6 = its size, the events behind it: twelve bits for the sample that
; it comes before and twelve for an address, then the value.  Ends with r6 behind them.  Changes all but r7, which goes on.
period  move    r6,x0                   ; the number may still be on the way, and the events
pe_wait move    r7,a
        cmp     x0,a
        jeq     >pe_wait
        move    x:(r6)+,a
        asl     a       r6,x:their_6
        move    a1,x:their_n
        move    a1,n6
        move    #QUEUE_SIZE-1,n7
        move    a1,x1
        move    r6,x0
pe_all  move    r7,a                    ; so many are there
        sub     x0,a    n7,y0
        and     y0,a
        move    a1,a
        cmp     x1,a
        jlt     >pe_all
; the host's words go through r6 now
        bclr    #0,x:<<M_HCR
        nop
        nop
        nop
        nop
        move    r7,r6
        move    #-1,m7
        movem   p:$0020,x0
        move    x0,x:their_20
        movem   p:pe_by_6,x0
        movem   x0,p:$0020
        bset    #0,x:<<M_HCR
; the flight's internal memories to the external one, and ours from there
        move    #>THEIR_X,r0
        move    #>THEIR_Y,r5
        move    #0,r1
        do      #64,pe_their_l
        move    l:(r1)+,x
        move    x1,x:(r0)+
        move    x0,x:(r5)+
pe_their_l
        do      #32,pe_their_x
        move    x:(r1)+,x0
        move    x0,x:(r0)+
pe_their_x
        move    #>MINE,r0
        move    #0,r1
        do      #48,pe_my_x
        move    x:(r0)+,x0
        move    x0,x:(r1)+
pe_my_x
        move    #HIST_BASE,r1
        do      #10,pe_my_hist
        move    x:(r0)+,x1
        move    x:(r0)+,x0
        move    x,l:(r1)+
pe_my_hist
        move    #FIR,r5
        move    #>fir,r1
        do      #7,pe_fir
        movem   p:(r1)+,x0
        move    x0,y:(r5)+
pe_fir
        move    #>hot_image,r0
        move    #>HOT,r1
        do      #HOT_SIZE,pe_hot
        movem   p:(r0)+,x0
        movem   x0,p:(r1)+
pe_hot
        move    #>STEPS,r0
        move    #DECAY_TABLE,r1
        do      #64,pe_steps
        move    x:(r0)+,x1
        move    x:(r0)+,x0
        move    x,l:(r1)+
pe_steps
; the last samples of the period before, then the 24 blocks of this one
        move    #>TAIL,r0
        move    #WIDE,r2
        do      #TAPS,pe_tail
        move    x:(r0)+,x0
        move    x0,x:(r2)+
pe_tail
        move    #>PCM,r0
        move    x:their_6,x0
        move    r0,x:<pcm_pointer
        move    x0,x:<event_read
        move    x:their_n,a
        asr     a
        move    a1,x:<event_count
        clr     a
        move    a1,x:<frame_index
        do      #PERIOD_BLOCKS,pe_blocks
        jsr     >block
        nop
pe_blocks
        move    #WIDE,r0
        move    #>TAIL,r2
        do      #TAPS,pe_last
        move    x:(r0)+,x0
        move    x0,x:(r2)+
pe_last
; back
        move    #>MINE,r0
        move    #0,r1
        do      #48,pe_kept_x
        move    x:(r1)+,x0
        move    x0,x:(r0)+
pe_kept_x
        move    #HIST_BASE,r1
        do      #10,pe_kept_hist
        move    l:(r1)+,x
        move    x1,x:(r0)+
        move    x0,x:(r0)+
pe_kept_hist
        move    #>THEIR_X,r0
        move    #>THEIR_Y,r5
        move    #0,r1
        do      #64,pe_back_l
        move    x:(r0)+,x1
        move    x:(r5)+,x0
        move    x,l:(r1)+
pe_back_l
        do      #32,pe_back_x
        move    x:(r0)+,x0
        move    x0,x:(r1)+
pe_back_x
        move    x:<THEIR_CLEAR,x0
        move    #DECAY_TABLE,r5
        rep     #64
        move    x0,y:(r5)+
        move    #>THEIR_P,r0
        move    #>HOT,r1
        do      #HOT_SIZE,pe_back_p
        move    x:(r0)+,x0
        movem   x0,p:(r1)+
pe_back_p
        bclr    #0,x:<<M_HCR
        nop
        nop
        nop
        nop
        move    r6,r7
        move    #QUEUE_SIZE-1,m7
        move    x:their_20,x0
        movem   x0,p:$0020
        bset    #0,x:<<M_HCR
        move    x:their_n,n6
        move    x:their_6,r6
        move    #>PCM,r0
        move    (r6)+n6
        do      #PERIOD/2,pe_sent
        jclr    #1,x:<<M_HSR,*
        movep   x:(r0)+,x:<<M_HTX
        nop
pe_sent
        rts
pe_by_6 movep   x:<<M_HRX,x:(r6)+

; A block: the envelopes and both slow oscillators take a step at its begin, and an event is heard at its sample.
block   move    x:<frame_index,a
        move    x:<c_block,x0
        add     x0,a    x:<c_one,x0
        move    a1,x:<block_end
        move    x0,x:<control_tick
        move    #WIDE+TAPS,r2
        nop
        move    r2,x:<out_pointer
bl_span jsr     >events
        move    #MIX_RING,r5
        clr     a
        do      x:<span_frames,bl_empty
        move    a,y:(r5)+
bl_empty
        jsr     >block_boundary
; the mix, four times as large and limited: what the 68030 gets is half of the DAC's range, the other half is the effects'
        move    x:<out_pointer,r2
        move    #MIX_RING,r5
        move    x:<master_gain,y0
        move    y:(r5)+,y1
        mpyr    y0,y1,a y:(r5)+,y1
        asl     a
        asl     a
        do      x:<span_frames,bl_out
        mpyr    y0,y1,a a,x:(r2)+       y:(r5)+,y1
        asl     a
        asl     a
bl_out
        move    r2,x:<out_pointer
        clr     a
        move    a1,x:<control_tick
        move    x:<frame_index,a
        move    x:<span_frames,x0
        add     x0,a    x:<block_end,x0
        cmp     x0,a    a1,x:<frame_index
        jlt     >bl_span
        jmp     <half_rate

; The events that are due; then how many samples there are to the next one or to the block's end.
events  move    x:<event_read,r0
        move    x:<event_count,a
        tst     a       x:<block_end,b
        jeq     >ev_none
        move    #QUEUE_SIZE-1,m0
        move    a1,n1                   ; still to come
ev_one  move    x:(r0),x1
        move    #>$000800,y0
        mpy     x1,y0,a x:<frame_index,x0
        move    a1,a                    ; its sample
        cmp     x0,a    #>$000fff,x0
        jgt     >ev_later
        tfr     x1,a    (r0)+
        and     x0,a    #>EVENT_OPS,x0
        move    a1,a
        cmp     x0,a    #>OP_BASE-EVENT_OPS,x0
        jlt     >ev_low
        add     x0,a
ev_low  move    a1,r1
        move    x:(r0)+,x0
        move    x0,x:(r1)
        move    n1,a
        move    x:<c_one,x0
        sub     x0,a
        move    a1,n1
        jne     >ev_one
        jmp     >ev_all
ev_later
        cmp     a,b
        tgt     a,b
ev_all  move    n1,x:<event_count
        move    #-1,m0
        move    r0,x:<event_read
ev_none move    x:<frame_index,x0
        sub     x0,b    #>$0003ff,y0
        move    b1,x:<span_frames
        move    b1,x1
        mpy     x1,y0,a
        asr     a
        move    a0,x:<silent_step
        rts

fir     dc      $00c000,$f9c000,$258000,$258000,$f9c000,$00c000,$400000     ; 3, -25, 150, 150, -25, 3, 256 / 512

;<<MACROS>>
;<<BOUNDARY>>
;<<COLD>>

; A span that an event starts inside a block: every operator by op_inside
bb_inside
        movem   p:bi_always,x0
        movem   x0,p:sy_at_mod
        movem   x0,p:sy_at_car
        movem   x0,p:sy_at_alone
        movem   p:bi_inside,x0
        movem   x0,p:op_boundary
        movem   p:bi_inside+1,x0
        movem   x0,p:op_boundary+1
        jsr     <synth_channels
        movem   p:bi_if,x0
        movem   x0,p:sy_at_mod
        movem   x0,p:sy_at_car
        movem   x0,p:sy_at_alone
        movem   p:bi_boundary,x0
        movem   x0,p:op_boundary
        movem   p:bi_boundary+1,x0
        movem   x0,p:op_boundary+1
        rts
bi_always
        jmp     >op_slow
bi_if   jne     >op_slow
bi_inside
        jmp     >op_inside
bi_boundary                             ; op_boundary's own
        move    x:(r1)+,a
        move    x:(r1)+,b

;<<OPERATOR>>
hot_image
; ============================================= internal, in place of what the flight has there
        org     p:HOT,p:hot_image
;<<HOT>>
; A block from 49170 samples a second to 24585: eleven taps, every second one 0 but for the middle; the same from both
; sides, so that every second sample is made backwards.  Then 16 bits, for the 68030.
half_rate
        move    #<WIDE,r0
        move    #<WIDE+TAPS/2,r3
        move    x:<pcm_pointer,r2
        move    #<FIR,r5
        move    #<6,m5
        move    #<2,n0
        move    #<2,n3
        move    x:<c_eighth,y1
        move    x:(r0)+n0,x0    y:(r5)+,y0
        do      #BLOCK_FRAMES/4,hr_done
        mpy     x0,y0,a x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r3)+n3,x0    y:(r5)+,y0
        macr    x0,y0,a #>-2,n0
        move    a,x1
        mpyr    x1,y1,b x:(r0)+n0,x0    y:(r5)+,y0
        mpy     x0,y0,a b1,x:(r2)+
        move    x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r0)+n0,x0    y:(r5)+,y0
        mac     x0,y0,a x:(r0)+,x0      y:(r5)+,y0
        mac     x0,y0,a x:(r3)+n3,x0    y:(r5)+,y0
        macr    x0,y0,a #<2,n0
        move    a,x1
        mpyr    x1,y1,b (r0)+
        move    b1,x:(r2)+
        move    x:(r0)+n0,x0    y:(r5)+,y0
hr_done
        move    r2,x:<pcm_pointer
        move    #-1,m5
        move    #<WIDE+BLOCK_FRAMES,r0  ; the last ones come first in the next block
        move    #<WIDE,r2
        do      #TAPS,hr_tail
        move    x:(r0)+,x0
        move    x0,x:(r2)+
hr_tail
        rts
hot_end
HOT_SIZE        equ     hot_end-HOT

        end
