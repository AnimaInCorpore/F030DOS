; The VGA under the translated game: its registers, and what they show on the Falcon.
; Target: Falcon030, MC68030.  No DOS counterpart, but for the routines that name one.
;
; v_vram holds the game's video memory, a byte a pixel at 4 * address + plane (rt/video.s).
; `mirror` holds the same in the Falcon's eight planes at the same offset, sixteen pixels in
; sixteen bytes.  v_map has a byte for every 32 pixels, set when one was written.  Every
; vertical blank brings the visible part of the mirror up to date; a page is shown when that
; is done.

WIDTH   equ     320
HEIGHT  equ     200
VRAMSIZE equ    $40000
SHOWN   equ     64000                   ; bytes of a picture in eight planes
PALETTE equ     $ffff9800
BLITTER equ     $ffff8a00

vga_open:
        movem.l d3/a3,-(a7)
        XBIOS   3,2                     ; Logbase
        move.l  d0,old_screen
        XBIOS   2,2                     ; Physbase
        move.l  d0,old_base
        move.w  #-1,-(a7)
        XBIOS   88,4                    ; VsetMode: ask
        move.w  d0,old_mode
        lea     PALETTE.w,a0
        lea     old_palette,a1
        move.w  #255,d0
.pal    move.l  (a0),(a1)+
        clr.l   (a0)+
        dbra    d0,.pal
        XBIOS   37,2                    ; Vsync
        move.w  #$003,d3                ; 320x200, 256 colours, 60 Hz
        XBIOS   89,2                    ; VgetMonitor
        cmp.w   #2,d0
        bne   .set
        move.w  #$113,d3                ; VGA: 320x240 with doubled lines
.set    bsr     modes_open              ; vga16.s
        move.l  mirror,base
        st      base_new
        st      colours_new             ; all black
        st      colours_every
        move.b  $ffff8007.w,old_bus
        bset    #2,$ffff8007.w          ; the blitter at 16 MHz
        bsr   vga_mode
        movem.l (a7)+,d3/a3
        rts

vga_close:
        move.b  old_bus,$ffff8007.w
        XBIOS   37,2
        move.w  old_mode,-(a7)
        move.w  #3,-(a7)
        move.l  old_base,-(a7)
        move.l  old_screen,-(a7)
        XBIOS   5,14
        lea     old_palette,a0
        lea     PALETTE.w,a1
        move.w  #255,d0
.pal    move.l  (a0)+,(a1)+
        dbra    d0,.pal
        rts

; the BIOS's mode 13h: all black, the whole page from address 0; changes d6-d7/a0-a1
vga_mode:
        tst.b   mode16
        beq     .eight
        bsr     leave16
.eight  move.l  v_vram,a0
        move.w  #VRAMSIZE/16-1,d7
        moveq   #0,d6
.clear  move.l  d6,(a0)+
        move.l  d6,(a0)+
        move.l  d6,(a0)+
        move.l  d6,(a0)+
        dbra    d7,.clear
        move.l  v_map,a0
        move.w  #VRAMSIZE/128-1,d7
        moveq   #-1,d6
.all    move.l  d6,(a0)+
        dbra    d7,.all
        st      v_new
        lea     vga_start_regs(pc),a0
        lea     vga_regs,a1
        moveq   #(vga_end_regs-vga_start_regs)/4-1,d7
.regs   move.l  (a0)+,(a1)+
        dbra    d7,.regs
        clr.w   v_plane
        move.w  #15,v_state
        clr.w   v_start
        clr.w   v_shift
        move.w  #80,v_stride
        move.w  #$3ff,v_compare
        st      view_new
        rts

; ---- registers -----------------------------------------------------------------------------
; d6 = port, d7 = byte
rt_outb:
        sub.w   #$3c0,d6
        cmp.w   #$20,d6
        bcc   .rts                    ; no such thing here: the timer, the speaker, ...
        jmp     ([.ports,pc,d6.w*4])
