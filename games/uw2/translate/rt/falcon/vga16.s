; The screen in 16-bit colours, while the game is played: the 3D view is drawn straight into
; its page (rt/view16.s) and everything around it comes from the VGA's memory, a block of 32
; pixels when something was written there.  Menus over the view work, too; pictures that move or
; fade go back to eight planes (vga.s), where the colours are the hardware's.
; Target: Falcon030, MC68030.  No DOS counterpart.
;
; Three pages in the memory of `mirror` and `pages`: one is on the screen, one may wait for the
; vertical blank, one is drawn to; and a fourth one if there is room, so that two views may wait for the DSP.  They do not overlap with the eight planes of the VGA's pages at 0
; and $3F00 where one mode has to follow the other.  Behind them is p16_index.

PAGE16  equ     $1f800                  ; from page to page, 504 lines' worth of eight planes
SIZE16  equ     320*200*2
STILL   equ     64                      ; ticks of 1/256 s that the colours have to be still
FEW     equ     40                      ; so many colours may change without that

; ---- the monitor's registers ------------------------------------------------------------------
REGS16  macro
        dc.w    $82c2,$82c0,$8282,$8284,$8286,$8288,$828a,$828c,$82a2,$82a4,$82a6,$82a8,$82aa,$82ac,$820e,$8210,$8266
        endm
REGN16  equ     17
regs_at: REGS16
        cnop    0,4
; as they are now -> a0
regs_save:
        lea     regs_at(pc),a1
        moveq   #REGN16-1,d7
.next   move.w  (a1)+,d6
        ext.l   d6
        move.l  d6,a2
        move.w  (a2),(a0)+
        dbra    d7,.next
        rts

; Both modes from TOS, once: a VGA monitor's 240 lines show the 200 in their middle.  d3 = the mode
; for eight planes, which is the one that stays
modes_open:
        movem.l d3-d4/a2-a3,-(a7)
        move.w  d3,d4
        addq.w  #1,d3                   ; the same with 16 bits
        lea     regs16,a3
        bsr.s   .set
        move.w  d4,d3
        lea     regs8,a3
        bsr.s   .set
        move.l  mirror,d0
        add.l   #2*PAGE16+SIZE16,d0     ; behind the last page
        tst.l   page_more
        beq.s   .three
        add.l   page_more,d0
        move.b  #2,late_most
.three
        move.l  d0,p16_index
        add.l   #$10000,d0              ; and behind that
        move.l  d0,late_list
        add.l   #LATE,d0
        move.l  d0,late_end
        move.l  d0,had16                ; and behind that
        move.l  #begin16,v16_start
        move.l  #flip16,v16_flip
        movem.l (a7)+,d3-d4/a2-a3
        rts
.set    move.w  d3,-(a7)                ; TOS clears a screen of the new size
        move.w  #3,-(a7)
        move.l  mirror,-(a7)
        move.l  mirror,-(a7)
        XBIOS   5,14                    ; VsetScreen
        XBIOS   37,2
        XBIOS   37,2
        btst    #4,d3
        beq     .size
        add.w   #80,$ffff82a8.w
        sub.w   #80,$ffff82aa.w
.size   move.l  a3,a0
        bra     regs_save

; in the vertical blank: the registers at a0.  Changes d0 a0-a1
regs_set:
        move.l  a2,-(a7)
        lea     regs_at(pc),a1
        moveq   #REGN16-1,d0
.next   move.w  (a1)+,a2
        move.w  (a0)+,(a2)
        dbra    d0,.next
        move.l  (a7)+,a2
        rts

; ---- one mode or the other --------------------------------------------------------------------
; Before a view is drawn: v16_on and v16_page.  Changes d6 d7 a0 a1
begin16:
        bsr     fit16
        bne     .no
        tst.b   mode16
        bne.s   .page
        move.l  ticks,d6
        sub.l   still_since,d6
        cmp.l   #STILL,d6
        bcs     .no
        bsr     enter16
.page   cmp.b   #1,late_view            ; a plain wall close by is quicker drawn than shown: then two views are on
        bls.s   .choose                 ; their way, and with three pages the next one has none
        jsr     p16_older
