; The Tech Room: a ship that turns, its name and its data, the buttons for
; another ship and another view of it, and the door back to the hangar.
; Target: MC68030.  Record: tech.md
;
; The room is a film as the hangar is.  From the back to the front there are
;
;   room_under    the actors that never change, once as a page
;   room_behind   the same with the door and the three projectors as they are now
;   the ship      the DSP makes it, line by line: ship.asm, dsp.s; without a DSP
;                 ship.s and scan.s as a picture of a byte a pixel
;   labels        the data, a colour each, that fade in and out
;   actors        the panel, and the arrows and the sign of the door over it
;
; What changes marks its groups in a map for each of the two pages, so a page
; that comes to its turn makes again what is new since it was shown last.

SHIP_PLACES     equ     12              ; 0x80AD4: numbers with a file of their own
SHIPS_MOST      equ     80
SHIP_TEXTS      equ     16384           ; bytes of their names and data: the game has 12700
RMAP_MOST       equ     2048            ; bytes of a file's list of records
DATA_MOST       equ     8               ; lines of a ship's data: the game has five
SHIP_LAYER      equ     20              ; 0x6E0E0: what lies further back is behind it
DATA_COLOUR     equ     $18

; A ship of the list
SE_NAME         equ     0               ; 0 if the game has not got it
SE_FILE         equ     4
SE_MODEL        equ     8
SE_DATA         equ     12              ; the first line and the end of all
SE_END          equ     16
SE_SIZE         equ     20

; A text on the display: a list of its groups, each its place on the page and
; its pixels
L_COLOUR        equ     0               ; 0 if it is not shown
L_COUNT         equ     2
L_GROUPS        equ     4
L_SIZE          equ     L_GROUPS+20*8*4 ; at most eight lines as wide as the display

LABEL_TITLE     equ     0
LABEL_ROTATE    equ     1
LABEL_NAME      equ     2               ; and the size, and the lines of data
LABELS          equ     LABEL_NAME+2+DATA_MOST

; DOS: 0x6E0E0 ff.; record: tech.md#places
; The four buttons and the door, as a place of the menu: its number and, at the
; door, the state behind it.
room_places:
        PLACE   62,150,92,164,0,0,0     ; the ship before
        PLACE   62,165,92,178,1,0,0     ; turn it one way
        PLACE   263,150,295,164,2,0,0   ; the next ship
        PLACE   263,165,295,178,3,0,0   ; turn it the other way
        PLACE   0,30,80,116,0,110,0
room_places_end:

room_scene:
        dc.l    room_input,room_update,room_draw
        dc.w    0,$2000

; Target artefact: the room from its door to its door.  Its files are read when
; it is entered for the first time; without them the hangar is all there is.
room_visit:
        tst.b   room_state
        bmi     .none
        bne.s   .loaded
        st      room_state
        bsr     room_load
        tst.w   d0
        beq     .none
        move.b  #1,room_state
        bra.s   .taken
.loaded cmp.b   #DSP_SHIP,dsp_has       ; or has it been a film's since then?
        beq.s   .there
        bsr     dsp_open
        move.w  #-1,ship_loaded
.there  lea     room_film,a0
        bsr     film_take
        bsr     film_rewind
        move.l  room_door,a1            ; as they are in a film just loaded
        clr.w   A_STATE(a1)
        move.l  room_arrows,a1
        clr.w   A_SHOWN(a1)
.taken  move.w  #$4c00,room_angle       ; [F6534], 0x6E0E0
        move.w  #-1,room_shown
        clr.w   room_button
        clr.w   menu_next
        clr.l   place_held
        clr.b   button_was
        clr.b   mouse_seen
        move.l  #256<<16+156,mouse_x    ; 0x6E0EB
        ifd     REPLAY
        move.l  room_replay,replay_at
        move.l  room_replay+4,replay_end
        endc
        lea     behind_map,a0           ; all of it is new, on both pages too
        move.w  #3*GROUPS/4-1,d0
.map    move.l  #-1,(a0)+
        dbra    d0,.map
        st      behind_new
        lea     view_spans,a0
        move.w  #2*VIEW_H-1,d0
.span   move.w  #$7fff,(a0)+
        dbra    d0,.span
        move.l  #room_scene,scene
        ifnd    TAP_ON
        st      catch_up
        endc
        st      menu_on
        bsr     film_play
        sf      menu_on
        sf      catch_up
        sf      pointer_on
        st      pointer_new
        lea     room_film,a0
        bsr     film_keep
.none   rts

; ------------------------------------------------------------------- the files

