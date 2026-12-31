; The sound cards of the PC on the Falcon.  Target: Falcon030, MC68030, DSP56001 with F030OPL2's synthesizer
; (translate/opl.py).
;
; DOS: both drivers that the game loads, A32SBFM.DLL for the music and A32SBDG.DLL for the effects, are translated
; like the game itself (translate/drivers.py).  What they do to the card ends here: the Ad Lib's registers go to the
; DSP, and of the Sound Blaster there is as much as they use: reset, the rate, a block of samples by DMA with its
; interrupt, pause and resume.  The samples go to the DSP, too.  translate/pc/hw.c has the same card in C.
;
; Registers as in host.s.  Who runs when: the clock and the DSP's own interrupt (timer and dsp in host.s) feed the DSP at IPL 5;
; the clock also calls the drivers' interrupts.

DSPICR  equ     $ffffa200
DSPISR  equ     $ffffa202
DSPIVR  equ     $ffffa203
DSPDATA equ     $ffffa204
SBSTACK equ     $2000                   ; the PC's stack for the card's interrupt, downwards from here: below LOWMEM
OPL_DELAY equ   4*768                   ; frames from a write to its sound: 62 ms
DSPVEC  equ     $70                     ; the interrupt vector that the DSP gives, one that nobody has
PARTS   equ     192                     ; samples in a period of the DSP's stream, 12292.48 a second

; The DSP is made ready before the game starts: the tables go through the memory of the screen.
opl_open:
        movem.l d2-d7/a2-a6,-(a7)
        clr.w   -(a7)
        pea     opl_name(pc)
        GEMDOS  $3d,8                   ; Fopen
        move.l  d0,d7
        bmi     .none
        pea     shown
        move.l  #WIDE*HIGH,-(a7)
        move.w  d7,-(a7)
        GEMDOS  $3f,12                  ; Fread
        move.l  d0,d6
        move.w  d7,-(a7)
        GEMDOS  $3e,4                   ; Fclose
        cmp.l   #1000,d6
        ble.s   .clear
        XBIOS   128,2                   ; Locksnd
        subq.l  #1,d0
        bne.s   .clear
        st      snd_locked
        lea     shown,a0
        jsr     opl_host_boot
        tst.l   d0
        bne.s   .clear
        jsr     opl_host_start
        st      opl_there
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.l  DSPVEC*4.w,old_dsp
        move.l  #dsp,DSPVEC*4.w
        move.b  DSPIVR.w,old_ivr
        move.b  #DSPVEC,DSPIVR.w
        move.w  (a7)+,sr
.clear  lea     shown,a0
        move.w  #WIDE*HIGH/16-1,d0
.long   clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d0,.long
.none   movem.l (a7)+,d2-d7/a2-a6
        rts

opl_close:
        tst.b   opl_there
        beq.s   .free
        sf      opl_there
        move.w  sr,-(a7)
        move.w  #$2700,sr
        move.b  #0,DSPICR.w
        move.b  old_ivr,DSPIVR.w
        move.l  old_dsp,DSPVEC*4.w
        move.w  (a7)+,sr
        jsr     opl_host_stop
.free   tst.b   snd_locked
        beq.s   .none
        sf      snd_locked
        XBIOS   129,2                   ; Unlocksnd
.none   rts
opl_name: dc.b  "OPLDATA.BIN",0
        even

; ---- what the drivers do to the cards -----------------------------------------------------
; DOS: A32SBFM.DLL 0x13B6: register BL becomes CL.  Leaves EAX as the original does, and the other registers alone
rt_opl: ifd     TEST
        move.b  d1,d6
        lsl.w   #8,d6
        move.b  d2,d6
        bsr     test_write
        endc
        cmp.b   #4,d1
        bhi.s   .sound
        cmp.b   #2,d1
        bhs.s   .timer                  ; its two timers: only the search for a card looks at them
.sound  tst.b   opl_mute
        bne.s   .out
        movem.l d1-d2,-(a7)
        move.b  d1,d0
        move.b  d2,d1
        jsr     opl_host_write
        movem.l (a7)+,d1-d2
        bra.s   .out
.timer  move.b  d1,opl_index
        move.b  d2,d0
        bsr     out_opl_timer
.out    clr.w   d0
        rts

; DOS: A32SBDG.DLL 0x338: wait for so many of the screen's retraces.  What it leaves in the registers nobody reads.
; A program that is called by an interrupt goes on at once: there the retraces would not be counted.
rt_retraces:
        move.w  sr,d6
        and.w   #$700,d6
        cmp.w   #$400,d6
        bhs.s   .rts
        move.l  -12(a4),d6              ; [ebp+8]
        beq.s   .rts
        add.l   vbls,d6
.wait   cmp.l   vbls,d6
        bhi.s   .wait
.rts    rts

