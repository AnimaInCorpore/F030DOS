; Fixture stages 56 private-case pixels in/out of the target bitmap buffer.
        section text,code
startup_fill_fixture:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        adda.l #$30000,a0
        lea pg_bitmap_pixels,a1
        moveq #55,d4
.copy_in:
        move.b (a0)+,(a1)+
        dbra d4,.copy_in
        movem.l (sp)+,d0-d7/a0-a6
        bsr sub_00048174
        movem.l d0-d7/a0-a6,-(sp)
        adda.l #$30000,a0
        lea pg_bitmap_pixels,a1
        moveq #55,d4
.copy_out:
        move.b (a1)+,(a0)+
        dbra d4,.copy_out
        movem.l (sp)+,d0-d7/a0-a6
        rts
