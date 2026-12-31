; The CD's whole pictures on the DSP: a file of the ASTREAM folder to pixels and planes.
; Target: DSP56001 at 32 MHz with the Falcon's 32K words.
; Record: films.md#streams, #streams-on-the-dsp
;
; stream.s on the 68030 has the same decoder for a machine without a DSP, and what it
; says of the original at 0x89600 holds here.  A picture is 40 x 25 blocks of 8 x 8
; pixels, each said in terms of the picture before; no block looks further than twenty
; lines up or down, and none over the edge (work/stream_dsp.py asks all files).
;
; From the DSP, when it begins: "TIE".  To the DSP: how many words, where to (0 X, 1 Y,
; 2 P), the address, the words; or 0: from then on it is in the stream.  What comes then
; are the bytes of the pictures, two in a word, CHUNK words for each change of HF3; behind
; a picture come at least TAIL bytes that say nothing, to the end of a chunk.
; From the DSP, for each change of HF2: two words that say nothing, then tiles, 16 x 8
; pixels, and -2.  A tile: where it is on a page, in bytes, or only -1 for the end of the
; picture, which is the last one before -2; which of its lines have changed, the first one in bit 0, in the lower byte those of the left half, in
; the upper one those of the right half; and for each line what it has: eight words with a
; pixel of the left and one of the right half each, or, if it is one half only, planes: 0
; and 1 in a word, 2 and 3, 4 and 5, 6 and 7.  If bit 0 of the place is set, a line with
; both halves has planes too, a word of sixteen pixels for each, as they are on a page.
; All bytes of a picture have been asked for when its end comes.
;
; So both have their part of the work: the DSP makes the planes itself while the 68030 is
; behind, and leaves them to it when it waits.
;
; Target artefact but for the routines that are named: no DOS counterpart.

        opt     mu,nohdr,nomd,nointr

M_PBC           equ     $ffe0
M_HCR           equ     $ffe8
M_HSR           equ     $ffe9
M_HRX           equ     $ffeb
M_HTX           equ     $ffeb
M_BCR           equ     $fffe
M_IPR           equ     $ffff

; ------------------------------------------------------------------ the memory
; X:$0000-$3fff is P:$4000-$7fff, Y:$0000-$3fff is P:$0000-$3fff; TOS has its loader at
; X:$3ea9.  The first 256 words of X and Y are the chip's own.

LINE_ON         equ     $0028           ; X: from behind a line's pixels to the next line's
LANES           equ     $0030           ; X: what takes the pixel of a line out of a word, * -1
PIXELS          equ     $0040           ; X: two blocks side by side in the picture, a word for each pixel
SOURCE          equ     $0040           ; Y: the same for the pixels that a block takes from another place
NOT_FROM        equ     $00c0           ; X: the lines of a block that begin before a pixel, as bits;
FROM            equ     $00c0           ; Y: those that begin there or behind it
SLOTS           equ     $0000           ; Y: where the bands are, twice over
PLANES          equ     $0100           ; L: for a colour its bits in planes 2 3, 6 7, in bits 16 and 0;
                                        ; and behind it, 256 long words more, in 0 1, 4 5
WORDS           equ     $0300           ; X: 256 from the host
BYTES           equ     $0400           ; Y: 512
SENT            equ     $0400           ; X: 512 to the host
STORE           equ     $0600           ; the picture before and this one: 30 bands of eight lines, by turns
                                        ; in X and Y, BAND words each: three times 320, a word for each x
BAND            equ     960             ; with the pixels of three lines; the last three have two

CHUNK           equ     128
TILE_BYTES      equ     144             ; are there when a tile begins: none has more than 143
TAIL            equ     TILE_BYTES
PACKET          equ     70              ; words, with those that say nothing
AHEAD           equ     200             ; words that wait for the 68030: it has planes only

        org     x:$0000
