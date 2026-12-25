        section text,code
; Fixture orchestration from observed boot table inputs through objective and
; class outputs. Selector bytes and allocator identities are recorded seams.
startup_to_classes_fixture:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        move.l #fixture_alloc_plan,fixture_alloc_cursor
        lea fixture_selector_defaults,a1
        bsr sub_00038817
        movea.l a6,a0
        adda.l #$cc90,a0
        move.b #68,(a0)+
        clr.b (a0)
        subq.l #3,a0
        move.b #51,(a0)+
        clr.b (a0)
        movea.l a6,a0
        bsr sub_00038C91
        move.l fixture_alloc_cursor,d0
        cmp.l #fixture_alloc_end,d0
        bne pg_resource_error
        movea.l a6,a0
        movea.l a5,a1
        bsr startup_to_map_fixture
        movea.l a6,a0
        bsr sub_00037216_postmap
        movea.l a6,a0
        bsr sub_00039244
        movea.l a6,a0
        adda.l #$30084,a0
        bsr startup_put32
        movea.l a6,a0
        adda.l #$74f0,a0
        bsr header_load32
        movea.l a6,a0
        adda.l #$3008c,a0
        bsr startup_put32
        movea.l a6,a0
        bsr sub_0003AFF3
        movea.l a6,a0
        adda.l #$30088,a0
        bsr startup_put32
        movem.l (sp)+,d0-d7/a0-a6
        rts
; Fatal overflow is outside selected fixture, and must not silently continue.
sub_00063D41:
        bra pg_resource_error
