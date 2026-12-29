; TIE Fighter's LucasArts logo on the Falcon: LOGO.LFD, FILM logo_f.
;
; Target: Atari Falcon030, MC68030 (supervisor mode, flat ST-RAM), assembled by
; vasm (Motorola syntax, -m68030, ELF) and linked by vlink to a TOS program.
; It runs in the TIECD folder of the player's own game and reads everything
; from its RESOURCE folder.  Any key ends it.
;
; Each routine is one or more recovered DOS functions; the record of all of
; them is analysis/functions/film.md, the reference browser/tie-film.js.
;
; Calls: arguments in d0-d5/a0-a1, a result in d0; d0-d2/a0-a2 are scratch,
; everything else is kept.
;
;   TAP_ON      write every picture to TAP.LOG: tap.s
;   PACE_ON     write the time of every picture to PACE.LOG: tap.s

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
        beq.s   no_game
        lea     empire_name,a0
        lea     files+8,a1
        bsr     file_load
        tst.l   d0
        beq.s   no_game
        clr.l   -(sp)
        GEMDOS  $20,6                   ; Super
        move.l  d0,old_ssp
        bsr     video_init
        lea     film_name,a0
        bsr     film_load
        tst.w   d0
        beq.s   .bad
        ifd     TAP_ON
        bsr     tap_open
        endc
        bsr     hw_open
        bsr     film_play
        bsr     hw_close
        ifd     TAP_ON
        bsr     tap_close
        endc
        ifd     PACE_ON
        bsr     pace_write
        endc
.done   move.l  old_ssp,-(sp)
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
        ifd     TAP_ON
        include "tap.s"
        else
        ifd     PACE_ON
        include "tap.s"
        endc
        endc

        include "vars.s"
