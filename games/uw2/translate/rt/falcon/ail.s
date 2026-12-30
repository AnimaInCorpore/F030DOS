; The sound library on the Falcon.  Target: Falcon030, MC68030, DSP56001 with F030OPL2's
; synthesiser (translate/opl.py).
;
; DOS: AIL 0x25BC0 to 0x25E9D, which finds a function of a loaded driver by its number.  Music:
; the Ad Lib driver DM02.ADV, translated like the game (image.py), at DRVSEG:0000, where it is
; copied to when the game registers it; its register writes go to the DSP.  Effects: what the
; Sound Blaster drivers do with two buffers, written by hand; the samples go to the DSP, too.

MUS     equ     DRVSEG*16               ; the music driver's place, image.py
DRVDESC equ     $c7                     ; its description
FXDESC  equ     $73                     ; the one of DD01.ADV
SERVE   equ     fa8631                  ; its function 103, 35B1: called so often a second as it asks

; what a buffer or the player is doing
DAC_STOPPED equ 0
DAC_PAUSED equ  1
DAC_PLAYING equ 2
DAC_DONE equ    3

        rsreset
BU_DATA rs.l    1                       ; linear address
BU_LEN  rs.l    1
BU_RATE rs.w    1                       ; 256 - 1000000 / Hz
BU_PACK rs.w    1
BU_STATE rs.w   1
BU_SIZE rs.w    0

; d6 = segment and offset -> a0 the byte's place here, d6 linear.  Changes d7 a0
far_at: moveq   #0,d7
        move.w  d6,d7
        clr.w   d6
        swap    d6
        bsr     linear
        move.l  d6,-(a7)
        bsr     lin_host
        move.l  (a7)+,d6
        rts

; The DSP is made ready before the game starts: the tables go through the memory of the screen.
opl_open:
        clr.w   opl_there
        clr.w   -(a7)
        pea     opl_name(pc)
        GEMDOS  $3d,8                   ; Fopen
        move.l  d0,d7
        bmi     .none
        move.l  mirror,-(a7)
        move.l  #$40000,-(a7)
        move.w  d7,-(a7)
        GEMDOS  $3f,12                  ; Fread
        move.l  d0,d6
        move.w  d7,-(a7)
        GEMDOS  $3e,4                   ; Fclose
        cmp.l   #1000,d6
        ble     .none
        XBIOS   128,2                   ; Locksnd
        subq.l  #1,d0
        bne     .none
        move.w  #1,snd_locked
        move.l  mirror,a0
        jsr     opl_host_boot
        tst.l   d0
        bne     .none
        move.w  #1,opl_there
        jsr     opl_host_start          ; also without music: the DSP draws, too
        move.l  #opl_host_service,faces_sound
        st      faces_on
.none   rts

opl_close:
        jsr     opl_host_stop
        tst.w   snd_locked
        beq.s   .none
        XBIOS   129,2                   ; Unlocksnd
.none   rts
opl_name: dc.b  "OPLDATA.BIN",0
        even

; DOS: driver DM02.ADV 19EB: register BL becomes CL.  Keeps all but d6-d7 a0-a1
n_a6a6b:
        ifd     TEST
        jsr     test_write
        endc
        ifd     NOFM                    ; to hear the effects alone
        rts
        endc
        movem.l d0-d2,-(a7)
        move.b  d1,d0
        move.b  d2,d1
        jsr     opl_host_write
        movem.l (a7)+,d0-d2
        rts
; DOS: DM02.ADV 1A10 and 1A73: is there a card?
n_a6a90:
n_a6af3: moveq  #1,d0
        rts

; DOS: AIL_register_driver 0x25BC0(far driver) -> handle, or -1.  Music is 0, effects are 1.
n_25bc0:
        moveq   #-1,d0
        tst.w   opl_there
        beq     .out
        move.l  -4(a6),d6
        move.l  d6,d3
        bsr     far_at                  ; a0
        moveq   #0,d6
        move.w  -1(a0),d6               ; the table of its functions
        move.l  a0,a1
        sub.l   d6,a1
