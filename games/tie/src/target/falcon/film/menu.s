; The main menu: doors that open under the pointer, the sign that names them,
; and what a click leads to.  Target: MC68030.  Record: menu.md
;
; The hangar, the doors and the sign are actors of film.s.  Its two background
; pictures cover the display and never change, so they are kept as a page of
; their own.  When doors or the sign have changed, the groups under them are
; taken from there, and what lies over them is drawn again; nothing else is.

DOORS           equ     8
CHANGING        equ     DOORS+1         ; the sign is the last
FONT_SPACE      equ     1               ; 0x9C9C3: between two letters

; A place: left, top, right and bottom (outside), door * 4, the state behind it
; and the number of its text
PLACE_SIZE      equ     14
        macro   PLACE
        dc.w    \1,\2,\3,\4,4*\5,\6,\7
        endm

; DOS: 0x70820 ff., in its order; record: menu.md#places
places: PLACE   82,64,128,90,2,160,$2a
        PLACE   220,64,260,90,3,150,$25
        PLACE   272,68,304,94,4,140,$26
        PLACE   0,110,34,146,5,101,$27
        PLACE   44,96,82,126,6,120,$28
        PLACE   130,86,168,106,7,130,$29
places_end:

menu_scene:
        dc.l    menu_input,menu_update,menu_draw
        dc.w    2,$1000

; DOS: 0x70820; record: menu.md#setup
; Returns 0 if something is missing or not supported.
menu_load:
        movem.l d3-d4/a3-a4,-(sp)
        lea     font_name,a0
        lea     big_font,a1
        bsr     font_load
        tst.w   d0
        beq     .no
        lea     big_font,a0
        bsr     font_use
        tst.w   font_wide
        beq     .no                     ; text_draw needs a word for each line
        move.l  #"TEXT",d0
        lea     text_name,a0
        bsr     find_resource
        move.l  a0,texts
        beq     .no
        lea     menu_name,a0
        bsr     film_load
        tst.w   d0
        beq     .no
        lea     door_names,a3
        lea     doors,a4
        moveq   #DOORS-1,d3
.door   move.l  a3,a0
        lea     actors,a1
        bsr.s   actor_find
        beq.s   .no
        move.l  a1,(a4)+
        addq.l  #8,a3
        dbra    d3,.door
        lea     sign_name,a0
        bsr     actor_make
        move.l  d0,sign
        beq.s   .no
        move.l  d0,a0
        move.l  #sign_paint,A_PAINT(a0)
        bsr.s   under_make
        lea     menu_film,a0
        bsr     film_keep
        moveq   #1,d0
        bra.s   .end
.no     moveq   #0,d0
.end    movem.l (sp)+,d3-d4/a3-a4
        rts

; DOS: 0x91680; record: menu.md#setup
; a0 = eight characters, a1 = the actor to begin with: the first of that name in
; a1, or the Z flag if there is none.
actor_find:
        move.w  actor_count,d0
        mulu.w  #A_SIZE,d0
        add.l   #actors,d0
        cmp.l   d0,a1
        bhs.s   .none
        move.l  A_NAME(a1),a2
        move.l  (a2)+,d0
        cmp.l   (a0),d0
        bne.s   .other
        move.l  (a2),d0
        cmp.l   4(a0),d0
        beq.s   .found
.other  lea     A_SIZE(a1),a1
        bra.s   actor_find
.found  moveq   #1,d0
        rts
.none   moveq   #0,d0
        rts

; Target artefact: main-1 and main-2, the first two actors, as a page.
under_make:
        move.l  page_space,d0
        move.l  d0,under
        move.l  d0,page_back
        move.l  #dirty,map_back
        move.l  #touched,list_at
        bsr     dirty_clear
        lea     actors,a1
        bsr.s   .draw
        lea     actors+A_SIZE,a1
.draw   move.w  #1,A_UNDER(a1)
        bsr     actor_convert
        bra     delt_draw

dirty_clear:
        lea     dirty,a0
        move.w  #GROUPS/16-1,d0
