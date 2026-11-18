        section text,code
        xdef sub_000484D8
; DOS sub_000484D8, vaddr $484d8..$485be, file $9077c..$90862.
; Record analysis/functions/sub_000484D8.md; docs/PORTING-PLAN.md Slice 001.
; a0: LE arena relocated from DOS $1e0000; d0/d1/d2: EAX/EDX/EBX.
; Returns d0/d1 = full DOS EAX/EDX, preserves all others; no coordinate guard.
; Pointer values in the arena stay virtual; memory accesses subtract DOS base.
sub_000484D8:
        movem.l d3-d7/a1-a3,-(sp)
        move.l  d0,d3
        move.l  d1,d4
        move.l  d2,d5
        andi.l  #$ff,d5
        move.l  #$ffff,d0
        lea     $21be(a0),a1
        cmp.b   (a1),d5
        bhs     .done
        movea.l a0,a1
        adda.l  #$cca1,a1
        adda.l  d5,a1
        moveq   #0,d6
        move.b  (a1),d6
        cmpi.b  #1,d6
        beq     .read
        cmpi.b  #2,d6
        bne     .done
.read:
        lsl.l   #2,d5
        movea.l a0,a1
        adda.l  #$cba0,a1
        adda.l  d5,a1
        bsr     .le32
        move.l  d7,d5
        movea.l a0,a2
        adda.l  #$cb88,a2
        cmpi.b  #1,d6
        beq     .scratch
        addq.l  #4,a2
.scratch:
        move.b  d7,(a2)+
        lsr.l   #8,d7
        move.b  d7,(a2)+
        lsr.l   #8,d7
        move.b  d7,(a2)+
        lsr.l   #8,d7
        move.b  d7,(a2)
        movea.l a0,a1
        adda.l  #$cc90,a1
        moveq   #0,d7
        move.b  1(a1),d7
        lsl.w   #8,d7
        move.b  (a1),d7
        addq.w  #1,d7
        mulu.w  d4,d7
        andi.l  #$ffff,d3
        add.l   d3,d7
        cmpi.b  #1,d6
        beq     .address
        add.l   d7,d7
.address:
        add.l   d5,d7
        movea.l a0,a1
        adda.l  d7,a1
        suba.l  #$1e0000,a1
        cmpi.b  #1,d6
        beq     .byte
        move.l  d5,d1
        move.l  d7,d0
        andi.l  #$ffff0000,d0
        move.b  1(a1),d0
        lsl.w   #8,d0
        move.b  (a1),d0
        bra     .done
.byte:
        move.l  d7,d1
        move.l  d5,d0
        andi.l  #$ffff0000,d0
        move.b  (a1),d0
.done:
        movem.l (sp)+,d3-d7/a1-a3
        rts
.le32:
        moveq   #0,d7
        move.b  3(a1),d7
        lsl.l   #8,d7
        move.b  2(a1),d7
        lsl.l   #8,d7
        move.b  1(a1),d7
        lsl.l   #8,d7
        move.b  (a1),d7
        rts

        xdef sub_00048350
; DOS sub_00048350 $48350..$48401; same hashed PANZER.EXE as sub_000484D8.
; Record analysis/functions/sub_00048350.md. d0=index, d1=EDX/layer, d2=EBX.
; Full EAX/EDX results; preserve EBX and all other ABI registers.
sub_00048350:
        movem.l d3-d7/a1-a3,-(sp)
        move.l d0,d3
        move.l d1,d5
        andi.l #$ff,d5
        move.l #$ffff,d0
        movea.l a0,a1
        adda.l #$21be,a1
        cmp.b (a1),d5
        bhs .done
        movea.l a0,a1
        adda.l #$cca1,a1
        adda.l d5,a1
        moveq #0,d6
        move.b (a1),d6
        cmpi.b #1,d6
        beq .read
        cmpi.b #2,d6
        bne .done
.read:
        lsl.l #2,d5
        movea.l a0,a1
        adda.l #$cbec,a1
        adda.l d5,a1
        bsr .le32
        move.l d7,d5
        movea.l a0,a2
        adda.l #$cbe0,a2
        cmpi.b #2,d6
        beq .scratch
        addq.l #4,a2
.scratch:
        move.b d7,(a2)+
        lsr.l #8,d7
        move.b d7,(a2)+
        lsr.l #8,d7
        move.b d7,(a2)+
        lsr.l #8,d7
        move.b d7,(a2)
        andi.l #$ffff,d3
        cmpi.b #1,d6
        beq .address
        add.l d3,d3
.address:
        add.l d5,d3
        movea.l a0,a1
        adda.l d3,a1
        suba.l #$1e0000,a1
        cmpi.b #1,d6
        beq .byte
        move.l d5,d1
        move.l d3,d0
        andi.l #$ffff0000,d0
        move.b 1(a1),d0
        lsl.w #8,d0
        move.b (a1),d0
        bra .done
.byte:
        move.l d3,d1
        moveq #0,d0
        move.b (a1),d0
.done:
        movem.l (sp)+,d3-d7/a1-a3
        rts
.le32:
        moveq #0,d7
        move.b 3(a1),d7
        lsl.l #8,d7
        move.b 2(a1),d7
        lsl.l #8,d7
        move.b 1(a1),d7
        lsl.l #8,d7
        move.b (a1),d7
        rts

        xdef sub_000485BE
; DOS sub_000485BE $485be..$4869d; record analysis/functions/sub_000485BE.md.
; a0=relocated LE arena; d0/d1/d2=EAX/EDX/EBX; all three are returned.
sub_000485BE:
        movem.l d3-d7/a1-a3,-(sp)
        move.l d0,d3
        move.l d1,d4
        move.l d2,d5
        andi.l #$ff,d5
        move.l #$ffff,d0
        movea.l a0,a1
        adda.l #$cc90,a1
        bsr .le16
        cmp.w d7,d3
        bhi .done
        move.l d7,d6
        movea.l a0,a1
        adda.l #$cc8e,a1
        bsr .le16
        cmp.w d7,d4
        bhi .done
        movea.l a0,a1
        adda.l #$21be,a1
        cmp.b (a1),d5
        bhs .done
        movea.l a0,a1
        adda.l #$21c0,a1
        adda.l d5,a1
        moveq #0,d7
        move.b (a1),d7
        beq .direct
        lsl.l #2,d7
        movea.l a0,a1
        adda.l #$be04,a1
        adda.l d7,a1
        bsr .le32
        addq.w #1,d6
        mulu.w d4,d6
        andi.l #$ffff,d3
        add.l d3,d6
        add.l d6,d6
        add.l d7,d6
        movea.l a0,a1
        adda.l d6,a1
        suba.l #$1e0000,a1
        bsr .le16
        move.l d7,d0
        move.l d5,d1
        bsr sub_00048350
        bra .done
.direct:
        move.l d3,d0
        andi.l #$ffff,d0
        move.l d4,d1
        andi.l #$ffff,d1
        move.l d5,d2
        bsr sub_000484D8
.done:
        movem.l (sp)+,d3-d7/a1-a3
        rts
.le16:
        moveq #0,d7
        move.b 1(a1),d7
        lsl.w #8,d7
        move.b (a1),d7
        rts
.le32:
        moveq #0,d7
        move.b 3(a1),d7
        lsl.l #8,d7
        move.b 2(a1),d7
        lsl.l #8,d7
        move.b 1(a1),d7
        lsl.l #8,d7
        move.b (a1),d7
        rts
