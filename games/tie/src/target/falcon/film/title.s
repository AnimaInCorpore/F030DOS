; The title: the line of the long time ago, the name that flies off among the stars,
; the text that climbs up the screen and away.  Target: MC68030.
; Record: title.md, reference browser/tie-title.js
;
; Pictures and frames go the way of an animation (scene.s, layers.s).  The name and
; the text are another picture in every frame, but of few colours: they are put
; together as bits, a row at a time, and their lists (layers.s) made from those.

TEXT_LINES      equ     18
TEXT_ROWS       equ     20              ; screen rows of a line
TEXT_SLOTS      equ     10              ; room for as many lines
HORIZON         equ     $28             ; where a line has no width left
TITLE_END       equ     $2b2            ; its last frame
BIT_ROW         equ     44              ; 22 words

; A line of the text
TL_Y            equ     0
TL_PART         equ     2
TL_SPEED        equ     4
TL_MORE         equ     6
TL_THERE        equ     8
TL_WRITTEN      equ     10
TL_TEXT         equ     12
TL_SIZE         equ     16

; Memory for it, taken from the arena before the pictures
TP_PAGE         equ     0               ; the lines as they are written: a byte a pixel
TP_BITS         equ     WIDTH*TEXT_ROWS*TEXT_SLOTS      ; their rows on the screen
TP_PLACES       equ     TP_BITS+HEIGHT*BIT_ROW          ; the name: where its columns
TP_LINES        equ     TP_PLACES+1024                  ; and lines go
TP_ROWS         equ     TP_LINES+1024                   ; a line's runs, by lines
TP_RUNS         equ     TP_ROWS+1024
TP_TEXT_LIST    equ     TP_RUNS+32768
TP_NAME_LIST    equ     TP_TEXT_LIST+L_ROWS+HEIGHT*(ROW_SIZE+4+20*22+2)
TP_SIZE         equ     TP_NAME_LIST+L_ROWS+HEIGHT*(ROW_SIZE+4+20*22+2)

        macro   TITLE                   ; offset, address register
        move.l  title_space,\2
        add.l   #\1,\2
        endm

; DOS: 0x668A0; record: title.md
; The title; returns whether the pilot has left it with Enter or the right button.
title_play:
        movem.l d3-d4/a3-a5,-(sp)
        moveq   #0,d4
        bsr     scene_begin
        move.w  #8,scene_state
        lea     title_file,a0
        bsr     scene_file
        tst.l   d0
        beq     .done
        bsr     files_scene
        bsr     arena_open
        tst.w   d0
        beq     .done
        move.l  arena,title_space
        add.l   #TP_SIZE,arena
        move.l  #nothing,made
        clr.w   actor_count
        clr.w   actors_made
        clr.w   film_blocks             ; it is no film
        move.w  #TITLE_END+1,film_frames
        lea     target,a0               ; black until its palettes are in it
        move.w  #COLOURS/4-1,d0
.black  clr.l   (a0)+
        dbra    d0,.black
        bsr     text_open               ; the frontmost first: 0x910A8
        tst.w   d0
        beq.s   .done
        lea     title_actors,a4
        lea     title_layers,a5
        moveq   #3-1,d3
.actor  move.l  a4,a0
        bsr     actor_make
        tst.l   d0
        beq.s   .done
        move.l  d0,a3
        move.w  (a5)+,A_LAYER(a3)
        move.w  (a5)+,A_X(a3)
        move.w  (a5)+,A_Y(a3)
        move.l  (a5)+,A_STEP(a3)
        cmp.l   #name_step,A_STEP(a3)
        bne.s   .next
        bsr     name_open
.next   lea     12(a4),a4
        dbra    d3,.actor
        st      sort_new
        lea     title_hooks,a0
        bsr     layers_play
        move.w  d0,d4
.done   bsr     scene_close
        move.w  d4,d0
        movem.l (sp)+,d3-d4/a3-a5
        rts

