; The Falcon under the translated game: the start, interrupts, the end.
; Target: Falcon030, MC68030, supervisor mode.  No DOS counterpart, but for the routines
; that name one.
;
; Registers as in the translated code (emit.py): d0-d5 AX BX CX DX SI DI, a4 DGROUP, a2 DS,
; a3 ES, a5 the frame, a6 the guest's stack, a7 ours; d6 d7 a0 a1 are scratch everywhere.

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

DGR     equ     $7618*16
POOL    equ     $30000                  ; as loader.s
VBL_VECTOR equ  $70
ACIA_VECTOR equ $118
TIMERA  equ     $134

; The loader comes here with: a0 = what it got from TOS (see loader.s), a7 = any stack.
host_start:
        lea     host_stack,a7
        ifd     NODATA
        movec   cacr,d0
        and.w   #$feff,d0
        or.w    #$0800,d0
        movec   d0,cacr
        endc
        move.l  (a0)+,old_ssp
        move.l  (a0)+,ems_top           ; just behind the last byte of page 0: pages go down
        move.w  (a0)+,ems_total
        move.w  (a0)+,d0                ; 0: colours of a television, 2: VGA
        move.l  (a0)+,v_vram
        move.l  (a0)+,v_map
        move.l  (a0)+,mirror
        move.l  (a0)+,pages
        move.l  (a0)+,page_more
        move.l  (a0),spr_pool
        move.l  (a0),spr_next
        beq     .nopool
        move.l  (a0),d0
        add.l   #POOL,d0
        move.l  d0,spr_end
.nopool
        ifd     TEST
        bsr     test_open
        endc
        bsr   ems_open
        bsr   opl_open
        bsr   vga_open
        bsr   hw_open
.at     move.l  #G-DGR,a4
        GREL    .at+2
        lea     -$7fff(a4),a4
        tst.w   opl_there
        beq.s   .silent
        move.w  #$0102,$7ffe-$298(a4)   ; as if UW.CFG named drivers 2 and 1: Ad Lib, Sound Blaster
.silent
.at2    move.l  #G-DGR+1-(MAINSP+4),a6  ; the callee steps over the return address
        GREL    .at2+2
        sub.l   a5,a5
        move.w  #$7618,g_ds
        move.w  #$7618,g_es
        move.l  a4,a2
        move.l  a4,a3
        moveq   #0,d0
        moveq   #0,d1
        moveq   #0,d2
        moveq   #0,d3
        moveq   #0,d4
        moveq   #0,d5
        jsr     f88940
        move.w  d0,exit_code
        bra   quit
; DOS: exit 0x1184C(code)
n_exit: move.w  -2(a6),exit_code
quit:   lea     host_stack,a7
        bsr   files_close
        bsr   hw_close
        tst.b   message
        beq   .quiet
        pea     message
        GEMDOS  9,6                     ; Cconws
.quiet  move.l  old_ssp,-(a7)
        GEMDOS  $20,6                   ; Super
        move.w  exit_code,-(a7)
        move.w  #$4c,-(a7)              ; Pterm
        trap    #1

; DOS: 0x243BC, the engine's way out when it cannot go on.  The word at 0x60D8:0x190 names a
; text that ends with a dollar sign; it is shown when the screen is TOS's again.
n_243bc:
.at     move.w  G-(ENGDATA+$190+1),d6
        GREL    .at+2
        beq     .quiet
        and.l   #$ffff,d6
        neg.l   d6
.at2    add.l   #G-ENGDATA+1,d6
        GREL    .at2+2
        move.l  d6,a0
        lea     message,a1
        move.w  #255,d7
.char   move.b  -(a0),d6
        cmp.b   #"$",d6
        beq     .end
        move.b  d6,(a1)+
        dbra    d7,.char
.end    clr.b   (a1)
.quiet  move.w  #1,exit_code
        bra     quit
; DOS: INT 9 0x2475E.  `acia` does its work; nobody calls this.
n_2475e: illegal

hw_open:
        movem.l d2-d3/a2-a3,-(a7)
        lea     $8.w,a0                 ; bus error to line F, but for the division by zero
        lea     old_vectors,a1
        lea     crash_table(pc),a2
        moveq   #9,d3
