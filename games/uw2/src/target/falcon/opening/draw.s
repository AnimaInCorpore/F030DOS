; Drawing into the video memory.  Target: MC68030; record: opening.md#video

; DOS: vga_set_clip_window 0x8111 (0x6837, 0x6294, 0x6249); record: opening.md#video
; d0 = left, d1 = top, d2 = right, d3 = bottom
clip_full:
        movem.l d3,-(sp)
        moveq   #0,d0
        move.w  #$c7,d1
        move.w  #$13f,d2
        moveq   #0,d3
        bsr.s   set_clip
        movem.l (sp)+,d3
        rts
set_clip:
        TAP     27,d0,d1,d2,d3
        movem.l d4-d5/a3,-(sp)
        lea     row,a3
        move.w  clip_top,d4
        move.w  (a3,d4.w*2),d5
        sub.w   stride,d5
        cmp.w   #199,d4
        bge.s   .under
        move.w  d5,2(a3,d4.w*2)
.under  move.w  clip_bottom,d4
        move.w  (a3,d4.w*2),d5
        add.w   stride,d5
        move.w  d5,-2(a3,d4.w*2)
        move.w  d0,clip_left
        move.w  d1,clip_top
        move.w  d2,clip_right
        move.w  d3,clip_bottom
        cmp.w   #199,d1
        bge.s   .below
        move.w  #SPARE,2(a3,d1.w*2)
.below  move.w  #SPARE,-2(a3,d3.w*2)
        movem.l (sp)+,d4-d5/a3
        rts

; DOS: 0x63D3; record: opening.md#video
; `fill` into d1 pixels of line d2 from x = d0 on.  Keeps d0-d2.
span:
        movem.l d0-d5/a0-a1/a3,-(sp)
        ext.l   d0
        ext.l   d1
        moveq   #0,d3
        lea     row,a0
        move.w  (a0,d2.w*2),d3
        lsl.l   #2,d3
        add.l   d0,d3                   ; the first pixel
        move.b  fill,d4
        move.b  d4,d5
        lsl.w   #8,d4
        move.b  d5,d4
        move.w  d4,d5
        swap    d4
        move.w  d5,d4
        move.l  vram,a0
        add.l   d3,a0
        move.w  d1,d5
        or.w    d3,d5
        and.w   #31,d5
        beq.s   .blocks
        move.l  d1,d5
        lsr.w   #2,d5
        bra.s   .longs
.long   move.l  d4,(a0)+
.longs  dbra    d5,.long
        moveq   #3,d5
        and.w   d1,d5
        bra.s   .bytes
.byte   move.b  d4,(a0)+
.bytes  dbra    d5,.byte
        move.l  d3,d0
        bsr     mark
        bra     .done
; Whole blocks: their planes are known, eight words of all zeros or ones.
.blocks addq.w  #1,band_age
        move.l  mirror,a1
        add.l   d3,a1
        lea     map,a3
        move.l  d3,d5
        lsr.l   #5,d5
        add.l   d5,a3
        lsr.w   #5,d1
        subq.w  #1,d1
        lea     planes,a2
        moveq   #3,d5
.pair   lsr.b   #1,d4                   ; two planes a long
        subx.w  d0,d0
        swap    d0
        lsr.b   #1,d4
        subx.w  d0,d0
        move.l  d0,(a2)+
        dbra    d5,.pair
        move.b  fill,d4
        lsl.w   #8,d4
        move.b  fill,d4
        move.w  d4,d5
        swap    d4
        move.w  d5,d4
.block  rept    8
        move.l  d4,(a0)+
        endr
        lea     planes,a2
        movem.l (a2),d0/d2-d3/d5
        move.l  d0,(a1)+
        move.l  d2,(a1)+
        move.l  d3,(a1)+
        move.l  d5,(a1)+
        move.l  d0,(a1)+
        move.l  d2,(a1)+
        move.l  d3,(a1)+
        move.l  d5,(a1)+
        move.b  #2,(a3)+
        dbra    d1,.block
        tst.b   composed
        beq.s   .done
        st      view_new
.done   movem.l (sp)+,d0-d5/a0-a1/a3
        rts

; DOS: 0x838C (0x6A7E); record: opening.md#video
; d0 = x0, d1 = y0, d2 = x1, d3 = y1
rect_unclipped:
        TAP     25,d0,d1,d2,d3
        cmp.w   d1,d3
        ble.s   .lines
        exg     d1,d3
.lines  sub.w   d3,d1                   ; lines but one
        exg     d1,d2
        sub.w   d0,d1
        addq.w  #1,d1                   ; pixels
        exg     d2,d3
        add.w   d3,d2                   ; the upper line
