; Bounded target-side arena allocator for selected table success paths.
; It does not replay DOS addresses. Virtual pointers are object-2 base plus
; offsets into a caller-owned 64 KiB pool. Failure branches to external
; pg_resource_error; fragmentation and concurrency are not production-proven.
        section text,code
        xdef pg_pool_init
pg_pool_init:
        movem.l d0-d2/a0-a2,-(sp)
        move.l a0,pg_pool_arena
        clr.l pg_pool_top
        clr.l pg_pool_count
        lea pg_pool_entries,a1
        moveq #95,d0
.clear:
        clr.l (a1)+
        dbra d0,.clear
        movem.l (sp)+,d0-d2/a0-a2
        rts
pg_table_alloc:
        movem.l d1-d7/a0-a6,-(sp)
        tst.l d0
        beq pg_resource_error
        cmpi.l #$ffff,d0
        bhi pg_resource_error
        tst.l d1
        beq pg_resource_error
        cmpi.l #$ffff,d1
        bhi pg_resource_error
        mulu.w d1,d0
        cmpi.l #$10000,d0
        bhi pg_resource_error
        move.l d0,d6
        lea pg_pool_entries,a1
        moveq #0,d4
.scan:
        cmp.l pg_pool_count,d4
        bhs .new
        tst.l 8(a1)
        bne .next
        cmp.l 4(a1),d6
        bls .reuse
.next:
        adda.l #12,a1
        addq.l #1,d4
        bra .scan
.new:
        cmpi.l #32,d4
        bhs pg_resource_error
        move.l pg_pool_top,d5
        move.l d6,d7
        addq.l #1,d7
        andi.l #$fffffffe,d7
        add.l d5,d7
        cmpi.l #$10000,d7
        bhi pg_resource_error
        move.l d5,(a1)
        move.l d6,d7
        addq.l #1,d7
        andi.l #$fffffffe,d7
        move.l d7,4(a1)
        add.l d5,d7
        move.l d7,pg_pool_top
        addq.l #1,pg_pool_count
.reuse:
        move.l #1,8(a1)
        move.l (a1),d5
        movea.l pg_pool_arena,a0
        adda.l #$40000,a0
        adda.l d5,a0
        move.l d6,d7
.clear_bytes:
        clr.b (a0)+
        subq.l #1,d7
        bne .clear_bytes
        move.l #$220000,d0
        add.l d5,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
pg_table_free:
        movem.l d1-d7/a0-a6,-(sp)
        subi.l #$220000,d0
        cmpi.l #$ffff,d0
        bhi pg_resource_error
        lea pg_pool_entries,a1
        moveq #0,d4
.find:
        cmp.l pg_pool_count,d4
        bhs pg_resource_error
        tst.l 8(a1)
        beq .next
        cmp.l (a1),d0
        beq .found
.next:
        adda.l #12,a1
        addq.l #1,d4
        bra .find
.found:
        clr.l 8(a1)
        moveq #0,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
        section bss,bss
        even
pg_pool_arena: ds.l 1
pg_pool_top: ds.l 1
pg_pool_count: ds.l 1
pg_pool_entries: ds.l 96
        section text,code
