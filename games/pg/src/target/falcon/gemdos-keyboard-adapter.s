        section text,code
        xdef pg_gemdos_keyboard_check
        xdef pg_gemdos_keyboard_read
; Target seam: GEMDOS Cconis/Cnecin; selected ASCII and left-arrow mappings.
; A zero-ASCII event yields a DOS-style zero prefix then a pending scan byte.
; Broader key tables, modifiers, buffering and timing remain Unproven.
pg_gemdos_keyboard_check:
        movem.l d1-d7/a0-a6,-(sp)
        tst.b pg_key_pending_valid
        beq .status
        moveq #-1,d0
        bra .done
.status:
        move.w #$0b,-(sp)
        trap #1
        addq.l #2,sp
.done:
        movem.l (sp)+,d1-d7/a0-a6
        rts
pg_gemdos_keyboard_read:
        movem.l d1-d7/a0-a6,-(sp)
        tst.b pg_key_pending_valid
        beq .read
        moveq #0,d0
        move.b pg_key_pending_scan,d0
        clr.b pg_key_pending_valid
        bra .return
.read:
        move.w #$08,-(sp)
        trap #1
        addq.l #2,sp
        move.l d0,d1
        andi.l #$ff,d0
        bne .return
        swap d1
        move.b d1,pg_key_pending_scan
        move.b #1,pg_key_pending_valid
.return:
        movem.l (sp)+,d1-d7/a0-a6
        rts
        section bss,bss
pg_key_pending_valid: ds.b 1
pg_key_pending_scan: ds.b 1
        even
        section text,code