.line   bsr     span
        subq.w  #1,d2
        dbra    d3,.line
        rts

; DOS: gfx_clipped_rect 0x8342 (0x6A0E, 0x6A7E); record: opening.md#video
rect:
        TAP     24,d0,d1,d2,d3
        cmp.w   d1,d3
        ble.s   .left
        exg     d1,d3
.left   cmp.w   clip_left,d0
        bge.s   .right
        move.w  clip_left,d0
.right  cmp.w   clip_right,d2
        ble.s   .top
        move.w  clip_right,d2
.top    cmp.w   clip_top,d1
        ble.s   .bottom
        move.w  clip_top,d1
.bottom cmp.w   clip_bottom,d3
        bge.s   .in
        move.w  clip_bottom,d3
.in     cmp.w   d0,d2
        blt.s   .out
        sub.w   d3,d1
        bmi.s   .out
        exg     d1,d2
        sub.w   d0,d1
        addq.w  #1,d1
        exg     d2,d3
        add.w   d3,d2
.line   bsr     span
        subq.w  #1,d2
        dbra    d3,.line
.out    rts

; DOS: gfx_reset_clip_fullscreen 0x8ACC2; record: opening.md#video
reset_clip:
        bsr     cursor_hide
        bsr     clip_full
        clr.b   fill
        moveq   #0,d0
        move.w  #WIDTH,d1
        move.w  #199,d2
.line   bsr     span
        subq.w  #1,d2
        bpl.s   .line
        bra     cursor_show

; DOS: vga_blit_bitmap 0x8612 (0x5824, 0x58E6); record: opening.md#video
; d0 = x, d1 = y, a0 = picture, d2 = h, d3 = w, d4 = skipx, d5 = skipy
; Keeps everything.
blit:
        movem.l d0-d7/a0-a4,-(sp)
        TAP     17,d0,d1,,,d2,d3,d4,d5
        move.w  d3,d6                   ; a line of the picture
        sub.w   d4,d3
        sub.w   d5,d2
        tst.b   clip_blits
        beq.s   .draw
        move.w  d0,d7
        add.w   d3,d7
        subq.w  #1,d7
        cmp.w   clip_left,d7
        blt     .out
        move.w  clip_left,d7
        sub.w   d0,d7
        ble.s   .right
        add.w   d7,d0
        sub.w   d7,d3
        add.w   d7,d4
.right  move.w  clip_right,d7
        sub.w   d0,d7
        blt     .out
        addq.w  #1,d7
        cmp.w   d7,d3
        ble.s   .top
        move.w  d7,d3
.top    move.w  d1,d7
        sub.w   d2,d7
        addq.w  #1,d7
        cmp.w   clip_top,d7
        bgt     .out
        move.w  clip_top,d7
        sub.w   d1,d7
        bge.s   .bottom
        sub.w   d7,d5
        add.w   d7,d2
        add.w   d7,d1
.bottom move.w  d1,d7
        sub.w   clip_bottom,d7
        ble     .out
        cmp.w   d7,d2
        ble.s   .draw
        move.w  d7,d2
.draw   muls.w  d6,d5
        add.l   d5,a0
        add.w   d4,a0
        lea     row,a1
        lea     2(a1,d1.w*2),a1         ; lines from here downwards
        move.l  vram,a3
        ext.l   d0
        move.l  d0,d7
        subq.w  #1,d2
        bmi.s   .out
        tst.w   d3
        ble.s   .out
.line   moveq   #0,d0
        move.w  -(a1),d0
        lsl.l   #2,d0
        add.l   d7,d0
        lea     (a3,d0.l),a4
        moveq   #0,d1
        move.w  d3,d1
        bsr     mark
        move.l  a0,a2
        tst.b   transparent
        bne.s   .seen
        move.w  d3,d4
        lsr.w   #2,d4
        bra.s   .longs
.long   move.l  (a2)+,(a4)+
.longs  dbra    d4,.long
        moveq   #3,d4
        and.w   d3,d4
        bra.s   .bytes
.byte   move.b  (a2)+,(a4)+
.bytes  dbra    d4,.byte
        bra.s   .next
.seen   move.w  d3,d4
        subq.w  #1,d4
.pixel  move.b  (a2)+,d5
        beq.s   .clear
        move.b  d5,(a4)
.clear  addq.l  #1,a4
        dbra    d4,.pixel
.next   add.w   d6,a0
        dbra    d2,.line
.out    movem.l (sp)+,d0-d7/a0-a4
        rts

