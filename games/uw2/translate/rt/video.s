; The VGA's memory in the 256-colour mode with four planes, as the hand-written modules use
; it.  v_vram: one byte for each pixel at 4*address+plane, so the four planes of an address
; are one long.  v_map: one byte for each 32 pixels, set when they are written.
; v_new: set after v_map was.
; v_state: 16 * (write mode 1, or bit mask 0: what is written comes from the latch) + map
; mask; v_plane: the plane that is read; v_latch: the
; long of the last address read.  Target: MC68030.
;
; While the 3D view is drawn in 16 bits (rt/view16.s) it is not in this memory.  v_held: that is
; so for some blocks, those with a byte set OWN behind their byte of v_map.  Whoever wants to read
; or write there calls v_fetch or v_claim first, which brings them here.
OWN     equ     $2000

; A block is noted after it was written: the display's interrupt may come in between.
VPUT    macro                           ; d6 = address, d7 = byte
        move.l  v_vram,a1
        lea     (a1,d6.l*4),a1
        lsr.l   #3,d6
        move.l  v_map,a0
        add.l   d6,a0
        tst.b   v_held
        beq.s   .ours\@
        tst.b   OWN(a0)
        beq.s   .ours\@
        jsr     v_fetch
.ours\@:
        move.w  v_state,d6
        jsr     ([v_puts,pc,d6.w*4])
        st      (a0)
        st      v_new
        rts
        endm

; d7 = byte, d5 = address (goes up): stosb, movsb
rt_v_put:
        moveq   #0,d6
        move.w  d5,d6
        addq.w  #1,d5
        VPUT

; the byte at address d6 of the plane that is read: d7
rt_v_get:
        and.l   #$ffff,d6
        tst.b   v_held
        beq.s   .ours
        move.l  d6,d7
        lsr.l   #3,d7
        move.l  v_map,a0
        add.l   d7,a0
        tst.b   OWN(a0)
        beq.s   .ours
        jsr     v_fetch
.ours
        move.l  v_vram,a0
        move.l  (a0,d6.l*4),v_latch
        move.w  v_plane,d6
        move.b  v_latch(pc,d6.w),d7
        rts

; d7 to address d6
rt_v_store:
        and.l   #$ffff,d6
        VPUT

; movsb from the page that is mapped at d6:d4
rt_v_movsb_paged:
        and.l   #$ffff,d6
        lsl.l   #4,d6
        moveq   #0,d7
        move.w  d4,d7
        add.l   d7,d6
        addq.w  #1,d4
        cmp.l   #$e0000,d6
        bcs.s   .low
        jsr     rt_ems
.low    neg.l   d6
.at     add.l   #G,d6
        GREL    .at+2
        move.l  d6,a0
        move.b  (a0),d7
        bra     rt_v_put

PUTS    macro                           ; mask: d7 to its planes of (a1)
vp\1:   ifne    (\1)&1
        move.b  d7,(a1)
        endc
        ifne    (\1)&2
        move.b  d7,1(a1)
        endc
        ifne    (\1)&4
        move.b  d7,2(a1)
        endc
        ifne    (\1)&8
        move.b  d7,3(a1)
        endc
        rts
vl\1:   ifeq    (\1)-15
        move.l  v_latch(pc),(a1)
        else
        ifne    (\1)&1
        move.b  v_latch(pc),(a1)
        endc
        ifne    (\1)&2
        move.b  v_latch+1(pc),1(a1)
        endc
        ifne    (\1)&4
        move.b  v_latch+2(pc),2(a1)
        endc
        ifne    (\1)&8
        move.b  v_latch+3(pc),3(a1)
        endc
        endc
        rts
        endm

v_latch: dc.l   0
v_state: dc.w   15
v_plane: dc.w   0
v_new:  dc.w    0
v_held: dc.w    0
v_vram: dc.l    VRAM
v_map:  dc.l    VMAP
v_puts: dc.l    vp0,vp1,vp2,vp3,vp4,vp5,vp6,vp7,vp8,vp9,vp10,vp11,vp12,vp13,vp14,vp15
        dc.l    vl0,vl1,vl2,vl3,vl4,vl5,vl6,vl7,vl8,vl9,vl10,vl11,vl12,vl13,vl14,vl15
        PUTS    0
        PUTS    1
        PUTS    2
        PUTS    3
        PUTS    4
        PUTS    5
        PUTS    6
        PUTS    7
        PUTS    8
        PUTS    9
        PUTS    10
        PUTS    11
        PUTS    12
        PUTS    13
        PUTS    14
        PUTS    15

