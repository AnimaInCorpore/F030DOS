; The flight's view in the translated game: the DSP and src/target/falcon/film/flight.s draw it, in place of
; the original's 0x56B3D to 0x57114.
; Target: Falcon030, MC68030 and DSP56001.  Record: analysis/translation.md#view, analysis/dsp-3d.md
;
; The original paints the view straight into the VGA's memory, wherever the cockpit does not cover it, and the
; rest of the cockpit, the sight and texts afterwards.  Here the view goes to pages in the Falcon's planes, and
; each one is shown when it is ready.  While `view_on` is set the program's own page has the colour
; NOTHING, which the program itself never uses, wherever the view is; what it paints is found by `marks`, a byte
; for 16 pixels, and put onto the pages: what belongs to the cockpit onto all three, what is in front of the view
; only onto the last one, for the next view is drawn without it.
;
; It is there twice, for 320 x 200 and for 640 x 480: page.s.
;
; Without a DSP, and for the few views that flight.s does not have (hyperspace, for one), the translation of the
; original's own functions draws into the program's page and vga.s brings it to the screen.

NOTHING equ     $f0
TILES   equ     PAGE_SIZE/16            ; of the page; 16 pixels are one
ROW     equ     WIDTH/16                ; of a line
SLICE   equ     4                       ; so many lines are compared in each picture whether they are marked or not

; DOS: 0x55A60: a flight, from its begin to its end
F_55a60:
        sf      view_open
        bsr     snd_flight
        bsr     T_55a60
        bsr     snd_rooms
        bra     view_leave
; DOS: 0x8BDC4 and 0x8C044: memory for a resource, and back: where a mesh was there may be another one now
F_8bdc4:
        st      view_moved
        bra     T_8bdc4
F_8c044:
        st      view_moved
        bra     T_8c044
; DOS: 0x2F1BC: the way from one window to another, with 0x2E89C, which paints the new window, 0x2E978, which paints
; what is different in it, and the stars in between
F_2f1bc:
        bsr     view_leave
        bsr     T_2f1bc
        bra     vga_all
F_2e89c:
        bsr     T_2e89c
        bra     vga_all
F_2e978:
        bsr     T_2e978
        bra     vga_all
; DOS: 0x2E870: a new window begins with an empty buffer for turned pictures; flight.s has its own
F_2e870:
        bsr     T_2e870
        movem.l d0-d1/a0,-(a7)
        lea     fl_back,a0
        moveq   #-1,d0
        move.w  #PAGE_SIZE/16-1,d1
.empty  move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        move.l  d0,(a0)+
        dbra    d1,.empty
        movem.l (a7)+,d0-d1/a0
        rts
; DOS: 0x4D9F8: the stars; outside of the view it begins with those of the last one
F_4d9f8:
        tst.b   view_here
        bne     T_4d9f8
        bsr     view_leave
        bsr     T_4d9f8
        bra     vga_drawn
; DOS: 0x626C0: what is drawn goes to the page; for the cockpit's own display that is a part of it
F_626c0:
        tst.b   view_on
        beq     T_626c0
        bsr     T_626c0
        movem.l d0-d3,-(a7)
        moveq   #0,d2
        moveq   #0,d3
        move.l  PC-3-$d4c04,d0
        move.l  PC-3-$d4c00,d1
        move.w  PC-1-$d4c1e,d2
        move.w  PC-1-$d4c20,d3
        bsr     mark_rect
        movem.l (a7)+,d0-d3
        rts
; DOS: 0x56574: a picture of the flight.  The camera is the original's; its next call is 0x6258C.
F_56574:
        movem.l d0-d6/a6,view_regs
        move.l  a7,view_stack
        st      view_here
        bsr     T_56574
; One without instruments (0x3FB04) behind it is ready now: the map, the recorder's desk.  Changes d7
view_ready:
        sf      view_here
        tst.w   PC-1-$eb6c4
        beq     .rts
        tst.b   view_on
        beq     .page
        bsr     view_slice
        bsr     view_flush
        ifd     CHECK
        bsr     test_marks
        endc
        bra     .shown
.page   bsr     vga_all
.shown
        ifd     TEST
        addq.l  #1,test_views
        bra     test_shown
        endc
