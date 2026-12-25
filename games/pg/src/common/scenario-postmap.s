        section text,code
        xdef sub_00037216_postmap
; DOS PANZER.EXE SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; Inline 37CB8..37CE2: selected map-to-objective setup, a0=arena.
; Native inline volatile registers are excluded; caller must preserve ordering.
sub_00037216_postmap:
        movem.l d0/a0,-(sp)
        adda.l #$2ae2,a0
        moveq #0,d0
        move.b (a0),d0
        divu.w #10,d0
        andi.l #$ffff,d0
        addq.l #1,d0
        cmpi.l #10,d0
        bls .store
        moveq #10,d0
.store:
        suba.l #$2ae2,a0
        adda.l #$28eee,a0
        move.b d0,(a0)
        movem.l (sp)+,d0/a0
        rts