; DOS: 0x668A0; record: title.md#colours
; Before the actors' steps: its palettes come in the first frame.
title_frame:
        tst.w   frame
        bne.s   .done
        move.l  #"PLTT",d0
        lea     title_name,a0
        bsr     find_resource
        lea     target,a1
        bsr     palette_load
        move.l  #"PLTT",d0
        lea     standard_name,a0
        bsr     find_resource
        lea     target,a1
        bsr     palette_load
        moveq   #2,d0
        bra.s   title_transition
.done   rts

; a transition of type 2 with the colours' type d0
title_transition:
        move.w  #2,asked_image
        move.w  d0,asked_colour
        bra     transition

; DOS: 0x66B9C; record: title.md#frames
title_after:
        move.w  frame,d0
        cmp.w   #$26c,d0
        blo.s   .done
        btst    #0,d0
        beq.s   .end
        addq.w  #1,title_dim
.end    cmp.w   #TITLE_END-1,d0
        bne.s   .done
        lea     text_lines,a0
        moveq   #TEXT_LINES-1,d0
.line   clr.w   TL_THERE(a0)
        lea     TL_SIZE(a0),a0
        dbra    d0,.line
.done   rts

; DOS: the times of 0x92CFC; record: title.md#frames
ago_step:
        cmp.w   #$26,frame
        slo     d0
        and.w   #1,d0
        move.w  d0,A_SHOWN(a3)
        rts

; DOS: 0x66E80; record: title.md#frames
stars_step:
        move.w  frame,d0
        beq.s   .none
        cmp.w   #$26,d0
        bne.s   .shown
        moveq   #2,d0
        bra.s   title_transition
.shown  cmp.w   #$27,d0
        bne.s   .done
        move.w  #1,A_SHOWN(a3)
.done   rts
.none   clr.w   A_SHOWN(a3)
        rts

; DOS: 0x66CB8; record: title.md#the-name
; The version for a fast machine; a slow one (0x66DFC) leaves out the flight.
name_step:
        move.w  frame,d0
        bne.s   .begun
        clr.w   A_SHOWN(a3)
        clr.w   name_scale
        rts
.begun  cmp.w   #$54,d0
        bne.s   .no_fade
        lea     current,a0              ; its colours, 0x51 to 0x60, go
        lea     target,a1
        bsr     palette_copy
        lea     target+3*$51,a0
        moveq   #3*16-1,d0
.black  clr.b   (a0)+
        dbra    d0,.black
        moveq   #5,d0
        bsr     title_transition
.no_fade
        cmp.w   #$27,frame
        bne.s   .moves
        move.w  #1,A_SHOWN(a3)
        move.w  #$1cc,name_scale
        move.w  #12,name_zoom
        clr.w   name_count
.moves  move.w  name_scale,d0
        beq.s   .done
        sub.w   name_zoom,d0
        cmp.w   #1,d0
        bge.s   .small
        moveq   #1,d0
.small  move.w  d0,name_scale
        move.w  frame,d0
        cmp.w   #$27,d0
        bls.s   .drawn
        cmp.w   #$64,d0
        bhs.s   .gone
        add.w   #$30,name_count
        cmp.w   #$100,name_count
        blo.s   .drawn
        sub.w   #$100,name_count
        subq.w  #1,name_zoom
.drawn  exg     a3,a5
        bsr     layer_gone
        exg     a3,a5
        bra     name_list
.gone   bne.s   .done
        clr.w   A_SHOWN(a3)
        clr.w   name_scale
.done   rts

; Target artefact: a3 = the name's actor: its picture as runs of a colour, by lines.
; From now on it is an actor with a list of its own.
name_open:
        movem.l d3-d7/a3-a5,-(sp)
        move.l  A_PICTURES(a3),a0
        clr.l   A_PICTURES(a3)
        move.l  (a0),a0
        move.w  4(a0),d0
        addq.w  #1,d0
        move.w  d0,title_width          ; its box begins at 0,0
        move.w  6(a0),d0
        addq.w  #1,d0
        move.w  d0,title_height
        addq.l  #8,a0
        TITLE   TP_ROWS,a5
        TITLE   TP_RUNS,a1
        moveq   #-1,d7                  ; the line that is written
