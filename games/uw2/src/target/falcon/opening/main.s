; UW2's opening on the Falcon: the two logos, the title sequence, the intro
; cutscenes, the main menu and the credits.
;
; Target: Atari Falcon030, MC68030 (supervisor mode, flat ST-RAM), assembled by
; vasm (Motorola syntax, -m68030, ELF) and linked by vlink to a TOS program.
; It runs in the folder of the player's own installed game and reads
; everything from there, the tables inside UW2.EXE included.
;
; Each routine is one recovered DOS function; the record of all of them is
; analysis/functions/opening.md, the reference browser/uw2-opening.js.
;
; Calls: arguments in d0-d5/a0-a1, a result in d0; d0-d2/a0-a2 are scratch,
; everything else is kept.
;
;   TITLE       the first cutscene, 9 in the game
;   SCENES      1 plays the intro before the menu, as the game does while no
;               game is saved
;   TAP         write what the program does to TAP.LOG: tap.s

        ifnd    TITLE
TITLE           equ     9
        endc
        ifnd    SCENES
SCENES          equ     1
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
        clr.l   -(sp)
        GEMDOS  $20,6                   ; Super
        move.l  d0,old_ssp
        move.l  #vram_space+15,d0
        and.w   #$fff0,d0
        move.l  d0,vram
        move.l  #mirror_space+15,d0
        and.w   #$fff0,d0
        move.l  d0,mirror
        move.l  #page_space+15,d0
        and.w   #$fff0,d0
        move.l  d0,pages
        bsr     exe_tables
        tst.w   d0
        beq     no_game
        TAPOPEN
        bsr     hw_open
        bsr     opening

; Target artefact: back to TOS, from any depth of calls.
quit:
        lea     stack_top,sp
        bsr     hw_close
        TAPCLOSE
quit_dos:
        move.l  old_ssp,-(sp)
        GEMDOS  $20,6
        clr.w   -(sp)
        trap    #1

no_game:
        pea     no_game_text
        GEMDOS  9,6                     ; Cconws
        GEMDOS  7,2                     ; Crawcin
        bra     quit_dos

; Target artefact: a file of the game is missing or there is no memory for it.
no_file:
        lea     stack_top,sp
        bsr     hw_close
        TAPCLOSE
        pea     no_file_text
        GEMDOS  9,6
        GEMDOS  7,2
        bra     quit_dos

; DOS: main 0x88940 up to the menu: what can be seen of main_init 0x88976,
; 0x88B3F, main_menu; record: opening.md#route
opening:
        moveq   #0,d0
        move.w  #199,d1
        moveq   #0,d2
        bsr     build_rows              ; 0x5F20
        bsr     clip_full
        TAP     6
        bsr     flip_rows
        moveq   #1,d0
        bsr     font_load
        moveq   #5,d0
        moveq   #6,d1
        bsr     picture_show
        moveq   #6,d0
        moveq   #7,d1
        bsr     picture_show
        bsr     cursor_set
        bsr     reset_clip
        moveq   #0,d0
        bsr     pal_load
.wait   bsr     event_pump              ; 0x88B3F
        cmp.w   #3,d0
        bgt.s   .wait
        move.w  #TITLE,d0
        bsr     cutscene_play
        moveq   #SCENES,d0
        bra     main_menu

        include "hw.s"
        include "video.s"
        include "draw.s"
        include "text.s"
        include "files.s"
        include "input.s"
        include "cutscene.s"
        include "menu.s"
        ifd     TAP_ON
        include "tap.s"
        endc

        data

no_game_text:
        dc.b    13,10,"This is not the folder of Ultima Underworld II,",13,10
        dc.b    "or not the version with an UW2.EXE of 675968 bytes.",13,10,0
no_file_text:
        dc.b    27,"E",13,10,"A file of the game is missing or cannot be loaded:",13,10,0
        even

        include "vars.s"
