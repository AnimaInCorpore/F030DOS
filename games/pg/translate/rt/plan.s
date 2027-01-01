; What the computer's planning does most, written by hand in place of its translation (build.py: HAND, AGAIN, LOOPS).
; Target: MC68030.
;
; DOS: 0x485BE, 0x4874F, 0x48DFE, 0x4D211 and the library's fill 0x6BC17 as a whole, and the searches through the 200
; units in the loops named below.  The original goes through all units for each hex beside one, and works out the place
; of each anew, with every variable in memory.  translate/lock.py and blocks.py run these against the original.
; Registers as in the translated code (emit.py): d0-d5 = eax ebx ecx edx esi edi; the PC's byte L is at B-L-1, and a3 is
; B-A3L.  d6 d7 a0-a2 are free.
; A search that stops too early does no harm, only too late: what it finds goes through the translated loop.

        ifnd    A3L
A3L     equ     $1e9000
        endc

MAP_COLUMN equ  $1ecc90                 ; the last one, and the last row: words
MAP_ROW equ     $1ecc8e
MAP_LAYERS equ  $1e21be                 ; how many
MAP_VIA equ     $1e21c0                 ; a layer's number of a map of words, whose word is the place to look at; 0: none
MAP_WORDS equ   $1ebe04                 ; those maps
MAP_SIZES equ   $1ecca1                 ; 1: the layer has bytes
MAP_DIRECT equ  $1ecba0                 ; the layers' data, by the hex
MAP_LOOKED equ  $1ecbec                 ; and by the word
MAP_DIRECT1 equ $1ecb88                 ; the game notes where it has looked last
MAP_LOOKED1 equ $1ecbe4

UNITS   equ     $1f1c54                 ; 200 times two sides
UNIT    equ     98
UNIT_SIDE equ   49
UNIT_KINDS equ  $15                     ; words; the one that counts is
UNIT_X  equ     $1b                     ; word, and y behind it
UNIT_STRENGTH equ $1f                   ; 0: there is none
UNIT_20 equ     $20                     ; 0x42652 looks at this byte instead
UNIT_KIND equ   $22                     ; this
KIND_CLASS equ  $1f79d2                 ; in 50 bytes for each kind

; 0x485BE: eax = column, edx = row, bl = layer -> what the map has there.  Anything but a byte inside the map goes on in
; the translation (R485be).
f485be: move.w  A3L-MAP_COLUMN-2(a3),d6
        cmp.w   d6,d0
        bhi.s   .other
        cmp.w   A3L-MAP_ROW-2(a3),d3
        bhi.s   .other
        cmp.b   A3L-MAP_LAYERS-1(a3),d1
        bcc.s   .other
        moveq   #-1,d7
        move.b  d1,d7
        not.b   d7                      ; -1 - the layer
        cmp.b   #1,(A3L-MAP_SIZES,a3,d7.l)
        bne.s   .other
        addq.w  #1,d6
        mulu.w  d3,d6
        moveq   #0,d3
        move.w  d0,d3
        add.l   d6,d3
        moveq   #-1,d0
        move.b  (A3L-MAP_VIA,a3,d7.l),d0
        beq.s   .direct
        not.b   d0
        move.l  (A3L-MAP_WORDS,a3,d0.l*4),d0
        add.l   d3,d3
        add.l   d3,d0
        move.l  a5,a0
        sub.l   d0,a0
        moveq   #0,d6
        move.w  -2(a0),d6
        move.l  (A3L-MAP_LOOKED,a3,d7.l*4),d3
        move.l  d3,A3L-MAP_LOOKED1-4(a3)
        add.l   d6,d3
        move.l  a5,a0
        sub.l   d3,a0
        moveq   #0,d0
        move.b  -1(a0),d0
        rts
.direct move.l  (A3L-MAP_DIRECT,a3,d7.l*4),d0
        move.l  d0,A3L-MAP_DIRECT1-4(a3)
        add.l   d0,d3
        move.l  a5,a0
        sub.l   d3,a0
        clr.w   d0                      ; the upper half stays the pointer's, as in the original
        move.b  -1(a0),d0
        and.l   #$ff,d1
        rts
.other  bra     R485be

; 0x4874F: one hex on.  al = the way, 0 up and then clockwise; edx, ebx -> column and row, words -> al = 0 at the edge.
; Every other column lies half a hex lower, and 2 and 6 go along the row.
f4874f: move.l  a5,a0
        sub.l   d3,a0
        move.l  a5,a1
        sub.l   d1,a1
        moveq   #0,d7
        move.b  d0,d7
        move.l  d1,d0                   ; eax's upper half is the pointer's in the end
        moveq   #1,d3
        move.w  -2(a0),d6
        move.w  -2(a1),d0
        cmp.w   #7,d7
        bhi     .store
        move.w  .ways(pc,d7.w*2),d7
        jmp     .ways(pc,d7.w)
