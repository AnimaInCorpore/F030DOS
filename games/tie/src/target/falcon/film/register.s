; The registration: the desk where a pilot signs in, before the main menu and
; behind its fifth door.  Target: MC68030.  Record: register.md
;
; The room is a film as the hangar is.  From the back to the front there are
;
;   desk_under    the two pictures of the room that never change, as a page
;   labels        the number of the list's page
;   actors        the officer, the guard, the three buttons, the door
;   a label       the text of the button that deletes a pilot
;   panels        the list, the name, the display, the dialog: a picture of a byte
;                 a pixel each, made again when it changes and kept in planes
;
; What changes marks its groups in a map for each of the two pages, as in room.s.

RECORD_SIZE     equ     $788            ; 0x80244: a pilot; his file has it twice
P_FATE          equ     1               ; [FABC9]: 0, 1 captured, 2 killed
P_RANK          equ     2
P_LEVEL         equ     3
P_SCORE         equ     4
PILOTS_MOST     equ     256             ; files that are looked at
NAME_MOST       equ     8
LIST_LINES      equ     10
SHADOW          equ     $10             ; 0x9D1F3: of the texts that have one

; An entry of the list
PE_NAME         equ     0               ; empty if the file is no pilot's
PE_FATE         equ     9
PE_SIZE         equ     10

; What a place is, `index` of PLACE: the buttons come first
BACK            equ     0
ON              equ     1
DELETE          equ     2
YES             equ     3
NO              equ     4
LIST_PLACE      equ     5
NAME_PLACE      equ     6
DOOR_PLACE      equ     7
BUTTONS         equ     5

; A panel: its box, right and bottom outside, its groups and their pixels at both
; ends, and its groups in planes
PN_BOX          equ     0
PN_COLUMN       equ     8
PN_COLUMNS      equ     10              ; less one
PN_FIRST        equ     12              ; the pixels that it has in the first group
PN_LAST         equ     14
PN_PLANES       equ     16
PN_SIZE         equ     20
        macro   PANEL                   ; left, top, right, bottom, planes
        dc.w    \1,\2,\3,\4,\1/16,(\3-1)/16-\1/16
        dc.w    $ffff>>(\1&15),($ffff<<(15-((\3-1)&15)))&$ffff
        dc.l    \5
        endm

S_LEFT          equ     149             ; the display
S_TOP           equ     102
S_RIGHT         equ     201
S_BOTTOM        equ     188

DESK_LABELS     equ     4               ; the page's number with its shadow, right and
LABEL_DELETE    equ     3               ; below, and the button's text

; DOS: 0x7A4C0 ff.; record: register.md#places
desk_places:
        PLACE   240,80,320,150,DOOR_PLACE,110,0
        PLACE   75,102,127,174,LIST_PLACE,0,0
        PLACE   75,176,127,186,NAME_PLACE,0,0
        PLACE   75,189,85,197,BACK,0,0
        PLACE   117,189,127,197,ON,0,0
desk_places_few:
        PLACE   148,189,200,198,DELETE,0,0      ; only if there is somebody to delete
desk_places_end:
; DOS: 0x7C50C; record: register.md#dialog
dialog_places:
        PLACE   74,103,124,119,YES,0,0
        PLACE   196,103,246,119,NO,0,0
dialog_places_end:

desk_panels:
list_panel:     PANEL   75,102,127,174,list_planes
name_panel:     PANEL   75,176,127,186,name_planes
shown_panel:    PANEL   S_LEFT,S_TOP,S_RIGHT,S_BOTTOM,shown_planes
dialog_panel:   PANEL   70,77,250,123,dialog_planes

page_box        dc.w    92,192,110,195          ; 0x7AC80; one less for the shadow
delete_box      dc.w    148,190,200,198         ; 0x7B200

desk_scene:
        dc.l    desk_input,desk_update,desk_draw
        dc.w    0,$4000

; Target artefact: the registration from its picture to the next.  d0 = 0 before
; the menu, 1 behind its door: two films of one file.  Returns whether Escape
; ended it; without the file the menu is all there is.
desk_visit:
        movem.l d3-d4/a3,-(sp)
        move.w  d0,d3
        tst.b   desk_state
        bmi     .none
        bne     .open
        st      desk_state
        lea     desk_file,a0
        lea     files+40,a1
        bsr     file_load
        tst.l   d0
        beq     .none
        lea     small_name,a0
        lea     small_font,a1
        bsr     font_load
        tst.w   d0
        beq     .none
        move.b  #1,desk_state
        move.w  #-1,desk_loaded
.open   cmp.w   desk_loaded,d3
        beq.s   .kept
        lea     desk_names,a0
        lea     (a0,d3.w*8),a0
        bsr     film_load
        tst.w   d0
        beq.s   .no
        bsr     desk_actors
        beq.s   .no
        move.w  d3,desk_loaded
        st      desk_bare
        bra.s   .taken
.no     st      desk_state
        bra     .none
.kept   lea     desk_film,a0
        bsr     film_take
        bsr     film_rewind
        move.l  desk_door,a1            ; as they are in a film just loaded
        clr.w   A_SHOWN(a1)
        clr.w   A_STATE(a1)
        move.l  desk_guard,a1
        clr.w   A_STATE(a1)
.taken  lea     desk_clear,a0
        move.w  #(desk_clear_end-desk_clear)/2-1,d0
.clear  clr.w   (a0)+
        dbra    d0,.clear
        move.w  #-1,chosen
        move.w  #1,page_count
        moveq   #-1,d0                  ; nothing of it is drawn yet
        move.l  d0,list_drawn
        move.l  d0,name_drawn
        move.l  d0,page_drawn
        st      shown_new
        clr.w   menu_next
        clr.l   place_held
        clr.b   button_was
        clr.b   mouse_seen
        move.l  #124<<16+106,mouse_x    ; 0x7A515
        lea     page_maps,a0
        move.w  #2*GROUPS/4-1,d0
.map    move.l  #-1,(a0)+
        dbra    d0,.map
        ifd     REPLAY                  ; first whom DOS had before, and his level
        move.l  room_replay,a0
        lea     pilot_last,a1
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        addq.l  #2,a0
        move.w  (a0)+,pilot_level
        move.l  a0,replay_at
        move.l  room_replay+4,replay_end
        endc
        pea     temp_name               ; 0x80714
        GEMDOS  $41,6                   ; Fdelete
        move.l  #desk_scene,scene
        st      keys_on
        st      menu_on
        bsr     film_play
        sf      menu_on
        sf      keys_on
        sf      pointer_on
        st      pointer_new
        lea     desk_film,a0
        bsr     film_keep
        move.w  menu_next,d0
        smi     d0
        ext.w   d0
        bra.s   .done
.none   moveq   #0,d0
.done   movem.l (sp)+,d3-d4/a3
        rts

; DOS: 0x7A4C0; record: register.md#setup
; The film's actors by their names; the Z flag if one is missing.
desk_actors:
        movem.l d3/a3-a4,-(sp)
        lea     desk_actor_names,a3
        moveq   #2-1,d3                 ; what never changes
.under  move.l  a3,a0
        lea     actors,a1
        bsr     actor_find
        beq     .done
        move.w  #1,A_UNDER(a1)
        addq.l  #8,a3
        dbra    d3,.under
        lea     desk_guard,a4
        moveq   #2-1,d3
.actor  move.l  a3,a0
        lea     actors,a1
        bsr     actor_find
        beq.s   .done
        move.l  a1,(a4)+
        addq.l  #8,a3
        dbra    d3,.actor
        lea     actors,a1               ; three of one name
        moveq   #3-1,d3
.button move.l  a3,a0
        bsr     actor_find
        beq.s   .done
        move.l  a1,(a4)+
        lea     A_SIZE(a1),a1
        dbra    d3,.button
        moveq   #1,d0
