; Target seam for selected successful read-only routes. Two active GEMDOS
; handles are represented by fixture-stable virtual identities. Errors branch
; to external pg_resource_error; this is not a general CRT or path layer.
        section text,code
pg_open:
        movem.l d1-d7/a0-a6,-(sp)
        lea pg_stream_active,a1
        moveq #0,d7
        tst.b (a1)
        beq .free
        addq.l #1,d7
        tst.b 1(a1)
        bne pg_resource_error
.free:
; The selected DOS resource paths begin with "..\"; resolve under GEMDOS root.
        cmpi.b #'.',(a0)+
        bne pg_resource_error
        cmpi.b #'.',(a0)+
        bne pg_resource_error
        cmpi.b #'\',(a0)+
        bne pg_resource_error
        clr.w -(sp)
        move.l a0,-(sp)
        move.w #$3d,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi pg_resource_error
        lea pg_stream_handle,a1
        move.l d7,d6
        add.l d6,d6
        adda.l d6,a1
        move.w d0,(a1)
        lea pg_stream_active,a1
        adda.l d7,a1
        move.b #1,(a1)
        move.l #$1ea39e,d0
        add.l d7,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
; d0=logical stream; return d7=slot, a1=handle pointer, validates active.
pg_find_stream:
        subi.l #$1ea39e,d0
        cmpi.l #1,d0
        bhi pg_resource_error
        move.l d0,d7
        lea pg_stream_active,a1
        adda.l d7,a1
        tst.b (a1)
        beq pg_resource_error
        lea pg_stream_handle,a1
        add.l d0,d0
        adda.l d0,a1
        rts
pg_read:
        movem.l d1-d7/a0-a6,-(sp)
        tst.l d0
        beq pg_resource_error
        cmpi.l #$ffff,d0
        bhi pg_resource_error
        cmpi.l #$ffff,d1
        bhi pg_resource_error
        move.l d0,d5
        mulu.w d1,d0
        cmpi.l #$ffff,d0
        bhi pg_resource_error
        move.l d0,d6
        move.l d2,d0
        bsr pg_find_stream
        move.l a0,-(sp)
        move.l d6,-(sp)
        move.w (a1),-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmp.l d6,d0
        bne pg_resource_error
        divu.w d5,d0
        andi.l #$ffff,d0
        movem.l (sp)+,d1-d7/a0-a6
        rts
pg_close:
        movem.l d1-d7/a0-a6,-(sp)
        bsr pg_find_stream
        move.w (a1),-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne pg_resource_error
        lea pg_stream_active,a1
        adda.l d7,a1
        clr.b (a1)
        movem.l (sp)+,d1-d7/a0-a6
        rts
        section bss,bss
        even
pg_stream_handle: ds.w 2
pg_stream_active: ds.b 2
        even
        section text,code
