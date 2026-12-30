; The scan: the edges that ship.s has made, line by line, into runs of pixels,
; and those into the display's planes.  Target: MC68030.
; Records: flight.md#scan, #runs; tech.md#falcon.
;
; In the room all surfaces are of one ship, and of two the one that was made
; first is nearer.  So where the original keeps a stack of the surfaces under
; the first one, a set is enough here: the first in it is the one to be seen.
; Nothing covers the window, and space is not painted.  The borders of what is
; painted on a face are always closed on a line, as are the surfaces.

CHUNKY_W        equ     160             ; ten groups of the display
CHUNKY_X        equ     VIEW_LEFT&15
COVER_SIZE      equ     320             ; bytes of a line's covers: every second pixel
RUNS_SIZE       equ     65536           ; bytes for the picture's runs
RUNS_LINE       equ     4096            ; and for a line and the ends of the others: a run a pixel

; The instruction cache has 256 bytes.  So the edges go on in one short loop,
; what they do to the surfaces is worked out in a second one, which only notes
; the runs, and a third one paints the runs of the whole picture:
;
;   colour.w from.w to.w                a flat one; $100: space
;   colour.w from.w to.w x.w light.w x.w light.w     a ramp, between two edges
;   -1.w                                the end of a line

; DOS: 0x626C0, 0x627F1; record: flight.md#scan
; In here: d4 = the open surfaces, d5 = up to, d6 = from, d7 = the line, a4 =
; the runs, a5 = the first surface or 0, a6 = the edge.
scan:   lea     runs,a4
        sub.l   a5,a5
        moveq   #0,d4
        moveq   #0,d7
        clr.l   open_more
        move.l  #no_edge,active

; The next line's edges in order: the ones that go on, with one that has moved
; past others put behind all that are not right of it, then the new ones, each
; before those at the same place.  The last one is always `no_edge`.
.line   lea     active,a1               ; the one before
        move.l  (a1),a0
        lea     no_edge,a2
        move.l  #$80000001,d2           ; its x
        cmp.l   a2,a0
        beq.s   .old
.edge   move.l  R_AT(a0),a3
        addq.l  #2,a3
        move.l  (a3)+,d1
        cmp.l   d2,d1
        blt.s   .moved                  ; or it ends: the least of all numbers is behind it
        move.l  a3,R_AT(a0)
        move.l  d1,R_X(a0)
        move.l  d1,d2
        move.l  a0,a1
        move.l  (a0),a0
        cmp.l   a2,a0
        bne.s   .edge
.old    lea     rows,a0
        move.l  (a0,d7.w*4),d0
        bne     .new
.ordered
        move.l  active,a6
        cmp.l   a2,a6
        beq.s   .empty
        move.w  R_X(a6),d6
        bpl.s   .from
        moveq   #0,d6
.from   cmp.w   #VIEW_W,d6
        blt     .event
.empty  move.w  #-1,(a4)+
.next_line
        addq.w  #1,d7
        cmp.w   #VIEW_H,d7
        bne.s   .line
        bra     paint

.moved  move.l  (a0),d0
        move.l  d0,(a1)
        cmp.l   #$80000000,d1
        beq.s   .ended
        move.l  a3,R_AT(a0)
        move.l  d1,R_X(a0)
        move.l  a4,-(sp)
        lea     active,a4
.place  move.l  a4,a3
        move.l  (a3),a4
        cmp.l   R_X(a4),d1
        bge.s   .place                  ; it stops: the one before is right of it
        move.l  a4,(a0)
        move.l  a0,(a3)
        move.l  (sp)+,a4
        move.l  d0,a0
        cmp.l   a2,a0
        bne     .edge
        bra.s   .old
.ended  clr.w   R_LIVES(a0)
        move.l  d0,a0
        cmp.l   a2,a0
        bne     .edge
        bra.s   .old
.new    move.l  d0,a0
        move.l  (a0),d0
        move.l  R_X(a0),d1
        lea     active,a1