.ports  dc.l    .p3c0,.rts,.rts,.rts,.p3c4,.p3c5,.rts,.p3c7,.p3c8,.p3c9,.rts,.rts,.rts,.rts,.p3ce,.p3cf
        dc.l    .rts,.rts,.rts,.rts,.p3d4,.p3d5,.rts,.rts,.rts,.rts,.rts,.rts,.rts,.rts,.rts,.rts
.p3c4   move.b  d7,seq_i
.rts    rts
.p3c5   moveq   #7,d6
        and.b   seq_i,d6
        lea     seq,a0
        move.b  d7,(a0,d6.w)
        cmp.w   #2,d6
        bne   .not2
        and.w   #15,d7                  ; the map mask
        moveq   #16,d6
        and.w   v_state,d6
        or.w    d7,d6
        move.w  d6,v_state
.not2   rts
.p3ce   move.b  d7,gfx_i
        rts
.p3cf   moveq   #15,d6
        and.b   gfx_i,d6
        lea     gfx,a0
        move.b  d7,(a0,d6.w)
        cmp.w   #4,d6
        bne   .not4
        and.w   #3,d7
        move.w  d7,v_plane
        rts
.not4   moveq   #15,d6                  ; from the latch: write mode 1, or no bit of the byte
        and.w   v_state,d6
        moveq   #3,d7
        and.b   gfx+5,d7
        subq.b  #1,d7
        beq   .latch
        tst.b   gfx+8
        bne   .state
.latch  or.w    #16,d6
.state  move.w  d6,v_state
        rts
.p3d4   move.b  d7,crtc_i
        rts
.p3d5   moveq   #31,d6
        and.b   crtc_i,d6
        lea     crtc,a0
        move.b  d7,(a0,d6.w)
        cmp.w   #$0d,d6
        beq   .start                  ; the high byte comes first
        cmp.w   #$13,d6
        beq   .stride
        cmp.w   #$18,d6
        beq   .compare
        cmp.w   #$07,d6
        beq   .compare
        cmp.w   #$09,d6
        beq   .compare
        rts
.start  move.w  $0c(a0),v_start         ; and register 0D
        st      view_new
        bra     look16
.stride and.w   #$ff,d7
        add.w   d7,d7
        move.w  d7,v_stride
        st      view_new
        bra     look16
.compare moveq  #0,d7                   ; the line where address 0 begins: ten bits
        move.b  $18(a0),d7
        btst    #4,$07(a0)
        beq   .no8
        or.w    #$100,d7
.no8    btst    #6,$09(a0)
        beq   .no9
        or.w    #$200,d7
.no9    move.w  d7,v_compare
        st      view_new
        bra     look16
.p3c0   not.b   attr_data               ; the number and what goes there, by turns
        beq   .value
        move.b  d7,attr_i
        rts
.value  moveq   #31,d6
        and.b   attr_i,d6
        lea     attr,a0
        move.b  d7,(a0,d6.w)
        cmp.w   #$13,d6
        bne   .rts2
        lsr.w   #1,d7
        and.w   #3,d7
        move.w  d7,v_shift
        st      view_new
        bra     look16
.rts2   rts
.p3c7   move.b  d7,dac_r
        clr.b   dac_part
        rts
.p3c8   move.b  d7,dac_w
        clr.b   dac_part
        rts
.p3c9   moveq   #0,d6                   ; red, green, blue of entry dac_w
        move.b  dac_w,d6
        lsr.w   #4,d6
        lea     colours_group,a0
        st      (a0,d6.w)
        move.b  dac_w,d6
        lea     colours,a0
        lea     (a0,d6.w*4),a0
        moveq   #0,d6
        move.b  dac_part,d6
        lsl.b   #2,d7
        addq.b  #1,dac_part
        cmp.w   #2,d6
        bne   .part
        moveq   #3,d6
        clr.b   dac_part
        addq.b  #1,dac_w
.part   move.b  d7,(a0,d6.w)
        st      colours_new
        rts

; d7 = map mask, as if it went to the ports 3C4 and 3C5
vga_mask:
        move.b  #2,seq_i
        move.b  d7,seq+2
        and.w   #15,d7
        moveq   #16,d6
        and.w   v_state,d6
        or.w    d7,d6
        move.w  d6,v_state
        rts