; DOS: 0x8160F for a full window; record: opening.md#player
; a0 = the coded lines, d0 = x, d1 = y, d2 = lines
delta_draw:
        TAP     16,,,d0,d1,#WIDTH,d2,#0,#0
        movem.l d3-d7/a3-a6,-(sp)
        lea     row,a2
        lea     2(a2,d1.w*2),a2         ; the next line's address is before it
        move.l  vram,a5
        lea     map,a4
        mulu.w  #WIDTH,d2
        move.l  d2,d5                   ; pixels still to come
        ext.l   d0
        move.l  d0,d6                   ; x
        moveq   #0,d0
        move.w  -(a2),d0
        lsl.l   #2,d0
        add.l   d6,d0
        lea     (a5,d0.l),a1
        lsr.l   #5,d0
        cmp.w   dirty_first,d0
        bhs.s   .begin
        move.w  d0,dirty_first
.begin  move.w  #WIDTH,d7               ; pixels left of this line
.op     tst.l   d5
        ble     .end
        moveq   #0,d0
        move.b  (a0)+,d0
        beq     .run_byte
        bpl     .literal
        and.w   #$7f,d0
        bne.s   .skip
        move.w  (a0)+,d0
        rol.w   #8,d0
        tst.w   d0
        beq     .end
        bpl.s   .skip
        bclr    #15,d0
        bclr    #14,d0
        bne     .run
        bra     .literal

.skip   ext.l   d0
        sub.l   d0,d5
.skip1  cmp.w   d7,d0
        blt.s   .skip2
        sub.w   d7,d0
        bsr.s   .line
        bra.s   .skip1
.skip2  sub.w   d0,d7
        add.w   d0,a1
        bra.s   .op

; The next line.
.line   moveq   #0,d1
        move.w  -(a2),d1
        lsl.l   #2,d1
        add.l   d6,d1
        lea     (a5,d1.l),a1
        move.w  #WIDTH,d7
        lsr.l   #5,d1
        cmp.w   dirty_first,d1          ; under a split the addresses begin again
        bhs.s   .after
        move.w  d1,dirty_first
.after  rts

; Note d2.w > 0 pixels at a1.
.touch  move.l  a1,d3
        sub.l   a5,d3
        moveq   #0,d4
        move.w  d2,d4
        add.l   d3,d4
        subq.l  #1,d4
        lsr.l   #5,d3
        lsr.l   #5,d4
        cmp.w   dirty_last,d4
        bls.s   .known
        move.w  d4,dirty_last
.known  lea     (a4,d3.l),a3
        sub.w   d3,d4
.block  move.b  #3,(a3)+
        dbra    d4,.block
        rts

.run_byte
        move.b  (a0)+,d0
.run    move.b  (a0)+,d1
        move.w  d1,d2
        lsl.w   #8,d1
        move.b  d2,d1
        move.w  d1,d2
        swap    d1
        move.w  d2,d1
        move.l  d1,a6
.run1   tst.w   d0
        beq     .op
        moveq   #0,d2
        move.w  d0,d2
        cmp.w   d7,d2
        ble.s   .run2
        move.w  d7,d2
.run2   sub.w   d2,d0
        sub.w   d2,d7
        sub.l   d2,d5
        bsr.s   .touch
        move.l  a6,d1
        move.w  d2,d3
        lsr.w   #2,d3
        bra.s   .run4
.run3   move.l  d1,(a1)+
.run4   dbra    d3,.run3
        moveq   #3,d3
        and.w   d2,d3
        bra.s   .run6
.run5   move.b  d1,(a1)+
.run6   dbra    d3,.run5
        tst.w   d7
        bne.s   .run1
        tst.l   d5
        ble.s   .end
        bsr     .line
        bra.s   .run1

.literal
        tst.w   d0
        beq     .op
        moveq   #0,d2
        move.w  d0,d2
        cmp.w   d7,d2
        ble.s   .lit2
        move.w  d7,d2
.lit2   sub.w   d2,d0
        sub.w   d2,d7
        sub.l   d2,d5
        bsr     .touch
        move.w  d2,d3
        lsr.w   #2,d3
        bra.s   .lit4
.lit3   move.l  (a0)+,(a1)+
.lit4   dbra    d3,.lit3
        moveq   #3,d3
        and.w   d2,d3
        bra.s   .lit6
.lit5   move.b  (a0)+,(a1)+
.lit6   dbra    d3,.lit5
        tst.w   d7
        bne.s   .literal
        tst.l   d5
        ble.s   .end
        bsr     .line
        bra.s   .literal

.end    st      dirty
        movem.l (sp)+,d3-d7/a3-a6
        rts
