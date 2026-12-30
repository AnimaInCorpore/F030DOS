; Hand-written loops for whole pictures: the animations' decoder, the way into the video
; memory, fades.  Target: MC68030.  The video memory is a byte a pixel here (video.s).

; DOS: 0x22BDD in 0x22B8F, the head of the loop that copies a plane's rows of a picture.
; DS:BX every fourth byte of [bp+0xc] a row, to DI and on in the plane of the map mask AL;
; [bp-2] rows are left.  Those it cannot reach at once it leaves to the program; after the last one
; it goes on behind the loop, at 0x22BF6, where BX, CX and SI are set anew.
x_22bdd:
        movem.l d2-d4/a2,-(a7)
        moveq   #0,d3
        move.w  -12(a5),d3              ; bytes of a row
        cmp.w   #4,d3
        bcs     .none
        move.w  v_state,d6
        cmp.w   #8,d6
        bhi     .none
        moveq   #0,d2
        move.b  .plane(pc,d6.w),d2
        bmi     .none
        move.w  g_ds,d6
        swap    d6
        move.w  d1,d6
        jsr     near_run                ; a0 its first byte + 1, d7 bytes in one piece
        divu.w  d3,d7
        and.l   #$ffff,d7
        move.w  2(a5),d4
        cmp.w   d7,d4
        bls.s   .rows
        move.w  d7,d4
.rows   tst.w   d4
        beq     .none
        sub.w   d4,2(a5)                ; so many are done
        moveq   #0,d6
        move.w  d5,d6
        move.l  v_vram,a1
        lea     (a1,d6.l*4),a1
        add.l   d2,a1
        moveq   #3,d2
        add.w   d3,d2
        lsr.w   #2,d2                   ; bytes that go into the plane
        move.w  d4,d6
        mulu.w  d2,d6
        move.l  d6,-(a7)
        move.w  d5,-(a7)
        move.l  d6,d7
        beq.s   .free
        moveq   #0,d6
        move.w  d5,d6
        jsr     v_claim
        move.l  2(a7),d6
.free   add.w   d6,d5
        subq.w  #1,d4
.row    move.l  a0,a2
        move.w  d2,d6
        lsr.w   #3,d6
        bra.s   .in
.eight
.n      set     0
        rept    8
        move.b  -1-.n(a2),.n(a1)
.n      set     .n+4
        endr
        lea     -32(a2),a2
        lea     32(a1),a1
.in     dbra    d6,.eight
        moveq   #7,d6
        and.w   d2,d6
        bra.s   .in1
.one    move.b  -1(a2),(a1)
        subq.l  #4,a2
        addq.l  #4,a1
.in1    dbra    d6,.one
        sub.l   d3,a0
        add.w   d3,d1
        dbra    d4,.row
        moveq   #0,d6
        move.w  (a7)+,d6
        move.l  (a7)+,d7
        jsr     markrange
.none   movem.l (a7)+,d2-d4/a2
        tst.w   2(a5)
        bne.s   .goes_on
        addq.l  #4,a7
        jmp     L22bf6
.goes_on rts
.plane  dc.b    -1,0,1,-1,2,-1,-1,-1,3
        even

; DOS: 0x8A12, 0x8A44, 0x8A76 and 0x8AA8 in 0x89C2, the heads of the loops that copy a line's every fourth
; byte from DS:SI on, a page of the EMS, to DI and on in the plane of the map mask; CX counts.
; The program does the last one, and those behind the end of a page.
x_08a12:
x_08a44:
x_08a76:
x_08aa8:
        cmp.w   #3,d2
        bcs     .quick
        movem.l d0-d1,-(a7)
        move.w  v_state,d6
        cmp.w   #8,d6
        bhi     .none
        moveq   #0,d1
        move.b  .plane(pc,d6.w),d1
        bmi     .none
        move.w  g_ds,d6
        swap    d6
        move.w  d4,d6
        jsr     near_run                ; a0 the first byte + 1, d7 bytes in one piece
        addq.l  #3,d7
        lsr.l   #2,d7
        beq     .none
        moveq   #0,d0
        move.w  d2,d0
        subq.w  #1,d0
        cmp.l   d7,d0
        bls.s   .all
        move.l  d7,d0
.all    moveq   #0,d6
        move.w  d5,d6
        move.l  d6,d7
        add.l   d0,d7
        cmp.l   #$10000,d7
        bhi     .none
        move.l  d0,d7
        jsr     v_claim
        move.l  v_vram,a1
        lea     (a1,d6.l*4),a1
        add.l   d1,a1
        sub.w   d0,d2
        add.w   d0,d5
        move.w  d0,d1
        lsr.w   #3,d1
        bra.s   .in
