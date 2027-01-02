; The Falcon under the translated PANZER.EXE: the start, the clock, keyboard and mouse, the end.
; Target: Falcon030, MC68030, supervisor mode.  No DOS counterpart, but for the routines that name one.
; Shape after games/uw2/translate/rt/falcon/host.s.
;
; Registers as in the translated code (emit.py): d0-d5 eax ebx ecx edx esi edi, a4 = B - ebp, a6 = B - esp,
; a5 = B, a3 = B - A3L, a7 ours; d6 d7 a0-a2 are scratch everywhere.  The byte with the PC's linear address L
; is at B-L-1, a long at B-L-4.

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

DATA    equ     $1e0000                 ; object 2 of the program
VBL_VECTOR equ  $70
TIMERA  equ     $134
CONTERM equ     $484
MOSTWAIT equ    8

; The loader comes here with a0 = what it got from TOS (loader.s), a7 = any stack, supervisor mode.
host_start:
        lea     host_stack,a7
        move.l  (a0)+,old_ssp
        move.l  (a0)+,scr_base
        move.l  (a0)+,heap_end          ; the game's memory ends here, linear
        move.l  (a0)+,shape_low         ; for the map's shapes: shapes.s
        move.l  (a0),shape_high
        move.l  (a0)+,shape_at
        sne     shapes_on
        move.l  (a0),ground_mem         ; for the map's ground: ground.s
        lea     B,a5
        lea     B-A3L,a3
        lea     jumps_tab,a0            ; where a function called by its address lies on the PC
.jump   move.l  (a0)+,d0
        beq.s   .jumps
        move.l  d0,a1
        move.l  (a0)+,d0
        cmp.l   #$10000,d0              ; only its number: there is no room for more
        blo.s   .near
        move.w  #$4ef9,(a1)+
        move.l  d0,(a1)
        bra.s   .jump
.near   move.w  d0,(a1)
        bra.s   .jump
.jumps  movec   cacr,d0
        or.w    #$0808,d0               ; what was written is code
        movec   d0,cacr
        ifd     TEST
        bsr     test_open
        endc
        bsr     input_open
        bsr     screen_open
        bsr     opl_open
        bsr     hw_open
        lea     B,a5
        lea     B-A3L,a3
        move.l  #MAINEBP,d0
        lea     B,a4
        sub.l   d0,a4
        lea     B-(MAINSP+4),a6         ; the callee steps over the return address
        moveq   #0,d0
        moveq   #0,d1
        moveq   #0,d2
        moveq   #0,d3
        moveq   #0,d4
        moveq   #0,d5
        jsr     f12a82
        move.w  d0,exit_code
quit:   lea     host_stack,a7
        bsr     files_close
        bsr     opl_close
        bsr     hw_close
        bsr     screen_close
        bsr     input_close
        tst.b   message
        beq.s   .quiet
        pea     message
        GEMDOS  9,6                     ; Cconws
.quiet  move.l  old_ssp,-(a7)
        GEMDOS  $20,6                   ; Super
        move.w  exit_code,-(a7)
        move.w  #$4c,-(a7)              ; Pterm
        trap    #1

hw_open:
        movem.l d2-d3/a2-a3,-(a7)
        lea     $8.w,a0                 ; bus error to line F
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
        move.l  TIMERA.w,old_timer
        move.l  #timer,TIMERA.w
        move.b  $fffffa07.w,old_iera
        move.b  $fffffa13.w,old_imra
        clr.b   $fffffa19.w
        move.b  #48,$fffffa1f.w         ; 2457600 / 200 / 48 = TICKS
        move.b  #7,$fffffa19.w
        bset    #5,$fffffa07.w
        bset    #5,$fffffa13.w
        move.w  d3,sr
        movem.l (a7)+,d2-d3/a2-a3
        rts

hw_close:
        move.w  sr,d1
        or.w    #$700,sr
        clr.b   $fffffa19.w
        move.b  old_iera,$fffffa07.w
        move.b  old_imra,$fffffa13.w
        move.l  old_timer,TIMERA.w
        move.l  old_vbl,VBL_VECTOR.w
        lea     $8.w,a0
        lea     old_vectors,a1
        moveq   #9,d0
.vec    move.l  (a1)+,(a0)+
        dbra    d0,.vec
        move.w  d1,sr
        rts

