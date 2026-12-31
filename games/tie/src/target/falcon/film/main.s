; TIE Fighter on the Falcon: the LucasArts logo (LOGO.LFD, FILM logo_f), the title
; (TITLE.LFD), the opening's films, the registration of the pilot (REGISTER.LFD), then
; the main menu (MAINMENU.LFD); behind its third door the Tech Room (BLUEPRNT.LFD) with
; the game's ships, behind the fifth the registration again.  The opening's last two
; parts, the game's own logo and the credits, are not ported, nor is what the films
; behind the other doors lead to: from there it goes back to the menu.
;
; Target: Atari Falcon030, MC68030 (supervisor mode, flat ST-RAM), assembled by
; vasm (Motorola syntax, -m68030, ELF) and linked by vlink to a TOS program.
; It runs in the TIECD folder of the player's own game and reads everything
; from its RESOURCE and ASTREAM folders, and the tables of the films and the 3D view
; from Z_TIE__.EXE.  Enter or the right button leaves the opening for the registration,
; Space or the left one a film for the next; Escape the menu and a room.  The pilots are the files NAME.TFR
; of that folder: the registration makes and deletes them, as in the original.
;
; Each routine is one or more recovered DOS functions.  The records are
; analysis/functions/film.md, title.md, films.md, register.md, menu.md and tech.md, the
; references browser/tie-film.js, tie-title.js, tie-scene.js, tie-register.js,
; tie-menu.js, tie-flight.js and tie-tech.js.
;
; Calls: arguments in d0-d5/a0-a1, a result in d0; d0-d2/a0-a2 are scratch,
; everything else is kept.
;
;   TAP_ON      write every picture to TAP.LOG: tap.s
;   PACE_ON     write the time of every picture to PACE.LOG: tap.s
;   LIVE_ON     with TAP_ON: the mouse is a script, LIVE.RAW
;   ROOM_ON     with TAP_ON or PACE_ON: no logo, INPUT.RAW goes to the third door
;               and the room gets ROOM.RAW; only the room is recorded
;   DESK_ON     with ROOM_ON: the registration instead, 1 the one before the menu, 2
;               the one behind its fifth door
;   VIEWS_ON    with TAP_ON: the ships of VIEWS.RAW to TAP.LOG, and nothing else
;   NO_DSP      as if there were no DSP: the 68030 draws the ships

;   SCENE_ON    with TAP_ON or PACE_ON: SCENE.RAW has the number of an animation, the
;               rank in the Emperor's order and what the display has before; only it
;   FLIGHT_ON   the 3D view with the frames of a recorded flight, and nothing else: ftest.s
        ifd     TAP_ON
        ifnd    LIVE_ON
REPLAY          equ     1               ; the menu's input is DOS's, INPUT.RAW
        endc
        endc
        ifd     PACE_ON
REPLAY          equ     1
RAW_TICKS       equ     1
        endc
        ifd     FLIGHT_ON
RAW_TICKS       equ     1
        endc

        include "defs.s"

        text

        xdef    _main
_main:
        move.l  4(sp),a5                ; the base page
        lea     stack_top,sp
        move.l  $c(a5),d0
        add.l   $14(a5),d0
        add.l   $1c(a5),d0
        add.l   #$100,d0
        move.l  d0,-(sp)
        move.l  a5,-(sp)
        clr.w   -(sp)
        GEMDOS  $4a,12                  ; Mshrink
        ifd     FLIGHT_ON
        clr.l   -(sp)
        GEMDOS  $20,6                   ; Super
        move.l  d0,old_ssp
        bsr     video_init
        bsr     hw_open
        bsr     flight_test
        bsr     hw_close
        bra     .done
        endc
        lea     empire_name,a0
        lea     files+8,a1
        bsr     file_load
        tst.l   d0
        beq     no_game
        lea     menu_file,a0
        lea     files+16,a1
        bsr     file_load
        tst.l   d0
        beq     no_game
        lea     text_file,a0
        lea     files+24,a1
        bsr     file_load
        tst.l   d0
        beq     no_game
        ifd     SCENE_ON
        lea     scene_raw_name,a0
        lea     scene_raw,a1
        bsr     file_load
        else
        ifd     REPLAY
        lea     replay_name,a0
        lea     replay,a1
        bsr     file_load
        endc
        endc
        ifd     ROOM_ON
        lea     room_input_name,a0
        lea     room_replay,a1
        bsr     file_load
        endc
        ifd     LIVE_ON
        lea     live_name,a0
        lea     live,a1
        bsr     file_load
        endc
        clr.l   -(sp)
        GEMDOS  $20,6                   ; Super
        move.l  d0,old_ssp
        bsr     video_init
        bsr     pointer_init
        bsr     standard_load
        tst.w   d0
        beq     .bad
        ifd     TAP_ON
        bsr     tap_open
        endc
        ifd     VIEWS_ON
        bsr     menu_load
        bsr     room_load
        bsr     tap_views
        bra     .done
        endc
        bsr     hw_open
        bsr     scenes_load
        tst.w   d0
        beq     .unknown
        ifd     SCENE_ON
        bsr     scene_test
        else
        ifd     REPLAY
        ifnd    ROOM_ON
        moveq   #6,d0
        bsr     scene_play
        endc
        bsr     menu_load
        tst.w   d0
        beq     .unknown
        ifd     DESK_ON
        ifeq    DESK_ON-2
        bsr     menu_play
        endc
        moveq   #DESK_ON-1,d0
        bsr     desk_visit
        else
        bsr     menu_play
        ifd     ROOM_ON
        bsr     room_visit
        endc
        endc
        else
        moveq   #6,d0
        ifd     LIVE_ON
        bsr     scene_play              ; the logo, and not all of the opening
        moveq   #100,d0
        endc
