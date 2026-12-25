        section text,code
        xdef sub_00037216_setup
; DOS PANZER.EXE SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; Selected normal Poland inline range 37224..373B9, success path.
; a0=arena, a1=108-byte frame; pg_open is an explicit stream seam.
sub_00037216_setup:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        subq.l #4,sp
        movea.l a6,a0
        adda.l #$1ddc4,a0
        move.b #1,(a0)+
        move.b #1,(a0)
        movea.l a6,a0
        adda.l #$f4dc,a0
        move.w #$ef,d4
.clear_first:
        clr.b (a0)+
        dbra d4,.clear_first
        movea.l a6,a0
        adda.l #$1058c,a0
        move.w #$ef,d4
.clear_second:
        clr.b (a0)+
        dbra d4,.clear_second
        movea.l a6,a0
        adda.l #$11c54,a0
        move.w #$4c8f,d4
.clear_units:
        clr.b (a0)+
        dbra d4,.clear_units
        movea.l a6,a0
        adda.l #$cc28,a0
        movea.l a6,a1
        adda.l #$137c,a1
        moveq #16,d4
.template:
        move.b (a1)+,(a0)+
        dbra d4,.template
; Reverse the digits into four temporary bytes, then copy forward to the
; original local buffer and backward into the template's numeric field.
        movea.l a6,a0
        adda.l #$28eed,a0
        moveq #0,d0
        move.b (a0),d0
        movea.l sp,a4
        moveq #0,d7
.digit:
        divu.w #10,d0
        swap d0
        addi.b #48,d0
        move.b d0,(a4)+
        addq.l #1,d7
        swap d0
        andi.l #$ffff,d0
        bne .digit
        movea.l a5,a1
        adda.l #$38,a1
        movea.l a6,a0
        adda.l #$cc28+11,a0
        move.l d7,d4
.copy_digits:
        move.b -(a4),d1
        move.b d1,(a1)+
        subq.l #1,d4
        bne .copy_digits
        clr.b (a1)
; For three digits, place rightmost at template offset 11 first.
        movea.l a1,a2
        subq.l #1,a2
        move.l d7,d4
.place_digits:
        move.b (a2),d1
        move.b d1,(a0)
        subq.l #1,a2
        subq.l #1,a0
        subq.l #1,d4
        bne .place_digits
        move.b d7,$64(a5)
        move.b d7,$60(a5)
        movea.l a6,a0
        adda.l #$1dd72,a0
        movea.l a6,a1
        adda.l #$1d34c,a1
        bsr sub_00060907
        movea.l a6,a1
        adda.l #$cc28,a1
        bsr sub_00060926
        bsr pg_open
        movea.l a6,a0
        adda.l #$21a4,a0
        move.b d0,(a0)+
        lsr.l #8,d0
        move.b d0,(a0)+
        lsr.l #8,d0
        move.b d0,(a0)+
        lsr.l #8,d0
        move.b d0,(a0)
        addq.l #4,sp
        movem.l (sp)+,d0-d7/a0-a6
        rts
