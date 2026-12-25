        section text,code
        xdef sub_00048174
; Bounded viewport fill: a0=arena, d0=viewport index, d1=color, d2=EBX.
; Selected DOS cases only. Bitmap virtual pointers use pg_bitmap_address.
sub_00048174:
        movem.l d2-d7/a0-a6,-(sp)
        movea.l a0,a6
        move.l d1,d6
        andi.l #$ff,d0
        cmpi.l #30,d0
        bhs pg_fill_unproven
        mulu.w #20,d0
        movea.l a6,a3
        adda.l #$c61c,a3
        adda.l d0,a3
        movea.l a3,a0
        bsr fill_le32
        subi.l #$1e0000,d0
        cmpi.l #$3322c,d0
        bhi pg_fill_unproven
        movea.l a6,a2
        adda.l d0,a2
        movea.l a2,a0
        bsr fill_le32
        cmpi.l #$230000,d0
        bne pg_fill_unproven
        bsr pg_bitmap_address
        movea.l a0,a5
        movea.l a2,a0
        addq.l #4,a0
        bsr fill_le32
        cmpi.l #$7ffe,d0
        bhi pg_fill_unproven
        addq.l #1,d0
        move.l d0,d7
        movea.l a2,a0
        addq.l #8,a0
        bsr fill_le32
        cmpi.l #$7ffe,d0
        bhi pg_fill_unproven
        movea.l d0,a4
; Only the directly witnessed 8x7 private cases and 555x426 startup bitmap.
        cmpi.l #8,d7
        bne .check_startup_size
        cmpi.l #6,d0
        bne pg_fill_unproven
        bra .dimensions_ok
.check_startup_size:
        cmpi.l #555,d7
        bne pg_fill_unproven
        cmpi.l #425,d0
        bne pg_fill_unproven
.dimensions_ok:
        movea.l a3,a0
        addq.l #4,a0
        bsr fill_le32
        move.l d0,d2
        movea.l a3,a0
        addq.l #8,a0
        bsr fill_le32
        move.l d0,d3
        movea.l a3,a0
        adda.l #12,a0
        bsr fill_le32
        move.l d0,d4
        movea.l a3,a0
        adda.l #16,a0
        bsr fill_le32
        move.l d0,d5
; The 555x426 production-sized case is supported only for the observed
; viewport 5, full rectangle and color zero; other paths remain unproven.
        cmpi.l #555,d7
        bne .private_case
        move.l a3,d0
        sub.l a6,d0
        cmpi.l #$c680,d0
        bne pg_fill_unproven
        tst.b d6
        bne pg_fill_unproven
        tst.l d2
        bne pg_fill_unproven
        tst.l d3
        bne pg_fill_unproven
        cmpi.l #554,d4
        bne pg_fill_unproven
        cmpi.l #425,d5
        bne pg_fill_unproven
.private_case:
; Clamp only lower left and upper right as the DOS clipping routine does.
        tst.l d2
        bpl .x0
        moveq #0,d2
.x0:
        tst.l d3
        bpl .y0
        moveq #0,d3
.y0:
        move.l d7,d0
        subq.l #1,d0
        cmp.l d0,d4
        blt .x1
        move.l d0,d4
.x1:
        move.l a4,d0
        cmp.l d0,d5
        blt .y1
        move.l d0,d5
.y1:
        cmp.l d4,d2
        bgt .empty
        cmp.l d5,d3
        bgt .empty
        move.l d3,d0
        mulu.w d7,d0
        add.l d2,d0
        adda.l d0,a5
        move.l d4,d1
        sub.l d2,d1
        addq.l #1,d1
.rows:
        movea.l a5,a1
        move.l d1,d0
.columns:
        move.b d6,(a1)+
        subq.l #1,d0
        bne .columns
        adda.l d7,a5
        addq.l #1,d3
        cmp.l d5,d3
        ble .rows
        move.l d3,d1
        moveq #0,d0
        bra .done
.empty:
        move.l a4,d1
        moveq #-2,d0
.done:
        movem.l (sp)+,d2-d7/a0-a6
        rts
fill_le32:
        moveq #0,d0
        move.b 3(a0),d0
        lsl.l #8,d0
        move.b 2(a0),d0
        lsl.l #8,d0
        move.b 1(a0),d0
        lsl.l #8,d0
        move.b (a0),d0
        rts