.vec    move.l  (a0),(a1)+
        move.l  a2,(a0)+
        addq.l  #4,a2
        dbra    d3,.vec
        move.l  #rt_zdiv,$14.w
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
        move.b  #150,$fffffa1f.w        ; 2457600 / 64 / 150 = 256 a second
        move.b  #5,$fffffa19.w
        bset    #5,$fffffa07.w
        bset    #5,$fffffa13.w
        move.w  d3,sr
        movem.l (a7)+,d2-d3/a2-a3
        rts

hw_close:
        bsr     opl_close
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
        bra   vga_close

; ---- the clock -------------------------------------------------------------------------
; DOS: the timer interrupt of the sound library, 0x25691 and on.  The game registers a few
; functions with it, each with a frequency; it asks for 256 Hz and 16 Hz.
MOSTTIMERS equ  8
        rsreset
TI_CODE rs.l    1                       ; the translated function
TI_HZ   rs.l    1
TI_STEP rs.l    1                       ; from one call to the next, in ticks * 65536
TI_NEXT rs.l    1                       ; when the next one is due, the same
TI_STATE rs.w   1                       ; 0 free, 1 registered, 2 running, 3 the counter, running
TI_SIZE rs.w    0

ISRTOP  equ     $f00                    ; a stack for them where DOS kept its own data

; The game's own 256 Hz function, 0x20B48, only adds one to the long that its far pointer
; DGROUP:0x2148 names.  That is done here; the others are looked at when one is due.
COUNTER equ     DGR+$2148

timer:  addq.l  #1,ticks
        ifd     TEST
        move.l  d0,-(a7)
        move.l  4+2(a7),d0
        bsr     test_sample
        move.l  (a7)+,d0
        endc
        move.b  #$df,$fffffa0f.w
        tst.w   opl_host_running
        beq.s   .silent
        jsr     opl_host_clock
        jsr     opl_host_service
.silent move.l  d0,-(a7)
        tst.b   opl_busy                ; this tick came while the synthesiser is being told
        bne.s   .nofaces
        move.w  faces_sent,d0           ; pixels from the DSP?
        cmp.w   faces_back,d0
        beq.s   .nofaces
        tst.b   faces_busy              ; not within a message: while the DSP waits for its next word it is
        bne.s   .nofaces                ; too slow for the pixels
        move.w  sr,d0
        move.w  #$2500,sr               ; the keyboard and the next tick may come
        jsr     p16_pump
        move.w  d0,sr
.nofaces
        move.l  (a7)+,d0
        tst.b   counting
        beq.s   .others
        movem.l d0-d1/a0,-(a7)
.at     move.l  G-(COUNTER+3),d0        ; segment, offset
        GREL    .at+2
        moveq   #0,d1
        move.w  d0,d1
        clr.w   d0
        lsr.l   #8,d0
        lsr.l   #4,d0
        add.l   d1,d0
        neg.l   d0
.at2    add.l   #G-3,d0
        GREL    .at2+2
        move.l  d0,a0
        addq.l  #1,(a0)
        movem.l (a7)+,d0-d1/a0
.others subq.w  #1,due
        bgt   .late
        tst.w   g_quiet                 ; the music driver has shut out interrupts
        bne.s   .soon
        tst.b   opl_busy                ; its registers are being read
        bne.s   .soon
        bset    #0,in_timer             ; the last call is still at work: it goes on
        bne   .late
        movem.l d0-d7/a0-a6,-(a7)
        move.w  sr,-(a7)
        move.w  #$2500,sr               ; the keyboard and the next tick may come
        bsr   timers
        move.w  (a7)+,sr
        movem.l (a7)+,d0-d7/a0-a6
        sf      in_timer
.late   rte
.soon   move.w  #1,due
        rte

timers: move.l  g_ebp,-(a7)
        move.l  g_es,-(a7)              ; and g_ds
        move.w  g_gs,-(a7)
        move.l  g_gsb,-(a7)
        lea     timer_list,a3
        move.l  #256*65536,d5           ; ticks * 65536 until one of them is due
.next   move.w  TI_STATE(a3),d0
        subq.w  #2,d0
        bne.s   .none
        tst.l   TI_STEP(a3)
        beq.s   .none                   ; it has no frequency yet
