; Only with TEST and CHECK: are the notes of what is on the pages complete?  Like view.s it is there twice.
; Target artefact: no DOS counterpart.

        ifd     CHECK
; What has changed in the page and was not marked, since `view_flush` has just been here
; Every group on the page that has something else than empty space must be in its list, or it is never cleared.
test_drawn:
        movem.l d0-d7/a0-a3,-(a7)
        bsr     view_back
        move.l  (a0),a0
        add.l   view_at,a0
        lea     page_drawn,a1
        mulu.w  #LINE_SIZE*HEIGHT,d0
        add.l   d0,a1
        lea     fl_open,a2
        move.w  flight_space+FL_HEIGHT,d7
        subq.w  #1,d7
.line   moveq   #0,d6
.group  move.w  (a0)+,d1
        and.w   (a0)+,d1
        move.w  (a0)+,d2
        and.w   (a0)+,d1
        and.w   (a0)+,d1
        and.w   (a0)+,d1
        and.w   (a0)+,d1
        and.w   (a0)+,d1
        not.w   d1
        or.w    d2,d1
        and.w   (a2)+,d1
        beq     .next
        bftst   (a1){d6:1}
        bne     .next
        cmp.l   #TESTLOG,test_undrawn
        bhs     .full
        movem.l d1-d5/a2/a3,-(a7)
        move.l  test_undrawn,d3
        mulu.w  #24,d3
        lea     test_log,a3
        add.l   d3,a3
        move.w  test_native+2,(a3)+     ; the view, the page, the line, the group and what is there
        move.w  view_front,(a3)+
        move.w  flight_space+FL_HEIGHT,d1
        subq.w  #1,d1
        sub.w   d7,d1
        move.w  d1,(a3)+
        move.w  d6,(a3)+
        movem.l -16(a0),d1-d4
        movem.l d1-d4,(a3)
        movem.l (a7)+,d1-d5/a2/a3
.full   tst.l   test_undrawn
        bne.s   .known
        bsr     caught
.known  addq.l  #1,test_undrawn
        move.l  a0,test_undrawn_at
.next   addq.l  #1,d6
        cmp.w   #ROW,d6
        bne     .group
        addq.l  #LINE_SIZE,a1
        dbra    d7,.line
        movem.l (a7)+,d0-d7/a0-a3
        rts
caught: rts                             ; picture.py, CATCH
test_marks:
        movem.l d0-d3/a0-a2,-(a7)
        move.l  #PAGE-PAGE_SIZE,a0
        lea     shown,a1
        move.w  #PAGE_SIZE/16-1,d0
.tile   moveq   #0,d1
        rept    4
        move.l  (a0)+,d2
        move.l  (a1)+,d3
        eor.l   d3,d2
        or.l    d2,d1
        endr
        tst.l   d1
        beq     .next
        addq.l  #1,test_missed
        move.l  a0,test_missed_at
.next   dbra    d0,.tile
        movem.l (a7)+,d0-d3/a0-a2
        rts
        endc
