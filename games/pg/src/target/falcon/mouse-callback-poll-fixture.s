; N/A fixture orchestration: captured driver bytes -> bounded callback ->
; recovered sampler/poll. Not a timer interrupt or production input driver.
        section text,code
mouse_callback_poll_fixture:
        movem.l d1-d7/a0-a6,-(sp)
        movea.l a0,a6
        movea.l a1,a5
        movea.l a2,a4
        move.l d0,d6
        movea.l a6,a0
        movea.l a4,a1
        bsr sub_00049DD7_bounded
        movea.l a6,a0
        movea.l a5,a1
        move.l d6,d0
        bsr sub_00046E7D
        movem.l (sp)+,d1-d7/a0-a6
        rts
pg_mouse_callback_unproven:
        bra failed
