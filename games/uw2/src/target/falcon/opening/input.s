; Keyboard, mouse and the mouse cursor.
; Target: MC68030; records: opening.md#input, opening.md#cursor

; Target artefact: what INT 33h AX=0Bh gives, the way since the last call.
; Returns d0 = x, d1 = y.
mouse_motion:
        move.w  sr,d2
        or.w    #$700,sr
        move.w  mouse_x,d0
        move.w  mouse_y,d1
        clr.l   mouse_x                 ; and mouse_y
        move.w  d2,sr
        ifd     TAP_ON
        bra     tap_mouse
        endc
        rts

; Target artefact: the next scan code of the ring, or -1.
key_code:
        moveq   #-1,d0
        move.w  ring_out,d1
        cmp.w   ring_in,d1
        beq.s   .none
        lea     ring,a0
        moveq   #0,d0
        move.b  (a0,d1.w),d0
        addq.b  #1,d1
        move.w  d1,ring_out
.none   rts

; DOS: 0x245D8, the reader of the keyboard ring; record: opening.md#input
; Returns the key's character, 0 if there is none.
key_read:
        bsr.s   key_code
        tst.w   d0
        bmi.s   .none
        lea     keys_down,a0
        bclr    #7,d0
        beq.s   .down
        clr.b   (a0,d0.w)
        bra.s   key_read
.down   tst.b   (a0,d0.w)
        bne.s   key_read
        move.b  #1,(a0,d0.w)
        TAP     60,d0
        lea     exe_keys,a0
        move.b  (a0,d0.w),d0
        rts
.none   moveq   #0,d0
        rts

; DOS: event_poll_mods 0x1EBA5; record: opening.md#input
key_event:
        bsr.s   key_read
        tst.w   d0
        beq.s   .none
        lea     keys_down,a0
        move.b  $2a(a0),d1
        or.b    $36(a0),d1              ; shift
        tst.b   d0
        bpl.s   .letter
        tst.b   d1
        beq.s   .alt
        or.w    #$400,d0
        bra.s   .alt
.letter tst.b   $3a(a0)
        beq.s   .alt
        lea     exe_kinds,a1
        move.b  (a1,d0.w),d2
        and.b   #$0c,d2
        beq.s   .alt
        sub.w   #$20,d0
        tst.b   d1
        beq.s   .alt
        add.w   #$40,d0
.alt    tst.b   $38(a0)
        beq.s   .ctrl
        or.w    #$200,d0
.ctrl   tst.b   $1d(a0)
        beq.s   .done
        or.w    #$100,d0
.done   tst.w   d0
        rts
.none   moveq   #-1,d0
        rts

; DOS: event_source_queued 0x1EADD; record: opening.md#input
mouse_event:
        bsr     cursor_move
        moveq   #0,d0
        move.b  mouse_keys,d1           ; bit 1 left, bit 0 right: the PC's are the other way
        ifd     TAP_ON
        bsr     tap_buttons
        endc
        lsr.b   #1,d1
        bcc.s   .left
        addq.w  #2,d0
.left   lsr.b   #1,d1
        bcc.s   .any
        addq.w  #1,d0
.any    tst.w   d0
        bne.s   .done
        moveq   #-1,d0
.done   rts

; DOS: event_pump 0x1EC8B (0x1EC3E); record: opening.md#input
; Returns the event in d0.w: -1 nothing, 1..3 mouse buttons, a key above that.
event_pump:
        bsr     update
        TAP     9,record
        tst.b   alternate
        beq.s   .keys
        sf      alternate
        bsr.s   mouse_event
        tst.w   d0
        bmi     key_event
        rts
.keys   st      alternate
        bsr     key_event
        tst.w   d0
        bmi.s   mouse_event
        rts

; DOS: cursor_set_bitmap 0x1EE3C for cursor 106C, record 0 of CURSORS.GR;
; record: opening.md#cursor
cursor_set:
        movem.l d3-d4,-(sp)
        lea     aux_name,a0
        lea     aux,a1
        move.l  #512,d0
        moveq   #0,d1
        bsr     file_read
        lea     cursors_name,a0
        lea     packed,a1
        move.l  #CURSORS_MOST,d0
        moveq   #0,d1
        bsr     file_read
        bsr     cursor_erase
        lea     packed,a0
        LEL     3(a0),d0
        add.l   d0,a0
        moveq   #0,d0
        move.b  1(a0),d0
        move.w  d0,cursor_w
        moveq   #0,d1
        move.b  2(a0),d1
        move.w  d1,cursor_h
        move.w  d0,d3
        mulu.w  d1,d3                   ; dots
        lsr.w   #1,d0
        subq.w  #1,d0
        move.w  d0,cursor_ox
        lsr.w   #1,d1
        move.w  d1,cursor_oy
        moveq   #0,d0
        move.b  3(a0),d0
        lsl.w   #4,d0
        lea     aux,a1
        add.w   d0,a1
        addq.l  #6,a0
        lea     cursor_image,a2
        moveq   #0,d2
        subq.w  #1,d3
