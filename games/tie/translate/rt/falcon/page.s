; The program's page and the Falcon's screen, in 320 x 200 and in 640 x 480: translate/falcon.py puts this
; file, view.s and the flight's view into the program once for each, with their own names, and an entry for
; each F_xxxxx that asks `big`.  Its equates here: WIDTH, HEIGHT.
; Target: Falcon030, MC68030.  No DOS counterpart, but for the routines that name one.

PAGE_SIZE equ   WIDTH*HEIGHT

; This size from now on: the three pages, and nothing on them and in the program's.  Changes d0-d1/a0-a1.
page_mode:
        move.l  pages,d0
        lea     page_at,a0
        moveq   #3-1,d1
.page   move.l  d0,(a0)+
        add.l   #PAGE_SIZE,d0
        dbra    d1,.page
        clr.w   view_front
        clr.w   view_skip
        sf      view_open               ; the view begins again, with the DSP's program for this size
        move.l  pages,screen
        move.l  #PAGE-PAGE_SIZE,a0
        bsr     .clear
        lea     shown,a0
        bsr     .clear
        move.l  pages,a0
        bsr     .clear
        bsr     .clear
.clear  moveq   #0,d0
        move.w  #PAGE_SIZE/64-1,d1
.line   rept    16
        move.l  d0,(a0)+
        endr
        dbra    d1,.line
        rts