.span   move.w  (a0)+,d0
        beq     .done
        move.w  (a0)+,d1                ; column
        move.w  (a0)+,d2                ; line
        cmp.w   d2,d7
        beq.s   .same
.row    move.w  #-1,(a1)+               ; the end of the line before
        addq.w  #1,d7
        move.l  a1,(a5)+
        cmp.w   d2,d7
        bne.s   .row
.same   move.w  d0,d3
        lsr.w   #1,d3
.code   tst.w   d3
        beq.s   .span
        move.w  d3,d4                   ; plain colours to the span's end
        moveq   #0,d5
        btst    #0,d0
        beq.s   .plain
        moveq   #0,d4
        move.b  (a0)+,d4
        lsr.w   #1,d4
        bcc.s   .plain
        moveq   #1,d5
.plain  sub.w   d4,d3
        tst.w   d4
        beq.s   .code
        tst.w   d5
        beq.s   .literal
        moveq   #0,d6                   ; a run
        move.b  (a0)+,d6
        move.w  d1,(a1)+                ; from, to, colour
        add.w   d4,d1
        move.w  d1,(a1)+
        move.w  d6,(a1)+
        bra.s   .code
.literal
        moveq   #0,d6
        move.b  (a0)+,d6
        move.w  d1,(a1)+
.equal  addq.w  #1,d1
        subq.w  #1,d4
        beq.s   .ends
        cmp.b   (a0),d6
        bne.s   .ends
        addq.l  #1,a0
        bra.s   .equal
.ends   move.w  d1,(a1)+
        move.w  d6,(a1)+
        tst.w   d4
        bne.s   .literal
        bra.s   .code
.done   move.w  #-1,(a1)+
        addq.w  #1,d7
.rest   cmp.w   title_height,d7         ; lines without a pixel
        bhs.s   .high
        move.l  a1,(a5)+
        move.w  #-1,(a1)+
        addq.w  #1,d7
        bra.s   .rest
.high   moveq   #0,d0
        move.w  d6,d0                   ; planes 4 to 7 are the same in all of them
        and.w   #$f0,d0
        move.w  d0,name_high
        movem.l (sp)+,d3-d7/a3-a5
        rts

; DOS: 0xB3CB0, one direction; record: title.md#scaling
; d0 = how many columns or lines, d1 = scale, d2 = the first one's place, a1 = where
; each one begins on the screen, and the end of the last.
name_places:
        movem.l d3-d4,-(sp)
        moveq   #0,d4
        move.b  d1,d4                   ; the low byte adds up
        moveq   #0,d3
        lsr.w   #8,d1
.next   move.w  d2,(a1)+
        add.w   d1,d2
        add.b   d4,d3
        bcc.s   .less
        addq.w  #1,d2
.less   dbra    d0,.next
        movem.l (sp)+,d3-d4
        rts

; DOS: 0xA2FB8; record: title.md#scaling
; d0 = columns or lines, d1 = scale: by how much the first one moves up or left when it
; grows about its middle, in d0.
name_middle:
        move.w  d1,d2
        lsr.w   #8,d2
        mulu.w  d0,d2                   ; the whole part
        and.w   #255,d1
        mulu.w  d0,d1
        lsr.l   #8,d1
        add.w   d1,d2
        sub.w   d0,d2
        bpl.s   .up
        addq.w  #1,d2                   ; round to zero
.up     asr.w   #1,d2
        move.w  d2,d0
        rts