.again  move.w  ticks+2,d0
        swap    d0
        clr.w   d0
        sub.l   TI_NEXT(a3),d0
        bmi.s   .sleep
        move.l  TI_STEP(a3),d0
        add.l   d0,TI_NEXT(a3)
        movem.l d5/a3,-(a7)
        lea     G-DGR-$7fff,a4
        lea     G-ISRTOP,a6
        sub.l   a5,a5
        move.l  #$76187618,g_es
        move.l  a4,a2
        move.l  TI_CODE(a3),a0
        move.l  a4,a3
        jsr     (a0)
        movem.l (a7)+,d5/a3
        bra.s   .again
.sleep  neg.l   d0
        cmp.l   d5,d0
        bcc.s   .none
        move.l  d0,d5
.none   lea     TI_SIZE(a3),a3
        cmp.l   timer_end(pc),a3
        bcs.s   .next
        add.l   #65535,d5
        swap    d5
        move.w  d5,due
        move.l  (a7)+,g_gsb
        move.w  (a7)+,g_gs
        move.l  (a7)+,g_es
        move.l  (a7)+,g_ebp
        rts

; d0.w = handle -> a0
timer_at:
        lea     timer_list,a0
        mulu.w  #TI_SIZE,d0
        add.l   d0,a0
        rts

; DOS: AIL_startup 0x25883, AIL_shutdown 0x258C7
n_25883:
n_258c7:
        lea     timer_list,a0
        moveq   #MOSTTIMERS-1,d6
.clear  clr.w   TI_STATE(a0)
        lea     TI_SIZE(a0),a0
        dbra    d6,.clear
        sf      counting
        rts

; DOS: AIL_register_timer 0x2592C(far function) -> handle or -1
n_2592c:
        bsr.s   timer_new
        tst.w   d0
        bmi.s   .rts
        move.l  a0,a1
        move.l  -4(a6),d6               ; segment, offset
        movem.l d0/a1,-(a7)
        bsr   far_code
        movem.l (a7)+,d0/a1
        move.l  a0,TI_CODE(a1)
        clr.l   TI_HZ(a1)
        clr.l   TI_STEP(a1)
        move.w  #1,TI_STATE(a1)
.rts    rts
; a free timer -> a0, d0.w = its handle or -1.  Changes nothing else
timer_new:
        lea     timer_list,a0
        moveq   #0,d0
.find   tst.w   TI_STATE(a0)
        beq.s   .free
        lea     TI_SIZE(a0),a0
        addq.w  #1,d0
        cmp.w   #MOSTTIMERS,d0
        bne.s   .find
        moveq   #-1,d0
        rts
.free   move.l  a1,-(a7)
        lea     TI_SIZE(a0),a1
        cmp.l   timer_end,a1
        bls.s   .in
        move.l  a1,timer_end
.in     move.l  (a7)+,a1
        rts

; d6 = segment and offset of a function -> a0, as rt_callfar does it
far_code:
        lea     fartab,a0
.next   cmp.l   (a0),d6
        beq   .this
        cmp.l   #-1,(a0)
        beq   .none
        addq.l  #8,a0
        bra   .next
.this   move.l  4(a0),a0
        rts
.none   illegal

; DOS: AIL_release_timer 0x259E7(handle)
n_259e7:
        move.w  -2(a6),d0
        bmi   .none
        bsr   timer_at
        clr.w   TI_STATE(a0)
        bra   count_stop
.none   rts
; DOS: AIL_start_timer 0x25A4E(handle)
n_25a4e:
        move.w  -2(a6),d0
        bsr   timer_at
        cmp.w   #1,TI_STATE(a0)
        bne   .none
        cmp.l   #f20b48,TI_CODE(a0)
        bne   .other
        cmp.l   #256,TI_HZ(a0)
        bne   .other
        move.w  #3,TI_STATE(a0)
        st      counting
        rts
.other  move.w  sr,d6
        or.w    #$700,sr
        bsr.s   timer_go
        move.w  d6,sr
.none   rts
; the timer at a0 runs from now on.  Interrupts are off; changes d7
timer_go:
        move.w  ticks+2,d7
        swap    d7
        clr.w   d7
        add.l   TI_STEP(a0),d7
        move.l  d7,TI_NEXT(a0)
        move.w  #2,TI_STATE(a0)
        move.w  #1,due
        rts