.done   movem.l (sp)+,d3/a3-a4          ; keeps the flags
        rts

; ------------------------------------------------------------------- the pilots

; Target artefact: a0 = a name, as the file NAME.TFR; returns that in a0.
pilot_path:
        lea     pilot_file,a1
        moveq   #NAME_MOST-1,d0
.letter move.b  (a0)+,d1
        beq.s   .end
        move.b  d1,(a1)+
        dbra    d0,.letter
.end    lea     pilot_end,a0
.rest   move.b  (a0)+,(a1)+
        bne.s   .rest
        lea     pilot_file,a0
        rts

; Target artefact: a0 = a name, a1 = where his file goes, d0 = how much of it;
; returns what there was, or -1 if there is no such file.
pilot_read:
        movem.l d3-d5/a3,-(sp)
        move.l  a1,a3
        move.l  d0,d4
        bsr.s   pilot_path
        moveq   #-1,d5
        clr.w   -(sp)
        move.l  a0,-(sp)
        GEMDOS  $3d,8                   ; Fopen
        tst.l   d0
        bmi.s   .done
        move.w  d0,d3
        move.l  a3,-(sp)
        move.l  d4,-(sp)
        move.w  d3,-(sp)
        GEMDOS  $3f,12                  ; Fread
        move.l  d0,d5
        bpl.s   .close
        moveq   #0,d5
.close  move.w  d3,-(sp)
        GEMDOS  $3e,4                   ; Fclose
.done   move.l  d5,d0
        movem.l (sp)+,d3-d5/a3
        rts

; DOS: 0x801B4; record: register.md#record
record_clear:
        lea     pilot_record,a0
        move.w  #RECORD_SIZE/4-1,d0
.clear  clr.l   (a0)+
        dbra    d0,.clear
        move.b  pilot_level+1,pilot_record+P_LEVEL
        lea     pilot_record+$5a,a0
        moveq   #($66-$5a)/4-1,d0
.two    move.l  #$02020202,(a0)+
        dbra    d0,.two
        rts

; DOS: 0x80244; record: register.md#record
; a0 = a name: his record and his level; returns 0 if there is no such file.
pilot_load:
        move.l  a3,-(sp)
        move.l  a0,a3
        move.w  #1,pilot_level
        lea     pilot_record,a1
        move.l  #RECORD_SIZE,d0
        bsr     pilot_read
        tst.l   d0
        bmi.s   .none
        move.l  a3,a0
        lea     pilot_last,a1
        bsr     name_copy
        moveq   #0,d0
        move.b  pilot_record+P_LEVEL,d0
        move.w  d0,pilot_level
        moveq   #1,d0
        bra.s   .done
.none   moveq   #0,d0
.done   move.l  (sp)+,a3
        rts

; DOS: 0x8030C, 0x80374; record: register.md#record
; A new pilot of the name in the field: what a file of that name has in its
; second half stays, otherwise it is as the first.
pilot_create:
        movem.l d3/a3,-(sp)
        bsr.s   record_clear
        lea     file_space,a3
        move.l  a3,a0
        move.w  #2*RECORD_SIZE/4-1,d0
.clear  clr.l   (a0)+
        dbra    d0,.clear
        lea     name_text,a0
        move.l  a3,a1
        move.l  #2*RECORD_SIZE,d0
        bsr     pilot_read
        tst.l   d0
        bmi.s   .new
        move.b  pilot_level+1,RECORD_SIZE+P_LEVEL(a3)
        bra.s   .first
.new    lea     RECORD_SIZE(a3),a1
        bsr     .copy
.first  move.l  a3,a1
        bsr     .copy
        lea     name_text,a0
        bsr     pilot_path
        clr.w   -(sp)
        move.l  a0,-(sp)
        GEMDOS  $3c,8                   ; Fcreate
        tst.l   d0
        bmi.s   .done
        move.w  d0,d3
        move.l  a3,-(sp)
        move.l  #2*RECORD_SIZE,-(sp)
        move.w  d3,-(sp)
        GEMDOS  $40,12                  ; Fwrite
        move.w  d3,-(sp)
        GEMDOS  $3e,4                   ; Fclose
.done   movem.l (sp)+,d3/a3
        rts
.copy   lea     pilot_record,a0
        move.w  #RECORD_SIZE/4-1,d0
.long   move.l  (a0)+,(a1)+
        dbra    d0,.long
        rts

; A name of up to eight letters, a0, to a1, with zeros up to ten bytes.
name_copy:
        moveq   #NAME_MOST-1,d0
.letter move.b  (a0)+,(a1)+
        dbeq    d0,.letter
        beq.s   .short
        clr.b   (a1)+
        clr.b   (a1)
        rts
.short  subq.w  #1,d0
        bmi.s   .two
.zero   clr.b   (a1)+
        dbra    d0,.zero
.two    clr.b   (a1)+
        clr.b   (a1)
        rts

; DOS: 0x7BC00, 0x7BC84; record: register.md#pilots
; The pilot of the number d0 among those that are some: his entry in a0, or 0 and
; the Z flag.
pilot_entry:
        lea     pilots,a0
        move.w  pilot_files,d1
        tst.w   d0
        bpl.s   .next
        bra.s   .none
.entry  tst.b   (a0)
        beq.s   .over
        subq.w  #1,d0
        bmi.s   .found
.over   lea     PE_SIZE(a0),a0
.next   dbra    d1,.entry
.none   sub.l   a0,a0
        moveq   #0,d0
        rts
.found  moveq   #1,d0
        rts

; DOS: 0x7BD28, 0x7BE54, 0x7C078; record: register.md#pilots
; The list, and who signed in last.  He is looked for among all files; the number
; that he has there is taken for one among the pilots, as in the original.
pilots_open:
        movem.l d3/a3,-(sp)
        GEMDOS  $2f,2                   ; Fgetdta
        move.l  d0,-(sp)
        pea     pilot_dta
        GEMDOS  $1a,6                   ; Fsetdta
        lea     pilots,a3
        moveq   #0,d3
        clr.w   -(sp)
        pea     pilot_all
        GEMDOS  $4e,8                   ; Fsfirst
.file   tst.l   d0
        bne.s   .listed
        lea     pilot_dta+30,a0
        lea     PE_NAME(a3),a1
        moveq   #NAME_MOST-1,d0
.letter move.b  (a0)+,d1
        beq.s   .end
        cmp.b   #".",d1
        beq.s   .end
        move.b  d1,(a1)+
        dbra    d0,.letter
.end    clr.b   (a1)
        lea     PE_SIZE(a3),a3
        addq.w  #1,d3
        cmp.w   #PILOTS_MOST,d3
        bhs.s   .listed
        GEMDOS  $4f,2                   ; Fsnext
        bra.s   .file
.listed GEMDOS  $1a,6                   ; Fsetdta: the one before, from the stack
        move.w  d3,pilot_files
        lea     pilots,a3
        bra.s   .next
.check  lea     PE_NAME(a3),a0
        lea     file_space,a1
        move.l  #RECORD_SIZE,d0
        bsr     pilot_read
        cmp.l   #RECORD_SIZE,d0
        beq.s   .pilot
        clr.b   PE_NAME(a3)
        bra.s   .checked
.pilot  addq.w  #1,pilots_here
        move.b  file_space+P_FATE,PE_FATE(a3)
.checked
        lea     PE_SIZE(a3),a3
.next   dbra    d3,.check
        bsr     pages_count
        lea     pilots,a3
        moveq   #0,d3
        bra.s   .search
.other  move.l  a3,a0
        lea     pilot_last,a1
        bsr     names_same
        beq.s   .last
        lea     PE_SIZE(a3),a3
        addq.w  #1,d3
.search cmp.w   pilot_files,d3
        blo.s   .other
        bra.s   .nobody