.choose move.l  v16_shown,d6            ; a page that is neither the last one nor the one before, which the DSP
        lea     page_list,a0            ; may still be at, nor on the screen now or soon
        moveq   #4-1,d7
.which  move.l  (a0)+,a1
        cmp.l   a1,d6
        beq.s   .taken
        cmp.b   #2,late_view            ; first this: after that it is `base`
        bcs.s   .shown
        cmp.l   v16_before,a1
        beq.s   .taken
.shown
        cmp.l   base,a1
        beq.s   .taken
        cmp.l   latch16,a1
        beq.s   .taken
        cmp.l   seen16,a1
        bne.s   .free
.taken  dbra    d7,.which
        bra.s   .choose                 ; the vertical blank makes one free
.free
        ifd     TEST
        bsr     early16
        endc
        move.l  a1,d7
        move.l  d7,draw16
        add.l   #(VIEWY+VIEWH)*640+VIEWX*2,d7
        move.l  d7,v16_page
        move.b  #1,v16_on
        rts
.no     tst.b   mode16
        beq.s   .off
        bsr     leave16
.off    sf      v16_on
        rts

        ifd     TEST
early16:
        cmp.b   #2,late_view            ; two views on their way: this page must not be one of theirs
        bcs.s   .fine
        cmp.l   v16_before,a1
        bne.s   .fine
        addq.l  #1,live_early
.fine   rts
        endc

; equal: the game shows its page at 0 or $3F00, all of it, with the view where it belongs, and in 16 bits it is
; still the same one.  Changes d6
fit16:  moveq   #0,d6
        move.w  v_start,d6
        beq.s   .page
        cmp.w   #PLAY,d6
        bne.s   .no
.page   cmp.w   G-(GFXD+$383a+1),d6
        bne.s   .no
        lsr.w   #3,d6
        tst.b   mode16
        beq.s   .either
        cmp.l   v16_block,d6
        bne.s   .no
.either tst.w   v_shift
        bne.s   .no
        cmp.w   #80,v_stride
        bne.s   .no
        cmp.w   #HEIGHT*2,v_compare
        bcs.s   .other
        cmp.w   #VIEWY*80+VIEWX/4,G-(GFXD+$94e+1)
        bne.s   .no
        cmp.w   #V16H-1,G-(GFXD+$af0+1)
        bne.s   .no
        cmp.w   #V16W,G-(GFXD+$aee+1)
        bne.s   .no
        tst.w   G-(GFXD+$3dfa+1)
.no     rts
.other  moveq   #1,d6
        rts

; a view is there: on the page d0
flip16: move.l  d0,base
        st      base_new
        rts

enter16:
        movem.l d0-d5/a2-a6,-(a7)
        st      hold16
.last   tst.b   base_new                ; the last picture is on the screen
        bne.s   .last
        move.l  mirror,d0
        lea     page_list,a0
        move.l  d0,(a0)+
        add.l   #PAGE16,d0
        move.l  d0,(a0)+
        move.l  d0,a5                   ; the first one goes where nothing is shown
        add.l   #PAGE16,d0
        move.l  d0,(a0)+
        add.l   page_more,d0            ; or the third one again
        move.l  d0,(a0)+
        bsr     colours16_all
        lea     p16_colour,a3
        lea     cycles16,a4
        moveq   #0,d0
        move.w  v_start,d0
        move.l  v_vram,a0
        lea     (a0,d0.l*4),a0
        lsr.w   #3,d0
        move.l  d0,v16_block
        bsr     forget16
        move.l  v_map,a1
        add.l   d0,a1
        lea     blink16,a2
        move.l  a5,a6
        move.w  #2000-1,d5
        moveq   #0,d0
.block  sf      (a1)+
        moveq   #0,d1
        moveq   #32/4-1,d7
.four   rept    4
        move.b  (a0)+,d0
        or.b    (a4,d0.w),d1
        move.w  (a3,d0.w*2),(a6)+
        endr
        dbra    d7,.four
        move.b  d1,(a2)+
        dbra    d5,.block
        move.l  a5,v16_shown
        move.l  a5,seen16
        move.l  a5,draw16
        move.l  a5,base
        move.l  #regs16,regs_next
        st      base_new
        bsr     wait16
        move.l  a5,a0                   ; now the others
        move.l  page_list,a1
        bsr     page_copy
        move.l  a5,a0
        move.l  page_list+8,a1
        bsr     page_copy
        tst.l   page_more
        beq.s   .all
        move.l  a5,a0
        move.l  page_list+12,a1
        bsr     page_copy
