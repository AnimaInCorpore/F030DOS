; UW2 on the Falcon: the program that is started.  It reads the translated game and the
; PC's memory as it is at main() from UW2F030.DAT, which translate/falcon.py makes from the
; player's own UW2.EXE, and goes there.
; Target: Falcon030, TOS 4, vasm and vlink.  No DOS counterpart.

GEMDOS  macro                           ; number, bytes on the stack with it
        move.w  #\1,-(a7)
        trap    #1
        lea     \2(a7),a7
        endm

VRAMSIZE equ    $40000
LATEROOM equ    40960+64000             ; LATE, and what the screen was made from (vga16.s, had16)
PAGE16  equ     $1f800                  ; one more page for the view, if there is room: as vga16.s
FEWER   equ     72                      ; pages of expanded memory that must be left then
PAGES   equ     97                      ; of expanded memory: what the game takes
LEAST   equ     65
POOL    equ     $30000                  ; pictures of objects: host.s has this number, too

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
        moveq   #HE_SIZE,d0
        bsr     read
        cmp.l   #"UW2F",(a4)
        bne     no_data

        move.l  HE_TOP(a4),d0           ; the translated game and the PC's 640 K
        add.l   #$10000+16,d0
        moveq   #3,d1
        bsr     memory
        add.l   #$ffff,d0
        clr.w   d0
        move.l  d0,a3                   ; the program begins at a multiple of 64 K
        moveq   #-1,d0                  ; how much is there?
        moveq   #0,d1
        bsr     ask
        cmp.l   #VRAMSIZE+3*64000+16+LATEROOM+PAGE16+VRAMSIZE+$1000+2*VRAMSIZE/32+256+(FEWER+1)*16384+4096,d0
        blt.s   .three
        move.l  #PAGE16,pr_more
.three  move.l  #VRAMSIZE+3*64000+16+LATEROOM,d0 ; the video memory in the Falcon's planes, and three
        add.l   pr_more,d0              ; pictures for what the blitter puts together; or, all of
        moveq   #0,d1                   ; it, three or four pictures in 16-bit colours and the list of rt/late.s
        bsr     memory
        add.l   #15,d0
        and.w   #$fff0,d0
        move.l  d0,pr_mirror
        add.l   #VRAMSIZE,d0
        move.l  d0,pr_pages
        move.l  #VRAMSIZE+$1000,d0      ; the video memory, a byte a pixel
        moveq   #3,d1
        bsr     memory
        addq.l  #3,d0
        and.w   #$fffc,d0
        move.l  d0,pr_vram
        move.l  #2*VRAMSIZE/32+256,d0   ; two notes for each of its blocks of 32
        moveq   #3,d1
        bsr     memory
        addq.l  #3,d0
        and.w   #$fffc,d0
        move.l  d0,pr_map
        move.w  #PAGES,d5               ; expanded memory, and a page for what is not mapped
.pages  move.w  d5,d0
        addq.w  #1,d0
        ext.l   d0
        lsl.l   #7,d0
        lsl.l   #7,d0
        move.l  d0,d4
        addq.l  #4,d0
        moveq   #3,d1
        bsr     ask
        tst.l   d0
        bgt.s   .got
        subq.w  #1,d5
        cmp.w   #LEAST,d5
        bge.s   .pages
        bra     no_memory
.got    addq.l  #3,d0
        and.w   #$fffc,d0
        add.l   d4,d0
        move.l  d0,pr_ems               ; just behind the first byte of page 0
        move.w  d5,pr_count
        move.l  #POOL+4,d0              ; what is left: pictures of objects as they are drawn, engine.s
        moveq   #3,d1
        bsr     ask
        tst.l   d0
        bgt.s   .pool
        moveq   #0,d0
.pool   addq.l  #3,d0
        and.w   #$fffc,d0
        move.l  d0,pr_pool

        pea     reading
        GEMDOS  9,6
        move.l  a3,a0                   ; the program
        move.l  HE_CODE(a4),d0
        bsr     read_at
        move.l  pr_mirror,a0            ; the places to be moved, for a moment where the screen will be
        move.l  HE_MOVES(a4),d0
        bsr     read_at
        move.l  a3,d0
        sub.l   HE_ORG(a4),d0
        swap    d0                      ; so many times 64 K
        move.l  a3,a1
        move.l  pr_mirror,a0
        move.l  HE_MOVES(a4),d2
        lea     (a0,d2.l),a2
.move   cmp.l   a2,a0
        bcc.s   .moved
        moveq   #0,d1                   ; words from the last one, 0: 255 and more
        move.b  (a0)+,d1
        bne.s   .near
        add.l   #255*2,a1
        bra.s   .move
.near   lea     (a1,d1.l*2),a1
        add.w   d0,(a1)
        bra.s   .move
.moved  lea     (a3),a0                 ; nothing behind it
        add.l   HE_CODE(a4),a0
        move.l  a3,a1
        add.l   HE_TOP(a4),a1
        addq.l  #1,a1
        sub.l   HE_SNAP(a4),a1          ; up to the snapshot
        move.l  a1,a2
.clear  clr.b   (a0)+
        cmp.l   a2,a0
        bcs.s   .clear
        move.l  a2,a0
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

; d0 bytes, d1 = where (0 ST-RAM, 3 better the other) -> d0
memory: bsr.s   ask
        tst.l   d0
        ble     no_memory
        rts
ask:    movem.l d2/a2,-(a7)
        move.w  d1,-(a7)
        move.l  d0,-(a7)
        GEMDOS  $44,8                   ; Mxalloc
        movem.l (a7)+,d2/a2
        rts

read:   move.l  a4,a0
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
name:   dc.b    "UW2F030.DAT",0
reading: dc.b   27,"E","Ultima Underworld II",13,10,0
memory_text: dc.b "Not enough memory.",13,10,0
data_text: dc.b "UW2F030.DAT is missing or damaged.",13,10,0
        even

        bss
        rsreset
HE_MAGIC rs.l   1
HE_ORG  rs.l    1                       ; where the program was assembled for
HE_CODE rs.l    1                       ; bytes of the program
HE_MOVES rs.l   1                       ; bytes of the list of places to be moved
HE_TOP  rs.l    1                       ; from the program's start to the PC's address 0
HE_SNAP rs.l    1                       ; bytes of the PC's memory, the highest first
HE_SIZE rs.w    0
header: ds.b    HE_SIZE
params:                                 ; host.s, host_start
pr_ssp: ds.l    1
pr_ems: ds.l    1
pr_count: ds.w  1
pr_kind: ds.w   1
pr_vram: ds.l   1
pr_map: ds.l    1
pr_mirror: ds.l 1
pr_pages: ds.l  1
pr_more: ds.l   1
pr_pool: ds.l   1
        ds.l    512
stack:  ds.l    1