; DOS: 0x6E0E0, 0x6E3E4; record: tech.md#places, #ships
; Returns 0 if something is missing or not supported.
room_load:
        movem.l d3/a3-a4,-(sp)
        lea     room_file,a0
        lea     files+32,a1
        bsr     file_load
        tst.l   d0
        beq     .no
        lea     small_name,a0
        lea     small_font,a1
        bsr     font_load
        tst.w   d0
        beq     .no
        bsr     tables_load
        tst.w   d0
        beq     .no
        bsr     dsp_open
        bsr     ships_load
        tst.w   d0
        beq     .no
        lea     room_name,a0
        bsr     film_load
        tst.w   d0
        beq     .no
        lea     under_names,a3          ; what never changes
        moveq   #3-1,d3
.under  move.l  a3,a0
        lea     actors,a1
        bsr     actor_find
        beq     .no
        move.w  #1,A_UNDER(a1)
        addq.l  #8,a3
        dbra    d3,.under
        lea     room_names,a3           ; the door, its sign, the arrows
        lea     room_door,a4
        moveq   #3-1,d3
.actor  move.l  a3,a0
        lea     actors,a1
        bsr     actor_find
        beq     .no
        move.l  a1,(a4)+
        addq.l  #8,a3
        dbra    d3,.actor
        lea     actors,a1               ; and the three projectors of one name
        moveq   #3-1,d3
.projector
        move.l  a3,a0
        bsr     actor_find
        beq     .no
        move.l  a1,(a4)+
        lea     A_SIZE(a1),a1
        dbra    d3,.projector
        move.l  room_exit,a1
        move.l  #exit_paint,A_PAINT(a1)
        lea     big_font,a0
        bsr     font_use
        moveq   #$21,d0                 ; "Rotate Craft"
        bsr     text_line
        lea     labels+LABEL_ROTATE*L_SIZE,a1
        lea     rotate_box,a2
        bsr     label_make
        lea     labels+LABEL_ROTATE*L_SIZE,a1
        move.w  #15,L_COLOUR(a1)
        moveq   #1,d0
        bra.s   .end
.no     moveq   #0,d0
.end    movem.l (sp)+,d3/a3-a4
        rts

; DOS: 0x807E0 (the sets), 0x80AD4 (a ship); record: tech.md#ships
; The ships in the room's order: those with a file of their own, then two sets.
; Returns 0 if there is none or too much of them.
ships_load:
        movem.l d3-d4/a3-a5,-(sp)
        lea     ship_list,a3
        lea     ship_texts,a4
        moveq   #1,d4
.single clr.l   SE_NAME(a3)
        lea     ship_key,a0             ; SHIP and a number
        move.l  #"SHIP",(a0)+
        clr.l   (a0)
        move.l  d4,d0
        bsr     number_write
        bsr     .texts
        beq.s   .absent
        lea     4(a5),a0
        move.l  a0,SE_NAME(a3)          ; the first line of the first block
        lea     2(a5),a0
        moveq   #3-1,d1
.block  LE      (a0)+,d0
        add.w   d0,a0
        dbra    d1,.block
        LE      (a0)+,d0                ; the fourth: file, model, data
        lea     (a0,d0.w),a1
        move.l  a0,SE_FILE(a3)
        bsr     .skip
        bsr     .model
.absent lea     SE_SIZE(a3),a3
        addq.w  #1,d4
        cmp.w   #SHIP_PLACES,d4
        bls.s   .single
        lea     set_names,a0            ; the sets have a ship a block: name, model, data
        lea     set_files,a1
        bsr.s   .set
        beq.s   .no
        lea     set_names+8,a0
        lea     set_files+12,a1
        bsr.s   .set
        beq.s   .no
        move.l  a3,d0
        sub.l   #ship_list,d0
        divu.w  #SE_SIZE,d0
        move.w  d0,ship_count
        moveq   #1,d0
        bra.s   .done
.no     moveq   #0,d0
.done   movem.l (sp)+,d3-d4/a3-a5
        rts
.set    move.l  a1,-(sp)
        lea     ship_key,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        bsr     .texts
        beq.s   .set_done
        LE      (a5)+,d3
        bra.s   .next
.ship   cmp.l   #ship_list+SHIPS_MOST*SE_SIZE,a3
        bhs.s   .many
        LE      (a5)+,d0
        lea     (a5,d0.w),a1
        move.l  a5,a0
        move.l  a1,a5
        move.l  (sp),SE_FILE(a3)
        move.l  a0,SE_NAME(a3)
        bsr.s   .skip
        bsr.s   .model
        lea     SE_SIZE(a3),a3
.next   dbra    d3,.ship
        moveq   #1,d0
.set_done
        addq.l  #4,sp
        tst.l   d0
        rts
.many   moveq   #0,d0
        bra.s   .set_done
