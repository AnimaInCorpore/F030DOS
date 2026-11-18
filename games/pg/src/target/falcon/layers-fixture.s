; N/A - generated sparse DOS fixture harness, not connected game flow.
        section text,code
        xdef _main
_main:
        lea stack_end,sp
        clr.w -(sp)
        pea filename
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi failed
        move.w d0,handle
; CASE_BODIES
        move.w handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        clr.w -(sp)
        move.w #$4c,-(sp)
        trap #1
failed:
        move.w #1,-(sp)
        move.w #$4c,-(sp)
        trap #1
save_registers:
        movem.l d0-d2,-(sp)
        bsr save_long
        move.l d1,d0
        bsr save_long
        move.l d2,d0
        bsr save_long
        movem.l (sp)+,d0-d2
        rts
save_long:
        move.b d0,(a1)+
        lsr.l #8,d0
        move.b d0,(a1)+
        lsr.l #8,d0
        move.b d0,(a1)+
        lsr.l #8,d0
        move.b d0,(a1)+
        rts
write_output:
        movem.l d1-d7/a0-a6,-(sp)
        move.l d0,requested
        move.l a0,-(sp)
        move.l d0,-(sp)
        move.w handle,-(sp)
        move.w #$40,-(sp)
        trap #1
        lea 12(sp),sp
        cmp.l requested,d0
        bne failed
        movem.l (sp)+,d1-d7/a0-a6
        rts
        include "layers.s"
        section data,data
filename: dc.b "PGLAYER.OUT",0
        even
; INPUT_DATA
        section bss,bss
        even
handle: ds.w 1
requested: ds.l 1
returned: ds.b 12
state: ds.b ARENA_SIZE
stack: ds.b 8192
stack_end:
