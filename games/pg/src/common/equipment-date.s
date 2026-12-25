        section text,code
        xdef sub_00038EC6
; a0=object-2 arena, d0=virtual EAX input/output. Other registers preserved.
; Selected DOS 38EC6 row/date contract; see analysis/functions/sub_00038EC6.md.
sub_00038EC6:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6
        andi.l #$ffff,d0
        mulu.w #50,d0
        move.l d0,d7
        add.l #$179b0,d7
        movea.l a6,a1
        adda.l d7,a1
        add.l #$1e0000,d7
        andi.l #$ffffff00,d7
        movea.l a6,a0
        adda.l #$2b82,a0
        moveq #0,d1
        moveq #0,d2
        moveq #0,d3
        move.b (a0),d1
        move.b 1(a0),d2
        move.b 2(a0),d3
.days:
        cmpi.b #30,d1
        ble .months
        subi.b #30,d1
        addq.b #1,d2
        bra .days
.months:
        cmpi.b #12,d2
        ble .compare
        subi.b #12,d2
        addq.b #1,d3
        bra .months
.compare:
        ext.w d3
        ext.l d3
        move.l d3,d4
        muls.w #12,d4
        ext.w d2
        add.w d2,d4
        moveq #0,d5
        move.b 47(a1),d5
        mulu.w #12,d5
        moveq #0,d6
        move.b 46(a1),d6
        add.w d6,d5
        cmp.w d5,d4
        bcs .unavailable
        moveq #0,d5
        move.b 48(a1),d5
        cmp.l d5,d3
        bgt .obsolete
        tst.b 40(a1)
        bne .available
        addq.l #1,d7
.available:
        move.b #1,40(a1)
        bra .done
.obsolete:
        move.b #2,40(a1)
        bra .done
.unavailable:
        clr.b 40(a1)
.done:
        move.l d7,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts

        xdef sub_00038FB1_no_dialog
; Selected EDX=0 branch only; a0=arena, d0=side, d1=returned DOS EDX.
sub_00038FB1_no_dialog:
        movem.l d2-d7/a0-a6,-(sp)
        movea.l a0,a6
        andi.l #$ff,d0
        move.l d0,d6
        movea.l a6,a0
        adda.l #$f22c,a0
        move.l d6,d3
        lsl.l #2,d3
        adda.l d3,a0
        movea.l a6,a1
        adda.l #$178fc,a1
        move.b (a0)+,(a1)+
        move.b (a0)+,(a1)+
        move.b (a0)+,(a1)+
        move.b (a0),(a1)
        moveq #0,d5
.country:
        move.l d5,d0
        add.l d0,d0
        add.l d6,d0
        movea.l a6,a0
        adda.l #$1dd68,a0
        adda.l d0,a0
        moveq #0,d3
        move.b (a0),d3
        beq .finished
        cmpi.l #5,d5
        bhs .finished
        movea.l a6,a0
        adda.l #$1067b,a0
        adda.l d3,a0
        moveq #0,d4
        move.b (a0),d4
        mulu.w #48,d4
        movea.l a6,a3
        adda.l #$f23c,a3
        adda.l d4,a3
        moveq #11,d4
.list_loop:
; Read the little-endian DOS virtual pointer without unaligned word accesses.
        moveq #0,d3
        move.b 3(a3),d3
        lsl.l #8,d3
        move.b 2(a3),d3
        lsl.l #8,d3
        move.b 1(a3),d3
        lsl.l #8,d3
        move.b (a3),d3
        sub.l #$1e0000,d3
        movea.l a6,a2
        adda.l d3,a2
.entry:
        moveq #0,d0
        move.b 1(a2),d0
        lsl.w #8,d0
        move.b (a2),d0
        addq.l #2,a2
        cmpi.w #$ffff,d0
        beq .next_list
        movea.l a6,a0
        bsr sub_00038EC6
        bra .entry
.next_list:
        addq.l #4,a3
        dbra d4,.list_loop
        addq.l #1,d5
        bra .country
.finished:
        move.l d5,d0
        add.l d0,d0
        add.l d6,d0
        move.l d6,d1
        movem.l (sp)+,d2-d7/a0-a6
        rts