bytes_end       ds      1               ; behind the last one in BYTES
words_at        ds      1               ; the next one in WORDS
asked           ds      1               ; behind the last word that the host was asked for, modulo 256
announced       ds      1               ; behind the last packet that the host knows of
before          ds      1               ; behind the one before it
length          ds      1               ; from there to there
slot            ds      1               ; in SLOTS: the first band of the picture before
band            ds      1               ; in SLOTS: this band of it
page            ds      1               ; the tile's place on a page
now_at          ds      1               ; the block in the picture before
new_at          ds      1               ; and in this one
now_get         ds      1               ; the routines for the memory that this band is in
new_put         ds      1
now_copy        ds      1
column          ds      1               ; the block's x
pixels          ds      1               ; the block in PIXELS
rows            ds      1               ; the lines of the block that have changed
left            ds      1               ; of the tile's left half
mask            ds      1               ; of both
planes          ds      1               ; bit 0: the packet has no pixels
offset_low      ds      1               ; where a block's pixels come from
offset_high     ds      1
needed          ds      1
lines_left      ds      1
first           ds      1               ; line that is asked for
con_80          ds      1               ; numbers, faster from here than out of the program
con_10240       ds      1
con_65535       ds      1
con_26215       ds      1               ; 2^23 / 320
con_160         ds      1
con_8           ds      1
con_7           ds      1
con_4           ds      1
con_255         ds      1
con_chunk       ds      1
con_511         ds      1
lefts           ds      4               ; the left half of a line in planes

; --------------------------------------------------------------- the beginning

        org     p:$0000
        jmp     start

        org     p:$0002                 ; where there is no interrupt that is wanted

; Target artefact: x1 words to bytes.
unpack  move    #255,m0
        move    #511,m1
        move    x:words_at,r0
        move    x:bytes_end,r1
        move    #>$008000,y0
        move    #>$ff,y1
        move    x:(r0)+,x0
        do      x1,un_end
        mpy     x0,y0,a
        tfr     x0,b    a1,y:(r1)+
        and     y1,b    x:(r0)+,x0
        move    b1,y:(r1)+
un_end  move    (r0)-
        move    r1,x:bytes_end
        move    r0,x:words_at
        move    #>$ffff,m0
        move    m0,m1
        rts

        org     p:$0020                 ; from the host, to the host
        movep   x:<<M_HRX,x:(r6)+
        nop
        movep   x:(r7)+,x:<<M_HTX
        nop

start   movep   #1,x:<<M_PBC
        movep   #0,x:<<M_BCR
        ori     #3,mr
        movep   #>$544945,x:<<M_HTX     ; "TIE": dsp.s wants to see that it runs
load    jsr     <get
        tst     a
        jeq     prepare
        move    a1,x1
        jsr     <get                    ; all of it is P: X and Y are that too
        jsr     <get
        move    a1,r0
        do      x1,loaded
        jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,p:(r0)+
loaded  jmp     <load
get     jclr    #0,x:<<M_HSR,*
        movep   x:<<M_HRX,a
        rts

; ------------------------------------------------------------------- the blocks
; Everywhere: r3 = the next byte, r2 = the next word to the host, r6 and r7 the
; interrupts'; m0, m1, m4, m5 = -1.

; DOS: 0x89600; record: films.md#streams
; A block to PIXELS, r4, and to its place in this picture; its lines that are not as they
; were to `rows`.
block   move    y:(r3)+,x0
        move    y:(r3)+,a
        move    x0,x:offset_low
        move    #>$7f,x1
        cmp     x1,a
        move    a1,x:offset_high
        jeq     bl_special
bl_code move    x:now_at,r1
        move    x:now_get,r5
        nop
        jsr     (r5)
        move    x:pixels,r4
        move    #>64,x0
        move    r4,a
        tfr     x0,b    #>NOT_FROM,x1
        add     a,b                     ; its end
        sub     x1,a    b1,y0
        neg     a       #>8,y1
        move    a1,n0                   ; from a pixel to NOT_FROM
        move    #>7,x0
        sub     x0,a    #>$ff,b
        move    a1,n1                   ; and from the seventh one behind it to FROM
        clr     a
        move    a1,x1                   ; SOURCE is not there yet
; b = the lines that have changed
op      move    y:(r3)+,a
op_next lsr     a
        jcs     <op_odd
        jeq     <op
        move    a1,x0                   ; new pixels, and behind them the next operation
        move    y:(r3)+,a
        do      x0,op_new
        move    a,x:(r4)+       y:(r3)+,a
