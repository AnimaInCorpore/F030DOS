; Selected startup graphics table initialization and back-buffer rectangles.
; Physical back-buffer storage is a Falcon fixture seam, not a DOS heap port.
        section text,code
        xdef sub_0001039E_graphics
sub_0001039E_graphics:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
; sub_000476CD clears 30 bitmap and 30 viewport records, fills both maps FF.
        movea.l a6,a1
        adda.l #$c3c4,a1
        move.w #299,d7
.clear_bitmap:
        clr.w (a1)+
        dbra d7,.clear_bitmap
        movea.l a6,a1
        adda.l #$c61c,a1
        move.w #299,d7
.clear_viewports:
        clr.w (a1)+
        dbra d7,.clear_viewports
        movea.l a6,a1
        adda.l #$cc46,a1
        moveq #59,d7
.clear_maps:
        move.b #$ff,(a1)+
        dbra d7,.clear_maps
; Selected 640x480 back buffer, separate from the 555x426 map bitmap.
        lea pg_backbuffer_pixels,a1
        move.l #307200,d7
.clear_pixels:
        clr.b (a1)+
        subq.l #1,d7
        bne .clear_pixels
        movea.l a6,a1
        adda.l #$c3c4,a1
; LE logical pixel pointer 270000 and maxima 639/479.
        clr.b (a1)+
        clr.b (a1)+
        move.b #$27,(a1)+
        clr.b (a1)+
        move.b #$7f,(a1)+
        move.b #2,(a1)+
        clr.b (a1)+
        clr.b (a1)+
        move.b #$df,(a1)+
        move.b #1,(a1)+
        clr.b (a1)+
        clr.b (a1)+
        moveq #7,d7
.clear_desc_tail:
        clr.b (a1)+
        dbra d7,.clear_desc_tail
; Bounds row zero holds (0,0,639,479), owner index 0.
        movea.l a6,a1
        adda.l #$c874,a1
        moveq #7,d7
.clear_origin:
        clr.b (a1)+
        dbra d7,.clear_origin
        move.b #$7f,(a1)+
        move.b #2,(a1)+
        clr.b (a1)+
        clr.b (a1)+
        move.b #$df,(a1)+
        move.b #1,(a1)+
        clr.b (a1)+
        clr.b (a1)
        movea.l a6,a1
        adda.l #$cc64,a1
        clr.b (a1)
        movea.l a6,a1
        adda.l #$ccb7,a1
        clr.b (a1)
; Full viewport row 0, then four measured strip rectangles.
        movea.l a6,a0
        moveq #0,d0
        bsr sub_0004806D_selected
        movea.l a6,a1
        adda.l #$ccb8,a1
        move.b d0,(a1)
        moveq #0,d0
        move.l #446,d1
        move.l #639,d2
        move.l #479,d3
        bsr pg_backbuffer_rectangle
        movea.l a6,a1
        adda.l #$ccbc,a1
        move.b d0,(a1)
        moveq #0,d0
        moveq #20,d1
        moveq #19,d2
        move.l #445,d3
        bsr pg_backbuffer_rectangle
        movea.l a6,a1
        adda.l #$28ee7,a1
        move.b d0,(a1)
        moveq #0,d0
        moveq #0,d1
        move.l #574,d2
        moveq #19,d3
        bsr pg_backbuffer_rectangle
        movea.l a6,a1
        adda.l #$28ee6,a1
        move.b d0,(a1)
        move.l #575,d0
        moveq #0,d1
        move.l #639,d2
        move.l #445,d3
        bsr pg_backbuffer_rectangle
        movea.l a6,a1
        adda.l #$28eea,a1
        move.b d0,(a1)
        movem.l (sp)+,d0-d7/a0-a6
        rts
; Selected bitmap 0 rectangle, input d0/d1/d2/d3 bounds, returns first row.
pg_backbuffer_rectangle:
        movem.l d1-d7/a0-a3,-(sp)
        move.l d0,d5
        move.l d1,d6
        move.l d2,d7
        moveq #0,d4
.scan:
        move.l d4,d0
        mulu.w #20,d0
        movea.l a6,a1
        adda.l #$c61c,a1
        adda.l d0,a1
        moveq #0,d0
        move.b (a1),d0
        or.b 1(a1),d0
        or.b 2(a1),d0
        or.b 3(a1),d0
        beq .free
        addq.l #1,d4
        cmpi.l #30,d4
        blo .scan
        bra pg_viewport_unproven
.free:
        move.b #$c4,(a1)+
        move.b #$c3,(a1)+
        move.b #$1e,(a1)+
        clr.b (a1)
        movea.l a6,a1
        adda.l #$cc46,a1
        adda.l d4,a1
        clr.b (a1)
        movea.l a6,a0
        move.l d5,d0
        move.l d6,d1
        move.l d7,d2
        bsr sub_00048105
        move.l d4,d0
        movem.l (sp)+,d1-d7/a0-a3
        rts
        section text,code
