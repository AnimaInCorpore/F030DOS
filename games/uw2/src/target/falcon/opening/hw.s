; The Falcon under the opening: display, clock, keyboard, mouse.
; Target: Falcon030, MC68030, supervisor mode.  Record: opening.md#falcon

VBL_VECTOR      equ     $70
ACIA_VECTOR     equ     $118
TIMER_A_VECTOR  equ     $134
PALETTE         equ     $ffff9800
BLITTER         equ     $ffff8a00

; Target artefact: take over the machine.
hw_open:
        movem.l d3-d4/a3,-(sp)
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
        move.w  #$003,d3                ; 320x200, 256 colours, 60 Hz
        XBIOS   89,2                    ; VgetMonitor
        cmp.w   #2,d0
        bne.s   .set
        move.w  #$113,d3                ; VGA: 320x240 with doubled lines
.set    move.w  d3,-(sp)                ; TOS clears a screen of the new size
        move.w  #3,-(sp)
        move.l  mirror,-(sp)
        move.l  mirror,-(sp)
        XBIOS   5,14                    ; VsetScreen
        XBIOS   37,2
        cmp.w   #$113,d3
        bne.s   .size
        add.w   #80,$ffff82a8.w         ; the 200 lines in the middle of the 240
        sub.w   #80,$ffff82aa.w
.size   move.l  mirror,base
        st      base_new
        st      colours_new             ; all black
        move.w  sr,d4
        or.w    #$700,sr
        move.b  $ffff8007.w,old_bus
        bset    #2,$ffff8007.w          ; the blitter at 16 MHz
        move.l  VBL_VECTOR.w,old_vbl
        move.l  #vbl,VBL_VECTOR.w
        move.l  ACIA_VECTOR.w,old_acia
        move.l  #acia,ACIA_VECTOR.w
        move.l  TIMER_A_VECTOR.w,old_timer
        move.l  #timer,TIMER_A_VECTOR.w
        move.b  $fffffa07.w,old_iera
        move.b  $fffffa13.w,old_imra
        clr.b   $fffffa19.w
        move.b  #150,$fffffa1f.w        ; 2457600 / 64 / 150 = 256 a second
        move.b  #5,$fffffa19.w
        bset    #5,$fffffa07.w
        bset    #5,$fffffa13.w
        move.w  d4,sr
        movem.l (sp)+,d3-d4/a3
        rts

; Target artefact: give it back.
hw_close:
        move.l  d4,-(sp)
        move.w  sr,d4
        or.w    #$700,sr
        clr.b   $fffffa19.w
        move.b  old_iera,$fffffa07.w
        move.b  old_imra,$fffffa13.w
        move.l  old_timer,TIMER_A_VECTOR.w
        move.l  old_acia,ACIA_VECTOR.w
        move.l  old_vbl,VBL_VECTOR.w
        move.b  old_bus,$ffff8007.w
        move.w  d4,sr
        move.l  (sp)+,d4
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

; DOS: the game's INT 8 clock, 256 ticks a second; record: opening.md#clock
timer:
        addq.l  #1,ticks
        ifd     TAP_INPUT
        bsr     tap_input
        endc
        move.b  #$df,$fffffa0f.w
        rte

; Target artefact: a new picture and new colours only while nothing is shown.
vbl:
        movem.l d0/a0-a1,-(sp)
        tst.b   base_new
        beq.s   .colours
        lea     base,a0
        move.b  1(a0),$ffff8201.w
        move.b  2(a0),$ffff8203.w
        move.b  3(a0),$ffff820d.w
        clr.b   base_new
.colours
        tst.b   colours_new
        beq.s   .done
        clr.b   colours_new
        lea     colours,a0
        lea     PALETTE.w,a1
        move.w  #256/8-1,d0
.eight  rept    8
        move.l  (a0)+,(a1)+
        endr
        dbra    d0,.eight
.done   movem.l (sp)+,d0/a0-a1
        addq.w  #1,vbls
        move.l  old_vbl,-(sp)
        rts

; DOS: the wait for the VGA's vertical retrace, in 0x22B0E and 0x5FC7;
; record: opening.md#clock
; The VGA's retraces, 70.086 a second, are counted on the 256 Hz clock, so the
; game waits as long here as there, whatever this monitor's rate is.  One that
; came while `update` was at work, which the VGA has not to do, counts too.
RETRACE         equ     42771           ; 256 / 70.086 = 3 + RETRACE / 65536
wait_retrace:
        move.l  ticks,d0
        sub.l   spent,d0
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
.wait   move.l  ticks,d0
        sub.l   d1,d0
        blt.s   .wait
        move.l  d0,spent
        rts

; Target artefact: the keyboard's and the mouse's bytes.  Scan codes go to the
; ring that the DOS game's INT 9 fills; the main keys have the PC's numbers.
acia:
        movem.l d0-d1/a0,-(sp)
.again  moveq   #$21,d1                 ; a byte, or one was lost
        and.b   $fffffc00.w,d1
        beq     .midi
        move.b  $fffffc02.w,d0
        lsr.b   #1,d1
        bcc.s   .again
        move.w  packet,d1
        bne.s   .packet
        cmp.b   #$f6,d0
        bhs.s   .header
        lea     ring,a0
        move.w  ring_in,d1
        move.b  d0,(a0,d1.w)
        addq.b  #1,d1
        move.w  d1,ring_in
        bra.s   .again
.header moveq   #0,d1
        move.b  d0,d1
        sub.b   #$f6,d1
        lea     packet_sizes(pc),a0
        move.b  (a0,d1.w),d1
        move.w  d1,packet
        sf      packet_mouse
        cmp.b   #$f8,d0
        blo.s   .again
        cmp.b   #$fb,d0
        bhi.s   .again
        st      packet_mouse
        and.b   #3,d0
        move.b  d0,mouse_keys
        bra.s   .again
.packet subq.w  #1,packet
        tst.b   packet_mouse
        beq     .again
        ext.w   d0
        subq.w  #1,d1
        beq.s   .down
        add.w   d0,mouse_x
        bra     .again
.down   add.w   d0,mouse_y
        bra     .again
.midi   moveq   #$21,d1
        and.b   $fffffc04.w,d1
        beq.s   .done
        move.b  $fffffc06.w,d0
        bra     .again
.done   btst    #4,$fffffa01.w          ; another byte meanwhile
        beq     .again
        movem.l (sp)+,d0-d1/a0
        move.b  #$bf,$fffffa11.w
        rte
packet_sizes:
        dc.b    7,5,2,2,2,2,6,2,1,1

; Target artefact: `colours` from entries d0.w (count) from d1.w on of the
; palette in use.  Both machines have six bits for red, green and blue.
colours_set:
        lea     pal,a0
        lea     colours,a1
        lea     (a1,d1.w*4),a1
        move.w  d1,d2
        add.w   d1,d1
        add.w   d2,d1
        add.w   d1,a0
        subq.w  #1,d0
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