.all
        jsr     v_drop
        sf      v16_kept
        st      mode16
        sf      hold16
        movem.l (a7)+,d0-d5/a2-a6
        rts

leave16:
        movem.l d0-d7/a0-a6,-(a7)
        st      hold16
        jsr     p16_sync
        jsr     p16_picture
        jsr     v_release
        move.l  page_list+4,a1          ; the picture waits where nothing will be written, for
        cmp.w   #PAGE16/4,v_start       ; most pages of the VGA
        bcs.s   .park
        move.l  page_list,a1
.park   move.l  v16_shown,a0
        cmp.l   a0,a1
        beq.s   .there
        move.l  a1,base
        bsr     page_copy
        st      base_new
.there  bsr     wait16
        move.l  v_map,a0                ; nothing of the eight planes is left
        move.w  #VRAMSIZE/128-1,d7
        moveq   #-1,d6
.all    move.l  d6,(a0)+
        dbra    d7,.all
        clr.l   base
        sf      composed
        addq.w  #1,band_age
        clr.l   v16_shown
        sf      mode16
        move.l  ticks,still_since
        st      colours_every
        st      colours_new
        st      back8                   ; the registers with the first picture that is ready
        st      view_new
        st      v_new
        sf      hold16
        movem.l (a7)+,d0-d7/a0-a6
        rts

; the first picture in eight planes after one in 16 bits: with it the registers.  Changes nothing
eight_again:
        tst.b   back8
        beq.s   .no
        sf      back8
        move.l  #regs8,regs_next
.no     rts

; until the last base is what the monitor shows.  Changes d6
wait16: tst.b   base_new
        bne.s   wait16
        move.l  vbls,d6
.next   cmp.l   vbls,d6
        beq.s   .next
        rts

; 200 lines of 640 bytes from a0 to a1; changes d0-d7 a0-a3
page_copy:
        move.l  a5,-(a7)
        move.w  #SIZE16/(4*40)-1,-(a7)
.next   movem.l (a0)+,d0-d7/a2-a3
        movem.l d0-d7/a2-a3,(a1)
        movem.l (a0)+,d0-d7/a2-a3
        movem.l d0-d7/a2-a3,40(a1)
        movem.l (a0)+,d0-d7/a2-a3
        movem.l d0-d7/a2-a3,80(a1)
        movem.l (a0)+,d0-d7/a2-a3
        movem.l d0-d7/a2-a3,120(a1)
        lea     160(a1),a1
        subq.w  #1,(a7)
        bpl.s   .next
        addq.l  #2,a7
        move.l  (a7)+,a5
        rts

; The game changes how the VGA shows its memory.  Changes nothing
look16: tst.b   mode16
        bne.s   .on
.rts    rts
.on     tst.b   v16
        bne.s   .rts
        tst.b   hold16
        bne.s   .rts
        movem.l d6-d7,-(a7)
        bsr     fit16
        beq.s   .fits
        bsr     leave16
.fits   movem.l (a7)+,d6-d7
        rts

; Many colours change at once: a fade, or another picture.  Changes nothing
many16: move.l  ticks,still_since
        tst.b   mode16
        beq.s   .rts
        tst.b   v16
        bne.s   .rts
        tst.b   hold16
        bne.s   .rts
        bra     leave16
.rts    rts

; ---- colours ----------------------------------------------------------------------------------
; the colour at a0, red green 0 blue, eight bits each -> d0 as the screen has it.  Changes d1
colour16:
        moveq   #0,d0
        move.b  (a0),d0                 ; red
        lsr.w   #3,d0
        lsl.w   #6,d0
        moveq   #0,d1
        move.b  1(a0),d1                ; green
        lsr.w   #2,d1
        or.w    d1,d0
        lsl.w   #5,d0
        moveq   #0,d1
        move.b  3(a0),d1                ; blue
        lsr.w   #3,d1
        or.w    d1,d0
        cmp.w   #T16,d0                 ; means "nothing" in a scaled picture
        bne.s   .rts
        moveq   #0,d0