.rts    rts
F_6258c:
        tst.b   view_here
        beq     T_6258c
        movem.l d0-d6,-(a7)
        bsr     view_can
        beq     .translated
        bsr     view_draw
        tst.w   d0
        bne     .refused
        bsr     F_8d46c                 ; as at 0x570B8 and 0x570D5
        add.w   d0,PC-1-$eb71c
        ifd     TEST
        addq.l  #1,test_native
        endc
        move.l  view_stack,a7
        movem.l view_regs,d0-d6/a6
        bra     view_ready
.refused
        move.w  #32,view_skip           ; and the next ones will be like it
        ifd     TEST
        move.w  d0,test_refused+2
        endc
.translated
        bsr     view_leave
        ifd     TEST
        addq.l  #1,test_other
        endc
        movem.l (a7)+,d0-d6
        bra     T_6258c

; Not equal: flight.s can draw this view.  Changes d0-d1/a0-a1.
view_can:
        tst.b   PC-$eb75d
        bne     .no
        tst.b   PC-$eb29c
        bne     .no
        cmp.l   #$a0000,PC-3-$c7a04
        bne     .no
        move.l  PC-3-$d4c04,d0          ; the window's place: its groups are the page's
        move.w  d0,d1
        and.w   #15,d1
        bne     .no
        moveq   #0,d1
        move.w  PC-1-$d4c1e,d1
        add.l   d0,d1
        cmp.l   #WIDTH,d1
        bhi     .no
        moveq   #0,d1
        move.w  PC-1-$d4c20,d1
        add.l   PC-3-$d4c00,d1
        cmp.l   #HEIGHT,d1
        bhi     .no
        tst.w   view_skip
        beq     .open
        subq.w  #1,view_skip
        bra     .no
.open   tst.b   view_open
        bne     .opened
        st      view_open
        sf      view_moved
        bsr     flight_open
        bsr     fl_settle
        bsr     snd_unfold
.opened tst.b   dsp_on
        rts
.no     moveq   #0,d0
        rts

; A picture onto the page that is not shown: d0.w = 0, or what flight.s has not got.
view_draw:
        movem.l d1-d7/a2-a6,-(a7)
        tst.b   view_on
        beq     .look
        bsr     view_flush              ; what has been painted since the last picture belonged to that one
.look   tst.b   view_moved
        beq     .same
        sf      view_moved
        lea     flight_space,a6
        bsr     fl_forget
.same   move.l  PC-3-$d4c00,d0
        mulu.w  #WIDTH,d0
        add.l   PC-3-$d4c04,d0
        cmp.l   view_at,d0
        beq     .there
        bsr     view_leave
        move.l  d0,view_at
.there  bsr     snd_list_start          ; the DSP goes on with the music for a while
        bsr     flight_look_at          ; it calls `view_leave` if the cockpit is another one
        tst.b   view_on
        bne     .is_on
        tst.l   snd_list_at
        bne     .enter
        bsr     fl_settle               ; music again meanwhile: this takes up to a second
        bsr     snd_unfold
.enter  bsr     view_enter
        tst.l   snd_list_at
        bne     .is_on
        bsr     snd_list_start
.is_on  bsr     view_back
        lea     page_drawn,a1
        move.w  d0,d1
        mulu.w  #LINE_SIZE*HEIGHT,d1
        add.l   d1,a1
        move.l  (a0),a0
        add.l   view_at,a0
        lea     page_new,a2             ; a page for the first time: all of it is empty before the DSP is needed
        tst.b   (a2,d0.w)
        beq     .used
        sf      (a2,d0.w)
        movem.l a0-a1,-(a7)
        lea     flight_space,a6
        bsr     fl_clear_page
        movem.l (a7)+,a0-a1
.used   move.l  snd_played,snd_began    ; that, and `view_enter`, is not what every picture takes
        bsr     flight_scene
        bsr     fl_settle
        bsr     snd_unfold
        tst.l   view_at
        beq     .first
        clr.w   flight_space+FL_STUCK   ; that is the display's first pixel only
.first
        tst.b   dsp_on
        bne     .alive
        moveq   #-1,d0