op_new  move    a1,x0
        move    r4,a
        cmp     y0,a    x0,a
        jlt     <op_next
        move    (r3)-
        jmp     <bl_done
op_odd  jeq     <op_run
        lsr     a
        jcs     <op_old
        move    a1,n4                   ; as they are
        cmp     y1,a
        jge     <op_long
        move    (r4)+n4
        move    r4,a
        cmp     y0,a
        jlt     <op
        jmp     <bl_done
op_long move    r4,r0                   ; whole lines among them?
        move    (r4)+n4
        move    r4,r1
        move    x:(r0+n0),a
        move    y:(r1+n1),x0
        or      x0,a
        move    a1,x0
        and     x0,b    r4,a
        cmp     y0,a
        jlt     <op
        jmp     <bl_done
op_run  move    y:(r3)+,a               ; a number and a colour
        tst     a       y:(r3)+,x0
        jeq     <op
        do      a1,op_same
        move    x0,x:(r4)+
op_same move    r4,a
        cmp     y0,a
        jlt     <op
        jmp     <bl_done
op_old  jeq     <op
        jset    #0,x1,op_there
        jsr     op_source
op_there
        move    r4,r0                   ; from the other place
        move    a1,x0
        move    y:(r0)+,a
        do      x0,op_moved
        move    a,x:(r4)+       y:(r0)+,a
op_moved
        move    r4,a
        cmp     y0,a
        jlt     <op

bl_done move    b1,x:rows
        move    x:pixels,r4
        move    x:new_at,r1
        move    x:new_put,r5
        nop
        jsr     (r5)
bl_next move    #>8,x0
        move    x:now_at,a
        add     x0,a    x:new_at,b
        add     x0,b    a1,x:now_at
        move    b1,x:new_at
        move    x:column,a
        add     x0,a
        move    a1,x:column
        rts

; ------------------------------------------------------------- a block's pixels
; The words of the picture before: the pixels of three lines, the first one in the
; upper byte.  r1 = the block there, r4 = its pixels.
GET     macro   MEM,ALL,ONE,TWO
        move    #>8,n4
        move    #>$000080,y0            ; / 65536
        lua     (r4)+n4,r5
        move    n4,n5
        move    #>$0000ff,y1
        lua     (r5)+n5,r0
        move    #>$008000,x1            ; / 256
        move    #>311,n1
        move    #16,n4
        move    n4,n5
        move    n4,n0
        do      #2,ALL
        move    MEM:(r1)+,x0
        mpy     x0,y0,a
        do      #8,ONE
        and     y1,a
        mpy     x1,x0,b a1,x:(r4)+
        and     y1,b
        tfr     x0,a    b1,x:(r5)+
        and     y1,a    MEM:(r1)+,x0
        mpy     x0,y0,a a1,x:(r0)+
ONE     move    (r1)+n1
        move    (r4)+n4
        move    (r5)+n5
        move    (r0)+n0
ALL     move    MEM:(r1)+,x0
        mpy     x0,y0,a
        do      #8,TWO
        and     y1,a
        mpy     x1,x0,b a1,x:(r4)+
        and     y1,b    MEM:(r1)+,x0
        mpy     x0,y0,a b1,x:(r5)+
TWO     rts
        endm

; r1 = the block in this picture, r4 = its pixels
PUT     macro   MEM,ALL,ONE,TWO
        move    #>8,n4
        move    #>$008000,y0            ; * 65536
        lua     (r4)+n4,r5
        move    n4,n5
        move    #>$000080,y1            ; * 256
        lua     (r5)+n5,r0
        move    #>312,n1
        move    #15,n4
        move    #16,n5
        move    n5,n0
        clr     a
        do      #2,ALL
        move    x:(r4)+,x0
        do      #8,ONE
        move    x:(r0)+,a0
        mac     x0,y0,a x:(r5)+,x1
        mac     x1,y1,a x:(r4)+,x0
        move    a0,MEM:(r1)+
ONE     move    (r1)+n1
        move    (r4)+n4
        move    (r5)+n5
        move    (r0)+n0
ALL     move    x:(r4)+,x0
        do      #8,TWO
        mpy     x0,y0,a x:(r5)+,x1
        mac     x1,y1,a x:(r4)+,x0
        move    a0,MEM:(r1)+