.clear  clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d0,.clear
        rts

; DOS: 0x914C0 and 0x9F280 for what has changed; record: menu.md#falcon
; The page that is not shown is one picture behind the other: it needs what has
; changed now and what had changed then.
menu_draw:
        movem.l d3-d7/a3-a6,-(sp)
.shown  tst.b   base_new
        bne.s   .shown
        moveq   #1,d0
        sub.w   page,d0
        lea     pages,a0
        move.l  (a0,d0.w*4),a4
        move.l  #dirty,map_now
        bsr.s   dirty_clear
        move.w  menu_changed,d7
        move.w  menu_before,d0
        move.w  d7,menu_before
        or.w    d0,d7
        lea     doors,a3
        moveq   #CHANGING-1,d6
.changed
        move.l  (a3)+,a1
        lsr.w   #1,d7
        bcc.s   .next_changed
        bsr.s   box_restore
.next_changed
        dbra    d6,.changed
        lea     order,a3
        move.w  actor_count,d6
        bra.s   .next
.actor  move.l  (a3)+,a1
        tst.w   A_SHOWN(a1)
        beq.s   .next
        tst.w   A_UNDER(a1)
        bne.s   .next
        bsr     actor_convert
        bsr.s   delt_over
.next   dbra    d6,.actor
        st      page_ready
        movem.l (sp)+,d3-d7/a3-a6
        rts

; The background to the groups of an actor's box; all pictures of a door have
; the same.  a1 = actor, a4 = page
box_restore:
        movem.l d6/a3,-(sp)
        move.l  A_PICTURES(a1),a0
        move.l  (a0),a0
        movem.w (a0),d1-d4              ; left, top, right, bottom
        sub.w   d2,d4                   ; lines less one
        lsr.w   #4,d1
        lsr.w   #4,d3
        sub.w   d1,d3                   ; columns less one
        mulu.w  #WIDTH/16,d2
        add.w   d1,d2                   ; the first group
        lea     dirty,a5
        add.w   d2,a5
        lsl.l   #4,d2
        lea     (a4,d2.l),a1
        move.l  under,a0
        add.l   d2,a0
        moveq   #WIDTH/16-1,d5
        sub.w   d3,d5                   ; groups from the end of a line to the next
        move.w  d5,d6
        lsl.w   #4,d6
.line   move.w  d3,d0
.group  st      (a5)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d0,.group
        add.w   d5,a5
        add.w   d6,a0
        add.w   d6,a1
        dbra    d4,.line
        movem.l (sp)+,d6/a3
        rts

; What an actor has in the groups that are made again: `map_now` has a mark for
; each.  a0 = its picture, a1 = actor, a4 = page, which is kept
delt_over:
        move.w  A_CACHED(a1),d4
        moveq   #0,d5
        move.w  2(a0),d5
        add.w   A_Y(a1),d5
        mulu.w  #WIDTH,d5
        move.l  A_CACHE(a1),a0
        move.l  map_now,a5
        bra.s   .next
.group  moveq   #0,d0
        move.w  (a0)+,d0
        add.l   d5,d0
        move.w  d0,d1
        lsr.w   #4,d1
        tst.b   (a5,d1.w)
        beq.s   .other
        lea     (a4,d0.l),a1
        move.w  (a0)+,d1
        not.w   d1
        beq.s   .whole
        move.w  d1,d0
        swap    d1
        move.w  d0,d1
        rept    4
        move.l  (a1),d0
        and.l   d1,d0
        or.l    (a0)+,d0
        move.l  d0,(a1)+
        endr
        dbra    d4,.group
        rts
.whole  move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        dbra    d4,.group
        rts
.other  lea     G_SIZE-2(a0),a0
.next   dbra    d4,.group
        rts

; DOS: 0x70820 after the loading; record: menu.md#setup
; Returns whether a key ended it; otherwise menu_next is the state to go to.
menu_play:
        lea     menu_film,a0
        bsr     film_take
        bsr     film_rewind
        lea     big_font,a0
        bsr     font_use
        move.l  #menu_scene,scene
        lea     doors,a0
        moveq   #DOORS-1,d0