.model  move.l  a0,SE_MODEL(a3)
        bsr.s   .skip
        move.l  a0,SE_DATA(a3)
        move.l  a1,SE_END(a3)
        rts
.skip   tst.b   (a0)+
        bne.s   .skip
        rts
.texts  lea     ship_key,a0             ; the TEXT record of that name in a5, or 0
        lea     lfd_end,a1
        bsr     path_make
        move.l  #"TEXT",d0
        lea     ship_key,a1
        move.l  a4,a2
        move.l  #ship_texts_end,d1
        sub.l   a4,d1
        bsr     record_read
        move.l  a4,a5
        addq.l  #1,d0
        bclr    #0,d0
        add.l   d0,a4
        tst.l   d0
        rts

; Target artefact: a0, up to eight letters, and a1 behind them, as a file of
; RESOURCE; returns its name in a0.
path_make:
        lea     resource_path,a2
        moveq   #8-1,d0
.letter move.b  (a0)+,d1
        beq.s   .end
        move.b  d1,(a2)+
        dbra    d0,.letter
.end    move.b  (a1)+,(a2)+
        bne.s   .end
        lea     resource_file,a0
        rts

; DOS: XRES.C; record: film.md#resources
; One record of a file: a0 = the file's name, d0 = type, a1 = name of eight
; characters, a2 = where it goes, d1 = the space there.  Returns its size, or 0.
record_read:
        movem.l d3-d7/a3-a5,-(sp)
        move.l  d0,d3
        move.l  d1,d4
        move.l  a1,a3
        move.l  a2,a4
        moveq   #0,d7
        clr.w   -(sp)
        move.l  a0,-(sp)
        GEMDOS  $3d,8                   ; Fopen
        tst.l   d0
        bmi     .done
        move.w  d0,d5
        lea     rmap,a5
        move.l  a5,-(sp)
        move.l  #RMAP_MOST,-(sp)
        move.w  d5,-(sp)
        GEMDOS  $3f,12                  ; Fread
        moveq   #16,d1
        cmp.l   d1,d0
        blt     .close
        cmp.l   #"RMAP",(a5)
        bne     .close
        LEL     12(a5),d6
        add.l   d1,d6                   ; the first record in the file
        cmp.l   d0,d6
        bhi     .close
        move.l  d6,d2
        lsr.l   #4,d2
        subq.l  #1,d2                   ; how many it has
        bra.s   .next
.entry  lea     16(a5),a5
        cmp.l   (a5),d3
        bne.s   .other
        move.l  a3,a1
        lea     4(a5),a2
        move.w  d2,-(sp)
        bsr     name_same
        movem.w (sp)+,d2                ; keeps the answer
        beq.s   .found
.other  LEL     12(a5),d0
        add.l   d0,d6
        add.l   #16,d6
.next   dbra    d2,.entry
        bra     .close
.found  LEL     12(a5),d3
        cmp.l   d4,d3
        bhi.s   .close
        clr.w   -(sp)
        move.w  d5,-(sp)
        add.l   #16,d6
        move.l  d6,-(sp)
        GEMDOS  $42,10                  ; Fseek
        move.l  a4,-(sp)
        move.l  d3,-(sp)
        move.w  d5,-(sp)
        GEMDOS  $3f,12
        cmp.l   d3,d0
        bne.s   .close
        move.l  d3,d7
.close  move.w  d5,-(sp)
        GEMDOS  $3e,4                   ; Fclose
.done   move.l  d7,d0
        movem.l (sp)+,d3-d7/a3-a5
        rts

; Target artefact: d0 in decimal to a0, with a zero behind it; a0 is at the zero
; then.
number_write:
        move.l  d3,-(sp)
        moveq   #0,d3
.digit  divul.l #10,d1:d0
        add.w   #"0",d1
        move.w  d1,-(sp)
        addq.w  #1,d3
        tst.l   d0
        bne.s   .digit
        bra.s   .next
.write  move.w  (sp)+,d0
        move.b  d0,(a0)+
.next   dbra    d3,.write
        clr.b   (a0)
        move.l  (sp)+,d3
        rts

; DOS: 0x6E768, 0x6E7CC, 0x80AD4; record: tech.md#text, #ships
; The ship of the number that is chosen: its model and its texts.  The time that
; it takes does not count for the room's clock.
ship_take:
        movem.l d3-d6/a3-a4,-(sp)
        move.l  ticks,d6
        move.w  room_ship,d0
        move.w  d0,room_shown
        cmp.w   ship_loaded,d0
        beq     .done
        move.w  d0,ship_loaded
        PART    load
        move.w  ship_loaded,d0
        sf      ship_good
        mulu.w  #SE_SIZE,d0
        lea     ship_list,a3
        add.l   d0,a3
        move.l  SE_FILE(a3),a1
        lea     empty_text,a0
        bsr     path_make
        move.l  #"SHIP",d0
        move.l  SE_MODEL(a3),a1
        lea     ship_length,a2
        move.l  #SHIP_MOST+2,d1
        bsr     record_read
        tst.l   d0
        beq.s   .texts
        bsr     ship_compile
        move.b  d0,ship_good