TWO     rts
        endm

; r1 = a block in the picture before, r4 = its place in this one: the same
SAME    macro   MEM,ALL,ONE
        move    #>312,n1
        move    n1,n4
        do      #3,ALL
        do      #8,ONE
        move    MEM:(r1)+,x0
        move    x0,MEM:(r4)+
ONE     move    (r1)+n1
        move    (r4)+n4
ALL     rts
        endm

; b1 lines of a block from any place: r1 = the first pixel, r0 = in LANES its line, r5 =
; where to in TO, y1 = $ff
FROM_ANY macro  MEM,TO,ALL
        do      b1,ALL
        move    MEM:(r1)+,x0
        move    x:(r0),y0
        mpy     -x0,y0,a MEM:(r1)+,x0
        and     y1,a
        mpy     -x0,y0,a a1,TO:(r5)+
        and     y1,a    MEM:(r1)+,x0
        mpy     -x0,y0,a a1,TO:(r5)+
        and     y1,a    MEM:(r1)+,x0
        mpy     -x0,y0,a a1,TO:(r5)+
        and     y1,a    MEM:(r1)+,x0
        mpy     -x0,y0,a a1,TO:(r5)+
        and     y1,a    MEM:(r1)+,x0
        mpy     -x0,y0,a a1,TO:(r5)+
        and     y1,a    MEM:(r1)+,x0
        mpy     -x0,y0,a a1,TO:(r5)+
        and     y1,a    MEM:(r1)+,x0
        mpy     -x0,y0,a a1,TO:(r5)+
        and     y1,a    x:(r0+n0),n1
        move    a1,TO:(r5)+
        move    (r0)+
        move    (r1)+n1
ALL     rts
        endm

get_x   GET     x,gx_all,gx_one,gx_two
get_y   GET     y,gy_all,gy_one,gy_two
put_x   PUT     x,px_all,px_one,px_two
put_y   PUT     y,py_all,py_one,py_two

same_x  SAME    x,sx_all,sx_one
same_y  SAME    y,sy_all,sy_one
any_xy  FROM_ANY x,y,xy_all
any_yy  FROM_ANY y,y,yy_all

; ------------------------------------------------------------------ to the host

; All lines of a tile, r5, as pixels.
se_whole
        move    r5,r4
        nop
        lua     (r4)+n4,r1
        move    x:(r4)+,x0
        do      #64,se_all
        move    x:(r1)+,a0
        mac     x0,y1,a x:(r4)+,x0
        move    a0,x:(r2)+
se_all  jmp     announce
; What a tile has of its lines.
se_some move    #8,n5
        move    #3,n2
        move    #>$100,n0
        move    n0,n1
        do      #8,se_rows
        move    x:mask,a
        lsr     a       r5,r4
        move    a1,x:mask
        jcc     <se_right
        jset    #7,a1,se_both
        jsr     <single
        jmp     <se_next
se_right
        jclr    #7,a1,se_next
        move    (r4)+n4
        jsr     <single
        jmp     <se_next
se_planes
        jsr     <both
        jmp     <se_next
se_both jset    #0,x:planes,se_planes
        clr     a       #>$80,y1
        lua     (r4)+n4,r1
        move    x:(r4)+,x0
        do      #8,se_next
        move    x:(r1)+,a0
        mac     x0,y1,a x:(r4)+,x0
        move    a0,x:(r2)+
se_next move    (r5)+n5
se_rows
        jmp     announce

; Target artefact: eight pixels, r4, to planes: b1, a1, b0, a0 have 0 1, 2 3, 4 5, 6 7, the first
; one of the two in the upper byte, the other in the lower one, and nothing between them.  A
; pixel's bits come from two tables.  a and b are 0 before.
half    move    x:(r4)+,r0
        move    x:(r4)+,r1
        move    (r0)+n0
        move    (r1)+n1
        do      #4,ha_end
        asl     a       l:(r0)+n0,x
        asl     b       l:(r0),y
        add     x,a     x:(r4)+,r0
        add     y,b     l:(r1)+n1,x
        asl     a       l:(r1),y
        asl     b       x:(r4)+,r1
        add     x,a     (r0)+n0
        add     y,b     (r1)+n1
ha_end  rts

