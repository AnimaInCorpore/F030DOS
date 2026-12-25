; N/A live-input fixture. Mark readiness, wait for actual GEMDOS status, then
; let the represented polling body consume the event through the real adapter.
        section text,code
pg_keyboard_check:
        movem.l d1-d7/a0-a6,-(sp)
        lea keyboard_ready0,a0
        tst.b keyboard_ready_index
        beq .make_ready
        lea keyboard_ready1,a0
.make_ready:
        clr.w -(sp)
        move.l a0,-(sp)
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi failed
        move.w d0,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne failed
.wait:
        bsr pg_gemdos_keyboard_check
        tst.l d0
        beq .wait
        addq.b #1,keyboard_ready_index
        addq.b #1,keyboard_check_count
        movem.l (sp)+,d1-d7/a0-a6
        rts
pg_keyboard_read:
        addq.b #1,keyboard_read_count
        bra pg_gemdos_keyboard_read
pg_input_unproven:
        bra failed
        section data,data
keyboard_ready0: dc.b 'KEY0.RDY',0
keyboard_ready1: dc.b 'KEY1.RDY',0
        even
        section bss,bss
keyboard_ready_index: ds.b 1
keyboard_check_count: ds.b 1
keyboard_read_count: ds.b 1
        even
keyboard_read0: ds.l 1
keyboard_read1: ds.l 1
        section text,code
