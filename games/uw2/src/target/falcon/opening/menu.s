; The pictures of BYT.ARK and the main menu.
; Target: MC68030; records: opening.md#pictures, opening.md#menu

; DOS: 0x9A5EA; record: opening.md#pictures
; d0 = slot
picture_draw:
        movem.l d3-d5,-(sp)
        bsr     ark_read
        bsr     clip_full
        move.b  transparent,-(sp)
        sf      transparent
        lea     picture,a0
        moveq   #0,d0
        move.w  #$c7,d1
        move.w  #HEIGHT,d2
        move.w  #WIDTH,d3
        moveq   #0,d4
        moveq   #0,d5
        bsr     blit
        move.b  (sp)+,transparent
        movem.l (sp)+,d3-d5
        rts

; DOS: picture_show 0x9A5A0; record: opening.md#pictures
; d0 = palette, d1 = slot
picture_show:
        TAP     0,d0,d1
        movem.l d3-d4,-(sp)
        move.w  d0,d3
        move.w  d1,d4
        bsr     reset_clip
        bsr     page_flip
        move.w  d4,d0
        bsr.s   picture_draw
        move.w  d3,d0
        bsr     pal_load
        bsr     page_show
        movem.l (sp)+,d3-d4
        bra     page_flip

; A button of the menu
        rsreset
BU_X            rs.w    1
BU_Y            rs.w    1
BU_W            rs.w    1
BU_H            rs.w    1
BU_DARK         rs.l    1               ; its picture
BU_LIT          rs.l    1               ; ... when it is the chosen one
BU_SIZE         rs.b    0
BUTTONS         equ     3               ; four when a game is saved

; DOS: 0x98DE2 for every record of OPBTN.GR; record: opening.md#menu
buttons_load:
        movem.l d3/a3,-(sp)
        lea     buttons_name,a0
        lea     buttons_file,a1
        move.l  #BUTTONS_MOST,d0
        moveq   #0,d1
        bsr     file_read
        lea     buttons,a0
        lea     exe_buttons,a1
        lea     buttons_file+3,a2
        moveq   #4-1,d3
.button LE      8(a1),d0
        move.w  d0,BU_X(a0)
        LE      10(a1),d0
        move.w  d0,BU_Y(a0)
        lea     buttons_file,a3
        LEL     (a2)+,d0
        add.l   d0,a3
        moveq   #0,d0
        move.b  1(a3),d0
        move.w  d0,BU_W(a0)
        move.b  2(a3),d0
        move.w  d0,BU_H(a0)
        addq.l  #5,a3
        move.l  a3,BU_DARK(a0)
        lea     buttons_file+5,a3
        LEL     (a2)+,d0
        add.l   d0,a3
        move.l  a3,BU_LIT(a0)
        lea     BU_SIZE(a0),a0
        lea     16(a1),a1
        dbra    d3,.button
        movem.l (sp)+,d3/a3
        rts

; DOS: buttons_draw 0x98E8C, the picture kind; record: opening.md#menu
; d0 = the chosen one
buttons_draw:
        TAP     20,#BUTTONS,,,#0,d0
        movem.l d3-d7/a3,-(sp)
        move.w  d0,d6
        bsr     cursor_hide
        lea     buttons,a3
        moveq   #0,d7
.button move.w  BU_X(a3),d0
        move.w  BU_Y(a3),d1
        move.w  BU_H(a3),d2
        move.w  BU_W(a3),d3
        moveq   #0,d4
        moveq   #0,d5
        move.l  BU_DARK(a3),a0
        cmp.w   d6,d7
        bne.s   .draw
        move.l  BU_LIT(a3),a0
.draw   bsr     blit
        lea     BU_SIZE(a3),a3
        addq.w  #1,d7
        cmp.w   #BUTTONS,d7
        blt.s   .button
        movem.l (sp)+,d3-d7/a3
        bra     cursor_show

; DOS: 0x992FF, the picture kind; record: opening.md#menu
; Follows the mouse while a button is held.  Returns the choice, that and
; BUTTONS if the mouse was let go beside it, or -1.
menu_drag:
        movem.l d3-d5/a3,-(sp)
        moveq   #-1,d3                  ; the one it was over last
        moveq   #1,d4                   ; still there
.more   bsr     event_pump
        tst.w   d0
        ble.s   .done
        lea     buttons,a3
        moveq   #0,d5
.look   move.w  cursor_x,d0
        sub.w   BU_X(a3),d0
        blt.s   .other
        cmp.w   BU_W(a3),d0
        bge.s   .other
        move.w  BU_Y(a3),d0
        sub.w   cursor_y,d0
        blt.s   .other
        cmp.w   BU_H(a3),d0
        bge.s   .other
        moveq   #1,d4
        cmp.w   d3,d5
        beq.s   .more
        move.w  d5,d3
        move.w  d5,d0
        bsr     buttons_draw
        bra.s   .more
.other  lea     BU_SIZE(a3),a3
        addq.w  #1,d5
        cmp.w   #BUTTONS,d5
        blt.s   .look
        moveq   #0,d4
        cmp.w   #-1,d3
        bne.s   .more
        moveq   #1,d4
        bra.s   .more
.done   move.w  d3,d0
        tst.w   d4
        bne.s   .there
        addq.w  #BUTTONS,d0
.there  movem.l (sp)+,d3-d5/a3
        rts

; DOS: menu_choose 0x994EC; record: opening.md#menu
; d0 = the one that is lit first.  Returns the choice, or -1.
menu_choose:
        TAP     21,#BUTTONS,,,#0,d0
        movem.l d3-d4/a3,-(sp)
        move.w  d0,d3
        moveq   #-2,d4                  ; the choice
.again  moveq   #3,d0
        bsr     font_load
        move.w  d3,d0
        bsr     buttons_draw
        moveq   #1,d0
        bsr     font_load
.wait   bsr     event_pump
        tst.w   d0
        bmi.s   .wait
        lea     .keys(pc),a0
.find   move.w  (a0)+,d1
        beq.s   .found
        move.w  (a0)+,d2
        cmp.w   d1,d0
        bne.s   .find
        jsr     .do(pc,d2.w)
.found  tst.w   d3
        bpl.s   .low
        moveq   #0,d3
.low    cmp.w   #BUTTONS-1,d3
        ble.s   .high
        moveq   #BUTTONS-1,d3
.high   cmp.w   #-1,d4
        blt.s   .again
        move.w  d4,d0
        movem.l (sp)+,d3-d4/a3
        rts
.do
.up     subq.w  #1,d3
        rts
.down   addq.w  #1,d3
        rts
.first  moveq   #0,d3
        rts
.last   moveq   #BUTTONS-1,d3
        rts
.leave  moveq   #-1,d4
        rts
.enter  move.w  d3,d4
        rts
.mouse  bsr     menu_drag
        tst.w   d0
        bmi.s   .none
        cmp.w   #BUTTONS,d0
        bge.s   .beside
        move.w  d0,d3
        move.w  d0,d4
.none   rts
.beside sub.w   #BUTTONS,d0
        move.w  d0,d3
        rts
.keys
        dc.w    1,.mouse-.do,2,.mouse-.do,3,.mouse-.do,$0d,.enter-.do
        dc.w    $8d,.up-.do,$8f,.up-.do,$a6,.up-.do,$a8,.up-.do,$162,.up-.do,$170,.up-.do
        dc.w    $91,.down-.do,$93,.down-.do,$aa,.down-.do,$ac,.down-.do,$166,.down-.do,$16e,.down-.do
        dc.w    $8c,.first-.do,$8e,.first-.do,$a5,.first-.do,$a7,.first-.do,$23c,.first-.do
        dc.w    $92,.last-.do,$94,.last-.do,$ab,.last-.do,$23e,.last-.do,$278,.leave-.do,0

; DOS: main_menu 0x98FD8 while no game is saved; record: opening.md#menu
; d0 = 1: the intro first.  Creating a character is not ported: it returns the
; 0 of a player who leaves it, and the menu goes on.  Returns where the
; original ends the program.
main_menu:
        TAP     19,d0
        movem.l d3,-(sp)
        tst.w   d0                      ; 0x98E54
        beq.s   .menu
        bsr     .intro
.menu   bsr     cursor_push
        bsr     cursor_show
        moveq   #0,d3                   ; the last choice
.again  TAP     22,#1
        cmp.w   #3,d3
        bgt.s   .choose
        bsr     cursor_hide
        moveq   #5,d0
        bsr     picture_draw
        bsr     cursor_show
        bsr     buttons_load
        cmp.w   #3,d3
        beq.s   .choose
        moveq   #1,d0
        bsr     buttons_draw
        moveq   #2,d0
        lea     menu_pal,a1
        bsr     pal_read
        lea     menu_pal,a0
        moveq   #2,d0
        bsr     fade_in
.choose moveq   #1,d0
        bsr     menu_choose
        move.w  d0,d3
        bmi.s   .leave
        beq.s   .introduction
        subq.w  #1,d0
        beq.s   .create
        moveq   #10,d0                  ; 0x92C20
        bsr     cutscene_play
        bra.s   .again
.introduction
        bsr.s   .intro
        bra.s   .again
.create lea     menu_pal,a0
        moveq   #2,d0
        bsr     fade_out
        bra.s   .again
.leave  movem.l (sp)+,d3
        rts
.intro  moveq   #0,d0
        bsr     cutscene_play
        moveq   #1,d0
        bra     cutscene_play