.door   move.l  (a0)+,a1
        clr.w   A_STATE(a1)
        clr.w   A_FLAG(a1)
        dbra    d0,.door
        move.l  sign,a1
        clr.w   A_SHOWN(a1)
        clr.w   A_FLAG(a1)
        clr.w   menu_next
        clr.w   menu_chosen
        clr.l   place_held
        clr.b   button_was
        clr.b   mouse_seen
        move.l  #190<<16+100,mouse_x    ; 0x7082A
        ifd     REPLAY
        move.l  replay,replay_at
        move.l  replay+4,replay_end
        endc
        st      menu_on
        bsr     film_play
        sf      menu_on
        sf      pointer_on
        st      pointer_new
        move.w  d0,-(sp)
        lea     menu_film,a0
        bsr     film_keep
        move.w  (sp)+,d0
        rts

; DOS: 0x8F5A8; record: menu.md#input
; What the frame knows of the mouse: d0.l = x and y, d1.b = the buttons.  A
; click between two frames counts, and so does the release between two clicks.
mouse_take:
        ifd     REPLAY
        move.l  replay_at,a0
        move.l  (a0)+,d0
        move.b  1(a0),d1
        addq.l  #2,a0
        tst.b   keys_on
        beq.s   .mouse
        move.w  (a0)+,key_now
        move.w  (a0)+,desk_blink
.mouse  cmp.l   replay_end,a0
        bhs.s   .last
        move.l  a0,replay_at
        bra.s   .more
.last   tst.b   keys_on
        beq.s   .more
        bset    #0,replay_over          ; the registration has to be at its end too
        beq.s   .more
        move.w  #-1,menu_next
.more   move.l  d0,mouse_x
        st      pointer_new
        rts
        else
        move.w  sr,-(sp)
        or.w    #$700,sr
        move.l  mouse_x,d0
        move.b  mouse_keys,d1
        beq.s   .open
        or.b    d1,mouse_seen           ; still down
        move.l  d0,pressed
.open   move.b  mouse_seen,d1
        beq.s   .taken
        tst.b   mouse_up
        beq.s   .down
        cmp.b   button_was,d1
        bne.s   .down
        moveq   #0,d1                   ; it was up in between
        bra.s   .taken
.down   move.l  pressed,d0
.taken  clr.b   mouse_seen
        tst.b   mouse_keys
        seq     mouse_up
        move.w  (sp)+,sr
        rts
        endc

; DOS: 0xAB5A8, 0xABC00; record: menu.md#input
; a0 = places, a1 = their end.  Returns the one that has the pointer in a0, or 0,
; and in d0 what happens to it: 1 the button went down, 2 it is held, 3 it is up
; again.  A place where the button went down keeps the pointer until then.
place_take:
        movem.l d3-d4/a3-a4,-(sp)
        move.l  a0,a3
        move.l  a1,a4
        ifd     LIVE_ON
        bsr     live_send
        endc
        bsr     mouse_take
        tst.b   keys_on
        beq.s   .no_keys
        bsr     key_take
.no_keys
        move.l  d0,place_at
        moveq   #0,d4
        tst.b   d1
        beq.s   .open
        moveq   #1,d4
        tst.b   button_was
        beq.s   .event
        moveq   #2,d4
        bra.s   .event
.open   tst.b   button_was
        beq.s   .event
        moveq   #3,d4
.event  move.b  d1,button_was
        move.l  place_held,d3
        bne.s   .held
        cmp.w   #1,d4
        beq.s   .search
        moveq   #0,d4                   ; not over what was pressed
.search move.w  d0,d1                   ; y
        swap    d0                      ; x
        move.l  a3,a0
.place  cmp.w   (a0),d0
        blt.s   .next
        cmp.w   2(a0),d1
        blt.s   .next
        cmp.w   4(a0),d0
        bge.s   .next
        cmp.w   6(a0),d1
        blt.s   .over
