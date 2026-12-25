; N/A fixture adapter: only captured no-key checks; not a target input driver.
        section text,code
pg_keyboard_check:
        addq.b #1,keyboard_check_count
        moveq #0,d0
        rts
pg_keyboard_read:
        bra pg_input_unproven
pg_input_unproven:
        bra failed
        section bss,bss
keyboard_check_count: ds.b 1
        even
        section text,code
