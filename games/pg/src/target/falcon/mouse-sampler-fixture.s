; N/A fixture binding of recovered sampler to formatter. The sampled block is
; copied into synthetic comparison memory; driver/IRQ production is open.
        section text,code
pg_mouse_sample:
        addq.b #1,mouse_sample_count
        movem.l d0/a0-a2,-(sp)
        movea.l a0,a1
        movea.l a6,a0
        bsr sub_00049C59_sample
        movea.l a6,a2
        adda.l #$30020,a2
        moveq #19,d0
.copy:
        move.b (a1)+,(a2)+
        dbra d0,.copy
        movem.l (sp)+,d0/a0-a2
        rts
        section bss,bss
mouse_sample_count: ds.b 1
        even
        section text,code