.next   lea     PLACE_SIZE(a0),a0
        cmp.l   a4,a0
        blo.s   .place
        sub.l   a0,a0
        bra.s   .done
.held   move.l  d3,a0
.over   cmp.w   #1,d4
        bne.s   .kept
        move.l  a0,place_held
.kept   cmp.w   #3,d4
        bne.s   .done
        clr.l   place_held
.done   move.w  d4,d0
        movem.l (sp)+,d3-d4/a3-a4
        rts

; DOS: 0x70CC0; record: menu.md#places
menu_input:
        lea     places,a0
        lea     places_end,a1
        bsr     place_take
        move.l  a0,d1
        beq.s   .done
        cmp.w   #3,d0
        bne.s   .show
        move.w  10(a0),menu_chosen
.show   move.w  8(a0),d0                ; the door opens, the sign shows
        lea     doors,a1
        move.l  (a1,d0.w),a1
        move.w  #1,A_FLAG(a1)
        move.l  sign,a1
        move.w  #1,A_FLAG(a1)
        cmp.l   sign_place,a0
        beq.s   .done
        move.l  a0,sign_place
        clr.l   A_KEY(a1)               ; its picture is another
        st      sign_new
.done   rts

; DOS: 0x70DD4 (the chosen place), 0x70FF8 (a door), 0x70E14 (the sign);
; record: menu.md#places, #doors, #sign
; Returns whether the picture is another than in the frame before; the bits of
; menu_changed say where.
menu_update:
        movem.l d3-d4,-(sp)
        move.w  menu_chosen,menu_next
        moveq   #0,d3
        lea     doors,a0
        moveq   #0,d4
.door   move.l  (a0)+,a1
        move.w  A_STATE(a1),d0
        tst.w   A_FLAG(a1)
        beq.s   .closing
        clr.w   A_FLAG(a1)
        addq.w  #1,d0
        cmp.w   A_COUNT(a1),d0
        bhs.s   .same
        bra.s   .step
.closing
        subq.w  #1,d0
        bmi.s   .same
.step   move.w  d0,A_STATE(a1)
        bset    d4,d3
.same   addq.w  #1,d4
        cmp.w   #DOORS,d4
        blo.s   .door
        move.l  (a0),a1                 ; the sign
        move.w  A_FLAG(a1),d0
        clr.w   A_FLAG(a1)
        cmp.w   A_SHOWN(a1),d0
        beq.s   .steady
        move.w  d0,A_SHOWN(a1)
        bset    d4,d3
.steady tst.b   sign_new
        beq.s   .old
        sf      sign_new
        bset    d4,d3
.old    move.w  d3,menu_changed
        cmp.w   #2,frame
        bhs.s   .begun
        move.w  d3,menu_before          ; menu_draw is not called yet
        moveq   #1,d3
.begun  move.w  d3,d0
        movem.l (sp)+,d3-d4
        rts

; DOS: 0xA2570; record: menu.md#text
; Line d0 of the first block of TIETEXT0's texts, in a0.
text_line:
        move.l  texts,a0
        addq.l  #4,a0
        bra.s   .count
.line   tst.b   (a0)+
        bne.s   .line
.count  dbra    d0,.line
        rts

; DOS: 0x70E78, 0x9ADFC; record: menu.md#sign
; a1 = the sign, a4 = the canvas with its picture, which covers its box: the
; text into the middle of it, twice.
sign_paint:
        move.l  a3,-(sp)
        move.l  sign_place,a0
        move.w  12(a0),d0
        bsr.s   text_line
        move.l  a0,a3
        bsr.s   sign_middle
        lea     WIDTH+1(a1),a1
        moveq   #16,d0
        move.l  a3,a0
        bsr     text_draw
        lea     -WIDTH-1(a1),a1
        moveq   #15,d0
        move.l  a3,a0
        bsr     text_draw
        move.l  (sp)+,a3
        rts