.before move.l  a1,a3
        move.l  (a3),a1
        cmp.l   R_X(a1),d1
        bgt.s   .before
        move.l  a1,(a0)
        move.l  a0,(a3)
        tst.l   d0
        bne.s   .new
        bra     .ordered

; DOS: 0x633E6; record: flight.md#marks
; The border of something painted on a face: the face's colour becomes the
; mark's, or that of the mark under it.  a1 = its record, d2 = its number.
.mark   lea     K_LIST(a1),a0
        move.b  (a0),d0
        bne     .mark_over
        move.b  d2,(a0)
.repaint
        cmp.w   d6,d5
        ble.s   .painted
        cmp.l   (a1),a5                 ; K_SURFACE
        bne.s   .painted
        move.l  K_SLOT(a1),a0
        cmp.l   (a5),a0
        bne.s   .painted
        bsr     run_partner
        move.l  R_FIRST(a6),a1
.painted
        move.l  K_SLOT(a1),a0
        lea     K_COLOURS(a1,d2.w),a1
        move.b  (a1),d0
        move.b  S_COLOUR+1(a0),(a1)
        move.b  d0,S_COLOUR+1(a0)
        move.l  (a6),a6

; DOS: 0x633DC; record: flight.md#scan
; An edge of surface a3: its face a1 begins or ends here, and the face d2 if
; there is one.
.event  movem.l R_SECOND(a6),d2/d5/a1/a3
        swap    d5
        cmp.w   #VIEW_W,d5
        bge     .right
        tst.l   a3
        beq.s   .mark
        move.w  SF_COUNT(a3),d3
        subq.w  #1,d3
        bmi     .fresh
        bne     .many
        cmp.w   (a1),d7
        bne.s   .one_more
        subq.w  #1,(a1)                 ; it was the only one
        tst.l   d2
        beq.s   .leave
        cmp.l   a3,a5
        bne.s   .begins
        cmp.w   d6,d5
        ble.s   .begins
        bsr     run_here
.begins move.l  d2,a0
        move.w  d7,(a0)
        movem.l d2/a6,(a3)              ; SF_FACE, SF_EDGE
        move.l  (a6),a6
        bra.s   .event

.one_more
        move.w  d7,(a1)
        tst.l   d2
        beq     .two
        move.l  d2,a0
        cmp.w   (a0),d7
        bne     .three
        subq.w  #1,(a0)                 ; the open one ends, and this one begins
        cmp.l   a3,a5
        bne.s   .turns
        cmp.w   d6,d5
        ble.s   .turns
        bsr     run_here
        move.l  R_FIRST(a6),a1
.turns  movem.l a1/a6,(a3)
        move.l  (a6),a6
        bra.s   .event

; DOS: 0x63CD0, 0x64668; record: flight.md#scan, #order
; The surface ends.  If it was the first, the next one is seen.
.leave  clr.w   SF_COUNT(a3)
        move.l  SF_BIT(a3),d0
        beq     .leave_far
        eor.l   d0,d4
.left   cmp.l   a3,a5
        bne.s   .hidden
        cmp.w   d6,d5
        ble.s   .under
        bsr     run_here
.under  bfffo   d4{0:32},d0
        beq     .search
.below  lsl.w   #5,d0
        lea     surfaces,a5
        add.w   d0,a5
.hidden move.l  (a6),a6
        bra     .event

; None of its faces was open: the surface begins.
.fresh  moveq   #1,d3
        move.w  d7,(a1)
        tst.l   d2
        beq.s   .begun
        moveq   #2,d3
        move.l  d2,a0
        move.w  d7,(a0)
        cmp.l   a1,a0
        bhs.s   .begun
        move.l  a0,a1
.begun  move.w  d3,SF_COUNT(a3)

; DOS: 0x63E78; record: flight.md#scan
        move.l  SF_BIT(a3),d0
        beq     .far
        or.l    d0,d4