; Target artefact: half a line, r4, to the host: the two planes of a word side by side.
single  clr     a
        clr     b
        jsr     <half
        move    b1,x:<lefts
        move    a1,x:<lefts+1
        move    b0,x:<lefts+2
        move    a0,x:<lefts+3
        move    #lefts,r0
        move    #>$008000,y1            ; / 256
        move    x:(r0)+,x0
        do      #4,si_end
        mpy     x0,y1,b
        add     x0,b    x:(r0)+,x0
        move    b1,x:(r2)+
si_end  rts

; Target artefact: a whole line, r5 and r5 + 64: a word for each plane, the left half's byte
; before the right one's.  The later plane of two is left * 256 + right, in a0, where only the
; lower two bytes count; the one before it left / 256 + right / 65536, in b1.  The right
; one's upper byte has a sign there: its first bit is turned over, and $80 more put that right.
both    clr     a
        clr     b
        jsr     <half
        move    b1,x:<lefts
        move    a1,x:<lefts+1
        move    b0,x:<lefts+2
        move    a0,x:<lefts+3
        move    #>$008000,a             ; the first bit of the words that have nothing above them
        move    r5,r4
        tfr     a,b
        move    (r4)+n4
        jsr     <half
        move    #SOURCE,r4
        move    #lefts,r0
        move    b1,y:(r4)+
        move    a1,y:(r4)+
        move    b0,y:(r4)
        bchg    #23,y:(r4)+             ; and of the others
        move    a0,y:(r4)
        bchg    #23,y:(r4)
        move    #SOURCE,r4
        move    x:<con_80,x1            ; * 256, / 65536
        move    #>$008000,y1            ; / 256
        move    (r2)+
        tfr     x1,b    x:(r0)+,x0      y:(r4)+,y0
        do      #4,bo_end
        mac     x0,y1,b y0,a0
        mac     x0,x1,a x:(r0)+,x0
        mac     y0,x1,b a0,x:(r2)-
        tfr     x1,b    b,x:(r2)+n2     y:(r4)+,y0
bo_end  move    (r2)-
        rts

; ------------------------------------------------ what is not needed that often

        org     p:$0300
vectors_x
        dc      get_x,put_x,same_x
vectors_y
        dc      get_y,put_y,same_y

; ------------------------------------------------------------------- a picture
picture clr     a       x:slot,x0
        move    a1,x:page
        move    x0,x:band
        do      #25,pi_end
        jsr     <row
        nop
pi_end  jsr     picture_end
        jmp     <picture

; Eight lines.
row     move    x:band,r0
        move    #>-4,n0
        move    #vectors_x,r4
        move    y:(r0),x0               ; the band in the picture before
        move    y:(r0+n0),x1            ; four before that one: this picture's
        move    x0,x:now_at
        move    x1,x:new_at
        jclr    #0,r0,ro_x
        move    #vectors_y,r4
ro_x    clr     a
        move    a1,x:column
        movem   p:(r4)+,x0
        move    x0,x:now_get
        movem   p:(r4)+,x0
        move    x0,x:new_put
        movem   p:(r4)+,x0
        move    x0,x:now_copy
        do      #20,ro_end
        jsr     <tile
        nop
ro_end  move    x:band,r0
        move    x:page,a
        move    (r0)+
        move    #>2560-320,x0
        add     x0,a
        move    r0,x:band
        move    a1,x:page
        rts

; Sixteen pixels of a row.
tile    move    x:bytes_end,a           ; are its bytes there?
        move    r3,x0
        sub     x0,a    #>511,x1
        and     x1,a    #>TILE_BYTES,x0
        move    a1,a                    ; without the sign
        cmp     x0,a
        jslt    wait_tile
        jsr     ask
        move    #PIXELS,r4
        move    r4,x:pixels
        jsr     block
        move    x:rows,x0
        move    #PIXELS+64,r4
        move    x0,x:left
        move    r4,x:pixels
        jsr     block
        move    x:left,x0
        move    x:rows,a
        or      x0,a
        jne     ti_send
        jsr     announce                ; it is as it was
        jmp     ti_next
ti_send jsr     send
ti_next move    x:page,a
        move    #>16,x0
        add     x0,a
        move    a1,x:page
        rts

