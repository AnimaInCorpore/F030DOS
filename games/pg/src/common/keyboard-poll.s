        section text,code
        xdef sub_00046DD5_no_key
; DOS PANZER.EXE SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; Selected no-key sub_00046DD5 branch. a0=arena; d0=0; other regs preserved.
; pg_keyboard_check returns the target input status, preserves a0 and d1-d7.
; Nonzero status is not implemented and must go to pg_input_unproven.
sub_00046DD5_no_key:
        movem.l d1-d7/a0-a6,-(sp)
        bsr pg_keyboard_check
        tst.l d0
        bne pg_input_unproven
        bsr sub_0006337B
        moveq #0,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts

        xdef sub_00046DD5
; Observed no-key, ordinary key and zero-prefix extended key paths.
; pg_keyboard_check/read are explicit target input adapters.
sub_00046DD5:
        movem.l d1-d7/a0-a6,-(sp)
        moveq #0,d3
        bsr pg_keyboard_check
        tst.l d0
        beq .rng
        bsr pg_keyboard_read
        move.l d0,d3
        tst.w d3
        bne .rng
        bsr pg_keyboard_read
        lsl.l #8,d0
        move.l d0,d3
.rng:
        bsr sub_0006337B
        move.l d3,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