; Target artefact: d1 to d2 (the first behind it) on the row at a2: the mask of the
; pixels in one or two groups in d0, and where they begin in a1.  Fewer than 17 pixels.
        macro   BITS_TO
        moveq   #15,d4
        and.w   d1,d4
        moveq   #-1,d0
        lsr.l   d4,d0
        add.w   d2,d4
        sub.w   d1,d4                   ; behind the last one
        moveq   #-1,d6
        lsr.l   d4,d6
        not.l   d6
        and.l   d6,d0
        move.w  d1,d4
        lsr.w   #4,d4
        lea     (a2,d4.w*2),a1
        endm

; DOS: 0xA2FB8, 0xB3CB0; record: title.md#scaling
; a3 = the name's actor: its list at the size of `name_scale`.  Each of its lines is made
; as five rows of bits, the mask and planes 0 to 3, and shown as often as it is due.
name_list:
        movem.l d3-d7/a3-a6,-(sp)
        move.w  title_width,d0
        move.w  name_scale,d1
        bsr     name_middle
        moveq   #30,d2
        sub.w   d0,d2
        move.w  title_width,d0
        move.w  name_scale,d1
        TITLE   TP_PLACES,a1
        bsr     name_places
        move.w  title_height,d0
        move.w  name_scale,d1
        bsr     name_middle
        moveq   #32,d2
        sub.w   d0,d2
        move.w  title_height,d0
        move.w  name_scale,d1
        TITLE   TP_LINES,a1
        bsr     name_places
        TITLE   TP_LINES,a4
        TITLE   TP_NAME_LIST,a1
        move.l  a1,A_LIST(a3)
        move.w  (a4),d0                 ; its first and its last line on the screen
        bpl.s   .top
        moveq   #0,d0
.top    move.w  title_height,d1
        move.w  (a4,d1.w*2),d1
        cmp.w   #HEIGHT,d1
        ble.s   .bottom
        move.w  #HEIGHT,d1
.bottom sub.w   d0,d1
        bgt.s   .seen
        clr.l   A_LIST(a3)
        bra     .done
.seen   clr.w   (a1)+
        move.w  d0,(a1)+
        move.w  #WIDTH-1,(a1)+
        add.w   d1,d0
        subq.w  #1,d0
        move.w  d0,(a1)+
        move.w  d1,(a1)+
        clr.w   (a1)+                   ; L_KIND, L_SHEET
        clr.l   (a1)+
        move.l  a1,a5                   ; its next row
        ext.l   d1
        mulu.w  #ROW_SIZE,d1
        lea     (a1,d1.l),a6            ; its next run
        TITLE   TP_ROWS,a3
        move.w  title_height,d7
        bra     .next
.line   move.l  (a3)+,a0                ; the line's runs
        move.w  (a4)+,d0
        bpl.s   .first
        moveq   #0,d0
.first  move.w  (a4),d1
        cmp.w   #HEIGHT,d1
        ble.s   .last
        move.w  #HEIGHT,d1
.last   sub.w   d0,d1                   ; how often it is shown
        ble     .next
        move.w  d1,-(sp)
        move.w  d7,-(sp)
        lea     title_bits,a2
        move.l  a2,a1
        moveq   #0,d0
        moveq   #5*BIT_ROW/4-1,d1
.clear  move.l  d0,(a1)+
        dbra    d1,.clear
        move.l  a3,-(sp)
        TITLE   TP_PLACES,a3
.run    move.w  (a0)+,d1
        bmi.s   .filled
        move.w  (a0)+,d2
        move.w  (a0)+,d5                ; colour
        move.w  (a3,d1.w*2),d1
        bpl.s   .left
        moveq   #0,d1
.left   move.w  (a3,d2.w*2),d2
        cmp.w   #WIDTH,d2
        ble.s   .right
        move.w  #WIDTH,d2
.right  move.w  d2,d3
        sub.w   d1,d3
        ble.s   .run
.some   cmp.w   #16,d3                  ; not more at a time
        bls.s   .fill
        move.w  d1,d2
        add.w   #16,d2
.fill   BITS_TO
        or.l    d0,(a1)
        moveq   #4-1,d4
        move.w  d5,d6