.in     cmp.w   #0,a5
        beq.s   .first
        cmp.l   a5,a3
        bhs.s   .behind                 ; it is under what is seen
        cmp.w   d6,d5
        ble.s   .nearest
        move.l  a1,-(sp)
        bsr     run_partner
        move.l  (sp)+,a1
.nearest
        move.l  a3,a5
.behind movem.l a1/a6,(a3)
        move.l  (a6),a6
        bra     .event
.first  move.l  a3,a5
        movem.l a1/a6,(a3)
        cmp.w   d6,d5
        ble.s   .no_gap
        move.w  #$100,(a4)+             ; space
        move.w  d6,(a4)+
        move.w  d5,(a4)+
        move.w  d5,d6
.no_gap move.l  (a6),a6
        bra     .event
.far    move.l  SF_MORE(a3),d0
        or.l    d0,open_more
        bra.s   .in
.leave_far
        move.l  SF_MORE(a3),d0
        eor.l   d0,open_more
        bra     .left
.search move.l  open_more,d0
        beq.s   .no_more
        bfffo   d0{0:32},d0
        add.w   #32,d0
        bra     .below
.no_more
        sub.l   a5,a5
        move.l  (a6),a6
        bra     .event

; The right border, or surfaces that nothing has closed: the last run.
.right  move.w  #VIEW_W,d5
        cmp.w   #0,a5
        beq.s   .closed
        cmp.w   d6,d5
        ble.s   .closed
        cmp.l   a3,a5
        bne.s   .elsewhere
        move.l  (a5),d0
        cmp.l   d0,a1
        beq.s   .out_there
        cmp.l   d0,d2
        bne.s   .elsewhere
.out_there
        bsr     run_here
        cmp.w   #$40,d0
        bhs.s   .closed
        move.w  R_X(a6),-4(a4)
        bra.s   .closed
.elsewhere
        bsr     run_partner
.closed lea     no_edge,a2              ; what is open is closed by the edges out there
        move.l  a6,a0
        cmp.l   a2,a0
        bne.s   .close
        or.l    open_more,d4            ; or by none
        beq.s   .closed_all
        move.l  active,a0
.close  move.l  R_SURFACE(a0),d0
        beq     .close_mark
        move.l  d0,a3
        clr.w   SF_COUNT(a3)
.closed_one
        move.l  (a0),a0
        cmp.l   a2,a0
        bne.s   .close
.closed_all
        moveq   #0,d4
        clr.l   open_more
        sub.l   a5,a5
        move.w  #-1,(a4)+
        cmp.l   #runs+RUNS_SIZE-RUNS_LINE,a4
        blo     .next_line
.full   addq.w  #1,d7                   ; no room for more
        cmp.w   #VIEW_H,d7
        beq     paint
        move.w  #-1,(a4)+
        bra.s   .full

; DOS: 0x631D5; record: flight.md#marks
; What is painted there and goes on: the face gets its colour back.
.close_mark
        move.l  R_FIRST(a0),a3
        moveq   #0,d0
        move.b  K_LIST(a3),d0
        beq.s   .closed_one
        clr.l   K_LIST(a3)
        clr.l   K_LIST+4(a3)
        clr.l   K_LIST+8(a3)
        clr.l   K_LIST+12(a3)
        move.l  K_SLOT(a3),a1
        lea     K_COLOURS(a3,d0.w),a3
        move.b  (a3),d0
        move.b  S_COLOUR+1(a1),(a3)
        move.b  d0,S_COLOUR+1(a1)
        bra.s   .closed_one

; A second face of a surface, or two more.
.two    addq.w  #1,SF_COUNT(a3)
.nearer cmp.l   (a3),a1
        bhs.s   .kept
        bsr.s   .change
.kept   move.l  (a6),a6
        bra     .event
.three  addq.w  #2,SF_COUNT(a3)
        move.w  d7,(a0)
        cmp.l   a0,a1
        blo.s   .nearer
        move.l  a0,a1
        bra.s   .nearer