.eight
.n      set     0
        rept    8
        move.b  -1-.n(a0),.n(a1)
.n      set     .n+4
        endr
        lea     -32(a0),a0
        lea     32(a1),a1
.in     dbra    d1,.eight
        moveq   #7,d1
        and.w   d0,d1
        bra.s   .in1
.one    move.b  -1(a0),(a1)
        subq.l  #4,a0
        addq.l  #4,a1
.in1    dbra    d1,.one
        lsl.w   #2,d0
        add.w   d0,d4
        jsr     markrange
.none   movem.l (a7)+,d0-d1
.quick  rts
.plane  dc.b    -1,0,1,-1,2,-1,-1,-1,3
        even

; DOS: 0x8AFB5 in 0x8AF10 and 0x8AEB6 in 0x8ADF3, the heads of the loops of a fade's step: for the
; 768 bytes of a palette, the sum in the words at [bp-0xa] goes up, or down, by the colour at [bp+6],
; and its DIth part goes to [bp-6].  SI counts.  The program does the last one.
x_8afb5:
        moveq   #0,d6
        bra.s   fade
x_8aeb6:
        moveq   #-1,d6
fade:   cmp.w   #$2ff,d4
        bcc     .quick
        movem.l d0-d3/a2-a3,-(a7)
        move.l  d6,-(a7)
        move.l  -6-2(a5),d6             ; the colours
        jsr     near_run
        cmp.l   #$600,d7
        bcs     .none
        move.l  a0,a1
        move.l  6-2(a5),d6              ; what is shown
        jsr     near_run
        cmp.l   #$600,d7
        bcs     .none
        move.l  a0,a3
        move.l  10-2(a5),d6             ; the sums
        jsr     near_run
        cmp.l   #$600,d7
        bcs     .none
        moveq   #0,d6
        move.w  d4,d6
        sub.l   d6,a1
        sub.l   d6,a3
        sub.l   d6,a0
        sub.l   d6,a0
        move.w  #$2ff-1,d3
        sub.w   d4,d3
        move.w  #$2ff,d4
        moveq   #0,d0
        moveq   #0,d1
        tst.l   (a7)
        bne.s   .down
.up     move.b  -(a1),d0
        move.w  -(a0),d1
        add.w   d0,d1
        move.w  d1,(a0)
        divu.w  d5,d1
        move.b  d1,-(a3)
        moveq   #0,d1
        dbra    d3,.up
        bra.s   .none
.down   move.b  -(a1),d0
        move.w  -(a0),d1
        sub.w   d0,d1
        move.w  d1,(a0)
        divu.w  d5,d1
        move.b  d1,-(a3)
        moveq   #0,d1
        dbra    d3,.down
.none   addq.l  #4,a7
        movem.l (a7)+,d0-d3/a2-a3
.quick  rts

; ---- the animations ------------------------------------------------------------------------
; DOS: cutscene record decoder 0x8160F(far record, x, y, w, h, left, top); record:
; analysis/functions/cutscene-intro.md.  It draws one record of an animation into the video memory:
; commands that fill, skip or copy pixels run over the rows of a picture 320 wide, of which only a
; part may be wanted.  The rows' addresses are the words at [0x21e8].
;
; a0 the next byte of the record + 1, a2 where the bytes in one piece end; a1 the next pixel;
; a3 the video memory; a6 v_map; d2 pixels the command still has, d3 what it does
        rsreset
CU_SRC  rs.l    1                       ; segment, offset where a0's piece began
CU_RUN  rs.l    1                       ; its length
CU_TAB  rs.l    1                       ; the first row's word + 1
CU_DG   rs.l    1                       ; DGROUP
CU_COL  rs.w    1                       ; [bp-6]    column
CU_LINE rs.w    1                       ; [bp-8]    row
CU_LASTC rs.w   1                       ; [bp-0xa]
CU_LASTL rs.w   1                       ; [bp-0xc]
CU_LEFT rs.w    1                       ; [bp+0x12]
CU_Y    rs.w    1                       ; [bp+0xc]
CU_BACK rs.w    1                       ; what a row's address is less at column 0
CU_KIND rs.w    1                       ; the last command that drew: what, its plane, its pixels
CU_PLANE rs.w   1
CU_MANY rs.w    1
CU_SIZE rs.w    0

