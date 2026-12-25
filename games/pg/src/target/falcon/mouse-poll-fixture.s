; N/A fixture sample adapter, not a target mouse driver.
        section text,code
pg_mouse_sample:
        movem.l d0-d1/a0-a1,-(sp)
        addq.b #1,mouse_sample_count
        movea.l mouse_sample_ptr,a1
        moveq #19,d0
.copy:
        move.b (a1)+,(a0)+
        dbra d0,.copy
        movem.l (sp)+,d0-d1/a0-a1
        rts
        section bss,bss
mouse_sample_count: ds.b 1
        even
mouse_sample_ptr: ds.l 1
        section text,code