.plane  lea     BIT_ROW(a1),a1
        lsr.w   #1,d6
        bcc.s   .not
        or.l    d0,(a1)
.not    dbra    d4,.plane
        sub.w   #16,d3
        ble.s   .run
        move.w  d2,d1
        add.w   d3,d2
        bra.s   .some
.filled move.l  (sp)+,a3
        move.w  name_high,d3            ; planes 4 and 5, 6 and 7
        lsr.w   #4,d3
        bsr     pairs_make
        move.l  a6,d2
        sub.l   #TP_NAME_LIST,d2
        sub.l   title_space,d2          ; where its runs begin
        moveq   #0,d5                   ; its groups as bits
        moveq   #0,d6                   ; there is a run open
        move.l  #1<<31,d4
        moveq   #0,d7                   ; column
.group  move.w  (a2)+,d3
        beq.s   .hole
        tst.w   d6
        bne.s   .open
        move.w  d7,(a6)+
        move.l  a6,a1
        clr.w   (a6)+
        moveq   #1,d6
.open   addq.w  #1,(a1)
        or.l    d4,d5
        move.w  d3,(a6)+
        move.w  BIT_ROW-2(a2),(a6)+
        move.w  2*BIT_ROW-2(a2),(a6)+
        move.w  3*BIT_ROW-2(a2),(a6)+
        move.w  4*BIT_ROW-2(a2),(a6)+
        move.w  d3,-(sp)
        swap    d3
        move.w  (sp)+,d3
        move.l  d3,-(sp)
        and.l   d0,d3
        move.l  d3,(a6)+
        move.l  (sp)+,d3
        and.l   d1,d3
        move.l  d3,(a6)+
        bra.s   .on
.hole   moveq   #0,d6
.on     lsr.l   #1,d4
        addq.w  #1,d7
        cmp.w   #WIDTH/16,d7
        blo.s   .group
        move.w  #-1,(a6)+
        move.w  (sp)+,d7
        move.w  (sp)+,d1
        subq.w  #1,d1
.shown  move.l  d5,(a5)+
        clr.l   (a5)+                   ; it covers nothing
        move.l  d2,(a5)+
        dbra    d1,.shown
.next   dbra    d7,.line
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; Target artefact: d3 = four bits of a colour: two longs of ones for the planes that it
; has, the first two in d0, the others in d1.
pairs_make:
        moveq   #0,d0
        moveq   #0,d1
        lsr.w   #1,d3
        bcc.s   .one
        or.l    #$ffff0000,d0
.one    lsr.w   #1,d3
        bcc.s   .two
        or.w    #$ffff,d0
.two    lsr.w   #1,d3
        bcc.s   .three
        or.l    #$ffff0000,d1
.three  lsr.w   #1,d3
        bcc.s   .four
        or.w    #$ffff,d1
.four   rts

; DOS: 0x67148; record: title.md#the-text
; The lines of the text at their places below the screen, and the actor that draws them.
; Returns 0 if something is missing.
text_open:
        movem.l d3/a3-a4,-(sp)
        clr.w   title_dim
        EXE     $ce3e4,a0               ; how far a line is from the horizon when its rows show
        lea     text_order,a1
        moveq   #TEXT_ROWS-1,d1
.order  LE      (a0)+,d0
        move.w  d0,(a1)+
        dbra    d1,.order
        move.l  #"TEXT",d0
        lea     title_name,a0
        bsr     find_resource
        move.l  a0,d0
        beq.s   .done
        addq.l  #4,a0
        lea     text_lines,a1
        move.w  #100+HEIGHT,d1
        moveq   #TEXT_LINES-1,d2
.line   move.w  d1,TL_Y(a1)
        add.w   #28,d1
        clr.w   TL_PART(a1)
        move.w  #1,TL_SPEED(a1)
        clr.w   TL_MORE(a1)
        move.w  #1,TL_THERE(a1)
        clr.w   TL_WRITTEN(a1)
        move.l  a0,TL_TEXT(a1)
