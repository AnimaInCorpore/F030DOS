; N/A negative fixture: simulate key-present status; selected alias must abort.
        section text,code
pg_keyboard_check:
        addq.b #1,keyboard_check_count
        moveq #1,d0
        rts
pg_keyboard_read:
        bra pg_input_unproven
pg_input_unproven:
        bra failed
        section bss,bss
keyboard_check_count: ds.b 1
        even
        section text,code