; A tile: its lines are in `left` and `rows`.
send    jsr     room
        move    #>AHEAD,x0
        cmp     x0,a    x:page,b
        jlt     se_where
        move    #>1,x0                  ; the 68030 has enough to do: planes only
        or      x0,b
se_where
        move    b1,x:(r2)+
        move    b1,x:planes
        clr     a       x:rows,x0
        move    #>$80,y1                ; * 256
        move    x:left,a0
        mac     x0,y1,a #>$ffff,b
        move    a0,x1
        cmp     x1,b    x1,x:(r2)+
        move    #PIXELS,r5
        move    #64,n4
        move    x1,x:mask
        jne     se_some
        jset    #0,x:planes,se_some
        jmp     se_whole

; Target artefact: the host gets to know of the tiles that are complete, as one packet, if
; it has begun to read the packet before: then it has seen HF2 for that one.
announce
        move    r2,a
        move    x:announced,x0
        cmp     x0,a    x:before,x0
        jeq     an_done                 ; there are none
        move    r7,a
        sub     x0,a    x:con_511,x1
        and     x1,a    x:length,x0
        jeq     an_done
        move    a1,a
        cmp     x0,a    #>-2,x0
        jgt     an_done
        move    x0,x:(r2)+
        move    x:announced,x0
        move    x0,x:before
        move    (r2)+                   ; what is read ahead of the next one
        move    (r2)+
        move    r2,a
        move    r2,x:announced
        sub     x0,a
        and     x1,a
        move    a1,x:length
        bchg    #3,x:<<M_HCR            ; HF2
an_done rts

; Target artefact: the host may send more if the last chunk that it was asked for is on
; its way and WORDS has room for another one.
ask     move    x:asked,a
        move    r6,x0
        sub     x0,a    x:con_255,x1
        and     x1,a    x:con_chunk,x0
        move    a1,a
        cmp     x0,a    x:asked,a
        jge     as_done
        move    x:words_at,x0
        sub     x0,a    #>255-CHUNK,x0
        and     x1,a
        move    a1,a
        cmp     x0,a    x:asked,a
        jgt     as_done
        move    x:con_chunk,x0
        add     x0,a
        move    a1,x:asked
        bchg    #4,x:<<M_HCR            ; HF3
as_done rts

; Is there room for a packet?
ro_full jsr     announce
room    move    r2,a
        move    r7,x0
        sub     x0,a    #>511,x1
        and     x1,a    #>511-PACKET,x0
        move    a1,a
        cmp     x0,a
        jgt     ro_full
        rts

        org     p:$3e40

; DOS: 0x89600; record: films.md#streams
bl_special
        move    #>$fe,x1
        move    x0,a
        cmp     x1,a    #>$fd,x1
        jeq     bs_same
        cmp     x1,a    #>$ff,x1
        jeq     bs_moved
        cmp     x1,a
        jne     <bl_code
; the same but for some of its pixels: a bit for each, the first in bit 0.  The
; original looks for $0b in the upper half where $b0 was meant.
        jsr     bs_offset
        move    x:now_at,r1
        move    x:now_get,r5
        nop
        jsr     (r5)
        clr     a
        move    a1,x1                   ; from its first line on
        jsr     get_source
        move    x:pixels,r4
        do      #8,bs_masked
        move    y:(r3)+,b
        move    #>$f0,x0
        tfr     b,a
        and     x0,a    #>$b0,x1
        cmp     x1,a
        jne     bs_meant
        or      x0,b
bs_meant
        do      #8,bs_pixels
        lsr     b
        jcs     bs_stays
        move    y:(r4),x0
        move    x0,x:(r4)
bs_stays
        move    (r4)+
bs_pixels
        nop
bs_masked
        jmp     bs_all
; a block from another place
bs_moved
        jsr     bs_offset
        jsr     get_moved
bs_all  move    #>$ff,b
        jmp     <bl_done
; as it was
bs_same move    x:now_at,r1
        move    x:now_copy,r5
        move    x:new_at,r4
        jsr     (r5)
        clr     b
        move    b1,x:rows
        jmp     <bl_next
bs_offset
        move    y:(r3)+,x0
        move    y:(r3)+,x1
        move    x0,x:offset_low
        move    x1,x:offset_high
        rts

