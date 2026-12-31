; What is said in an animation, as text.  Target: MC68030.  Record: films.md#lines
;
; Up to three lines at a time, each an actor of its own in front of all others.  A
; line's letters and their shadow are two sets of bits, 21 words for each of its
; rows; its groups follow from them and the colour, which changes in every frame
; while a line comes and goes.

LINES_MOST      equ     32              ; of a scene
SLOTS_SHOWN     equ     3
LINE_ROWS       equ     9               ; font8 has 8, and one for the shadow
LINE_WORDS      equ     21

; A line of the scene
LN_TEXT         equ     0
LN_FROM         equ     4               ; its frames
LN_TO           equ     6
LN_X            equ     8
LN_Y            equ     10
LN_STYLE        equ     12
LN_WIDTH        equ     14
LN_SIZE         equ     16

; One that is shown
SH_LINE         equ     0               ; it, or 0
SH_COLOUR       equ     4
SH_QUIET        equ     6
SH_FIRST        equ     8               ; its first group and how many
SH_GROUPS       equ     10
SH_ACTOR        equ     12
SH_LETTERS      equ     16
SH_SHADOW       equ     SH_LETTERS+2*LINE_WORDS*LINE_ROWS
SH_LIST         equ     SH_SHADOW+2*LINE_WORDS*LINE_ROWS
SH_SIZE         equ     SH_LIST+L_ROWS+LINE_ROWS*(ROW_SIZE+4+20*18+2)

; DOS: 0x6FDBC; record: films.md#lines
; The lines of the scene, out of the table 0xCE9F6 and TIETEXT0 to 2.LFD, and their
; actors.  A line that is only heard with speech is shown: there is no sound yet.
lines_open:
        movem.l d3-d7/a3-a5,-(sp)
        clr.w   line_count
        clr.l   line_texts
        clr.l   line_texts+4
        clr.l   line_texts+8
        st      lines_still
        EXE     $ce9f6,a3
        moveq   #0,d3                   ; a line's number
        bra     .next
.entry  addq.w  #1,d3
        lea     14(a3),a3
        cmp.w   scene_state,d0
        bne     .next
        lea     -14(a3),a4
        cmp.w   #LINES_MOST,line_count
        bhs     .next
        LE      2(a4),d4                ; which of the files
        lea     line_texts,a5
        lea     (a5,d4.w*4),a5
        tst.l   (a5)
        bne.s   .there
        move.b  d4,d0
        add.b   #"0",d0
        move.b  d0,line_file_number
        lea     line_file,a0
        bsr     scene_file_path
        tst.l   d0
        beq     .next
        move.l  d0,a0                   ; its only record, behind the directory
        LEL     12(a0),d0
        lea     16+16(a0,d0.l),a0
        moveq   #0,d0                   ; the second block of it
        LE      2(a0),d0
        lea     4+2(a0,d0.l),a0
        move.l  a0,(a5)
.there  lea     line_firsts,a0          ; the lines of each file follow each other
        move.w  d3,d1
        subq.w  #1,d1
        sub.w   (a0,d4.w*2),d1
        move.l  (a5),a0
        bra.s   .count
.letter tst.b   (a0)+
        bne.s   .letter
.count  dbra    d1,.letter
        moveq   #LN_SIZE,d0
        mulu.w  line_count,d0
        lea     scene_lines,a5
        add.l   d0,a5
        move.l  a0,LN_TEXT(a5)
        LE      4(a4),d0
        move.w  d0,LN_FROM(a5)
        LE      6(a4),d0
        move.w  d0,LN_TO(a5)
        LE      10(a4),d0
        move.w  d0,LN_Y(a5)
        moveq   #0,d0
        move.b  12(a4),d0
        move.w  d0,LN_STYLE(a5)
        tst.w   line_count
        bne.s   .font
        lea     line_font_name,a0
        lea     line_font,a1
        bsr     font_load
        tst.w   d0
        beq.s   .next
        lea     line_font,a0
        bsr     font_use
.font   addq.w  #1,line_count
        move.l  LN_TEXT(a5),a0
        bsr     text_width
        move.w  d0,LN_WIDTH(a5)
        LE      8(a4),d1
        cmp.w   #3,LN_STYLE(a5)
        bhi.s   .x
        lsr.w   #1,d0
        sub.w   d0,d1
        add.w   #160,d1
.x      move.w  d1,LN_X(a5)
.next   LE      (a3),d0
        cmp.w   #-1,d0
        bne     .entry
        tst.w   line_count
        beq.s   .done
        lea     line_slots+(SLOTS_SHOWN-1)*SH_SIZE,a4   ; the last in front
        moveq   #SLOTS_SHOWN-1,d3
.slot   clr.l   SH_LINE(a4)
        clr.l   SH_ACTOR(a4)
        bsr     actor_new
        move.l  a0,d0
        beq.s   .more
        move.l  a0,SH_ACTOR(a4)
        move.w  #-10000,A_LAYER(a0)
        tst.w   d3
        bne.s   .insert
        move.l  #lines_step,A_STEP(a0)  ; the first one does it for all