.letter tst.b   (a0)+
        bne.s   .letter
        lea     TL_SIZE(a1),a1
        dbra    d2,.line
        move.l  #"FONT",d0
        lea     title_font_name,a0
        bsr     find_resource
        move.l  a0,title_font
        beq.s   .done
        bsr     actor_new
        move.w  #1,A_SHOWN(a0)
        move.l  #text_step,A_STEP(a0)
        bsr     actor_insert
        moveq   #1,d0
.done   movem.l (sp)+,d3/a3-a4
        rts

; DOS: 0x66EE0 (a step), 0x671FC (a line is written), 0x66FD4; record: title.md#the-text
; a3 = the text's actor.
text_step:
        movem.l d3-d7/a3-a6,-(sp)
        move.l  a3,a5
        bsr     layer_gone
        lea     text_lines,a4
        moveq   #TEXT_LINES-1,d3
.line   tst.w   TL_THERE(a4)
        beq.s   .next
        move.w  TL_PART(a4),d0
        add.w   TL_MORE(a4),d0
        cmp.w   #$1000,d0
        blo.s   .part
        sub.w   #$1000,d0
        subq.w  #1,TL_Y(a4)
.part   move.w  d0,TL_PART(a4)
        move.w  TL_SPEED(a4),d0
        sub.w   d0,TL_Y(a4)
        cmp.w   #HEIGHT,TL_Y(a4)
        bge.s   .next
        sub.w   #$10,TL_MORE(a4)        ; the nearer to the horizon the slower
        bpl.s   .next
        add.w   #$1000,TL_MORE(a4)
        subq.w  #1,TL_SPEED(a4)
        bpl.s   .next
        clr.w   TL_SPEED(a4)
        clr.w   TL_THERE(a4)
.next   lea     TL_SIZE(a4),a4
        dbra    d3,.line
        lea     text_lines,a4
        moveq   #0,d3
.write  tst.w   TL_WRITTEN(a4)
        bne.s   .written
        cmp.w   #HEIGHT,TL_Y(a4)
        bgt.s   .written
        bsr     text_write
.written
        lea     TL_SIZE(a4),a4
        addq.w  #1,d3
        cmp.w   #TEXT_LINES,d3
        blo.s   .write
        bsr     text_list
        movem.l (sp)+,d3-d7/a3-a6
        rts

; DOS: 0x671FC; record: title.md#the-text
; a4 = line, d3 = its number: its letters into its place on the page, a byte a pixel.
; The letters of this font are 24 bits wide.
text_write:
        movem.l d3-d7/a3-a5,-(sp)
        st      TL_WRITTEN(a4)
        divu.w  #TEXT_SLOTS,d3
        swap    d3
        mulu.w  #TEXT_ROWS*WIDTH,d3
        TITLE   TP_PAGE,a5
        add.l   d3,a5
        move.l  a5,a0
        move.w  #TEXT_ROWS*WIDTH/4-1,d0
.clear  clr.l   (a0)+
        dbra    d0,.clear
        move.l  title_font,a3
        LE      (a3),d5                 ; the first letter
        LE      2(a3),d6                ; how many
        moveq   #0,d4                   ; the text's width
        move.l  TL_TEXT(a4),a0
        bra.s   .count
.width  sub.w   d5,d0
        cmp.w   d6,d0
        bhs.s   .count
        moveq   #0,d1
        move.b  12(a3,d0.w),d1
        add.w   d1,d4
        tst.b   (a0)
        beq.s   .count
        addq.w  #FONT_SPACE,d4
.count  moveq   #0,d0
        move.b  (a0)+,d0
        bne.s   .width
        move.w  #WIDTH,d0
        sub.w   d4,d0
        lsr.w   #1,d0
        add.w   d0,a5                   ; in the middle
        LE      6(a3),d7                ; the letters' height
        moveq   #TEXT_ROWS,d0
        sub.w   d7,d0
        lsr.w   #1,d0
        mulu.w  #WIDTH,d0
        add.l   d0,a5
        move.l  TL_TEXT(a4),a0
        bra.s   .next
