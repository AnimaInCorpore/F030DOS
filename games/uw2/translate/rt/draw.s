; Drawing routines that UW2 fills with code or rewrites while it runs, by hand.
; Registers as in the translated code: d0-d5 AX BX CX DX SI DI, a2 DS, a3 ES (both 0x7FFF
; below the segment's first byte).  A byte's address goes down as its offset goes up.
; Target: MC68030.

GFXC    equ     $1095*16                ; segments as they are loaded: the drawing module's
GFXD    equ     $473c*16                ; code and data,
ENGC    equ     $166c*16                ; the 3D engine's code
ENGS    equ     $70e8                   ; and stack

ICACHE  macro                           ; code has been written: forget the instruction cache
        movec   cacr,d6
        or.w    #8,d6
        movec   d6,cacr
        endm

; The 3D view to the page that is not shown.  One call for each plane of a row in DOS, with
; every fourth byte; here a long is the four planes of an address.  DOS: 0x3E49, 0x3ED8
n_03e49:
        ifd     TEST
        addq.l  #1,test_views
        endc
        tst.b   v16                     ; drawn in 16 bits: see rt/view16.s
        bgt     p16_show
        sf      v16
        jsr     p16_picture             ; or still to be made of such a one
        jsr     v_drop
        movem.l d2-d5/a2-a3,-(a7)
.g1     move.w  G-(GFXD+$aee+1),d5      ; bytes of a row, unless there is no `ret` there
        GREL    .g1+2
.g2     move.l  #G-(GFXC+$888),a0
        GREL    .g2+2
        moveq   #0,d6
        move.w  d5,d6
        neg.l   d6
        cmp.b   #$c3,(a0,d6.l)
        beq.s   .cut
        move.w  #320,d5
.cut    lsr.w   #2,d5
.g3     move.w  G-(GFXD+$94e+1),d4      ; where the bottom row goes
        GREL    .g3+2
.g4     add.w   G-(GFXD+$383a+1),d4
        GREL    .g4+2
.g5     move.w  G-(GFXD+$af0+1),d3      ; rows from here
        GREL    .g5+2
.g6     sub.w   G-(GFXD+$3dfa+1),d3     ; to above here
        GREL    .g6+2
        bgt.s   .some
        moveq   #1,d3
.some   subq.w  #1,d3
.g7     move.w  G-(GFXD+$af0+1),d2
        GREL    .g7+2
        ext.l   d2
        add.l   d2,d2
        neg.l   d2
.g8     add.l   #G-(GFXD+$95c+1),d2
        GREL    .g8+2
        move.l  d2,a3                   ; the row's place in the picture
.row    move.w  (a3),d6
        addq.l  #2,a3
        and.l   #$ffff,d6
        neg.l   d6
.g9     add.l   #G-($4d240+3),d6        ; its first four bytes
        GREL    .g9+2
        move.l  d6,a2
        moveq   #0,d6
        move.w  d4,d6
        moveq   #0,d7
        move.w  d5,d7
        beq.s   .next
        move.l  v_vram,a1
        lea     (a1,d6.l*4),a1
        subq.w  #1,d7
.long   move.l  (a2),d6
        subq.l  #4,a2
        ror.w   #8,d6
        swap    d6
        ror.w   #8,d6
        move.l  d6,(a1)+
        dbra    d7,.long
        moveq   #0,d6
        move.w  d4,d6
        moveq   #0,d7
        move.w  d5,d7
        bsr     markrange
.next   add.w   #80,d4
        dbra    d3,.row
        move.w  #1,v_state              ; the last plane's map mask
        movem.l (a7)+,d2-d5/a2-a3
        rts

; ---- scaled pictures -------------------------------------------------------------------
; The program makes x86 code for a row; the same, as 68030 code: a0 = the row's first byte,
; a1 = just behind the first byte to write, a3 = the 16 colours, d7 = 15, d6 = scratch.
SCALE   equ     G-(GFXD+$b38+1)

; Two pixels in a byte.  cx = how many to write.  DOS: 0x4A71
n_04a71:
        movem.l d2-d5/a2-a3,-(a7)
        lea     scalecode,a1
        subq.w  #1,d2
        moveq   #0,d3                   ; dx
.at     move.w  SCALE,d4
        GREL    .at+2
.at2    move.w  G-(GFXD+$b1c+1),d6
        GREL    .at2+2
        lsr.w   #1,d6
.at3    move.b  d6,G-(GFXD+$dc0)        ; bytes from row to row
        GREL    .at3+2
        moveq   #-1,d5                  ; the pixel in d6
.pixel  move.w  d3,d6
        lsr.w   #8,d6
        cmp.w   d5,d6
        beq.s   .same
        move.w  d6,d5
        lsr.w   #1,d6
        beq.s   .first
        neg.w   d6
        move.w  #$1c28,(a1)+            ; move.b -n(a0),d6
        move.w  d6,(a1)+
        bra.s   .got
.first  move.w  #$1c10,(a1)+            ; move.b (a0),d6
.got    btst    #0,d5
        bne.s   .odd
        move.w  #$e80e,(a1)+            ; lsr.b #4,d6
        bra.s   .write
.odd    move.w  #$cc47,(a1)+            ; and.w d7,d6
.write  move.w  #$1c33,(a1)+            ; move.b (a3,d6.w),d6
        move.w  #$6000,(a1)+
.same   move.w  #$1306,(a1)+            ; move.b d6,-(a1)
        add.w   d4,d3
        dbra    d2,.pixel
        move.w  #$4e75,(a1)
        ICACHE
        lea     scalekind,a1
        clr.w   (a1)
        movem.l (a7)+,d2-d5/a2-a3
        rts

; One pixel in a byte, no colours to look up.  DOS: 0x4AFA
n_04afa:
        movem.l d2-d5/a2-a3,-(a7)
        lea     scalecode,a1
.at     move.w  G-(GFXD+$b26+1),d2      ; how many
        GREL    .at+2
.at2    move.w  G-(GFXD+$b1c+1),d6
        GREL    .at2+2
.at3    move.b  d6,G-(GFXD+$dc0)
        GREL    .at3+2
.at4    move.w  SCALE,d4
        GREL    .at4+2
.at5    lea     G-(GFXD+$b3e+1),a2      ; what is cut off on the left, in pixels: then in bytes
        GREL    .at5+2
        move.w  (a2),d6
        beq.s   .whole
        muls.w  d4,d6
        lsr.l   #8,d6
        move.w  d6,(a2)
.whole  moveq   #0,d5                   ; the byte we stand at
        cmp.w   #$100,d4
        bcs.s   .grow
        moveq   #0,d3
.byte   bsr.s   .fetch
        move.w  #$1306,(a1)+            ; move.b d6,-(a1)
        addq.w  #1,d5
        add.w   d4,d3
        sub.w   #$100,d3
        move.w  d3,d6
        lsr.w   #8,d6
        beq.s   .there
        cmp.b   #1,d6
        bgt.s   .far
        addq.w  #1,d5
        sub.w   #$100,d3
        bra.s   .there
.far    ext.w   d6
        add.w   d6,d5
        and.w   #$ff,d3
.there  subq.w  #1,d2
        bne.s   .byte
        bra.s   .end
.grow   moveq   #0,d3
.more   bsr.s   .fetch
        addq.w  #1,d5
.again  move.w  #$1306,(a1)+
        subq.w  #1,d2
        add.b   d4,d3
        bcc.s   .again
        tst.w   d2
        bgt.s   .more
.end    move.w  #$4e75,(a1)
        ICACHE
        lea     scalekind,a1
        move.w  #1,(a1)
        movem.l (a7)+,d2-d5/a2-a3
        rts
.fetch  move.w  d5,d6
        beq.s   .zero
        neg.w   d6
        move.w  #$1c28,(a1)+
        move.w  d6,(a1)+
        rts
.zero   move.w  #$1c10,(a1)+
        rts

; A row, by that code.  DOS: 0x4BA4 (0x85:0x1554)
n_04ba4:
        move.l  a3,-(a7)
        moveq   #0,d7
        move.w  d4,d7
        neg.l   d7
        lea     $7fff(a2,d7.l),a0       ; DS:SI
        moveq   #0,d7
        move.w  d5,d7
        neg.l   d7
        lea     1(a3),a1
        add.l   #$7fff,a1
        add.l   d7,a1                   ; just behind ES:DI
        lea     scalecolours,a3
        tst.w   scalekind
        bne.s   .go
        move.l  a1,-(a7)                ; the 16 colours at SS:BX, the first one first
        moveq   #0,d7
        move.w  d1,d7
        neg.l   d7
.at     add.l   #G-GFXD+1,d7
        GREL    .at+2
        move.l  d7,a1
        rept    4
        move.w  -(a1),d6
        ror.w   #8,d6
        move.w  d6,(a3)+
        move.w  -(a1),d6
        ror.w   #8,d6
        move.w  d6,(a3)+
        endr
        lea     -16(a3),a3
        move.l  (a7)+,a1
.go     moveq   #0,d6
        moveq   #15,d7
        jsr     scalecode
        move.l  (a7)+,a3
        rts

; ---- textures --------------------------------------------------------------------------
; Runs and copies, every byte through a table in the engine's code segment: DS:SI to ES:DI,
; cx = how many bytes to read, bx = the table.  DOS: 0x954D
n_0954d:
        move.w  d4,d6
        add.w   d2,d6
        move.w  d6,g_bp
        bcs     .rts                    ; bp wraps: nothing is left to read
        moveq   #3,d3
        movem.l d1/a2-a3,-(a7)
        moveq   #0,d6
        move.w  d4,d6
        neg.l   d6
        lea     $7fff(a2,d6.l),a0
        addq.l  #1,a0                   ; just behind DS:SI
        moveq   #0,d6
        move.w  d5,d6
        neg.l   d6
        lea     $7fff(a3,d6.l),a1
        addq.l  #1,a1
        movem.l a0/a1,-(a7)
        moveq   #0,d6
        move.w  d1,d6
        neg.l   d6
.at     add.l   #G-(ENGC+255),d6
        GREL    .at+2
        move.l  d6,a2                   ; the table's last byte
        moveq   #0,d6
        move.w  d2,d6
        move.l  a0,a3
        sub.l   d6,a3                   ; the last byte to read
        moveq   #0,d6
        bra.s   .in
.loop   bsr.s   .run
.copy   moveq   #0,d2                   ; so many bytes that differ
        move.b  -(a0),d2
        bne.s   .lits
        bsr.s   .count
.lits   subq.w  #1,d2
.lit    move.b  -(a0),d6
        not.b   d6
        move.b  (a2,d6.w),-(a1)
        dbra    d2,.lit
.in     cmp.l   a3,a0
        bhi.s   .loop
        movem.l (a7)+,d2/d6             ; where we started
        sub.l   a0,d2
        add.w   d2,d4
        sub.l   a1,d6
        add.w   d6,d5
        movem.l (a7)+,d1/a2-a3
        moveq   #0,d2
.rts    rts
; one run
.run    moveq   #0,d2
        move.b  -(a0),d2
        subq.w  #1,d2
        beq.s   .rts
        bcs.s   .long
        subq.w  #1,d2
        beq.s   .many
        addq.w  #2,d2
.fill   move.b  -(a0),d6
        not.b   d6
        move.b  (a2,d6.w),d7
        subq.w  #1,d2
        bcs.s   .rts
.same   move.b  d7,-(a1)
        dbra    d2,.same
        rts
.long   bsr.s   .count
        bra.s   .fill
.many   moveq   #0,d1                   ; so many runs without copies between them
        move.b  -(a0),d1
        bne.s   .next
        bsr.s   .count
        move.w  d2,d1
.next   subq.w  #1,d1
.one    cmp.l   a3,a0
        bls.s   .out
        cmp.b   #2,-1(a0)
        beq.s   .bad
        bsr.s   .run
        dbra    d1,.one
.out    rts
.bad    illegal
; a count of 12 bits, or 16
.count  move.b  -(a0),d6
        beq.s   .four
        move.w  d6,d2
        lsl.w   #4,d2
        move.b  -(a0),d6
        or.w    d6,d2
        rts
.four   moveq   #0,d2
        rept    4
        lsl.w   #4,d2
        move.b  -(a0),d6
        or.b    d6,d2
        endr
        rts

; ---- the glue around the engine ----------------------------------------------------------
; What the processor is: UW2 wants a 386.  DOS: 0x24300
n_24300: move.w #$386,d0
        move.w  #$386,$7fff-1-$110(a2)
        rts

; The joystick: there is none.  DOS: 0x2452D
n_2452d: moveq  #0,d2
        moveq   #0,d4
        move.w  #$201,d3
        rts

; Around a call of compiled code from inside the engine DOS puts the engine's stack away,
; since the engine starts again at its top; the translation's stack goes on.  What is left:
; DS and ES.  DOS: 0x2510D, 0x25134
n_2510d:
n_25134:
        move.l  #ENGS,d6
        move.w  d6,g_ds
        move.w  d6,g_es
        SEGA    a2
        move.l  a2,a3
        rts

; ---- pictures by the row -----------------------------------------------------------------
; A list at SS:SI: line, first and last column, where its pixels are; a line with bit 15 ends it.  DOS goes through each row
; four times, a plane each, and asks the VGA for every byte; here its pixels lie side by side.
; 0x8D33: from the video memory, 0 is transparent; 0x8BC8: from there, all of it.
n_08bc8:
        moveq   #-1,d7
        bra.s   rows_vga
n_08d33:
        moveq   #0,d7
rows_vga:
        movem.l d0-d5/a2-a5,-(a7)
        move.w  d7,-(a7)
        moveq   #0,d6
        move.w  d4,d6
        neg.l   d6
        add.l   #G-(GFXD+1),d6
        move.l  d6,a4
        sub.l   a5,a5                   ; the last row's end: none yet
.row    bsr     rows_line               ; d1 first column, d2 pixels, d3 the source, d5 the line's address
        bcs     .end
        move.l  a4,a5
        cmp.w   #16,v_state             ; from the latch: byte by byte
        bcc     .slow
        bsr     rows_place              ; a1 a2 d0
        tst.b   v_held
        beq.s   .free
        moveq   #0,d6                   ; the source may be on the screen, too
        move.w  d3,d6
        move.l  d2,d7
        addq.l  #3,d7
        lsr.l   #2,d7
        jsr     v_claim
.free   move.l  v_vram,a0
        lea     (a0,d3.l*4),a0
        tst.w   (a7)
        bne     .whole
.block  bsr     rows_block              ; d7 pixels up to the block's end
        moveq   #0,d4                   ; not 0 when something was written
        move.w  d7,-(a7)
        lsr.w   #2,d7
        bra.s   .in
.four   move.l  (a0)+,d6
        beq.s   .none
        move.l  d6,d4
        move.l  d6,d5                   ; is a byte of it 0?
        sub.l   #$01010101,d5
        not.l   d6
        and.l   d6,d5
        not.l   d6
        and.l   #$80808080,d5
        bne.s   .bytes
        move.l  d6,(a1)+
        dbra    d7,.four
        bra.s   .rest
.bytes  rept    4
        rol.l   #8,d6
        tst.b   d6
        beq.s   *+4
        move.b  d6,(a1)
        addq.l  #1,a1
        endr
        dbra    d7,.four
        bra.s   .rest
.none   addq.l  #4,a1
.in     dbra    d7,.four
.rest   moveq   #3,d7
        and.w   (a7)+,d7
        bra.s   .in1
.one    move.b  (a0)+,d6
        beq.s   .skip
        move.b  d6,(a1)
        moveq   #1,d4
.skip   addq.l  #1,a1
.in1    dbra    d7,.one
        tst.l   d4
        beq.s   .unseen
        st      (a2)
        st      v_new
.unseen addq.l  #1,a2
        tst.l   d2
        bne     .block
        bra     .row
.whole  bsr     rows_block
        move.w  d7,d6
        lsr.w   #2,d6
        bra.s   .in4
.long   move.l  (a0)+,(a1)+
.in4    dbra    d6,.long
        moveq   #3,d6
        and.w   d7,d6
        bra.s   .in5
.byte   move.b  (a0)+,(a1)+
.in5    dbra    d6,.byte
        st      (a2)+
        st      v_new
        tst.l   d2
        bne     .whole
        bra     .row
; as DOS does it
.slow   moveq   #0,d0                   ; the plane it comes from
        subq.w  #1,d2
.plane  moveq   #3,d6
        and.w   d1,d6
        moveq   #16,d7
        bset    d6,d7
        move.w  d7,v_state
        move.w  d0,v_plane
        movem.w d2-d3/d5,-(a7)
        lsr.w   #2,d2
        move.w  d1,d6
        lsr.w   #2,d6
        add.w   d6,d5
.next   move.w  d3,d6
        addq.w  #1,d3
        bsr     rt_v_get
        tst.b   d7
        bne.s   .put
        tst.w   6(a7)
        bne.s   .put
        addq.w  #1,d5
        bra.s   .on
.put    bsr     rt_v_put
.on     dbra    d2,.next
        movem.w (a7)+,d2-d3/d5
        addq.w  #1,d1
        addq.w  #1,d0
        cmp.w   #4,d0
        beq     .row
        dbra    d2,.plane
        bra     .row
; what the last row leaves in the VGA, and the bit mask's register
.end    move.l  a5,d6
        beq.s   .mask
        addq.l  #8,a5
        move.w  -2(a5),d1
        move.w  -4(a5),d2
        sub.w   d1,d2                   ; pixels less one
        moveq   #3,d0
        cmp.w   d0,d2
        bcc.s   .all
        move.w  d2,d0
.all    move.w  d0,v_plane              ; the last plane read,
        add.w   d0,d1
        moveq   #3,d6
        and.w   d1,d6
        moveq   #0,d7
        bset    d6,d7
        moveq   #16,d6
        and.w   v_state,d6
        or.w    d6,d7
        move.w  d7,v_state              ; and written
        sub.w   d0,d2
        move.w  d2,G-(GFXD+$55e8+1)     ; what its count comes down to
        lsr.w   #2,d2
        moveq   #0,d6
        move.w  -6(a5),d6
        add.w   d2,d6                   ; the last address that was read
        move.l  v_vram,a0
        move.l  (a0,d6.l*4),v_latch
.mask
        ifd     FALCON
        move.b  v_plane+1,gfx+4
        move.b  #8,gfx_i                ; 0x3CE: 8, 0x3CF: all bits
        st      gfx+8
        moveq   #15,d6
        and.w   v_state,d6
        moveq   #3,d7
        and.b   gfx+5,d7
        subq.b  #1,d7
        bne.s   .mode
        or.w    #16,d6
.mode   move.w  d6,v_state
        endc
        addq.l  #2,a7
        movem.l (a7)+,d0-d5/a2-a5
        rts
; the row at a4 -> d1 its first column, d2 how many pixels, d3 the last word, d5 the line's address; a4 the next.
; Carry: the list is at its end.  Changes d6 d7 a0
rows_line:
        move.w  (a4),d6
        add.w   d6,d6
        bcs.s   .rts
        moveq   #0,d7
        move.w  d6,d7
        move.l  #G-(GFXD+$36ac+1),a0
        sub.l   d7,a0
        moveq   #0,d5
        move.w  (a0),d5
        move.w  d5,G-(GFXD+$55e2+1)
        moveq   #0,d1
        move.w  -2(a4),d1
        moveq   #0,d2
        move.w  -4(a4),d2
        sub.w   d1,d2
        addq.w  #1,d2
        moveq   #0,d3
        move.w  -6(a4),d3
        subq.l  #8,a4
        moveq   #0,d6                   ; no carry
.rts    rts
; where it goes: d0 its place in the video memory, a pixel a byte, a1 the same as a pointer, a2 its block's flag.
; Changes d6 d7 a0
rows_place:
        moveq   #0,d6
        move.w  d1,d6
        lsr.w   #2,d6
        add.w   d5,d6
        moveq   #3,d0
        and.w   d1,d0
        move.l  d0,d7
        add.l   d2,d7
        addq.l  #3,d7
        lsr.l   #2,d7
        jsr     v_claim
        lsl.l   #2,d6
        add.l   d6,d0
        move.l  v_vram,a1
        add.l   d0,a1
        move.l  d0,d6
        lsr.l   #5,d6
        move.l  v_map,a2
        add.l   d6,a2
        rts
; d7 = as many of the d2 pixels from place d0 on as are in one block; d0 and d2 go on
rows_block:
        moveq   #31,d7
        and.w   d0,d7
        neg.w   d7
        add.w   #32,d7
        cmp.w   d2,d7
        bls.s   .some
        move.w  d2,d7
.some   add.l   d7,d0
        sub.l   d7,d2
        rts
; from the segment [0x55EC], 0 is transparent.  DOS: 0x8AB7
n_08ab7:
        movem.l d0-d5/a2-a5,-(a7)
        moveq   #0,d6
        move.w  d4,d6
        neg.l   d6
        add.l   #G-(GFXD+1),d6
        move.l  d6,a4
        moveq   #0,d6
        move.w  G-(GFXD+$55ec+1),d6
        SEGA    a5
.row    bsr     rows_line
        bcs     .end
        move.w  4(a4),G-(GFXD+$55e6+1)
        move.w  v_state,d4
        moveq   #3,d6                   ; the map mask at the end: the plane of the fourth column
        add.w   d1,d6
        and.w   #3,d6
        moveq   #0,d7
        bset    d6,d7
        moveq   #16,d6
        and.w   d4,d6
        or.w    d6,d7
        move.w  d7,v_state
        bsr     rows_place
        move.l  a5,a0
        add.l   #$8000,a0
        sub.l   d3,a0                   ; just behind its first byte
        cmp.w   #16,d4
        bcc.s   .latch
.block  bsr     rows_block
        moveq   #0,d4
        bra.s   .in
.one    move.b  -(a0),d6
        beq.s   .skip
        move.b  d6,(a1)
        moveq   #1,d4
.skip   addq.l  #1,a1
.in     dbra    d7,.one
        tst.w   d4
        beq.s   .unseen
        st      (a2)
        st      v_new
.unseen addq.l  #1,a2
        tst.l   d2
        bne     .block
        bra     .row
; from the latch: what the four bytes of an address have there
.latch  lea     v_latch,a3
.next   move.b  -(a0),d6
        beq.s   .not
        moveq   #3,d7
        and.w   d0,d7
        move.b  (a3,d7.w),(a1)
        move.l  d0,d6
        lsr.l   #5,d6
        move.l  v_map,a2
        st      (a2,d6.l)
        st      v_new
.not    addq.l  #1,a1
        addq.l  #1,d0
        subq.l  #1,d2
        bne.s   .next
        bra     .row
.end    movem.l (a7)+,d0-d5/a2-a5
        rts

scalekind: dc.w 0
scalecolours: ds.b 16
        cnop    0,4
scalecode: ds.w 4100