; the next byte: to \1
NEXTB   macro
        cmp.l   a2,a0
        bne.s   .there\@
        bsr     cu_more
.there\@ move.b -(a0),\1
        endm

n_8160f:
        jsr     v_release
        movem.l d4-d5/a2-a6,-(a7)
        lea     -CU_SIZE(a7),a7
        move.l  a7,a5
        move.l  -4(a6),CU_SRC(a5)
        clr.l   CU_RUN(a5)
        sub.l   a0,a0
        sub.l   a2,a2
        move.l  a4,CU_DG(a5)
        move.w  -10(a6),d4              ; width and height, less left and top
        sub.w   -14(a6),d4
        move.w  -12(a6),d5
        sub.w   -16(a6),d5
        move.w  -14(a6),d0              ; left
        move.w  -16(a6),d1              ; top
        move.w  d0,CU_LEFT(a5)
        tst.w   d1
        bgt.s   .cut
        tst.w   d0
        bgt.s   .cut
        moveq   #0,d0
        moveq   #0,d1
.cut    move.w  d0,CU_COL(a5)
        move.w  d1,CU_LINE(a5)
        add.w   d1,d5
        subq.w  #1,d5
        move.w  d5,CU_LASTL(a5)
        move.w  d4,d5
        add.w   d0,d5
        subq.w  #1,d5
        move.w  d5,CU_LASTC(a5)
        move.w  #320,d5
        sub.w   d4,d5
        sub.w   -6(a6),d5               ; x
        ext.l   d5
        divs.w  #4,d5
        move.w  d5,CU_BACK(a5)
        move.w  -8(a6),CU_Y(a5)
        move.w  #-1,CU_KIND(a5)
        move.l  $7ffe-$21e8-2(a4),d6
        jsr     near_run
        move.l  a0,CU_TAB(a5)
        move.l  a2,a0
        moveq   #0,d6                   ; the first pixel
        move.w  CU_Y(a5),d6
        bsr     cu_row
        moveq   #0,d6
        move.w  d7,d6
        lsl.l   #2,d6
        moveq   #0,d7
        move.w  -6(a6),d7
        add.l   d7,d6
        move.l  v_vram,a3
        and.l   #$3ffff,d6
        lea     (a3,d6.l),a1
        move.l  v_map,a6
        moveq   #0,d2
        moveq   #0,d3

        tst.w   d1                      ; what comes before the part that is wanted
        bgt.s   .before
        tst.w   d0
        ble     .lines
.before muls.w  #320,d1
        add.w   d0,d1                   ; so many pixels, a word
        moveq   #0,d4
        bra.s   .before_in
.before_next
        bsr     cu_command
        beq     .end
        move.w  d4,d5
        add.w   d2,d5
        cmp.w   d1,d5
        bgt.s   .before_part
        bsr     cu_pass
        add.w   d2,d4
        moveq   #0,d2
        bra.s   .before_in
.before_part
        move.w  d1,d5
        sub.w   d4,d5
        add.w   d5,d4
        bsr     cu_pass_part
.before_in
        cmp.w   d1,d4
        blt     .before_next

.lines  move.w  CU_LINE(a5),d0
        cmp.w   CU_LASTL(a5),d0
        bgt     .end
        bra.s   .skip_in
.skip   bsr     cu_command              ; left of it
        beq     .end
        move.w  CU_COL(a5),d5
        add.w   d2,d5
        cmp.w   CU_LEFT(a5),d5
        bgt.s   .skip_part
        move.w  d5,CU_COL(a5)
        moveq   #0,d6
        move.w  d2,d6
        add.l   d6,a1
        bsr     cu_pass
        moveq   #0,d2
        bra.s   .skip_in
.skip_part
        move.w  CU_LEFT(a5),d5
        sub.w   CU_COL(a5),d5
        add.w   d5,CU_COL(a5)
        moveq   #0,d6
        move.w  d5,d6
        add.l   d6,a1
        bsr     cu_pass_part
.skip_in
        move.w  CU_COL(a5),d0
        cmp.w   CU_LEFT(a5),d0
        blt     .skip

        move.w  CU_LASTC(a5),d4
        sub.w   CU_COL(a5),d4
        bmi     .line_done