; What was drawn is shown here.  Then the game goes on for as long as it took and one more, so that it does not
; work for the screen alone.
vbl:    addq.l  #1,vbls
        tst.b   screen_new
        beq.s   .tos
        tst.b   refreshing
        bne.s   .tos                    ; it is at that
        subq.w  #1,refresh_wait
        bpl.s   .tos
        st      refreshing
        movem.l d0-d7/a0-a6,-(a7)
        move.w  #$2300,sr
        move.l  vbls,-(a7)
        bsr     refresh
        move.l  vbls,d0
        sub.l   (a7)+,d0
        addq.w  #1,d0
        cmp.w   #MOSTWAIT,d0
        bls.s   .soon
        moveq   #MOSTWAIT,d0
.soon   move.w  d0,refresh_wait
        move.w  #$2400,sr
        movem.l (a7)+,d0-d7/a0-a6
        sf      refreshing
.tos    move.l  old_vbl,-(a7)
        rts

; ---- the clock ----------------------------------------------------------------------------
; DOS: 0x651F3, the timer interrupt of the sound library (AIL).  Seventeen timers: a state, the time gone by, the
; time from call to call, a function.  Its tables stay where the translated part of the library writes them.
AIL_STATE equ   DATA+$7610              ; words, 2 = running
AIL_GONE equ    DATA+$7632
AIL_EVERY equ   DATA+$7676
AIL_CALL equ    DATA+$75cc
AIL_TICK equ    DATA+$76ba              ; microseconds from one interrupt to the next
AIL_BUSY equ    DATA+$75ca
AIL_NOW equ     DATA+$76c8
AIL_STACK equ   DATA+$7ba8

; The Falcon's clock comes TICKS times a second.  It feeds the DSP, and counts the clocks of the PC's timer, which
; the game sets to 100 or 120 interrupts a second.
TICKS   equ     256
PIT     equ     19090912                ; 1193182 / TICKS, in 4096ths
PITMOST equ     733000000               ; what is later than 150 ms is not made up for

timer:  move.b  #$df,$fffffa0f.w        ; keyboard, mouse and the next tick may come as soon as sr lets them
        movem.l d0-d1,-(a7)             ; the rest only when the game gets its interrupt
        add.w   #100,tick_part
        cmp.w   #TICKS,tick_part
        blo.s   .same
        sub.w   #TICKS,tick_part
        addq.l  #1,ticks                ; 100 a second
        ifd     TEST
        move.l  2*4+2(a7),d0
        movem.l d2-d4/a0-a2,-(a7)
        bsr     test_tick
        movem.l (a7)+,d2-d4/a0-a2
        endc
.same   jsr     opl_host_clock
        move.l  #PITMOST,d1
        move.l  pit_gone,d0
        add.l   #PIT,d0
        cmp.l   d1,d0
        bls.s   .gone
        ifd     TEST
        move.l  a0,-(a7)
        bsr     test_lose
        move.l  (a7)+,a0
        endc
        move.l  d1,d0
.gone   move.l  d0,pit_gone
        add.l   #OH_OPL_HOST_CLOCK_FRAMES,opl_clock
        tst.b   opl_busy                ; interrupted at that
        sne     opl_missed
        bne.s   .effect
        move.w  #$2500,sr
        bsr     opl_serve
.effect tst.b   sb_pending
        beq.s   .music
        move.w  #$2500,sr
        bsr     sb_deliver
; Is an interrupt of the PC's due, and would it take it?
.music  move.w  #$2700,sr
        tst.w   timer_on                ; has the game its interrupt?
        beq     .none
        tst.b   rt_if
        beq     .none
        tst.b   opl_busy                ; interrupted while it writes a register
        bne     .none
        tst.w   B-AIL_BUSY-2            ; the last one is still at work
        bne     .none
        move.l  pit_gone,d0
        sub.l   pit_every,d0
        blo     .none
        move.l  d0,pit_gone
        moveq   #12,d1
        lsr.l   d1,d0
        mulu.l  #2701,d0                ; 49169.92 / 1193182 * 65536
        clr.w   d0
        swap    d0
        neg.l   d0
        add.l   opl_clock,d0
        add.l   opl_ahead,d0
        move.l  d0,opl_stamp            ; when it was due
        sf      rt_if
        move.w  #1,B-AIL_BUSY-2
        ifd     TEST
        addq.l  #1,test_served
        endc
        movem.l d2-d7/a0-a6,-(a7)
        move.w  #$2400,sr               ; the screen's interrupt would take too long
        move.b  rt_df,-(a7)
        move.w  rt_es,-(a7)
        sf      rt_df
        lea     B,a5
        lea     B-A3L,a3
        lea     B-AIL_STATE,a0
        moveq   #2,d6
        moveq   #15,d5                  ; the seventeenth, 0x652DA, would hand on to the PC's own clock