.find   move.w  -1(a1),d6
        subq.l  #4,a1
        cmp.w   #-1,d6
        beq     .music
        cmp.w   #120,d6                 ; only one for effects has this function
        bne     .find
        swap    d3
        move.w  d3,fx_seg
        moveq   #1,d0
        bra     .out
.music  move.l  a0,a1                   ; the driver that was translated, and no other
        move.w  #DRVSIZE-1,d6
        moveq   #0,d7
        moveq   #0,d3
.sum    move.b  (a1),d3
        subq.l  #1,a1
        rol.l   #1,d7
        add.l   d3,d7
        dbra    d6,.sum
        cmp.l   #DRVSUM,d7
        bne     .out
.at     lea     G-MUS+1,a1
        GREL    .at+2
        addq.l  #1,a0
        move.w  #DRVSIZE-1,d6
.copy   move.b  -(a0),-(a1)
        dbra    d6,.copy
        clr.w   g_quiet
        moveq   #0,d0
.out    rts

; DOS: AIL_describe_driver 0x25C78(handle) -> far pointer
n_25c78:
        tst.w   -2(a6)
        beq     fa7adb                  ; 100
        move.w  #FXDESC,d0
        move.w  fx_seg,d3
        rts
; DOS: AIL_detect_device 0x25C9E(handle, port, IRQ, DMA, DRQ)
n_25c9e: moveq  #1,d0
        rts

; DOS: AIL_init_driver 0x25CA4(handle, port, IRQ, DMA, DRQ).  The music's asks for a timer.
n_25ca4:
        tst.w   -2(a6)
        bne     .effects
        tst.w   opl_host_running
        bne.s   .runs
        jsr     opl_host_start
.runs
        movem.l d4-d5,-(a7)
        jsr     fa88ef                  ; 102
        movem.l (a7)+,d4-d5
        bsr     timer_new
        move.l  #SERVE,TI_CODE(a0)
        moveq   #0,d7
        move.w  G-(MUS+DRVDESC+$14+1),d7
        bsr     timer_hz
        move.l  a0,mus_timer
        move.w  sr,d1
        or.w    #$700,sr
        bsr     timer_go
        move.w  d1,sr
        moveq   #1,d0
        rts
.effects
        lea     fx_buffer,a0
        move.w  #DAC_DONE,BU_STATE(a0)
        move.w  #DAC_DONE,BU_STATE+BU_SIZE(a0)
        clr.w   fx_state
        move.w  #127,fx_volume
        move.w  #64,fx_pan
        bsr     fx_loud
        moveq   #1,d0
        rts

; DOS: AIL_shutdown_driver 0x25D56(handle, far text)
n_25d56:
        tst.w   -2(a6)
        bne     n_25db9
        move.l  mus_timer,d0
        beq     .none
        clr.l   mus_timer
        move.l  d0,a0
        clr.w   TI_STATE(a0)
        jmp     fa8a20                  ; 104
.none   rts

; the rest of the music's: the driver's own, by the same arguments
TOLD    macro                           ; number: with TEST the call is among the writes, as register FF
        ifd     TEST
        exg     d1,d6
        move.w  d2,d7
        moveq   #-1,d1
        move.b  #\1,d2
        jsr     test_write
        move.w  d7,d2
        exg     d1,d6
        endc
        endm
n_25de3: TOLD   150
        jmp     fa8aae                  ; 150 AIL_state_table_size
n_25de9: TOLD   151
        jmp     fa8b0d                  ; 151 AIL_register_sequence
n_25def: TOLD   152
        jmp     fa8c53                  ; 152 AIL_release_sequence_handle
n_25df5: TOLD   153
        jmp     fa6cea                  ; 153 AIL_default_timbre_cache_size
n_25dfb: TOLD   154
        jmp     fa6d01                  ; 154 AIL_define_timbre_cache
n_25e01: TOLD   155
        jmp     fa6d47                  ; 155 AIL_timbre_request