.texts  lea     labels+LABEL_TITLE*L_SIZE,a0
        bsr     label_mark              ; the one that goes
        lea     big_font,a0
        bsr     font_use
        move.l  SE_NAME(a3),a0
        lea     labels+LABEL_TITLE*L_SIZE,a1
        lea     title_box,a2
        bsr     label_make
        lea     labels+LABEL_TITLE*L_SIZE,a0
        move.w  #15,L_COLOUR(a0)
        bsr     label_mark
        lea     small_font,a0
        bsr     font_use
        lea     labels+LABEL_NAME*L_SIZE,a4
        moveq   #VIEW_TOP,d3              ; its line
        move.l  SE_NAME(a3),a0
        bsr     .line
        bsr     size_write
        moveq   #VIEW_TOP+8,d3
        bsr     .line
        move.l  SE_DATA(a3),a0
        moveq   #0,d4                   ; how many lines of data
.count  cmp.l   SE_END(a3),a0
        bhs.s   .counted
        tst.b   (a0)
        beq.s   .counted
        addq.w  #1,d4
.skip   tst.b   (a0)+
        bne.s   .skip
        bra.s   .count
.counted
        move.w  d4,d3
        addq.w  #1,d3
        lsl.w   #3,d3
        neg.w   d3
        add.w   #$98,d3                 ; 0x6E820: the last one ends there
        cmp.w   #DATA_MOST,d4
        bls.s   .all
        moveq   #DATA_MOST,d4
.all    move.w  d4,data_count
        move.l  SE_DATA(a3),a0
        bra.s   .next
.data   move.l  a0,a3
        bsr.s   .line
        addq.w  #8,d3
        move.l  a3,a0
.over   tst.b   (a0)+
        bne.s   .over
.next   dbra    d4,.data
        PART    load
.done   move.l  ticks,d0
        sub.l   d6,d0
        add.l   d0,frame_mark
        movem.l (sp)+,d3-d6/a3-a4
        rts
.line   lea     data_box,a2             ; a0 = text, d3 = its line, a4 = label
        move.w  d3,2(a2)
        move.w  d3,6(a2)
        addq.w  #8,6(a2)
        move.l  a4,a1
        lea     L_SIZE(a4),a4
        bra     label_make

; DOS: 0x6EAB4, 0x6E820; record: tech.md#text
; The text that names the ship's size in metres; returns it in a0.
size_write:
        moveq   #0,d0
        move.b  ship_space+13,d0
        lsl.w   #8,d0
        move.b  ship_space+12,d0
        lsr.w   #1,d0
        move.b  ship_space+$20,d1
        and.w   #31,d1
        lsl.l   d1,d0
        muls.l  #$645,d0
        swap    d0
        ext.l   d0
        moveq   #2,d1                   ; to five, or to fifty
        moveq   #5,d2
        cmp.l   #100,d0
        blt.s   .small
        moveq   #$19,d1
        moveq   #50,d2
.small  add.l   d1,d0
        divs.l  d2,d0
        muls.l  d2,d0
        move.l  d0,-(sp)
        moveq   #$22,d0                 ; a format with one %ld
        bsr     text_line
        move.l  a0,a1
        lea     size_text,a0
.letter move.b  (a1)+,d1
        cmp.b   #"%",d1
        beq.s   .number
        move.b  d1,(a0)+
        bne.s   .letter
        addq.l  #4,sp
        bra.s   .done
.number move.l  (sp)+,d0
        bsr     number_write
        addq.l  #2,a1
.rest   move.b  (a1)+,(a0)+
        bne.s   .rest
.done   lea     size_text,a0
        rts

; ------------------------------------------------------------------ what happens

; DOS: 0xAB5A8, 0x6E4B8, 0x6E5DC; record: tech.md#places
; A button shows its arrow while it is held and does what it does when it is let
; go; the door opens under the pointer.
room_input:
        lea     room_places,a0
        lea     room_places_end,a1
        bsr     place_take
        ifd     REPLAY                  ; a recording has no door at its end
        move.l  room_replay+4,d1
        sub.l   room_replay,d1
        divu.w  #6,d1
        subq.w  #1,d1
        cmp.w   frame,d1
        bhi.s   .goes_on
        move.w  #110,menu_next
