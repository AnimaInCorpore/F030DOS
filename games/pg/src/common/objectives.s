        section text,code
        xdef sub_00039244
        xref sub_00063D41
; DOS PANZER.EXE SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; sub_00039244 $39244..$39451; analysis/functions/sub_00039244.md.
; a0=relocated LE arena; d0/d1/d2=EAX/EDX/EBX. Only d0 changes.
; Fatal overflow dependency sub_00063D41 remains Unproven.
sub_00039244:
        movem.l d1-d7/a1-a3,-(sp)
        movea.l a0,a1
        adda.l #$28eec,a1
        clr.b (a1)
        movea.l a0,a1
        adda.l #$1d372,a1
        move.w #$9f5,d7
.clear_records:
        clr.b (a1)+
        dbra d7,.clear_records
        movea.l a0,a1
        adda.l #$1d320,a1
        clr.l (a1)
        movea.l a0,a1
        adda.l #$28ef9,a1
        clr.b (a1)
        movea.l a0,a1
        adda.l #$28dda,a1
        move.w #254,d7
.clear_indices:
        clr.b (a1)+
        dbra d7,.clear_indices
        moveq #1,d3
.x:
        movea.l a0,a1
        adda.l #$cc90,a1
        bsr .le16
        cmp.w d7,d3
        bhs .done
        moveq #1,d4
.y:
        movea.l a0,a1
        adda.l #$cc8e,a1
        bsr .le16
        cmp.w d7,d4
        bhs .next_x
        moveq #4,d2
        bsr .read_layer
        tst.w d0
        beq .next_y
        moveq #6,d2
        bsr .read_layer
        movea.l a0,a1
        adda.l #$28eec,a1
        moveq #0,d5
        move.b (a1),d5
        mulu.w #10,d5
        movea.l a0,a2
        adda.l #$1d372,a2
        adda.l d5,a2
        move.b d3,(a2)
        move.l d3,d6
        lsr.w #8,d6
        move.b d6,1(a2)
        move.b d4,2(a2)
        move.l d4,d6
        lsr.w #8,d6
        move.b d6,3(a2)
        move.b d0,4(a2)
        moveq #0,d5
.authored:
        move.l d5,d6
        lsl.l #2,d6
        movea.l a0,a1
        adda.l #$11b3c,a1
        adda.l d6,a1
        bsr .le16
        cmpi.w #$ffff,d7
        beq .owner
        cmp.w d3,d7
        bne .next_authored
        addq.l #2,a1
        bsr .le16
        cmp.w d4,d7
        bne .next_authored
        move.b #1,5(a2)
        moveq #5,d2
        bsr .read_layer
        cmpi.w #2,d0
        bhs .owner
        moveq #5,d2
        bsr .read_layer
        andi.l #$ffff,d0
        add.l d0,d0
        movea.l a0,a1
        adda.l #$1d320,a1
        adda.l d0,a1
        bsr .le16
        addq.w #1,d7
        move.b d7,(a1)
        lsr.w #8,d7
        move.b d7,1(a1)
        bra .owner
.next_authored:
        addq.b #1,d5
        bra .authored
.owner:
        moveq #5,d2
        bsr .read_layer
        tst.w d0
        bne .count
        movea.l a0,a1
        adda.l #$28ef9,a1
        moveq #0,d5
        move.b (a1),d5
        addq.b #1,(a1)
        movea.l a0,a1
        adda.l #$28eec,a1
        move.b (a1),d6
        movea.l a0,a1
        adda.l #$28dda,a1
        adda.l d5,a1
        move.b d6,(a1)
.count:
        movea.l a0,a1
        adda.l #$28eec,a1
        addq.b #1,(a1)
        cmpi.b #255,(a1)
        blo .next_y
        moveq #1,d0
        jsr sub_00063D41
.next_y:
        addq.l #1,d4
        bra .y
.next_x:
        addq.l #1,d3
        bra .x
.done:
        move.l d3,d0
        movem.l (sp)+,d1-d7/a1-a3
        rts
.read_layer:
        move.l d3,d0
        andi.l #$ffff,d0
        move.l d4,d1
        andi.l #$ffff,d1
        bsr sub_000485BE
        rts
.le16:
        moveq #0,d7
        move.b 1(a1),d7
        lsl.w #8,d7
        move.b (a1),d7
        rts