; d7 = Hz for the timer at a0; not 0
timer_hz:
        move.l  d6,-(a7)
        move.l  d7,TI_HZ(a0)
        move.l  #256*65536,d6
        divu.l  d7,d6
        move.l  d6,TI_STEP(a0)
        move.l  (a7)+,d6
        rts
; DOS: AIL_stop_timer 0x25A94(handle)
n_25a94:
        move.w  -2(a6),d0
        bsr   timer_at
        cmp.w   #2,TI_STATE(a0)
        bcs   .none
        move.w  #1,TI_STATE(a0)
        bra   count_stop
.none   rts
; the counter's function was stopped or thrown out
count_stop:
        cmp.l   #f20b48,TI_CODE(a0)
        bne   .none
        sf      counting
.none   rts
; DOS: AIL_set_timer_frequency 0x25B2F(handle, long Hz)
n_25b2f:
        move.w  -2(a6),d0
        bsr   timer_at
        move.l  -6(a6),d7
        beq.s   .none
        bsr.s   timer_hz
        move.w  #1,due
.none   rts

; ---- keyboard and mouse ------------------------------------------------------------------
; DOS: INT 9 0x2475E puts scan codes into a ring that 0x245D8 empties; caps lock is a light
; and a byte.  The main keys of both machines have the same numbers.
RINGPTR equ     $3143*16+$590           ; far pointer to the next place
ENGDATA equ     $70e8*16
acia:   movem.l d0-d1/d6-d7/a0-a1,-(a7)
.again  moveq   #$21,d1                 ; a byte, or one was lost
        and.b   $fffffc00.w,d1
        beq   .midi
        move.b  $fffffc02.w,d0          ; this also takes back that one was lost
        ifd     TEST
        addq.w  #1,acia_bytes
        endc
        btst    #5,d1
        bne   .lost
        tst.b   acia_lost
        bne   .pause
.whole  move.w  packet,d1
        bne   .packet
        cmp.b   #$f6,d0
        bhs   .header
        bsr   key
        bra   .again
.header moveq   #0,d1
        move.b  d0,d1
        sub.b   #$f6,d1
        lea     packet_sizes(pc),a0
        move.b  (a0,d1.w),d1
        move.w  d1,packet
        sf      packet_mouse
        cmp.b   #$f8,d0
        blo   .again
        cmp.b   #$fb,d0
        bhi   .again
        st      packet_mouse
        and.b   #3,d0
        move.b  d0,mouse_keys
        bra   .again
.packet subq.w  #1,packet
        tst.b   packet_mouse
        beq   .again
        ext.w   d0
        subq.w  #1,d1
        beq   .down
        add.w   d0,mouse_x
        bra   .again
.down   add.w   d0,mouse_y
        bra   .again
; A byte was not fetched before the next one came.  What follows may belong to anything, and a mouse's way that is taken for a
; key stays held down.  So wait until the keyboard has paused, and let go of all keys: the end of one may be what was lost.
.lost   st      acia_lost
        ifd     TEST
        addq.w  #1,acia_losses
        endc
        clr.w   packet
        movem.l d2/a2,-(a7)
.at     lea     G-(ENGDATA+$1eb+$58),a2 ; the game's table of keys that are down
        GREL    .at+2
        moveq   #$58,d2
.held   tst.b   (a2)+
        beq.s   .free
        moveq   #-$80,d0
        or.b    d2,d0
        bsr   key
.free   dbra    d2,.held
        movem.l (a7)+,d2/a2
.still  move.w  ticks+2,acia_when
        bra   .again
.pause  move.w  ticks+2,d1
        sub.w   acia_when,d1
        subq.w  #3,d1                   ; 8 ms and more: a packet's bytes are 1.3 ms apart
        blo.s   .still
        sf      acia_lost
        bra   .whole
.midi   moveq   #$21,d1
        and.b   $fffffc04.w,d1
        beq   .done
        move.b  $fffffc06.w,d0
        bra   .again
.done   btst    #4,$fffffa01.w          ; another byte meanwhile
        beq   .again
        movem.l (a7)+,d0-d1/d6-d7/a0-a1
        move.b  #$bf,$fffffa11.w
        rte