.next   cmp.w   -(a0),d6
        dbeq    d5,.next                ; four of them run
        bne.s   .all
        moveq   #-15,d0
        add.l   d5,d0                   ; -its number
        lea     B-AIL_GONE-4,a1
        lea     (a1,d0.l*4),a1
        move.l  (a1),d1
        add.l   B-AIL_TICK-4,d1
        cmp.l   AIL_GONE-AIL_EVERY(a1),d1
        blo.s   .wait
        sub.l   AIL_GONE-AIL_EVERY(a1),d1
        move.l  d1,(a1)
        neg.l   d0
        move.l  d0,B-AIL_NOW-4
        move.l  AIL_GONE-AIL_CALL(a1),d7
        move.l  a0,-(a7)
        move.l  d5,-(a7)
        lea     B-AIL_STACK,a6
        bsr     rt_icall
        move.l  (a7)+,d5
        move.l  (a7)+,a0
        lea     B,a5
        moveq   #2,d6
        dbra    d5,.next
        bra.s   .all
.wait   move.l  d1,(a1)
        dbra    d5,.next
.all    moveq   #15,d0
        move.l  d0,B-AIL_NOW-4
        move.w  (a7)+,rt_es
        move.b  (a7)+,rt_df
        move.w  #$2700,sr
        clr.l   opl_stamp
        clr.w   B-AIL_BUSY-2
        st      rt_if
        movem.l (a7)+,d2-d7/a0-a6
        bra     .music
.none   movem.l (a7)+,d0-d1
        rte

; The DSP's stream goes on as far as it can without waiting.  At IPL 5.  Changes d0
opl_serve:
        tst.b   opl_there               ; else the DSP is somebody else's
        beq.s   .rts
        st      opl_busy
        sf      opl_missed
.step   move.w  OH_state,-(a7)
        jsr     opl_host_service
        move.w  (a7)+,d0
        cmp.w   OH_state,d0
        bne.s   .step
        sf      opl_busy
        move.w  OH_state,d0             ; and tells when it goes on
        move.b  dsp_tells(pc,d0.w),DSPICR.w
.rts    rts
dsp_tells: dc.b 0,1,1,2                 ; when it has said something, for ST_COUNT when it has taken something
        even

; The DSP's interrupt.  It saves the DSP the time until the clock's next tick; without it that would do the same.
dsp:    move.b  #0,DSPICR.w
        tst.b   opl_busy
        sne     opl_missed
        bne.s   .rte
        move.w  #$2500,sr
        move.l  d0,-(a7)
        bsr     opl_serve
        move.l  (a7)+,d0
.rte    rte

; DOS: OUT dx/imm, al.  d7.w = the port, d0.b = the value
rt_out: cmp.b   #$40,d7
        beq.s   .rate
        cmp.b   #$43,d7
        bne     sound_out               ; the interrupt controller among others: nothing
        clr.w   pit_half
        rts
.rate   bchg    #0,pit_half+1
        bne.s   .high
        move.b  d0,pit_value+1
        rts
.high   move.b  d0,pit_value
        moveq   #0,d6
        move.w  pit_value,d6
        bne.s   .set
        move.l  #65536,d6
.set    moveq   #12,d7
        lsl.l   d7,d6
        move.w  sr,d7
        move.w  #$2700,sr
        move.l  d6,pit_every
        clr.l   pit_gone
        move.w  d7,sr
        rts
rt_in   equ     sound_in

; ---- keyboard and mouse -------------------------------------------------------------------
; TOS reads the keyboard, with the letters where its country has them; its ring is emptied in dos.s.
; The mouse: the game looks at three words that a small real-mode program of its own keeps for it at 0:4F0.
M_BUTTONS equ   $4f0
M_X     equ     $4f2
M_Y     equ     $4f4

input_open:
        move.l  a2,-(a7)
        move.w  #1,-(a7)
        XBIOS   14,4                    ; Iorec: the keyboard's
        move.l  d0,key_ring
        XBIOS   34,2                    ; Kbdvbase
        move.l  d0,a0
        move.l  a0,kbd_vectors
        move.l  16(a0),old_mouse
        move.l  #mouse_packet,16(a0)
        move.b  CONTERM.w,old_conterm
        clr.b   CONTERM.w               ; no click, no bell; keys repeat
        bset    #1,CONTERM.w
        move.l  (a7)+,a2
        rts
input_close:
        move.l  kbd_vectors,a0
        move.l  old_mouse,16(a0)
        move.b  old_conterm,CONTERM.w
        rts

; a0 = the packet: $f8 + buttons (1 right, 2 left), x, y
mouse_packet:
        movem.l d0-d2/a0,-(a7)
        move.b  (a0)+,d0
        moveq   #0,d1
        btst    #1,d0
        beq.s   .no1
        addq.w  #1,d1
