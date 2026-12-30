; Names and macros of the opening.  Target: MC68030, vasm Motorola syntax.

WIDTH           equ     320
HEIGHT          equ     200
VRAM            equ     $40000          ; 64K addresses of four planes, a byte a pixel
PAGE2           equ     $3f00           ; [2CD4]
SPARE           equ     PAGE2+16000     ; [2CD6]
BLOCKS          equ     VRAM/32
PAGE_BLOCKS     equ     WIDTH*HEIGHT/32
PAGE2_BLOCK     equ     PAGE2*4/32
SHOWN           equ     64000           ; bytes of a picture in eight planes
MORPHS          equ     16
CYCLES          equ     16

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

; Record a call for work/opening_check.mjs, with the arguments it compares:
; TAP number,word,word,...   Nothing in the program that is played.
        macro   TAP
        ifd     TAP_ON
        move.l  a0,-(sp)
        lea     tap_args,a0
        ifnb    \2
        move.w  \2,(a0)
        endc
        ifnb    \3
        move.w  \3,2(a0)
        endc
        ifnb    \4
        move.w  \4,4(a0)
        endc
        ifnb    \5
        move.w  \5,6(a0)
        endc
        ifnb    \6
        move.w  \6,8(a0)
        endc
        ifnb    \7
        move.w  \7,10(a0)
        endc
        ifnb    \8
        move.w  \8,12(a0)
        endc
        ifnb    \9
        move.w  \9,14(a0)
        endc
        move.w  #\1,tap_id
        bsr     tap
        move.l  (sp)+,a0
        endc
        endm

        macro   TAPOPEN
        ifd     TAP_ON
        bsr     tap_open
        endc
        endm

        macro   TAPCLOSE
        ifd     TAP_ON
        bsr     tap_close
        endc
        endm
