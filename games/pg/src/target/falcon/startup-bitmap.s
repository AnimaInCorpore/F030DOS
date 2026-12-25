; Selected bitmap-1 creation at 12FEC. Fixture owns a distinct physical
; 555*426 byte bitmap; virtual address 230000 is a target representation.
; Only the observed successful case is implemented; other calls fail explicitly.
        section text,code
        xdef sub_00012A82_bitmap
sub_00012A82_bitmap:
        movem.l d4-d7/a0-a6,-(sp)
        movea.l a0,a6
        cmpi.l #20,d0
        bne pg_bitmap_unproven
        cmpi.l #20,d1
        bne pg_bitmap_unproven
        cmpi.l #574,d2
        bne pg_bitmap_unproven
        cmpi.l #445,d3
        bne pg_bitmap_unproven
; Bitmap 0 must be occupied, bitmap 1 free; the selected owner list must
; have a free entry in slot 1. Dimensions and caller ECX are selected scope.
        movea.l a6,a1
        adda.l #$c3c4,a1
        moveq #0,d7
        move.b (a1),d7
        or.b 1(a1),d7
        or.b 2(a1),d7
        or.b 3(a1),d7
        beq pg_bitmap_unproven
        adda.l #20,a1
        moveq #0,d7
        move.b (a1),d7
        or.b 1(a1),d7
        or.b 2(a1),d7
        or.b 3(a1),d7
        bne pg_bitmap_unproven
        movea.l a6,a2
        adda.l #$cc64,a2
        cmpi.b #$ff,(a2)
        beq pg_bitmap_unproven
        cmpi.b #$ff,1(a2)
        bne pg_bitmap_unproven
; Zero every allocated pixel, even when the backing memory was previously dirty.
        lea pg_bitmap_pixels,a0
        move.l #236430,d7
.clear:
        clr.b (a0)+
        subq.l #1,d7
        bne .clear
; LE virtual pixel pointer and inclusive dimensions 554/425.
        move.b #0,(a1)+
        move.b #0,(a1)+
        move.b #$23,(a1)+
        clr.b (a1)+
        move.b #$2a,(a1)+
        move.b #2,(a1)+
        clr.b (a1)+
        clr.b (a1)+
        move.b #$a9,(a1)+
        move.b #1,(a1)+
        clr.b (a1)+
        clr.b (a1)+
        moveq #7,d7
.clear_tail:
        clr.b (a1)+
        dbra d7,.clear_tail
; Original sub_00047878 records x0/y0/x1/y1 in object-2 at C884.
        movea.l a6,a1
        adda.l #$c884,a1
        move.b #20,(a1)+
        clr.b (a1)+
        clr.b (a1)+
        clr.b (a1)+
        move.b #20,(a1)+
        clr.b (a1)+
        clr.b (a1)+
        clr.b (a1)+
        move.b #$3e,(a1)+
        move.b #2,(a1)+
        clr.b (a1)+
        clr.b (a1)+
        move.b #$bd,(a1)+
        move.b #1,(a1)+
        clr.b (a1)+
        clr.b (a1)
        move.b #1,1(a2)
; Original caller stores bitmap index in 28EE4 after the call.
        movea.l a6,a1
        adda.l #$28ee4,a1
        move.b #1,(a1)
        moveq #1,d0
        moveq #1,d1
        moveq #1,d2
        move.l #554,d3
        movem.l (sp)+,d4-d7/a0-a6
        rts
; Translate the sole supported virtual bitmap address to its real storage.
; d0=virtual pixel pointer; a0=physical pointer. Preserve d0.
pg_bitmap_address:
        cmpi.l #$270000,d0
        blo .map_view
        cmpi.l #$2bb000,d0
        bhs pg_bitmap_unproven
        movea.l #pg_backbuffer_pixels,a0
        adda.l d0,a0
        suba.l #$270000,a0
        rts
.map_view:
        cmpi.l #$230000,d0
        blo pg_bitmap_unproven
        cmpi.l #$269b8e,d0
        bhs pg_bitmap_unproven
        movea.l #pg_bitmap_pixels,a0
        adda.l d0,a0
        suba.l #$230000,a0
        rts
        section bss,bss
        even
pg_bitmap_pixels: ds.b 236430
pg_backbuffer_pixels: ds.b 307200
        even
        section text,code