.goes_on
        endc
        move.l  a0,d1
        beq.s   .done
        move.w  10(a0),d1
        beq.s   .button
        move.l  room_door,a1
        move.w  #1,A_FLAG(a1)
        cmp.w   #3,d0
        bne.s   .done
        move.w  d1,menu_next
.done   rts
.button move.w  8(a0),d2
        lsr.w   #2,d2                   ; its number
        move.l  room_arrows,a1
        subq.w  #1,d0
        beq.s   .down
        subq.w  #3-1,d0
        bne.s   .done
        addq.w  #1,d2
        move.w  d2,room_button
        clr.w   A_SHOWN(a1)
        bra     box_mark
.down   move.w  #1,A_SHOWN(a1)
        move.w  d2,A_STATE(a1)
        moveq   #-32,d1
        cmp.w   #2,d2
        blo.s   .left
        moveq   #$13,d1
.left   move.w  d1,A_X(a1)
        bra     box_mark

; DOS: 0x6E588, 0x6E610 (a button), 0x6E6A8 (the door), 0x6E62C (a projector),
; 0x79560 (the ship), 0x6E7CC, 0x6E820 (the texts); record: tech.md#places, #door,
; #projectors, #view, #text
; There is something new in every frame.
room_update:
        movem.l d3-d5/a3,-(sp)
        move.w  room_button,d0
        clr.w   room_button
        subq.w  #1,d0
        bmi     .none
        beq.s   .before
        subq.w  #2,d0
        bmi.s   .one_way
        beq.s   .after
        sub.w   #$1000,room_angle
        bra     .none
.one_way
        add.w   #$1000,room_angle
        bra     .none
.before moveq   #-1,d1
        bra.s   .another
.after  moveq   #1,d1
.another                                ; 0x809B8, 0x80918: to one that there is
        move.w  room_ship,d0
.search add.w   d1,d0
        bpl.s   .not_below
        move.w  ship_count,d0
        subq.w  #1,d0
.not_below
        cmp.w   ship_count,d0
        blo.s   .in
        moveq   #0,d0
.in     move.w  d0,d2
        mulu.w  #SE_SIZE,d2
        lea     ship_list,a0
        tst.l   SE_NAME(a0,d2.l)
        beq.s   .search
        move.w  d0,room_ship
.none
        move.l  room_door,a1
        tst.w   frame
        bne.s   .running
        clr.w   A_FLAG(a1)
.running
        move.w  A_FLAG(a1),d3           ; its sign is there while it opens
        clr.w   A_FLAG(a1)
        move.w  A_STATE(a1),d0
        tst.w   d3
        beq.s   .closing
        addq.w  #1,d0
        cmp.w   A_COUNT(a1),d0
        bhs.s   .door
        bra.s   .step
.closing
        subq.w  #1,d0
        bmi.s   .door
.step   move.w  d0,A_STATE(a1)
        bsr     behind_mark
.door   move.l  room_exit,a1
        cmp.w   A_SHOWN(a1),d3
        beq.s   .sign
        move.w  d3,A_SHOWN(a1)
        bsr     box_mark
.sign
        move.w  room_ship,d0            ; the light that each of them has to come to
        ext.l   d0
        divu.w  #11,d0
        swap    d0
        move.w  d0,d3
        lea     room_projectors,a3
        moveq   #3-1,d4
.projector
        move.l  (a3)+,a1
        move.w  A_STATE(a1),d5
        tst.w   frame
        bne.s   .moving
        move.w  A_SECOND(a1),d0
        mulu.w  #11,d0
        move.w  d0,A_STATE(a1)
        bra.s   .lit
.moving move.w  d5,d0
        ext.l   d0
        divu.w  #11,d0
        swap    d0
        cmp.w   d3,d0
        beq.s   .lit
        blo.s   .up
        subq.w  #2,d5
.up     addq.w  #1,d5
        bsr     behind_mark             ; its pictures have not the same box
        move.w  d5,A_STATE(a1)
        bsr     behind_mark
.lit    dbra    d4,.projector

        add.w   #$1f0,room_round        ; 0x79560; record: tech.md#view
        moveq   #-$40,d0
        btst    #6,frame+1
        beq.s   .back
        moveq   #$40,d0
.back   add.w   d0,room_angle

        move.w  room_written,d3         ; 0x6E7CC
        addq.w  #1,d3
        cmp.w   #320,d3
        blo.s   .age
        moveq   #0,d3
.age    tst.w   frame
        beq.s   .new
        move.w  room_shown,d0
        cmp.w   room_ship,d0
        beq.s   .same
.new    lea     labels+LABEL_NAME*L_SIZE,a3     ; the texts that go
        moveq   #LABELS-LABEL_NAME-1,d4
.old    move.l  a3,a0
        bsr     label_mark
        clr.w   L_COLOUR(a3)
        lea     L_SIZE(a3),a3
        dbra    d4,.old
        bsr     ship_take
        moveq   #0,d3
.same   move.w  d3,room_written
        lea     labels+LABEL_NAME*L_SIZE,a3     ; 0x6E820
        moveq   #8,d5                   ; when the name comes
        move.w  data_count,d4
        addq.w  #1,d4
.label  move.w  d3,d0
        sub.w   d5,d0
        bmi.s   .hidden
        cmp.w   #$94,d3
        bhi.s   .hidden
        cmp.w   #7,d0
        bls.s   .fading
        moveq   #7,d0
.fading cmp.w   #$8e,d3
        blo.s   .colour
        move.w  #$94,d0
        sub.w   d3,d0
.colour add.w   #DATA_COLOUR,d0
        bra.s   .set
.hidden moveq   #0,d0
.set    cmp.w   L_COLOUR(a3),d0
        beq.s   .steady
        move.l  a3,a0
        tst.w   d0
        beq.s   .goes
        move.w  d0,L_COLOUR(a3)
        bsr     label_mark
        bra.s   .steady
.goes   bsr     label_mark
        clr.w   L_COLOUR(a3)
.steady lea     L_SIZE(a3),a3
        cmp.w   #10,d5                  ; the size two frames after the name, the
        bhs.s   .data                   ; data from the sixteenth on, four apart
        moveq   #10,d5
        bra.s   .next
.data   bne.s   .four
        moveq   #16-4,d5
.four   addq.w  #4,d5
.next   dbra    d4,.label
        moveq   #1,d0
        movem.l (sp)+,d3-d5/a3
        rts

; What an actor's picture covers is to be made again: a1 = actor, which is kept.
; behind_mark is for those that lie behind the ship.
behind_mark:
        st      behind_new
        lea     behind_map,a0
        bsr.s   map_box
box_mark:
        lea     page_maps,a0
        bsr.s   map_box
        lea     page_maps+GROUPS,a0
map_box:
        movem.l d3-d4/a2,-(sp)
        move.w  A_STATE(a1),d0
        move.l  A_PICTURES(a1),a2
        move.l  (a2,d0.w*4),a2
        movem.w (a2),d1-d4              ; left, top, right, bottom
        sub.w   d2,d4                   ; lines less one
        add.w   A_X(a1),d1
        add.w   A_X(a1),d3
        lsr.w   #4,d1
        lsr.w   #4,d3
        sub.w   d1,d3                   ; columns less one
        add.w   A_Y(a1),d2
        mulu.w  #WIDTH/16,d2
        add.w   d1,d2
        add.w   d2,a0
.line   move.l  a0,a2
        move.w  d3,d0
.group  st      (a2)+
        dbra    d0,.group
        lea     WIDTH/16(a0),a0
        dbra    d4,.line
        movem.l (sp)+,d3-d4/a2
        rts

; DOS: 0x6EA5C; record: tech.md#door
; a1 = the sign, a4 = the canvas with its picture: the text into its middle.
exit_paint:
        move.l  a3,-(sp)
        move.l  a1,-(sp)
        lea     big_font,a0
        bsr     font_use
        move.w  #$aa,d0
        bsr     text_line
        move.l  a0,a3
        move.l  (sp)+,a1
        bsr     sign_middle
        moveq   #15,d0
        move.l  a3,a0
        bsr     text_draw
        move.l  (sp)+,a3
        rts

; ------------------------------------------------------------------ the picture

; DOS: 0x914C0, 0x7975C; record: tech.md#falcon
; The page that is not shown.
room_draw:
        movem.l d3-d7/a3-a6,-(sp)
        move.w  room_angle,d0
        move.w  room_round,d1
        bsr     room_ship_begin
        PART    part
.shown  tst.b   base_new
        bne.s   .shown
        tst.b   under_made
        bne.s   .under
        st      under_made
        lea     room_under,a0
        bsr     page_under_make
.under  tst.b   behind_new
        beq.s   .behind
        sf      behind_new
        lea     behind_map,a0
        move.l  a0,map_now
        lea     room_under,a1
        lea     room_behind,a4
        bsr     groups_copy
        moveq   #SHIP_LAYER+1,d3
        move.w  #$7fff,d7
        bsr     actors_over
        lea     behind_map,a0
        bsr     map_clear
.behind moveq   #1,d3
        sub.w   page,d3
        lea     pages,a0
        move.l  (a0,d3.w*4),a4
        lea     page_maps,a0
        lea     view_spans,a6
        tst.w   d3
        beq.s   .first
        lea     GROUPS(a0),a0
        lea     VIEW_H*2(a6),a6
.first  move.l  a0,map_now
        lea     room_behind,a1
        bsr     groups_copy
        PART    part
        lea     room_behind,a5
        bsr     room_ship_show
        PART    part
        lea     labels+LABEL_NAME*L_SIZE,a0
        moveq   #LABELS-LABEL_NAME-1,d6
.label  bsr     label_draw
        lea     L_SIZE(a0),a0
        dbra    d6,.label
        moveq   #1,d3
        moveq   #SHIP_LAYER,d7
        bsr     actors_over
        lea     labels+LABEL_ROTATE*L_SIZE,a0
        bsr     label_draw
        lea     labels+LABEL_TITLE*L_SIZE,a0
        bsr     label_draw
        moveq   #0,d3
        moveq   #0,d7
        bsr     actors_over
        move.l  map_now,a0
        bsr     map_clear
        st      page_ready
        movem.l (sp)+,d3-d7/a3-a6
        rts

; The ship at the angles d0.w and d1.w: the DSP begins with it, or it is drawn.
room_ship_begin:
        tst.b   ship_good
        bgt     dsp_draw
        blt     ship_draw
        lea     covers,a0               ; there is none
        move.w  #VIEW_H-1,d0
.empty  move.w  #-1,(a0)
        lea     COVER_SIZE(a0),a0
        dbra    d0,.empty
        rts

; Onto a page, as view_show in scan.s.
room_ship_show:
        tst.b   ship_good
        bgt     dsp_show
        bra     view_show

; The actors of the layers d3 to d7 that can change, from the back to the front;
; a4 = page.
actors_over:
        move.l  a3,-(sp)
        lea     order,a3
        move.w  actor_count,d6
        bra.s   .next
.actor  move.l  (a3)+,a1
        tst.w   A_SHOWN(a1)
        beq.s   .next
        tst.w   A_UNDER(a1)
        bne.s   .next
        cmp.w   A_LAYER(a1),d3
        bgt.s   .next
        cmp.w   A_LAYER(a1),d7
        blt.s   .next
        bsr     actor_convert
        bsr     delt_over
.next   dbra    d6,.actor
        move.l  (sp)+,a3
        rts

map_clear:                              ; a0 = map
        move.w  #GROUPS/16-1,d0
.clear  clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d0,.clear
        rts

; The groups that a map has marks for: a0 = map, a1 = page from, a4 = page to.
groups_copy:
        movem.l d3/a2-a3,-(sp)
        move.l  a0,d3
        move.w  #GROUPS/4-1,d2
.scan   tst.l   (a0)+
        dbne    d2,.scan
        beq     .done
        lea     -4(a0),a2
        move.l  a2,d1
        sub.l   d3,d1
        lsl.l   #4,d1
        lea     (a1,d1.l),a3            ; four groups
        lea     (a4,d1.l),a2
        move.l  -4(a0),d1
        moveq   #4-1,d0
.group  lsl.l   #8,d1
        bcc.s   .not                    ; a mark is $ff
        move.l  (a3)+,(a2)+
        move.l  (a3)+,(a2)+
        move.l  (a3)+,(a2)+
        move.l  (a3)+,(a2)+
        dbra    d0,.group
        dbra    d2,.scan
        bra.s   .done
.not    lea     16(a3),a3
        lea     16(a2),a2
        dbra    d0,.group
        dbra    d2,.scan
.done   movem.l (sp)+,d3/a2-a3
        rts

; The actors that never change, as a page, a0; what they were converted to is not
; needed again.
page_under_make:
        movem.l d3/a3-a4,-(sp)
        move.l  a0,page_back
        move.l  #dirty,map_back
        move.l  #touched,list_at
        bsr     dirty_clear
        lea     order,a3
        move.w  actor_count,d3
        bra.s   .next
.actor  move.l  (a3)+,a4
        tst.w   A_UNDER(a4)
        beq.s   .next
        move.l  a4,a1
        bsr     actor_convert
        bsr     delt_draw
        move.l  A_CACHE(a4),-(sp)
        GEMDOS  $49,6                   ; Mfree
.next   dbra    d3,.actor
        movem.l (sp)+,d3/a3-a4
        rts

; -------------------------------------------------------------------- the labels

