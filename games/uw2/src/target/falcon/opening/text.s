; Fonts, strings and subtitles, and the palette.
; Target: MC68030; records: opening.md#text, opening.md#palette

; DOS: font_load_by_index 0x8AC7B, font_load_file 0x8AC14, 0x724D;
; record: opening.md#text
; d0 = number of the font
font_load:
        TAP     23,d0
        move.w  d0,d1
        lsl.w   #2,d0
        add.w   d1,d0
        lea     exe_fonts,a0
        add.w   d0,a0
        lea     font_path,a1
.name   move.b  (a0)+,d0
        beq.s   .type
        cmp.b   #"a",d0
        blo.s   .store
        sub.b   #32,d0
.store  move.b  d0,(a1)+
        bra.s   .name
.type   move.b  #".",(a1)+
        move.b  #"S",(a1)+
        move.b  #"Y",(a1)+
        move.b  #"S",(a1)+
        clr.b   (a1)
        lea     font_name,a0
        lea     font,a1
        move.l  #$3000,d0
        moveq   #0,d1
        bsr     file_read
        lea     font,a0
        LE      6(a0),d0
        move.w  d0,font_height
        LE      8(a0),d1
        move.w  d1,font_bytes
        subq.w  #1,d1
        lsl.w   d1,d0
        move.w  d0,font_width           ; where a glyph has its width
        LE      (a0),d1
        add.w   d1,d0
        move.w  d0,font_size
        rts

; DOS: 0x7B9B (0x7A15); record: opening.md#text
; a0 = text, d0 = its length; returns its width.  Keeps a0-a1.
text_width:
        movem.l d3-d4/a0-a1,-(sp)
        cmp.w   #$36,d0
        ble.s   .length
        moveq   #$36,d0
.length move.w  d0,d3
        lea     font+12,a1
        add.w   font_width,a1
        move.w  font_size,d4
        moveq   #0,d0
        moveq   #0,d2
        bra.s   .next
.char   moveq   #0,d1
        move.b  (a0)+,d1
        mulu.w  d4,d1
        move.b  (a1,d1.l),d2
        add.w   d2,d0
.next   dbra    d3,.char
        movem.l (sp)+,d3-d4/a0-a1
        rts

; DOS: 0x7ABD (0x7186, 0x7875, 0x72B1); record: opening.md#text
; a0 = text, d0 = x, d1 = y.  The DOS routine collects the line in a mask
; first; the same dots are set here one by one.
text:
        TAP     28,,,d0,d1
        movem.l d3-d7/a3-a6,-(sp)
        move.w  d1,d2
        sub.w   font_height,d2
        addq.w  #1,d2
        cmp.w   clip_bottom,d1
        blt     .out
        cmp.w   clip_top,d1
        bgt     .out
        cmp.w   clip_bottom,d2
        blt     .out
        cmp.w   clip_top,d2
        bgt     .out
        cmp.w   clip_left,d0
        blt     .out
        cmp.w   clip_right,d0
        bgt     .out
        move.l  a0,a3
        lea     row,a1
        moveq   #0,d7
        move.w  (a1,d1.w*2),d7
        lsl.l   #2,d7
        ext.l   d0
        add.l   d0,d7                   ; the pixel where the next letter begins
        moveq   #0,d6
        move.w  stride,d6
        lsl.l   #2,d6
.char   moveq   #0,d0
        move.b  (a3)+,d0
        beq     .out
        cmp.w   #$20,d0
        blo.s   .none
        cmp.w   #$7a,d0
        bls.s   .known
.none   moveq   #$3f,d0
.known  mulu.w  font_size,d0
        lea     font+12,a4
        add.l   d0,a4                   ; its dots
        move.w  font_width,d1
        moveq   #0,d5
        move.b  (a4,d1.w),d5            ; its width
        moveq   #0,d3                   ; column of eight dots
.column move.l  d7,d4
        move.w  d3,d0
        lsl.w   #3,d0
        ext.l   d0
        add.l   d0,d4
        lea     (a4,d3.w),a5
        move.w  font_height,d2
        bra.s   .rows
.row    move.b  (a5),d0
        beq.s   .empty
        move.l  vram,a6
        add.l   d4,a6
        move.b  text_colour,d1
.dot    add.b   d0,d0
        bcc.s   .off
        move.b  d1,(a6)
.off    addq.l  #1,a6
        tst.b   d0
        bne.s   .dot
        move.l  d2,a6
        move.l  d4,d0
        moveq   #8,d1
        bsr     mark
        move.l  a6,d2
.empty  add.w   font_bytes,a5
        add.l   d6,d4
.rows   dbra    d2,.row
        addq.w  #1,d3
        cmp.w   #8,d5
        bls.s   .wide
        cmp.w   #2,d3
        blt.s   .column