.state  bsr     state_play
        tst.w   d0
        bpl.s   .state
        beq.s   .state
        cmp.w   #STATE_BAD,d0
        beq.s   .unknown
        endc
        endc
        bsr     hw_close
        ifd     TAP_ON
        bsr     tap_close
        endc
        ifd     PACE_ON
        bsr     pace_write
        endc
        bra.s   .done
.unknown
        bsr     hw_close
        bra.s   .bad
.done   bsr     dsp_close
        move.l  old_ssp,-(sp)
        GEMDOS  $20,6
        clr.w   -(sp)
        trap    #1
.bad    move.l  old_ssp,-(sp)
        GEMDOS  $20,6

STATE_END       equ     -1
STATE_BAD       equ     -2

; DOS: 0x672DF; record: films.md#the-table
; One state of the game, d0; returns the one that follows, or that the pilot has
; pressed Escape.  What is not ported yet leads back to the hangar, and the end of the
; opening (80, the game's own logo) to the registration.
state_play:
        cmp.w   #8,d0
        beq.s   .title
        cmp.w   #100,d0
        beq.s   .desk
        cmp.w   #101,d0
        beq.s   .desk
        cmp.w   #110,d0
        beq.s   .menu
        cmp.w   #150,d0
        beq.s   .room
        cmp.w   #80,d0
        beq.s   .registration
        bsr     scene_play
        tst.w   d0
        bne.s   .done
        moveq   #110,d0
.done   rts
.registration
        moveq   #100,d0
        rts
.title  bsr     title_play              ; 0x668A0
        tst.w   d0
        bne.s   .registration
        moveq   #10,d0
        rts
.desk   move.w  d0,-(sp)
        bsr.s   .begin
        move.w  (sp)+,d1
        tst.w   d0
        beq.s   .bad
        moveq   #-100,d0
        add.w   d1,d0
        move.w  d0,-(sp)
        bsr     desk_visit
        tst.w   (sp)+
        beq.s   .hangar                 ; Escape: only the one before the menu ends all
        moveq   #0,d0
        bra.s   .hangar
.room   bsr     room_visit
        moveq   #0,d0                   ; Escape leaves the room only
.hangar tst.w   d0                      ; Escape
        bne.s   .end
        moveq   #110,d0
        rts
.menu   bsr.s   .begin
        tst.w   d0
        beq.s   .bad
        bsr     menu_play
        tst.w   d0
        bne.s   .end
        move.w  menu_next,d0
        rts
.end    moveq   #STATE_END,d0
        rts
.bad    moveq   #STATE_BAD,d0
        rts
.begin  moveq   #1,d0
        tst.b   menu_ready
        bne.s   .ready
        bsr     menu_load
        tst.w   d0
        beq.s   .ready
        st      menu_ready
.ready  rts

no_game:
        pea     no_game_text
        GEMDOS  9,6                     ; Cconws
        GEMDOS  7,2                     ; Crawcin
        clr.w   -(sp)
        trap    #1

; Target artefact: a whole file into memory of its own.  a0 = name, a1 = where
; its address and its end are noted; returns the address or 0.
file_load:
        movem.l d3-d5/a3,-(sp)
        move.l  a1,a3
        clr.w   -(sp)
        move.l  a0,-(sp)
        GEMDOS  $3d,8                   ; Fopen
        tst.l   d0
        bmi.s   .none
        move.w  d0,d5
        move.w  #2,-(sp)
        move.w  d5,-(sp)
        clr.l   -(sp)
        GEMDOS  $42,10                  ; Fseek
        move.l  d0,d3
        clr.w   -(sp)
        move.w  d5,-(sp)
        clr.l   -(sp)
        GEMDOS  $42,10
        move.l  d3,-(sp)
        GEMDOS  $48,6                   ; Malloc
        move.l  d0,d4
        beq.s   .close
        move.l  d4,-(sp)
        move.l  d3,-(sp)
        move.w  d5,-(sp)
        GEMDOS  $3f,12                  ; Fread
        cmp.l   d3,d0
        beq.s   .close
        moveq   #0,d4
.close  move.w  d5,-(sp)
        GEMDOS  $3e,4                   ; Fclose
        move.l  d4,d0
        move.l  d0,(a3)+
        add.l   d3,d0
        move.l  d0,(a3)
        move.l  d4,d0
        bra.s   .done
.none   moveq   #0,d0
.done   movem.l (sp)+,d3-d5/a3
        rts

        include "hw.s"
        include "film.s"
        include "palette.s"
        include "draw.s"
        include "idle.s"
        include "layers.s"
        include "stream.s"
        include "lines.s"
        include "scene.s"
        include "title.s"
        include "pointer.s"
        include "menu.s"
        include "../turn.s"
        include "ship.s"
        include "scan.s"
        include "dspio.s"
        include "dsp.s"
        include "room.s"
        include "register.s"
        ifd     FLIGHT_ON
        ifd     BIG_VIEW
WIDTH           set     640
HEIGHT          set     480
        endc
        include "flight.s"
        include "sprites.s"
        include "space.s"
        include "fview.s"
        include "ftest.s"
        ifd     BIG_VIEW
WIDTH           set     320
HEIGHT          set     200
        endc
        endc
        ifd     TAP_ON
        include "tap.s"
        else
        ifd     PACE_ON
        include "tap.s"
        endc
        endc

        include "vars.s"
        ifd     FLIGHT_ON
        ifd     BIG_VIEW
WIDTH           set     640
HEIGHT          set     480
        endc
        include "fvars.s"
        endc
