; The VGA in mode X as the game uses it.  Target: MC68030; record: opening.md#video
;
; `vram` holds the game's video memory, a byte a pixel, a pixel's place being
; 4 * address + plane.  `mirror` holds the same in the Falcon's eight planes at
; the same offset, sixteen pixels in sixteen bytes; `map` has a byte for every
; 32 pixels: bit 0, the mirror is not up to date; bit 1, written since the two
; pages were last made alike.

; DOS: gfx_build_row_table 0x617C; record: opening.md#video
; d0 = address, d1 = first line, d2 = last line
build_rows:
        lea     row,a0
        lea     2(a0,d1.w*2),a0
        sub.w   d2,d1
        move.w  stride,d2
.line   move.w  d0,-(a0)
        add.w   d2,d0
        dbra    d1,.line
        rts

; DOS: vga_flip_row_table 0x7D36 (0x6111); record: opening.md#video
flip_rows:
        lea     row,a0
        lea     other,a1
        move.w  #HEIGHT/2-1,d0
.copy   move.l  (a0)+,(a1)+
        dbra    d0,.copy
        move.w  #PAGE2,d0
        sub.w   row+199*2,d0
        move.w  #199,d1
        moveq   #0,d2
        bra     build_rows

; DOS: page_show 0x7CFA (0x610E); record: opening.md#video
page_show:
        TAP     5
        move.w  row+199*2,vga_start
        st      view_new
        bra     flip_rows

page_flip:
        TAP     6
        bra     flip_rows

; DOS: page_copy 0x81A7 (0x68CD); record: opening.md#video
; Only the blocks that were written since the pages were alike differ.  The
; opening copies pages only while the two whole pages are in use.
page_copy:
        TAP     26
        tst.b   dirty
        beq.s   .clean
        bsr     flush
.clean  movem.l d3-d7/a3-a6,-(sp)
        moveq   #0,d0
        move.w  other+199*2,d0
        lsl.l   #2,d0
        moveq   #0,d1
        move.w  row+199*2,d1
        lsl.l   #2,d1
        move.l  vram,a0
        add.l   d0,a0                   ; from
        move.l  vram,a1
        add.l   d1,a1                   ; to
        move.l  mirror,d2
        sub.l   vram,d2                 ; from a pixel to its planes
        lea     map,a3
        lea     PAGE2_BLOCK(a3),a4
        move.w  #PAGE_BLOCKS/4-1,d3
.four   move.l  (a3),d0
        or.l    (a4),d0
        beq.s   .same
        clr.l   (a3)
        clr.l   (a4)
        moveq   #3,d1
.block  rol.l   #8,d0
        tst.b   d0
        beq.s   .next
        movem.l (a0),d4-d7/a2/a5-a6
        movem.l d4-d7/a2/a5-a6,(a1)
        move.l  28(a0),28(a1)
        lea     (a0,d2.l),a5
        lea     (a1,d2.l),a6
        rept    8
        move.l  (a5)+,(a6)+
        endr
.next   lea     32(a0),a0
        lea     32(a1),a1
        dbra    d1,.block
        addq.l  #4,a3
        addq.l  #4,a4
        dbra    d3,.four
        bra.s   .done
.same   lea     128(a0),a0
        lea     128(a1),a1
        addq.l  #4,a3
        addq.l  #4,a4
        dbra    d3,.four
.done   movem.l (sp)+,d3-d7/a3-a6
        rts

; DOS: split 0x808A (0x5FC7); record: opening.md#video
; d0 = width, d1 = height, d2 = line or -1
split:
        TAP     8,d0,d1,d2
        movem.l d3-d4,-(sp)
        lsr.w   #2,d0
        move.w  d0,stride
        move.w  d1,virtual_height
        move.w  d2,split_line
        addq.w  #1,band_age
        move.w  d2,d3
        bge.s   .split
        moveq   #0,d3
        moveq   #0,d4
        move.w  #$3ff,vga_compare
        bra.s   .wait
.split  mulu.w  d3,d0
        move.w  d0,d4
        move.w  #199,d1
        sub.w   d3,d1
        add.w   d1,d1
        subq.w  #1,d1
        move.w  d1,vga_compare
.wait   move.w  stride,vga_stride
        bsr     wait_retrace
        move.w  d4,vga_start
        st      view_new
        move.w  d4,d0
        beq.s   .whole
        add.w   stride,d0
        move.w  #199,d1
        move.w  d3,d2
        bsr     build_rows
        moveq   #0,d0
        move.w  d3,d1
        subq.w  #1,d1
        moveq   #0,d2
        bsr     build_rows
        bra.s   .done
.whole  move.w  #199,d1
        move.w  d3,d2
        bsr     build_rows
.done   movem.l (sp)+,d3-d4
        rts

