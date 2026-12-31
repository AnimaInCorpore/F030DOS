; Names and macros of the film player.  Target: MC68030, vasm Motorola syntax.

        ifd     BIG_VIEW                ; work/falcon_flight.py: the flight's view is in 640 x 480, in memory only
WIDTH           set     320
HEIGHT          set     200
        else
WIDTH           equ     320
HEIGHT          equ     200
        endc
GROUPS          equ     WIDTH*HEIGHT/16 ; sixteen pixels, a byte each or in eight planes
COLOURS         equ     768
FRAME_TICKS     equ     20              ; [D2B82], if a film does not say 24
BLOCKS_MOST     equ     80
ACTORS_MOST     equ     56

; A block of a film
B_AT            equ     0               ; its next operation
B_OBJECT        equ     4               ; an actor or a PLTT record
B_KIND          equ     8               ; as in the file: 2 VIEW, 3 actor or CUST, 4 PLTT, 5 VOIC
B_START         equ     10              ; its first operation
B_SIZE          equ     14

; An actor.  In the comments: the place in the DOS structure
A_X             equ     0               ; +30
A_Y             equ     2               ; +32
A_XPART         equ     4               ; +34
A_YPART         equ     6               ; +36
A_XSPEED        equ     8               ; +38
A_YSPEED        equ     10              ; +3A
A_XSPART        equ     12              ; +3C
A_YSPART        equ     14              ; +3E
A_STATE         equ     16              ; +4A
A_SPART         equ     18              ; +4C
A_SPEED         equ     20              ; +4E
A_SSPART        equ     22              ; +50
A_LAYER         equ     24              ; +44
A_SHOWN         equ     26              ; +46 bit 0
A_LEFT          equ     28              ; +18
A_TOP           equ     30
A_RIGHT         equ     32
A_BOTTOM        equ     34
A_COUNT         equ     36              ; +68: pictures of an ANIM, 0 for a DELT
A_PICTURES      equ     38              ; their addresses
A_CACHE         equ     42              ; the list of its groups: draw.s
A_CACHED        equ     46              ; how many
A_KEY           equ     48              ; what they were made of: picture, x, left, right
A_NAME          equ     58              ; its eight letters in the file
A_FLAG          equ     62              ; +5A, for the scene
A_PAINT         equ     64              ; what else belongs into its picture
A_UNDER         equ     68              ; it is a part of the background, `under`
A_SECOND        equ     70              ; +5C, for the scene too
A_RESOURCE      equ     72              ; its data
A_BOXX          equ     76              ; what its pictures cover, as they were made:
A_BOXY          equ     78              ; left and right added, top and bottom
A_MIRROR        equ     80              ; +54: bit 0 across, bit 1 down
A_LIFT          equ     82              ; its picture makes what is behind it lighter
A_STEP          equ     84              ; called in every frame, or 0: 0x939F4
A_LIST          equ     88              ; what it shows if it has no pictures: layers.s
A_DRAWN         equ     92              ; and where it was drawn
A_TILES         equ     112             ; the tiles that it covers: layers.s
A_SIZE          equ     116

; What a menu or a room does in each frame
S_INPUT         equ     0               ; what the mouse does
S_UPDATE        equ     4               ; returns whether something is new
S_DRAW          equ     8               ; that, onto the page that is not shown
S_WHOLE         equ     12              ; frames at its beginning that draw_actors makes
S_PACE          equ     14              ; its mark in PACE.LOG

; A font
FONT_WIDTHS     equ     0
FONT_GLYPHS     equ     4
FONT_FIRST      equ     8               ; the first letter that it has
FONT_COUNT      equ     10
FONT_HEIGHT     equ     12
FONT_WIDE       equ     14              ; a word for each line of a letter, not a byte
FONT_SIZE       equ     16

FILES           equ     6

        macro   GEMDOS                  ; number, bytes on the stack with it
        move.w  #\1,-(sp)
        trap    #1
        ifle    \2-8
        addq.l  #\2,sp
        else
        lea     \2(sp),sp
        endc
        endm

        macro   XBIOS
        move.w  #\1,-(sp)
        trap    #14
        ifle    \2-8
        addq.l  #\2,sp
        else
        lea     \2(sp),sp
        endc
        endm

; A note for the times of the Tech Room: PART part, a part of a picture's work is
; done; PART load, a ship begins or ends to be loaded
        macro   PART
        ifd     PACE_ON
        ifd     ROOM_ON
        bsr     pace_\1
        endc
        endc
        endm

; A note for the times of the flight's view: a part of a picture's work is done
        macro   FL_TIME
        ifd     FLIGHT_ON
        move.w  #\1,-(sp)
        bsr     fl_time
        endc
        endm

; A little-endian word of a DOS file: LE \1 -> \2 (a data register)
        macro   LE
        move.w  \1,\2
        rol.w   #8,\2
        endm

; ... and a long
        macro   LEL
        move.l  \1,\2
        rol.w   #8,\2
        swap    \2
        rol.w   #8,\2
        endm

; The tables of the animations, as they are in the player's Z_TIE__.EXE: scene.s
EXE_FROM        equ     $ce3d4          ; a piece of the original's data, as `exe_data`
EXE_SIZE        equ     $d0e0c-EXE_FROM

        macro   EXE                     ; link address, address register
        lea     exe_data+\1-EXE_FROM,\2
        endm
