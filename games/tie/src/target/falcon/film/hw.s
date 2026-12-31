; The Falcon under the film: display and clock.
; Target: Falcon030, MC68030, supervisor mode.  Record: film.md#falcon

VBL_VECTOR      equ     $70
TIMER_A_VECTOR  equ     $134
PALETTE         equ     $ffff9800

; The game's clock is the PC's timer at 1193182 / 4773 = 249.986 a second.
; Timer A runs at 2457600 / 64 / 153 = 250.980, and TICK / 65536 of its
; interrupts count.
TIMER_COUNT     equ     153
TICK            equ     65276
; 249.986 / 70.086 = 3 + RETRACE / 65536 ticks from one VGA retrace to the next
RETRACE         equ     37148

; Target artefact: take over the display and Timer A.
hw_open:
        movem.l d3-d4,-(sp)
        XBIOS   3,2                     ; Logbase
        move.l  d0,old_screen
        XBIOS   2,2                     ; Physbase
        move.l  d0,old_base
        move.w  #-1,-(sp)
        XBIOS   88,4                    ; VsetMode: ask
        move.w  d0,old_mode
        lea     PALETTE.w,a0
        lea     old_palette,a1
        move.w  #255,d0
.pal    move.l  (a0),(a1)+
        clr.l   (a0)+
        dbra    d0,.pal
        XBIOS   37,2                    ; Vsync
        move.w  #$003,d3                ; RGB or television: 320x200, 256 colours
        XBIOS   89,2                    ; VgetMonitor
        cmp.w   #2,d0
        bne.s   .set
        move.w  #$113,d3                ; VGA: 320x240 with doubled lines
.set    move.w  d3,-(sp)                ; TOS clears the new screen, 76800 bytes on
        move.w  #3,-(sp)                ; a VGA: the canvas and a part of a page
        move.l  canvas,-(sp)
        move.l  canvas,-(sp)
        XBIOS   5,14                    ; VsetScreen
        XBIOS   37,2
        cmp.w   #$113,d3
        bne.s   .size
        add.w   #80,$ffff82a8.w         ; the 200 lines in the middle of the 240
        sub.w   #80,$ffff82aa.w
.size   move.l  pages+4,base
        st      base_new
        bsr     mouse_open
        bsr     colours_set
        move.b  $ffff8007.w,old_bus
        bset    #2,$ffff8007.w          ; the blitter at 16 MHz
        move.w  sr,d4
        or.w    #$700,sr
        move.l  VBL_VECTOR.w,old_vbl
        move.l  #vbl,VBL_VECTOR.w
        move.l  TIMER_A_VECTOR.w,old_timer
        move.l  #timer,TIMER_A_VECTOR.w
        move.b  $fffffa07.w,old_iera
        move.b  $fffffa13.w,old_imra
        clr.b   $fffffa19.w
        move.b  #TIMER_COUNT,$fffffa1f.w
        move.b  #5,$fffffa19.w
        bset    #5,$fffffa07.w
        bset    #5,$fffffa13.w
        move.w  d4,sr
        movem.l (sp)+,d3-d4
        rts

; Target artefact: give it back.
hw_close:
        move.l  d4,-(sp)
        bsr     mouse_close
        move.w  sr,d4
        or.w    #$700,sr
        clr.b   $fffffa19.w
        move.b  old_iera,$fffffa07.w
        move.b  old_imra,$fffffa13.w
        move.l  old_timer,TIMER_A_VECTOR.w
        move.l  old_vbl,VBL_VECTOR.w
        move.w  d4,sr
        move.l  (sp)+,d4
        move.b  old_bus,$ffff8007.w
        XBIOS   37,2
        move.w  old_mode,-(sp)
        move.w  #3,-(sp)
        move.l  old_base,-(sp)
        move.l  old_screen,-(sp)
        XBIOS   5,14
        lea     old_palette,a0
        lea     PALETTE.w,a1
        move.w  #255,d0
.pal    move.l  (a0)+,(a1)+
        dbra    d0,.pal
        rts