.rts    rts

colours16_all:
        lea     colours,a0
        lea     colours_had,a1
        lea     p16_colour,a2
        move.w  #255,d3
.next   move.l  (a0),(a1)+
        bsr.s   colour16
        move.w  d0,(a2)+
        addq.l  #4,a0
        dbra    d3,.next
        st      v16_new
        rts

; what changed since: the tables, and the blocks that show it.  Changes d0-d7 a0-a6
colours16:
        lea     colours,a0
        lea     colours_had,a1
        lea     p16_colour,a2
        lea     cycles16,a4
        lea     colours_group,a5
        tst.b   colours_every
        beq.s   .groups
        sf      colours_every
        moveq   #-1,d0
        move.l  d0,(a5)
        move.l  d0,4(a5)
        move.l  d0,8(a5)
        move.l  d0,12(a5)
.groups moveq   #0,d3                   ; the number
        moveq   #0,d4                   ; which kinds have changed
        moveq   #0,d5
.group  tst.b   (a5)+
        bne.s   .these
        lea     16*4(a0),a0
        lea     16*4(a1),a1
        lea     16*2(a2),a2
        add.w   #16,d3
        cmp.w   #256,d3
        bne.s   .group
        bra.s   .were
.these  sf      -1(a5)
.next   move.l  (a0),d0
        cmp.l   (a1)+,d0
        beq.s   .same
        move.l  d0,-4(a1)
        bsr     colour16
        move.w  d0,(a2)
        move.l  p16_index,a3
        and.l   #$ffff,d0
        move.b  d3,(a3,d0.l)
        moveq   #1,d5
        move.b  (a4,d3.w),d0
        bne.s   .cycles
        moveq   #-1,d0
.cycles or.b    d0,d4
.same   addq.l  #4,a0
        addq.l  #2,a2
        addq.w  #1,d3
        moveq   #15,d0
        and.w   d3,d0
        bne.s   .next
        cmp.w   #256,d3
        bne.s   .group
.were   tst.w   d5
        beq     .rts
        move.l  v_map,a0
        add.l   v16_block,a0
        cmp.b   #-1,d4
        beq.s   .every
        lea     blink16,a1              ; blocks with such colours
        lea     known16,a2
        move.b  d4,d0
        lsl.w   #8,d4
        move.b  d0,d4
        move.w  d4,d0
        swap    d4
        move.w  d0,d4
        move.w  #2000/4-1,d7
.block  move.l  (a1)+,d0
        and.l   d4,d0
        bne.s   .some
        addq.l  #4,a0
        addq.l  #4,a2
        dbra    d7,.block
        bra.s   .marked
.some   moveq   #4-1,d1
.byte   rol.l   #8,d0
        tst.b   d0
        beq.s   .none
        st      (a0)
        sf      (a2)
.none   addq.l  #1,a0
        addq.l  #1,a2
        dbra    d1,.byte
        dbra    d7,.block
.marked
        st      v_new
        bra     p16_cycle
.every  bsr.s   forget16
        move.w  #2000/4-1,d7
        moveq   #-1,d0
.all    move.l  d0,(a0)+
        dbra    d7,.all
        st      v_new
        st      v16_new
.rts    rts

; ---- the vertical blank -----------------------------------------------------------------------
; the blocks are converted again, whatever they were.  Changes nothing
forget16:
        movem.l d7/a0,-(a7)
        lea     known16,a0
        move.w  #2000/4-1,d7
.next   clr.l   (a0)+
        dbra    d7,.next
        movem.l (a7)+,d7/a0
        rts

; What was written around the view, to all pages.  The game often writes what was there: such
; blocks are left alone
refresh16:
        bsr     point_look
        tst.b   colours_new16
        beq.s   .same
        sf      colours_new16
        bsr     colours16
.same   tst.b   v_new
        bne.s   .some
        rts
.some   sf      v_new                   ; first this, then the map
        lea     page_list,a0
        move.l  v16_shown,d0
        moveq   #4-1,d1