.alive  tst.w   d0
        bne     .out
        st      view_new
        ifd     CHECK
        bsr     test_drawn
        endc
.out    movem.l (a7)+,d1-d7/a2-a6
        rts

; The page behind the one that was shown last: d0.w = its number, a0 = where its address is.
view_back:
        move.w  view_front,d0
        addq.w  #1,d0
        cmp.w   #3,d0
        blo     .there
        moveq   #0,d0
.there  lea     page_at,a0
        lea     (a0,d0.w*4),a0
        rts

; \1 = 32 at most: of so many groups at (a0)+ those that the view has something of, for all three pages, at (a1)+.
; Changes d0, d1.
        macro   OPEN_IN
        moveq   #0,d0
        moveq   #\1-1,d1
.group\@ add.l   d0,d0
        tst.w   (a0)+
        beq     .covered\@
        addq.l  #1,d0
.covered\@
        dbra    d1,.group\@
        ifne    32-\1
        moveq   #32-\1,d1
        lsl.l   d1,d0                   ; the first group is bit 31
        endc
        move.l  d0,(a1)+
        move.l  d0,HEIGHT*LINE_SIZE-4(a1)
        move.l  d0,2*HEIGHT*LINE_SIZE-4(a1)
        endm

; From now on the view is drawn here: all three pages get the cockpit, and the program's page is empty
; where the view is.  Changes d0-d7/a0-a3.
view_enter:
        bsr     vga_all
.shown  tst.b   base_new
        bne     .shown
        move.l  screen,a0               ; the page that is shown onto the others
        lea     page_at,a3
        moveq   #3-1,d2
.page   move.l  (a3)+,a1
        cmp.l   a0,a1
        beq     .this
        move.l  a0,a2
        move.w  #PAGE_SIZE/16-1,d1
.copy   move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)+
        move.l  (a2)+,(a1)+
        dbra    d1,.copy
.this   dbra    d2,.page
        lea     fl_open,a0              ; there may be anything in the window
        lea     page_drawn,a1
        move.w  #HEIGHT-1,d3
.line
        ifeq    LINE_LONGS-2
        OPEN_IN 32
        OPEN_IN 8
        else
        OPEN_IN 20
        endc
        dbra    d3,.line
        lea     page_new,a0
        st      (a0)+
        st      (a0)+
        st      (a0)
        bsr     view_map
        moveq   #0,d0                   ; is the first pixel a star's?
        tst.w   page_open
        bpl     .no_star
        move.b  PAGE-1,d0
        sub.w   #$fb,d0
        bpl     .no_star
        moveq   #0,d0
.no_star
        move.w  d0,flight_space+FL_STUCK
        lea     page_open,a0
        move.l  #PAGE,a1
        lea     shown+PAGE_SIZE,a2
        move.l  #NOTHING<<24|NOTHING<<16|NOTHING<<8|NOTHING,d2
        move.w  #PAGE_SIZE/16-1,d3
.tile   lea     -16(a1),a1
        lea     -16(a2),a2
        move.w  (a0)+,d0
        beq     .next
        cmp.w   #-1,d0
        beq     .open
        moveq   #15,d1                  ; a pixel's bit has its byte's number: both are the wrong way round
.pixel  btst    d1,d0
        beq     .cockpit
        move.b  d2,(a1,d1.w)
        move.b  d2,(a2,d1.w)
.cockpit
        dbra    d1,.pixel
        bra     .next
.open   move.l  d2,(a1)+
        move.l  d2,(a1)+
        move.l  d2,(a1)+
        move.l  d2,(a1)
        move.l  d2,(a2)+
        move.l  d2,(a2)+
        move.l  d2,(a2)+
        move.l  d2,(a2)
        lea     -12(a1),a1
        lea     -12(a2),a2
.next   dbra    d3,.tile
        lea     marks,a0
        move.w  #TILES/4-1,d0
.none   clr.l   (a0)+
        dbra    d0,.none
        st      view_on
        rts

; `page_open`: `fl_open` for the page instead of the window.  Changes d0-d3/a0-a2.
view_map:
        lea     page_open,a1
        move.w  #TILES/2-1,d0
