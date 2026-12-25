; N/A adapter supplies captured original-style getch values in measured order.
        section text,code
pg_keyboard_check:
        addq.b #1,keyboard_check_count
        moveq #-1,d0
        rts
pg_keyboard_read:
        cmpi.b #0,keyboard_read_count
        bne .second
        move.l keyboard_read0,d0
        addq.b #1,keyboard_read_count
        rts
.second:
        cmpi.b #1,keyboard_read_count
        bne failed
        move.l keyboard_read1,d0
        addq.b #1,keyboard_read_count
        rts
pg_input_unproven:
        bra failed
        section bss,bss
keyboard_check_count: ds.b 1
keyboard_read_count: ds.b 1
        even
keyboard_read0: ds.l 1
keyboard_read1: ds.l 1
        section text,code
