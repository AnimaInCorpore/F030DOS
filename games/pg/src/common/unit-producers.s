        section text,code
        xdef sub_0002A980
        xdef sub_00037216_unit_finalize
        xref sub_0003AF00
; DOS PANZER.EXE SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; sub_0002A980 $2a980..$2ab08; analysis/functions/sub_0002A980.md.
; a0=relocated arena; d0/d1/d2=EAX/EDX/EBX; a1=virtual DOS name temporary.
; Returns full virtual EAX/EDX in d0/d1; other registers preserved.
sub_0002A980:
        movem.l d3-d7/a0-a4,-(sp)
        move.l a1,d7
        move.l d0,d3
        andi.l #255,d3
        move.l d1,d4
        andi.l #255,d4
        mulu.w #98,d3
        mulu.w #49,d4
        add.l d4,d3
        addi.l #$11c54,d3
        movea.l a0,a2
        adda.l d3,a2
        move.l d3,d5
        addi.l #$1e0000,d5
        moveq #0,d0
        move.b $16(a2),d0
        lsl.w #8,d0
        move.b $15(a2),d0
        mulu.w #50,d0
        movea.l a0,a3
        adda.l #$179b0,a3
        adda.l d0,a3
        ; Recover the byte slot from the caller's saved EAX at the stack boundary.
        move.l d5,d3
        subi.l #$1e0000+$11c54,d3
        sub.l d4,d3
        divu.w #98,d3
        andi.l #255,d3
        addq.b #1,d3
        lea -20(sp),sp
        clr.l (sp)
        clr.l 4(sp)
        clr.l 8(sp)
        clr.l 12(sp)
        clr.l 16(sp)
        movea.l sp,a1
        moveq #0,d6
        move.l d3,d0
        cmpi.w #100,d0
        blo .tens
        move.l d0,d4
        divu.w #100,d4
        addi.b #'0',d4
        move.b d4,(a1)+
        addq.l #1,d6
        swap d4
        andi.l #$ffff,d4
        move.l d4,d0
.tens:
        cmpi.w #10,d0
        bhs .emit_tens
        tst.l d6
        beq .ones
.emit_tens:
        move.l d0,d4
        divu.w #10,d4
        addi.b #'0',d4
        move.b d4,(a1)+
        addq.l #1,d6
        swap d4
        andi.l #$ffff,d4
        move.l d4,d0
.ones:
        addi.b #'0',d0
        move.b d0,(a1)+
        addq.l #1,d6
        move.l d3,d0
        divu.w #10,d0
        move.l d0,d4
        swap d4
        andi.l #$ffff,d4
        andi.l #$ffff,d0
        divu.w #10,d0
        swap d0
        cmpi.w #1,d0
        bne .suffix_index
        moveq #0,d4
.suffix_index:
        cmpi.w #1,d4
        blo .ordinary
        cmpi.w #3,d4
        bls .suffix
.ordinary:
        moveq #0,d4
.suffix:
        lsl.l #2,d4
        movea.l a0,a4
        adda.l #$c18,a4
        adda.l d4,a4
.copy_suffix:
        move.b (a4)+,d0
        beq .equipment
        move.b d0,(a1)+
        addq.l #1,d6
        bra .copy_suffix
.equipment:
        cmpi.l #19,d6
        bge .copy_name
        move.b (a3)+,d0
        beq .copy_name
        move.b d0,(a1)+
        addq.l #1,d6
        bra .equipment
.copy_name:
        movea.l a2,a0
        movea.l sp,a1
        bsr sub_00060907
        move.l d5,d0
        move.l d6,d1
        addq.l #1,d1
        andi.l #$fffffffe,d1
        add.l d7,d1
        lea 20(sp),sp
        movem.l (sp)+,d3-d7/a0-a4
        rts

; Canonical DOS function sub_00037216. Explicit alias for inline active
; $378b3..$37a17 / reserve $37b56..$37c46 finalization only, not whole loader.
; analysis/functions/sub_00037216.md. a0=arena, d0=slot,d1=side,d2=reserve.
; Target call mechanism: preserves registers; only measured game state changes.
sub_00037216_unit_finalize:
        movem.l d0-d7/a0-a4,-(sp)
        move.l d0,d3
        andi.l #255,d3
        move.l d1,d4
        andi.l #255,d4
        move.l d2,d5
        move.l d3,d0
        mulu.w #98,d0
        move.l d4,d1
        mulu.w #49,d1
        add.l d1,d0
        movea.l a0,a2
        adda.l #$11c54,a2
        adda.l d0,a2
        tst.l d5
        bne .name
        tst.b d4
        bne .name
        tst.b $2b3f(a0)
        beq .name
        tst.b $2a66(a0)
        beq .fields