n_25e07: TOLD   156
        jmp     fa6eec                  ; 156 AIL_install_timbre
n_25e19: TOLD   159
        jmp     fa6cb9                  ; 159 AIL_timbre_status
n_25e1f: TOLD   170
        jmp     fa8c97                  ; 170 AIL_start_sequence
n_25e25: TOLD   171
        jmp     fa8d2c                  ; 171 AIL_stop_sequence
n_25e31: jmp     fa8db5                  ; 174 AIL_sequence_status
n_25e43: TOLD   177
        jmp     fa9008                  ; 177
n_25e49: TOLD   178
        jmp     fa8f94                  ; 178
n_25e73: TOLD   186
        jmp     fa7af9                  ; 186 AIL_send_channel_voice_message
n_25e91: TOLD   191
        jmp     fa9137                  ; 191
n_25e9d: TOLD   193
        jmp     fa91ba                  ; 193

; ---- effects ------------------------------------------------------------------------------
; DOS: AIL_index_VOC_block 0x25D89(handle, far file, marker, far description) -> found?
; DD01.ADV 0E5E: the block of samples behind the marker, -1: the first one.
n_25d89:
        move.l  -6(a6),d6
        bsr     far_at
        move.l  d6,d3
        add.l   a0,d3                   ; minus a place here, this is a linear address
        move.w  -8(a6),d1
        moveq   #-1,d2                  ; what an extended block said
        moveq   #0,d6
        move.w  -($14+1)(a0),d6
.next   sub.l   d6,a0
        moveq   #0,d0
        move.b  (a0),d0
        beq     .out                    ; the end: 0
        cmp.b   #8,d0
        beq     .extended
        cmp.b   #1,d0
        bne     .marker
        cmp.w   #-1,d1
        beq     .found
.marker cmp.b   #4,d0
        bne     .skip
        cmp.w   -5(a0),d1
        bne     .skip
        moveq   #-1,d1
.skip   moveq   #0,d6                   ; the length: three bytes at 1
        move.b  -3(a0),d6
        swap    d6
        move.w  -2(a0),d6
        addq.l  #4,d6
        bra     .next
.extended
        moveq   #0,d2
        move.b  -5(a0),d2               ; the rate
        swap    d2
        move.b  -6(a0),d2               ; the packing, and 0x80 for two channels
        cmp.b   #1,-7(a0)
        bne     .skip
        or.b    #$80,d2
        bra     .skip
.found  tst.l   d2
        bpl     .told
        moveq   #0,d2
        move.b  -4(a0),d2
        swap    d2
        move.b  -5(a0),d2
.told   move.l  d3,d1                   ; where the samples begin
        sub.l   a0,d1
        addq.l  #6,d1
        moveq   #0,d3                   ; the length without these two bytes
        move.b  -3(a0),d3
        swap    d3
        move.w  -2(a0),d3
        subq.l  #2,d3
        move.l  -12(a6),d6
        bsr     far_at
        move.w  d2,-1(a0)               ; the packing, the rate
        swap    d2
        move.w  d2,-3(a0)
        move.l  d1,d6
        and.w   #15,d6
        move.w  d6,-5(a0)
        lsr.l   #4,d1
        move.w  d1,-7(a0)
        move.l  d3,-11(a0)
        moveq   #1,d0
.out    rts

; DOS: AIL_register_sound_buffer 0x25D8F(handle, number, far description).  DD01.ADV 0FC9
n_25d8f:
        move.l  -8(a6),d6
        bsr     far_at
        bsr     fx_which                ; a1
        move.w  sr,d1
        or.w    #$700,sr
        move.w  -1(a0),BU_PACK(a1)
        move.w  -3(a0),BU_RATE(a1)
        moveq   #0,d6
        move.w  -7(a0),d6
        lsl.l   #4,d6
        moveq   #0,d7
        move.w  -5(a0),d7
        add.l   d7,d6
        move.l  d6,BU_DATA(a1)
        move.l  -11(a0),BU_LEN(a1)
        clr.w   BU_STATE(a1)
        move.w  d1,sr
        rts