.ways   dc.w    .n-.ways,.ne-.ways,.e-.ways,.se-.ways,.s-.ways,.sw-.ways,.w-.ways,.nw-.ways
.ne     moveq   #2,d1                   ; ebx is a divisor there
        cmp.w   A3L-MAP_COLUMN-2(a3),d6
        bcs.s   .ne1
        moveq   #0,d3
        subq.w  #1,d6
.ne1    addq.w  #1,d6
        btst    #0,d6
        beq.s   .store
.n      tst.w   d0
        beq.s   .edge
        subq.w  #1,d0
        bra.s   .store
.nw     moveq   #2,d1
        tst.w   d6
        bne.s   .nw1
        moveq   #0,d3
        addq.w  #1,d6
.nw1    subq.w  #1,d6
        btst    #0,d6
        bne.s   .n
        bra.s   .store
.e      cmp.w   A3L-MAP_COLUMN-2(a3),d6
        bcc.s   .edge
        addq.w  #1,d6
        bra.s   .store
.w      tst.w   d6
        beq.s   .edge
        subq.w  #1,d6
        bra.s   .store
.se     moveq   #2,d1
        cmp.w   A3L-MAP_COLUMN-2(a3),d6
        bcs.s   .se1
        moveq   #0,d3
        subq.w  #1,d6
.se1    addq.w  #1,d6
        btst    #0,d6
        bne.s   .store
.s      cmp.w   A3L-MAP_ROW-2(a3),d0
        bcc.s   .edge
        addq.w  #1,d0
        bra.s   .store
.sw     moveq   #2,d1
        tst.w   d6
        bne.s   .sw1
        moveq   #0,d3
        addq.w  #1,d6
.sw1    subq.w  #1,d6
        btst    #0,d6
        beq.s   .s
        bra.s   .store
.edge   moveq   #0,d3
.store  move.w  d6,-2(a0)
        move.w  d0,-2(a1)
        move.b  d3,d0
        move.l  a5,d3
        sub.l   a1,d3
        rts

; 0x48DFE: eax, edx and ebx, ecx = row and column of two hexes -> eax = how many hexes are between them
f48dfe: moveq   #1,d6
        and.l   d3,d6
        add.l   d0,d0
        add.l   d6,d0
        ext.l   d0
        moveq   #1,d7
        and.l   d2,d7
        move.l  d1,d6
        add.l   d6,d6
        add.l   d7,d6
        ext.l   d6
        sub.l   d0,d6
        bpl.s   .1
        neg.l   d6                      ; half rows
.1      add.l   d3,d3
        ext.l   d3
        move.l  d2,d7
        add.l   d7,d7
        ext.l   d7
        sub.l   d3,d7
        bpl.s   .2
        neg.l   d7                      ; twice the columns
.2      ext.l   d7
        move.l  d7,d0
        bpl.s   .3
        addq.l  #1,d0
.3      asr.l   #1,d0
        move.l  d6,d3
        sub.l   d0,d3
        ext.l   d6
        add.l   d6,d6
        cmp.l   d7,d6
        bge.s   .more
        move.l  d6,d3
        rts
.more   ext.l   d3
        bpl.s   .4
        addq.l  #1,d3
.4      asr.l   #1,d3
        ext.l   d0
        add.l   d0,d3
        exg     d0,d3
        rts

; 0x4D211: al = a unit, dl = its side -> al = the class of its kind, edx -> the unit
f4d211: moveq   #0,d6
        move.b  d0,d6
        mulu.w  #UNIT,d6
        moveq   #0,d7
        move.b  d3,d7
        mulu.w  #UNIT_SIDE,d7
        add.l   d7,d6
        add.l   #UNITS,d6
        move.l  d6,d3
        move.l  a5,a0
        sub.l   d6,a0
        moveq   #0,d7
        move.b  -UNIT_KIND-1(a0),d7
        add.l   d7,d7
        sub.l   d7,a0
        moveq   #0,d0
        move.w  -UNIT_KINDS-2(a0),d0
        mulu.w  #50,d0
        lea     B-KIND_CLASS,a0
        sub.l   d0,a0
        move.b  -1(a0),d0
        rts

