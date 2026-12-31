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
; the whole page, but not more often than every 1/8 s: for what the program draws by itself
vga_idle:
        tst.b   view_new
        bne     view_flush
        move.l  ticks,d7
        sub.l   vga_when,d7
        cmp.l   #32,d7
        bhs     vga_all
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
        dbra    d3,.line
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
        movem.l d3-d4,-(a7)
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
        movem.l (a7)+,d3-d4
        dbra    d7,.group
        bra     .next

; ---- what the program copies to the screen -----------------------------------------------------------
; DOS: 0xB2928 and 0xB2982(edi = to, esi = from, eax and ebx = their lines, ecx = width, edx = height), all
; bytes or those that are not 0
F_b2928:
        movem.l d0/d2-d3/d5,-(a7)
        bsr     T_b2928
        bra     copied
F_b2982:
        movem.l d0/d2-d3/d5,-(a7)
        bsr     T_b2982
copied: movem.l (a7)+,d0/d2-d3/d5       ; what the program does not look at again
        sub.l   #$a0000,d5
        cmp.l   #PAGE_SIZE,d5
        bhs     .rts
        movem.l d0-d3,-(a7)
        divu.w  #WIDTH,d5
        moveq   #0,d1
        move.w  d5,d1
        clr.w   d5
        swap    d5
        move.l  d5,d0
        bsr     vga_rect
        movem.l (a7)+,d0-d3
.rts    rts
; DOS: 0xB29C8(esi = the new picture, edi = the one before, ecx = width, edx = height): what differs goes to
; the screen at [0xFBB40] and into the one before
F_b29c8:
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