packet_sizes:
        dc.b    7,5,2,2,2,2,6,2,1,1

; d0.b = scan code
key:    moveq   #$7f,d1
        and.b   d0,d1
        sub.b   #$61,d1                 ; Undo and what follows have no number on a PC
        bcs   .same
        lea     pc_keys(pc),a0
        and.b   #$80,d0
        or.b    (a0,d1.w),d0
        move.b  d0,d1
        and.b   #$7f,d1
        beq   .none
.same
.at     lea     G-(RINGPTR+3),a1
        GREL    .at+2
        move.l  (a1),d6                 ; where DOS put it: 0x60D8:0x300 and on
        beq   .none                   ; the game has not made its ring yet
        move.w  d6,d1
        moveq   #0,d7
        move.w  d6,d7
        clr.w   d6
        lsr.l   #8,d6
        lsr.l   #4,d6
        add.l   d7,d6
        neg.l   d6
.at2    add.l   #G,d6
        GREL    .at2+2
        move.l  d6,a0
        move.b  d0,(a0)
        addq.w  #1,d1
        cmp.w   #$340,d1
        bne   .in
        move.w  #$300,d1
.in     move.w  d1,2(a1)
        cmp.b   #$3a,d0
        bne   .none
.at3    lea     G-(ENGDATA+$1e8),a0     ; caps lock
        GREL    .at3+2
        eor.b   #1,(a0)
.none   rts
; the numbers of $61 to $72 and on: the keys between the arrows and the block, the block
pc_keys: dc.b   1,$57,$1a,$1b,$35,$37,$47,$48,$49,$4b,$4c,$4d,$4f,$50,$51,$52,$53,$1c
        ds.b    16
        even

; ---- something went wrong ------------------------------------------------------------------
crash_table:
        rept    10
        bsr.w   crash
        endr
crash:  movem.l d0-d7/a0-a6,crash_regs
        move.l  (a7)+,crash_which
        move.w  (a7),crash_sr
        move.l  2(a7),crash_pc
        lea     host_stack,a7
        move.w  #$2300,sr
        bsr   hw_close
        lea     crash_text,a3
        lea     crash_pc,a4
        moveq   #18-1,d4                ; pc, which, sr, d0-a6
.long   move.b  (a3)+,d0
        beq   .digits
        bsr   .char
        bra   .long
.digits move.l  (a4)+,d3
        moveq   #7,d5
.digit  rol.l   #4,d3
        moveq   #15,d0
        and.w   d3,d0
        cmp.w   #10,d0
        bcs   .num
        addq.w  #7,d0
.num    add.w   #"0",d0
        bsr   .char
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
        dc.b    13,10,"UW2 stopped: pc ",0," vector ",0," sr ",0
        dc.b    13,10,"d0 ",0," ",0," ",0," ",0,13,10,"d4 ",0," ",0," ",0," ",0
        dc.b    13,10,"a0 ",0," ",0," ",0," ",0,13,10,"a4 ",0," ",0," ",0
        even

        cnop    0,4
crash_pc: ds.l  1
crash_which: ds.l 1
crash_sr: ds.l  1
crash_regs: ds.l 15
ticks:  ds.l    1
timer_end: dc.l timer_list             ; behind the last one that was ever registered
old_ssp: ds.l   1
old_vectors: ds.l 10
old_vbl: ds.l   1
old_acia: ds.l  1
old_timer: ds.l 1
exit_code: ds.w 1
timer_list: ds.b TI_SIZE*MOSTTIMERS
due:    ds.w    1                       ; ticks until `timers` has something to do
packet: ds.w    1
mouse_x: ds.w   1
mouse_y: ds.w   1
acia_when: ds.w 1
        ifd     TEST
acia_losses: ds.w 1                     ; together
acia_bytes: ds.w 1
        endc
mouse_keys: ds.b 1
acia_lost: ds.b 1
packet_mouse: ds.b 1
in_timer: ds.b  1
opl_busy: ds.b  1
counting: ds.b  1
old_iera: ds.b  1
old_imra: ds.b  1
message: ds.b   257
        cnop    0,4
        ds.l    4096
host_stack:
