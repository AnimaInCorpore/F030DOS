; N/A - strict replay of DOS-observed stream/allocator call contracts.
; These callbacks supply raw resource bytes and allocation identity, not tables.
pg_open:
        movem.l d1-d7/a0-a6,-(sp)
        moveq #1,d7
        bsr table_next_call
        movea.l 24(a1),a2
.path:
        move.b (a0)+,d6
        cmp.b (a2)+,d6
        bne failed
        tst.b d6
        bne .path
        bra table_adapter_return
pg_read:
        movem.l d1-d7/a0-a6,-(sp)
        moveq #2,d7
        bsr table_next_call
        cmp.l 8(a1),d0
        bne failed
        cmp.l 4(a1),d1
        bne failed
        cmp.l 16(a1),d2
        bne failed
        movea.l 24(a1),a2
        move.l 20(a1),d6
        beq table_adapter_return
.copy:
        move.b (a2)+,(a0)+
        subq.l #1,d6
        bne .copy
        bra table_adapter_return
pg_table_alloc:
        movem.l d1-d7/a0-a6,-(sp)
        moveq #3,d7
        bsr table_next_call
        cmp.l 4(a1),d0
        bne failed
        cmp.l 8(a1),d1
        bne failed
        mulu.w d1,d0
        move.l d0,d6
        lea state,a0
        adda.l 12(a1),a0
        suba.l #$1e0000,a0
        tst.l d6
        beq table_adapter_return
.zero:
        clr.b (a0)+
        subq.l #1,d6
        bne .zero
        bra table_adapter_return
pg_table_free:
        movem.l d1-d7/a0-a6,-(sp)
        moveq #4,d7
        bsr table_next_call
        cmp.l 16(a1),d0
        bne failed
        bra table_adapter_return
pg_close:
        movem.l d1-d7/a0-a6,-(sp)
        moveq #5,d7
        bsr table_next_call
        cmp.l 16(a1),d0
        bne failed
        bra table_adapter_return
table_next_call:
        movea.l table_cursor,a1
        cmpa.l table_end,a1
        bhs failed
        cmp.l (a1),d7
        bne failed
        addi.l #28,table_cursor
        rts
table_adapter_return:
        move.l 12(a1),d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
        section bss,bss
        even
table_cursor: ds.l 1
table_end: ds.l 1
        section text,code