; ---- from the page to the screen ------------------------------------------------------------------
; What the program draws by itself: the whole page, but not more often than every 1/8 s.  In the films and the rooms
; there is nothing then, for they draw into a canvas of their own and bring it here with 0xB2928, 0xB2982 and 0xB29C8
; below (all their states with the original on the PC, translate/seam.py's log): a few lines of the page are enough.
vga_idle:
        tst.b   view_new
        bne     view_flush
        move.l  ticks,d7
        sub.l   vga_when,d7
        cmp.l   #32,d7
        blo     .rts
        bsr     in_film
        bne     vga_all
        movem.l d0-d3,-(a7)
        moveq   #0,d0
        moveq   #0,d1
        move.w  strip,d1
        move.l  #WIDTH,d2
        moveq   #(HEIGHT+24)/25,d3
        bsr     vga_rect
        add.w   d3,d1
        cmp.w   #HEIGHT,d1
        blo     .next
        moveq   #0,d1
.next   move.w  d1,strip
        move.l  ticks,vga_when
        movem.l (a7)+,d0-d3
.rts    rts
; before the colours change: what was drawn with them in mind
vga_before:
        bsr     in_film
        bne     vga_all
        rts
; equal: in the last second a picture came from a film or a room, and nothing was drawn past it.  Changes d7
in_film:
        tst.b   view_on
        bne     .rts
        tst.b   past_film
        bne     .rts
        move.l  ticks,d7
        sub.l   film_when,d7
        cmp.l   #255,d7
        bhi     .rts
        cmp.l   d7,d7
.rts    rts
; what the engine has drawn: into the page, or into the canvas of a film.  Changes d7
vga_drawn:
        cmp.l   #$a0000,PC-3-$c7a04
        beq     vga_all
        rts
; all that is new in the page.  Changes d7
vga_all:
        tst.b   view_on
        beq     .whole
        move.l  ticks,vga_when
        bra     view_flush
.whole  movem.l d0-d3,-(a7)
        moveq   #0,d0
        moveq   #0,d1
        move.l  #WIDTH,d2
        move.l  #HEIGHT,d3
        bsr     vga_rect
        move.l  ticks,vga_when
        sf      past_film
        movem.l (a7)+,d0-d3
        rts
; what is new in a rectangle: d0 = x, d1 = y, d2 = width, d3 = height, longs.  Changes d7
vga_rect:
        tst.b   view_on
        beq     .whole
        movem.l d0-d3/a0-a1,-(a7)
        bsr     mark_rect
        movem.l (a7)+,d0-d3/a0-a1
        bra     view_flush
.whole  movem.l d0-d6/a0-a4,-(a7)
        add.l   d0,d2                   ; the right edge
        cmp.l   #WIDTH,d2
        ble     .wide
        move.l  #WIDTH,d2
.wide   add.l   d1,d3
        cmp.l   #HEIGHT,d3
        ble     .high
        move.l  #HEIGHT,d3
.high   sub.l   d1,d3
        ble     .out
        add.w   #15,d2
        and.w   #$fff0,d0
        and.w   #$fff0,d2
        sub.w   d2,d0
        neg.w   d0                      ; pixels in a line
        ble     .out
        mulu.w  #WIDTH,d1
        and.l   #$ffff,d2
        add.l   d2,d1                   ; the end of the first line
        move.l  #PAGE,a0
        sub.l   d1,a0
        move.l  #shown+PAGE_SIZE,a1
        sub.l   d1,a1
        move.l  screen,a2
        add.l   d1,a2
        move.w  #WIDTH,a3                 ; from a line's end, to the left, to the next one's
        add.w   d0,a3
        lsr.w   #4,d0
        subq.w  #1,d0
        subq.w  #1,d3
        move.w  d0,a4
        move.l  #$0f0f0f0f,d5
        move.l  #$55555555,d6
        move.w  d3,-(a7)
.line   move.w  a4,d7
.group  cmpm.l  (a0)+,(a1)+
        bne     .new1
        cmpm.l  (a0)+,(a1)+
        bne     .new2
        cmpm.l  (a0)+,(a1)+
        bne     .new3
        cmpm.l  (a0)+,(a1)+
        bne     .new4
        lea     -16(a2),a2
        dbra    d7,.group
.next   sub.l   a3,a0
        sub.l   a3,a1
        add.l   a3,a2
        subq.w  #1,(a7)
        bpl     .line
        addq.l  #2,a7
.out    movem.l (a7)+,d0-d6/a0-a4
        rts
.new4   subq.l  #4,a0
        subq.l  #4,a1
.new3   subq.l  #4,a0
        subq.l  #4,a1
.new2   subq.l  #4,a0
        subq.l  #4,a1
.new1   subq.l  #4,a0
        subq.l  #4,a1
        movem.l (a0)+,d0-d3             ; the last pixel first
        move.l  d0,(a1)+
        move.l  d1,(a1)+
        move.l  d2,(a1)+
        move.l  d3,(a1)+
        EXCHANGE 4,d5,d1,d0
        EXCHANGE 4,d5,d3,d2
        EXCHANGE 8,#$00ff00ff,d2,d0
        EXCHANGE 8,#$00ff00ff,d3,d1
        EXCHANGE 1,d6,d0,d2
        EXCHANGE 1,d6,d1,d3
        HALVES  d2,d0
        HALVES  d3,d1
        EXCHANGE 2,#$33333333,d0,d2
        EXCHANGE 2,#$33333333,d1,d3
        move.l  d1,-(a2)
        move.l  d3,-(a2)
        move.l  d0,-(a2)
        move.l  d2,-(a2)
        dbra    d7,.group
        bra     .next

; ---- what the program copies to the screen -----------------------------------------------------------
; DOS: 0xB2928 and 0xB2982(edi = to, esi = from, eax and ebx = their lines, ecx = width, edx = height), all
; bytes or those that are not 0.  The films from the CD's streams bring their whole picture here with the first one: into
; the page it goes to the screen in the same turn, if it consists of whole 16s there and the last one is not long ago.
; Where the two places touch each other and for what else is rare it is the translation.  Changes d1, as there
; record: analysis/translation.md#by-hand
F_b2928:
        movem.l d0-d6/a4,-(a7)
        move.l  d0,d6                   ; the longer line
        cmp.l   d1,d6
        bhs.s   .longer
        move.l  d1,d6
.longer cmp.l   #$10000,d6
        bhs     .slow
        cmp.l   #16,d2
        blo     .slow
        cmp.l   d2,d0
        blo     .slow
        cmp.l   d2,d1
        blo     .slow
        move.l  d3,d7
        subq.l  #1,d7
        cmp.l   #$7fff,d7
        bhs     .slow
        mulu.l  d3,d6                   ; neither of the two is longer
        move.l  d5,d7
        sub.l   d4,d7
        bpl.s   .apart
        neg.l   d7
.apart  cmp.l   d6,d7
        blo     .slow
        move.l  d5,d7
        sub.l   #$a0000,d7
        cmp.l   #PAGE_SIZE,d7
        bhs     .copy
        move.l  d7,d6
        bsr     in_film                 ; else the page may have something that the screen has not, even this picture
        bne     .slow
        move.l  d6,d7
        cmp.l   #WIDTH,d0
        bne     .slow
        move.w  d7,d6
        or.w    d2,d6
        and.w   #15,d6
        bne     .slow
        move.l  d3,d6
        subq.l  #1,d6
        cmp.l   #HEIGHT,d6
        bhs     .slow
        mulu.w  #WIDTH,d6
        add.l   d7,d6
        add.l   d2,d6                   ; behind the last pixel
        cmp.l   #PAGE_SIZE,d6
        bhi     .slow
        bsr     .values
        move.l  ticks,film_when
; a line goes from right to left, upwards in this memory
        move.l  a5,a0
        sub.l   d4,a0
        sub.l   d2,a0                   ; the new pixels,
        add.l   d2,d7                   ; the first line's end in the page
        move.l  #PAGE,a4
        sub.l   d7,a4                   ; the page,
        move.l  #shown+PAGE_SIZE,a1
        sub.l   d7,a1                   ; what is shown,
        move.l  screen,a2
        add.l   d7,a2                   ; and the screen
        move.w  d3,-(a7)                ; 8(a7) = lines
        add.l   d2,d1
        move.l  d1,-(a7)                ; 4(a7) = from a line's end to the next one's start: of the new ones
        move.l  #WIDTH,d0
        add.l   d2,d0
        move.l  d0,-(a7)                ; (a7) = of the others
        lsr.w   #4,d2
        subq.w  #1,d2
        move.w  d2,a3
        move.l  #$0f0f0f0f,d5
        move.l  #$55555555,d6
        bra     .first
; From here to the last `dbra` all of it is in the cache.  The films show each picture two times: then nothing differs
        cnop    0,16
.new4   subq.l  #4,a0
        subq.l  #4,a4
.new3   subq.l  #4,a0
        subq.l  #4,a4
.new2   subq.l  #4,a0
        subq.l  #4,a4
.new1   subq.l  #4,a0
        subq.l  #4,a4
        bra.s   .new
.group  cmpm.l  (a0)+,(a4)+             ; the last pixel first
        bne.s   .new1
        cmpm.l  (a0)+,(a4)+
        bne.s   .new2
        cmpm.l  (a0)+,(a4)+
        bne.s   .new3
        cmpm.l  (a0)+,(a4)+
        bne.s   .new4
        lea     16(a1),a1
        lea     -16(a2),a2
        dbra    d7,.group
        bra     .next
.new    movem.l (a0)+,d0-d3
        move.l  d0,(a1)+                ; a write goes on behind the instructions after it
        move.l  d0,(a4)+
        move.l  d1,(a1)+
        move.l  d1,(a4)+
        EXCHANGE 4,d5,d1,d0
        move.l  d2,(a1)+
        move.l  d2,(a4)+
        move.l  d3,(a1)+
        move.l  d3,(a4)+
        EXCHANGE 4,d5,d3,d2
        EXCHANGE 8,#$00ff00ff,d2,d0
        EXCHANGE 8,#$00ff00ff,d3,d1
        EXCHANGE 1,d6,d0,d2
        EXCHANGE 1,d6,d1,d3
        HALVES  d2,d0
        HALVES  d3,d1
        EXCHANGE 2,#$33333333,d1,d3
        move.l  d1,-(a2)
        move.l  d3,-(a2)
        EXCHANGE 2,#$33333333,d0,d2
        move.l  d0,-(a2)
        move.l  d2,-(a2)
        dbra    d7,.group
.next   move.l  (a7),d0
        sub.l   d0,a1
        sub.l   d0,a4
        add.l   d0,a2
        sub.l   4(a7),a0
.first  move.w  a3,d7
        subq.w  #1,8(a7)
        bpl     .group
        lea     10(a7),a7
        movem.l (a7)+,d0-d6/a4
        rts
; to somewhere else
.copy   bsr     .values
        move.l  ticks,film_when
        move.l  a5,a0
        sub.l   d4,a0
        move.l  a5,a1
        sub.l   d5,a1
        sub.l   d2,d0
        sub.l   d2,d1
        move.l  d0,d7
        or.l    d1,d7
        bne.s   .line
        mulu.l  d3,d2                   ; the lines follow each other: one is all
        moveq   #1,d3
.line   move.l  d2,d7
        lsr.l   #6,d7
        beq.s   .rest
        subq.l  #1,d7                   ; at most 32767 * 65535 / 64
.more   rept    16
        move.l  -(a0),-(a1)
        endr
        dbra    d7,.more
        sub.l   #$10000,d7
        bpl.s   .more
.rest   moveq   #63,d7
        and.w   d2,d7
        beq.s   .whole
        subq.w  #1,d7
.byte   move.b  -(a0),-(a1)
        dbra    d7,.byte
.whole  sub.l   d1,a0
        sub.l   d0,a1
        subq.l  #1,d3
        bne     .line
        movem.l (a7)+,d0-d6/a4
        rts
; what it leaves in its two variables, and in ebx
.values move.l  d2,d6
        lsr.l   #2,d6
        move.l  d6,PC-3-$d32d4
        moveq   #3,d6
        and.l   d2,d6
        move.l  d6,PC-3-$d32d8
        move.l  d1,d6
        sub.l   d2,d6
        move.l  d6,4+4(a7)
        rts
.slow   movem.l (a7)+,d0-d6/a4
        movem.l d0/d2-d3/d5,-(a7)
        bsr     T_b2928
        bra     copied
F_b2982:
        movem.l d0/d2-d3/d5,-(a7)
        bsr     T_b2982
copied: movem.l (a7)+,d0/d2-d3/d5
        move.l  ticks,film_when
        move.l  d5,d7
        sub.l   #$a0000,d7
        cmp.l   #PAGE_SIZE,d7
        bhs     .rts
        movem.l d0-d3,-(a7)
        divu.w  #WIDTH,d7
        moveq   #0,d1
        move.w  d7,d1
        clr.w   d7
        swap    d7
        move.l  d7,d0
        bsr     vga_rect
        movem.l (a7)+,d0-d3
.rts    rts
; DOS: 0xB29C8(esi = the new picture, edi = the one before, ecx = width, edx = height, ebx = their line): what differs
; goes to the page at [0xFBB40] and into the one before.  Here it goes to the screen in the same turn.
; As in the original four pixels are compared at once, and a long that is the same is left alone in the page: what was
; drawn there over the picture stays (the mouse pointer).  All three begin at the same pixel of a long, so whole longs
; of the page are whole longs of the pictures, too; otherwise it is the translation.
; record: analysis/translation.md#by-hand
F_b29c8:
        move.l  ticks,film_when
        move.l  PC-3-$fbb40,d7
        sub.l   #$a0000,d7              ; the first pixel
        movem.l d0-d6/a4,-(a7)
        tst.b   view_on
        bne     .other
        cmp.w   #WIDTH,PC-1-$fbb7a
        bne     .other
        move.l  d4,d0
        eor.l   d5,d0
        move.l  d4,d6
        eor.l   d7,d6
        or.l    d6,d0
        or.l    d1,d0
        and.w   #3,d0
        bne     .other
        cmp.l   #PAGE_SIZE,d7
        bhs     .other
        move.l  d2,d0
        subq.l  #1,d0
        cmp.l   #WIDTH,d0
        bhs     .other
        move.l  d3,d0
        subq.l  #1,d0
        cmp.l   #HEIGHT,d0
        bhs     .other
        mulu.w  #WIDTH,d0
        add.l   d7,d0
        add.l   d2,d0                   ; behind the last pixel
        cmp.l   #PAGE_SIZE,d0
        bhi     .other
; a line goes from right to left, upwards in this memory: a0 = new, a1 = the one before, both at their line's end
        move.l  d7,d0
        add.l   d2,d0                   ; the first line's end in the page
        move.l  a5,a0
        sub.l   d4,a0
        sub.l   d2,a0
        move.l  a5,a1
        sub.l   d5,a1
        sub.l   d2,a1
        move.l  #PAGE,d6
        sub.l   d0,d6
        sub.l   a0,d6                   ; from `new` to the page
        move.l  d6,a3
        move.l  screen,a4
        add.l   d0,a4
        add.l   a0,a4                   ; less `new`: the place on the screen
        and.w   #15,d0                  ; the pixels at the right that are not 16,
        cmp.w   d2,d0
        bls     .right
        move.w  d2,d0
.right  move.w  d2,d4
        sub.w   d0,d4
        move.w  d4,d5
        and.w   #15,d5                  ; those at the left,
        lsr.w   #4,d4
        subq.w  #1,d4                   ; and the 16s in between
        clr.w   -(a7)                   ; 20(a7) = an edge has changed
        movem.w d0/d3-d5,-(a7)          ; 12 = at the right, 14 = lines, 16 = 16s - 1, 18 = at the left
        move.l  d1,d0
        sub.l   #WIDTH,d0
        move.l  d0,-(a7)                ; 8(a7) = how much longer the pictures' line is
        add.l   d2,d1
        move.l  d1,-(a7)                ; 4(a7) = from a line's start to the next one's end
        add.l   #shown+PAGE_SIZE-PAGE-16,d6
        move.l  d6,-(a7)                ; (a7) = from behind 16 pixels of `new` to them in `shown`
        move.l  #$0f0f0f0f,d5
        move.l  #$55555555,d6
.line   move.w  12(a7),d7
        beq     .middle
        bsr     .some
.middle move.w  16(a7),d7
        bpl     .group
.left   move.w  18(a7),d7
        beq     .full
        bsr     .some
.full   move.l  4(a7),d0
        sub.l   d0,a0
        sub.l   d0,a1
        move.l  8(a7),d0
        add.l   d0,(a7)
        add.l   d0,a3
        sub.l   d0,a4
        subq.w  #1,14(a7)
        bne     .line
        lea     22(a7),a7
        tst.w   -2(a7)
        beq     .done
; the 16s of which only a part was copied go to the screen from the page, as anything there
        movem.l (a7),d0-d3
        move.l  PC-3-$fbb40,d7
        sub.l   #$a0000,d7
        divu.w  #WIDTH,d7
        moveq   #0,d1
        move.w  d7,d1
        clr.w   d7
        swap    d7
        move.l  d7,d0
        add.l   d0,d2
        and.w   #15,d7
        beq     .even
        move.l  d2,-(a7)
        moveq   #16,d2
        bsr     vga_rect
        move.l  (a7)+,d2
.even   move.w  d2,d7
        and.w   #15,d7
        beq     .done
        move.l  d2,d0
        and.w   #$fff0,d0
        moveq   #16,d2
        bsr     vga_rect
.done   movem.l (a7)+,d0-d6/a4
        rts

; From here to the second `dbra` all has to fit into the 256 bytes of the cache.  It is 14 more: the line that has to
; be read twice is the one with `.one`, which is needed the least.  a3 = from `new` to the page
        cnop    0,16
.one    move.l  -4(a0),d0
        move.l  d0,-4(a1)
        move.l  d0,-4(a0,a3.l)
        bra.s   .from2
        nop
.group  cmpm.l  (a0)+,(a1)+             ; the last pixel first
        bne.s   .one
        cmpm.l  (a0)+,(a1)+
        bne.s   .two
        cmpm.l  (a0)+,(a1)+
        bne.s   .three
        cmpm.l  (a0)+,(a1)+
        bne.s   .four
        dbra    d7,.group
        bra     .left
.from2  cmpm.l  (a0)+,(a1)+
        beq.s   .from3
.two    move.l  -4(a0),d0
        move.l  d0,-4(a1)
        move.l  d0,-4(a0,a3.l)
.from3  cmpm.l  (a0)+,(a1)+
        beq.s   .from4
.three  move.l  -4(a0),d0
        move.l  d0,-4(a1)
        move.l  d0,-4(a0,a3.l)
.from4  cmpm.l  (a0)+,(a1)+
        beq.s   .all
.four   move.l  -4(a0),d0
        move.l  d0,-4(a1)
        move.l  d0,-4(a0,a3.l)
.all    movem.l -16(a0,a3.l),d0-d3      ; where it is the same as before: what the page has there
        move.l  a0,a2
        add.l   (a7),a2
        move.l  d0,(a2)+                ; a write goes on behind the next instructions, which are in the cache
        move.l  d1,(a2)+
        EXCHANGE 4,d5,d1,d0
        move.l  d2,(a2)+
        move.l  d3,(a2)
        EXCHANGE 4,d5,d3,d2
        EXCHANGE 8,#$00ff00ff,d2,d0
        EXCHANGE 8,#$00ff00ff,d3,d1
        EXCHANGE 1,d6,d0,d2
        EXCHANGE 1,d6,d1,d3
        HALVES  d2,d0
        HALVES  d3,d1
        EXCHANGE 2,#$33333333,d0,d2
        move.l  a4,a2
        sub.l   a0,a2
        move.l  d2,(a2)+
        move.l  d0,(a2)+
        EXCHANGE 2,#$33333333,d1,d3
        move.l  d3,(a2)+
        move.l  d1,(a2)
        dbra    d7,.group
        bra     .left
; d7.w pixels at an edge, less than 16: longs where they are whole.  Changes d0/a2
.some   move.l  a0,a2
        add.l   a3,a2
.pixel  move.w  a0,d0
        and.w   #3,d0
        bne.s   .byte
        subq.w  #4,d7
        bcs.s   .last
        move.l  (a0)+,d0
        cmp.l   (a1)+,d0
        beq.s   .whole4
        move.l  d0,-4(a1)
        move.l  d0,(a2)
        st      24(a7)
.whole4 addq.l  #4,a2
        tst.w   d7
        bne.s   .pixel
        rts
.last   addq.w  #4,d7
.byte   move.b  (a0)+,d0
        cmp.b   (a1)+,d0
        beq.s   .next
        move.b  d0,-1(a1)
        move.b  d0,(a2)
        st      24(a7)
.next   addq.l  #1,a2
        subq.w  #1,d7
        bne.s   .pixel
        rts
; the pictures lie otherwise
.other  movem.l (a7)+,d0-d6/a4
        movem.l d0-d3/d5,-(a7)
        bsr     T_b29c8
        movem.l (a7),d0-d3/d5
        move.l  PC-3-$fbb40,d5
        sub.l   #$a0000,d5
        cmp.l   #PAGE_SIZE,d5
        bhs     .rts
        divu.w  #WIDTH,d5
        moveq   #0,d1
        move.w  d5,d1
        clr.w   d5
        swap    d5
        move.l  d5,d0
        bsr     vga_rect
.rts    movem.l (a7)+,d0-d3/d5
        rts
; DOS: 0x3FB04: the cockpit's instruments, at the end of a picture in flight
F_3fb04:
        bsr     T_3fb04
        ifd     TEST
        addq.l  #1,test_views
        tst.b   view_on
        bne     .view
        bsr     vga_all
        bra     test_shown
.view
        endc
        tst.b   view_on
        beq     vga_all
        bsr     view_slice
        ifd     TEST
        bsr     view_flush
        ifd     CHECK
        bsr     test_marks
        endc
        bra     test_shown
        else
        bra     view_flush
        endc