.draw   bsr     cu_command              ; d4 = columns left, less one
        beq     .end
        move.w  d2,d5                   ; as many as this command has, or as the row has
        subq.w  #1,d5
        cmp.w   d4,d5
        bgt.s   .part
        sub.w   d2,d4
        moveq   #0,d5
        move.w  d2,d5
        moveq   #0,d2
        cmp.w   #1,d3
        beq.s   .over
        bcs.s   .fill
        bsr     cu_copy
        tst.w   d4
        bpl     .draw
        bra.s   .row_end
.over   add.l   d5,a1
        tst.w   d4
        bpl     .draw
        bra.s   .row_end
.fill   NEXTB   d0
        bsr     cu_fill
        tst.w   d4
        bpl     .draw
        bra.s   .row_end
.part   moveq   #1,d5
        add.w   d4,d5
        sub.w   d5,d2
        moveq   #-1,d4
        cmp.w   #1,d3
        beq.s   .over
        bhi.s   .part_copy
        NEXTB   d0
        addq.l  #1,a0                   ; the rest of the command needs it again
        bsr     cu_fill
        bra.s   .row_end
.part_copy
        bsr     cu_copy
.row_end
        move.w  CU_LASTC(a5),d0
        sub.w   d4,d0
        move.w  d0,CU_COL(a5)
.line_done
        addq.w  #1,CU_LINE(a5)
        sub.w   #320,CU_COL(a5)
        subq.w  #1,CU_Y(a5)
        moveq   #0,d6
        move.w  CU_Y(a5),d6
        bsr     cu_row
        sub.w   CU_BACK(a5),d7
        move.l  a1,d6
        sub.l   a3,d6
        moveq   #3,d5
        and.w   d5,d6                   ; the plane goes on
        moveq   #0,d5
        move.w  d7,d5
        lsl.l   #2,d5
        or.w    d6,d5
        lea     (a3,d5.l),a1
        bra     .lines

.end    move.w  CU_KIND(a5),d0          ; the map mask as the program leaves it
        bmi.s   .state
        move.l  CU_DG(a5),a4
        move.w  CU_PLANE(a5),d1
        cmp.w   #2,d0
        beq.s   .copied
        add.w   CU_MANY(a5),d1
        moveq   #8,d7
        subq.w  #1,d1                   ; the last pixel
        bmi.s   .mask
        moveq   #3,d6
        and.w   d1,d6
        lsr.w   #2,d1
        moveq   #15,d7
        cmp.w   #1,d1
        bhi.s   .mask
        neg.w   d6
        move.b  $7fff-$10ec(a4,d6.w),d7
        tst.w   d1
        bne.s   .mask
        move.w  CU_PLANE(a5),d6
        neg.w   d6
        and.b   $7fff-$10e8(a4,d6.w),d7
        bra.s   .mask
.copied addq.w  #3,d1
        and.w   #3,d1
        moveq   #0,d7
        bset    d1,d7
.mask   jsr     vga_mask
.state  lea     CU_SIZE(a7),a7
        movem.l (a7)+,d4-d5/a2-a6
        rts

; d6 = row (a word) -> d7 = its word in the table.  Changes d6
cu_row: add.w   d6,d6
        neg.l   d6
        add.l   CU_TAB(a5),d6
        exg     a0,d6
        move.w  -2(a0),d7
        exg     a0,d6
        rts

; the record goes on in another piece of memory.  Keeps all but a0 a2
cu_more:
        movem.l d6-d7,-(a7)
        move.l  CU_SRC(a5),d6
        move.l  CU_RUN(a5),d7
        add.w   d7,d6
        move.l  d6,CU_SRC(a5)
        jsr     near_run
        move.l  d7,CU_RUN(a5)
        move.l  a0,a2
        sub.l   d7,a2
        movem.l (a7)+,d6-d7
        rts

; if the last one is done, the next command: d2, d3.  0 (and Z): the record ends
cu_command:
        tst.w   d2
        bne.s   .same
        NEXTB   d2
        tst.b   d2
        beq.s   .fill
        bmi.s   .other
        moveq   #2,d3                   ; 01 to 7F: so many to be copied
.same   rts
.fill   moveq   #0,d3                   ; 00 n: the byte behind it n times
        NEXTB   d2
        moveq   #1,d6
        rts
.other  and.w   #$7f,d2
        beq.s   .long
        moveq   #1,d3                   ; 81 to FF: so many to be left alone
        rts
.long   NEXTB   d2                      ; 80 and a word
        move.w  d2,d3
        NEXTB   d2
        lsl.w   #8,d2
        move.b  d3,d2
        tst.w   d2
        bmi.s   .high
        moveq   #1,d3                   ; Z: 0, the end
        tst.w   d2
        rts