; DOS: 0x8D520, the game's INT 8; record: film.md#clock
timer:
        add.w   #TICK,tick_part
        bcc.s   .none
        addq.l  #1,ticks
.none
        ifd     RAW_TICKS
        addq.l  #1,raw_ticks
        endc
        move.b  #$df,$fffffa0f.w
        rte

; Target artefact: a new page, new colours and the pointer only while nothing is
; shown.
vbl:
        movem.l d0-d7/a0-a2,-(sp)
        move.b  base_new,d0
        or.b    pointer_new,d0
        beq.s   .colours
        sf      pointer_new
        bsr     pointer_erase
        tst.b   base_new
        beq.s   .same
        lea     base,a0
        move.b  1(a0),$ffff8201.w
        move.b  2(a0),$ffff8203.w
        move.b  3(a0),$ffff820d.w
        clr.b   base_new
.same   tst.b   pointer_on
        beq.s   .colours
        bsr     pointer_draw
.colours
        tst.b   colours_new
        beq.s   .done
        clr.b   colours_new
        lea     colours,a0
        lea     PALETTE.w,a1
        moveq   #256/8-1,d0
.eight  rept    8
        move.l  (a0)+,(a1)+
        endr
        dbra    d0,.eight
.done   movem.l (sp)+,d0-d7/a0-a2
        move.l  old_vbl,-(sp)
        rts

AHEAD_TICKS     equ     6               ; of 1/250 s: a picture of a stream is read in less

; DOS: 0x8D370; record: film.md#clock
; The rest of the film frame; what it took too long is not made up for.  Only
; the Tech Room keeps the time where the original has no trouble with it: `late`
; are the frames that go by without a picture.  Record: tech.md#falcon
wait_frame:
        move.l  ticks,d0
        move.l  d0,d1
        sub.l   frame_mark,d1
        moveq   #0,d2
        move.w  frame_ticks,d2
        cmp.l   d2,d1
        bge.s   .over
        sub.l   d1,d2
        cmp.w   #AHEAD_TICKS,d2
        blt.s   wait_frame
        bsr     stream_ahead            ; there is time to read
        bra.s   wait_frame
.over   clr.w   late
        tst.b   catch_up
        beq.s   .now
        cmp.w   #2,frame                ; the fade is no part of it
        blo.s   .now
        divu.w  d2,d1
        move.w  d1,d0
        subq.w  #1,d0
        move.w  d0,late
        mulu.w  d2,d1
        add.l   d1,frame_mark
        rts
.now    move.l  d0,frame_mark
        rts

; DOS: 0x8FE4C, the wait before the DAC is written; record: film.md#clock
; The VGA's retraces are counted on the game's clock, so that a fade is as long
; here as there, whatever this monitor's rate is.
wait_retrace:
        move.l  ticks,d0
        move.l  retrace,d1
        move.l  d0,d2
        sub.l   d1,d2
        blt.s   .wait
        cmp.l   #4096,d2
        blt.s   .count
        move.l  d0,d1                   ; long ago: begin to count again
.count  moveq   #3,d2
        add.w   #RETRACE,retrace_part
        addx.l  d2,d1
        cmp.l   d1,d0
        bge.s   .count
        move.l  d1,retrace
.wait   cmp.l   ticks,d1
        bgt.s   .wait
        rts

; Target artefact: `dac` as the display's registers have it.  Both machines
; have six bits for red, green and blue.
colours_set:
        lea     dac,a0
        lea     colours,a1
        move.w  #255,d0
        sf      colours_new             ; not while it is being written
.entry  move.b  (a0)+,d1
        lsl.b   #2,d1
        move.b  d1,(a1)+
        move.b  (a0)+,d1
        lsl.b   #2,d1
        move.b  d1,(a1)+
        clr.b   (a1)+
        move.b  (a0)+,d1
        lsl.b   #2,d1
        move.b  d1,(a1)+
        dbra    d0,.entry
        st      colours_new
        rts
