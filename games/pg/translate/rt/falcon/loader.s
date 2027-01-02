; Panzer General on the Falcon: the program that is started.  It reads the translated game and the PC's memory as
; it is at main() from PGF030.DAT, which translate/falcon.py makes from the player's own PANZER.EXE, and goes there.
; Target: Falcon030, TOS 4, vasm and vlink.  No DOS counterpart.

GEMDOS  macro                           ; number, bytes on the stack with it
        move.w  #\1,-(a7)
        trap    #1
        lea     \2(a7),a7
        endm

SCREEN  equ     768*480                 ; as much as a television takes (video.s)
KEPT    equ     $100000                 ; for the map's shapes, unpacked (../shapes.s)
GROUND  equ     640*480+8               ; for the map without its units (../ground.s)

        text
        xdef    _main
_main:  move.l  4(a7),a5                ; the base page
        lea     stack,a7
        move.l  $c(a5),d0
        add.l   $14(a5),d0
        add.l   $1c(a5),d0
        add.l   #$100,d0
        move.l  d0,-(a7)
        move.l  a5,-(a7)
        clr.w   -(a7)
        GEMDOS  $4a,12                  ; Mshrink
        bsr     open
        move.l  d0,d7
        bpl.s   .there
        pea     folder                  ; started from elsewhere
        GEMDOS  $3b,6                   ; Dsetpath
        bsr     open
        move.l  d0,d7
        bmi     no_data
.there  lea     header,a4
        move.l  a4,a0
        moveq   #HE_SIZE,d0
        bsr     read_at
        cmp.l   #"PGF1",(a4)
        bne     no_data

        move.l  #SCREEN+16,d0
        moveq   #0,d1                   ; where the screen can be
        bsr     memory
        add.l   #15,d0
        and.w   #$fff0,d0
        move.l  d0,pr_screen
        move.w  #3,-(a7)
        move.l  #KEPT,-(a7)
        GEMDOS  $44,8                   ; Mxalloc; it goes without, too
        tst.l   d0
        ble.s   .poor
        addq.l  #3,d0
        and.w   #$fffc,d0
        move.l  d0,pr_kept
        add.l   #KEPT-4,d0
        move.l  d0,pr_kept+4
        move.w  #3,-(a7)
        move.l  #GROUND+4,-(a7)
        GEMDOS  $44,8
        tst.l   d0
        ble.s   .poor
        addq.l  #3,d0
        and.w   #$fffc,d0
        move.l  d0,pr_ground
.poor   move.l  HE_LINEAR(a4),d0        ; the PC's memory, with the program in a hole of it
        move.l  d0,pr_heap
        add.l   #$10000,d0
        moveq   #3,d1
        bsr     memory
        add.l   HE_LINEAR(a4),d0        ; the PC's address 0 would be there: a multiple of 64 K
        add.l   #$ffff,d0
        clr.w   d0
        move.l  d0,a6
        move.l  a6,a3
        sub.l   HE_TOP(a4),a3           ; the program begins here

        pea     reading
        GEMDOS  9,6
        move.l  a6,a0                   ; nothing anywhere
        sub.l   HE_LINEAR(a4),a0
        move.l  HE_LINEAR(a4),d0
        lsr.l   #4,d0
.clear  clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        subq.l  #1,d0
        bne.s   .clear
        move.l  a3,a0                   ; the program
        move.l  HE_CODE(a4),d0
        bsr     read_at
        move.l  pr_screen,a0            ; the places to be moved, for a moment where the screen will be
        move.l  HE_MOVES(a4),d0
        bsr     read_at
        move.l  a3,d0
        sub.l   HE_ORG(a4),d0
        swap    d0                      ; so many times 64 K
        move.l  a3,a1
        move.l  pr_screen,a0
        move.l  HE_MOVES(a4),d2
        lea     (a0,d2.l),a2
.move   cmp.l   a2,a0
        bhs.s   .moved
        moveq   #0,d1                   ; words from the last one, 0: 255 and more
        move.b  (a0)+,d1
        bne.s   .near
        add.l   #255*2,a1
        bra.s   .move
.near   lea     (a1,d1.l*2),a1
        add.w   d0,(a1)
        bra.s   .move
.moved  move.l  a6,a0                   ; the PC's memory: its lowest part,
        move.l  HE_LOW(a4),d0
        sub.l   d0,a0
        bsr     read_at
        move.l  a6,a0                   ; and that of the program
        sub.l   HE_END(a4),a0
        move.l  HE_SNAP(a4),d0
        bsr     read_at
        move.w  d7,-(a7)
        GEMDOS  $3e,4                   ; Fclose

        clr.l   -(a7)
        GEMDOS  $20,6                   ; Super
        move.l  d0,pr_ssp
        movec   cacr,d0
        or.w    #$0808,d0               ; forget both caches
        movec   d0,cacr
        lea     params,a0
        jmp     (a3)

open:   clr.w   -(a7)
        pea     name
        GEMDOS  $3d,8                   ; Fopen
        tst.l   d0
        rts

; d0 bytes, d1 = where (0 ST-RAM, 3 better the other) -> d0
memory: move.w  d1,-(a7)
        move.l  d0,-(a7)
        GEMDOS  $44,8                   ; Mxalloc
        tst.l   d0
        ble.s   no_memory
        rts

; d0 bytes of the file to a0
read_at:
        move.l  d0,d3
        beq.s   .out
        move.l  a0,-(a7)
        move.l  d0,-(a7)
        move.w  d7,-(a7)
        GEMDOS  $3f,12                  ; Fread
        cmp.l   d0,d3
        bne.s   no_data
.out    rts

no_memory:
        lea     memory_text,a0
        bra.s   sorry
no_data:
        lea     data_text,a0
sorry:  move.l  a0,-(a7)
        GEMDOS  9,6
        GEMDOS  7,2
        clr.w   -(a7)
        trap    #1

        data
name:   dc.b    "PGF030.DAT",0
folder: dc.b    "\PG\EXE",0
reading: dc.b   27,"E","Panzer General",13,10,0
memory_text: dc.b "Not enough memory: Panzer General needs a Falcon with 14 MB.",13,10,0
data_text: dc.b "PGF030.DAT is missing or damaged.",13,10,0
        even

        bss
        rsreset
HE_MAGIC rs.l   1
HE_ORG  rs.l    1                       ; where the program was assembled for
HE_CODE rs.l    1                       ; bytes of the program
HE_MOVES rs.l   1                       ; bytes of the list of places to be moved
HE_TOP  rs.l    1                       ; from the program's start to the PC's address 0
HE_LINEAR rs.l  1                       ; how much memory the PC has
HE_LOW  rs.l    1                       ; bytes of its lowest part, the highest first
HE_END  rs.l    1                       ; where the program and its data end
HE_SNAP rs.l    1                       ; their bytes, the highest first
HE_SIZE rs.w    0
        even
header: ds.b    HE_SIZE
params:                                 ; host.s, host_start
pr_ssp: ds.l    1
pr_screen: ds.l 1
pr_heap: ds.l   1
pr_kept: ds.l   2                       ; from, to; 0: none
pr_ground: ds.l 1                       ; the same
        ds.l    512
stack:  ds.l    1