; d6 = port of an index register, d7 = index and value
rt_outw:
        movem.w d6-d7,-(a7)
        bsr   rt_outb
        movem.w (a7)+,d6-d7
        lsr.w   #8,d7
        addq.w  #1,d6
        bra   rt_outb

; rep outsb: a0 just behind the first byte, d2 = how many, d3 = port: only the colours
rt_rep_outsb:
        cmp.w   #$3c9,d3
        bne   .bad
        cmp.w   #3*FEW,d2
        bcs     .few
        bsr     many16
.few    add.w   d2,d4
        tst.b   dac_part
        bne     .in
        move.l  d2,-(a7)                ; whole colours, as far as the last entry
        moveq   #0,d6
        move.b  dac_w,d6
        lsr.w   #4,d6
        lea     colours_group,a1
        add.w   d6,a1
        st      (a1)+                   ; as many as 16 are in this group and maybe the next one
        cmp.w   #15,d6
        beq.s   .last
        st      (a1)
.last   cmp.w   #3*16,d2
        bls.s   .group
        st      colours_every
.group  moveq   #0,d6
        move.b  dac_w,d6
        lea     colours,a1
        lea     (a1,d6.w*4),a1
        neg.w   d6
        add.w   #256,d6
        moveq   #0,d7
        move.w  d2,d7
        divu.w  #3,d7
        cmp.w   d6,d7
        bls.s   .many
        move.w  d6,d7
.many   add.b   d7,dac_w
        move.w  d7,d6
        mulu.w  #3,d6
        sub.w   d6,d2
        move.w  d2,2(a7)
        moveq   #2,d2
        bra.s   .whole
.colour move.b  -(a0),d6
        lsl.b   d2,d6
        move.b  d6,(a1)+
        move.b  -(a0),d6
        lsl.b   d2,d6
        move.b  d6,(a1)+
        move.b  -(a0),d6
        lsl.b   d2,d6
        move.b  d6,1(a1)
        addq.l  #2,a1
.whole  dbra    d7,.colour
        move.l  (a7)+,d2
        st      colours_new
        bra   .in
.next   move.b  -(a0),d7
        move.l  a0,-(a7)
        move.w  #$3c9,d6
        bsr   rt_outb
        move.l  (a7)+,a0
.in     subq.w  #1,d2
        bcc   .next
        clr.w   d2
        rts
.bad    illegal

; d6 = port -> d7
rt_inb: cmp.w   #$3da,d6
        beq   .status
        sub.w   #$3c0,d6
        cmp.w   #$20,d6
        bcc   .other
        jmp     ([.ports,pc,d6.w*4])
.ports  dc.l    .none,.i3c1,.none,.none,.i3c4,.i3c5,.none,.none,.none,.i3c9,.none,.none,.none,.none,.i3ce,.i3cf
        dc.l    .none,.none,.none,.none,.i3d4,.i3d5,.none,.none,.none,.none,.none,.none,.none,.none,.none,.none
.none   moveq   #0,d7
        rts
.other  cmp.w   #$64-$3c0,d6
        beq   .ready
        cmp.w   #$60-$3c0,d6
        beq   .ack
        cmp.w   #$61-$3c0,d6
        beq   .none
        moveq   #-1,d7
        rts
.ready  moveq   #1,d7
        rts
.ack    move.w  #$fa,d7
        rts
.i3c1   moveq   #31,d6
        and.b   attr_i,d6
        lea     attr,a0
        bra   .get
.i3c4   move.b  seq_i,d7
        rts
.i3c5   moveq   #7,d6
        and.b   seq_i,d6
        lea     seq,a0
        bra   .get
.i3ce   move.b  gfx_i,d7
        rts
.i3cf   moveq   #15,d6
        and.b   gfx_i,d6
        lea     gfx,a0
        bra   .get
.i3d4   move.b  crtc_i,d7
        rts
.i3d5   moveq   #31,d6
        and.b   crtc_i,d6
        lea     crtc,a0
.get    moveq   #0,d7
        move.b  (a0,d6.w),d7
        rts