; The surface shows face a1 from here on.  Keeps d2 and a3.
.change cmp.l   a3,a5
        bne.s   .changed
        cmp.w   d6,d5
        ble.s   .changed
        move.l  a1,-(sp)
        bsr     run_edge
        move.l  (sp)+,a1
.changed
        movem.l a1/a6,(a3)
        rts

; Two or more of its faces were open.
.many   cmp.w   (a1),d7
        beq.s   .ends
        move.w  d7,(a1)
        addq.w  #1,SF_COUNT(a3)
        cmp.l   (a3),a1
        bhs.s   .many_second
        bsr     .change
.many_second
        tst.l   d2
        beq.s   .kept
        move.l  d2,a1
        cmp.w   (a1),d7
        beq.s   .second_ends
        move.w  d7,(a1)
        addq.w  #1,SF_COUNT(a3)
        bra.s   .nearer
.second_ends
        subq.w  #1,(a1)
        subq.w  #1,SF_COUNT(a3)
        cmp.l   (a3),a1
        bne.s   .kept
        cmp.l   a3,a5
        bne.s   .after_second
        cmp.w   d6,d5
        ble.s   .after_second
        bsr     run_edge
        move.l  d2,a1
.after_second
        bsr     .another
        bra.s   .kept
.ends   subq.w  #1,(a1)
        subq.w  #1,SF_COUNT(a3)
        cmp.l   (a3),a1
        bne.s   .many_second
        cmp.l   a3,a5
        bne.s   .unseen
        cmp.w   d6,d5
        ble.s   .unseen
        bsr     run_edge
        move.l  R_FIRST(a6),a1
.unseen tst.l   d2
        beq.s   .rest
        move.l  d2,a0
        cmp.w   (a0),d7
        beq.s   .both
        move.w  d7,(a0)                 ; the other one begins: it is one of those that are open now
        addq.w  #1,SF_COUNT(a3)
        cmp.l   a1,a0
        blo.s   .becomes
        bsr.s   .another
        cmp.l   d2,a1
        bne     .kept
        move.l  a6,SF_EDGE(a3)          ; from here on, wherever it was open before
        bra     .kept
.becomes
        movem.l d2/a6,(a3)
        bra     .kept
.both   subq.w  #1,(a0)
        subq.w  #1,SF_COUNT(a3)
        beq.s   .all_end
.rest   bsr.s   .another
        bra     .kept
.all_end
        move.l  SF_BIT(a3),d0
        beq     .leave_far
        eor.l   d0,d4
        bra     .left

; The first open face from a1 on, and the first edge that it has on this line.
.another
        cmp.w   (a1),d7
        beq.s   .found
        lea     S_SIZE(a1),a1
        cmp.l   SF_END(a3),a1
        blo.s   .another
        rts
.found  move.l  active,a0
.whose  cmp.l   R_SURFACE(a0),a3
        bne.s   .not_it
        cmp.l   R_FIRST(a0),a1
        beq.s   .it
        cmp.l   R_SECOND(a0),a1
        beq.s   .it
.not_it move.l  (a0),a0
        bra.s   .whose
.it     move.l  a1,(a3)
        move.l  a0,SF_EDGE(a3)
        rts

; Another mark is open there already; d0 = the first in the list, a0 = the list.
.mark_over
        cmp.b   d0,d2
        blo.s   .mark_below
        beq.s   .mark_ends
        move.b  d2,d3                   ; it covers what is open
        move.b  d0,d1
.push   move.b  (a0),d0
        move.b  d3,(a0)+
        move.b  d0,d3
        bne.s   .push
        and.w   #$ff,d1
        bsr.s   .swap
        move.w  d1,d2
        bra     .repaint
.mark_ends
        moveq   #0,d1
        move.b  1(a0),d1
        bne.s   .close_up
        clr.b   (a0)
        bra     .repaint
.close_up
        move.b  1(a0),(a0)+
        bne.s   .close_up
        bsr.s   .swap
        bra     .repaint
.mark_below
        addq.l  #1,a0                   ; under the first: into the list, or out of it
        cmp.b   (a0),d2
        blo.s   .mark_below
        beq.s   .take
        move.b  d2,d3
