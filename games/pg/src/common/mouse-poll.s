        section text,code
        xdef sub_00046E7D
; DOS PANZER.EXE SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; Selected sample/format/RNG path. a0=arena; a1=five-byte destination;
; d0=logical DOS destination identity, returned in d0. Other target regs
; preserved. pg_mouse_sample fills five little-endian dwords at a0.
; DOS ESI's stack-relative clobber and driver/timer behavior are not claimed.
sub_00046E7D:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        move.l d0,d6
        lea -20(sp),sp
        movea.l sp,a0
        bsr pg_mouse_sample
        movea.l sp,a2
        move.b 8(a2),d0
        move.b 12(a2),d1
        add.b d1,d1
        add.b d1,d0
        move.b d0,(a5)+
        move.b (a2),(a5)+
        move.b 1(a2),(a5)+
        move.b 4(a2),(a5)+
        move.b 5(a2),(a5)
        movea.l a6,a0
        bsr sub_0006337B
        move.l d6,d0
        lea 20(sp),sp
        movem.l (sp)+,d1-d7/a0-a6
        rts