.wide   add.l   d5,d7
        bra     .char
.out    movem.l (sp)+,d3-d7/a3-a6
        rts

; DOS: string_get 0x356D7 over STRINGS.PAK; record: opening.md#text
; d0 = number; the text is in `string`.
string_get:
        movem.l d3-d5/a3-a4,-(sp)
        move.w  d0,d3
        lsr.w   #8,d0
        lsr.w   #1,d0
        bne.s   .block
        move.w  string_block,d0
.block  and.w   #$1ff,d3
        lea     strings_head,a3
        LE      (a3),d4                 ; nodes
        lea     2(a3),a4
        lea     (a4,d4.w*4),a0
        addq.l  #2,a0
        cmp.w   strings_loaded,d0
        beq.s   .loaded
        move.w  d0,strings_loaded
.find   LE      (a0)+,d1
        addq.l  #4,a0
        cmp.w   d0,d1
        bne.s   .find
        LEL     -4(a0),d1
        lea     strings_name,a0
        lea     strings,a1
        move.l  #STRINGS_MOST,d0
        bsr     file_read
.loaded lea     strings,a0
        LE      (a0),d0
        add.w   d0,d0
        addq.w  #2,d0
        LE      2(a0,d3.w*2),d1
        add.w   d1,d0
        lea     (a0,d0.w),a0            ; its bits
        lea     string,a1
        subq.w  #1,d4                   ; the root
        moveq   #0,d3                   ; bits left of d5
.letter move.w  d4,d0
.branch tst.w   d3
        bne.s   .bit
        move.b  (a0)+,d5
        moveq   #8,d3
.bit    subq.w  #1,d3
        lea     (a4,d0.w*4),a2
        moveq   #0,d0
        add.b   d5,d5
        bcc.s   .left
        move.b  3(a2),d0
        bra.s   .node
.left   move.b  2(a2),d0
.node   cmp.b   #$ff,2(a4,d0.w*4)
        bne.s   .branch
        move.b  (a4,d0.w*4),d0
        cmp.b   #$7c,d0
        beq.s   .end
        move.b  d0,(a1)+
        bra.s   .letter
.end    clr.b   (a1)
        movem.l (sp)+,d3-d5/a3-a4
        rts

; DOS: 0x809A8, the wrapping of a subtitle; record: opening.md#text
; `string` becomes up to six lines of at most 320 pixels.
wrap:
        movem.l d3-d7/a3-a6,-(sp)
        clr.w   line_count
        moveq   #0,d7                   ; pieces between line feeds
        lea     string,a3
.piece  move.l  a3,a4
.stop   move.b  (a4)+,d0                ; its end
        beq.s   .ends
        cmp.b   #10,d0
        bne.s   .stop
.ends   subq.l  #1,a4
        move.l  a3,a5                   ; the next word
        moveq   #0,d6                   ; width so far
.word   move.l  a5,a6
.space  cmp.l   a4,a5
        beq.s   .last
        cmp.b   #" ",(a5)+
        bne.s   .space
        moveq   #0,d5
        bra.s   .measure
.last   moveq   #1,d5
.measure
        move.l  a6,a0
        move.l  a5,d0
        sub.l   a6,d0
        bsr     text_width
        move.w  d0,d4
        add.w   d6,d4
        cmp.w   #WIDTH,d4
        bgt.s   .over
        move.w  d4,d6
        tst.w   d5
        beq.s   .word
        move.l  a4,a1
        bsr.s   .add
        tst.b   (a4)+
        beq.s   .done
        move.l  a4,a3
        addq.w  #1,d7
        cmp.w   #6,d7
        bge.s   .done
        cmp.w   #6,line_count
        blt.s   .piece
.done   movem.l (sp)+,d3-d7/a3-a6
        rts
; The word a6 does not fit: the line ends before it, the next begins with it.
.over   move.l  a6,a1
        cmp.l   a3,a1
        beq.s   .none
        subq.l  #1,a1
.none   bsr.s   .add
        move.l  a6,a3
        move.l  a6,a5
        moveq   #0,d6
        bra.s   .word
; The line a3..a1
.add    move.w  line_count,d0
        cmp.w   #6,d0
        bge.s   .full
        addq.w  #1,line_count
        lea     lines,a2
        mulu.w  #LINE_MOST,d0
        add.l   d0,a2
        move.l  a3,a0
.copy   cmp.l   a1,a0
        beq.s   .copied
        move.b  (a0)+,(a2)+
        bra.s   .copy
.copied clr.b   (a2)
.full   rts