.insert move.b  (a0),d0
        move.b  d3,(a0)+
        move.b  d0,d3
        bne.s   .insert
        bra     .kept
.take   move.b  1(a0),(a0)+
        bne.s   .take
        bra     .kept
.swap   lea     K_COLOURS(a1),a0        ; the colours of d1 and d2
        move.b  (a0,d1.w),d0
        move.b  (a0,d2.w),(a0,d1.w)
        move.b  d0,(a0,d2.w)
        rts

; DOS: 0x64088 as far as the edges are needed; record: flight.md#runs
; A run of surface a5 from d6 up to d5; then d6 = d5.  Keeps d2-d5 and a3.
; run_here: its light ends at this edge, a6.  run_partner: it does not.
; run_edge: at this edge if it borders on the face, a1 or d2.
run_edge:
        move.l  (a5),d0
        cmp.l   d0,d2
        beq.s   run_here
        cmp.l   R_FIRST(a6),d0
        bne.s   run_partner
run_here:
        move.l  (a5),a0
        move.w  S_COLOUR(a0),d0
        move.w  d0,(a4)+
        move.w  d6,(a4)+
        move.w  d5,(a4)+
        move.w  d5,d6
        cmp.w   #$40,d0
        bhs.s   .flat
        move.l  SF_EDGE(a5),a2
        move.w  R_X(a2),(a4)+
        move.l  R_AT(a2),a0
        move.w  (a0),(a4)+
        move.w  d5,(a4)+
        move.l  R_AT(a6),a0
        move.w  (a0),(a4)+
.flat   rts

run_partner:
        move.l  (a5),a0
        move.w  S_COLOUR(a0),d0
        move.w  d0,(a4)+
        move.w  d6,(a4)+
        move.w  d5,(a4)+
        move.w  d5,d6
        cmp.w   #$40,d0
        bhs.s   .flat
        move.l  SF_EDGE(a5),a2
        move.w  R_X(a2),(a4)+
        move.l  R_AT(a2),a1
        move.w  (a1),(a4)+
        move.l  R_PARTNER(a2),d0
        beq.s   .search
        move.l  d0,a1
        tst.w   R_LIVES(a1)
        beq.s   .search
.ends   move.w  R_X(a1),(a4)+
        move.l  R_AT(a1),a0
        move.w  (a0),(a4)+
.flat   rts
.search move.l  a6,a1                   ; the first edge from here on that the face has, and that one until it ends
.look   cmp.l   R_SURFACE(a1),a5
        bne.s   .further
        cmp.l   R_FIRST(a1),a0
        beq.s   .met
        cmp.l   R_SECOND(a1),a0
        beq.s   .met
.further
        move.l  (a1),a1
        tst.l   a1
        bne.s   .look
        clr.l   R_PARTNER(a2)
        move.w  #320,(a4)+
        move.w  -4(a4),(a4)+
        rts
.met    move.l  a1,R_PARTNER(a2)
        bra.s   .ends

; DOS: 0x64088; record: flight.md#runs
; The runs of the picture.  d4 = the dither, which begins with a half on every
; second line; d7 = $7ff, a2 = where the line's cover ends, a4 = the runs, a5 =
; the line's pixels, a6 = steps.
paint:  move.l  #covers,cover_line
        lea     runs,a4
        lea     chunky+CHUNKY_X,a5
        lea     light_steps+32768,a6
        move.w  #$7ff,d7
        moveq   #0,d4
.line   move.l  cover_line,a2
        move.w  (a4)+,d0
        bmi     .empty
        move.w  (a4),(a2)+
        bra.s   .run

.flat   tst.b   d0
        beq     .transparent
        lea     (a5,d6.w),a1
        move.b  d0,d1
        lsl.w   #8,d0
        move.b  d1,d0
        sub.w   d5,d6
        neg.w   d6                      ; pixels
        move.w  a1,d1
        lsr.w   #1,d1
        bcc.s   .words
        move.b  d0,(a1)+
        subq.w  #1,d6