.high   btst    #14,d2
        bne.s   .long_fill
        moveq   #2,d3
        and.w   #$7fff,d2
        moveq   #1,d6
        rts
.long_fill
        moveq   #0,d3
        and.w   #$3fff,d2
        moveq   #1,d6
        rts

; the bytes of a command that is not drawn: of d2 pixels, or of the first d5, d2 less those
cu_pass:
        cmp.w   #1,d3
        beq.s   .none
        bcs.s   .one
        move.w  d2,d5
        bra.s   cu_skip
.one    moveq   #1,d5
        bra.s   cu_skip
.none   rts
cu_pass_part:
        sub.w   d5,d2
        cmp.w   #2,d3
        beq.s   cu_skip
        rts
; d5.w bytes of the record are passed over
cu_skip:
        moveq   #0,d6
        move.w  d5,d6
.next   beq.s   .done
        cmp.l   a2,a0
        bne.s   .there
        bsr     cu_more
.there  move.l  a0,d7
        sub.l   a2,d7
        cmp.l   d6,d7
        bls.s   .some
        move.l  d6,d7
.some   sub.l   d7,a0
        sub.l   d7,d6
        bra.s   .next
.done   rts

; what the last command was, for the map mask; d5 pixels from a1
WASIT   macro
        move.w  d3,CU_KIND(a5)
        move.l  a1,d7
        sub.l   a3,d7
        and.w   #3,d7
        move.w  d7,CU_PLANE(a5)
        move.w  d5,CU_MANY(a5)
        endm

; d5 bytes d0 from a1 on.  DOS: 0x81A44, 0x81D65
cu_fill:
        WASIT
        move.l  a1,d7
        move.w  d5,d6
        beq     cu_strange
        move.b  d0,d6
        lsl.w   #8,d6
        move.b  d0,d6
        move.w  d6,d0
        swap    d0
        move.w  d6,d0
        move.w  a1,d6
        lsr.w   #1,d6
        bcc.s   .even
        move.b  d0,(a1)+
        subq.w  #1,d5
.even   move.w  d5,d6
        lsr.w   #4,d6
        bra.s   .in
.long   move.l  d0,(a1)+
        move.l  d0,(a1)+
        move.l  d0,(a1)+
        move.l  d0,(a1)+
.in     dbra    d6,.long
        and.w   #15,d5
        bra.s   .in1
.one    move.b  d0,(a1)+
.in1    dbra    d5,.one
; note the blocks of the pixels from d7 to a1
cu_mark:
        sub.l   a3,d7
        lsr.l   #5,d7
        move.l  a1,d6
        subq.l  #1,d6
        sub.l   a3,d6
        lsr.l   #5,d6
        sub.w   d7,d6
        exg     a2,d7
        add.l   a6,a2
.mark   st      (a2)+
        dbra    d6,.mark
        st      v_new
        move.l  d7,a2
        rts
; none at all: DOS's two masks meet in plane 3 when it begins in 0
cu_strange:
        moveq   #3,d6
        and.w   d7,d6
        bne.s   .none
        move.b  d0,3(a1)
        addq.l  #4,a1
        bsr.s   cu_mark
        subq.l  #4,a1
.none   rts

; d5 bytes of the record from a1 on.  DOS: 0x81B66, 0x81E8E
cu_copy:
        WASIT
        move.l  a1,-(a7)
.next   tst.w   d5
        beq.s   .done
        cmp.l   a2,a0
        bne.s   .there
        bsr     cu_more
.there  move.l  a0,d6
        sub.l   a2,d6
        cmp.l   d5,d6
        bls.s   .some
        move.l  d5,d6
.some   sub.w   d6,d5
        cmp.w   #8,d6
        bcs.s   .in1
        move.w  a1,d7
        lsr.w   #1,d7
        bcc.s   .even
        move.b  -(a0),(a1)+
        subq.w  #1,d6
.even   move.w  d6,d7
        lsr.w   #2,d7
        bra.s   .in
.long   move.l  -(a0),d0
        ror.w   #8,d0
        swap    d0
        ror.w   #8,d0
        move.l  d0,(a1)+
.in     dbra    d7,.long
        and.w   #3,d6
        bra.s   .in1
.one    move.b  -(a0),(a1)+
.in1    dbra    d6,.one
        bra.s   .next
.done   move.l  (a7)+,d7
        cmp.l   a1,d7
        bne     cu_mark
        rts
