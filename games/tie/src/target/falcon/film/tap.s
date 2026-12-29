; The recorders of a test build; work/falcon_film.py reads what they write.
; Target artefact: nothing of this is in the program that is played.

        ifd     TAP_ON

; Every picture as the display shows it: 768 bytes of colours, back from the
; display's registers, and the 64000 bytes at its base address, in planes.
; The game's clock stands while a record is made.
tap_open:
        clr.w   -(sp)
        pea     tap_name
        GEMDOS  $3c,8                   ; Fcreate
        move.w  d0,tap_file
        rts

tap_close:
        move.w  tap_file,-(sp)
        GEMDOS  $3e,4
        clr.w   -(sp)
        pea     tap_end
        GEMDOS  $3c,8
        move.w  d0,-(sp)
        GEMDOS  $3e,4
        rts

tap:
        movem.l d0-d4/a0-a3,-(sp)
        move.l  ticks,d4
.wait   move.b  base_new,d0
        or.b    colours_new,d0
        bne.s   .wait
        lea     PALETTE.w,a1
        lea     tap_colours,a0
        move.w  #255,d0
.entry  move.l  (a1)+,d1
        move.b  d1,d2
        lsr.b   #2,d2                   ; blue
        swap    d1
        lsr.w   #2,d1
        move.b  d1,d3
        and.b   #63,d3                  ; green
        lsr.w   #8,d1
        move.b  d1,(a0)+
        move.b  d3,(a0)+
        move.b  d2,(a0)+
        dbra    d0,.entry
        pea     tap_colours
        move.l  #COLOURS,-(sp)
        move.w  tap_file,-(sp)
        GEMDOS  $40,12                  ; Fwrite
        moveq   #0,d0
        move.b  $ffff8201.w,d0
        lsl.w   #8,d0
        move.b  $ffff8203.w,d0
        lsl.l   #8,d0
        move.b  $ffff820d.w,d0
        move.l  d0,-(sp)
        move.l  #WIDTH*HEIGHT,-(sp)
        move.w  tap_file,-(sp)
        GEMDOS  $40,12
        move.l  d4,ticks
        movem.l (sp)+,d0-d4/a0-a3
        rts

        else

; When the work for a film frame began, when it was done, and when each of its
; pictures was handed to the display: records of a kind, the film frame, the
; game's ticks and the interrupts of Timer A with what is left in its counter.
pace_begin:
        moveq   #0,d0
        bra.s   pace_note
pace_ready:
        moveq   #1,d0
        bra.s   pace_note
pace_shown:
        moveq   #2,d0
pace_note:
        movem.l d1-d2/a0,-(sp)
        lea     pace_log,a0
        add.l   pace_at,a0
        move.w  d0,(a0)+
        move.w  frame,(a0)+
        move.l  ticks,(a0)+
.again  move.l  raw_ticks,d1
        moveq   #0,d2
        move.b  $fffffa1f.w,d2
        cmp.l   raw_ticks,d1
        bne.s   .again
        move.l  d1,(a0)+
        move.l  d2,(a0)+
        add.l   #16,pace_at
        movem.l (sp)+,d1-d2/a0
        rts

pace_write:
        clr.w   -(sp)
        pea     pace_name
        GEMDOS  $3c,8
        move.w  d0,d3
        pea     pace_log
        move.l  pace_at,-(sp)
        move.w  d3,-(sp)
        GEMDOS  $40,12
        move.w  d3,-(sp)
        GEMDOS  $3e,4
        clr.w   -(sp)
        pea     tap_end
        GEMDOS  $3c,8
        move.w  d0,-(sp)
        GEMDOS  $3e,4
        rts

        endc