; DOS: pan 0x80CF (0x605D); record: opening.md#video
; d0 = x, d1 = y
pan:
        TAP     7,d0,d1
        movem.l d3-d5,-(sp)
        move.w  d0,d5
        move.w  virtual_height,d3
        sub.w   d1,d3
        subq.w  #1,d3
        move.w  split_line,d4
        bmi.s   .high
        add.w   d4,d3
.high   mulu.w  stride,d3
        lsr.w   #2,d0
        add.w   d0,d3
        tst.w   d4
        bmi.s   .whole
        add.w   stride,d3
        move.w  d3,d0
        move.w  #199,d1
        move.w  d4,d2
        addq.w  #1,d2
        bsr     build_rows
        moveq   #0,d0
        move.w  d4,d1
        moveq   #0,d2
        bsr     build_rows
        bra.s   .wait
.whole  move.w  d3,d0
        move.w  #199,d1
        moveq   #0,d2
        bsr     build_rows
.wait   bsr     wait_retrace
        bsr     wait_retrace
        move.w  d3,vga_start
        and.w   #3,d5
        move.w  d5,vga_shift
        st      view_new
        movem.l (sp)+,d3-d5
        rts

SPENT_MOST      equ     8               ; ticks: two retraces

; Target artefact: show what the VGA would show.  A whole page is shown where
; it lies in the mirror; a split or panned picture is put together by the
; blitter.  Called wherever the game polls or changes colours.
update:
        move.b  dirty,d0
        or.b    view_new,d0
        bne.s   .work
        clr.l   spent
        rts
.work   move.l  ticks,-(sp)
        bsr.s   .show
        move.l  ticks,d0
        sub.l   (sp)+,d0
        add.l   spent,d0
        moveq   #SPENT_MOST,d1
        cmp.l   d1,d0
        ble.s   .spent
        move.l  d1,d0
.spent  move.l  d0,spent
        rts
.show   tst.b   dirty
        beq.s   .view
        bsr     flush
        tst.b   composed
        beq.s   .view
        st      view_new
.view   tst.b   view_new
        beq.s   .done
        cmp.w   #$3ff,vga_compare
        bne.s   .compose
        cmp.w   #WIDTH/4,vga_stride
        bne.s   .compose
        moveq   #0,d0
        move.w  vga_start,d0
        lsl.l   #2,d0
        add.w   vga_shift,d0
        move.w  d0,d1
        and.w   #15,d1
        bne.s   .compose
        add.l   mirror,d0
        sf      composed
        sf      view_new
        move.l  d0,base
        st      base_new
.done   rts
.compose
        tst.b   base_new                ; the last one is not on the screen yet
        bne.s   .done
        st      composed
        sf      view_new
        movem.l d3-d7/a3-a6,-(sp)
        moveq   #0,d0
        move.w  page,d0
        addq.w  #1,d0
        cmp.w   #3,d0
        bne.s   .page
        moveq   #0,d0
.page   move.w  d0,page
        mulu.w  #SHOWN/16,d0
        lsl.l   #4,d0
        add.l   pages,d0
        move.l  d0,a4                   ; to
        move.w  vga_compare,d6
        lsr.w   #1,d6
        addq.w  #1,d6                   ; lines above the split
        cmp.w   #HEIGHT,d6
        blt.s   .above
        move.w  #HEIGHT,d6
        addq.w  #1,band_age             ; and what the page had there is gone
.above  moveq   #0,d0
        move.w  vga_start,d0
        lsl.l   #2,d0
        add.w   vga_shift,d0
        moveq   #15,d1
        and.w   d0,d1
        sub.w   d1,d0
        move.l  mirror,a0
        add.l   d0,a0
        move.l  a4,a1
        move.w  d6,d0
        move.w  d6,-(sp)
        bsr.s   window
        move.w  (sp)+,d6
        move.w  #HEIGHT,d0
        sub.w   d6,d0
        beq.s   .shown
        move.w  d0,d1                   ; the lines under the split change seldom
        mulu.w  #WIDTH/32,d1
        cmp.w   band_blocks,d1
        beq.s   .band
        move.w  d1,band_blocks
        addq.w  #1,band_age
.band   lea     page_ages,a0
        move.w  page,d1
        add.w   d1,d1
        add.w   d1,a0
        move.w  band_age,d1
        cmp.w   (a0),d1
        beq.s   .shown
        move.w  d1,(a0)
        move.l  mirror,a0
        move.w  d6,d1
        mulu.w  #WIDTH,d1
        lea     (a4,d1.l),a1
        moveq   #0,d1
        bsr.s   window
.shown  move.l  a4,base
        st      base_new
        movem.l (sp)+,d3-d7/a3-a6
        rts

