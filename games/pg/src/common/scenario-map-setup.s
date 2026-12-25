        section text,code
        xdef sub_00037216_map_setup
; DOS SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; Selected normal inline range 37C50..37CB3, a0=arena, a1=loader frame.
; The original map-loader call is outside this alias. pg_close is a seam.
sub_00037216_map_setup:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        movea.l a6,a0
        adda.l #$21a4,a0
        bsr header_load32
        bsr pg_close
        movea.l a6,a0
        adda.l #$cc28,a0
        movea.l a6,a1
        adda.l #$13a4,a1
        moveq #14,d4
.copy:
        move.b (a1)+,(a0)+
        dbra d4,.copy
        movea.l a6,a0
        adda.l #$2b81,a0
        move.b (a0),d0
        movea.l a6,a0
        adda.l #$28ed9,a0
        move.b d0,(a0)
        moveq #0,d4
        move.b $64(a5),d4
        move.b d4,$60(a5)
        tst.l d4
        beq .done
        movea.l a5,a1
        adda.l #$38,a1
        adda.l d4,a1
        movea.l a6,a0
        adda.l #$cc28+9,a0
.digits:
        move.b -(a1),(a0)
        subq.l #1,a0
        subq.l #1,d4
        bne .digits
.done:
        movem.l (sp)+,d0-d7/a0-a6
        rts