.shut   clr.l   (a1)+
        dbra    d0,.shut
        lea     fl_open,a0
        lea     page_open,a1
        move.l  view_at,d0              ; a word for 16 pixels
        lsr.l   #3,d0
        add.l   d0,a1
        move.w  flight_space+FL_WIDTH,d1
        add.w   #15,d1
        lsr.w   #4,d1
        subq.w  #1,d1
        move.w  flight_space+FL_HEIGHT,d2
        subq.w  #1,d2
.line   move.w  d1,d0
        moveq   #0,d3
.group  move.w  (a0,d3.l),(a1,d3.l)
        addq.l  #2,d3
        dbra    d0,.group
        lea     LINE_MASK(a0),a0
        lea     LINE_MASK(a1),a1
        dbra    d2,.line
        rts

; The program's own page has everything again, and is what is shown.  Keeps all registers.
view_leave:
        tst.b   view_on
        bne     .leave
        rts
.leave  movem.l d0-d7/a0-a6,-(a7)
        bsr     view_flush
.shown  tst.b   base_new
        bne     .shown
        sf      view_on
        lea     page_open,a0
        move.l  #PAGE,a1
        lea     shown+PAGE_SIZE,a2
        move.l  screen,a3
        move.l  #$0f0f0f0f,d5
        move.l  #$55555555,d6
        move.w  #PAGE_SIZE/16-1,d7
.tile   lea     -16(a1),a1
        lea     -16(a2),a2
        lea     16(a3),a3
        tst.w   (a0)+
        beq     .next
        lea     -16(a3),a3
        move.l  (a3)+,d2                ; `vga_rect` backwards
        move.l  (a3)+,d0
        move.l  (a3)+,d3
        move.l  (a3)+,d1
        EXCHANGE 2,#$33333333,d1,d3
        EXCHANGE 2,#$33333333,d0,d2
        HALVES  d3,d1
        HALVES  d2,d0
        EXCHANGE 1,d6,d1,d3
        EXCHANGE 1,d6,d0,d2
        EXCHANGE 8,#$00ff00ff,d3,d1
        EXCHANGE 8,#$00ff00ff,d2,d0
        EXCHANGE 4,d5,d3,d2
        EXCHANGE 4,d5,d1,d0
        cmp.w   #-1,-2(a0)
        beq     .open
        movem.l d0-d3,view_tile
        lea     view_tile,a4
        move.w  -2(a0),d0
        moveq   #15,d1
.pixel  btst    d1,d0
        beq     .cockpit
        move.b  (a4,d1.w),d2
        move.b  d2,(a1,d1.w)
        move.b  d2,(a2,d1.w)
.cockpit
        dbra    d1,.pixel
        bra     .next
.open   movem.l d0-d3,(a1)
        movem.l d0-d3,(a2)
.next   dbra    d7,.tile
        move.l  PC-3-$c7a08,d0          ; 0x4D9F8's table of the stars that it has to put out
        move.l  a5,d1
        move.l  #TOP,a1
        sub.l   d0,a1
        lea     fl_stars,a0
        move.l  flight_space+FL_STARS_AT,a2
        bra     .more
.star   move.l  (a0)+,d1
        move.w  d1,d0
        and.l   #STAR_X,d0
        swap    d1
        and.w   #STAR_X>>1,d1
        mulu.w  #WIDTH,d1
        add.l   d1,d0
        add.l   view_at,d0
        beq     .more                   ; one that it lets stand
        move.l  d0,-(a1)
.more   cmp.l   a2,a0
        blo     .star
        moveq   #-1,d0
        move.l  d0,-(a1)
        movem.l (a7)+,d0-d7/a0-a6
        rts

; ---- what the program paints meanwhile --------------------------------------------------------------------
; A rectangle has changed: d0 = x, d1 = y, d2 = width, d3 = height, longs.  Changes d0-d3/a0-a1.
mark_rect:
        add.l   d0,d2
        cmp.l   #WIDTH,d2
        ble     .wide
        move.l  #WIDTH,d2
.wide   add.l   d1,d3
        cmp.l   #HEIGHT,d3
        ble     .high
        move.l  #HEIGHT,d3