.letter sub.w   d5,d0
        cmp.w   d6,d0
        bhs.s   .next
        move.w  d0,d1
        mulu.w  d7,d1
        move.l  d1,d2
        add.l   d1,d1
        add.l   d2,d1                   ; three bytes a row
        lea     12(a3,d6.w),a1
        add.l   d1,a1
        move.l  a5,a2
        move.w  d7,d3
        bra.s   .rows
.row    move.l  (a1),d1
        clr.b   d1
        addq.l  #3,a1
        move.l  a2,a4
.pixel  add.l   d1,d1
        bcc.s   .none
        st      (a4)
.none   addq.l  #1,a4
        tst.l   d1
        bne.s   .pixel
        lea     WIDTH(a2),a2
.rows   dbra    d3,.row
        moveq   #0,d1
        move.b  12(a3,d0.w),d1
        lea     FONT_SPACE(a5,d1.w),a5
.next   moveq   #0,d0
        move.b  (a0)+,d0
        bne.s   .letter
        movem.l (sp)+,d3-d7/a3-a5
        rts

; sixteen pixels of a row of the text, thinned out: d5 gets them, from a0+d1
        macro   TEXT_PIXEL
        move.b  (a0,d1.l),d0
        add.b   d0,d0
        addx.w  d5,d5
        add.w   d3,d4
        addx.l  d2,d1
        endm

; DOS: 0x66FD4, 0x877E0; record: title.md#the-text
; a5 = the text's actor: the picture of all lines.
text_list:
        TITLE   TP_BITS,a0
        moveq   #0,d0
        move.w  #HEIGHT*BIT_ROW/16-1,d1
.clear  move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        dbra    d1,.clear
        move.l  a5,-(sp)
        lea     text_lines,a4
        moveq   #0,d7                   ; the line's number
.line   tst.w   TL_THERE(a4)
        beq     .next
        move.w  TL_Y(a4),d6
        cmp.w   #HEIGHT,d6
        bge     .next
        move.w  d6,d0
        sub.w   #HORIZON,d0
        add.w   d0,d0
        cmp.w   #$800,TL_PART(a4)
        blo.s   .far
        subq.w  #1,d0
.far    move.w  d0,a6                   ; how far it is
        move.w  d7,d0
        ext.l   d0
        divu.w  #TEXT_SLOTS,d0
        swap    d0
        mulu.w  #TEXT_ROWS*WIDTH,d0
        TITLE   TP_PAGE,a0
        add.l   d0,a0                   ; its first row on the page
        lea     text_order,a2
        moveq   #TEXT_ROWS-1,d0
        move.w  d0,-(sp)
.row    cmp.w   (a2)+,a6
        blt     .skip
        cmp.w   #HEIGHT,d6
        bge     .skip
        move.w  d6,d0
        sub.w   #HORIZON,d0
        add.w   d0,d0                   ; its width
        ble     .none
        ext.l   d0
        moveq   #0,d3
        move.w  #WIDTH,d3
        divu.w  d0,d3
        moveq   #0,d2
        move.w  d3,d2                   ; a pixel in so many is shown,
        clr.w   d3
        divu.l  d0,d3                   ; and so many 65536ths of one more go by
        move.w  d0,a3
        moveq   #0,d1
        move.w  d6,d1
        mulu.w  #BIT_ROW,d1
        TITLE   TP_BITS,a1
        add.l   d1,a1
        lsr.w   #1,d0
        move.w  #WIDTH/2,d1
        sub.w   d0,d1                   ; its first pixel on the screen
        moveq   #15,d0
        and.w   d1,d0
        neg.w   d0
        add.w   #16,d0
        move.w  d0,a5                   ; so many go into the first group
        lsr.w   #4,d1
        lea     (a1,d1.w*2),a1
        move.w  d2,d4
        subq.w  #1,d4
        moveq   #0,d1