PORT    macro
        dc.w    \2-sound_ports,\1
        endm
sound_ports:                            ; OUT
        PORT    $22c,out_command
        PORT    $0c,out_flip
        PORT    $02,out_address
        PORT    $83,out_page
        PORT    $228,out_opl_index
        PORT    $229,out_opl
        PORT    $226,out_reset
        dc.l    0                       ; the block's length for the DMA is the one that the card is told: no $03

; from rt_out (host.s): d7.w = the port, d0.b = the value.  Changes d6 d7 a0-a2
sound_out:
        lea     sound_ports(pc),a0
.find   move.l  (a0)+,d6
        beq.s   .rts
        cmp.w   d7,d6
        bne.s   .find
        swap    d6
        jmp     sound_ports(pc,d6.w)
.rts    rts

out_flip: sf    dma_high
        rts
out_address:
        tst.b   dma_high
        bne.s   .high
        move.b  d0,sb_dma+3
        st      dma_high
        rts
.high   move.b  d0,sb_dma+2
        sf      dma_high
        rts
out_page: move.b d0,sb_dma+1
        rts

out_reset:
        tst.b   d0
        beq.s   .done
        st      sb_reset
        rts
.done   tst.b   sb_reset
        beq.s   .rts
        sf      sb_reset
        clr.l   sb_left
        clr.b   sb_more
        sf      sb_paused
        sf      sb_pending
        st      sb_answer               ; $AA is there to be read
.rts    rts

; a byte for the card: a command, or what belongs to the last one
out_command:
        tst.b   sb_more
        bne.s   .value
        move.b  d0,sb_command
        cmp.b   #$14,d0
        beq.s   .two
        cmp.b   #$40,d0
        beq.s   .one
        cmp.b   #$d0,d0
        beq.s   .pause
        cmp.b   #$d4,d0
        bne.s   .rts                    ; D1, D3: the loudspeaker on and off
        sf      sb_paused
        rts
.pause  tst.l   sb_left
        beq.s   .rts
        st      sb_paused
.rts    rts
.two    move.b  #2,sb_more
        rts
.one    move.b  #1,sb_more
        rts
.value  move.w  sb_value,d6
        lsl.w   #8,d6
        move.b  d0,d6
        move.w  d6,sb_value
        subq.b  #1,sb_more
        bne.s   .rts
        cmp.b   #$40,sb_command
        bne.s   .start
        move.w  #256,d6
        moveq   #0,d7
        move.b  d0,d7
        sub.w   d7,d6                   ; Hz = 1000000 / this
        moveq   #0,d7
        move.w  d6,d7
        move.l  #5331390,d6             ; 1000000 / 12292.48 * 65536
        divu.l  d7,d6
        move.l  d6,sb_step
        rts
.start  moveq   #0,d6
        move.w  sb_value,d6
        ror.w   #8,d6                   ; the low byte came first
        addq.l  #1,d6                   ; the card is told one less
        ifd     TEST
        bsr     test_block
        endc
        lea     B-1,a0
        sub.l   sb_dma,a0
        move.l  a0,sb_at
        clr.w   sb_part
        sf      sb_paused
        move.l  d6,sb_left              ; last: from here on it plays
        rts

out_opl_index:
        move.b  d0,opl_index
        rts
out_opl: move.b opl_index,d6
        cmp.b   #2,d6
        blo.s   .sound
        cmp.b   #4,d6
        bls.s   out_opl_timer
.sound  ifd     TEST
        lsl.w   #8,d6
        move.b  d0,d6
        bsr     test_write
        endc
        tst.b   opl_mute
        bne.s   .rts
        movem.l d0-d2,-(a7)
        move.b  d0,d1
        move.b  opl_index,d0
        jsr     opl_host_write
        movem.l (a7)+,d0-d2
.rts    rts
; The first timer has always run out as soon as somebody looks.
out_opl_timer:
        cmp.b   #4,opl_index
        bne.s   .rts
        tst.b   d0
        bmi.s   .off                    ; both are to be forgotten
        moveq   #$41,d6
        and.b   d0,d6
        cmp.b   #$01,d6                 ; started, and to be seen
        beq.s   .on
.off    move.b  #6,opl_status
        rts
.on     move.b  #$c6,opl_status
.rts    rts

; from rt_in (host.s): d7.w = the port -> d0.b
sound_in:
        sub.w   #$228,d7
        beq.s   .opl
        subq.w  #$22a-$228,d7
        beq.s   .answer
        subq.w  #$22c-$22a,d7
        beq.s   .ready
        subq.w  #$22e-$22c,d7
        bne.s   .nobody
        move.b  #$7f,d0                 ; this tells the card that its interrupt was seen
        tst.b   sb_answer
        beq.s   .rts
.nobody st      d0
.rts    rts
.opl    move.b  opl_status,d0
        rts