; For `op_old`: the pixels at the other place, from this pixel's line on.  Keeps a, b and
; r4, and makes the other registers again; x1 = 1.
op_source
        move    a1,n2
        move    r4,n3
        move    b1,n5
        move    r4,a
        move    x:pixels,x0
        sub     x0,a
        lsr     a
        lsr     a
        lsr     a
        move    a1,x1
        jsr     get_source
        move    x:pixels,a
        move    #>64,x0
        tfr     a,b     #>NOT_FROM,x1
        add     x0,b
        sub     x1,a    b1,y0
        neg     a       #>7,x0
        move    a1,n0
        sub     x0,a    n3,r4
        move    a1,n1
        move    n5,b
        move    n2,a
        move    #>8,y1
        move    #>1,x1
        rts

; The block at its place and offset_low, offset_high, from line x1 on to SOURCE in Y, or all
; of it to PIXELS.  Its first line there begins in a band; the lines behind this one's last
; are the next's.
get_moved
        move    #1,n6
        clr     a
        move    a1,x1
        jmp     ga_from
get_source
        move    #0,n6
ga_from move    x:offset_high,x0
        move    x:con_80,y0
        mpy     x0,y0,a x1,x:first
        move    a0,a
        move    x:offset_low,x0
        add     x0,a    x:column,x0
        add     x0,a    x:con_10240,x0  ; 32 lines above this band is 0
        add     x0,a    x:con_65535,x0
        and     x0,a    x:con_26215,y0
        move    a1,x0
        mpy     x0,y0,a x:con_160,y0
        tfr     x0,b    a1,x1           ; its line
        mpy     x1,y0,a x1,y1
        move    a0,x0
        sub     x0,b    x:first,x0      ; its x
        tfr     x0,a    b1,n4
        lsl     a       x:pixels,x1
        lsl     a       #LANES,r0
        lsl     a
        add     x1,a    x:con_8,x1
        tfr     y1,a    a1,r5
        add     x0,a    x:con_7,y0
        move    a1,x1                   ; the first line that is asked for
        and     y0,a    x:con_8,b
        move    a1,n0
        sub     x0,b    a1,x0
        move    b1,x:lines_left
        move    x:con_8,b
        sub     x0,b    (r0)+n0         ; as many are in this band
        move    x:lines_left,a
        cmp     a,b
        tgt     a,b
        sub     b,a     #8,n0
        tfr     x1,a    a1,x:lines_left
        lsr     a
        lsr     a       x:band,x0
        lsr     a
        add     x0,a    x:con_4,x0
        sub     x0,a    #>$ff,y1
        move    a1,r4
        move    n4,x0
        move    y:(r4)+,a
        add     x0,a    x:(r0+n0),x1
        add     x1,a    #>LINE_ON-LANES,n0
        move    a1,r1
        jsr     ga_lines
        move    x:lines_left,b
        tst     b       #LANES,r0
        jeq     ga_done
        move    n4,x0
        move    y:(r4)+,a
        add     x0,a
        move    a1,r1
; Lines of the band that r4 is one behind of.
ga_lines
        jset    #0,r4,ga_x
        jset    #0,n6,any_yx
        jmp     any_yy
ga_x    jset    #0,n6,any_xx
        jmp     any_xy
ga_done rts

; ----------------------------------------------------------------- from the host


any_xx  FROM_ANY x,x,xx_all
any_yx  FROM_ANY y,x,yx_all
; Are there the bytes of a tile?  Of as many as x0?
wait_tile
        move    #>TILE_BYTES,x0
wait_bytes
        move    x0,x:needed
wa_more jsr     more_bytes
        move    x:bytes_end,a
        move    r3,x0
        sub     x0,a    #>511,x1
        and     x1,a    x:needed,x0
        move    a1,a
        cmp     x0,a
        jlt     wa_more
        rts

; The words that have come to BYTES, which has room for 240 bytes.
more_bytes
        move    r6,a
        move    x:words_at,x0
        sub     x0,a    x:con_255,x1
        and     x1,a    #>120,x0
        move    a1,a
        cmp     x0,a
        tgt     x0,a
        tst     a       a1,x1
        jeq     mo_none
        jsr     <unpack