.words  lsr.w   #1,d6
        bcs.s   .odd
        bra.s   .two
.word   move.w  d0,(a1)+
.two    dbra    d6,.word
        bra.s   .next
.odd_word
        move.w  d0,(a1)+
.odd    dbra    d6,.odd_word
        move.b  d0,(a1)
.next   move.w  (a4)+,d0
        bmi     .line_done
.run    movem.w (a4)+,d5-d6             ; from and to
        exg     d5,d6
        move.w  d5,a3
        cmp.w   #$40,d0
        bhs.s   .flat
        lsl.w   #5,d0
        lea     ramps_long,a0
        add.w   d0,a0
        movem.w (a4)+,d0-d3             ; x and light on the left, and on the right
        not.w   d1                      ; dark is far along the ramp
        and.w   #$7e00,d1
        not.w   d3
        and.w   #$7e00,d3
        cmp.w   d5,d2
        blt     .outside                ; it goes on where its light has ended
        sub.w   d0,d2                   ; the way
        sub.w   d6,d0
        bgt     .outside                ; it begins before it
        sub.w   d1,d3
        beq     .even
        cmp.w   #255,d2
        bhi     .divide
        add.w   d2,d3                   ; from pixel to pixel
        add.w   d2,d3
        move.w  (a6,d3.w),d3
.divided
        neg.w   d0
        beq.s   .start
        muls.w  d3,d0
        add.w   d0,d1
.start  move.w  d1,d2
.dither lea     (a5,d6.w),a1
        move.w  d4,d0
        sub.w   d6,d5
        lsr.w   #1,d5
        bcc.s   .pairs
        add.w   d2,d0
        add.w   d3,d2
        bfextu  d0{16:5},d1
        move.b  (a0,d1.w),(a1)+
        and.w   d7,d0
        bra.s   .pairs
.pair   add.w   d2,d0
        add.w   d3,d2
        bfextu  d0{16:5},d1
        move.b  (a0,d1.w),(a1)+
        and.w   d7,d0
        add.w   d2,d0
        add.w   d3,d2
        bfextu  d0{16:5},d1
        move.b  (a0,d1.w),(a1)+
        and.w   d7,d0
.pairs  dbra    d5,.pair
        bra     .next

; Even light: one colour, or two if it is between.
.even   move.w  d1,d2
        and.w   d7,d1
        beq.s   .single
        cmp.w   #$7800,d2
        blo.s   .dither
.single bfextu  d2{16:5},d1
        moveq   #0,d0
        move.b  (a0,d1.w),d0
        bra     .flat
.divide ext.l   d3
        divs.w  d2,d3
        bra.s   .divided

.line_done
        move.w  a3,(a2)+
        move.w  #-1,(a2)
        cmp.w   -4(a2),a3
        bne.s   .next_line
        move.w  #-1,-4(a2)              ; nothing at the end of it
.next_line
        add.l   #COVER_SIZE,cover_line
        lea     CHUNKY_W(a5),a5
        eor.w   #$400,d4
        cmp.l   #chunky+CHUNKY_X+VIEW_H*CHUNKY_W,a5
        bne     .line
        rts
.empty  move.w  #-1,(a2)
        bra.s   .next_line

; Space: what is behind it is seen.
.transparent
        cmp.w   -2(a2),d6
        beq.s   .no_run
        move.w  d6,(a2)+
        move.w  d5,(a2)+
        bra     .next
.no_run move.w  d5,-2(a2)
        bra     .next

; The run goes on where its light has ended, or begins before it: the original
; steps on, out of the ramp if need be.
.outside
        movem.w -8(a4),d0-d3
        not.w   d1
        and.w   #$7e00,d1
        not.w   d3
        and.w   #$7e00,d3
        sub.w   d0,d2                   ; the way
        sub.w   d1,d3
        beq     .even
        ext.l   d1
        ext.l   d3
        tst.w   d2
        beq.s   .no_way
        divs.w  d2,d3
        ext.l   d3