.shown  cmp.l   (a0)+,d0                ; the others; with three pages the third one is there twice
        dbeq    d1,.shown
        lea     page_list+16,a1
        bsr     .following
        move.l  d1,other16
        move.l  d1,d2
        bsr     .following
        move.l  d1,d0
        sub.l   d2,d0
        move.l  d0,third16
        move.l  d1,d2
        bsr     .following
        sub.l   d2,d1
        move.l  d1,fourth16
        move.l  v_map,a6
        add.l   v16_block,a6
        lea     p16_colour,a3
        lea     cycles16,a4
        moveq   #0,d5                   ; the block's number
.twenty movem.l (a6)+,d0-d4             ; two lines of blocks
        or.l    d1,d0
        or.l    d2,d0
        or.l    d3,d0
        or.l    d4,d0
        bne.s   .which
        add.w   #20,d5
.on     cmp.w   #2000,d5
        bcs.s   .twenty
        rts
.which  lea     -20(a6),a6
        moveq   #20-1,d4
.block  tst.b   (a6)+
        beq.s   .next
        lea     where16,a0
        moveq   #0,d6
        move.b  (a0,d5.w),d6
        beq.s   .apart
        tst.b   late_view               ; what is in the view waits for its faces
        beq.s   .now
        tst.b   OWN-1(a6)
        bne.s   .now
        st      v_new
        bra.s   .next
.now    clr.b   -1(a6)
        move.l  d4,-(a7)
        bsr     .convert
        move.l  (a7)+,d4
.next   addq.w  #1,d5
        dbra    d4,.block
        bra.s   .on

.following
        cmp.l   a0,a1
        bne.s   .within
        lea     -16(a1),a0
.within move.l  (a0)+,d1
        rts

; not in the view: all pages have the same there
.apart   clr.b   -1(a6)
        moveq   #0,d7
        move.w  d5,d7
        lsl.l   #5,d7                   ; its place in the VGA's memory and in `had16`
        move.l  v16_block,d0
        lsl.l   #5,d0
        add.l   d7,d0
        move.l  v_vram,a0
        add.l   d0,a0
        move.l  had16,a1
        add.l   d7,a1
        lea     known16,a2
        tst.b   (a2,d5.w)
        beq.s   .new
        moveq   #8-1,d0
.equal  cmpm.l  (a0)+,(a1)+
        dbne    d0,.equal
        beq.s   .next
        moveq   #7,d1                   ; back to its beginning
        sub.w   d0,d1
        addq.w  #1,d1
        lsl.w   #2,d1
        sub.w   d1,a0
        sub.w   d1,a1
.new    st      (a2,d5.w)
        rept    8
        move.l  (a0)+,(a1)+
        endr
        lea     -32(a0),a0
        move.l  v16_shown,a1
        lea     (a1,d7.l*2),a1
        moveq   #0,d0
        moveq   #0,d1
        moveq   #32/4-1,d2
.pixel  rept    4
        move.b  (a0)+,d0
        or.b    (a4,d0.w),d1
        move.w  (a3,d0.w*2),(a1)+
        endr
        dbra    d2,.pixel
        lea     blink16,a2
        move.b  d1,(a2,d5.w)
        move.l  other16,a2
        lea     (a2,d7.l*2),a2
        lea     -64(a1),a1
        movem.l (a1)+,d0-d3/d6-d7/a0/a5
        movem.l d0-d3/d6-d7/a0/a5,(a2)
        add.l   third16,a2
        movem.l d0-d3/d6-d7/a0/a5,(a2)
        add.l   fourth16,a2
        movem.l d0-d3/d6-d7/a0/a5,(a2)
        movem.l (a1),d0-d3/d6-d7/a0/a5
        movem.l d0-d3/d6-d7/a0/a5,32(a2)
        sub.l   fourth16,a2
        movem.l d0-d3/d6-d7/a0/a5,32(a2)
        sub.l   third16,a2
        movem.l d0-d3/d6-d7/a0/a5,32(a2)
        bra     .next