.high   sub.l   d1,d3
        ble     .none
        add.w   #15,d2
        lsr.w   #4,d0
        lsr.w   #4,d2
        sub.w   d0,d2                   ; tiles in a line
        ble     .none
        mulu.w  #ROW,d1
        add.w   d0,d1
        lea     marks+TILES,a0
        sub.l   d1,a0
        subq.w  #1,d2
        subq.w  #1,d3
.line   move.l  a0,a1
        move.w  d2,d0
.tile   st      -(a1)
        dbra    d0,.tile
        lea     -ROW(a0),a0
        dbra    d3,.line
.none   rts

; A few lines in turn, for something that is not marked.  Changes d7/a0.
view_slice:
        movem.l d0-d1,-(a7)
        moveq   #0,d0
        move.w  view_line,d0
        lea     marks,a0
        add.l   d0,a0
        add.w   #SLICE*ROW,d0
        cmp.w   #TILES,d0
        blo     .next
        moveq   #0,d0
.next   move.w  d0,view_line
        moveq   #-1,d0
        moveq   #SLICE*ROW/4-1,d1
.four   move.l  d0,(a0)+
        dbra    d1,.four
        movem.l (a7)+,d0-d1
        rts

; What is marked and has changed goes to the pages; a view that is not shown yet is shown.  Keeps
; all registers but d7.
view_flush:
        movem.l d0-d6/a0-a4,-(a7)
        bsr     view_back               ; in front of the last view: the page of that
        tst.b   view_new
        bne     .to
        lea     page_at,a0
        move.w  view_front,d0
        lea     (a0,d0.w*4),a0
.to     move.w  d0,view_to
        move.l  #$0f0f0f0f,d5
        move.l  #$55555555,d6
        lea     marks,a3
        move.w  #TILES/16-1,view_count
.sixteen
        move.l  (a3)+,d0
        or.l    (a3)+,d0
        or.l    (a3)+,d0
        or.l    (a3)+,d0
        bne     .some
.next16 subq.w  #1,view_count
        bpl     .sixteen
        tst.b   view_new
        beq     .no_view
        sf      view_new
.wait   tst.b   base_new                ; two are ready already
        bne     .wait
        bsr     view_back
        move.w  d0,view_front
        move.l  (a0),d0
        move.l  d0,screen
        move.l  d0,base
        st      base_new
.no_view
        movem.l (a7)+,d0-d6/a0-a4
        rts
.some   lea     -16(a3),a3
        moveq   #16-1,d7
.mark   tst.b   (a3)+
        bne     .tile
.next   dbra    d7,.mark
        clr.l   -16(a3)
        clr.l   -12(a3)
        clr.l   -8(a3)
        clr.l   -4(a3)
        bra     .next16
.tile   move.l  a3,d0
        sub.l   #marks+1,d0             ; the last tile of the page is 0
        move.l  #page_open+2*(TILES-1),a4
        sub.l   d0,a4
        sub.l   d0,a4
        lsl.l   #4,d0
        move.l  #PAGE-PAGE_SIZE,a0
        add.l   d0,a0
        lea     shown,a1
        add.l   d0,a1
        move.l  pages,a2
        add.l   #PAGE_SIZE-16,a2
        sub.l   d0,a2
        movem.l (a0),d0-d3
        cmp.l   (a1),d0
        bne     .new
        cmp.l   4(a1),d1
        bne     .new
        cmp.l   8(a1),d2
        bne     .new
        cmp.l   12(a1),d3
        beq     .next
.new    tst.w   (a4)
        bne     .window
        movem.l d0-d3,(a1)
        bsr     .planes
        rept    2
        move.l  d2,(a2)+
        move.l  d0,(a2)+
        move.l  d3,(a2)+
        move.l  d1,(a2)+
        add.l   #PAGE_SIZE-16,a2
        endr
        move.l  d2,(a2)+
        move.l  d0,(a2)+
        move.l  d3,(a2)+
        move.l  d1,(a2)
        bra     .next
