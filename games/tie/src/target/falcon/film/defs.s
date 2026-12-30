; Names and macros of the film player.  Target: MC68030, vasm Motorola syntax.

WIDTH           equ     320
HEIGHT          equ     200
GROUPS          equ     WIDTH*HEIGHT/16 ; sixteen pixels, a byte each or in eight planes
COLOURS         equ     768
FRAME_TICKS     equ     20              ; [D2B82]
BLOCKS_MOST     equ     32
ACTORS_MOST     equ     16

; A block of a film
B_AT            equ     0               ; its next operation
B_OBJECT        equ     4               ; an actor or a PLTT record
B_KIND          equ     8               ; as in the file: 2 VIEW, 3 actor, 4 PLTT, 5 VOIC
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
A_SIZE          equ     70

FILES           equ     4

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