; The units of side d7 from number d6 on, less than 200: the first that stands at column d0, row d3 -> d6, or 200.
; edx and eax's upper half are as the last unit leaves them in the original.  Changes d7 a0
units_at:
        swap    d3
        move.w  d0,d3
        lea     B-UNITS-UNIT_X-1,a0
        mulu.w  #UNIT_SIDE,d7
        sub.l   d7,a0
        move.w  d6,d7
        mulu.w  #UNIT,d7
        sub.l   d7,a0
        move.w  #199,d7
        sub.w   d6,d7
.unit   cmp.b   (a0),d3                 ; a column's lower byte is read at once, and rarely the same
        lea     -UNIT(a0),a0
        dbeq    d7,.unit
        bne.s   .here
        cmp.l   UNIT-3(a0),d3           ; the two words are one long
        beq.s   .here
        dbra    d7,.unit
.here   move.w  #199,d6
        sub.w   d7,d6
        move.l  #199*UNIT,d3
        moveq   #0,d0
        rts

; The same for d6 < 199: the first whose byte at a0 (of unit 0 of side 0) is not 0, or the last of all.  Changes d7 a0
units_alive:
        mulu.w  #UNIT_SIDE,d7
        sub.l   d7,a0
        move.w  d6,d7
        mulu.w  #UNIT,d7
        sub.l   d7,a0
        move.w  #198,d7
        sub.w   d6,d7
.unit   tst.b   (a0)
        lea     -UNIT(a0),a0
        dbne    d7,.unit
        move.w  #198,d6
        sub.w   d7,d6
        rts

; At the head of a loop over the units: on to the next one that the loop does anything for.  Variables below the
; function's ebp: the number, of a byte or a word; the side, a byte; the hex, two words
AT      macro                           ; label, number, side, column, row
\1:     moveq   #0,d6
        move.b  -1+\2(a4),d6
        cmp.w   #200,d6
        bcc.s   .out\@
        moveq   #0,d7
        move.b  -1+\3(a4),d7
        move.w  -2+\4(a4),d0
        move.w  -2+\5(a4),d3
        bsr     units_at
        move.b  d6,-1+\2(a4)
.out\@: rts
        endm
ALIVE   macro                           ; label, b or w, number, side, the byte to look at
\1:     moveq   #0,d6
        ifc     "\2","b"
        move.b  -1+\3(a4),d6
        else
        move.w  -2+\3(a4),d6
        endc
        cmp.w   #199,d6
        bcc.s   .out\@
        moveq   #0,d7
        move.b  -1+\4(a4),d7
        lea     B-UNITS-\5-1,a0
        bsr     units_alive
        ifc     "\2","b"
        move.b  d6,-1+\3(a4)
        else
        move.w  d6,-2+\3(a4)
        endc
.out\@: rts
        endm

        AT      units_2a271,$4,$c,$24,$20
        AT      units_2a339,$4,$c,$1c,$18
        AT      units_46097,$4,$c,$28,$24
        AT      units_461e9,$4,$c,$20,$1c
        ALIVE   units_14f7c,b,$10,$4,UNIT_STRENGTH
        ALIVE   units_23d37,b,$4,$8,UNIT_STRENGTH
        ALIVE   units_26edb,w,$20,$8,UNIT_STRENGTH
        ALIVE   units_27ee3,w,$34,$8,UNIT_STRENGTH
        ALIVE   units_29489,w,$8,$4,UNIT_STRENGTH
        ALIVE   units_42652,w,$14,$8,UNIT_20
        ALIVE   units_4b7d4,b,$8,$4,UNIT_STRENGTH
        ALIVE   units_4b9f8,b,$8,$34,UNIT_STRENGTH

; The same in 0x4BCDA, for the side whose turn it is; its pointer to the unit is the last one's in the end
units_4bee4:
        moveq   #0,d6
        move.b  -1+$c(a4),d6
        cmp.w   #200,d6
        bcc.s   .out
        moveq   #0,d7
        move.b  B-$208eef-1,d7
        move.w  -2+$38(a4),d0
        move.w  -2+$3c(a4),d3
        bsr     units_at
        move.b  d6,-1+$c(a4)
        cmp.w   #200,d6
        bne.s   .out
        moveq   #0,d7
        move.b  B-$208eef-1,d7
        mulu.w  #UNIT_SIDE,d7
        add.l   #UNITS+199*UNIT,d7
        move.l  d7,-4+$44(a4)
.out    rts

; 0x6BC17: eax = where, edx = what, ecx = how many longs -> eax behind them.  Changes ecx
f6bc17: move.l  a5,a1
        sub.l   d0,a1
        move.l  d2,d7
        lsl.l   #2,d7
        add.l   d0,d7
        move.l  d7,-(a7)
        move.l  d3,d0
        bsr     rt_stosl
        move.l  (a7)+,d0
        rts