; DOS: 0x812EB; record: opening.md#text
subtitle:
        TAP     14
        movem.l d3-d5/a3,-(sp)
        move.b  #$f0,fill
        moveq   #0,d0
        move.w  band_top,d1
        move.w  #$13f,d2
        moveq   #0,d3
        bsr     rect
        move.b  subtitle_colour,text_colour
        move.w  font_height,d4
        mulu.w  line_count,d4
        add.w   #$c7-HEIGHT+2,d4        ; y
        lea     lines,a3
        moveq   #0,d5
.line   move.l  a3,a0
        moveq   #-1,d0
.length addq.w  #1,d0
        tst.b   (a0)+
        bne.s   .length
        move.l  a3,a0
        bsr     text_width
        neg.w   d0
        add.w   #WIDTH,d0
        ext.l   d0
        divs.w  #2,d0
        move.w  d4,d1
        bsr     text
        sub.w   font_height,d4
        lea     LINE_MOST(a3),a3
        addq.w  #1,d5
        cmp.w   line_count,d5
        blt.s   .line
        movem.l (sp)+,d3-d5/a3
        rts

; DOS: dac_set 0x22B0E; record: opening.md#palette
; d0 = entries, d1 = the first
dac_set:
        movem.l d3-d4,-(sp)
        move.w  d0,d3
        move.w  d1,d4
        bsr     update
        TAP     4,d3,d4,record
        bsr     wait_retrace
        move.w  d3,d0
        move.w  d4,d1
        bsr     colours_set
        movem.l (sp)+,d3-d4
        rts

; DOS: palette_set_all 0x8AD7F; record: opening.md#palette
; a0 = 768 bytes
pal_set_all:
        lea     pal,a1
        move.w  #768/4-1,d0
.copy   move.l  (a0)+,(a1)+
        dbra    d0,.copy
pal_all:
        move.w  #256,d0
        moveq   #0,d1
        bra.s   dac_set

; DOS: palette_set_range 0x8ADAA; record: opening.md#palette
; a0 = palette, d0 = entries, d1 = the first
pal_set_range:
        lea     pal,a1
        move.w  d1,d2
        add.w   d2,d2
        add.w   d1,d2
        add.w   d2,a0
        add.w   d2,a1
        move.w  d0,d2
        subq.w  #1,d2
.copy   move.b  (a0)+,(a1)+
        move.b  (a0)+,(a1)+
        move.b  (a0)+,(a1)+
        dbra    d2,.copy
        bra     dac_set

; DOS: palette_read_pals_dat 0x8ACF1; record: opening.md#palette
; d0 = number, a1 = where to
pal_read:
        mulu.w  #768,d0
        move.l  d0,d1
        move.l  #768,d0
        lea     pals_name,a0
        bra     file_read

; DOS: palette_load_and_activate 0x8AD51; record: opening.md#palette
pal_load:
        TAP     1,d0
        lea     pal,a1
        bsr.s   pal_read
        bra.s   pal_all

; DOS: palette_fade_out 0x8ADF3, palette_fade_in 0x8AF10; record: opening.md#palette
; a0 = palette, d0 = rate
fade_out:
        TAP     2,,,d0
        moveq   #0,d1
        bra.s   fade
fade_in:
        TAP     3,,,d0
        moveq   #1,d1
fade:
        movem.l d3-d7/a3-a4,-(sp)
        move.l  ticks,d3                ; when the last step was done
        move.l  a0,a3
        move.w  d1,d4
        move.w  d0,d5
        lsl.w   #3,d5                   ; steps
        bne.s   .slow
        lea     black,a0
        tst.w   d4
        beq.s   .at_once
        move.l  a3,a0
.at_once
        bsr     pal_set_all
        bra.s   .done
.slow   lea     sums,a1
        move.l  a3,a0
        move.w  #768-1,d0
.start  moveq   #0,d1
        move.b  (a0)+,d1
        mulu.w  d5,d1
        tst.w   d4
        beq.s   .full
        moveq   #0,d1
.full   move.w  d1,(a1)+
        dbra    d0,.start
        move.w  d5,d6
.step   move.l  a3,a0
        lea     sums,a1
        lea     scratch,a2
        move.w  #768-1,d0
        moveq   #0,d1
        moveq   #0,d2
.entry  move.b  (a0)+,d1
        move.w  (a1),d2
        tst.w   d4
        bne.s   .up
        sub.w   d1,d2
        bra.s   .sum
.up     add.w   d1,d2
.sum    move.w  d2,(a1)+
        divu.w  d5,d2
        move.b  d2,(a2)+
        moveq   #0,d2
        dbra    d0,.entry
.wait   move.l  ticks,d0
        sub.l   d3,d0
        cmp.l   #8,d0
        blt.s   .wait
        lea     scratch,a0
        bsr     pal_set_all
        move.l  ticks,d3
        subq.w  #1,d6
        bne.s   .step
.done   movem.l (sp)+,d3-d7/a3-a4
        rts
