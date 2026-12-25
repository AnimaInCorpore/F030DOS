        section text,code
        xdef sub_00012A82_viewport
        xdef sub_00012A82_viewport_first
; Selected successful startup call to 4806D and store at 1301C..13026.
; a0=arena,d0=bitmap index. Output d0=row; preserve other registers.
; Errors and other calling contexts must not enter this bounded path.
sub_00012A82_viewport_first:
        bsr sub_0004806D_selected
        movem.l a0,-(sp)
        adda.l #$ccb6,a0
        move.b d0,(a0)
        movem.l (sp)+,a0
        rts
sub_00012A82_viewport:
        bsr sub_0004806D_selected
        movem.l a0,-(sp)
        adda.l #$28ee8,a0
        move.b d0,(a0)
        movem.l (sp)+,a0
        rts
sub_0004806D_selected:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6
        andi.l #$ff,d0
        cmpi.l #30,d0
        bhs pg_viewport_unproven
        move.l d0,d5
        mulu.w #20,d0
        movea.l a6,a3
        adda.l #$c3c4,a3
        adda.l d0,a3
        move.l d0,d6
        addi.l #$1ec3c4,d6
        moveq #0,d7
        move.b (a3),d7
        or.b 1(a3),d7
        or.b 2(a3),d7
        or.b 3(a3),d7
        beq pg_viewport_unproven
        moveq #0,d4
.find:
        move.l d4,d0
        mulu.w #20,d0
        movea.l a6,a1
        adda.l #$c61c,a1
        adda.l d0,a1
        moveq #0,d7
        move.b (a1),d7
        or.b 1(a1),d7
        or.b 2(a1),d7
        or.b 3(a1),d7
        beq .free
        addq.l #1,d4
        cmpi.l #30,d4
        blo .find
        bra pg_viewport_unproven
.free:
        move.l d6,d7
        move.b d7,(a1)+
        lsr.l #8,d7
        move.b d7,(a1)+
        lsr.l #8,d7
        move.b d7,(a1)+
        lsr.l #8,d7
        move.b d7,(a1)
        movea.l a6,a1
        adda.l #$cc46,a1
        adda.l d4,a1
        move.b d5,(a1)
        moveq #0,d2
        move.b 5(a3),d2
        lsl.w #8,d2
        move.b 4(a3),d2
        moveq #0,d3
        move.b 9(a3),d3
        lsl.w #8,d3
        move.b 8(a3),d3
        moveq #0,d0
        moveq #0,d1
        movea.l a6,a0
        bsr sub_00048105
        move.l d4,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