mo_none jsr     ask
        jmp     announce

; The end of a picture: what says nothing goes, the host, which has sent all of it then,
; sees the end, and this picture is the one before.
picture_end
        move    #>TAIL,x0
        move    x0,n3
        jsr     wait_bytes
        move    (r3)+n3
        move    #>2*CHUNK-1,x0
        move    r3,a
        add     x0,a    #>-2*CHUNK,x1
        and     x1,a    r3,x0
        sub     x0,a
        move    a1,n3
        move    a1,x0
        jsr     wait_bytes
        move    (r3)+n3
        jsr     room
        move    #>-1,x0
        move    x0,x:(r2)+
pe_end  jsr     announce                ; nothing of the next picture is in this packet
        move    x:announced,x0
        move    r2,a
        cmp     x0,a
        jne     pe_end
        move    x:slot,a
        move    #>4,x0
        sub     x0,a    #>SLOTS+4,x0
        cmp     x0,a    #>30,x0
        jge     pe_slot
        add     x0,a
pe_slot move    a1,x:slot
        rts

; ------------------- once, where SENT is afterwards: tables and an empty picture

        org     p:SENT
prepare move    #constants,r0
        move    #LINE_ON,r1
        do      #24,pr_constants
        movem   p:(r0)+,x0
        move    x0,x:(r1)+
pr_constants
        move    #con_80,r1
        do      #11,pr_numbers
        movem   p:(r0)+,x0
        move    x0,x:(r1)+
pr_numbers
        move    #PLANES,r0
        move    #>256,n0
        move    r0,r1
        do      #256,pr_planes
        move    r1,a                    ; the colour, from the lowest bit on
        move    #>$ff,x0
        and     x0,a
        jsr     pr_pair
        move    b1,x:(r0+n0)
        jsr     pr_pair
        move    b1,x:(r0)
        jsr     pr_pair
        move    b1,y:(r0+n0)
        jsr     pr_pair
        move    b1,y:(r0)+
        move    (r1)+
pr_planes
        move    #FROM,r0
        move    #>$ff,a
        move    a1,x0
        do      #8,pr_lines
        tfr     a,b     a1,y:(r0)
        eor     x0,b
        move    b1,x:(r0)+
        lsl     a
        and     x0,a
        do      #7,pr_line
        move    a1,y:(r0)
        tfr     a,b
        eor     x0,b
        move    b1,x:(r0)+
pr_line nop
pr_lines
        move    #SLOTS,r0
        move    #>STORE,a
        move    #>BAND,x0
        do      #31,pr_bands
        move    a1,y:(r0)+
        move    a1,y:(r0)+
        add     x0,a    #>STORE+15*BAND,x1
        cmp     x1,a
        jne     pr_band
        move    #>STORE,a
pr_band nop
pr_bands
        clr     a       #STORE,r0
        move    #>15*BAND,x0
        do      x0,pr_store
        move    a1,x:(r0)
        move    a1,y:(r0)+
pr_store
        move    a1,x:asked
        move    #>512,x0
        move    x0,x:length
        move    #WORDS,r6
        move    #255,m6
        move    #SENT,r7
        move    #511,m7
        move    #SENT+2,r2
        move    m7,m2
        move    #BYTES,r3
        move    m7,m3
        move    r3,x:bytes_end
        move    r6,x:words_at
        move    r2,x:announced
        move    #>SENT+1,x0             ; as if it had begun to read one
        move    x0,x:before
        move    #>SLOTS+30,x0
        move    x0,x:slot
        movep   #>$000c00,x:<<M_IPR
        movep   #3,x:<<M_HCR
        andi    #$fc,mr
        jmp     <picture
pr_pair clr     b
        lsr     a
        rol     b
        rep     #15
        lsl     b
        lsr     a
        rol     b
        rts
constants
        dc      -8,-8,312,-8,-8,312,-8,0        ; LINE_ON
        dc      $ffff80,$ff8000,$800000,$ffff80,$ff8000,$800000,$ffff80,$ff8000 ; LANES
        dc      0,0,0,320,320,320,640,640       ; and where the line is in its band
        dc      $80,10240,65535,26215,160,8,7,4,255,CHUNK,511   ; con_80 and so on

        end