.insert bsr     actor_insert
.more   lea     -SH_SIZE(a4),a4
        dbra    d3,.slot
.done   movem.l (sp)+,d3-d7/a3-a5
        rts

; DOS: 0x6F6B4, 0x6FAA0, and 0x9E134 for what is shown of a line's shadow; record:
; films.md#lines
; The lines of this frame, up to three.
lines_step:
        movem.l d3-d7/a3-a5,-(sp)
        move.b  lines_still,d5          ; nothing but lines in this frame and the last
        st      lines_still
        lea     order,a0
        move.w  actor_count,d0
        bra.s   .look
.actor  move.l  (a0)+,a1
        tst.w   A_SHOWN(a1)
        beq.s   .look
        tst.w   A_LAYER(a1)
        blt.s   .look
        sf      lines_still
.look   dbra    d0,.actor
        and.b   lines_still,d5
        ext.w   d5
        lea     scene_lines,a3
        lea     line_slots,a4
        moveq   #SLOTS_SHOWN,d4
        move.w  line_count,d3
        bra     .next
.line   move.w  frame,d0
        move.w  LN_TO(a3),d1
        sub.w   d0,d1                   ; left
        ble     .not
        sub.w   LN_FROM(a3),d0          ; gone by
        blt     .not
        move.w  LN_STYLE(a3),d2
        cmp.w   #1,d2
        bhi.s   .person
        bne.s   .slow
        add.w   d0,d0                   ; it comes and goes twice as fast
        add.w   d1,d1
.slow   cmp.w   d0,d1
        ble.s   .less
        move.w  d0,d1
.less   cmp.w   #15,d1
        ble.s   .grey
        moveq   #15,d1
.grey   add.w   #16,d1
        bra.s   .coloured
.person moveq   #13,d1
        btst    #0,d2
        beq.s   .coloured
        moveq   #3,d1
.coloured
        move.l  SH_ACTOR(a4),d0
        beq.s   .not
        move.l  d0,a5
        cmp.l   SH_LINE(a4),a3
        bne.s   .new
        cmp.w   SH_QUIET(a4),d5
        bne.s   .new
        cmp.w   SH_COLOUR(a4),d1
        beq.s   .same
        move.w  d1,SH_COLOUR(a4)
        bra.s   .colour
.new    move.w  d1,SH_COLOUR(a4)
        move.l  a3,SH_LINE(a4)
        move.w  d5,SH_QUIET(a4)
        bsr     layer_gone
        bsr     line_bits
.colour bsr     layer_gone
        bsr     line_list
        lea     SH_LIST(a4),a0
        move.l  a0,A_LIST(a5)
.same   move.w  #1,A_SHOWN(a5)
        lea     SH_SIZE(a4),a4
        subq.w  #1,d4
        beq.s   .done
.not    lea     LN_SIZE(a3),a3
.next   dbra    d3,.line
        bra.s   .rest
.empty  move.l  SH_ACTOR(a4),d0
        beq.s   .none
        move.l  d0,a5
        clr.w   A_SHOWN(a5)
        clr.l   SH_LINE(a4)
.none   lea     SH_SIZE(a4),a4
.rest   dbra    d4,.empty
.done   movem.l (sp)+,d3-d7/a3-a5
        rts

; DOS: 0xB2A80; record: menu.md#font
; a3 = line, a4 = where it is shown: the bits of its letters and of their shadow, a
; pixel to the right and one below.  SH_QUIET: the column behind the last letter is
; not shown.
line_bits:
        movem.l d3-d7/a3-a6,-(sp)
        lea     SH_LETTERS(a4),a0
        move.w  #2*LINE_WORDS*LINE_ROWS/2-1,d0
.clear  clr.l   (a0)+                   ; both
        dbra    d0,.clear
        lea     line_font,a0
        bsr     font_use
        move.l  LN_TEXT(a3),a0
        move.w  LN_X(a3),d3
        move.l  font,a5
        bra.s   .next
.letter sub.w   font_first,d1
        cmp.w   font_count,d1
        bhs.s   .next                   ; the font has it not
        move.w  font_height,d2
        move.w  d1,d0
        mulu.w  d2,d0
        move.l  font_glyphs,a1
        lea     (a1,d0.l*2),a1
        move.w  d3,d0
        lsr.w   #4,d0
        lea     SH_LETTERS(a4,d0.w*2),a2
        moveq   #15,d4
        and.w   d3,d4
        bra.s   .rows
.row    moveq   #0,d0
        move.w  (a1)+,d0
        swap    d0
        lsr.l   d4,d0
        or.l    d0,(a2)
        lea     2*LINE_WORDS(a2),a2
.rows   dbra    d2,.row
        moveq   #0,d2
        move.b  (a5,d1.w),d2
        add.w   d2,d3
        addq.w  #FONT_SPACE,d3
.next   moveq   #0,d1
        move.b  (a0)+,d1
        bne.s   .letter
        lea     SH_LETTERS(a4),a0       ; the shadow
        lea     SH_SHADOW(a4),a1
        moveq   #0,d5                   ; in the first row nothing is above
        moveq   #LINE_ROWS-1,d3
