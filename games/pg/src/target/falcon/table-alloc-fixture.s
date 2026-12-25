; N/A fixture adapter: replay measured allocation identities and sizes while
; reading real table bytes through GEMDOS. No production heap claim.
        section text,code
pg_table_alloc:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l fixture_alloc_cursor,a1
        cmpa.l #fixture_alloc_end,a1
        bhs pg_resource_error
        cmpi.l #1,(a1)
        bne pg_resource_error
        cmp.l 4(a1),d0
        bne pg_resource_error
        cmp.l 8(a1),d1
        bne pg_resource_error
        mulu.w d1,d0
        move.l d0,d6
        move.l 12(a1),d7
        adda.l #16,a1
        move.l a1,fixture_alloc_cursor
        lea state,a0
        adda.l d7,a0
        suba.l #$1e0000,a0
        tst.l d6
        beq .done
.clear:
        clr.b (a0)+
        subq.l #1,d6
        bne .clear
.done:
        move.l d7,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
pg_table_free:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l fixture_alloc_cursor,a1
        cmpa.l #fixture_alloc_end,a1
        bhs pg_resource_error
        cmpi.l #2,(a1)
        bne pg_resource_error
        cmp.l 12(a1),d0
        bne pg_resource_error
        adda.l #16,a1
        move.l a1,fixture_alloc_cursor
        moveq #0,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
        section bss,bss
        even
fixture_alloc_cursor: ds.l 1
        section text,code
