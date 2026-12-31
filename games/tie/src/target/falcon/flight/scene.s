; The 68030's part of a scene of the flight: it sends the DSP what flight.asm wants
; and takes the picture from it, 16-bit colours, straight onto the page.
; Target: MC68030 and the Falcon's DSP56001.  Record: flight.md#dsp
;
; Target artefact, all of it: no DOS counterpart but for `scene_ask`, which the
; caller has: DOS: 0x1BBF4; record: flight.md#order.

HOST_STATUS     equ     $ffffa202       ; bit 0: there is a word, bit 1: there is room for one
HOST_LONG       equ     $ffffa204       ; 24 bits
SCENE_WIDTH     equ     320

; Each word waits for the host port.  With SCENE_FAST only the first of a run or of a
; load does, as the DSP is always faster than we are in between: right in Hatari, not proven
; on a Falcon.
READY           macro   ; bit
                ifnd    SCENE_FAST
.ready\@         btst    #\1,(a6)
                beq.s   .ready\@
                endc
                endm

; ------------------------------------------------------------ to the DSP
; a2 = a list for it, longs, d0 = how many: how many words, then a command and what
; belongs to it; or $80000000 + how many words to load, space, address, the words.
scene_send:
        lea     HOST_STATUS.w,a6
        lea     HOST_LONG.w,a5
        lea     (a2,d0.l*4),a1
        moveq   #1,d3
        bra.s   .next
        cnop    0,16
.word   btst    d3,(a6)
        beq.s   .word
        move.l  (a2)+,(a5)
        dbra    d0,.word
.next   cmp.l   a1,a2
        bhs.s   .end
        move.l  (a2)+,d0
        dbmi    d0,.word                ; never at its end: a command has a word at least
        bsr.s   scene_load
        bra.s   .next
.end    rts

; d0 = how many words, a2 = space, address, the words.  Uses d0-d2; a5, a6 as above, d3 = 1.
; SCENE_FAST: in its loop the DSP takes a word in 5 of our clocks and we need 16 for one.  It is in
; it when it has taken the first one.
scene_load:
.count  btst    d3,(a6)
        beq.s   .count
        move.l  d0,(a5)
        ifnd    SCENE_FAST
        moveq   #2,d2
        add.w   d0,d2
        moveq   #0,d1
        bra.s   .slowly
        endc
        moveq   #2+3,d2
        move.w  d0,d1
        subq.w  #3,d1
        bpl.s   .slowly
        add.w   d1,d2
        moveq   #0,d1
        bra.s   .slowly
.wait   btst    d3,(a6)
        beq.s   .wait
        move.l  (a2)+,(a5)
.slowly dbra    d2,.wait
        move.w  d1,d2
        beq.s   .loaded
        neg.w   d2
        and.w   #15,d2
        subq.w  #1,d1
        lsr.w   #4,d1
        jmp     .words(pc,d2.w*2)
        cnop    0,4
.words  rept    16
        move.l  (a2)+,(a5)
        endr
        dbra    d1,.words
.loaded rts

; ------------------------------------------------------------ the picture
; It comes after the command `scan`: for each run 256 * its place + its pieces, for
; each piece 65536 * its pixels + the colour; without pieces how many pixels come
; from the back buffer.
;
; a4 = the page, a3 = the back buffer.  Afterwards d0 = where the DSP's records of edges ended, for
; the next frame; or 0, and nothing is drawn: they had no room under what the command `frame` was given, the
; frame has to be sent once more with more.  It uses all registers but a7.

        cnop    0,16
scene_draw:
        lea     HOST_STATUS.w,a6
        lea     HOST_LONG.w,a5
        moveq   #0,d2
        moveq   #0,d3
        moveq   #0,d4
        moveq   #16,d5
.run    btst    #0,(a6)
        beq.s   .run
        move.l  (a5),d0
        move.b  d0,d3                   ; pieces
        lsr.l   #8,d0
        move.w  d0,d2                   ; place
        lea     (a4,d2.l*2),a0
        subq.w  #1,d3
        bmi.s   .copy
.piece  READY   0
        move.l  (a5),d0
        move.w  d0,d1
        swap    d1
        move.w  d0,d1                   ; the colour twice
        swap    d0
        lsr.b   #1,d0
        bcc.s   .even
        move.w  d1,(a0)+
.even   move.b  d0,d4                   ; so many longs
        sub.w   d5,d4
        bhi.s   .long
        neg.w   d4
        jmp     .fill(pc,d4.w*2)
.fill   rept    16
        move.l  d1,(a0)+
        endr
        moveq   #0,d4
        dbra    d3,.piece
        moveq   #0,d3
        bra.s   .run

.long   rept    8
        move.l  d1,(a0)+
        move.l  d1,(a0)+
        endr
        sub.w   d5,d4
        bhi.s   .long
        neg.w   d4
        jmp     .fill(pc,d4.w*2)

.copy   moveq   #0,d3
        cmp.w   #$fffd,d2               ; AGAIN; ASK, END
        bhs.s   .other
        READY   0
        move.l  (a5),d0                 ; from the back buffer
        lea     (a3,d2.l*2),a1
        lsr.w   #1,d0
        bcc.s   .pairs
        move.w  (a1)+,(a0)+
.pairs  move.w  d0,d4
.more   sub.w   d5,d4
        bls.s   .last
        rept    16
        move.l  (a1)+,(a0)+
        endr
        bra.s   .more
.last   neg.w   d4
        jmp     .rest(pc,d4.w*2)
.rest   rept    16
        move.l  (a1)+,(a0)+
        endr
        moveq   #0,d4
        bra     .run

.other  beq.s   .again
        cmp.w   #$fffe,d2
        bne.s   .end
        movem.l d2-d5/a3-a6,-(sp)       ; which of two surfaces is nearer?
        lea     scene_question,a0
        moveq   #6-1,d1
.take   btst    #0,(a6)
        beq.s   .take
        move.l  (a5),(a0)+
        dbra    d1,.take
        bsr     scene_ask               ; d0: 0 the first, 1 the second
        movem.l (sp)+,d2-d5/a3-a6
.tell   btst    #1,(a6)
        beq.s   .tell
        move.l  d0,(a5)
        bra     .run
.end    btst    #0,(a6)
        beq.s   .end
        move.l  (a5),d0
        rts
.again  moveq   #0,d0
        rts