; movsb inside the video memory
rt_v_movsb:
        move.w  d4,d6
        addq.w  #1,d4
        bsr     rt_v_get
        bra     rt_v_put
rt_v_movsb_back:
        bsr     rt_v_movsb
        subq.w  #2,d4
        subq.w  #2,d5
        rts
; lodsb from it
rt_v_lodsb:
        move.w  d4,d6
        addq.w  #1,d4
        bsr     rt_v_get
        move.b  d7,d0
        rts

; note the blocks from address d6 on, d7 = how many addresses (not 0)
markrange:
        add.l   d6,d7
        subq.l  #1,d7
        lsr.l   #3,d7
        lsr.l   #3,d6
        sub.l   d6,d7
        move.l  v_map,a0
        add.l   d6,a0
.next   st      (a0)+
        dbra    d7,.next
        st      v_new
        rts

; rep stosb: d0 = byte, d5 = address, d2 = how many
rt_v_rep_stosb:
        tst.w   d2
        beq.s   vnone
        move.b  d0,d7
        lsl.w   #8,d7
        move.b  d0,d7
        move.w  d7,d6
        swap    d7
        move.w  d6,d7
        cmp.w   #15,v_state
        beq.s   .longs
        cmp.w   #16+15,v_state
        bne.s   .next
        move.l  v_latch,d7
.longs  move.l  d7,-(a7)
        moveq   #0,d6                   ; all four planes
        moveq   #0,d7
        move.w  d5,d6
        move.w  d2,d7
        jsr     v_claim
        move.l  (a7)+,d7
        move.l  v_vram,a1
        lea     (a1,d6.l*4),a1
        add.w   d2,d5
        move.w  d2,-(a7)
        subq.w  #1,d2
.long   move.l  d7,(a1)+
        dbra    d2,.long
        clr.w   d2
        moveq   #0,d7
        move.w  (a7)+,d7
        bra     markrange
.next   bsr     rt_v_put
        subq.w  #1,d2
        bne.s   .next
vnone:  rts
; rep stosw
rt_v_rep_stosw:
        tst.w   d2
        beq.s   vnone
        cmp.w   #15,v_state
        bne.s   .next
        moveq   #0,d6
        move.w  d5,d6
        moveq   #0,d7
        move.w  d2,d7
        add.l   d7,d7
        jsr     v_claim
        move.l  v_vram,a1
        lea     (a1,d6.l*4),a1
        add.w   d2,d5
        add.w   d2,d5
        movem.l d1/d6,-(a7)
        move.l  d7,-(a7)
        move.b  d0,d7
        lsl.w   #8,d7
        move.b  d0,d7
        move.w  d7,d1
        swap    d7
        move.w  d1,d7
        move.w  d0,d6
        move.w  d0,d1
        lsr.w   #8,d1
        move.b  d1,d6
        move.w  d6,d1
        swap    d6
        move.w  d1,d6
        subq.w  #1,d2
.longs  move.l  d7,(a1)+
        move.l  d6,(a1)+
        dbra    d2,.longs
        clr.w   d2
        move.l  (a7)+,d7
        movem.l (a7)+,d1/d6
        bra     markrange
.next   move.b  d0,d7
        bsr     rt_v_put
        move.w  d0,d7
        lsr.w   #8,d7
        bsr     rt_v_put
        subq.w  #1,d2
        bne.s   .next
        rts
; rep movsb inside the video memory: d4 to d5, d2 = how many
rt_v_rep_movsb:
        tst.w   d2
        beq     vnone
        cmp.w   #16+15,v_state
        beq.s   .longs
.next   bsr     rt_v_movsb
        subq.w  #1,d2
        bne.s   .next
        rts
.longs  move.l  v_vram,a1
        moveq   #0,d7
        move.w  d2,d7
        moveq   #0,d6
        move.w  d4,d6
        jsr     v_claim
        lea     (a1,d6.l*4),a0
        move.w  d5,d6
        jsr     v_claim
        lea     (a1,d6.l*4),a1
        add.w   d2,d4
        add.w   d2,d5
        subq.w  #1,d2
.long   move.l  (a0)+,(a1)+
        dbra    d2,.long
        move.l  -(a0),v_latch
        clr.w   d2
        bra     markrange
; the same with the direction flag set
rt_v_rep_movsb_back:
        tst.w   d2
        beq     vnone
.next   bsr     rt_v_movsb
        subq.w  #2,d4
        subq.w  #2,d5
        subq.w  #1,d2
        bne.s   .next
        rts
