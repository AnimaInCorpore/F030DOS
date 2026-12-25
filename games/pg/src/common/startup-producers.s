        section text,code
        xdef sub_000382DC
        xdef sub_000370CE
; Selected successful DOS paths. a0=object-2 arena, d0=EAX result;
; other registers preserved. Stream callbacks are explicit platform seams.
sub_000382DC:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6
        subq.l #4,sp
        movea.l a6,a0
        adda.l #$179b0,a0
        move.l #$57e4-1,d4
.clear:
        clr.b (a0)+
        dbra d4,.clear
        movea.l a6,a0
        adda.l #$cc28,a0
        movea.l a6,a1
        adda.l #$13b3,a1
        moveq #17,d4
.copy_name:
        move.b (a1)+,(a0)+
        dbra d4,.copy_name
        movea.l a6,a0
        adda.l #$1dd72,a0
        movea.l a6,a1
        adda.l #$1d34c,a1
        bsr sub_00060907
        movea.l a6,a1
        adda.l #$cc28,a1
        bsr sub_00060926
        bsr pg_open
        move.l d0,d5
        movea.l a6,a0
        adda.l #$21a4,a0
        bsr startup_put32
        movea.l sp,a0
        moveq #2,d0
        moveq #1,d1
        move.l d5,d2
        bsr pg_read
        moveq #0,d6
        move.b 1(sp),d6
        lsl.w #8,d6
        move.b (sp),d6
        movea.l a6,a0
        adda.l #$179b0,a0
        moveq #50,d0
        move.l d6,d1
        move.l d5,d2
        bsr pg_read
        move.l d5,d0
        bsr pg_close
        movea.l a6,a0
        adda.l #$21a4,a0
        clr.b (a0)+
        clr.b (a0)+
        clr.b (a0)+
        clr.b (a0)
        movea.l a6,a0
        adda.l #$179b0,a0
        move.l d6,d4
        beq .complete
.rows:
        moveq #0,d0
        move.b 20(a0),d0
        cmpi.b #10,d0
        bls .next
        cmpi.b #15,d0
        beq .next
        move.b #1,40(a0)
.next:
        adda.l #50,a0
        subq.l #1,d4
        bne .rows
.complete:
        move.l d6,d0
        addq.l #4,sp
        movem.l (sp)+,d1-d7/a0-a6
        rts
; Store d0 as a DOS little-endian dword, preserving d0.
startup_put32:
        move.l d0,d7
        move.b d7,(a0)+
        lsr.l #8,d7
        move.b d7,(a0)+
        lsr.l #8,d7
        move.b d7,(a0)+
        lsr.l #8,d7
        move.b d7,(a0)
        rts
sub_000370CE:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a6,a0
        adda.l #$1067c,a0
        lea startup_mapping(pc),a1
        moveq #23,d4
.mapping:
        move.b (a1)+,(a0)+
        dbra d4,.mapping
        movea.l a6,a1
        adda.l #$24a4,a1
        movea.l a6,a2
        adda.l #$f23c,a2
        moveq #0,d5
.list:
        cmpi.b #$fe,(a1)
        bne .pointer
        cmpi.b #$ff,1(a1)
        beq .end
.pointer:
        move.l d5,d0
        add.l #$1e24a4,d0
        movea.l a2,a0
        bsr startup_put32
        addq.l #4,a2
.scan:
        move.b (a1)+,d0
        move.b (a1)+,d1
        addq.l #2,d5
        cmpi.b #$ff,d0
        bne .scan
        cmpi.b #$ff,d1
        bne .scan
        bra .list
.end:
        move.l d5,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
startup_mapping:
        dc.b 0,5,12,0,0,0,6,4,13,8,11,0,2,5,0,3,0,10,0,7,0,0,1,9
        even
