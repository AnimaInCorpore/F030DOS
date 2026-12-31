; What takes long while a mission is loaded, by hand: the search for a picture's colours, and files that are read
; in pieces of 64 bytes.  translate/leaf.py compares the first with DOS.

; DOS: 0x4C168(eax = a colour's three bytes, edx = colours, ebx = the first, ecx = behind the last): the nearest one,
; by the sum of the squares; of equal ones the first.  The colour is given up where a part of the sum is too much.
; record: analysis/translation.md#by-hand
F_4c168:
        cmp.l   d2,d1
        bcc     .first                  ; there is none
        movem.l d4-d6/a4,-(a7)
        move.l  a5,a0
        sub.l   d0,a0
        moveq   #0,d0
        lea     squares+510,a4
        move.b  -(a0),d0
        add.w   d0,d0
        move.l  a4,a1
        sub.l   d0,a1
        moveq   #0,d0
        move.b  -(a0),d0
        add.w   d0,d0
        move.l  a4,a2
        sub.l   d0,a2
        moveq   #0,d0
        move.b  -(a0),d0
        add.w   d0,d0
        move.l  a4,a3
        sub.l   d0,a3
        move.l  a5,a0
        sub.l   d3,a0
        sub.l   d1,a0
        sub.l   d1,a0
        sub.l   d1,a0                   ; below it: the first's bytes
        move.l  d1,d6                   ; the nearest so far
        sub.l   d1,d2
        move.l  d2,d3
        add.l   d1,d3
        subq.w  #1,d2
        move.l  #$7fffffff,d7
        moveq   #0,d0
        moveq   #0,d5
.colour moveq   #0,d4
        move.b  -(a0),d0
        move.w  (a1,d0.w*2),d4
        cmp.l   d7,d4
        bcc     .far2
        move.b  -(a0),d0
        move.w  (a2,d0.w*2),d5
        add.l   d5,d4
        cmp.l   d7,d4
        bcc     .far1
        move.b  -(a0),d0
        move.w  (a3,d0.w*2),d5
        add.l   d5,d4
        cmp.l   d7,d4
        bcc     .next
        move.l  d4,d7
        beq     .exact
        move.l  d3,d6                   ; its number: behind the last less what is left
        moveq   #0,d5
        move.w  d2,d5
        sub.l   d5,d6
        subq.l  #1,d6
.next   dbra    d2,.colour
.done   move.l  d6,d0
        movem.l (a7)+,d4-d6/a4
        rts
.far2   subq.l  #1,a0
.far1   subq.l  #1,a0
        dbra    d2,.colour
        bra     .done
.exact  move.l  d3,d6
        moveq   #0,d5
        move.w  d2,d5
        sub.l   d5,d6
        subq.l  #1,d6
        bra     .done
.first  move.l  d1,d0
        rts

        cnop    0,4
SQUARE  set     -255
squares rept    511                     ; of -255 to 255
        dc.w    SQUARE*SQUARE
SQUARE  set     SQUARE+1
        endr

; DOS: 0x23E44(eax = file, edx = to, bx = bytes): 1 if all have come.  There it reads 64 bytes at a time onto the
; stack and copies them; here they come at once.  record: analysis/translation.md#by-hand
F_23e44:
        move.l  d2,-(a7)
        moveq   #0,d7
        move.w  d1,d7
        beq     .all
        move.l  d0,d2                   ; 0x22C24(eax = to, edx = a piece's bytes, ebx = pieces, ecx = file)
        move.l  d3,d0
        moveq   #1,d3
        move.l  d7,d1
        move.l  d7,-(a7)
        bsr     F_22c24
        move.l  (a7)+,d7
        cmp.w   d7,d0
        bne     .less
.all    moveq   #1,d0
        move.l  (a7)+,d2
        rts
.less   moveq   #0,d0
        move.l  (a7)+,d2
        rts