; the number -4(a6) -> a1.  Keeps a0
fx_which:
        lea     fx_buffer,a1
        tst.w   -4(a6)
        beq.s   .this
        lea     BU_SIZE(a1),a1
.this   rts

; DOS: AIL_sound_buffer_status 0x25D9B(handle, number).  DD01.ADV 1038
n_25d9b:
        bsr     fx_which
        move.w  BU_STATE(a1),d0
        rts

; DOS: AIL_start_digital_playback 0x25DB3(handle).  DD01.ADV 1110
n_25db3:
        move.w  sr,d1
        or.w    #$700,sr
        cmp.w   #DAC_PLAYING,fx_state
        beq.s   .out
        bsr     fx_next
.out    move.w  d1,sr
        rts
; DOS: AIL_stop_digital_playback 0x25DB9(handle).  DD01.ADV 117D
n_25db9:
        lea     fx_buffer,a1
        move.w  sr,d1
        or.w    #$700,sr
        clr.w   fx_state
        move.w  #DAC_DONE,BU_STATE(a1)
        move.w  #DAC_DONE,BU_STATE+BU_SIZE(a1)
        move.w  d1,sr
        rts
; DOS: AIL_pause_digital_playback 0x25DBF(handle), AIL_resume_digital_playback 0x25DC5(handle)
n_25dbf:
        cmp.w   #DAC_PLAYING,fx_state
        bne.s   .out
        move.w  #DAC_PAUSED,fx_state
.out    rts
n_25dc5:
        cmp.w   #DAC_PAUSED,fx_state
        bne.s   .out
        move.w  #DAC_PLAYING,fx_state
.out    rts
; DOS: AIL_set_digital_playback_volume 0x25DCB(handle, 0 to 127), AIL_set_digital_playback_panpot
; 0x25DD7(handle, 0 to 127).  The Sound Blaster has neither; DD02.ADV gives the Sound Blaster
; Pro's mixer the volume times what the side gets (044C).  Here both sides' mean.
n_25dcb:
        move.w  -4(a6),fx_volume
        bra.s   fx_loud
n_25dd7:
        move.w  -4(a6),fx_pan

; the table of what a sample byte becomes: signed, louder or softer, as the DSP takes it
fx_loud:
        moveq   #127,d0
        and.w   fx_pan,d0
        moveq   #127,d6
        sub.w   d0,d6
        bsr.s   .side                   ; the right
        exg     d0,d6
        bsr.s   .side                   ; the left
        add.w   d6,d0                   ; to 254
        moveq   #127,d6
        and.w   fx_volume,d6
        mulu.w  d6,d0                   ; to 32258
        lsr.l   #7,d0                   ; to 252: the step from one sample byte to the next
        cmp.w   fx_scale,d0
        beq.s   .same
        move.w  d0,fx_scale
        lsl.l   #6,d0                   ; << 14 >> 8
        move.l  d0,d6
        lsl.l   #7,d6
        neg.l   d6                      ; 128 steps below nothing
        lea     fx_table,a0
        move.w  #255,d7
.byte   move.l  d6,(a0)+
        add.l   d0,d6
        dbra    d7,.byte
.same   rts
; DD02.ADV 00D2: two for each step up to the middle, then all of it
.side   add.w   d0,d0
        cmp.w   #126,d0
        bls.s   .low
        moveq   #127,d0
.low    rts

; the first buffer that waits begins, or the player is done.  Interrupts are out.  DD01.ADV 0AAA, 0AD1
fx_next:
        lea     fx_buffer,a1
        tst.w   BU_STATE(a1)
        beq.s   .this
        lea     BU_SIZE(a1),a1
        tst.w   BU_STATE(a1)
        beq.s   .this
        move.w  #DAC_DONE,fx_state
        rts
.this   move.w  #DAC_PLAYING,BU_STATE(a1)
        move.w  #DAC_PLAYING,fx_state
        move.l  a1,fx_now
        move.l  BU_LEN(a1),fx_left