.i3c9   moveq   #0,d6
        move.b  dac_r,d6
        lea     colours,a0
        lea     (a0,d6.w*4),a0
        moveq   #0,d6
        move.b  dac_part,d6
        addq.b  #1,dac_part
        cmp.w   #2,d6
        bne   .third
        moveq   #3,d6
        clr.b   dac_part
        addq.b  #1,dac_r
.third  moveq   #0,d7
        move.b  (a0,d6.w),d7
        lsr.b   #2,d7
        rts
; The VGA's retraces, 70.086 a second, are counted on the 256 Hz clock, so the game waits as
; long here as there, whatever this monitor's rate is.  One that came while the game was busy
; is seen at the next look.
RETRACE equ     42771                   ; 256 / 70.086 = 3 + RETRACE / 65536
.status sf      attr_data
        cmp.l   #I22b16+6,(a7)          ; DOS: 0x22B0E waits with every palette that it sets.  Eight
        beq.s   .palette                ; and sixteen colours that turn, some times a second, need no
.clock                                  ; retrace here; for fades the wait is what makes them last
        move.l  ticks,d6
        move.l  retrace,d7
        cmp.l   d7,d6
        bcs   .none
        sub.l   d7,d6
        cmp.l   #64,d6
        bcs   .count
        move.l  ticks,d7                ; long ago: begin to count again
.count  moveq   #3,d6
        add.w   #RETRACE,retrace_part
        addx.l  d6,d7
        move.l  d7,retrace
.now    moveq   #9,d7
        rts
.palette
        tst.b   mode16
        beq.s   .clock
        cmp.w   #16,-6(a5)              ; how many
        bhi.s   .clock
        bra.s   .now

; ---- INT 10h, INT 33h, INT 1Ah ----------------------------------------------------------------
rt_int10:
        move.w  d0,d6
        lsr.w   #8,d6
        beq   .mode
        cmp.b   #$0f,d6
        beq   .ask
        cmp.b   #$1a,d6
        beq   .kind
        cmp.b   #$10,d6
        beq   .colour
        rts
.mode   move.b  d0,bios_mode
        bra   vga_mode
.ask    move.w  #80*256,d0
        move.b  bios_mode,d0
        and.w   #$ff,d1
        rts
.kind   move.b  #$1a,d0                 ; a VGA with a colour monitor
        move.w  #8,d1
        rts
.colour cmp.b   #$10,d0                 ; one register: dh ch cl
        beq   .set
        cmp.b   #$15,d0
        beq   .get
        rts                             ; 1002, 1009: the 16 colours of text
.set    bsr   .entry
        move.w  d3,d6
        lsr.w   #8,d6
        lsl.b   #2,d6
        move.b  d6,(a0)
        move.w  d2,d6
        lsr.w   #8,d6
        lsl.b   #2,d6
        move.b  d6,1(a0)
        move.b  d2,d6
        lsl.b   #2,d6
        move.b  d6,3(a0)
        st      colours_every
        st      colours_new
        rts
.get    bsr   .entry
        and.w   #$ff,d3
        moveq   #0,d6
        move.b  (a0),d6
        lsl.w   #6,d6
        or.w    d6,d3
        clr.w   d2
        moveq   #0,d6
        move.b  1(a0),d6
        lsl.w   #6,d6
        move.w  d6,d2
        move.b  3(a0),d6
        lsr.b   #2,d6
        move.b  d6,d2
        rts
.entry  moveq   #0,d6
        move.b  d1,d6
        lea     colours,a0
        lea     (a0,d6.w*4),a0
        rts

; The mouse: the way it went, and the buttons
rt_int33:
        ifd     TEST
        addq.l  #1,test_asked
        bsr     test_live
        endc
        cmp.w   #$0b,d0
        beq   .way
        cmp.w   #3,d0
        beq   .keys
        tst.w   d0
        bne   .out
        move.w  #-1,d0                  ; there is one, with two buttons
        move.w  #2,d1
.out    rts
.way    move.w  sr,d6
        or.w    #$700,sr
        move.w  mouse_x,d2
        move.w  mouse_y,d3
        clr.l   mouse_x                 ; and mouse_y
        move.w  d6,sr
        rts
