; Scenes of the flight on the Falcon as work/falcon_flight.py made them from the
; recordings: drawn, timed and written to a file, or shown one after the other.
; Target artefact: no DOS counterpart.
;
; Each frame of SCENES.DAT: its number, how many longs for `scene_send` the DSP has had already, how
; many belong to the frame, how many answers; those longs; the answers: two surfaces of three
; words, 1 if the second is nearer; the back buffer, 320 * 189 words.
; To RESULT.BIN for each frame: when the scan began and when the picture was there, in
; 1/38400 s from the frame's first word on, how many questions; the picture.

LINE            equ     SCENE_WIDTH*2
LINES           equ     189
PAGE            equ     LINE*200
DSP_WORDS       equ     512             ; that Dsp_ExecBoot loads
HZ_200          equ     $4ba
TIMER_C         equ     $fffffa23       ; from 192 down to 1, 200 times a second

        section text,code
start:  lea     stack,sp
        clr.l   -(sp)
        move.w  #$20,-(sp)              ; Super
        trap    #1
        addq.l  #6,sp
        move.w  #3,-(sp)                ; Logbase
        trap    #14
        addq.l  #2,sp
        move.l  d0,desktop
        move.l  #screens+255,d0
        and.w   #$ff00,d0
        move.l  d0,page
        add.l   #PAGE,d0
        move.l  d0,page+4
        move.w  #-1,-(sp)
        move.w  #88,-(sp)               ; VsetMode: ask
        trap    #14
        addq.l  #4,sp
        move.w  d0,desktop+4
        and.w   #$30,d0                 ; VGA or not, PAL or not
        btst    #4,d0
        beq.s   .rgb
        or.w    #$104,d0                ; 320 x 240 with double lines
        bra.s   .mode
.rgb    or.w    #$4,d0                  ; 320 x 200, 16 bits
.mode   move.w  d0,-(sp)
        move.w  #3,-(sp)
        move.l  page,-(sp)
        move.l  page,-(sp)
        move.w  #5,-(sp)                ; VsetScreen
        trap    #14
        lea     14(sp),sp
        clr.l   $ffff9800.w             ; a black border
        move.w  #$5449,-(sp)
        move.l  #DSP_WORDS,-(sp)
        pea     dsp_program
        move.w  #110,-(sp)              ; Dsp_ExecBoot
        trap    #14
        lea     12(sp),sp
        move.l  #$3919,d0               ; both caches on with bursts, both empty
        movec   d0,cacr
.begins btst    #0,HOST_STATUS.w        ; its first word
        beq.s   .begins
        move.l  HOST_LONG.w,d0
        lea     dsp_program+3*DSP_WORDS,a3
.word   moveq   #0,d0
        move.b  (a3)+,d0
        swap    d0
        move.w  (a3)+,d0
.room   btst    #1,HOST_STATUS.w
        beq.s   .room
        move.l  d0,HOST_LONG.w
        cmp.l   #dsp_program_end,a3
        blo.s   .word

        ifnd    SHOW
        clr.w   -(sp)
        pea     result
        move.w  #$3c,-(sp)              ; Fcreate
        trap    #1
        addq.l  #8,sp
        move.w  d0,out
        endc
again:  clr.w   -(sp)
        pea     scenes
        move.w  #$3d,-(sp)              ; Fopen
        trap    #1
        addq.l  #8,sp
        move.w  d0,in

frame:  lea     head,a0
        moveq   #16,d0
        bsr     read
        cmp.l   #16,d0
        bne     .none
        move.l  head+4,d0
        bsr     read_longs
        lea     words,a2
        move.l  head+4,d0
        bsr     scene_send
        move.l  head+8,d0
        bsr     read_longs
        move.l  head+12,d0
        mulu.w  #28,d0
        lea     answers,a0
        bsr     read
        lea     back,a0
        move.l  #LINE*LINES,d0
        bsr     read
        clr.l   asked

        move.l  page+4,a0               ; the hidden page: black
        move.l  #PAGE/16-1,d0
.black  clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        clr.l   (a0)+
        dbra    d0,.black
        move.l  #$3919,d0
        movec   d0,cacr
        lea     words,a2
        move.l  head+8,d0
        bsr     now
        move.l  d1,-(sp)
        bsr     scene_send
        bsr     now
        sub.l   (sp),d1
        move.l  d1,times
        move.l  page+4,a4
        lea     back,a3
        bsr     scene_draw
        tst.l   d0
        bne.s   .drawn
        add.l   #$20000,asked           ; no room for the edges