.at     move.l  #G,d6
        GREL    .at+2
        sub.l   BU_DATA(a1),d6
        move.l  d6,fx_at
        moveq   #0,d7
        not.b   d7
        move.w  BU_RATE(a1),d6
        and.w   d7,d6
        sub.w   d6,d7
        addq.w  #1,d7                   ; Hz = 1000000 / this
        move.l  #5331390,d6             ; 1000000 / (49169.92 / 4) * 65536
        divu.l  d7,d6
        move.l  d6,fx_step
        rts

; The samples of the next period, straight to the DSP: none, or 192 of 24 bits at a quarter
; of 49170 Hz.  From the stream's host, interrupts out; may change d0-d3 a0-a1
HOSTISR equ     $ffffa202
HOSTDATA equ    $ffffa204
DSPSEND macro                           ; long
.w\@    btst    #1,HOSTISR.w
        beq.s   .w\@
        move.l  \1,HOSTDATA.w
        endm
dig_send:
        cmp.w   #DAC_PLAYING,fx_state
        beq.s   .on
        rts
.on     movem.l d4-d7/a2-a4,-(a7)
        lea     HOSTISR.w,a2
        lea     HOSTDATA.w,a3
        lea     fx_table,a4
        move.w  #192,d7
.part   move.l  fx_step,d4              ; how many come before the buffer ends
        move.l  fx_left,d0
        moveq   #0,d3
        move.w  d7,d3
        cmp.l   #4096,d0
        bcc.s   .all
        swap    d0
        sub.l   fx_part,d0
        add.l   d4,d0
        subq.l  #1,d0
        divu.l  d4,d0
        cmp.l   d3,d0
        bcc.s   .all
        move.l  d0,d3
.all    sub.w   d3,d7
        move.l  fx_part,d2
        move.l  d4,d5                   ; where that leads to
        mulu.l  d3,d5
        add.l   d2,d5
        moveq   #0,d6
        move.w  d5,d6
        move.l  d6,fx_part
        clr.w   d5
        swap    d5
        move.l  fx_at,d6
        move.l  d6,a1
        sub.l   d5,a1
        move.l  a1,fx_at
        sub.l   d5,fx_left
        move.l  d4,d5
        clr.w   d5
        swap    d5                      ; whole bytes of a step, d4 = the rest
        moveq   #0,d0
        subq.w  #1,d3
        bmi.s   .end
.sample move.l  d6,a1
        move.b  (a1),d0
        move.l  (a4,d0.w*4),d1
.wait   btst    #1,(a2)
        beq.s   .wait
        move.l  d1,(a3)
        add.w   d4,d2
        subx.l  d5,d6
        dbra    d3,.sample
.end    tst.l   fx_left
        bgt.s   .more
        move.l  fx_now,a1               ; this buffer is done
        move.w  #DAC_DONE,BU_STATE(a1)
        clr.l   fx_part
        move.w  d7,-(a7)
        bsr     fx_next
        move.w  (a7)+,d7
        cmp.w   #DAC_PLAYING,fx_state
        beq.s   .more
        moveq   #0,d0                   ; no other: nothing for the rest
        bra.s   .silent
.zero   DSPSEND d0
.silent dbra    d7,.zero
        bra.s   .out
.more   tst.w   d7
        bne     .part
.out    movem.l (a7)+,d4-d7/a2-a4
        rts

        cnop    0,4
fx_table: ds.l  256
fx_buffer: ds.b BU_SIZE*2
        cnop    0,4
fx_now: ds.l    1                       ; the buffer that plays
fx_at:  ds.l    1                       ; its next byte
fx_left: ds.l   1
fx_part: ds.l   1                       ; 65536ths of a byte
fx_step: ds.l   1
mus_timer: ds.l 1
fx_state: ds.w  1
fx_volume: ds.w 1
fx_pan: ds.w    1
fx_scale: dc.w  -1
fx_seg: ds.w    1
opl_there: ds.w 1
snd_locked: ds.w 1
        cnop    0,4