.shadow moveq   #LINE_WORDS-1,d4
        moveq   #0,d6                   ; the word before it, for its last bit
.word   move.w  (a0),d0
        swap    d6
        move.w  d0,d6
        move.l  d6,d1
        lsr.l   #1,d1
        tst.w   d5
        beq.s   .top
        or.w    -2*LINE_WORDS(a0),d1
.top    not.w   d0
        and.w   d0,d1
        move.w  d1,(a1)+
        addq.l  #2,a0
        dbra    d4,.word
        moveq   #1,d5
        dbra    d3,.shadow
        move.w  LN_X(a3),d0
        add.w   LN_WIDTH(a3),d0
        tst.w   SH_QUIET(a4)
        beq.s   .whole
        moveq   #15,d1
        and.w   d0,d1
        move.w  d0,d2
        lsr.w   #4,d2
        lea     SH_SHADOW(a4,d2.w*2),a1
        move.w  #$7fff,d2
        ror.w   d1,d2
        moveq   #LINE_ROWS-2,d1         ; not in the row below the letters
.column and.w   d2,(a1)
        lea     2*LINE_WORDS(a1),a1
        dbra    d1,.column
.whole  lsr.w   #4,d0                   ; its last group, with the shadow
        cmp.w   #WIDTH/16-1,d0
        bls.s   .last
        moveq   #WIDTH/16-1,d0
.last   move.w  LN_X(a3),d1
        lsr.w   #4,d1
        move.w  d1,SH_FIRST(a4)
        sub.w   d1,d0
        addq.w  #1,d0
        move.w  d0,SH_GROUPS(a4)
        movem.l (sp)+,d3-d7/a3-a6
        rts

; Target artefact: a3 = line, a4 = where it is shown: its groups in its colour.  The
; letters have it, the shadow has 0x10.
line_list:
        movem.l d3-d7/a3-a6,-(sp)
        lea     SH_LIST(a4),a1
        clr.w   (a1)+                   ; L_LEFT to L_BOTTOM
        move.w  LN_Y(a3),(a1)+
        move.w  #WIDTH-1,(a1)+
        move.w  LN_Y(a3),d0
        add.w   #LINE_ROWS-1,d0
        move.w  d0,(a1)+
        moveq   #LINE_ROWS,d0
        move.w  #HEIGHT,d1              ; the shadow of the last line is not seen
        sub.w   LN_Y(a3),d1
        cmp.w   d1,d0
        ble.s   .rows
        move.w  d1,d0
.rows   move.w  d0,(a1)+
        clr.w   (a1)+                   ; L_KIND, L_SHEET
        clr.l   (a1)+
        move.w  SH_FIRST(a4),d0
        move.w  SH_GROUPS(a4),d5
        lea     bits_from,a0
        move.l  (a0,d0.w*4),d6
        move.w  d0,d1
        add.w   d5,d1
        move.l  (a0,d1.w*4),d1
        eor.l   d1,d6                   ; the groups of a row
        lea     LINE_ROWS*ROW_SIZE(a1),a2      ; its runs
        move.w  d0,a6
        subq.w  #1,d5
        moveq   #LINE_ROWS-1,d7
        lea     SH_LETTERS(a4),a5
        move.w  SH_COLOUR(a4),d4
.row    move.l  d6,(a1)+
        clr.l   (a1)+                   ; it covers nothing
        move.l  a2,d0
        sub.l   a4,d0
        sub.l   #SH_LIST,d0
        move.l  d0,(a1)+
        move.w  a6,(a2)+
        move.w  SH_GROUPS(a4),(a2)+
        lea     (a5,a6.w*2),a0
        move.w  d5,d3
.group  move.w  2*LINE_WORDS*LINE_ROWS(a0),d1   ; shadow
        move.w  (a0)+,d0                ; letters
        move.w  d0,d2
        or.w    d1,d2
        move.w  d2,(a2)+
        lsr.w   #1,d4                   ; planes 0 to 3
        scs     d2
        ext.w   d2
        and.w   d0,d2
        move.w  d2,(a2)+
        lsr.w   #1,d4
        scs     d2
        ext.w   d2
        and.w   d0,d2
        move.w  d2,(a2)+
        lsr.w   #1,d4
        scs     d2
        ext.w   d2
        and.w   d0,d2
        move.w  d2,(a2)+
        lsr.w   #1,d4
        scs     d2
        ext.w   d2
        and.w   d0,d2
        move.w  d2,(a2)+
        lsr.w   #1,d4
        scs     d2
        ext.w   d2
        and.w   d0,d2
        or.w    d1,d2
        move.w  d2,(a2)+
        clr.w   (a2)+
        clr.l   (a2)+
        move.w  SH_COLOUR(a4),d4
        dbra    d3,.group
        move.w  #-1,(a2)+
        lea     2*LINE_WORDS(a5),a5
        dbra    d7,.row
        movem.l (sp)+,d3-d7/a3-a6
        rts
