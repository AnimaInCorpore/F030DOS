; The Falcon under the translated game: the start, interrupts, the end.
; Target: Falcon030, MC68030, supervisor mode.  No DOS counterpart, but for the routines
; that name one.
;
; Registers as in the translated code (emit.py): d0 eax, d1 ebx, d2 ecx, d3 edx, d4 esi,
; d5 edi, d6 ebp; a5 TOP, a4 the middle of the data, a6 the PC's stack, a7 ours; d7 and
; a0-a3 are scratch everywhere.

GEMDOS  macro                           ; number, bytes on the stack with it
        move.w  #\1,-(a7)
        trap    #1
        lea     \2(a7),a7
        endm
XBIOS   macro
        move.w  #\1,-(a7)
        trap    #14
        lea     \2(a7),a7
        endm

VBL_VECTOR equ  $70
ACIA_VECTOR equ $118
TIMERA  equ     $134

; Variables of the program: at link address x its byte is PC-x, its word PC-1-x, its long PC-3-x
PC      equ     TOP-1-$100000
L_TICKS equ     PC-3-$fb650             ; what 0x8D46C reads
L_COUNT equ     PC-3-$fb64c             ; until the BIOS gets one
L_CALL  equ     PC-3-$fb65a             ; the function that the program wants called
W_SEL   equ     PC-1-$fb65e
L_SOUND equ     PC-3-$fb648
L_STEP  equ     PC-3-$d2f7c
L_ENGINE equ    PC-3-$fb838             ; the sound engine's interrupt
L_ENGINE_EVERY equ PC-3-$fb83c          ; it is called when this is full,
L_ENGINE_PART equ PC-3-$d2b09           ; and so full it is
W_CLOCK equ     PC-1-$d2b8c             ; the timer is set up
L_FRAMES equ    PC-3-$eb138
L_BLINK equ     PC-3-$d2b15
L_SHADE equ     PC-3-$d2b19
B_SHADES equ    PC-$d2b1d
B_ALARM equ     PC-$eb748
B_WARN  equ     PC-$eb766
B_MASK  equ     PC-$eb760
; the BIOS's
BIOS_TICKS equ  TOP-4-$46c
KEYFLAGS equ    TOP-1-$417
KEYHEAD equ     TOP-2-$41a
KEYTAIL equ     TOP-2-$41c

; The loader comes here with: a0 = what it got from TOS (see loader.s), a7 = any stack.
host_start:
        lea     host_stack,a7
        move.l  (a0)+,old_ssp
        move.l  (a0)+,pages
        move.w  (a0)+,d0
        sne     big_pages
        move.l  (a0),snd_ring
        ifd     TEST
        bsr     test_open
        endc
        bsr     odd_pointers
        bsr     files_open
        bsr     vga_open
        bsr     snd_open
        bsr     hw_open
        move.l  #TOP,a5
        move.l  #TOP-ANCHOR,a4
        move.l  #TOP-4,a6               ; in front of the hole for the return address
        sub.l   main_sp,a6
        movem.l main_regs,d0-d6
        jsr     F_10010
        move.w  d0,exit_code
quit:   lea     host_stack,a7
        bsr     files_close
        bsr     hw_close
        tst.b   message
        beq     .quiet
        pea     message
        GEMDOS  9,6                     ; Cconws
.quiet  move.l  old_ssp,-(a7)
        GEMDOS  $20,6                   ; Super
        move.w  exit_code,-(a7)
        move.w  #$4c,-(a7)              ; Pterm
        trap    #1
; DOS: exit's end, 0x8B4CB(code)
F_8b4cb: move.w d0,exit_code
        bra     quit
; DOS: 0x8B775(text, code), the C library gives up
F_8b775: move.w d3,exit_code
        move.l  a5,a0
        sub.l   d0,a0
        moveq   #127,d2
.char   move.b  -(a0),d0
        beq     quit
        bsr     message_add
        dbra    d2,.char
        bra     quit

