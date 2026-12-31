; TIE Fighter on the Falcon: the LucasArts logo (LOGO.LFD, FILM logo_f), then
; the main menu (MAINMENU.LFD), and behind its third door the Tech Room
; (BLUEPRNT.LFD) with the game's ships.  What the original has before the menu,
; the title and the pilot's registration, and what is behind its other doors is
; not ported: a click there comes back to the menu.
;
; Target: Atari Falcon030, MC68030 (supervisor mode, flat ST-RAM), assembled by
; vasm (Motorola syntax, -m68030, ELF) and linked by vlink to a TOS program.
; It runs in the TIECD folder of the player's own game and reads everything
; from its RESOURCE folder, and the tables of the 3D view from Z_TIE__.EXE.  Any
; key ends the logo, Escape the menu and a room.
;
; Each routine is one or more recovered DOS functions.  The records are
; analysis/functions/film.md, menu.md and tech.md, the references
; browser/tie-film.js, tie-menu.js, tie-flight.js and tie-tech.js.
;
; Calls: arguments in d0-d5/a0-a1, a result in d0; d0-d2/a0-a2 are scratch,
; everything else is kept.
;
;   TAP_ON      write every picture to TAP.LOG: tap.s
;   PACE_ON     write the time of every picture to PACE.LOG: tap.s
;   LIVE_ON     with TAP_ON: the mouse is a script, LIVE.RAW
;   ROOM_ON     with TAP_ON or PACE_ON: no logo, INPUT.RAW goes to the third door
;               and the room gets ROOM.RAW; only the room is recorded
;   VIEWS_ON    with TAP_ON: the ships of VIEWS.RAW to TAP.LOG, and nothing else
;   NO_DSP      as if there were no DSP: the 68030 draws the ships

        ifd     TAP_ON
        ifnd    LIVE_ON
REPLAY          equ     1               ; the menu's input is DOS's, INPUT.RAW
        endc
        endc
        ifd     PACE_ON
REPLAY          equ     1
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
        lea     logo_name,a0
        lea     files,a1
        bsr     file_load
        tst.l   d0
        beq     no_game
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
        ifd     REPLAY
        lea     replay_name,a0
        lea     replay,a1
        bsr     file_load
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
        ifnd    ROOM_ON
        lea     film_name,a0
        bsr     film_load
        tst.w   d0
        beq     .bad
        endc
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
        ifnd    ROOM_ON
        bsr     film_play
        endc
        bsr     menu_load
        tst.w   d0
        beq.s   .unknown
.menu   bsr     menu_play
        ifd     ROOM_ON
        bsr     room_visit
        else
        ifnd    REPLAY
        tst.w   d0
        bne.s   .end
        cmp.w   #150,menu_next          ; [D2F48]: the other doors have nothing
        bne.s   .menu                   ; behind them yet
        bsr     room_visit
        bra.s   .menu
.end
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
        include "pointer.s"
        include "menu.s"
        include "../turn.s"
        include "ship.s"
        include "scan.s"
        include "dsp.s"
        include "room.s"
        ifd     TAP_ON
        include "tap.s"
        else
        ifd     PACE_ON
        include "tap.s"
        endc
        endc

        include "vars.s"