.planes EXCHANGE 4,d5,d1,d0
        EXCHANGE 4,d5,d3,d2
        EXCHANGE 8,#$00ff00ff,d2,d0
        EXCHANGE 8,#$00ff00ff,d3,d1
        EXCHANGE 1,d6,d0,d2
        EXCHANGE 1,d6,d1,d3
        HALVES  d2,d0
        HALVES  d3,d1
        EXCHANGE 2,#$33333333,d0,d2
        EXCHANGE 2,#$33333333,d1,d3
        rts
; the view is in this one: only what the program has painted there
.window movem.l d5-d7/a3,-(a7)
        bsr     .planes
        move.w  (a4),d7                 ; the view's pixels
        moveq   #0,d5
        moveq   #16-1,d6
        lea     16(a0),a3
.pixel  add.w   d5,d5
        cmp.b   #NOTHING,-(a3)
        beq     .free
        addq.w  #1,d5
.free   dbra    d6,.pixel
        move.w  d5,d6                   ; painted, and the cockpit's; painted before the view
        not.w   d7
        and.w   d7,d5
        not.w   d7
        and.w   d7,d6
        moveq   #0,d7
.page   move.w  d5,d4
        cmp.w   view_to,d7
        bne     .others
        or.w    d6,d4
.others tst.w   d4
        beq     .not_there
        movem.l d5-d6,-(a7)
        move.w  d4,d5
        swap    d5
        move.w  d4,d5
        not.l   d5
        move.l  (a2),d4
        eor.l   d2,d4
        and.l   d5,d4
        eor.l   d2,d4
        move.l  d4,(a2)
        move.l  4(a2),d4
        eor.l   d0,d4
        and.l   d5,d4
        eor.l   d0,d4
        move.l  d4,4(a2)
        move.l  8(a2),d4
        eor.l   d3,d4
        and.l   d5,d4
        eor.l   d3,d4
        move.l  d4,8(a2)
        move.l  12(a2),d4
        eor.l   d1,d4
        and.l   d5,d4
        eor.l   d1,d4
        move.l  d4,12(a2)
        movem.l (a7)+,d5-d6
.not_there
        add.l   #PAGE_SIZE,a2
        addq.w  #1,d7
        cmp.w   #3,d7
        bne     .page
        tst.w   d6
        beq     .kept
        moveq   #15,d0                  ; it is the view's again
.erase  btst    d0,d6
        beq     .leave
        move.b  #NOTHING,(a0,d0.w)
.leave  dbra    d0,.erase
        move.l  a4,d0                   ; the page has something in this group
        sub.l   #page_open,d0
        lsr.w   #1,d0
        move.l  view_at,d1              ; of the window
        lsr.l   #4,d1
        sub.w   d1,d0
        divu.w  #ROW,d0
        moveq   #0,d1
        move.w  d0,d1
        move.w  view_to,d2
        mulu.w  #HEIGHT,d2
        add.l   d2,d1
        swap    d0
        ext.l   d0                      ; a bit field's offset has 32 bits
        lea     page_drawn,a3
        lsl.l   #LINE_SHIFT,d1
        add.l   d1,a3
        bfset   (a3){d0:1}
.kept   move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        movem.l (a7)+,d5-d7/a3
        bra     .next

        cnop    0,4
page_at: ds.l   3
view_at: ds.l   1                       ; the window's first pixel on the page
view_regs: ds.l 8
view_stack: ds.l 1
view_tile: ds.l 4
view_front: ds.w 1                      ; the page that was shown last
view_to: ds.w   1
view_count: ds.w 1
view_line: ds.w 1
view_skip: ds.w 1                       ; pictures that the translation draws
view_open: ds.b 1                       ; the DSP has its program, if there is one
view_moved: ds.b 1
        cnop    0,4

        bss                             ; with the view's memory, below the PC's
        cnop    0,4
page_drawn: ds.b 3*HEIGHT*LINE_SIZE     ; flight.s: which groups of a line are not empty
page_new: ds.b  3                       ; the page has not been drawn on since `view_enter`
        even
page_open: ds.w TILES                   ; the view's pixels, a bit for each
        ds.b    $60                     ; in 320 x 200 the painters reach from here
marks:  ds.b    TILES                   ; from the end of the page to its begin, as it lies in memory
        ifeq    WIDTH-640
        ds.b    $8000-TILES             ; in 640 x 480 up to here
        endc
