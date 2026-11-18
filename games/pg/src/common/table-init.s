        section text,code
        xdef sub_00038817
        xdef sub_00038C91
; DOS PANZER.EXE SHA256 115ada29636b32c3e07446fdf4569d97324d357a1e71dafb859dd95c3cb69a86.
; Records analysis/functions/sub_00038817.md, sub_00038C91.md.
; a0=relocated LE arena, a1=15 original read-only selector bytes (38817 only).
; Returns d0=EAX; preserves all other registers. Successful complete-I/O path.
; N/A adapters pg_open/read/close as loader.s; pg_table_alloc d0=count,d1=size
; returns logical DOS pointer and zeroes count*size bytes. pg_table_free d0=ptr.
; All adapters preserve other registers. Failure paths remain Unproven.
sub_00038817:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6
        lea -384(sp),sp
        movea.l sp,a5
        movea.l a6,a0
        adda.l #$21c0,a0
        moveq #14,d4
.defaults:
        move.b (a1)+,(a0)+
        dbra d4,.defaults
        movea.l a6,a0
        adda.l #$ba94,a0
        move.w #239,d4
.order_clear:
        move.b #255,(a0)+
        dbra d4,.order_clear
        movea.l a6,a0
        adda.l #$cc28,a0
        movea.l a6,a1
        adda.l #$1469,a1
        moveq #15,d4
.name:
        move.b (a1)+,(a0)+
        dbra d4,.name
        movea.l a6,a0
        adda.l #$1dd72,a0
        movea.l a6,a1
        adda.l #$1d338,a1
        bsr sub_00060907
        movea.l a6,a1
        adda.l #$cc28,a1
        bsr sub_00060926
        bsr pg_open
        move.l d0,336(a5)
        move.l d0,d2
        movea.l a6,a0
        adda.l #$21bf,a0
        moveq #1,d0
        moveq #1,d1
        bsr pg_read
        movea.l a6,a1
        adda.l #$21b9,a1
        moveq #0,d4
        move.b (a1),d4
        movea.l a6,a1
        adda.l #$ba84,a1
        adda.l d4,a1
        move.b (a0),(a1)
        movea.l a6,a0
        adda.l #$ccb4,a0
        bsr pg_read
        lea 332(a5),a0
        moveq #2,d0
        bsr pg_read
        bsr table_le16
        move.l d0,d7
        lsl.l #3,d0
        moveq #2,d1
        bsr pg_table_alloc
        move.l d0,340(a5)
        bsr table_pointer
        move.l d7,d1
        lsl.l #3,d1
        moveq #2,d0
        bsr pg_read
        move.l 340(a5),d0
        bsr pg_table_free
        movea.l a5,a0
        moveq #15,d0
        moveq #1,d1
        bsr pg_read
        lea 16(a5),a0
        move.l #300,d0
        bsr pg_read
        lea 316(a5),a0
        moveq #15,d0
        bsr pg_read
        moveq #0,d4
.define:
        movea.l a6,a0
        adda.l #$21bf,a0
        moveq #0,d0
        move.b (a0),d0
        cmp.l d0,d4
        bhs .lookup_start
        movea.l a6,a0
        adda.l #$21be,a0
        moveq #0,d5
        move.b (a0),d5
        bsr table_order
        move.b d5,(a0)
        movea.l a6,a0
        adda.l #$cc92,a0
        adda.l d5,a0
        move.b (a5,d4.w),(a0)
        move.l d4,d0
        mulu.w #20,d0
        lea 16(a5),a1
        adda.l d0,a1
        move.l d5,d0
        mulu.w #20,d0
        movea.l a6,a0
        adda.l #$ca54,a0
        adda.l d0,a0
        bsr sub_00060907
        lea 316(a5),a1
        adda.l d4,a1
        movea.l a6,a0
        adda.l #$cca1,a0
        adda.l d5,a0
        move.b (a1),(a0)
        movea.l a6,a0
        adda.l #$21be,a0
        addq.b #1,(a0)
        addq.l #1,d4
        bra .define
.lookup_start:
        moveq #0,d4
.lookup:
        movea.l a6,a0
        adda.l #$21bf,a0
        moveq #0,d0
        move.b (a0),d0
        cmp.l d0,d4
        bhs .close
        bsr table_order
        moveq #0,d5
        move.b (a0),d5
        movea.l a6,a0
        adda.l #$cc92,a0
        adda.l d5,a0
        tst.b (a0)
        beq .next
        movea.l a6,a0
        adda.l #$cca1,a0
        adda.l d5,a0
        moveq #0,d6
        move.b (a0),d6
        cmpi.b #1,d6
        beq .allocate
        cmpi.b #2,d6
        bne .next