; DOS: 0x9D874; record: menu.md#text
; a0 = a text, a1 = actor, a4 = the canvas with its picture: returns in a1 the
; place in the canvas where the text is in the middle of the picture's box.
sign_middle:
        movem.l d3-d4/a2,-(sp)
        move.l  A_PICTURES(a1),a2
        move.l  (a2),a2                 ; left, top, right, bottom
        bsr     text_width
        move.w  4(a2),d3
        addq.w  #1,d3
        sub.w   (a2),d3
        sub.w   d0,d3
        asr.w   #1,d3
        add.w   (a2),d3                 ; x
        add.w   A_X(a1),d3
        move.w  6(a2),d4
        addq.w  #1,d4
        sub.w   2(a2),d4
        sub.w   font_height,d4
        asr.w   #1,d4                   ; the line in the picture
        mulu.w  #WIDTH,d4
        lea     (a4,d4.l),a1
        add.w   d3,a1
        movem.l (sp)+,d3-d4/a2
        rts

; DOS: 0x9CB9C; record: menu.md#font
; a0 = a font's name, a1 = where it is noted; returns 0 if it is not there or not
; supported.
font_load:
        move.l  a1,-(sp)
        move.l  #"FONT",d0
        bsr     find_resource
        move.l  (sp)+,a1
        move.l  a0,d0
        beq.s   .no
        LE      (a0)+,d0
        move.w  d0,FONT_FIRST(a1)
        LE      (a0)+,d1
        move.w  d1,FONT_COUNT(a1)
        LE      (a0)+,d0                ; the bits of a line of a letter
        lsr.w   #4,d0
        move.w  d0,FONT_WIDE(a1)
        subq.w  #1,d0
        bhi.s   .no
        LE      (a0)+,d0
        move.w  d0,FONT_HEIGHT(a1)
        addq.l  #4,a0
        move.l  a0,(a1)
        add.w   d1,a0
        move.l  a0,FONT_GLYPHS(a1)
        moveq   #1,d0
        rts
.no     moveq   #0,d0
        rts

; Target artefact: a0 = the font for the next texts.
font_use:
        lea     font,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        rts

; DOS: 0x9D4D0; record: menu.md#font
; a0 = text; returns its width.
text_width:
        move.l  a2,-(sp)
        move.l  font,a2
        moveq   #0,d0
        moveq   #0,d1
        bra.s   .next
.letter sub.w   font_first,d1
        cmp.w   font_count,d1
        bhs.s   .next                   ; the font has it not
        moveq   #0,d2
        move.b  (a2,d1.w),d2
        add.w   d2,d0
        tst.b   (a0)
        beq.s   .next
        addq.w  #FONT_SPACE,d0
.next   moveq   #0,d1
        move.b  (a0)+,d1
        bne.s   .letter
        move.l  (sp)+,a2
        rts

; DOS: 0xB2A80; record: menu.md#font
; a0 = text, a1 = its place in the canvas, which is kept, d0 = colour.
text_draw:
        movem.l d3-d4/a1-a4,-(sp)
        bra.s   .next
.letter sub.w   font_first,d1
        cmp.w   font_count,d1
        bhs.s   .next
        move.w  font_height,d2
        move.w  d1,d3
        mulu.w  d2,d3
        move.l  font_glyphs,a3
        lea     (a3,d3.l*2),a3
        move.l  a1,a2
        bra.s   .lines
.line   move.w  (a3)+,d3                ; its pixels, the first in bit 15
        beq.s   .empty
        move.l  a2,a4
.pixel  add.w   d3,d3
        bcc.s   .clear
        move.b  d0,(a4)
.clear  addq.l  #1,a4
        tst.w   d3
        bne.s   .pixel
.empty  lea     WIDTH(a2),a2
.lines  dbra    d2,.line
        move.l  font,a3
        moveq   #0,d2
        move.b  (a3,d1.w),d2
        lea     FONT_SPACE(a1,d2.w),a1
.next   moveq   #0,d1
        move.b  (a0)+,d1
        bne.s   .letter
        movem.l (sp)+,d3-d4/a1-a4
        rts