.last   move.w  d3,chosen
        move.w  d3,d0
        bsr     pilot_entry
        beq.s   .stale
        lea     pilot_shown,a1
        bsr     name_copy
.stale  lea     pilot_shown,a0
        lea     name_text,a1
        bsr     name_copy
        move.w  #1,shown_step
.nobody lea     pilot_shown,a0          ; [F6DF8] stays from the last visit
        lea     pilot_last,a1
        bsr     name_copy
        movem.l (sp)+,d3/a3
        rts

; Two names, a0 and a1, with a zero behind them: the Z flag.
names_same:
.letter move.b  (a0)+,d0
        cmp.b   (a1)+,d0
        bne.s   .done
        tst.b   d0
        bne.s   .letter
.done   rts

; DOS: 0x7BD28; record: register.md#pilots
pages_count:
        moveq   #0,d0
        move.w  pilots_here,d0
        add.w   #LIST_LINES-1,d0
        divu.w  #LIST_LINES,d0
        bne.s   .some
        moveq   #1,d0
.some   move.w  d0,page_count
        rts

; DOS: 0x7B2CC; record: register.md#name
; Who has the name in the field: `chosen` and his page.
pilot_look:
        movem.l d3/a3,-(sp)
        lea     pilots,a3
        moveq   #0,d3                   ; his number among the pilots
        move.w  pilot_files,d2
        bra.s   .next
.entry  tst.b   (a3)
        beq.s   .over
        move.l  a3,a0
        lea     name_text,a1
        bsr     names_same
        beq.s   .found
        addq.w  #1,d3
.over   lea     PE_SIZE(a3),a3
.next   dbra    d2,.entry
        move.w  #-1,chosen
        bra.s   .done
.found  cmp.w   chosen,d3
        beq.s   .done
        move.w  d3,chosen
        ext.l   d3
        divu.w  #LIST_LINES,d3
        cmp.w   page_now,d3
        beq.s   .done
        move.w  d3,d0
        bsr.s   page_turn
.done   movem.l (sp)+,d3/a3
        rts

; DOS: 0x7B0A0; record: register.md#pages
; d0 = the list's page.
page_turn:
        move.w  d0,page_now
        mulu.w  #LIST_LINES,d0
        move.w  d0,list_first
        rts

; DOS: 0x7BF14; record: register.md#dialog
; The pilot that is chosen is no pilot any more.
pilot_forget:
        move.w  chosen,d0
        bsr     pilot_entry
        beq.s   .nobody
        clr.b   (a0)
        subq.w  #1,pilots_here
        bsr     pages_count
        move.w  page_count,d0
        subq.w  #1,d0
        cmp.w   page_now,d0
        bls.s   .page
        move.w  page_now,d0
.page   bsr.s   page_turn
.nobody move.w  #-1,chosen
        st      shown_new
        bra     record_clear

; ------------------------------------------------------------------ what happens

; DOS: 0x8EFE8, 0x8FA54, 0x8FA75; record: register.md#input
; A key, if no button is down or was in the frame before: `key_now`; the same one
; again behind it is lost.  Enter is a click where the pointer is, in d1; Escape
; leaves the room, a target artefact.  Keeps d0.
key_take:
        ifnd    REPLAY
        clr.w   key_now
        tst.b   d1
        bne     .none
        tst.b   button_was
        bne     .none
        movem.l d0-d1,-(sp)
        move.w  key_ahead,d0
        clr.w   key_ahead
        tst.w   d0
        bne.s   .same
        bsr     .poll
        beq.s   .taken
.same   move.w  d0,key_now
        bsr     .poll
        beq.s   .taken
        cmp.w   key_now,d0
        beq.s   .same
        move.w  d0,key_ahead
.taken  movem.l (sp)+,d0-d1
        cmp.w   #13,key_now
        bne.s   .no_click
        moveq   #1,d1
        clr.w   key_now
.no_click
        cmp.w   #27,key_now
        bne.s   .none
        clr.w   key_now
        move.w  #-1,menu_next
        endc
.none   rts
        ifnd    REPLAY
.poll   move.w  #$b,-(sp)               ; Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .polled
        GEMDOS  7,2                     ; Crawcin
        and.w   #$ff,d0                 ; 0 for a key without a letter
.polled rts
        endc

; DOS: 0xAB5A8, 0x7A93C; record: register.md#frame, #input
desk_input:
        tst.w   frame
        beq     .begun
        cmp.w   #1,frame                ; 0x7A93C comes after a frame's picture
        bne.s   .later
        tst.w   desk_loaded
        bne.s   .again
        move.l  #160<<16+130,mouse_x
        st      pointer_new
.again  bsr     pilots_open
.later  bsr     pilot_look
        tst.b   name_text
        sne     d0
        tst.w   chosen
        spl     d1
        and.b   d1,d0
        move.b  d0,delete_shown
.begun  lea     desk_places,a0
        lea     desk_places_end,a1
        tst.b   delete_shown
        bne.s   .places
        lea     desk_places_few,a1
.places bsr     place_take
        clr.b   leaving
        move.w  key_now,d1
        beq.s   .no_key
        movem.l d0/a0,-(sp)
        bsr     name_key
        movem.l (sp)+,d0/a0
.no_key move.l  a0,d1
        beq.s   .done
        move.w  8(a0),d1
        lsr.w   #2,d1
        cmp.w   #BUTTONS,d1
        blo.s   button_event
        subq.w  #NAME_PLACE,d1
        beq.s   .name
        bpl     door_event
        subq.w  #3,d0
        beq     list_event
.done   rts
.name   btst    #0,d0                   ; 1 or 3
        beq.s   .done
        st      name_new
        rts

; DOS: 0xACF30, 0xAD308; record: register.md#pages
; a0 = the button's place, d0 = what happens to it, d1 = its number: it is down
; while the pointer is in it.
button_event:
        lea     buttons_down,a1
        add.w   d1,a1
        tst.w   d0
        beq.s   .done
        subq.w  #2,d0
        bmi.s   .down
        beq.s   .held
        tst.b   (a1)
        beq.s   .done
        clr.b   (a1)
        st      BUTTONS(a1)             ; buttons_hit
.done   rts
.held   movem.w place_at,d1-d2
        cmp.w   (a0),d1
        blt.s   .out
        cmp.w   2(a0),d2
        blt.s   .out
        cmp.w   4(a0),d1
        bge.s   .out
        cmp.w   6(a0),d2
        bge.s   .out
.down   st      (a1)
        rts
.out    clr.b   (a1)
        rts

; DOS: 0x7C288, 0x7C408; record: register.md#name
; d1 = a key for the name.
name_key:
        move.l  #280<<16+115,mouse_x    ; onto the door: Enter is a click there
        st      pointer_new
        lea     name_text,a0
.end    tst.b   (a0)+
        bne.s   .end
        subq.l  #1,a0
        cmp.w   #8,d1
        beq     .back
        cmp.w   #127,d1                 ; the Delete key, 0x5300 there
        beq     .back
        cmp.w   #"a",d1
        blo.s   .large
        cmp.w   #"z",d1
        bhi.s   .large
        sub.w   #$20,d1
.large  cmp.w   #"-",d1
        beq.s   .add
        cmp.w   #"_",d1
        beq.s   .add
        cmp.w   #"0",d1
        blo     .no
        cmp.w   #"9",d1
        bls.s   .add
        cmp.w   #"A",d1
        blo     .no
        cmp.w   #"Z",d1
        bhi     .no
.add    cmp.l   #name_text+NAME_MOST,a0
        bhs.s   .no
        move.b  d1,(a0)+
        bra.s   .new
.back   cmp.l   #name_text,a0
        beq.s   .new
        subq.l  #1,a0
.new    clr.b   (a0)
        move.w  #1,pilot_level
        move.b  #1,pilot_record+P_LEVEL
        st      name_new
        st      shown_new
.no     rts

; DOS: 0x7AEA4; record: register.md#list
; The line where the button is let go, also from outside.
list_event:
        move.w  place_at+2,d0
        sub.w   #102-6,d0
        bpl.s   .below
        moveq   #0,d0
.below  ext.l   d0
        divu.w  #7,d0
        subq.w  #1,d0
        bpl.s   .line
        moveq   #0,d0
.line   cmp.w   #LIST_LINES-1,d0
        ble.s   .last
        moveq   #LIST_LINES-1,d0
.last   add.w   list_first,d0
        move.w  d0,-(sp)
        bsr     pilot_entry
        movem.w (sp)+,d0                ; keeps the flags
        beq.s   .done
        move.w  d0,chosen
        clr.b   pilot_last
        lea     name_text,a1
        bsr     name_copy
        move.w  #1,shown_step
.done   rts

; DOS: 0x7AD2C; record: register.md#door
; d0 = 3: a click.  The door opens to those who have a name and live; the guard
; comes for the others.
door_event:
        tst.b   name_text
        beq     .guard
        move.w  d0,-(sp)
        move.w  chosen,d0
        bsr     pilot_entry
        movem.w (sp)+,d0
        beq.s   .open
        tst.b   PE_FATE(a0)
        bne.s   .guard
.open   subq.w  #3,d0
        seq     leaving
        move.l  desk_guard,a1
        tst.w   A_STATE(a1)
        bne.s   .done
        move.l  desk_door,a1
        move.w  #1,A_FLAG(a1)
        rts
.guard  move.l  desk_door,a1
        tst.w   A_SHOWN(a1)
        bne.s   .done
        move.l  desk_guard,a1
        move.w  #1,A_FLAG(a1)
.done   rts

; DOS: 0xABB4C with 0x7B0A0, 0x7B490, 0x7B270, 0x7AE3C, and 0x7AB60, 0x7AC10;
; record: register.md#frame
; Returns whether something of the picture is another.
desk_update:
        movem.l d3/a3-a4,-(sp)
        lea     buttons_down,a3
        tst.b   delete_shown
        beq     .no_delete
        tst.b   BUTTONS+DELETE(a3)
        beq.s   .kept
        clr.b   BUTTONS+DELETE(a3)
        bsr     desk_dialog
        subq.w  #1,d0
        bne.s   .kept
        lea     name_text,a0
        bsr     pilot_path
        move.l  a0,-(sp)
        GEMDOS  $41,6                   ; Fdelete
        bsr     pilot_forget
.kept   moveq   #DELETE,d0              ; behind the dialog it was still down
        moveq   #4,d1
        sub.b   DELETE(a3),d1
        bsr     button_face
.no_delete
        move.w  shown_step,d0           ; the display: 0x7B490
        beq.s   .shown
        subq.w  #1,d0
        beq.s   .begin
        cmp.w   #$100,shown_count
        bhs.s   .shown
        addq.w  #1,shown_count
        bra.s   .counted
.begin  clr.w   shown_count
        move.w  #2,shown_step
.counted
        st      shown_new
.shown  moveq   #ON,d0                  ; the buttons for another page
        moveq   #1,d1
        sub.b   ON(a3),d1
        sub.b   ON(a3),d1
        bsr     button_face
        tst.b   BUTTONS+ON(a3)
        beq.s   .not_on
        clr.b   BUTTONS+ON(a3)
        move.w  page_now,d0
        addq.w  #1,d0
        cmp.w   page_count,d0
        blo.s   .on
        moveq   #0,d0
.on     bsr     page_turn
.not_on moveq   #BACK,d0
        moveq   #0,d1
        sub.b   BACK(a3),d1
        sub.b   BACK(a3),d1
        bsr     button_face
        tst.b   BUTTONS+BACK(a3)
        beq.s   .not_back
        clr.b   BUTTONS+BACK(a3)
        move.w  page_now,d0
        bgt.s   .back
        move.w  page_count,d0
.back   subq.w  #1,d0
        bsr     page_turn
.not_back
        tst.b   name_new
        beq.s   .named
        clr.b   name_new
        clr.b   pilot_last
        bsr     pilot_look
        moveq   #1,d0
        tst.b   name_text
        bne.s   .name
        moveq   #0,d0
        clr.w   shown_count
.name   move.w  d0,shown_step
        st      shown_new
.named  tst.b   leaving
        beq     .stays
        clr.b   leaving
        move.w  #110,menu_next
        tst.w   chosen
        bpl.s   .known
        bsr     pilot_create
.known  lea     name_text,a0
        lea     pilot_last,a1
        bsr     name_copy
        lea     name_text,a0
        bsr     pilot_load
.stays
        move.l  desk_door,a1
        move.w  A_FLAG(a1),d3
        clr.w   A_FLAG(a1)
        move.w  A_STATE(a1),d0
        tst.w   A_SHOWN(a1)
        bne.s   .door_there
        tst.w   d3
        beq.s   .door
        move.w  d3,A_SHOWN(a1)
        moveq   #0,d0
        bra.s   .door_is
.door_there
        tst.w   d3
        beq.s   .closing
        bsr     .up
        bra.s   .door_is
.closing
        subq.w  #1,d0
        bpl.s   .door_is
        clr.w   A_SHOWN(a1)
        moveq   #0,d0
.door_is
        move.w  d0,A_STATE(a1)
.door   move.l  desk_guard,a1
        move.w  A_FLAG(a1),d3
        clr.w   A_FLAG(a1)
        move.w  A_STATE(a1),d0
        tst.w   d3
        beq.s   .guard_goes
        bsr.s   .up
        bra.s   .guard
.guard_goes
        subq.w  #1,d0
        bpl.s   .guard
        moveq   #0,d0
.guard  move.w  d0,A_STATE(a1)
        bsr     actors_mark
        bsr     desk_refresh
        moveq   #0,d0
        move.b  desk_new,d0
        clr.b   desk_new
        movem.l (sp)+,d3/a3-a4
        rts
.up     addq.w  #1,d0
        cmp.w   A_COUNT(a1),d0
        blo.s   .in
        subq.w  #1,d0
.in     rts

; DOS: 0x92DE0; record: register.md#pages
; d0 = a button's number (+5C), d1 = its picture.
button_face:
        movem.l d1/a2,-(sp)
        lea     desk_buttons,a2
        moveq   #3-1,d2
.button move.l  (a2)+,a1
        cmp.w   A_SECOND(a1),d0
        bne.s   .other
        and.w   #7,d1
        move.w  d1,A_STATE(a1)
.other  dbra    d2,.button
        movem.l (sp)+,d1/a2
        rts

; Target artefact: what an actor covers is made again if it shows another picture
; or comes, goes or changes its layer.
actors_mark:
        movem.l d3/a3-a4,-(sp)
        lea     actors,a3
        lea     actors_seen,a4
        move.w  actor_count,d3
        bra     .next
.actor  tst.w   A_UNDER(a3)
        bne     .same
        moveq   #0,d1
        tst.w   A_SHOWN(a3)
        beq.s   .hidden
        move.l  A_PICTURES(a3),a0
        move.w  A_STATE(a3),d0
        move.l  (a0,d0.w*4),d1
.hidden move.w  A_LAYER(a3),d2
        cmp.l   (a4),d1
        bne.s   .new
        cmp.w   4(a4),d2
        beq.s   .same
.new    move.l  d1,(a4)
        move.w  d2,4(a4)
        move.l  a3,a1
        bsr     box_mark
        st      desk_new
.same   addq.l  #6,a4
        lea     A_SIZE(a3),a3
.next   dbra    d3,.actor
        movem.l (sp)+,d3/a3-a4
        rts

; ------------------------------------------------------------------- the dialog

; DOS: 0x7C4A8, 0x7C50C, 0xA0B2C; record: register.md#dialog
; "Delete Pilot NAME?" in a loop of its own, one picture for each time that the
; input is taken; the film and everything behind it stand still, once the areas
; have been drawn again.  Returns 1 to delete, 2 not to.
desk_dialog:
        movem.l d3/a3,-(sp)
        move.w  desk_blink,-(sp)
        move.w  labels_desk+LABEL_DELETE*L_SIZE+L_COLOUR,-(sp)
        move.w  name_drawn+NAME_MOST+2,-(sp)
        move.l  #160<<16+100,mouse_x
        st      pointer_new
        clr.l   place_held
        clr.w   buttons_down+YES        ; and NO
        clr.w   buttons_hit+YES
        st      dialog_on
        st      dialog_new
        moveq   #0,d3
.again  lea     dialog_places,a0
        lea     dialog_places_end,a1
        bsr     place_take
        move.l  a0,d1
        beq.s   .taken
        move.w  8(a0),d1
        lsr.w   #2,d1
        move.w  buttons_down+YES,-(sp)
        bsr     button_event
        move.w  (sp)+,d0
        cmp.w   buttons_down+YES,d0
        beq.s   .taken
        st      dialog_new
.taken  tst.b   buttons_hit+YES
        beq.s   .not_yes
        moveq   #1,d3
.not_yes
        tst.b   buttons_hit+NO
        beq.s   .not_no
        moveq   #2,d3
.not_no tst.w   menu_next               ; Escape
        beq.s   .stays
        moveq   #2,d3
.stays  tst.b   dialog_on
        bpl.s   .refreshed
        move.b  #1,dialog_on
        bsr     desk_refresh
.refreshed
        tst.b   dialog_new
        beq.s   .drawn
        clr.b   dialog_new
        bsr     dialog_paint
        lea     dialog_panel,a3
        bsr     panel_mark
.drawn  tst.b   desk_new
        beq.s   .same
        clr.b   desk_new
        bsr     desk_draw
.same   bsr     wait_frame
        bsr     .show
        tst.w   d3
        beq     .again
        sf      dialog_on               ; what was there before it, for a moment
        lea     dialog_panel,a3
        bsr     panel_mark
        move.w  (sp)+,name_blink
        bsr     name_paint
        move.w  (sp)+,d0
        bsr     delete_label
        clr.b   desk_new
        bsr     desk_draw
        bsr.s   .show
        move.w  (sp)+,desk_blink
        move.l  #160<<16+180,mouse_x
        st      pointer_new
        move.w  d3,d0
        movem.l (sp)+,d3/a3
        rts
.show   bsr     page_show
        ifd     TAP_ON
        bsr     tap
        endc
        rts

; DOS: 0x7C688, 0xA4AE8, 0x9E9D0, and 0xACF30 with 0x9E89C, 0x9EA88;
; record: register.md#dialog, #drawing
dialog_paint:
        movem.l d3-d7/a3-a4,-(sp)
        lea     dialog_panel,a3
        bsr     panel_begin
        moveq   #$10,d4
        bsr     canvas_fill
        bsr     .inside
        moveq   #8,d4
        moveq   #7,d5
        moveq   #$17,d6
        moveq   #0,d7
        bsr     canvas_rim
        lea     big_font,a0
        bsr     font_use
        moveq   #$12,d0
        bsr     text_line
        lea     desk_text,a1
        moveq   #40-1,d0
.letter move.b  (a0)+,(a1)+
        dbeq    d0,.letter
        move.b  #" ",-1(a1)
        lea     name_text,a0
.name   move.b  (a0)+,(a1)+
        bne.s   .name
        move.b  #"?",-1(a1)
        clr.b   (a1)
        lea     desk_text,a0
        movem.w dialog_panel+PN_BOX,d0-d3
        bsr     .inside
        move.w  d1,d3
        add.w   #14,d3
        moveq   #15,d4
        moveq   #SHADOW,d5
        bsr     canvas_middle
        lea     dialog_places,a4
        lea     buttons_down+YES,a3
        moveq   #$13,d0
        bsr.s   .button
        lea     PLACE_SIZE(a4),a4
        addq.l  #1,a3
        moveq   #$14,d0
        bsr.s   .button
        lea     dialog_panel,a3
        bsr     panel_convert
        movem.l (sp)+,d3-d7/a3-a4
        rts
.inside addq.w  #1,d0
        addq.w  #1,d1
        subq.w  #1,d2
        subq.w  #1,d3
        rts
.button move.w  d0,-(sp)                ; a4 = its place, a3 = whether it is down
        movem.w (a4),d0-d3
        moveq   #0,d4
        bsr     canvas_fill
        bsr.s   .inside
        move.b  (a3),d7
        ext.w   d7
        moveq   #$12,d4
        moveq   #$1c,d5
        moveq   #0,d6
        bsr     canvas_rim
        moveq   #8,d4
        moveq   #7,d5
        moveq   #$17,d6
        tst.w   d7
        beq.s   .up
        moveq   #8,d6
.up     bsr     canvas_rim
        move.w  (sp)+,d0
        bsr     text_line
        movem.w (a4),d0-d3
        moveq   #$12,d4
        tst.w   d7
        beq.s   .text
        subq.w  #2,d2
        subq.w  #2,d3
        moveq   #7,d4
.text   moveq   #0,d5
        bra     canvas_middle

; ------------------------------------------------------------------ the picture

; The areas that are not as they were drawn last: they are made again.
desk_refresh:
        movem.l d3-d4,-(sp)
        moveq   #0,d0                   ; the button's text: 0x7B200
        tst.b   delete_shown
        beq.s   .delete
        moveq   #$14,d0
        tst.b   buttons_down+DELETE
        beq.s   .delete
        moveq   #$12,d0
.delete cmp.w   labels_desk+LABEL_DELETE*L_SIZE+L_COLOUR,d0
        beq.s   .page
        bsr     delete_label
.page   move.w  page_now,d0
        swap    d0
        move.w  page_count,d0
        cmp.l   page_drawn,d0
        beq.s   .display
        move.l  d0,page_drawn
        bsr     page_label
.display
        tst.b   shown_new               ; before the name: it can clear it
        beq.s   .name
        clr.b   shown_new
        bsr     shown_paint
.name
        ifnd    REPLAY
        ifd     LIVE_ON
        move.w  live_taken,d0           ; in a test the time is counted in frames
        lsl.w   #5,d0
        else
        move.w  ticks+2,d0              ; 0x8F930
        endc
        lsr.w   #6,d0
        and.w   #1,d0
        move.w  d0,desk_blink
        endc
        move.w  desk_blink,name_blink
        lea     name_text,a0
        lea     name_drawn,a1
        move.l  (a0)+,d0
        cmp.l   (a1)+,d0
        bne.s   .new_name
        move.l  (a0),d0
        cmp.l   (a1),d0
        bne.s   .new_name
        move.w  name_blink,d0
        cmp.w   name_drawn+NAME_MOST+2,d0
        beq.s   .list
        tst.b   3(a0)                   ; eight letters have no cursor
        bne.s   .list
.new_name
        bsr     name_paint
.list   move.w  chosen,d0
        swap    d0
        move.w  list_first,d0
        move.w  pilots_here,d1
        cmp.l   list_drawn,d0
        bne.s   .new_list
        cmp.w   list_drawn+4,d1
        beq.s   .done
.new_list
        move.l  d0,list_drawn
        move.w  d1,list_drawn+4
        bsr     list_paint
.done   movem.l (sp)+,d3-d4
        rts

; DOS: 0x7B200; record: register.md#dialog
; d0 = the colour of the button's text, 0 for none.
delete_label:
        move.l  d3,-(sp)
        move.w  d0,d3
        lea     labels_desk+LABEL_DELETE*L_SIZE,a0
        tst.w   L_COUNT(a0)
        bne.s   .made
        lea     small_font,a0
        bsr     font_use
        moveq   #$12,d0
        bsr     text_line
        lea     labels_desk+LABEL_DELETE*L_SIZE,a1
        lea     delete_box,a2
        bsr     label_make
        lea     labels_desk+LABEL_DELETE*L_SIZE,a0
.made   move.w  d3,L_COLOUR(a0)
        bne.s   .shown
        move.w  #1,L_COLOUR(a0)         ; it goes: mark what it had
        bsr     label_mark
        lea     labels_desk+LABEL_DELETE*L_SIZE,a0
        clr.w   L_COLOUR(a0)
        bra.s   .done
.shown  bsr     label_mark
.done   st      desk_new
        move.l  (sp)+,d3
        rts

; DOS: 0x7AC80; record: register.md#pages
; Which page of how many, if there is more than one.
page_label:
        movem.l d3/a3-a4,-(sp)
        lea     labels_desk,a3
        moveq   #3-1,d3
.old    move.l  a3,a0
        bsr     label_mark
        clr.w   L_COLOUR(a3)
        lea     L_SIZE(a3),a3
        dbra    d3,.old
        st      desk_new
        cmp.w   #1,page_count
        bls     .done
        lea     desk_text,a0
        moveq   #1,d0
        add.w   page_now,d0
        bsr     number_write
        move.b  #":",(a0)+
        moveq   #0,d0
        move.w  page_count,d0
        bsr     number_write
        lea     small_font,a0
        bsr     font_use
        lea     labels_desk,a3
        lea     .places(pc),a4
        moveq   #3-1,d3
.label  lea     page_box,a0
        lea     size_text,a2            ; a box, a pixel to the right or below
        movem.w (a0),d0-d1
        add.w   (a4),d0
        add.w   2(a4),d1
        movem.w d0-d1,(a2)
        movem.w 4(a0),d0-d1
        add.w   (a4)+,d0
        add.w   (a4)+,d1
        movem.w d0-d1,4(a2)
        lea     desk_text,a0
        move.l  a3,a1
        bsr     label_make
        move.w  (a4)+,L_COLOUR(a3)
        move.l  a3,a0
        bsr     label_mark
        lea     L_SIZE(a3),a3
        dbra    d3,.label
.done   movem.l (sp)+,d3/a3-a4
        rts
.places dc.w    1,0,SHADOW,0,1,SHADOW,0,0,15

; DOS: 0x7AF6C; record: register.md#list
list_paint:
        movem.l d3-d7/a3-a4,-(sp)
        lea     list_panel,a3
        bsr     panel_begin
        move.w  #$f0,d4
        bsr     canvas_fill
        lea     small_font,a0
        bsr     font_use
        moveq   #0,d6
.line   move.w  list_first,d0
        add.w   d6,d0
        move.w  d0,d5
        bsr     pilot_entry
        beq.s   .next
        moveq   #15,d2
        tst.b   PE_FATE(a0)
        beq.s   .lives
        moveq   #4,d2
.lives  cmp.w   chosen,d5
        bne.s   .other
        moveq   #14,d2
.other  move.w  (a3),d0
        addq.w  #2,d0
        moveq   #7,d1
        mulu.w  d6,d1
        add.w   2(a3),d1
        addq.w  #2,d1
        moveq   #SHADOW,d3
        moveq   #NAME_MOST,d4
        bsr     canvas_text
.next   addq.w  #1,d6
        cmp.w   #LIST_LINES,d6
        blo.s   .line
        bsr     panel_convert
        bsr     panel_mark
        movem.l (sp)+,d3-d7/a3-a4
        rts

; DOS: 0x7B3B0; record: register.md#name
; The name, with its cursor in one half of `name_blink`'s time.
name_paint:
        movem.l d3-d7/a3-a4,-(sp)
        lea     name_panel,a3
        bsr     panel_begin
        moveq   #0,d4
        bsr     canvas_fill
        lea     big_font,a0
        bsr     font_use
        lea     name_text,a0
        lea     name_drawn,a1
        move.l  (a0),(a1)+
        move.l  4(a0),(a1)+
        move.w  name_blink,2(a1)
        move.w  (a3),d0
        addq.w  #2,d0
        move.w  2(a3),d1
        addq.w  #1,d1
        moveq   #7,d2
        moveq   #0,d3
        moveq   #NAME_MOST,d4
        bsr     canvas_text
        tst.w   name_blink
        beq.s   .done
        tst.b   name_text+NAME_MOST-1
        bne.s   .done
        lea     name_text,a0
        bsr     text_width
        add.w   (a3),d0
        addq.w  #4,d0
        move.w  2(a3),d1
        addq.w  #7,d1
        move.w  d0,d2
        addq.w  #5,d2
        move.w  d1,d3
        addq.w  #1,d3
        moveq   #7,d4
        bsr     canvas_fill
.done   bsr     panel_convert
        bsr     panel_mark
        movem.l (sp)+,d3-d7/a3-a4
        rts

; DOS: 0x7B4DC with 0x7B578, 0x7B710, 0x7B858, 0x7B9B8; record: register.md#display
; What is known of the pilot.  `shown_count` are the frames since he was chosen;
; everything comes from it: d7.  d6 = lines more for what became of him.
shown_paint:
        movem.l d3-d7/a3-a4,-(sp)
        lea     shown_panel,a3
        bsr     panel_begin
        moveq   #$10,d4
        bsr     canvas_fill
        tst.w   shown_step
        beq     .done
        lea     small_font,a0
        bsr     font_use
        move.w  shown_count,d7
        moveq   #0,d6
        cmp.w   #16,d7
        blo.s   .lives
        tst.b   pilot_record+P_FATE
        beq.s   .lives
        moveq   #-15,d6
        add.w   d7,d6
        cmp.w   #6,d6
        bls.s   .lives
        moveq   #6,d6
.lives  cmp.w   #7,d7
        bls.s   .no_light
        movem.w (a3),d0-d2              ; the light comes down
        move.w  d7,d3
        add.w   d3,d3
        add.w   #S_TOP-14,d3
        cmp.w   #S_BOTTOM,d3
        bls.s   .light
        move.w  #S_BOTTOM,d3
.light  move.w  #$f0,d4
        bsr     canvas_fill
.no_light
        moveq   #$0d,d0                 ; two lines, a letter a frame
        moveq   #0,d5
        moveq   #S_TOP+1,d1
        move.w  #S_LEFT+11,d2
        bsr     .typed
        moveq   #4,d5
        moveq   #$0e,d0
        moveq   #S_TOP+7,d1
        move.w  #S_LEFT+10,d2
        bsr     .typed
        cmp.w   #16,d7
        bhs.s   .found
        moveq   #$10,d0
        bsr     text_line
        moveq   #6,d2
        and.w   d7,d2
        add.w   d2,d2
        add.w   #$13,d2
        move.w  #S_LEFT+10,d0
        move.w  #S_TOP+$24,d1
        moveq   #0,d3
        moveq   #127,d4
        bsr     canvas_text
.found  move.w  d7,d5                   ; two lines that grow from the middle
        cmp.w   #15,d5
        bls.s   .grow
        moveq   #15,d5
.grow   move.w  d5,d4
        lsr.w   #1,d4
        add.w   #$f0,d4
        move.w  #S_LEFT+15,d0
        sub.w   d5,d0
        move.w  #S_RIGHT-15,d2
        add.w   d5,d2
        moveq   #S_TOP+$0e,d1
        moveq   #S_TOP+$0f,d3
        bsr     canvas_fill
        moveq   #S_TOP+$16,d1
        add.w   d6,d1
        move.w  d1,d3
        addq.w  #1,d3
        bsr     canvas_fill
        move.w  d7,d5                   ; and a beam of eight colours down
        sub.w   d6,d5
        sub.w   #15,d5
        ble     .no_beam
        add.w   d5,d5
        subq.w  #7,d5
        move.w  #$f0,d4
        move.w  #S_LEFT,d0
        move.w  #S_RIGHT,d2
.beam   move.w  d5,d1
        bmi.s   .above
        cmp.w   #$3e,d1
        blo.s   .in
        cmp.w   #$f7,d4
        bne.s   .above
        moveq   #$3e,d1
.in     add.w   #S_TOP+$17,d1
        add.w   d6,d1
        cmp.w   #S_BOTTOM,d1
        bhs.s   .above
        move.w  d1,d3
        addq.w  #1,d3
        bsr     canvas_fill
.above  addq.w  #1,d5
        addq.w  #1,d4
        cmp.w   #$f8,d4
        blo.s   .beam
.no_beam
        cmp.w   #2,d7                   ; 0x7B858
        bne.s   .loaded
        bsr     record_clear
        move.w  chosen,d0
        bsr     pilot_entry
        beq.s   .loaded
        bsr     pilot_load
        tst.w   d0
        bne.s   .loaded
        clr.l   name_text
        clr.l   name_text+4
        move.w  #-1,chosen
.loaded cmp.w   #8,d7
        blo     .no_name
        lea     name_text,a0
        moveq   #S_TOP+$11,d1
        moveq   #-8,d4
        add.w   d7,d4
        cmp.w   #7,d4
        bls.s   .light_up
        moveq   #7,d4
.light_up
        add.w   #$f8,d4
        bsr     .middle
        cmp.w   #6,d6
        blo.s   .no_name
        moveq   #$0a,d0
        add.b   pilot_record+P_FATE,d0
        bsr     text_line
        moveq   #S_TOP+$17,d1
        moveq   #7,d4
        and.w   d7,d4
        lsr.w   #1,d4
        add.w   #$fc,d4
        bsr     .middle
.no_name
        move.w  d7,d5
        sub.w   d6,d5
        sub.w   #$12,d5
        bmi.s   .no_data
        cmp.w   #7,d5
        bls.s   .data
        moveq   #7,d5
.data   bsr     .lines
.no_data
        move.w  d7,d1                   ; what the beam has not come to yet
        sub.w   d6,d1
        sub.w   #15,d1
        ble.s   .done
        add.w   d1,d1
        cmp.w   #$3e,d1
        bhs.s   .done
        add.w   #S_TOP+$18,d1
        add.w   d6,d1
        move.w  #S_LEFT,d0
        move.w  #S_RIGHT,d2
        move.w  #S_BOTTOM,d3
        moveq   #$10,d4
        bsr     canvas_fill
.done   bsr     panel_convert
        bsr     panel_mark
        movem.l (sp)+,d3-d7/a3-a4
        rts
.typed  move.w  d7,d4                   ; line d0 at d2, d1, a letter a frame from
        sub.w   d5,d4                   ; frame d5 on
        bmi.s   .not_typed
        cmp.w   #8,d4
        bls.s   .letters
        moveq   #8,d4
.letters
        movem.w d1-d2,-(sp)
        bsr     text_line
        movem.w (sp)+,d1-d2
        move.w  d2,d0
        moveq   #7,d2
        cmp.w   d2,d4
        bhi.s   .bright
        move.w  d4,d2
.bright add.w   #$f0,d2
        moveq   #0,d3
        bra     canvas_text
.not_typed
        rts
.middle move.w  #S_LEFT,d0              ; a0 = text, d1 = line, d4 = colour
        move.w  #S_RIGHT,d2
        move.w  d1,d3
        addq.w  #5,d3
        moveq   #0,d5
        bra     canvas_middle
; The rank, the score and the level under their names; d5 = how bright.
.lines  moveq   #0,d0
        move.b  pilot_record+P_RANK,d0
        addq.w  #1,d0
        bsr     text_line
        move.l  a0,-(sp)
        LEL     pilot_record+P_SCORE,d0
        lea     desk_text,a0
        bsr     number_write
        moveq   #0,d0
        move.b  pilot_record+P_LEVEL,d0
        add.w   #$1d,d0
        bsr     text_line
        move.l  a0,a4                   ; the level
        lea     big_font,a0
        bsr     font_use
        moveq   #8,d0
        moveq   #S_TOP+$18,d1
        bsr     .title
        moveq   #9,d0
        move.w  #S_TOP+$2c,d1
        bsr     .title
        moveq   #$1c,d0
        move.w  #S_TOP+$40,d1
        bsr.s   .title
        lea     small_font,a0
        bsr     font_use
        addq.w  #8,d5
        move.l  (sp)+,a0
        move.w  #S_TOP+$22,d1
        bsr.s   .value
        lea     desk_text,a0
        move.w  #S_TOP+$36,d1
        bsr.s   .value
        move.l  a4,a0
        move.w  #S_TOP+$4a,d1
        bra.s   .value
.title  move.w  d1,-(sp)
        bsr     text_line
        move.w  (sp)+,d1
.value  add.w   d6,d1
        move.w  #S_LEFT+2,d0
        move.w  #$f0,d2
        add.w   d5,d2
        moveq   #SHADOW,d3
        moveq   #127,d4
        bra     canvas_text

; Target artefact: the page that is not shown: record: register.md#falcon
desk_draw:
        movem.l d3-d7/a3-a6,-(sp)
.shown  tst.b   base_new
        bne.s   .shown
        tst.b   desk_bare
        beq.s   .under
        sf      desk_bare
        lea     desk_under,a0
        bsr     page_under_make
.under  moveq   #1,d3
        sub.w   page,d3
        lea     pages,a0
        move.l  (a0,d3.w*4),a4
        lea     page_maps,a0
        tst.w   d3
        beq.s   .first
        lea     GROUPS(a0),a0
.first  move.l  a0,map_now
        lea     desk_under,a1
        bsr     groups_copy
        lea     labels_desk,a0
        moveq   #3-1,d6
.label  bsr     label_draw
        lea     L_SIZE(a0),a0
        dbra    d6,.label
        moveq   #0,d3
        move.w  #$7fff,d7
        bsr     actors_over
        lea     labels_desk+LABEL_DELETE*L_SIZE,a0
        bsr     label_draw
        lea     desk_panels,a3
        moveq   #3-1,d6
        tst.b   dialog_on
        beq.s   .panel
        addq.w  #1,d6
.panel  bsr     panel_draw
        lea     PN_SIZE(a3),a3
        dbra    d6,.panel
        move.l  map_now,a0
        bsr     map_clear
        st      page_ready
        movem.l (sp)+,d3-d7/a3-a6
        rts

; ------------------------------------------------------------------- the panels

; A panel, a3, is drawn on the canvas, which is black before and after: its box in
; d0 to d3.
panel_begin:
        movem.w (a3),d0-d3
        move.w  d2,panel_right
        move.w  d3,d4
        mulu.w  #WIDTH,d4
        add.l   canvas,d4
        move.l  d4,panel_end
        rts

; Its groups from the canvas, a3 = panel.
panel_convert:
        movem.l d3-d7/a3-a6,-(sp)
        move.w  PN_COLUMN(a3),d0
        lsl.w   #4,d0
        move.w  2(a3),d1
        mulu.w  #WIDTH,d1
        move.l  canvas,a0
        add.w   d0,a0
        add.l   d1,a0
        move.w  6(a3),d0
        sub.w   2(a3),d0
        move.w  d0,a5                   ; lines
        move.w  PN_COLUMNS(a3),a6
        move.w  a6,d0
        addq.w  #1,d0
        lsl.w   #4,d0
        move.w  #WIDTH,a4
        sub.w   d0,a4                   ; from the end of a line to the next
        move.l  PN_PLANES(a3),a1
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
.line   move.w  a6,d4
.group  move.w  d4,-(sp)
        PLANES
        move.w  (sp)+,d4
        dbra    d4,.group
        add.l   a4,a0
        subq.w  #1,a5
        tst.w   a5
        bne     .line
        movem.l (sp)+,d3-d7/a3-a6
        rts

; All of a panel, a3, is to be drawn again, on both pages.
panel_mark:
        movem.l d3-d4,-(sp)
        move.w  2(a3),d0
        move.w  6(a3),d3
        sub.w   d0,d3
        mulu.w  #WIDTH/16,d0
        add.w   PN_COLUMN(a3),d0
        lea     page_maps,a0
        add.w   d0,a0
        bra.s   .next
.line   move.l  a0,a1
        lea     GROUPS(a0),a2
        move.w  PN_COLUMNS(a3),d0
.group  st      (a1)+
        st      (a2)+
        dbra    d0,.group
        lea     WIDTH/16(a0),a0
.next   dbra    d3,.line
        st      desk_new
        movem.l (sp)+,d3-d4
        rts

; Its groups that are made again: a3 = panel, a4 = page.
panel_draw:
        movem.l d3-d7/a3-a5,-(sp)
        move.w  2(a3),d0
        move.w  6(a3),d7
        sub.w   d0,d7
        mulu.w  #WIDTH/16,d0
        add.w   PN_COLUMN(a3),d0
        move.l  map_now,a5
        add.w   d0,a5
        lsl.l   #4,d0
        add.l   d0,a4
        move.l  PN_PLANES(a3),a0
        move.w  PN_COLUMNS(a3),d6
        bra     .next
.line   move.w  PN_FIRST(a3),d3
        move.w  d6,d5
        move.l  a4,a1
        move.l  a5,a2
.group  tst.w   d5
        bne.s   .not_last
        and.w   PN_LAST(a3),d3
.not_last
        tst.b   (a2)+
        beq     .other
        not.w   d3
        beq.s   .whole
        move.w  d3,d1
        swap    d1
        move.w  d3,d1
        rept    4
        move.l  (a1),d0
        and.l   d1,d0
        or.l    (a0)+,d0
        move.l  d0,(a1)+
        endr
        bra.s   .drawn
.whole  move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        bra.s   .drawn
.other  lea     16(a0),a0
        lea     16(a1),a1
.drawn  moveq   #-1,d3
        dbra    d5,.group
        lea     WIDTH(a4),a4
        lea     WIDTH/16(a5),a5
.next   dbra    d7,.line
        movem.l (sp)+,d3-d7/a3-a5
        rts

; DOS: 0xA4A8C; record: register.md#drawing
; A box on the canvas: d0 = left, d1 = top, d2 = right, d3 = bottom, both outside,
; d4 = colour; all are kept.
canvas_fill:
        movem.l d0-d6/a0,-(sp)
        sub.w   d0,d2
        ble     .done
        sub.w   d1,d3
        ble     .done
        mulu.w  #WIDTH,d1
        move.l  canvas,a0
        add.l   d1,a0
        add.w   d0,a0
        move.b  d4,d5
        lsl.w   #8,d5
        move.b  d4,d5
        move.w  d5,d4
        swap    d5
        move.w  d4,d5
        move.w  #WIDTH,d6
        sub.w   d2,d6
        moveq   #3,d1
        and.w   d2,d1                   ; bytes, behind the longs
        lsr.w   #2,d2
        bra.s   .next
.line   move.w  d2,d0
        bra.s   .longs
.long   move.l  d5,(a0)+
.longs  dbra    d0,.long
        move.w  d1,d0
        bra.s   .bytes
.byte   move.b  d5,(a0)+
.bytes  dbra    d0,.byte
        add.w   d6,a0
.next   dbra    d3,.line
.done   movem.l (sp)+,d0-d6/a0
        rts

; DOS: 0xA4C28, 0xA4E18; record: register.md#drawing
; A box, d0 to d3, with a rim of a pixel in d4, but its top, or with d7 its bottom,
; in d5; inside d6.  Returns the box inside.
canvas_rim:
        bsr.s   canvas_fill
        movem.w d1/d3,-(sp)
        exg     d4,d5
        tst.w   d7
        bne.s   .below
        move.w  d1,d3
        addq.w  #1,d3
        bra.s   .lit
.below  move.w  d3,d1
        subq.w  #1,d1
.lit    bsr.s   canvas_fill
        exg     d4,d5
        movem.w (sp)+,d1/d3
        addq.w  #1,d0
        addq.w  #1,d1
        subq.w  #1,d2
        subq.w  #1,d3
        exg     d4,d6
        bsr.s   canvas_fill
        exg     d4,d6
        rts

; DOS: 0x9D874; record: menu.md#text
; a0 = text, into the middle of the box d0 to d3; d4 = colour, d5 = its shadow's
; or 0: with one the text is a pixel wider and higher.
canvas_middle:
        movem.l d3-d7/a3,-(sp)
        move.l  a0,a3
        move.w  d0,d6
        move.w  d1,d7
        sub.w   d0,d2
        sub.w   d1,d3
        sub.w   font_height,d3
        tst.w   d5
        beq.s   .plain
        subq.w  #1,d2
        subq.w  #1,d3
.plain  move.w  d2,-(sp)
        bsr     text_width
        move.w  (sp)+,d2
        sub.w   d0,d2
        asr.w   #1,d2
        add.w   d6,d2
        asr.w   #1,d3
        add.w   d7,d3
        move.w  d2,d0
        move.w  d3,d1
        move.w  d4,d2
        move.w  d5,d3
        moveq   #127,d4
        move.l  a3,a0
        bsr.s   canvas_text
        movem.l (sp)+,d3-d7/a3
        rts

; DOS: 0x9D8D8, 0x9D994, 0xB2A80; record: menu.md#font, register.md#drawing
; a0 = text, d0 = x, d1 = line, d2 = colour, d3 = the colour of its shadow, to the
; right and below, or 0, d4 = letters at the most.  It ends at the panel's edges;
; at the right one with a whole letter, which no text of the game comes to.
canvas_text:
        movem.l d3-d7/a2-a6,-(sp)
        mulu.w  #WIDTH,d1
        move.l  canvas,a1
        add.l   d1,a1
        add.w   d0,a1
        move.w  panel_right,d7
        sub.w   d0,d7                   ; pixels to the edge
        move.l  panel_end,a6
        bra     .next
.letter moveq   #0,d1
        move.b  (a0)+,d1
        beq     .done
        sub.w   font_first,d1
        cmp.w   font_count,d1
        bhs     .next                   ; the font has it not
        move.l  font,a3
        moveq   #0,d6
        move.b  (a3,d1.w),d6
        cmp.w   d7,d6
        bge     .done
        sub.w   d6,d7
        subq.w  #FONT_SPACE,d7
        move.w  font_height,d5
        mulu.w  d5,d1
        move.l  font_glyphs,a3
        tst.w   font_wide
        beq.s   .narrow
        add.l   d1,d1
.narrow add.l   d1,a3
        move.l  a1,a4
        bra     .lines
.line   tst.w   font_wide
        beq.s   .byte
        move.w  (a3)+,d0                ; its pixels, the first in bit 15
        bra.s   .bits
.byte   move.b  (a3)+,d0
        lsl.w   #8,d0
.bits   tst.w   d0
        beq.s   .empty
        move.l  a4,a5
.pixel  add.w   d0,d0
        bcc.s   .clear
        move.b  d2,(a5)
        tst.b   d3
        beq.s   .clear
        move.b  d3,1(a5)
        lea     WIDTH(a5),a2
        cmp.l   a6,a2
        bhs.s   .clear
        move.b  d3,(a2)
.clear  addq.l  #1,a5
        tst.w   d0
        bne.s   .pixel
.empty  lea     WIDTH(a4),a4
.lines  dbra    d5,.line
        lea     FONT_SPACE(a1,d6.w),a1
.next   dbra    d4,.letter
.done   movem.l (sp)+,d3-d7/a2-a6
        rts