; DOS: 0x9D874, 0xB2A80; record: menu.md#text
; A text in the middle of its place: a0 = text, a1 = label, a2 = left, top, right
; and bottom.
label_make:
        movem.l d3-d7/a2-a6,-(sp)
        move.l  a0,a3
        move.l  a1,a6
        bsr     text_width
        move.w  4(a2),d3
        sub.w   (a2),d3
        sub.w   d0,d3
        asr.w   #1,d3
        add.w   (a2),d3                 ; x
        move.w  6(a2),d6
        sub.w   2(a2),d6
        sub.w   font_height,d6
        asr.w   #1,d6
        add.w   2(a2),d6
        mulu.w  #WIDTH,d6
        lea     L_GROUPS(a6),a5
        clr.w   L_COUNT(a6)
        moveq   #0,d7                   ; line
.line   lea     label_bits,a1
        moveq   #11-1,d0
.clear  clr.l   (a1)+
        dbra    d0,.clear
        move.l  a3,a0
        move.w  d3,d5                   ; x of the letter
        bra     .next
.letter sub.w   font_first,d1
        cmp.w   font_count,d1
        bhs     .next                   ; the font has it not
        move.w  d1,d2
        mulu.w  font_height,d2
        add.w   d7,d2
        move.l  font_glyphs,a1
        moveq   #0,d0
        tst.w   font_wide
        beq.s   .byte
        move.w  (a1,d2.l*2),d0
        swap    d0
        bra.s   .bits
.byte   move.b  (a1,d2.l),d0
        ror.l   #8,d0
.bits   moveq   #15,d2
        and.w   d5,d2
        lsr.l   d2,d0
        move.w  d5,d2
        lsr.w   #4,d2
        lea     label_bits,a1
        or.l    d0,(a1,d2.w*2)
        move.l  font,a1
        moveq   #0,d0
        move.b  (a1,d1.w),d0
        add.w   d0,d5
        addq.w  #FONT_SPACE,d5
.next   moveq   #0,d1
        move.b  (a0)+,d1
        bne.s   .letter
        lea     label_bits,a1
        moveq   #0,d0
.group  move.w  (a1)+,d1
        beq.s   .empty
        move.w  d6,d2
        add.w   d0,d2
        move.w  d2,(a5)+
        move.w  d1,(a5)+
        addq.w  #1,L_COUNT(a6)
.empty  add.w   #16,d0
        cmp.w   #WIDTH,d0
        blo.s   .group
        add.w   #WIDTH,d6
        addq.w  #1,d7
        cmp.w   font_height,d7
        blo     .line
        movem.l (sp)+,d3-d7/a2-a6
        rts

; A label comes, goes or has another colour: a0 = label.
label_mark:
        tst.w   L_COLOUR(a0)
        beq.s   .done
        move.w  L_COUNT(a0),d0
        lea     L_GROUPS(a0),a0
        lea     page_maps,a1
        lea     page_maps+GROUPS,a2
        bra.s   .next
.group  move.w  (a0),d1
        addq.l  #4,a0
        lsr.w   #4,d1
        st      (a1,d1.w)
        st      (a2,d1.w)
.next   dbra    d0,.group
.done   rts

; DOS: 0xB2A80; record: tech.md#text
; a0 = label, which is kept, a4 = page: its pixels in the groups that are made
; again.
label_draw:
        movem.l d3-d7/a0/a5,-(sp)
        move.w  L_COLOUR(a0),d0
        beq     .done
        lsr.w   #1,d0                   ; planes 0 and 1, and so on
        subx.l  d3,d3
        lsr.w   #1,d0
        subx.w  d3,d3
        lsr.w   #1,d0
        subx.l  d4,d4
        lsr.w   #1,d0
        subx.w  d4,d4
        lsr.w   #1,d0
        subx.l  d5,d5
        lsr.w   #1,d0
        subx.w  d5,d5
        lsr.w   #1,d0
        subx.l  d6,d6
        lsr.w   #1,d0
        subx.w  d6,d6
        move.l  map_now,a5
        move.w  L_COUNT(a0),d7
        addq.l  #L_GROUPS,a0
        bra     .next
.group  moveq   #0,d0
        move.w  (a0)+,d0
        move.w  (a0)+,d2
        move.w  d0,d1
        lsr.w   #4,d1
        tst.b   (a5,d1.w)
        beq.s   .next
        lea     (a4,d0.l),a1
        move.w  d2,d1
        swap    d2
        move.w  d1,d2
        move.l  (a1),d0
        eor.l   d3,d0
        and.l   d2,d0
        eor.l   d0,(a1)+
        move.l  (a1),d0
        eor.l   d4,d0
        and.l   d2,d0
        eor.l   d0,(a1)+
        move.l  (a1),d0
        eor.l   d5,d0
        and.l   d2,d0
        eor.l   d0,(a1)+
        move.l  (a1),d0
        eor.l   d6,d0
        and.l   d2,d0
        eor.l   d0,(a1)+
.next   dbra    d7,.group
.done   movem.l (sp)+,d3-d7/a0/a5
        rts