; Target artefact: d0 lines of 320 pixels from a0, less d1 pixels, to a1.
window:
        tst.w   d1
        beq     copy_lines
        lea     BLITTER.w,a2
        move.w  vga_stride,d2
        lsl.w   #2,d2
        move.w  #16,$20(a2)
        move.w  #16,$2e(a2)
        move.w  #WIDTH-19*16,$30(a2)
        moveq   #-1,d3
        move.l  d3,$28(a2)
        move.w  d3,$2c(a2)
        move.w  #$0203,$3a(a2)          ; the source alone
        moveq   #16,d3
        sub.w   d1,d3
        or.b    #$80,d3                 ; one word more of every line, first
        sub.w   #WIDTH,d2
        move.w  d2,$22(a2)
        moveq   #7,d4
.plane  move.l  a0,$24(a2)
        move.l  a1,$32(a2)
        move.w  d0,d5
.part   moveq   #40,d2                  ; not long: the keyboard waits
        cmp.w   d2,d5
        bge.s   .lines
        move.w  d5,d2
.lines  move.w  #WIDTH/16,$36(a2)
        move.w  d2,$38(a2)
        move.b  d3,$3d(a2)
        move.b  #$c0,$3c(a2)
        nop
.busy   tst.b   $3c(a2)
        bmi.s   .busy
        sub.w   d2,d5
        bne.s   .part
        addq.l  #2,a0
        addq.l  #2,a1
        dbra    d4,.plane
        rts

; Target artefact: the same without a shift, where the processor is faster
; than the blitter.  Changes d0-d7/a0-a3/a5-a6.
copy_lines:
        move.w  vga_stride,d1
        lsl.w   #2,d1
        sub.w   #WIDTH,d1
        move.w  d1,stride_rest
        subq.w  #1,d0
        move.w  d0,lines_left
.line
AT      set     0
        rept    7
        movem.l (a0)+,d0-d7/a2-a3/a5
        movem.l d0-d7/a2-a3/a5,AT(a1)
AT      set     AT+44
        endr
        movem.l (a0)+,d0-d2
        movem.l d0-d2,AT(a1)
        add.w   stride_rest,a0
        lea     WIDTH(a1),a1
        subq.w  #1,lines_left
        bpl.s   .line
        rts

; Target artefact: note that d1.l > 0 pixels from d0.l on were written.
; Changes d0-d1/a2 only.
mark:
        add.l   d0,d1
        subq.l  #1,d1
        lsr.l   #5,d0
        lsr.l   #5,d1
        cmp.w   dirty_first,d0
        bhs.s   .last
        move.w  d0,dirty_first
.last   cmp.w   dirty_last,d1
        bls.s   .set
        move.w  d1,dirty_last
.set    lea     map,a2
        add.l   d0,a2
        sub.w   d0,d1
.block  move.b  #3,(a2)+
        dbra    d1,.block
        st      dirty
        rts

; Target artefact: bring the mirror up to date: sixteen pixels a byte each to
; eight words, by exchanging bits between four registers.
        macro   EXCHANGE                ; shift, mask, x, y: x's low bits, y's high ones
        move.l  \4,d4
        lsr.l   #\1,d4
        eor.l   \3,d4
        and.l   \2,d4
        eor.l   d4,\3
        lsl.l   #\1,d4
        eor.l   d4,\4
        endm

        macro   HALVES                  ; x's low word, y's high one
        swap    \2
        move.w  \1,d4
        move.w  \2,\1
        move.w  d4,\2
        swap    \2
        endm

flush:
        movem.l d0-d7/a0-a6,-(sp)
        sf      dirty
        moveq   #0,d0
        move.w  dirty_first,d0
        cmp.w   band_blocks,d0
        bhs.s   .above
        addq.w  #1,band_age
.above  moveq   #0,d1
        move.w  dirty_last,d1
        move.w  #-1,dirty_first
        clr.w   dirty_last
        and.w   #$fffc,d0
        lea     map,a6
        lea     (a6,d1.l),a5            ; the last block
        add.l   d0,a6
        lsl.l   #5,d0
        move.l  vram,a0
        add.l   d0,a0
        move.l  mirror,a1
        add.l   d0,a1
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
.four   move.l  (a6)+,d0
        and.l   #$01010101,d0
        bne.s   .some
        lea     128(a0),a0
        lea     128(a1),a1
        cmp.l   a5,a6
        bls.s   .four
        bra     .done
.some   eor.l   d0,-4(a6)
        moveq   #3,d1
.block  move.w  d1,a4
        lsl.l   #8,d0
        bcc.s   .skip
        move.l  d0,a3
        bsr.s   .sixteen
        bsr.s   .sixteen
        move.l  a3,d0
        bra.s   .next
.skip   lea     32(a0),a0
        lea     32(a1),a1
.next   move.w  a4,d1
        dbra    d1,.block
        cmp.l   a5,a6
        bls.s   .four
.done   movem.l (sp)+,d0-d7/a0-a6
        rts
.sixteen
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
        move.l  d1,(a1)+
        move.l  d3,(a1)+
        move.l  d0,(a1)+
        move.l  d2,(a1)+
        rts
