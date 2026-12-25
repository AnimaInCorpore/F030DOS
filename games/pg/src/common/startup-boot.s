        section text,code
        xdef sub_00012A82_defaults
        xdef sub_00012A82_table_slot
; Selected inline writes in original sub_00012A82; see its function record.
; a0=object-2 arena; preserve all registers. Flags/outer function unproven.
; 13287..13299: writes two little-endian words, 6 then 4.
sub_00012A82_defaults:
        movem.l a0,-(sp)
        adda.l #$1dda4,a0
        move.b #4,(a0)+
        clr.b (a0)+
        move.b #6,(a0)+
        clr.b (a0)
        movem.l (sp)+,a0
        rts
; 138FF..13906: write selected table slot 1.
sub_00012A82_table_slot:
        movem.l a0,-(sp)
        adda.l #$21b9,a0
        move.b #1,(a0)
        movem.l (sp)+,a0
        rts
