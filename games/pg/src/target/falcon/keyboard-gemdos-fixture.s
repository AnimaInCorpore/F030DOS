; N/A instrumentation wrapper; actual status comes from GEMDOS Cconis.
        section text,code
pg_keyboard_check:
        addq.b #1,keyboard_check_count
        bra pg_gemdos_keyboard_check
pg_keyboard_read:
        bra pg_input_unproven
pg_input_unproven:
        bra failed
        section bss,bss
keyboard_check_count: ds.b 1
        even
        section text,code