.group  move.w  a3,d0
        cmp.w   a5,d0
        bls.s   .number
        move.w  a5,d0
.number moveq   #0,d5
        sub.w   d0,a3
        sub.w   d0,a5
        neg.w   d0
        add.w   #16,d0
        mulu.w  #12,d0                  ; the bytes of TEXT_PIXEL
        jmp     .pixels(pc,d0.w)
.pixels rept    16
        TEXT_PIXEL
        endr
        move.w  a5,d0
        lsl.w   d0,d5
        or.w    d5,(a1)+
        move.w  #16,a5
        move.w  a3,d0
        bgt     .group
.none   addq.w  #1,d6
.skip   lea     WIDTH(a0),a0
        subq.w  #1,(sp)
        bpl     .row
        addq.l  #2,sp
.next   lea     TL_SIZE(a4),a4
        addq.w  #1,d7
        cmp.w   #TEXT_LINES,d7
        blo     .line
        move.l  (sp)+,a5

; every row has one colour: the bits as groups
        TITLE   TP_TEXT_LIST,a1
        move.l  a1,A_LIST(a5)
        clr.w   (a1)+
        move.w  #HORIZON+1,(a1)+
        move.w  #WIDTH-1,(a1)+
        move.w  #HEIGHT-1,(a1)+
        move.w  #HEIGHT-HORIZON-1,(a1)+
        clr.w   (a1)+                   ; L_KIND, L_SHEET
        clr.l   (a1)+
        lea     (HEIGHT-HORIZON-1)*ROW_SIZE(a1),a6
        TITLE   TP_BITS+(HORIZON+1)*BIT_ROW,a0
        moveq   #HORIZON+1,d7
.colour move.w  d7,-(sp)
        move.w  d7,d4
        sub.w   #HORIZON,d4
        lsr.w   #1,d4
        add.w   #$60,d4
        sub.w   title_dim,d4
        cmp.w   #$60,d4
        bge.s   .bright
        moveq   #$60,d4
.bright move.w  d4,d3
        lsr.w   #4,d3
        bsr     pairs_make
        move.l  d0,-(sp)
        move.l  d1,-(sp)
        move.w  d4,d3
        bsr     pairs_make
        move.l  (sp)+,d3                ; planes 0 and 1, 2 and 3, 4 and 5, 6 and 7
        move.l  (sp)+,d2
        move.l  a6,d4
        sub.l   A_LIST(a5),d4
        move.l  d4,ROW_RUNS(a1)
        clr.l   ROW_FULL(a1)
        sub.l   a3,a3                   ; the row's groups as bits
        sub.l   a4,a4                   ; the run that is open
        move.l  #1<<31,d6
        moveq   #0,d7                   ; column
.bits   move.w  (a0)+,d4
        beq.s   .hole
        move.l  a4,d5
        bne.s   .open
        move.w  d7,(a6)+
        move.l  a6,a4
        clr.w   (a6)+
.open   addq.w  #1,(a4)
        add.l   d6,a3
        move.w  d4,(a6)+
        move.w  d4,d5
        swap    d4
        move.w  d5,d4
        move.l  d4,d5
        and.l   d0,d5
        move.l  d5,(a6)+
        move.l  d4,d5
        and.l   d1,d5
        move.l  d5,(a6)+
        move.l  d4,d5
        and.l   d2,d5
        move.l  d5,(a6)+
        and.l   d3,d4
        move.l  d4,(a6)+
        bra.s   .on
.hole   sub.l   a4,a4
.on     lsr.l   #1,d6
        addq.w  #1,d7
        cmp.w   #WIDTH/16,d7
        blo.s   .bits
        move.w  #-1,(a6)+
        addq.l  #BIT_ROW-2*WIDTH/16,a0
        move.l  a3,(a1)
        lea     ROW_SIZE(a1),a1
        move.w  (sp)+,d7
        addq.w  #1,d7
        cmp.w   #HEIGHT,d7
        blo     .colour
        rts
