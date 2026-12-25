; COLBASE: a source column's place on the terrain surface. Shared by render.s and
; march060.s, which include dsp/proto.inc for the window's columns and reference
; render_target, margin_left and margin_right.
;
; The surface is 192 source columns wide and the window shows 160 of them
; (16..175), but 00007AA0's row shear reads real columns on either side of it.
; Columns 0..15 and 176..191 are therefore painted too, into two margin
; buffers with the screen's own row stride, so every painter - the sky fill, the
; terrain spans, the sprites - writes a column the same way wherever it is.
; In: d5 = source column 0..191; out: a0 = that column's row 0 (a pixel pair
; wide); clobbers d0.
COLBASE macro
        cmpi.w  #TERRAIN_VIEW_FIRST,d5
        blt.s   .cb_left\@
        cmpi.w  #TERRAIN_VIEW_LAST,d5
        bgt.s   .cb_right\@
        move.l  render_target,a0
        move.w  d5,d0
        subi.w  #TERRAIN_VIEW_FIRST,d0
        bra.s   .cb_add\@
.cb_left\@
        lea     margin_left,a0
        move.w  d5,d0
        bra.s   .cb_add\@
.cb_right\@
        lea     margin_right,a0
        move.w  d5,d0
        subi.w  #TERRAIN_VIEW_LAST+1,d0
.cb_add\@
        lsl.w   #2,d0                           ; two Falcon pixels per column
        adda.w  d0,a0
        endm