.answer tst.b   sb_answer
        beq.s   .nobody
        sf      sb_answer
        move.b  #$aa,d0
        rts
.ready  move.b  #$7f,d0
        tst.l   sb_left
        beq.s   .rts
        tst.b   sb_paused
        bne.s   .rts
        not.b   sb_busy                 ; while a block plays it is busy now and then: a pause waits to see it
        bne.s   .nobody
        rts

; ---- the samples --------------------------------------------------------------------------
; Those of the DSP's next period, 192 of 24 bits.  From the stream's host (opl.py), with its registers d0-d3 a0-a1
; free.  While they come the DSP can do nothing else, so they are made before, when it is asked for the period
; (card_make); only what starts to play after that is made while it waits.
; Are there any?  d0.l = 0 or 1
card_flag:
        tst.b   card_made
        bne.s   .there
        bsr.s   card_make
.there  moveq   #0,d0
        move.b  card_made,d0
        neg.b   d0
        rts
; They go to the DSP, if there are any.
card_send:
        tst.b   card_made
        beq.s   .rts
        sf      card_made
        lea     DSPISR.w,a0
        lea     card_wave,a1
        moveq   #PARTS/2-1,d1
.a      btst    #1,(a0)
        beq.s   .a
        move.l  (a1)+,DSPDATA.w
.b      btst    #1,(a0)
        beq.s   .b
        move.l  (a1)+,DSPDATA.w
        dbra    d1,.a
.rts    rts

; Between two of the card's samples lies a straight line; the last of a block stays.
card_make:
        tst.l   sb_left
        beq.s   .not
        tst.b   sb_paused
        beq.s   .make
.not    rts
.make   st      card_made
        movem.l d4-d7/a2-a4,-(a7)
        lea     card_wave,a3
        lea     $200000,a1              ; what the card takes for silence, 128, << 14
        move.w  #PARTS,a4               ; still to go
.part   moveq   #0,d2
        move.w  sb_part,d2              ; 65536ths of a sample
        move.l  sb_step,d4
        move.l  sb_left,d1
        subq.l  #1,d1
        bne.s   .lines                  ; until the last one
        moveq   #1,d1
.lines  moveq   #0,d3
        move.w  a4,d3
        cmp.l   #4096,d1                ; more than a period can take
        bhs.s   .all
        swap    d1
        sub.l   d2,d1
        add.l   d4,d1
        subq.l  #1,d1
        divu.l  d4,d1                   ; as many begin before it
        cmp.l   d3,d1
        bhs.s   .all
        move.l  d1,d3
.all    sub.w   d3,a4
        move.l  sb_at,d6
        move.l  d4,d5
        clr.w   d5
        swap    d5
        cmp.l   #1,sb_left
        beq.s   .last
        subq.w  #1,d3
        bmi.s   .end
.line   move.l  d6,a0
        moveq   #0,d0
        moveq   #0,d1
        move.b  (a0),d0
        move.b  -1(a0),d1
        sub.w   d0,d1
        swap    d0
        move.w  d2,d7
        lsr.w   #1,d7
        muls.w  d7,d1
        lsr.l   #2,d0
        asr.l   #1,d1
        add.l   d0,d1
        sub.l   a1,d1
        move.l  d1,(a3)+
        add.w   d4,d2
        subx.l  d5,d6
        dbra    d3,.line
        bra.s   .end
.last   move.l  d6,a0
        moveq   #0,d0
        move.b  (a0),d0
        swap    d0
        lsr.l   #2,d0
        sub.l   a1,d0
        bra.s   .l
.w2     move.l  d0,(a3)+
        add.w   d4,d2
        subx.l  d5,d6
.l      dbra    d3,.w2
.end    move.w  d2,sb_part
        move.l  sb_at,d0
        move.l  d6,sb_at
        sub.l   d6,d0                   ; so many are gone
        move.l  sb_left,d1
        sub.l   d0,d1
        bhi.s   .plays
        clr.l   sb_left                 ; the block is done: the card says so,
        st      sb_pending
        bsr     sb_deliver              ; and the driver may start another
        tst.l   sb_left
        beq.s   .rest
        bra.s   .next
.plays  move.l  d1,sb_left
.next   move.w  a4,d0
        bne     .part
        bra.s   .out
.rest   move.w  a4,d3
        moveq   #0,d0
        bra.s   .r
.zero   move.l  d0,(a3)+
.r      dbra    d3,.zero
.out    movem.l (a7)+,d4-d7/a2-a4
        rts

; The card's interrupt, once the game lets it come: not while the PC's interrupt flag is off, but the clock's own
; may be at work, which takes longer here than there and has nothing to do with the effects.  At IPL 5 or above.
sb_deliver:
        tst.b   sb_in
        bne.s   .not
        tst.b   (rt_if).l
        bne.s   .now
        tst.w   B-AIL_BUSY-2
        bne.s   .now
