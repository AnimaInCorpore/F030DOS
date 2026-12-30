; The mouse and its pointer.  Target: MC68030.  Record: menu.md#pointer
;
; The pointer is no part of a page that is being drawn: the vertical blank puts
; it on the page that is shown and takes it off again, with what was under it.
; So it follows the mouse in every picture of the monitor, however long a frame
; takes; the original moves it while it waits for the next frame, 0x8F20C.

POINTER_LINES   equ     13

; DOS: XCURSOR.C, the first of its two built-in pictures; record: menu.md#pointer
; An arrow with its tip at 0,0: a rim of colour 2, inside colour 15.  Its lines
; are the bits of the pixels inside and those of the rim.
pointer_init:
        movem.l d3-d4,-(sp)
        lea     pointer_masks,a0
        moveq   #0,d3                   ; line
.line   move.w  d3,d0                   ; pixels inside
        moveq   #2,d1                   ; pixels of the rim
        cmp.w   #9,d3
        blo.s   .upper
        moveq   #24,d0
        sub.w   d3,d0
        sub.w   d3,d0
        moveq   #3,d1
.upper  add.w   d0,d1
        moveq   #-1,d2
        lsr.w   d0,d2
        not.w   d2
        lsr.w   #1,d2                   ; inside begins at the second pixel
        moveq   #-1,d4
        lsr.w   d1,d4
        not.w   d4                      ; the whole line
        eor.w   d2,d4
        move.w  d2,(a0)+
        move.w  d4,(a0)+
        addq.w  #1,d3
        cmp.w   #POINTER_LINES,d3
        blo.s   .line
        movem.l (sp)+,d3-d4
        rts

; Target artefact: TOS's mouse packets come to `mouse` until mouse_close.
mouse_open:
        ifnd    REPLAY
        XBIOS   34,2                    ; Kbdvbase
        move.l  d0,a0
        move.l  16(a0),old_mouse
        pea     mouse
        pea     mouse_how
        clr.w   -(sp)
        addq.w  #1,(sp)                 ; relative
        XBIOS   0,12                    ; Initmous
        endc
        rts

mouse_close:
        ifnd    REPLAY
        XBIOS   34,2
        move.l  d0,a0
        move.l  old_mouse,16(a0)
        endc
        rts

mouse_how:
        dc.b    0,0,1,1                 ; y goes down, buttons as they are, every step

; DOS: 0x8F2A4; record: menu.md#input
; a0 = packet: $F8 and the buttons, the ways in x and y.  A step of the mouse is
; a pixel.
mouse:  movem.l d0-d2,-(sp)
        move.b  1(a0),d0
        ext.w   d0
        add.w   mouse_x,d0
        bpl.s   .left
        moveq   #0,d0
.left   cmp.w   #WIDTH-1,d0
        ble.s   .right
        move.w  #WIDTH-1,d0
.right  move.w  d0,mouse_x
        move.b  2(a0),d1
        ext.w   d1
        add.w   mouse_y,d1
        bpl.s   .top
        moveq   #0,d1
.top    cmp.w   #HEIGHT-1,d1
        ble.s   .bottom
        move.w  #HEIGHT-1,d1
.bottom move.w  d1,mouse_y
        moveq   #3,d2
        and.b   (a0),d2
        move.b  d2,mouse_keys
        beq.s   .up
        or.b    d2,mouse_seen
        movem.w d0-d1,pressed
        bra.s   .done
.up     st      mouse_up
.done   st      pointer_new
        movem.l (sp)+,d0-d2
        rts

; DOS: 0x9BA5A; record: menu.md#pointer
; In the vertical blank: what was under the pointer, back to its page.
pointer_erase:
        move.l  pointer_at,d0
        beq.s   .done
        move.l  d0,a0
        clr.l   pointer_at
        lea     pointer_under,a1
        move.w  pointer_lines,d0
        bra.s   .next
.line   rept    8
        move.l  (a1)+,(a0)+
        endr
        lea     WIDTH-32(a0),a0
.next   dbra    d0,.line
.done   rts

; One group under the pointer: its inside in d3.w, its rim in d4.w.
        macro   PIXELS
        move.w  d3,d5
        or.w    d4,d5                   ; all of it: plane 1 of both colours
        move.w  d5,d6
        not.w   d6
        move.w  d6,d7
        swap    d6
        move.w  d7,d6
        move.w  d3,d7                   ; colour 15 has planes 0 to 3
        swap    d7
        move.w  d5,d7
        move.l  (a0),d0
        move.l  d0,(a1)+
        and.l   d6,d0
        or.l    d7,d0
        move.l  d0,(a0)+
        move.w  d3,d7
        move.l  (a0),d0
        move.l  d0,(a1)+
        and.l   d6,d0
        or.l    d7,d0
        move.l  d0,(a0)+
        move.l  (a0),d0
        move.l  d0,(a1)+
        and.l   d6,d0
        move.l  d0,(a0)+
        move.l  (a0),d0
        move.l  d0,(a1)+
        and.l   d6,d0
        move.l  d0,(a0)+
        endm

; DOS: 0x9B965; record: menu.md#pointer
; In the vertical blank: the pointer onto the page that is shown.  It lies in
; two groups; at the right end these are the last two, and it runs out of them.
pointer_draw:
        move.w  mouse_x,d1
        move.w  mouse_y,d2
        move.w  #HEIGHT,d0
        sub.w   d2,d0
        cmp.w   #POINTER_LINES,d0
        ble.s   .lines
        moveq   #POINTER_LINES,d0
.lines  move.w  d0,pointer_lines
        move.w  d0,pointer_left
        mulu.w  #WIDTH,d2
        move.l  base,a0
        add.l   d2,a0
        moveq   #-16,d2
        and.w   d1,d2
        cmp.w   #WIDTH-32,d2
        ble.s   .group
        move.w  #WIDTH-32,d2
.group  add.w   d2,a0
        sub.w   d2,d1                   ; pixels from there: 0 to 31
        move.l  a0,pointer_at
        lea     pointer_masks,a2
        lea     pointer_under,a1
.line   moveq   #0,d3
        move.w  (a2)+,d3
        swap    d3
        lsr.l   d1,d3
        moveq   #0,d4
        move.w  (a2)+,d4
        swap    d4
        lsr.l   d1,d4
        swap    d3
        swap    d4
        PIXELS
        swap    d3
        swap    d4
        PIXELS
        lea     WIDTH-32(a0),a0
        subq.w  #1,pointer_left
        bne     .line
        rts