.allocate:
        move.l d7,d0
        addq.l #1,d0
        move.l d6,d1
        bsr pg_table_alloc
        move.l d0,340(a5)
        movea.l a6,a0
        adda.l #$cbe0,a0
        cmpi.b #2,d6
        beq .scratch
        addq.l #4,a0
.scratch:
        move.l 340(a5),d0
        bsr table_put32
        bsr table_pointer
        move.l d6,d0
        move.l d7,d1
        move.l 336(a5),d2
        bsr pg_read
        movea.l a6,a0
        adda.l #$21c0,a0
        adda.l d5,a0
        tst.b (a0)
        beq .free
        move.l d5,d0
        lsl.l #2,d0
        movea.l a6,a0
        adda.l #$cbec,a0
        move.l d5,d0
        lsl.l #2,d0
        adda.l d0,a0
        move.l 340(a5),d0
        bsr table_put32
        bra .next
.free:
        move.l 340(a5),d0
        bsr pg_table_free
.next:
        addq.l #1,d4
        bra .lookup
.close:
        move.l 336(a5),d0
        bsr pg_close
        lea 384(sp),sp
        movem.l (sp)+,d1-d7/a0-a6
        rts

sub_00038C91:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a6,a0
        adda.l #$cba0,a0
        moveq #59,d4
.clear_direct:
        clr.b (a0)+
        dbra d4,.clear_direct
        movea.l a6,a0
        adda.l #$be04,a0
        moveq #127,d4
.clear_maps:
        clr.b (a0)+
        dbra d4,.clear_maps
        moveq #0,d4
.layer:
        movea.l a6,a0
        adda.l #$21be,a0
        moveq #0,d0
        move.b (a0),d0
        cmp.l d0,d4
        bhs .map
        bsr table_order
        moveq #0,d5
        move.b (a0),d5
        movea.l a6,a0
        adda.l #$21c0,a0
        adda.l d5,a0
        tst.b (a0)
        bne .next
        movea.l a6,a0
        adda.l #$cca1,a0
        adda.l d5,a0
        moveq #0,d6
        move.b (a0),d6
        cmpi.b #1,d6
        beq .allocate
        cmpi.b #2,d6
        bne .next
.allocate:
        bsr table_cells
        move.l d6,d1
        bsr pg_table_alloc
        move.l d0,d7
        move.l d5,d0
        lsl.l #2,d0
        movea.l a6,a0
        adda.l #$cba0,a0
        adda.l d0,a0
        move.l d7,d0
        bsr table_put32
.next:
        addq.b #1,d4
        bra .layer
.map:
        bsr table_cells
        moveq #2,d1
        bsr pg_table_alloc
        movea.l a6,a0
        adda.l #$17934,a0
        bsr table_put32
        move.l d0,d7
        bsr table_slot
        movea.l a6,a0
        adda.l #$be44,a0
        adda.l d0,a0
        move.l d7,d0
        bsr table_put32
        bsr table_cells
        moveq #2,d1
        bsr pg_table_alloc
        movea.l a6,a0
        adda.l #$cb84,a0
        bsr table_put32
        move.l d0,d7
        bsr table_slot
        movea.l a6,a0
        adda.l #$be04,a0
        adda.l d0,a0
        move.l d7,d0
        bsr table_put32
        bsr table_slot
        movem.l (sp)+,d1-d7/a0-a6
        rts
; Internal representation helpers; no added game behavior.
table_order:
        bsr table_slot
        ; table_slot uses d0, leaves d4 (loop index) unchanged.
        lsr.l #2,d0
        mulu.w #15,d0
        add.l d4,d0
        movea.l a6,a0
        adda.l #$ba94,a0
        adda.l d0,a0
        rts
table_slot:
        movea.l a6,a0
        adda.l #$21b9,a0
        moveq #0,d0
        move.b (a0),d0
        lsl.l #2,d0
        rts
table_cells:
        movea.l a6,a0
        adda.l #$cc90,a0
        bsr table_le16
        addq.l #1,d0
        move.l d0,-(sp)
        subq.l #2,a0
        bsr table_le16
        addq.l #1,d0
        move.l (sp)+,d1
        mulu.w d1,d0
        rts
table_pointer:
        movea.l a6,a0
        adda.l d0,a0
        suba.l #$1e0000,a0
        rts
table_le16:
        moveq #0,d0
        move.b 1(a0),d0
        lsl.w #8,d0
        move.b (a0),d0
        rts
table_put32:
        move.l d0,-(sp)
        move.b d0,(a0)
        lsr.l #8,d0
        move.b d0,1(a0)
        lsr.l #8,d0
        move.b d0,2(a0)
        lsr.l #8,d0
        move.b d0,3(a0)
        move.l (sp)+,d0
        rts