.name:
        move.l d3,d0
        move.l d4,d1
        suba.l a1,a1
        bsr sub_0002A980
        tst.l d5
        bne .fields
        cmpi.b #1,$2a66(a0)
        bls .fields
        cmpi.b #80,d3
        bhs .fields
        tst.b d4
        bne .fields
        tst.b $1f(a2)
        beq .fields
        tst.b $28(a2)
        beq .fields
        move.l d3,d0
        bsr sub_0003AF00
.fields:
        lea $15(a2),a1
        bsr .le16
        mulu.w #50,d0
        movea.l a0,a3
        adda.l #$179b0,a3
        adda.l d0,a3
        move.b $26(a3),$24(a2)
        move.b $25(a3),$23(a2)
        tst.b $23(a2)
        bne .clear
        lea $17(a2),a1
        bsr .le16
        tst.w d0
        beq .clear
        mulu.w #50,d0
        movea.l a0,a3
        adda.l #$179d5,a3
        adda.l d0,a3
        move.b (a3),$23(a2)
.clear:
        clr.b $26(a2)
        move.b $26(a2),$20(a2)
        clr.b $27(a2)
        move.b $27(a2),$2d(a2)
        clr.b $2e(a2)
        clr.b $2f(a2)
        clr.b $2b(a2)
        lea $19(a2),a1
        bsr .le16
        tst.w d0
        beq .no_transport
        tst.l d5
        bne .transport
        tst.b d4
        bne .transport
        tst.b $2b3f(a0)
        beq .transport
        clr.b $19(a2)
        clr.b $1a(a2)
        bra .no_transport
.transport:
        move.b #2,$22(a2)
        mulu.w #50,d0
        movea.l a0,a3
        adda.l #$179d2,a3
        adda.l d0,a3
        lea $2b31(a0),a1
        cmpi.b #1,(a3)
        beq .counter
        addq.l #2,a1
.counter:
        adda.l d4,a1
        subq.b #1,(a1)
        bra .done
.no_transport:
        clr.b $22(a2)
.done:
        movem.l (sp)+,d0-d7/a0-a4
        rts
.le16:
        moveq #0,d0
        move.b 1(a1),d0
        lsl.w #8,d0
        move.b (a1),d0
        rts

        xdef sub_00037216_units
; Canonical sub_00037216 inline $37722..$37c50, normal-scenario destination.
; a0=arena; a1=two active count bytes; a2=two reserve count bytes; d0=stream.
; N/A pg_read binary adapter matches loader.s. Target call preserves registers;
; comparison covers complete unit/counter memory, not inline volatile registers.
sub_00037216_units:
        movem.l d0-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a4
        movea.l a2,a5
        move.l d0,d6
        moveq #3,d3
        lea $2b2d(a6),a1
        lea $2b31(a6),a2
.counters:
        move.b (a1)+,(a2)+
        dbra d3,.counters
        moveq #0,d4
.side:
        moveq #0,d3
.active:
        cmp.b (a4,d4.w),d3
        bhs .reserve_start
        moveq #0,d5
        bsr .row
        addq.b #1,d3
        bra .active
.reserve_start:
        moveq #80,d3
.reserve:
        moveq #0,d0
        move.b (a5,d4.w),d0
        addi.l #80,d0
        cmp.l d0,d3
        bge .next_side
        moveq #1,d5
        bsr .row
        addq.b #1,d3
        bra .reserve
.next_side:
        addq.b #1,d4
        cmpi.b #2,d4
        blo .side
        movem.l (sp)+,d0-d7/a0-a6
        rts
.row:
        move.l d3,d0
        mulu.w #98,d0
        move.l d4,d1
        mulu.w #49,d1
        add.l d1,d0
        movea.l a6,a3
        adda.l #$11c54,a3
        adda.l d0,a3
        lea $15(a3),a0
        moveq #2,d0
        bsr .read
        lea $17(a3),a0
        moveq #2,d0
        bsr .read
        lea $14(a3),a0
        moveq #1,d0
        bsr .read
        lea $19(a3),a0
        moveq #2,d0
        bsr .read
        lea $1b(a3),a0
        moveq #2,d0
        bsr .read
        lea $1d(a3),a0
        moveq #2,d0
        bsr .read
        lea $1f(a3),a0
        moveq #1,d0
        bsr .read
        lea $25(a3),a0
        moveq #1,d0
        bsr .read
        lea $28(a3),a0
        moveq #1,d0
        bsr .read
        movea.l a6,a0
        move.l d3,d0
        move.l d4,d1
        move.l d5,d2
        bsr sub_00037216_unit_finalize
        rts
.read:
        moveq #1,d1
        move.l d6,d2
        bsr pg_read
        rts
