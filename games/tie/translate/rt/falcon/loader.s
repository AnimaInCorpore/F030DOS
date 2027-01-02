; TIE Fighter on the Falcon: the program that is started.  It reads the translated game and the
; PC's memory as it is at main() from TIEF030.DAT, which translate/falcon.py makes from the
; player's own Z_TIE__.EXE, and goes there.
; Target: Falcon030, TOS 4, vasm and vlink.  No DOS counterpart.

GEMDOS  macro                           ; number, bytes on the stack with it
        move.w  #\1,-(a7)
        trap    #1
        lea     \2(a7),a7
        endm

SCREENS equ     3*64000+16              ; pages in the Falcon's planes
LARGE   equ     3*640*480+16            ; and those of 640 x 480, if there is memory for them
SOUND   equ     32256*4+2048+16384+4          ; sound.s, SND_MEMORY
LIST    equ     65536                   ; at most so many bytes of places to be moved at a time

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
        clr.w   -(a7)
        pea     name
        GEMDOS  $3d,8                   ; Fopen
        move.l  d0,d7
        bmi     no_data
        lea     header,a4
        move.l  a4,a0
        moveq   #HE_SIZE,d0
        bsr     read_at
        cmp.l   #"TIEF",(a4)
        bne     no_data

        move.l  HE_TOP(a4),d0           ; the PC's memory with the translated game inside,
        add.l   HE_UNDER(a4),d0         ; and in front of it that of the flight's view
        add.l   #$10000,d0
        moveq   #3,d1                   ; better fast memory, if there is any
        bsr     memory
        add.l   #$ffff,d0
        clr.w   d0                      ; begins at a multiple of 64 K
        move.l  d0,a3
        add.l   HE_UNDER(a4),a3
        clr.w   -(a7)                   ; the Videl reads ST-RAM only
        move.l  #LARGE,-(a7)
        GEMDOS  $44,8
        moveq   #1,d3
        tst.l   d0
        bgt.s   .pages
        moveq   #0,d3
        move.l  #SCREENS,d0
        moveq   #0,d1
        bsr     memory
.pages  move.w  d3,pr_large
        add.l   #15,d0
        and.w   #$fff0,d0
        move.l  d0,pr_pages
        clr.w   -(a7)                   ; the sound's ring, which the DMA reads, if there is room
        move.l  #SOUND,-(a7)
        GEMDOS  $44,8
        tst.l   d0
        bgt.s   .ring
        moveq   #0,d0
.ring   addq.l  #2,d0
        and.w   #$fffc,d0
        move.l  d0,pr_ring

        pea     reading
        GEMDOS  9,6
        move.l  a3,a0                   ; nothing at first
        sub.l   HE_UNDER(a4),a0
        move.l  HE_TOP(a4),d0
        add.l   HE_UNDER(a4),d0
        lsr.l   #5,d0
        moveq   #0,d1
.clear  rept    8
        move.l  d1,(a0)+
        endr
        subq.l  #1,d0
        bne.s   .clear
        move.l  a3,a2                   ; two parts: the data and the program, and the lowest addresses
        add.l   HE_AT1(a4),a2
        move.l  a2,a0
        move.l  HE_SIZE1(a4),d0
        bsr     read_at
        move.l  a3,a0
        add.l   HE_AT2(a4),a0
        move.l  HE_SIZE2(a4),d0
        bsr     read_at
        move.l  a3,d6
        sub.l   HE_ORG(a4),d6
        swap    d6                      ; so many times 64 K
.list   move.l  HE_MOVES(a4),d5
        beq.s   .moved
        cmp.l   #LIST,d5
        bls.s   .size
        move.l  #LIST,d5
.size   sub.l   d5,HE_MOVES(a4)
        lea     list,a0
        move.l  d5,d0
        bsr     read_at
        lea     list,a0
        lea     (a0,d5.l),a1
.move   moveq   #0,d1                   ; words from the last one, 0: 255 and no place
        move.b  (a0)+,d1
        bne.s   .near
        add.l   #255*2,a2
        bra.s   .next
.near   lea     (a2,d1.l*2),a2
        add.w   d6,(a2)
.next   cmp.l   a1,a0
        bcs.s   .move
        bra.s   .list
.moved  move.w  d7,-(a7)
        GEMDOS  $3e,4                   ; Fclose

        clr.l   -(a7)
        GEMDOS  $20,6                   ; Super
        move.l  d0,pr_ssp
        movec   cacr,d0
        or.w    #$0808,d0               ; forget both caches
        movec   d0,cacr
        lea     params,a0
        add.l   HE_START(a4),a3
        jmp     (a3)

; d0 bytes, d1 = where (0 ST-RAM, 3 better the other) -> d0
memory: move.w  d1,-(a7)
        move.l  d0,-(a7)
        GEMDOS  $44,8                   ; Mxalloc
        tst.l   d0
        ble.s   no_memory
        rts
; d0 bytes of the file to a0; keeps a1-a6 but a1, a2 of TOS
read_at:
        move.l  d0,d3
        beq.s   .out
        move.l  a2,-(a7)
        move.l  a0,-(a7)
        move.l  d0,-(a7)
        move.w  d7,-(a7)
        GEMDOS  $3f,12                  ; Fread
        move.l  (a7)+,a2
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
name:   dc.b    "TIEF030.DAT",0
reading: dc.b   27,"E","TIE Fighter",13,10,0
memory_text: dc.b "TIE Fighter needs a Falcon with 14 MB,",13,10,"12 MB of them free.",13,10,0   ; 40 columns at most
data_text: dc.b "TIEF030.DAT is missing or damaged.",13,10,0
        even

        bss
        rsreset
HE_MAGIC rs.l   1
HE_ORG  rs.l    1                       ; the address the memory was made for
HE_TOP  rs.l    1                       ; its bytes: from there to the PC's address 0
HE_AT1  rs.l    1                       ; the first part, from the memory's begin
HE_SIZE1 rs.l   1
HE_AT2  rs.l    1
HE_SIZE2 rs.l   1
HE_MOVES rs.l   1                       ; bytes of the list of places to be moved in the first part
HE_START rs.l   1                       ; host_start
HE_UNDER rs.l   1                       ; so much is needed below the first address
HE_SIZE rs.w    0
header: ds.b    HE_SIZE
params:                                 ; host.s, host_start
pr_ssp: ds.l    1
pr_pages: ds.l  1
pr_large: ds.w  1
pr_ring: ds.l   1
list:   ds.b    LIST
        ds.l    512
stack:  ds.l    1
