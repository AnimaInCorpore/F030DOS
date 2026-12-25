; Target-only selected export-11 adapter for a DOS-layout viewport record.
; a0=object arena, a1=chunky screen, d0=viewport index, d1..d4=destination
; rectangle. Returns 0 or -1; other registers preserved. This does not present
; to Videl or implement the DOS calling convention.
        section text,code
        xdef pg_present_viewport
pg_present_viewport:
        movem.l d1-d7/a0-a6,-(sp)
        lea -52(sp),sp
        movea.l sp,a4
        movea.l a0,a6
        movea.l a1,a5
        move.l d1,36(a4)
        move.l d2,40(a4)
        move.l d3,44(a4)
        move.l d4,48(a4)
        andi.l #$ff,d0
        cmpi.l #30,d0
        bhs .refuse
        mulu.w #20,d0
        movea.l a6,a3
        adda.l #$c61c,a3
        adda.l d0,a3
        movea.l a3,a0
        bsr pg_present_le32
; Only the DOS-observed back-buffer descriptor is currently supported.
        cmpi.l #$1ec3c4,d0
        bne .refuse
        movea.l a6,a2
        adda.l #$c3c4,a2
        movea.l a2,a0
        bsr pg_present_le32
        cmpi.l #$270000,d0
        bne .refuse
        bsr pg_bitmap_address
        move.l a0,(a4)
        movea.l a2,a0
        addq.l #4,a0
        bsr pg_present_le32
        cmpi.l #639,d0
        bne .refuse
        move.l d0,4(a4)
        movea.l a2,a0
        addq.l #8,a0
        bsr pg_present_le32
        cmpi.l #479,d0
        bne .refuse
        move.l d0,8(a4)
        clr.l 12(a4)
        movea.l a2,a0
        adda.l #16,a0
        bsr pg_present_le32
        tst.l d0
        bne .refuse
        clr.l 16(a4)
        moveq #0,d7
.copy_rect:
        movea.l a3,a0
        adda.l #4,a0
        adda.l d7,a0
        bsr pg_present_le32
        move.l d0,20(a4,d7.w)
        addq.l #4,d7
        cmpi.l #16,d7
        blo .copy_rect
        movea.l a4,a0
        movea.l a5,a1
        lea 20(a4),a2
        moveq #0,d0
        bsr gfx_copy_rect
        bra .done
.refuse:
        moveq #-1,d0
.done:
        lea 52(sp),sp
        movem.l (sp)+,d1-d7/a0-a6
        rts
pg_present_le32:
        moveq #0,d0
        move.b 3(a0),d0
        lsl.l #8,d0
        move.b 2(a0),d0
        lsl.l #8,d0
        move.b 1(a0),d0
        lsl.l #8,d0
        move.b (a0),d0
        rts