.no_way sub.w   d6,d0
        neg.w   d0
        ble.s   .from_there
        muls.w  d3,d0
        add.l   d0,d1
.from_there
        move.l  d1,d2
        sub.l   #ramps_long,a0          ; the ramp itself, for what is beside it
        move.l  a0,d0
        lsr.w   #1,d0
        lea     ramps-16,a0
        add.w   d0,a0
        lea     (a5,d6.w),a1
        moveq   #0,d0
        move.w  d4,d0
        sub.w   d6,d5
        subq.w  #1,d5
        moveq   #11,d6
.slow   add.l   d2,d0
        add.l   d3,d2
        move.l  d0,d1
        asr.l   d6,d1
        cmp.w   #16,d1
        bne.s   .entry
        moveq   #15,d1
.entry  move.b  (a0,d1.w),(a1)+
        and.l   #$7ff,d0
        dbra    d5,.slow
        bra     .next

; Target artefact: `light_steps`, what a run's light changes from pixel to
; pixel.  At 512 * difference + 2 * pixels from its middle: that, divided.
steps_make:
        movem.l d3-d4,-(sp)
        lea     light_steps+32768-63*512,a0
        move.w  #-63*512,d3
        moveq   #127-1,d2
.row    clr.w   (a0)+
        moveq   #1,d1
.width  move.w  d3,d0
        ext.l   d0
        divs.w  d1,d0
        move.w  d0,(a0)+
        addq.w  #1,d1
        cmp.w   #256,d1
        bne.s   .width
        add.w   #512,d3
        dbra    d2,.row
        movem.l (sp)+,d3-d4
        rts

; ---------------------------------------------------------------- to the display

; Target artefact: the ship onto a page, over what is behind it.
; a4 = page, a5 = the page with what is behind, a6 = the groups of each line
; that this page had of the ship: they get the new ones.  Marks the groups in
; `map_now`.
SPAN_SIZE       equ     2               ; first and last of the ten groups of a line

view_show:
        movem.l d3-d7/a2-a6,-(sp)
        lea     (VIEW_TOP*WIDTH+VIEW_LEFT-CHUNKY_X)(a4),a4
        lea     (VIEW_TOP*WIDTH+VIEW_LEFT-CHUNKY_X)(a5),a5
        move.l  #covers,cover_line
        move.l  #chunky,view_row
        move.l  map_now,view_dirty
        add.l   #VIEW_TOP*WIDTH/16+VIEW_LEFT/16,view_dirty
        move.w  #VIEW_H,view_lines
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
.line   move.l  cover_line,a0
        add.l   #COVER_SIZE,cover_line
        move.b  (a6),d2                 ; what was there
        move.b  1(a6),d3
        move.w  (a0)+,d0
        bmi     .empty
        lea     line_masks,a1
        clr.l   (a1)
        clr.l   4(a1)
        clr.l   8(a1)
        clr.l   12(a1)
        clr.l   16(a1)
        moveq   #127,d1                 ; its first group
        move.w  d1,a2
.cover  add.w   #CHUNKY_X,d0
        moveq   #15,d1
        and.w   d0,d1
        moveq   #-1,d4
        lsr.w   d1,d4                   ; the first group's pixels
        lsr.w   #4,d0
        cmp.w   a2,d0
        bge.s   .begun
        move.w  d0,a2
.begun  lea     (a1,d0.w*2),a3
        move.w  (a0)+,d1
        add.w   #CHUNKY_X-1,d1          ; its last pixel
        move.w  d1,-(sp)
        lsr.w   #4,d1
        sub.w   d0,d1
        beq.s   .last
        or.w    d4,(a3)+
        moveq   #-1,d4
        subq.w  #1,d1
        bra.s   .more