; d6 = 1 its second half is in the view, 2 both
.convert
        lea     known16,a0
        sf      (a0,d5.w)
        moveq   #0,d0
        move.w  d5,d0
        lsl.l   #6,d0
        move.l  d0,a5                   ; its place in a page
        move.l  v16_block,a0
        lea     (a0,d5.w),a0
        move.l  a0,d0
        lsl.l   #5,d0
        move.l  v_vram,a0
        add.l   d0,a0
        moveq   #0,d7
        bsr.s   .half
        lea     32(a5),a5
        moveq   #1,d7
        bsr.s   .half
        rts
; sixteen pixels from a0, to a5 in the pages; d7 = which half
.half   move.w  d7,d0
        add.w   d6,d0
        cmp.w   #2,d0
        bcs.s   .frame
        tst.b   OWN-1(a6)               ; they are in the page, not here
        bne.s   .skip
        moveq   #-1,d3
        bra.s   .go
.skip   lea     16(a0),a0
        rts
.frame  moveq   #0,d3
.go     move.l  v16_shown,a1
        add.l   a5,a1
        moveq   #0,d0
        moveq   #0,d1
        moveq   #3,d2
.px     rept    4
        move.b  (a0)+,d0
        or.b    (a4,d0.w),d1
        move.w  (a3,d0.w*2),(a1)+
        endr
        dbra    d2,.px
        lea     blink16,a2
        tst.w   d7
        beq.s   .left
        or.b    d1,(a2,d5.w)
        bra.s   .copy
.left   move.b  d1,(a2,d5.w)
.copy   movem.l -32(a1),d0-d2/a1        ; now the others
        move.l  a6,-(a7)
        lea     page_list,a6
        bsr.s   .other
        bsr.s   .other
        bsr.s   .other
        bsr.s   .other
        move.l  (a7)+,a6
        rts
.other  move.l  (a6)+,a2
        cmp.l   v16_shown,a2
        beq.s   .not
        tst.w   d3                      ; a view is being drawn there
        beq.s   .free
        cmp.l   draw16,a2
        beq.s   .not
.free   add.l   a5,a2
        movem.l d0-d2/a1,(a2)
        move.l  a0,-(a7)
        move.l  v16_shown,a0
        add.l   a5,a0
        move.l  16(a0),16(a2)
        move.l  20(a0),20(a2)
        move.l  24(a0),24(a2)
        move.l  28(a0),28(a2)
        move.l  (a7)+,a0
.not    rts

        cnop    0,4
regs8:  ds.w    REGN16
regs16: ds.w    REGN16
        cnop    0,4
regs_next: ds.l 1                       ; to be set with the next base
page_more: ds.l 1                       ; from the third page to the fourth, 0 if there is none: loader.s
page_list: ds.l 4
seen16: ds.l    1                       ; the page on the screen,
latch16: ds.l   1                       ; and that from the next vertical blank on
draw16: ds.l    1                       ; the page that is drawn to
still_since: ds.l 1
mode16: ds.b    1
hold16: ds.b    1                       ; neither one mode nor the other: the vertical blank keeps out
back8:  ds.b    1
colours_new16: ds.b 1
        cnop    0,4
colours_had: ds.l 256
had16:  ds.l    1                       ; the VGA's bytes as they were when they were converted, a block for each
other16: ds.l   1                       ; the page after the shown one in `page_list`, and how far it is from there
third16: ds.l   1                       ; to the next one, and from there to the last
fourth16: ds.l  1
blink16: ds.b   2000                    ; the kinds of cycling colours in a block
known16: ds.b   2000                    ; not zero: all pages have what `had16` has
where16:                                ; the block and the view: 0 not in it, 1 its second half is, 2 all of it
RN      set     0
        rept    200
        ifge    RN-VIEWY
        ifgt    VIEWY+VIEWH-RN
        dc.b    1
        dcb.b   (VIEWX+V16W)/32-1,2
        dcb.b   10-(VIEWX+V16W)/32,0
        else
        dcb.b   10,0
        endc
        else
        dcb.b   10,0
        endc
RN      set     RN+1
        endr
cycles16:                               ; the kind of every colour: 0 steady, 1, 2
        dc.b    0,0,0,1,1,1,1,1,1,1,1
        dcb.b   $e0-11,0
        dcb.b   16,2
        dcb.b   16,0
        cnop    0,4