.not    rts
.now    sf      sb_pending
        tst.l   sb_vector
        beq.s   .not
        movem.l d0-d7/a0-a6,-(a7)
        st      sb_in
        move.b  (rt_if).l,-(a7)
        move.b  (rt_df).l,-(a7)
        move.w  (rt_es).l,-(a7)
        sf      (rt_if).l
        sf      (rt_df).l
        lea     B,a5
        lea     B-A3L,a3
        lea     B-SBSTACK,a6
        move.l  sb_vector,d7
        bsr     rt_icall
        move.w  (a7)+,(rt_es).l
        move.b  (a7)+,(rt_df).l
        move.b  (a7)+,(rt_if).l
        sf      sb_in
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- SOUND.CFG ----------------------------------------------------------------------------
; The game reads from it which drivers to load, where the cards are, and what is switched on.  a1 = its name.  The
; switches are the player's, the cards are those that are here, whatever the file names.  Without the DSP all is off.
; Effects without music: the drivers would lie at other places than the translation has them for, so the game does
; play its music, and nobody hears it.
CFGSIZE equ     59
CFG_SWITCH equ  $14                     ; bit 0: effects, bit 3: no music
NOMUSIC equ     8
sound_config:
        move.l  d3,-(a7)
        clr.w   config+CFG_SWITCH       ; the byte and its neighbour
        move.b  #1,config+CFG_SWITCH    ; if there is no file
        clr.w   -(a7)
        move.l  a1,-(a7)
        GEMDOS  $3d,8                   ; Fopen
        move.l  d0,d3
        bmi.s   .none
        pea     config
        pea     CFGSIZE.w
        move.w  d3,-(a7)
        GEMDOS  $3f,12
        move.w  d3,-(a7)
        GEMDOS  $3e,4
.none   moveq   #1+NOMUSIC,d3
        and.b   config+CFG_SWITCH,d3
        tst.b   opl_there
        bne.s   .there
        moveq   #NOMUSIC,d3
.there  lea     config_off(pc),a0
        cmp.b   #NOMUSIC,d3
        beq.s   .copy
        lea     config_on(pc),a0
        bclr    #3,d3
        sne     opl_mute
.copy   lea     config,a1
        moveq   #CFGSIZE-1,d0
.byte   move.b  (a0)+,(a1)+
        dbra    d0,.byte
        move.b  d3,config+CFG_SWITCH
        move.l  (a7)+,d3
        rts

config_on:                              ; for music and for effects: port, IRQ, two DMA channels, the type
        rept    2
        dc.b    $20,2,5,0,1,0,1,0,$66,0
        endr
        dc.b    0,0
        dc.b    "a32sbfm.dll",0,0,0
        dc.b    "a32sbdg.dll",0,0,0
        dc.b    1,0,4,0,6,0,7,0,0
config_off:                             ; as the game's own SOUND.EXE writes it for "No Sound"
        rept    2
        dc.b    $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff,$71,0
        endr
        dc.b    NOMUSIC
        ds.b    31
        dc.b    4
        ds.b    59-53
        even

        cnop    0,4
old_dsp: ds.l   1
opl_clock: ds.l 1                       ; frames of 49170 a second, counted by the clock (host.s)
opl_ahead: ds.l 1                       ; from there to the frame of the stream at which a write now is heard (opl.py)
opl_stamp: ds.l 1                       ; that frame for the clock's interrupt that is at work, or 0
opl_last: ds.l  1                       ; and for the last write
sb_vector: ds.l 1                       ; the driver's handler, linear (dos.s)
sb_dma: ds.l    1                       ; linear address
sb_at:  ds.l    1                       ; the sample that plays, here
sb_step: dc.l   $10000                  ; samples of the card in one of the DSP's, 16.16
sb_left: ds.l   1                       ; 0: nothing plays
sb_part: ds.w   1
sb_value: ds.w  1
opl_there: ds.b 1
snd_locked: ds.b 1
opl_mute: ds.b  1                       ; the player wants no music
opl_busy: ds.b  1                       ; the DSP or the registers are at work: the clock leaves them alone
opl_missed: ds.b 1                      ; and could not feed the DSP
opl_index: ds.b 1
opl_status: dc.b 6
sb_more: ds.b   1                       ; bytes that the command still wants
sb_command: ds.b 1
sb_answer: ds.b 1
sb_reset: ds.b  1
sb_busy: ds.b   1
sb_paused: ds.b 1
sb_pending: ds.b 1                      ; the card has something to say
old_ivr: ds.b   1
card_made: ds.b 1                       ; card_wave holds the next period
sb_in:  ds.b    1
dma_high: ds.b  1
config: ds.b    CFGSIZE
        cnop    0,4
card_wave: ds.l PARTS