.no1    btst    #0,d0
        beq.s   .no2
        addq.w  #2,d1
.no2    move.w  d1,mouse_b
        move.b  (a0)+,d0
        ext.w   d0
        lsl.w   #3,d0                   ; eight units are a pixel
        add.w   mouse_x,d0
        move.b  (a0),d1
        ext.w   d1
        lsl.w   #3,d1
        add.w   mouse_y,d1
        bsr.s   mouse_to
        movem.l (a7)+,d0-d2/a0
        rts
; d0.w, d1.w = the new place, clipped here; the game is told
mouse_to:
        cmp.w   mouse_x0,d0
        bge.s   .l
        move.w  mouse_x0,d0
.l      cmp.w   mouse_x1,d0
        ble.s   .r
        move.w  mouse_x1,d0
.r      cmp.w   mouse_y0,d1
        bge.s   .t
        move.w  mouse_y0,d1
.t      cmp.w   mouse_y1,d1
        ble.s   .b
        move.w  mouse_y1,d1
.b      move.w  d0,mouse_x
        move.w  d1,mouse_y
mouse_tell:
        tst.w   mouse_on
        beq.s   .rts
        move.w  mouse_b,B-M_BUTTONS-2
        move.w  mouse_x,B-M_X-2
        move.w  mouse_y,B-M_Y-2
.rts    rts

; ---- something went wrong -----------------------------------------------------------------
crash_table:
        rept    10
        bsr.w   crash
        endr
crash:  movem.l d0-d7/a0-a6,crash_regs
        move.l  (a7)+,d0
        sub.l   #crash_table,d0
        lsr.l   #2,d0
        addq.l  #1,d0
        move.l  d0,crash_which
        clr.w   crash_sr
        move.w  (a7),crash_sr+2
        move.l  2(a7),crash_pc
        movem.l 8(a7),d0-d7             ; what lies behind it on the stack
        movem.l d0-d7,crash_stack
        lea     host_stack,a7
        ifd     TEST
        st      test_dead
        endc
        move.w  #$2300,sr
        bsr     opl_close
        bsr     hw_close
        bsr     screen_close
        bsr     input_close
        pea     crash_text
        GEMDOS  9,6
        lea     crash_pc,a4
        moveq   #26-1,d4                ; pc, vector, sr, d0-a6, the stack
.long   move.l  (a4)+,d3
        moveq   #7,d5
.digit  rol.l   #4,d3
        moveq   #15,d0
        and.w   d3,d0
        cmp.w   #10,d0
        blo.s   .num
        add.w   #"a"-"0"-10,d0
.num    add.w   #"0",d0
        move.w  d0,-(a7)
        GEMDOS  2,4                     ; Cconout
        dbra    d5,.digit
        move.w  #" ",-(a7)
        GEMDOS  2,4
        dbra    d4,.long
        ifnd    TEST
        GEMDOS  7,2
        endc
        move.w  #99,exit_code
        move.l  old_ssp,-(a7)
        GEMDOS  $20,6
        move.w  exit_code,-(a7)
        move.w  #$4c,-(a7)
        trap    #1
crash_text: dc.b 13,10,"Panzer General stopped (pc vector sr d0-d7 a0-a6):",13,10,0
        even

        cnop    0,4
crash_pc: ds.l  1
crash_which: ds.l 1
crash_sr: ds.l  1
crash_regs: ds.l 15
crash_stack: ds.l 8
ticks:  ds.l    1
pit_every: dc.l $10000000              ; 4096ths of a clock of the PC's timer from one interrupt to the next
pit_gone: ds.l  1                       ; and those since the last one
vbls:   ds.l    1
heap_end: ds.l  1
key_ring: ds.l  1
kbd_vectors: ds.l 1
old_mouse: ds.l 1
old_ssp: ds.l   1
old_vectors: ds.l 10
old_vbl: ds.l   1
old_timer: ds.l 1
exit_code: ds.w 1
refresh_wait: ds.w 1
timer_on: ds.w  1
tick_part: ds.w 1
pit_half: ds.w  1
pit_value: ds.w 1
mouse_on: ds.w  1
mouse_b: ds.w   1
mouse_x: dc.w   320*8
mouse_y: dc.w   240*8
mouse_x0: dc.w  0
mouse_x1: dc.w  639*8
mouse_y0: dc.w  0
mouse_y1: dc.w  479*8
old_iera: ds.b  1
old_imra: ds.b  1
old_conterm: ds.b 1
refreshing: ds.b 1
message: ds.b   513
        cnop    0,4
        ds.l    8192
host_stack:
        ds.l    1