hw_open:
        movem.l d2-d3/a2-a3,-(a7)
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        move.l  #-1,-(a7)
        XBIOS   16,14                   ; Keytbl
        move.l  d0,a0
        move.l  (a0)+,keys_plain
        move.l  (a0)+,keys_shift
        move.l  (a0),keys_caps
        lea     $8.w,a0                 ; bus error to line F, but for the division by zero
        lea     old_vectors,a1
        lea     crash_table(pc),a2
        moveq   #9,d3
.vec    move.l  (a0),(a1)+
        move.l  a2,(a0)+
        addq.l  #4,a2
        dbra    d3,.vec
        move.w  sr,d3
        or.w    #$700,sr
        move.l  VBL_VECTOR.w,old_vbl
        move.l  #vbl,VBL_VECTOR.w
        move.l  ACIA_VECTOR.w,old_acia
        move.l  #acia,ACIA_VECTOR.w
        move.l  TIMERA.w,old_timer
        move.l  #timer,TIMERA.w
        move.b  $fffffa07.w,old_iera
        move.b  $fffffa13.w,old_imra
        clr.b   $fffffa19.w
        move.b  #TIMER_COUNT,$fffffa1f.w
        move.b  #5,$fffffa19.w
        bset    #5,$fffffa07.w
        bset    #5,$fffffa13.w
        move.w  d3,sr
        movem.l (a7)+,d2-d3/a2-a3
        rts

hw_close:
        bsr     snd_close
        move.w  sr,d3
        or.w    #$700,sr
        clr.b   $fffffa19.w
        move.b  old_iera,$fffffa07.w
        move.b  old_imra,$fffffa13.w
        move.l  old_timer,TIMERA.w
        move.l  old_acia,ACIA_VECTOR.w
        move.l  old_vbl,VBL_VECTOR.w
        lea     $8.w,a0
        lea     old_vectors,a1
        moveq   #9,d0
.vec    move.l  (a1)+,(a0)+
        dbra    d0,.vec
        move.w  d3,sr
        bra     vga_close

; ---- the clock -------------------------------------------------------------------------
; DOS: INT 8, 0x8D520, and what it calls, 0x88A61.  The PC's timer gives 1193182 / 4773 =
; 249.986 a second; Timer A runs at 2457600 / 64 / 153 = 250.980, and TICK / 65536 of its
; interrupts count.  0x88A61 also calls the sound engine's interrupt, every second time: here that and the music for
; the DSP come behind the rest, in sound.s.
TIMER_COUNT equ 153
TICK    equ     65276
timer:  move.b  #$df,$fffffa0f.w
        ifd     TEST
        move.l  d0,-(a7)
        move.l  4+2(a7),d0
        bsr     test_sample
        move.l  (a7)+,d0
        endc
        add.w   #TICK,tick_part
        bcc     .out
        addq.l  #1,ticks
        tst.w   W_CLOCK
        beq     .out
        addq.l  #1,L_TICKS
        subq.l  #1,L_COUNT
        bne     .bios
        move.l  #14,L_COUNT
        addq.l  #1,BIOS_TICKS
.bios   tst.l   L_CALL
        beq     .out
        addq.l  #1,L_FRAMES
        tst.l   L_ENGINE
        beq     .silent
        move.l  d0,-(a7)
        move.l  L_ENGINE_PART,d0
        add.l   #$fbe,d0
        cmp.l   L_ENGINE_EVERY,d0
        blt     .early
        sub.l   L_ENGINE_EVERY,d0
        addq.b  #1,snd_due
.early  move.l  d0,L_ENGINE_PART
        move.l  (a7)+,d0
.silent subq.l  #1,L_BLINK
        bcs     .blink
.out    tst.b   snd_there
        bne     snd_clock
        rte
; 0x88AF0: three colours of the cockpit's warning lights go round while there is an alarm
.blink  movem.l d0-d2/a0-a1,-(a7)
        moveq   #$12,d0
        tst.b   B_ALARM
        beq     .slow
        moveq   #$24,d0
.slow   move.l  d0,L_BLINK
        move.b  B_WARN,d0
        and.b   B_MASK,d0
        or.b    B_ALARM,d0
        beq     .none
        move.l  L_SHADE,d0
        addq.l  #1,d0
        cmp.l   #5,d0
        blt     .shade
        moveq   #0,d0
.shade  move.l  d0,L_SHADE
        lea     B_SHADES+1,a0
        mulu.w  #3,d0
        sub.l   d0,a0                   ; the first byte is -(a0)
        lea     colours+4*$f8,a1
        moveq   #2,d2
.colour moveq   #0,d0
        move.b  -(a0),d0
        lsl.w   #8,d0
        move.b  -(a0),d0
        swap    d0
        move.b  -(a0),d0
        lsl.l   #2,d0
        move.l  d0,(a1)+
        lea     -12(a0),a0              ; the next colour's five shades
        dbra    d2,.colour
        st      colours_new
.none   movem.l (a7)+,d0-d2/a0-a1
        bra     .out

; DOS: 0x8D220(function, selector): the timer at 250 a second
F_8d220:
        tst.w   W_CLOCK
        bne     .rts
        clr.l   L_TICKS
        move.l  #14,L_COUNT
        move.w  d3,W_SEL
        move.l  d0,L_CALL
        move.w  #1,W_CLOCK
.rts    rts
; DOS: 0x8D2BC, and off again
F_8d2bc:
        clr.w   W_CLOCK
        rts
; DOS: 0xAFF2D, 0xAFF61, _dos_getvect and _dos_setvect: the vectors are ours
F_aff2d: moveq  #0,d0
        moveq   #0,d3
        rts
F_aff61: rts
; DOS: 0xB09C4, _harderr
F_b09c4: moveq  #0,d0
        rts

; ---- keyboard and mouse ------------------------------------------------------------------
; d1 = the PC's buttons.  The game asks once a picture (dos.s), which can take longer here than a click
mouse_now:
        move.w  d1,mouse_keys
        beq     .rts
        or.w    d1,mouse_seen
        move.w  ticks+2,mouse_when
.rts    rts
; Target artefact: the keyboard processor's bytes, straight from the ACIA.
acia:   movem.l d0-d2/a0-a1,-(a7)
.again  moveq   #$21,d1                 ; a byte, or one was lost
        and.b   $fffffc00.w,d1
        beq     .midi
        move.b  $fffffc02.w,d0          ; this also takes back that one was lost
        btst    #5,d1
        bne     .lost
        tst.b   acia_lost
        bne     .pause
.whole  move.w  packet,d1
        bne     .packet
        cmp.b   #$f6,d0
        bhs     .header
        bsr     key
        bra     .again
.header moveq   #0,d1
        move.b  d0,d1
        sub.b   #$f6,d1
        lea     packet_sizes(pc),a0
        move.b  (a0,d1.w),d1
        move.w  d1,packet
        sf      packet_mouse
        cmp.b   #$f8,d0
        blo     .again
        cmp.b   #$fb,d0
        bhi     .again
        st      packet_mouse
        moveq   #0,d1                   ; the PC's: 1 left, 2 right
        btst    #1,d0
        beq     .right
        moveq   #1,d1
.right  btst    #0,d0
        beq     .keys
        addq.w  #2,d1
.keys   bsr     mouse_now
        bra     .again
.packet subq.w  #1,packet
        tst.b   packet_mouse
        beq     .again
        ext.w   d0
        subq.w  #1,d1
        beq     .down
        add.w   d0,mouse_x
        bra     .again
.down   add.w   d0,mouse_y
        bra     .again
; A byte was not fetched before the next one came.  What follows may belong to anything, so wait
; until the keyboard has paused.
.lost   st      acia_lost
        clr.w   packet
.still  move.w  ticks+2,acia_when
        bra     .again
.pause  move.w  ticks+2,d1
        sub.w   acia_when,d1
        subq.w  #3,d1                   ; 8 ms and more: a packet's bytes are 1.3 ms apart
        blo     .still
        sf      acia_lost
        bra     .whole
.midi   moveq   #$21,d1
        and.b   $fffffc04.w,d1
        beq     .done
        move.b  $fffffc06.w,d0
        bra     .again
.done   btst    #4,$fffffa01.w          ; another byte meanwhile
        beq     .again
        movem.l (a7)+,d0-d2/a0-a1
        move.b  #$bf,$fffffa11.w
        rte
packet_sizes:
        dc.b    7,5,2,2,2,2,6,2,1,1

; d0.b = scan code.  DOS: INT 9: 0x86E7F, then the BIOS, which puts keys into the ring at 40:1E
; that the program also looks into itself.  Changes d0-d2/a0-a1.
key:    moveq   #0,d1
        move.b  d0,d1
        and.w   #$7f,d1
        moveq   #2,d2                   ; the BIOS's bits: left and right shift, control, alternate
        cmp.b   #$2a,d1
        beq     .bit
        moveq   #1,d2
        cmp.b   #$36,d1
        beq     .bit
        moveq   #4,d2
        cmp.b   #$1d,d1
        beq     .bit
        moveq   #8,d2
        cmp.b   #$38,d1
        bne     .no_bit
.bit    tst.b   d0
        bmi     .up
        or.b    d2,KEYFLAGS
        rts
.up     not.b   d2
        and.b   d2,KEYFLAGS
        rts
.no_bit tst.b   d0
        bmi     .none
        cmp.b   #$3a,d1                 ; caps lock
        bne     .no_caps
        eor.b   #$40,KEYFLAGS
        rts
.no_caps
        move.b  KEYFLAGS,d2
        cmp.b   #$2e,d1                 ; 0x86ED2: control and C is no break
        bne     .no_c
        and.b   #$fb,KEYFLAGS
        and.b   #$fb,d2
.no_c   cmp.b   #$47,d1                 ; what the number block gives without num lock
        blo     .letter
        cmp.b   #$4a,d1
        beq     .letter
        cmp.b   #$4e,d1
        beq     .letter
        lea     pc_keys-$47(pc),a0
        move.b  (a0,d1.w),d1
        beq     .none
        moveq   #0,d0
        cmp.b   #$1b,d1                 ; Undo: escape
        beq     .escape
        cmp.b   #$1c,d1                 ; Enter
        bne     .put
        moveq   #13,d0
        bra     .put
.escape moveq   #1,d1
        moveq   #27,d0
        bra     .put
.letter move.l  keys_plain,a0
        btst    #6,d2
        beq     .no_lock
        move.l  keys_caps,a0
.no_lock moveq  #3,d0
        and.b   d2,d0
        beq     .get
        move.l  keys_shift,a0
.get    moveq   #0,d0
        move.b  (a0,d1.w),d0
        cmp.b   #$3b,d1
        blo     .no_f
        cmp.b   #$44,d1
        bhi     .no_f
        moveq   #0,d0
        btst    #3,d2
        beq     .f_alt
        add.w   #45,d1
        bra     .put
.f_alt  btst    #2,d2
        beq     .f_ctrl
        add.w   #35,d1
        bra     .put
.f_ctrl and.b   #3,d2
        beq     .put
        add.w   #25,d1
        bra     .put
.no_f   btst    #2,d2                   ; control: 1 to 26
        beq     .no_ctrl
        and.b   #$df,d0
        sub.b   #64,d0
        cmp.b   #26,d0
        bls     .no_ctrl
        moveq   #0,d0
.no_ctrl btst   #3,d2
        beq     .put
        moveq   #0,d0
        cmp.b   #2,d1
        blo     .put
        cmp.b   #13,d1
        bhi     .put
        add.w   #118,d1
.put    lsl.w   #8,d1
        move.b  d0,d1
        moveq   #0,d0
        move.w  KEYTAIL,d0
        move.w  d0,d2
        addq.w  #2,d2
        cmp.w   #$3e,d2
        blo     .in
        moveq   #$1e,d2
.in     cmp.w   KEYHEAD,d2
        beq     .none                   ; full
        move.l  #TOP-2-$400,a0
        sub.l   d0,a0
        move.w  d1,(a0)
        move.w  d2,KEYTAIL
.none   rts
; from $47: Home, up, left, right, down, Insert and Delete; Undo, Help; the number block
pc_keys: dc.b   $47,$48,$49,$4a,$4b,$4c,$4d,$4e,$4f,$50,$51,$52,$53,0,0,0,0,0,0,0,0,0,0,0,0,0
        dc.b    $1b,0,$1a,$1a,$35,$37,$47,$48,$49,$4b,$4c,$4d,$4f,$50,$51,$52,$53,$1c
        ds.b    16
        even

; the next key of the ring in d0.w, or equal; changes a0
key_take:
        moveq   #0,d0
        move.w  KEYHEAD,d0
        cmp.w   KEYTAIL,d0
        beq     .rts
        move.l  #TOP-2-$400,a0
        sub.l   d0,a0
        addq.w  #2,d0
        cmp.w   #$3e,d0
        blo     .in
        moveq   #$1e,d0
.in     move.w  d0,KEYHEAD
        moveq   #0,d0
        move.w  (a0),d0
        cmp.w   #0,a7                   ; not equal
.rts    rts

; DOS: 0x8ED68(stick, &x, &y): no joystick: the counter runs to its end
F_8ed68:
        move.l  #$10000,d7
        move.l  a5,a0
        sub.l   d3,a0
        move.l  d7,-4(a0)
        move.l  a5,a0
        sub.l   d1,a0
        move.l  d7,-4(a0)
        rts

; DOS: 0xA4280, how fast is the processor: the sound driver's business
F_a4280: rts

; ---- without a sound card ----------------------------------------------------------------
; What 0xB2284 (sound.s) gives to the game in place of IMUSE.ENG, the engine, if there is no DSP or somebody else has the
; sound hardware; 0x8CCE4 keeps it at 0xFB638.  This one answers as the engine does when IMUSE.INI names no card.  Music then
; "plays" from its start until it is stopped or the piece that was to follow it begins; effects and
; speech never do.  The program looks at this to load and forget pieces of music.
; The arguments are at -4(a6), the function's number, -8(a6) and so on.  All registers but d0 are kept.
MOSTMUSIC equ   16
ARG1    equ     -8
ARG2    equ     -12
ARG3    equ     -16
ARG4    equ     -20
imuse:  movem.l d1-d3/a0-a1,-(a7)
        bsr     .ended
        moveq   #0,d0
        move.l  -4(a6),d1
        cmp.l   #21,d1
        bhi     .done
        move.w  .table(pc,d1.w*2),d1
        move.l  ARG1(a6),d2
        jmp     .table(pc,d1.w)
.done   movem.l (a7)+,d1-d3/a0-a1
        rts
.table  dc.w    .start-.table,.done-.table,.done-.table,.pause-.table,.resume-.table,.done-.table,.done-.table,.volume-.table
        dc.w    .play-.table,.stop-.table,.stop_all-.table,.next-.table,.done-.table,.get-.table,.fade-.table,.hook-.table
        dc.w    .done-.table,.trigger-.table,.done-.table,.done-.table,.done-.table,.done-.table
.start  moveq   #$30,d0
        bra     .done
.pause  addq.l  #1,imuse_paused
        move.l  imuse_paused,d0
        bra     .done
.resume subq.l  #1,imuse_paused
        move.l  imuse_paused,d0
        bra     .done
.volume lea     imuse_volumes,a0        ; the old one; -1 only asks
        and.w   #15,d2
        moveq   #0,d0
        move.b  (a0,d2.w),d0
        move.l  ARG2(a6),d1
        bmi     .done
        move.b  d1,(a0,d2.w)
        bra     .done
.play   bsr     .add
        moveq   #0,d0
        bra     .done
.stop   bsr     .find
        bne     .none
        clr.l   (a0)
        moveq   #0,d0
        bra     .done
.none   moveq   #-1,d0
        bra     .done
.stop_all
        lea     imuse_music,a0
        moveq   #MOSTMUSIC*2-1,d1
.clear  clr.l   (a0)+
        dbra    d1,.clear
        bra     .done
; the next number of those that play
.next   lea     imuse_music,a0
        moveq   #MOSTMUSIC-1,d1
.look   move.l  (a0),d3
        cmp.l   d3,d2
        bhs     .no
        tst.l   d0
        beq     .this
        cmp.l   d0,d3
        bhs     .no
.this   move.l  d3,d0
.no     addq.l  #8,a0
        dbra    d1,.look
        bra     .done
.get    cmp.l   #$100,ARG2(a6)          ; how often does it play
        bne     .done
        bsr     .find
        bne     .done
        moveq   #1,d0
        bra     .done
; to no volume: it ends
.fade   cmp.l   #$600,ARG2(a6)
        bne     .done
        tst.l   ARG3(a6)
        bne     .done
        bsr     .find
        bne     .done
        move.l  ARG4(a6),d1             ; in 1/60 s
        lsl.l   #2,d1
        bra     .until
.hook   bsr     .find
        bne     .none
        bra     .done
; (a piece, a mark in it, a function, its arguments): 8 starts another one there
.trigger
        cmp.l   #8,ARG3(a6)
        bne     .done
        bsr     .find
        bne     .new
        move.l  #500,d1                 ; and this one goes out
        move.l  ticks,d3
        add.l   d1,d3
        move.l  d3,4(a0)
.new    move.l  ARG4(a6),d2
        bsr     .add
        moveq   #0,d0
        bra     .done
.until  add.l   ticks,d1
        move.l  d1,4(a0)
        bra     .done

; d2 = a piece -> equal: it plays, and a0 = where it is noted.  Number 0 is an empty place, and never plays
.find   tst.l   d2
        beq     .nothing
        lea     imuse_music,a0
        moveq   #MOSTMUSIC-1,d1
.same   cmp.l   (a0),d2
        beq     .rts
        addq.l  #8,a0
        dbra    d1,.same
.nothing
        moveq   #0,d0
        moveq   #1,d1                   ; not equal
.rts    rts
.add    cmp.l   #$10000,d2              ; an effect of the cockpit's
        blo     .rts
        move.l  a5,a1
        sub.l   d2,a1
        cmp.l   #"VOIC",-4(a1)          ; an effect or speech from a file
        beq     .rts
        bsr     .find
        beq     .again
        lea     imuse_music,a0
        moveq   #MOSTMUSIC-1,d1
.free   tst.l   (a0)
        beq     .put
        addq.l  #8,a0
        dbra    d1,.free
        rts
.put    move.l  d2,(a0)
.again  clr.l   4(a0)
        rts
.ended  lea     imuse_music,a0
        moveq   #MOSTMUSIC-1,d1
.old    move.l  4(a0),d0
        beq     .still
        cmp.l   ticks,d0
        bgt     .still
        clr.l   (a0)
        clr.l   4(a0)
.still  addq.l  #8,a0
        dbra    d1,.old
        rts

; DOS: 0x86E7F, 0x86EFC, 0x86F19, 0x88A61, 0x8D520, 0xB451C, 0xB4521, 0xB64FF, 0xB75AF: what only the C library's
; start, or the PC's interrupts, would call
F_86e7f:
F_86efc:
F_86f19:
F_88a61:
F_8d520:
F_b451c:
F_b4521:
F_b64ff:
F_b75af:
        illegal
; DOS: 0x895B0: the program's answer to a disk error, given to _harderr
F_895b0: moveq  #0,d0
        rts
; DOS: 0xB0BBB, spawn: there is no other program
F_b0bbb: moveq  #-1,d0
        rts

; ---- something went wrong ------------------------------------------------------------------
        ifd     TEST
CRASHSTACK equ  200
        else
CRASHSTACK equ  12
        endc
crash_table:
        rept    10
        bsr.w   crash
        endr
crash:  movem.l d0-d7/a0-a6,crash_regs
        move.l  (a7)+,crash_which
        move.w  (a7),crash_sr+2
        move.l  2(a7),d0
        sub.l   #TOP-MEMTOP,d0
        move.l  d0,crash_pc             ; as in the listing
        lea     8(a7),a0
        lea     crash_stack,a1
        move.w  #CRASHSTACK-1,d0
.copy   move.l  (a0)+,(a1)+
        dbra    d0,.copy
        lea     host_stack,a7
        move.w  #$2300,sr
        ifd     TEST
        bsr     test_crash
        endc
        bsr     hw_close
        lea     crash_text,a3
        lea     crash_pc,a4
        moveq   #30-1,d4                ; pc, which, sr, d0-a6, stack
.long   move.b  (a3)+,d0
        beq     .digits
        bsr     .char
        bra     .long
.digits move.l  (a4)+,d3
        moveq   #7,d5
.digit  rol.l   #4,d3
        moveq   #15,d0
        and.w   d3,d0
        cmp.w   #10,d0
        bcs     .num
        addq.w  #7,d0
.num    add.w   #"0",d0
        bsr     .char
        dbra    d5,.digit
        dbra    d4,.long
        move.w  #99,exit_code
        move.l  old_ssp,-(a7)
        GEMDOS  $20,6
        GEMDOS  7,2
        move.w  exit_code,-(a7)
        move.w  #$4c,-(a7)
        trap    #1
.char   move.w  d0,-(a7)
        GEMDOS  2,4                     ; Cconout
        rts
crash_text:
        dc.b    13,10,"TIE stopped: pc ",0," vector ",0," sr ",0
        dc.b    13,10,"d0 ",0," ",0," ",0," ",0,13,10,"d4 ",0," ",0," ",0," ",0
        dc.b    13,10,"a0 ",0," ",0," ",0," ",0,13,10,"a4 ",0," ",0," ",0
        dc.b    13,10,"a7 ",0," ",0," ",0," ",0,13,10,"   ",0," ",0," ",0," ",0,13,10,"   ",0," ",0," ",0," ",0
        even

; d0.b goes to the text that is shown when the program has ended
message_add:
        lea     message,a1
        moveq   #0,d1
        move.w  message_n,d1
        cmp.w   #1000,d1
        bcc     .full
        move.b  d0,(a1,d1.l)
        clr.b   1(a1,d1.l)
        addq.w  #1,message_n
.full   rts

imuse_volumes: dcb.b 16,$7f
        cnop    0,4
imuse_paused: ds.l 1
imuse_music: ds.l MOSTMUSIC*2           ; pieces that play, and when they end or 0
crash_pc: ds.l  1
crash_which: ds.l 1
crash_sr: ds.l  1
crash_regs: ds.l 15
crash_stack: ds.l CRASHSTACK
ticks:  ds.l    1
pages:  ds.l    1
old_ssp: ds.l   1
old_vectors: ds.l 10
old_vbl: ds.l   1
old_acia: ds.l  1
old_timer: ds.l 1
keys_plain: ds.l 1
keys_shift: ds.l 1
keys_caps: ds.l 1
exit_code: ds.w 1
tick_part: ds.w 1
packet: ds.w    1
mouse_x: ds.w   1                       ; steps since the program asked
mouse_y: ds.w   1
mouse_keys: ds.w 1
mouse_seen: ds.w 1                      ; also those that are up again since the program asked,
mouse_when: ds.w 1                      ; and when one was last down
acia_when: ds.w 1
message_n: ds.w 1
acia_lost: ds.b 1
packet_mouse: ds.b 1
old_iera: ds.b  1
old_imra: ds.b  1
message: ds.b   1002
        cnop    0,4
        ds.l    4096
host_stack:
