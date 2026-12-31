; The animations: which there are, their files, their lines, their frames.
; Target: MC68030.  Record: films.md, references browser/tie-scene.js

; DOS: the tables 0xD0C02 ff., out of the player's Z_TIE__.EXE; record: films.md#the-table
; Returns 0 if it is not there or another one.
scenes_load:
        movem.l d3-d4,-(sp)
        moveq   #0,d3
        clr.w   -(sp)
        pea     exe_name
        GEMDOS  $3d,8                   ; Fopen
        move.l  d0,d4
        bmi.s   .done
        clr.w   -(sp)
        move.w  d4,-(sp)
        move.l  #$e8800+EXE_FROM-$c0000,-(sp)
        GEMDOS  $42,10                  ; Fseek
        pea     exe_data
        move.l  #EXE_SIZE,-(sp)
        move.w  d4,-(sp)
        GEMDOS  $3f,12                  ; Fread
        cmp.l   #EXE_SIZE,d0
        bne.s   .close
        EXE     $d0c02,a0               ; its first is the logo's film, state 6
        cmp.w   #6<<8,(a0)
        bne.s   .close
        moveq   #1,d3
.close  move.w  d4,-(sp)
        GEMDOS  $3e,4                   ; Fclose
.done   move.l  d3,d0
        movem.l (sp)+,d3-d4
        rts

; DOS: 0x77CE0 and 0x66338 at its end; record: films.md#a-scene, #the-table
; d0 = state: its animation.  Returns the state that follows it in d0: another one
; if the pilot has left it with Enter or the right button.
scene_play:
        movem.l d3-d5/a3-a5,-(sp)
        move.w  d0,scene_state
        EXE     $d0c02,a0
        moveq   #0,d3                   ; its place in the tables
.find   LE      (a0)+,d1
        beq     .unknown
        cmp.w   d0,d1
        beq.s   .found
        addq.w  #1,d3
        bra.s   .find
.found  move.w  d3,scene_index
        moveq   #0,d4
        lea     never_played,a0         ; 0xA6228
.never  move.w  (a0)+,d0
        beq.s   .open
        cmp.w   scene_state,d0
        bne.s   .never
        bra.s   .past
.open   bsr     scene_open
        tst.w   d0
        beq.s   .left                   ; nor one with something missing
        lea     layers_none,a0
        bsr     layers_play
        move.w  d0,d4
.left   bsr     scene_close
.past
        move.w  scene_index,d3
        EXE     $d0cb0,a0
        tst.w   d4
        beq.s   .next
        EXE     $d0d5c,a0
.next   LE      (a0,d3.w*2),d0
        ext.l   d0
        cmp.w   #7,d0                   ; 0x7851F: that film is not on the CD
        bne.s   .done
        moveq   #8,d0
        bra.s   .done
.unknown
        moveq   #0,d0
.done   movem.l (sp)+,d3-d5/a3-a5
        rts

; Target artefact: a file of the game's RESOURCE folder for this scene.  a0 = name;
; returns 0 if there is none.
scene_file:
        lea     scene_path_end,a1
.name   move.b  (a0)+,(a1)+
        bne.s   .name
        lea     scene_path,a0
; ... a0 = path
scene_file_path:
        move.w  scene_memory_count,d0
        lea     scene_memory,a1
        lea     (a1,d0.w*8),a1
        bsr     file_load
        tst.l   d0
        beq.s   .none
        addq.w  #1,scene_memory_count
.none   rts

; DOS: the first half of 0x77CE0; record: films.md#a-scene
; The files, the film, its lines and the memory for its pictures.  Returns 0 if
; something is missing: the original leaves the film out then.
scene_open:
        movem.l d3-d5/a3-a5,-(sp)
        bsr     scene_begin
        move.w  scene_index,d3
        move.w  scene_state,d4
        ; the film's name
        moveq   #10,d0
        mulu.w  d3,d0
        EXE     $d082e,a4
        add.l   d0,a4
        cmp.w   #390,d4
        bne.s   .named
        move.w  scene_order,d0          ; one for each rank in the Emperor's order
        beq.s   .named
        subq.w  #1,d0
        mulu.w  #10,d0
        EXE     $d0b8a,a4
        add.l   d0,a4
.named  cmp.w   #420,d4
        bne.s   .files
        lea     arm_battles,a5          ; the arm for the later battles: 0x800E8, 0x800C0
.arm    move.w  (a5)+,d0
        beq.s   .files
        bsr     battles_there
        tst.w   d0
        bne.s   .other_arm
        addq.l  #4,a5
        bra.s   .arm
.other_arm
        move.l  (a5),a0
        bsr     scene_file
        tst.l   d0
        beq     .no
        lea     arm_film,a4
.files  moveq   #14,d0                  ; its own file, and what else it needs
        mulu.w  d3,d0
        EXE     $d037a,a0
        add.l   d0,a0
        bsr     scene_file
        tst.l   d0
        beq     .no
        lea     more_files,a3
.more   move.w  (a3)+,d0
        beq.s   .loaded
        move.w  (a3)+,d1
        move.l  (a3)+,a0
        cmp.w   d0,d4
        blo.s   .more
        cmp.w   d1,d4
        bhi.s   .more
        bsr     scene_file
        tst.l   d0
        beq     .no
.loaded bsr     files_scene
        cmp.w   #20,d4                  ; these two have colours that turn
        beq.s   .turns
        cmp.w   #25,d4
        bne.s   .still
.turns  st      turns_on
.still  move.l  #scene_made,made
        move.l  a4,a0
        bsr     film_load
        tst.w   d0
        beq     .no
        move.w  #FRAME_TICKS,frame_ticks
        lea     slow_states,a0
.slow   move.w  (a0)+,d0
        beq.s   .paced
        cmp.w   d0,d4
        bne.s   .slow
        move.w  #24,frame_ticks
.paced  bsr     lines_open
        moveq   #24,d0                  ; its CUST block's file
        mulu.w  d3,d0
        EXE     $cfb6a,a0
        add.l   d0,a0
        bsr     stream_open
        tst.w   d0
        beq.s   .no
        bsr     arena_open
        bra.s   .done
.no     moveq   #0,d0
.done   movem.l (sp)+,d3-d5/a3-a5
        rts

; Target artefact: before and after a scene, a title: what the menus have stays.
scene_begin:
        clr.w   scene_memory_count
        move.w  known_count,known_kept
        move.l  picture_free,picture_kept
        clr.l   stream_actor
        clr.l   arena_block
        clr.w   turn_count
        sf      turns_on
        sf      sort_new
        clr.w   asked
        lea     files,a0
        lea     files_kept,a1
        bra.s   files_copy
; the files of the scene are the only ones, and before the common one
files_scene:
        lea     files,a1
        lea     scene_memory,a0
        move.w  scene_memory_count,d0
        lsl.w   #1,d0
        bra.s   .next
.file   move.l  (a0)+,(a1)+
.next   dbra    d0,.file
        lea     files_kept+8,a0         ; EMPIRE.LFD
        move.l  (a0)+,(a1)+
        move.l  (a0)+,(a1)+
        lea     files+8*FILES,a0
.empty  cmp.l   a0,a1
        bhs.s   .done
        clr.l   (a1)+
        bra.s   .empty
.done   rts
files_copy:
        moveq   #2*FILES-1,d0
.copy   move.l  (a0)+,(a1)+
        dbra    d0,.copy
        rts

scene_close:
        bsr     stream_close
        clr.l   made
        sf      turns_on
        clr.l   stream_actor
        move.w  known_kept,known_count
        move.l  picture_kept,picture_free
        move.w  #FRAME_TICKS,frame_ticks
        move.l  arena_block,d0
        beq.s   .files
        move.l  d0,-(sp)
        GEMDOS  $49,6                   ; Mfree
.files  move.w  scene_memory_count,d0
        beq.s   .free
        subq.w  #1,d0
        move.w  d0,scene_memory_count
        lea     scene_memory,a0
        move.l  (a0,d0.w*8),-(sp)
        GEMDOS  $49,6
        bra.s   .files
.free   lea     files_kept,a0
        lea     files,a1
        bra.s   files_copy

; Target artefact: the memory that is left, for the pictures as planes.  Returns 0 if
; it is too little for the largest one.
arena_open:
        moveq   #-1,d0
        move.l  d0,-(sp)
        GEMDOS  $48,6                   ; Malloc: how much is there
        cmp.l   #ARENA_LEAST,d0
        blt.s   .no
        move.l  d0,-(sp)
        move.l  d0,-(sp)
        GEMDOS  $48,6
        move.l  (sp)+,d1
        move.l  d0,arena_block
        beq.s   .no
        addq.l  #3,d0
        and.w   #$fffc,d0
        move.l  d0,arena
        add.l   d0,d1
        subq.l  #4,d1
        move.l  d1,arena_end
        moveq   #1,d0
        rts
.no     moveq   #0,d0
        rts

; DOS: 0x800C0, 0x800E8; record: films.md#a-scene
; d0 = a battle: whether it and the next two are there.
battles_there:
        movem.l d3-d4,-(sp)
        move.w  d0,d3
        moveq   #3-1,d4
.battle move.w  d3,d0
        ext.l   d0
        divu.w  #10,d0
        lea     battle_number,a0
        tst.w   d0
        beq.s   .one
        add.b   #"0",d0
        move.b  d0,(a0)+
.one    swap    d0
        add.b   #"0",d0
        move.b  d0,(a0)+
        move.l  #".LFD",d0
        move.b  #".",(a0)+
        move.b  #"L",(a0)+
        move.b  #"F",(a0)+
        move.b  #"D",(a0)+
        clr.b   (a0)
        clr.w   -(sp)
        pea     battle_path
        GEMDOS  $3d,8                   ; Fopen
        tst.l   d0
        bmi.s   .no
        move.w  d0,-(sp)
        GEMDOS  $3e,4                   ; Fclose
        addq.w  #1,d3
        dbra    d4,.battle
        moveq   #1,d0
        bra.s   .done
.no     moveq   #0,d0
.done   movem.l (sp)+,d3-d4
        rts

; DOS: 0x78580, 0x787C4, 0x64C10; record: films.md#a-scene, #a-highlight
; a3 = an actor as it is made, in d0 whether the scene does without it.
scene_made:
        moveq   #0,d0
        cmp.l   stream_actor,a3
        bne.s   .picture
        move.w  #$319c,A_LAYER(a3)
        st      sort_new
        rts
.picture
        cmp.w   #130,scene_state
        bne.s   .medal
        cmp.w   #15,A_FLAG(a3)
        bne.s   .medal
        move.w  #$70,A_LIFT(a3)
.medal  cmp.w   #420,scene_state
        bne.s   .done
        move.w  A_FLAG(a3),d1
        beq.s   .done
        cmp.w   #1,d1
        bne.s   .rank
        move.l  #medal_step,A_STEP(a3)
        rts
.rank   move.w  scene_order,d2          ; what a pilot of a lower rank does not have
        subq.w  #2,d2
        cmp.w   d1,d2
        bge.s   .done
        moveq   #1,d0
.done   rts

; DOS: 0x787C4; record: films.md#a-scene
medal_step:
        tst.w   frame
        bne.s   .done
        move.w  scene_order,d0
        cmp.w   #3,d0
        bls.s   .rank
        moveq   #3,d0
.rank   subq.w  #1,d0
        move.w  d0,A_STATE(a3)
.done   rts

; DOS: 0x9F3C0 as for any film, and 0x66338 at the end of a frame; record:
; film.md#frame, films.md#a-scene
; The film that is loaded, or a picture made by a program of its own: a0 = its hooks,
; HOOK_FRAME before the actors' steps and HOOK_AFTER when the frame has been shown.
; Returns whether the pilot has left it with Enter or the right button.
HOOK_FRAME      equ     0
HOOK_AFTER      equ     4

layers_play:
        movem.l d3-d4/a3-a5,-(sp)
        move.l  a0,a5
        bsr     layers_open
        clr.w   frame
        clr.w   image_steps
        clr.w   colour_type
        clr.b   button_was
        clr.b   mouse_seen
        moveq   #0,d1
        move.w  frame_ticks,d1
        move.l  ticks,d0
        sub.l   d1,d0
        move.l  d0,frame_mark
        clr.l   present_took
.frame
        ifd     PACE_ON
        bsr     pace_begin
        endc
        tst.w   film_blocks             ; the title is no film
        beq.s   .hook
        bsr     film_step
.hook   move.l  HOOK_FRAME(a5),a0
        jsr     (a0)
        lea     order,a4                ; 0x939F4: what an actor does by itself
        move.w  actor_count,d3
        bra.s   .next
.actor  move.l  (a4)+,a3
        move.l  A_STEP(a3),d0
        beq.s   .next
        move.l  d0,a0
        jsr     (a0)
.next   dbra    d3,.actor
        tst.b   sort_new
        beq.s   .sorted
        sf      sort_new
        bsr     actor_sort
.sorted bsr     layers_draw
        ifd     PACE_ON
        bsr     pace_ready
        endc
        bsr     scene_wait
        bsr     film_present
        bsr     scene_shown
        bsr     colours_turn
        move.l  HOOK_AFTER(a5),a0
        jsr     (a0)
        bsr     scene_leave
        tst.w   d0
        bne.s   .left
        addq.w  #1,frame
        move.w  film_frames,d0
        cmp.w   frame,d0
        bhi.s   .frame
        moveq   #0,d0
        bra.s   .done
.left   subq.w  #1,d0
.done   move.w  d0,d3
        bsr     idle_finish             ; the canvas is empty again
        move.w  d3,d0
        movem.l (sp)+,d3-d4/a3-a5
        rts

nothing rts

; DOS: 0x66338, 0x8F144; record: films.md#a-scene
; Whether the pilot leaves the picture: 1 for the next one with the space bar or the
; left button, when it is let go; 2 for the way out with Enter or the right one.
scene_leave:
        ifd     REPLAY
        moveq   #0,d0
        rts
        else
        bsr     mouse_take
        move.b  button_was,d0
        move.b  d1,button_was
        not.b   d1
        and.b   d1,d0                   ; let go
        btst    #0,d0
        bne.s   .out
        btst    #1,d0
        bne.s   .next
        move.w  #$b,-(sp)               ; Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        beq.s   .no
        GEMDOS  7,2                     ; Crawcin
        cmp.b   #13,d0
        beq.s   .out
        cmp.b   #" ",d0
        beq.s   .next
.no     moveq   #0,d0
        rts
.next   moveq   #1,d0
        rts
.out    moveq   #2,d0
        rts
        endc

; DOS: 0x97B40 ff.; record: film.md#palettes
; a0 = a PLTT record of an animation whose colours turn: the ranges behind them.
turns_note:
        tst.b   turns_on
        beq     .done
        movem.l d3-d5,-(sp)
        moveq   #0,d0
        moveq   #0,d1
        move.b  (a0)+,d0
        move.b  (a0)+,d1
        sub.w   d0,d1
        addq.w  #1,d1
        mulu.w  #3,d1
        add.l   d1,a0
        moveq   #0,d3
        move.b  (a0)+,d3
        cmp.w   #4,d3
        bls.s   .next
        moveq   #4,d3
        bra.s   .next
.range  move.w  turn_count,d0
        cmp.w   #TURNS_MOST,d0
        bhs.s   .out
        addq.w  #1,turn_count
        mulu.w  #TU_SIZE,d0
        lea     turns,a1
        add.l   d0,a1
        move.l  #$1333,d2
        LE      (a0)+,d1
        beq.s   .none                   ; not at all
        divu.w  d1,d2
        move.w  d2,TU_EVERY(a1)
        moveq   #0,d4
        moveq   #0,d5
        move.b  (a0)+,d4
        move.b  (a0)+,d5
        moveq   #1,d1
        cmp.w   d5,d4
        blo.s   .up
        moveq   #-1,d1
        exg     d4,d5