.pair   move.b  (a0)+,d2
        ror.w   #4,d2
        move.b  (a1,d2.w),d0            ; see .nibble
        moveq   #15,d1
        and.w   d2,d1
        move.b  (a1,d1.w),(a2)+
        dbra    d3,.low
        bra.s   .done
.low    rol.w   #4,d2
        moveq   #15,d1
        and.w   d2,d1
        move.b  (a1,d1.w),(a2)+
        moveq   #0,d2
        dbra    d3,.pair
.done   movem.l (sp)+,d3-d4
        rts

; DOS: the save and the restore of the picture under the cursor, rectangles
; filled "with" 0x100 and 0x101; record: opening.md#cursor
; d0 = 1 to save, 0 to put back
cursor_copy:
        movem.l d3-d7/a3-a5,-(sp)
        move.w  d0,d7
        move.w  cursor_x,d3
        sub.w   cursor_ox,d3            ; left
        move.w  cursor_y,d4
        add.w   cursor_oy,d4
        addq.w  #1,d4                   ; upper line
        move.w  d3,d5
        add.w   cursor_w,d5
        subq.w  #1,d5                   ; right
        move.w  d4,d6
        sub.w   cursor_h,d6             ; lower line
        TAP     24,d3,d4,d5,d6
        lea     cursor_under,a3
        lea     row,a4
.line   move.w  d3,d2
.dot    cmp.w   clip_left,d2
        blt.s   .out
        cmp.w   clip_right,d2
        bgt.s   .out
        cmp.w   clip_top,d4
        bgt.s   .out
        cmp.w   clip_bottom,d4
        blt.s   .out
        moveq   #0,d0
        move.w  (a4,d4.w*2),d0
        lsl.l   #2,d0
        ext.l   d2
        add.l   d2,d0
        move.l  vram,a5
        add.l   d0,a5
        tst.w   d7
        beq.s   .back
        move.b  (a5),(a3)
        bra.s   .out
.back   move.b  (a3),(a5)
        moveq   #1,d1
        bsr     mark
.out    addq.l  #1,a3
        addq.w  #1,d2
        cmp.w   d5,d2
        ble.s   .dot
        subq.w  #1,d4
        cmp.w   d6,d4
        bge.s   .line
        movem.l (sp)+,d3-d7/a3-a5
        rts

; DOS: cursor_redraw 0x1E76B; record: opening.md#cursor
cursor_erase:
        tst.b   cursor_drawn
        beq.s   .none
        moveq   #0,d0
        bsr     cursor_copy
.none   rts

; DOS: 0x1F367; record: opening.md#cursor
cursor_draw:
        movem.l d3-d5,-(sp)
        moveq   #1,d0
        bsr     cursor_copy
        st      cursor_drawn
        st      transparent
        st      clip_blits
        move.w  cursor_x,d0
        sub.w   cursor_ox,d0
        move.w  cursor_y,d1
        add.w   cursor_oy,d1
        lea     cursor_image,a0
        move.w  cursor_h,d2
        move.w  cursor_w,d3
        moveq   #0,d4
        moveq   #0,d5
        bsr     blit
        sf      transparent
        sf      clip_blits
        clr.b   fill
        movem.l (sp)+,d3-d5
        rts

; DOS: 0x1E7B7; record: opening.md#cursor
cursor_show:
        addq.w  #1,cursor_shown
        cmp.w   #1,cursor_shown
        beq.s   cursor_draw
        rts

; DOS: 0x1E7CD; record: opening.md#cursor
cursor_hide:
        subq.w  #1,cursor_shown
        bne.s   .done
        tst.b   cursor_drawn
        beq.s   .done
        bsr     cursor_erase
        sf      cursor_drawn
        move.b  #1,fill
.done   rts

; DOS: 0x1ED74 with cursor 106C; record: opening.md#cursor
cursor_push:
        bsr.s   cursor_hide
        bsr     cursor_set
        bra.s   cursor_show

; DOS: 0x1EF76, the mouse's part; record: opening.md#cursor
cursor_move:
        movem.l d3-d4,-(sp)
        bsr     mouse_motion
        ext.l   d0
        ext.l   d1
        divs.w  #2,d0                   ; 0x24828: * 100 / 200
        divs.w  #2,d1
        move.w  d0,d3
        move.w  d1,d4
        or.w    d3,d1
        beq.s   .done
        tst.b   cursor_drawn
        beq.s   .away
        bsr     cursor_erase
        sf      cursor_drawn
.away   move.w  cursor_x,d0
        add.w   d3,d0
        bpl.s   .right
        moveq   #0,d0
.right  cmp.w   #$13f,d0
        ble.s   .x
        move.w  #$13f,d0
.x      move.w  d0,cursor_x
        move.w  cursor_y,d0
        sub.w   d4,d0
        bpl.s   .top
        moveq   #0,d0
.top    cmp.w   #$c7,d0
        ble.s   .y
        move.w  #$c7,d0
.y      move.w  d0,cursor_y
        tst.w   cursor_shown
        ble.s   .done
        bsr     cursor_draw
.done   movem.l (sp)+,d3-d4
        rts