.keys   clr.w   d1
        move.b  mouse_keys,d6           ; bit 1 left, bit 0 right: the PC's are the other way
        lsr.b   #1,d6
        bcc   .left
        addq.w  #2,d1
.left   lsr.b   #1,d6
        bcc   .any
        addq.w  #1,d1
.any    clr.w   d2
        clr.w   d3
        rts

; The clock's chip: the game sets DOS's clock by it; see dos_clock
rt_int1a:
        move.w  d0,d6
        lsr.w   #8,d6
        beq   .ticks
        cmp.b   #4,d6
        beq   .date
        move.w  #$1200,d2
        clr.w   d3
        move.w  #0,ccr
        rts
.date   move.w  #$1993,d2
        move.w  #$0101,d3
        move.w  #0,ccr
        rts
.ticks  move.l  ticks,d6                ; 18.2 a second
        divu.l  #14,d6
        move.w  d6,d3
        swap    d6
        move.w  d6,d2
        and.w   #$ff00,d0
        rts

; ---- the vertical blank ---------------------------------------------------------------------
vbl:    movem.l d0/a0-a1,-(a7)
        move.l  latch16,seen16
        tst.b   base_new
        beq   .colours
        lea     base,a0
        move.b  1(a0),$ffff8201.w
        move.b  2(a0),$ffff8203.w
        move.b  3(a0),$ffff820d.w
        move.l  (a0),latch16
        move.l  regs_next,d0            ; and another number of colours
        beq     .same
        clr.l   regs_next
        move.l  d0,a0
        bsr     regs_set
.same   clr.b   base_new
.colours
        tst.b   colours_new
        beq   .done
        clr.b   colours_new
        st      colours_new16
        tst.b   mode16
        bne   .done
        lea     colours,a0
        lea     PALETTE.w,a1
        move.w  #256/8-1,d0
.eight  rept    8
        move.l  (a0)+,(a1)+
        endr
        dbra    d0,.eight
.done   addq.l  #1,vbls
        ifd     TEST
        bsr     test_vbl
        endc
        movem.l (a7)+,d0/a0-a1
        bset    #0,in_vbl
        bne   .tos
        movem.l d0-d7/a0-a6,-(a7)
        move.w  sr,-(a7)
        move.w  #$2300,sr
        bsr   refresh
        move.w  (a7)+,sr
        movem.l (a7)+,d0-d7/a0-a6
        clr.b   in_vbl
