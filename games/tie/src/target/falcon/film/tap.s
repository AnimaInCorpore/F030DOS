; The recorders of a test build; work/falcon_film.py reads what they write.
; Its menu gets the input that DOS had: INPUT.RAW, x, y and button of each frame,
; and so does the Tech Room: ROOM.RAW.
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
        ifd     ROOM_ON
        ifd     DESK_ON
        cmp.l   #desk_scene,scene
        else
        cmp.l   #room_scene,scene
        endc
        beq.s   .wanted
        rts
.wanted
        endc
        movem.l d0-d4/a0-a3,-(sp)
        move.l  ticks,d4
.wait   move.b  base_new,d0
        or.b    colours_new,d0
        or.b    pointer_new,d0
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

        ifd     VIEWS_ON
; The ships of VIEWS.RAW, each three words: its number and the two angles.  For
; each a word, `ship_good`, and what the ten groups of the window's lines have on a
; page that is empty but for the ship.
tap_views:
        movem.l d3/a3-a6,-(sp)
        lea     views_name,a0
        lea     views,a1
        bsr     file_load
        lea     view_spans,a0
        move.w  #VIEW_H-1,d0
.none   move.w  #$7fff,(a0)+
        dbra    d0,.none
        lea     page_maps,a0
        move.l  a0,map_now
        move.l  views,a3
        bra     .next
.view   move.w  (a3)+,room_ship
        bsr     ship_take
        movem.w (a3)+,d0-d1
        bsr     room_ship_begin
        move.l  pages,a4
        lea     room_behind,a5
        lea     view_spans,a6
        bsr     room_ship_show
        moveq   #0,d0
        move.b  ship_good,d0
        move.w  d0,view_result
        lea     (VIEW_TOP*WIDTH+VIEW_LEFT-CHUNKY_X)(a4),a0
        lea     view_picture,a1
        move.w  #VIEW_H-1,d1
.line   moveq   #160/4-1,d0
.four   move.l  (a0)+,(a1)+
        dbra    d0,.four
        lea     WIDTH-160(a0),a0
        dbra    d1,.line
        pea     view_result
        move.l  #2+160*VIEW_H,-(sp)
        move.w  tap_file,-(sp)
        GEMDOS  $40,12
.next   cmp.l   views+4,a3
        blo     .view
        bsr     tap_close
        movem.l (sp)+,d3/a3-a6
        rts
        endc

        ifd     LIVE_ON
; The mouse packets of this frame, handed to TOS's mouse vector as its keyboard
; interrupt does it; and keys into TOS's buffer.  LIVE.RAW has six bytes for each:
; menu and frame, $F8 and the buttons (0: a key), x (or the key), y, 0.  In the
; registration it is not the frame but how often it has taken its input.
live_send:
        movem.l d3/a3,-(sp)
        addq.w  #1,live_taken
        tst.w   frame
        bne.s   .again
        clr.w   live_taken
        addq.w  #1,live_menu
.again  move.l  live,a3
        cmp.l   live+4,a3
        bhs     .done
        move.w  live_menu,d0
        lsl.w   #8,d0
        add.w   live_taken,d0
        cmp.w   (a3),d0
        bne     .done
        addq.l  #6,live
        tst.b   2(a3)
        beq.s   .key
        XBIOS   34,2                    ; Kbdvbase
        move.l  d0,a0
        move.l  16(a0),a1
        lea     2(a3),a0
        move.w  sr,d3
        or.w    #$600,sr
        jsr     (a1)
        move.w  d3,sr
        bra.s   .again
.key    move.w  #1,-(sp)
        XBIOS   14,4                    ; Iorec: buffer, size, head, tail
        move.l  d0,a0
        move.w  8(a0),d0
        addq.w  #4,d0
        cmp.w   4(a0),d0
        blo.s   .room
        moveq   #0,d0
.room   move.l  (a0),a1
        moveq   #0,d1
        move.b  3(a3),d1
        bset    #16,d1                  ; a scan code, which nobody looks at
        move.l  d1,(a1,d0.w)
        move.w  d0,8(a0)
        bra     .again
.done   movem.l (sp)+,d3/a3
        rts
        endc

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
        ifd     ROOM_ON
pace_part:
        moveq   #3,d0
        bra.s   pace_note
pace_load:
        moveq   #4,d0
        bra.s   pace_note
        endc
pace_shown:
        moveq   #2,d0
pace_note:
        movem.l d1-d2/a0-a1,-(sp)
        lea     pace_log,a0
        add.l   pace_at,a0
        move.w  d0,(a0)+
        move.w  frame,d1
        tst.b   menu_on
        beq.s   .film
        move.l  scene,a1
        add.w   S_PACE(a1),d1
.film   move.w  d1,(a0)+
        move.l  ticks,(a0)+
.again  move.l  raw_ticks,d1
        moveq   #0,d2
        move.b  $fffffa1f.w,d2
        cmp.l   raw_ticks,d1
        bne.s   .again
        move.l  d1,(a0)+
        move.l  d2,(a0)+
        add.l   #16,pace_at
        movem.l (sp)+,d1-d2/a0-a1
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