.up     move.w  d1,TU_WAY(a1)
        move.w  d4,TU_FIRST(a1)
        move.w  d5,TU_LAST(a1)
        move.w  d4,TU_AT(a1)
.next   dbra    d3,.range
        bra.s   .out
.none   subq.w  #1,turn_count
        addq.l  #2,a0
        bra.s   .next
.out    movem.l (sp)+,d3-d5
.done   rts

TU_EVERY        equ     0               ; frames
TU_WAY          equ     2
TU_FIRST        equ     4
TU_LAST         equ     6
TU_AT           equ     8
TU_SIZE         equ     10
TURNS_MOST      equ     32

; DOS: 0x98DC4, 0x99784; record: film.md#palettes
; After a frame is shown the ranges turn, each in its own frames, and only what the
; display has: the film's own colours stay as they are.
colours_turn:
        tst.w   turn_count
        beq     .none
        movem.l d3-d7/a3,-(sp)
        lea     current,a0
        lea     turned_dac,a1
        bsr     palette_copy
        lea     turns,a3
        move.w  turn_count,d7
        bra.s   .next
.range  moveq   #0,d0
        move.w  frame,d0
        move.w  TU_AT(a3),d4
        divu.w  TU_EVERY(a3),d0
        swap    d0
        tst.w   d0
        bne.s   .stays
        add.w   TU_WAY(a3),d4
        cmp.w   TU_FIRST(a3),d4
        bge.s   .low
        move.w  TU_LAST(a3),d4
.low    cmp.w   TU_LAST(a3),d4
        ble.s   .high
        move.w  TU_FIRST(a3),d4
.high   move.w  d4,TU_AT(a3)
.stays  move.w  TU_FIRST(a3),d3         ; the colours in order, to there and on
.colour move.w  d3,d0
        mulu.w  #3,d0
        lea     current,a0
        add.w   d0,a0
        move.w  d4,d0
        mulu.w  #3,d0
        lea     turned_dac,a1
        add.w   d0,a1
        move.b  (a0)+,(a1)+
        move.b  (a0)+,(a1)+
        move.b  (a0)+,(a1)+
        addq.w  #1,d4
        cmp.w   TU_LAST(a3),d4
        ble.s   .around
        move.w  TU_FIRST(a3),d4
.around addq.w  #1,d3
        cmp.w   TU_LAST(a3),d3
        ble.s   .colour
        lea     TU_SIZE(a3),a3
.next   dbra    d7,.range
        lea     turned_dac,a0
        bsr     dac_set
        movem.l (sp)+,d3-d7/a3
        tst.w   d0
        beq.s   .none
        bsr     wait_retrace
        bsr     colours_set
.none   rts

        ifd     SCENE_ON
; Target artefact: a test build's only scene, SCENE.RAW: its number, the pilot's order,
; the display's 64000 bytes and its colours before it.
scene_test:
        movem.l d3-d7/a3,-(sp)
        bsr     scenes_load
        move.l  scene_raw,a0
        move.w  (a0)+,scene_state
        move.w  (a0)+,scene_order
        move.l  pages+4,a1
        move.l  #$0f0f0f0f,d5
        move.l  #$33333333,d6
        move.l  #$55555555,d7
        move.w  #GROUPS-1,-(sp)
.group  PLANES
        subq.w  #1,(sp)
        bpl     .group
        addq.l  #2,sp
        move.l  a0,a3
        lea     current,a1
        bsr     palette_copy
        move.l  a3,a0
        lea     dac,a1
        bsr     palette_copy
        bsr     colours_set
        move.w  scene_state,d0
        cmp.w   #8,d0
        bne.s   .film
        bsr     title_play
        bra.s   .done
.film   bsr     scene_play
.done   movem.l (sp)+,d3-d7/a3
        rts
        endc