.full   move.w  d4,(a3)+
.more   dbra    d1,.full
.last   move.w  (sp),d1
        not.w   d1
        and.w   #15,d1
        moveq   #-1,d0
        lsl.w   d1,d0
        and.w   d0,d4
        or.w    d4,(a3)
        move.w  (sp)+,d1
        lsr.w   #4,d1
        move.w  (a0)+,d0
        bpl.s   .cover
        move.w  a2,d0
        move.b  d0,(a6)+
        move.b  d1,(a6)+
        cmp.b   d2,d0                   ; the old ones and the new ones
        ble.s   .left
        move.b  d2,d0
.left   cmp.b   d3,d1
        bge.s   .right
        move.b  d3,d1
.right  bra.s   .draw
.empty  move.w  #$7fff,(a6)+            ; none
        lea     line_masks,a1
        clr.l   (a1)
        clr.l   4(a1)
        clr.l   8(a1)
        clr.l   12(a1)
        clr.l   16(a1)
        move.b  d2,d0
        move.b  d3,d1
.draw   ext.w   d0
        ext.w   d1
        sub.w   d0,d1
        bmi     .next
        lea     line_masks,a1
        lea     (a1,d0.w*2),a1
        move.l  view_dirty,a2
        add.w   d0,a2
        lsl.w   #4,d0
        move.l  view_row,a0
        add.w   d0,a0
        lea     (a4,d0.w),a3
        lea     (a5,d0.w),a5
        movem.l a4/a6,-(sp)
        addq.w  #1,d1
        lsl.w   #4,d1
        lea     (a3,d1.w),a4            ; where the line ends on the page
        bra.s   .group
.gap    move.l  (a5)+,(a3)+
        move.l  (a5)+,(a3)+
        move.l  (a5)+,(a3)+
        move.l  (a5)+,(a3)+
        lea     16(a0),a0
        cmp.l   a3,a4
        beq     .drawn
.group  st      (a2)+                   ; from here on it fits into the cache
        move.w  (a1)+,d0
        beq.s   .gap
        move.w  d0,a6
        movem.l (a0)+,d0-d3
        EXCHANGE 4,d5,d0,d1
        EXCHANGE 4,d5,d2,d3
        EXCHANGE 8,#$00ff00ff,d0,d2
        EXCHANGE 8,#$00ff00ff,d1,d3
        EXCHANGE 1,d7,d0,d2
        EXCHANGE 1,d7,d1,d3
        HALVES  d2,d0
        HALVES  d3,d1
        EXCHANGE 2,d6,d2,d0
        EXCHANGE 2,d6,d3,d1
        move.w  a6,d4
        not.w   d4
        beq.s   .whole
        move.w  d4,d5                   ; the others stay as they are behind it
        swap    d5
        move.w  d4,d5
        move.l  (a5)+,d4
        eor.l   d1,d4
        and.l   d5,d4
        eor.l   d4,d1
        move.l  d1,(a3)+
        move.l  (a5)+,d4
        eor.l   d3,d4
        and.l   d5,d4
        eor.l   d4,d3
        move.l  d3,(a3)+
        move.l  (a5)+,d4
        eor.l   d0,d4
        and.l   d5,d4
        eor.l   d4,d0
        move.l  d0,(a3)+
        move.l  (a5)+,d4
        eor.l   d2,d4
        and.l   d5,d4
        eor.l   d4,d2
        move.l  d2,(a3)+
        move.l  #$0f0f0f0f,d5
        cmp.l   a3,a4
        bne     .group
        bra.s   .drawn
.whole  move.l  d1,(a3)+
        move.l  d3,(a3)+
        move.l  d0,(a3)+
        move.l  d2,(a3)+
        lea     16(a5),a5
        cmp.l   a3,a4
        bne     .group
.drawn  movem.l (sp)+,a4/a6
        move.l  a3,d0                   ; back to the beginning of the line
        sub.l   a4,d0
        sub.l   d0,a5
.next   lea     WIDTH(a4),a4
        lea     WIDTH(a5),a5
        add.l   #CHUNKY_W,view_row
        add.l   #WIDTH/16,view_dirty
        subq.w  #1,view_lines
        bne     .line
        movem.l (sp)+,d3-d7/a2-a6
        rts