; What TOS does there (it counts, looks after the drive's motor and the cursor) costs 4000 cycles:
; one time in eight is enough, its counters are kept
.tos    move.l  d0,-(a7)
        moveq   #7,d0
        and.w   vbls+2,d0
        beq.s   .its
        addq.l  #1,$462.w               ; _vbclock
        addq.l  #1,$466.w               ; _frclock
        move.l  (a7)+,d0
        rte
.its    move.l  (a7)+,d0
        move.l  old_vbl,-(a7)
        rts

; Bring what is visible up to date and show it.
refresh:
        tst.b   hold16
        bne   .rts
        tst.b   mode16
        bne   refresh16
        tst.b   base_new                ; the last picture is not on the screen yet
        bne   .rts
        tst.b   view_new
        bne   .look
        tst.b   v_new                   ; nothing written, nothing moved
        beq   .rts
.look   sf      v_new                   ; first this, then the map
        sf      view_new
        move.w  v_start,s_start         ; as it is now
        move.w  v_stride,s_stride
        move.w  v_compare,s_compare
        move.w  v_shift,s_shift
        moveq   #0,d0
        move.w  s_start,d0
        lsl.l   #2,d0
        add.w   s_shift,d0
        move.l  d0,d7
        move.w  s_compare,d6
        lsr.w   #1,d6
        addq.w  #1,d6                   ; lines above the split: two lines of the monitor for one
        cmp.w   #HEIGHT,d6
        bcc   .whole
        moveq   #0,d0                   ; split: address 0 and on, too
        move.w  #HEIGHT,d1
        sub.w   d6,d1
        bsr   lines_flush
        beq   .upper
        addq.w  #1,band_age
.upper  move.l  d7,d0
        move.w  d6,d1
        bsr   lines_flush
        bra   .compose
.whole  move.w  #HEIGHT,d1
        bsr   lines_flush
        cmp.w   #WIDTH/4,s_stride
        bne   .compose
        moveq   #15,d0
        and.w   d7,d0
        bne   .compose
        add.l   mirror,d7
        sf      composed
        cmp.l   base,d7
        beq   .rts
        bsr     eight_again
        move.l  d7,base
        st      base_new
.rts    rts

; A split or panned picture is put together by the blitter, if anything has changed
.compose
        lea     s_start,a0
        lea     c_start,a1
        move.l  (a0)+,d0
        move.l  (a0)+,d1
        cmp.l   (a1)+,d0
        bne   .new
        cmp.l   (a1)+,d1
        bne   .new
        tst.b   composed
        beq   .new
        tst.w   flushed
        beq   .rts
.new    move.l  d0,c_start
        move.l  d1,c_start+4
        clr.w   flushed
        st      composed
        moveq   #0,d0
        move.w  page,d0
        addq.w  #1,d0
        cmp.w   #3,d0
        bne   .page
        moveq   #0,d0
.page   move.w  d0,page
        mulu.w  #SHOWN/16,d0
        lsl.l   #4,d0
        add.l   pages,d0
        move.l  d0,a4                   ; to
        cmp.w   #HEIGHT,d6
        blt   .above
        move.w  #HEIGHT,d6
        addq.w  #1,band_age             ; what the page had there is gone
.above  move.l  d7,d0
        moveq   #15,d1
        and.w   d0,d1
        sub.w   d1,d0
        move.l  mirror,a0
        add.l   d0,a0
        move.l  a4,a1
        move.w  d6,d0
        move.w  d6,-(a7)
        bsr   window
        move.w  (a7)+,d6
        move.w  #HEIGHT,d0
        sub.w   d6,d0
        beq   .shown
        cmp.w   band_lines,d0           ; the lines under the split change seldom
        beq   .band
        move.w  d0,band_lines
        addq.w  #1,band_age
.band   lea     page_ages,a0
        move.w  page,d1
        add.w   d1,d1
        add.w   d1,a0
        move.w  band_age,d1
        cmp.w   (a0),d1
        beq   .shown
        move.w  d1,(a0)
        move.l  mirror,a0
        move.w  d6,d1
        mulu.w  #WIDTH,d1
        lea     (a4,d1.l),a1
        moveq   #0,d1
        bsr   window
.shown  bsr     eight_again
        move.l  a4,base
        st      base_new
        rts

; d0 lines of 320 pixels from a0, less d1 pixels, to a1
window: tst.w   d1
        beq   copy_lines
        lea     BLITTER.w,a2
        move.w  s_stride,d2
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
        bge   .lines
        move.w  d5,d2
.lines  move.w  #WIDTH/16,$36(a2)
        move.w  d2,$38(a2)
        move.b  d3,$3d(a2)
        move.b  #$c0,$3c(a2)
        nop
.busy   tst.b   $3c(a2)
        bmi   .busy
        sub.w   d2,d5
        bne   .part
        addq.l  #2,a0
        addq.l  #2,a1
        dbra    d4,.plane
        rts

; the same without a shift, where the processor is faster than the blitter; keeps d6-d7/a4
copy_lines:
        movem.l d6-d7,-(a7)
        move.w  s_stride,d1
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
        bpl   .line
        movem.l (a7)+,d6-d7
        rts

; d1 lines from pixel d0 on: their part of the mirror; not equal: something was written.
; Keeps d6-d7.
lines_flush:
        movem.l d6-d7,-(a7)
        subq.w  #1,d1
        move.w  s_stride,d2
        mulu.w  d2,d1
        lsl.l   #2,d1
        add.l   #WIDTH+31,d1
        add.l   d0,d1                   ; the last pixel, and what the blitter reads more
        lsr.l   #5,d0
        lsr.l   #5,d1
        cmp.l   #VRAMSIZE/32-1,d1
        bls   .inside
        move.l  #VRAMSIZE/32-1,d1
.inside and.w   #$fffc,d0
        move.l  v_map,a6
        lea     (a6,d1.l),a5            ; the last block
        add.l   d0,a6
        lsl.l   #5,d0
        move.l  v_vram,a0
        add.l   d0,a0
        move.l  mirror,a1
        add.l   d0,a1
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
        sf      flushed_some
.four   move.l  (a6)+,d0
        bne   .some
        lea     128(a0),a0
        lea     128(a1),a1
        cmp.l   a5,a6
        bls   .four
        bra   .done
.some   clr.l   -4(a6)                  ; first this, then what was written
        st      flushed_some
        moveq   #3,d1
.block  move.w  d1,a4
        lsl.l   #8,d0
        bcc   .skip
        move.l  d0,a3
        bsr   sixteen
        bsr   sixteen
        move.l  a3,d0
        bra   .next
.skip   lea     32(a0),a0
        lea     32(a1),a1
.next   move.w  a4,d1
        dbra    d1,.block
        cmp.l   a5,a6
        bls   .four
.done   movem.l (a7)+,d6-d7
        tst.b   flushed_some
        beq   .out
        st      flushed
.out    rts

; sixteen pixels a byte each to eight words, by exchanging bits between four registers
EXCHANGE macro                          ; shift, mask, x, y: x's low bits, y's high ones
        move.l  \4,d4
        lsr.l   #\1,d4
        eor.l   \3,d4
        and.l   \2,d4
        eor.l   d4,\3
        lsl.l   #\1,d4
        eor.l   d4,\4
        endm
HALVES  macro                           ; x's low word, y's high one
        swap    \2
        move.w  \1,d4
        move.w  \2,\1
        move.w  d4,\2
        swap    \2
        endm
sixteen:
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

; the registers after the BIOS has set mode 13h
vga_start_regs:
        dc.b    3,1,15,0,14,0,0,0                               ; sequencer
        dc.b    0,0,0,0,0,$40,5,15,$ff,0,0,0,0,0,0,0            ; graphics
        dc.b    $5f,$4f,$50,$82,$54,$80,$bf,$1f,0,$41,0,0,0,0,0,0
        dc.b    $9c,$8e,$8f,$28,$40,$96,$b9,$a3,$ff,0,0,0,0,0,0,0       ; CRT controller
        dc.b    0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15
        dc.b    $41,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0              ; attributes
vga_end_regs:
        cnop    0,4
vga_regs:
seq:    ds.b    8
gfx:    ds.b    16
crtc:   ds.b    32
attr:   ds.b    32
        cnop    0,4
mirror: ds.l    1
pages:  ds.l    1
base:   ds.l    1
vbls:   ds.l    1
retrace: ds.l   1
old_screen: ds.l 1
old_base: ds.l  1
old_mode: ds.w  1
retrace_part: ds.w 1
v_start: ds.w   1
v_stride: ds.w  1
v_compare: ds.w 1
v_shift: ds.w   1
s_start: ds.w   1                       ; four words together
s_stride: ds.w  1
s_compare: ds.w 1
s_shift: ds.w   1
c_start: ds.w   4
page:   ds.w    1
band_age: ds.w  1
band_lines: ds.w 1
page_ages: ds.w 3
flushed: ds.w   1
stride_rest: ds.w 1
lines_left: ds.w 1
seq_i:  ds.b    1
gfx_i:  ds.b    1
crtc_i: ds.b    1
attr_i: ds.b    1
attr_data: ds.b 1
dac_r:  ds.b    1
dac_w:  ds.b    1
dac_part: ds.b  1
bios_mode: ds.b 1
base_new: ds.b  1
view_new: ds.b  1
colours_new: ds.b 1
colours_every: ds.b 1                   ; any of them,
colours_group: ds.b 16                  ; or some of these sixteen
composed: ds.b  1
flushed_some: ds.b 1
in_vbl: ds.b    1
old_bus: ds.b   1
        cnop    0,4
old_palette: ds.l 256
colours: ds.l   256