.drawn
        bsr     now
        sub.l   (sp)+,d1
        move.l  d1,times+4
        ifnd    SHOW
        lea     times,a0
        moveq   #12,d0
        bsr     write
        move.l  page+4,a0
        move.l  #LINE*LINES,d0
        bsr     write
        endc
        movem.l page,d0-d1              ; the other page
        exg     d0,d1
        movem.l d0-d1,page
        move.w  #-1,-(sp)
        move.w  #-1,-(sp)
        move.l  page,-(sp)
        move.l  page,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     14(sp),sp
        ifd     SHOW
        move.l  HZ_200.w,d0             ; so long
        add.l   #SHOW,d0
.stay   cmp.l   HZ_200.w,d0
        bhi.s   .stay
        move.w  #$b,-(sp)               ; Cconis
        trap    #1
        addq.l  #2,sp
        tst.w   d0
        bne     over
        endc
        bra     frame

.none   move.w  in,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        ifd     SHOW
        bra     again
        else
        move.w  out,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        clr.w   -(sp)
        pea     finished
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
.rest   bra.s   .rest
        endc
over:   move.w  desktop+4,-(sp)         ; as it was
        move.w  #3,-(sp)
        move.l  desktop,-(sp)
        move.l  desktop,-(sp)
        move.w  #5,-(sp)
        trap    #14
        lea     14(sp),sp
        move.w  #7,-(sp)                ; Crawcin: the key
        trap    #1
        addq.l  #2,sp
        clr.w   -(sp)
        trap    #1

; d0 longs to `words`
read_longs:
        lsl.l   #2,d0
        lea     words,a0
        cmp.l   #WORDS_MOST*4,d0
        bhi     too_much
; d0 bytes to a0; d0 = how many there were
read:   move.l  a0,-(sp)
        move.l  d0,-(sp)
        move.w  in,-(sp)
        move.w  #$3f,-(sp)              ; Fread
        trap    #1
        lea     12(sp),sp
        rts
write:  move.l  a0,-(sp)
        move.l  d0,-(sp)
        move.w  out,-(sp)
        move.w  #$40,-(sp)              ; Fwrite
        trap    #1
        lea     12(sp),sp
        rts
too_much:
        illegal

; d1 = the time in 1/38400 s; d0 stays
now:    move.l  d0,-(sp)
.again  move.l  HZ_200.w,d0
        moveq   #0,d1
        move.b  TIMER_C.w,d1
        cmp.l   HZ_200.w,d0
        bne.s   .again
        neg.l   d1
        mulu.l  #192,d0
        add.l   d0,d1
        move.l  (sp)+,d0
        rts

; What `ask` in flight.asm wants to know, here from the recording: d0.
; DOS: 0x1BBF4; record: flight.md#order
scene_ask:
        addq.l  #1,asked
        move.l  head+12,d2
        lea     answers,a2
        bra.s   .next
.one    lea     scene_question,a0
        move.l  a2,a1
        moveq   #6-1,d1
.same   cmpm.l  (a0)+,(a1)+
        dbne    d1,.same
        bne.s   .turned
        move.l  24(a2),d0
        rts
.turned movem.l scene_question,d0/d1/d3-d6
        cmp.l   (a2),d4
        bne.s   .not
        cmp.l   4(a2),d5
        bne.s   .not
        cmp.l   8(a2),d6
        bne.s   .not
        cmp.l   12(a2),d0
        bne.s   .not
        cmp.l   16(a2),d1
        bne.s   .not
        cmp.l   20(a2),d3
        bne.s   .not
        moveq   #1,d0
        sub.l   24(a2),d0
        rts
.not    lea     28(a2),a2
.next   dbra    d2,.one
        moveq   #0,d0
        add.l   #$10000,asked           ; nobody knows
        rts

        include "scene.s"

        section data,data
scenes  dc.b    "SCENES.DAT",0
result  dc.b    "RESULT.BIN",0
finished dc.b   "END.BIN",0
        even
dsp_program:
        incbin  "flight.bin"
dsp_program_end:

        section bss,bss
WORDS_MOST      equ     60000
page    ds.l    2
desktop ds.w    3
        ds.w    1
head    ds.l    4
times   ds.l    2
asked   ds.l    1
in      ds.w    1
out     ds.w    1
scene_question ds.l 6
answers ds.l    7*64
        cnop    0,16
words   ds.l    WORDS_MOST
back    ds.b    LINE*LINES
screens ds.b    PAGE*2+256
        ds.l    2000
stack   ds.l    1
