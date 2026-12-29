; -----------------------------------------------------------------------------
; The spans of a film whose textures have their perspective (persp_dsp.inc).
; Takes the place of F030TREX's draw_film.s and follows it.  Target artefact: no
; DOS counterpart.
; 16-bit units; a span or command begins with code<<8 | x, and code is the
; distance of its routine from .base in words, above 127.  U goes as fraction:whole:
;
;   0 | x                a span from column x on: whole pieces << 8 | where the
;                        first, shorter one starts in the code; U and V in Q8.8;
;                        then their steps for each piece, U and V in Q8.8
;   C_ROW | -            place of the next span: (row * WIDTH) / 4
;   C_TRI | -            a triangle: number * 8, place
;   C_END | 0            the picture is complete
;
; a0 the stream is safe to read a span up to here   a1 stream   a2 screen   a3 row
; a4 colours, not if DIRECT   a5 texture   a6 .base   d5 row length   d6 pieces to come
; d0 = U's fraction:V, d1.b = U, d2 and d7.b their steps
; d3 and d4 clear above the texel's address and the texel
; Every span looks how far the DMA is: STREAM_AHEAD bytes hold the longest one
; with the commands behind it, and what the DMA has counted but not yet written.
; -----------------------------------------------------------------------------
PLEN	equ	16
	if	DIRECT				; texels are screen words, lit already
STEP_BYTES equ	12
TEXEL	macro
	move.w	(a5,d3.l*2),(a2)+
	endm
	else
STEP_BYTES equ	16
TEXEL	macro
	move.b	(a5,d3.l),d4
	move.w	(a4,d4.l*2),(a2)+
	endm
	endc
C_ROW	equ	160				; as in mkdsp.py
C_END	equ	C_ROW+14
C_TRI	equ	C_END+2
C_HOLE	equ	C_TRI+40			; LATER: a triangle with see-through texels
MIXES	equ	$f9				; LATER: the first texel that is a table's number
STREAM_AHEAD equ (2*(5+2*(WIDTH/PLEN)+6+16)+15)&$fff0 ; and 16 units in the DMA's own buffer
TWO	macro					; U's fraction:V to \1, U to \2.b.  The DSP sends
	move.l	(a1)+,\1			; U as fraction:whole; the whole below the
	move.l	\1,\2				; fraction is 1/256 texel at most
	swap	\2
	endm
CODE_AT	macro					; has to be 0 long: a code is its distance
	ds.b	(\1-.base)-2*(\2)
	ds.b	2*(\2)-(\1-.base)
	endm

draw
	move.l	a5,-(sp)
	movec	cacr,d0
	move.l	d0,old_cache
	bsr	cache_off
	move.l	draw_stream,a1
	addq.l	#2,a1				; padding unit
	lea	.base(pc),a6
	move.l	#LINE_BYTES,d5
	moveq	#0,d0
	moveq	#0,d1
	moveq	#0,d3
	moveq	#0,d4
	moveq	#0,d6
	moveq	#0,d7
	ifd	LATER
	move.l	#later_list,later_at
	endc
	move.l	#$7fffffff,a0			; all of it is there if the DSP was
	move.b	prepared,d3			; through before this began.  Then its
	or.b	bands_read,d3			; next words are the next picture's
	bne.s	.there
	bsr	stream_limit
.there	bra	.span

	; With DIRECT all of a span is in 256 bytes, what the instruction cache holds
	cnop	0,16
.base
.next	TWO	d2,d7
.piece
	rept	PLEN
	move.w	d0,d3
	move.b	d1,d3
	add.l	d2,d0
	addx.b	d7,d1
	TEXEL
	endr
	dbf	d6,.next
	add.l	d5,a3
.span	move.w	(a1)+,d0
	bmi.s	.command
	lea	(a3,d0.w*2),a2
	cmpa.l	a0,a1
	bhi.s	.refill
.go	move.w	(a1)+,d6
	moveq	#0,d3
	move.b	d6,d3
	lsr.w	#8,d6
	TWO	d0,d1
	TWO	d2,d7
	jmp	(.piece,pc,d3.w)
.span_end
.refill	bsr	stream_limit
	bra.s	.go
.command
	lsr.w	#8,d0
	jmp	(a6,d0.w*2)
	if	DIRECT
	if	(.span_end-.base)>256
	fail	"a span does not fit the instruction cache"
	endc
	endc

	ds.b	2*C_ROW-(*-.base)
.h_row	move.w	(a1)+,d3
	move.l	draw_base,a3
	lea	(a3,d3.l*8),a3
	bra	.span
	ds.b	2*C_END-(*-.base)
.h_end	dc.w	$6000				; bra.w, whatever the optimizer thinks
	dc.w	.end-*

.h_tri	move.w	(a1)+,d3
	if	SETS-1
	move.l	draw_table,a2
	else
	lea	triangle_table,a2
	endc
	if	DIRECT
	move.l	4(a2,d3.l),a5
	else
	movem.l	(a2,d3.l),a4/a5
	endc
	if	LEVELS				; its light in this picture
	move.l	draw_levels,a2
	lsr.w	#3,d3
	moveq	#0,d6
	move.b	(a2,d3.l),d6
	if	DIRECT				; another copy of all texels
	add.l	(light_way,d6.l*4),a5
	else
	lsl.l	#8,d6
	lea	(a4,d6.l*2),a4
	endc
	endc
	move.w	(a1)+,d3
	move.l	draw_base,a3
	lea	(a3,d3.l*8),a3
	bra	.span
.end
	ifd	LATER
	bsr	draw_holes
	endc
	move.l	(sp)+,a5
	bra	cache_on

	ifd	LATER
	; Texels of 8 bits even if DIRECT; nothing but where it is, for later
	ds.b	2*C_HOLE-(*-.base)
.h_hole	move.l	later_at,a2
	move.l	a1,(a2)+
	move.l	a2,later_at
	addq.l	#4,a1
.pass	cmpa.l	a0,a1
	bls.s	.pass_go
	bsr	stream_limit
.pass_go
	move.w	(a1)+,d0
	bmi.s	.pass_command
	moveq	#0,d6
	move.b	(a1),d6				; pieces after the first one
	lea	(10,a1,d6.l*4),a1
	bra.s	.pass
.pass_command
	cmpi.w	#(C_ROW+1)<<8,d0
	bhs	.command
	addq.l	#2,a1
	bra.s	.pass
	endc

	CODE_AT	.h_row,C_ROW
	CODE_AT	.h_end,C_END
	CODE_AT	.h_tri,C_TRI
	ifd	LATER
	CODE_AT	.h_hole,C_HOLE

; The triangles with see-through texels, the last one first: what is farther away
; came later.  a1 = behind the picture's end, a0 as above.  Texel 0 is see-through.
; a0 = row length here, d5 = passes to come of a piece.
draw_holes
	cmpa.l	#$7fffffff,a0			; first let the DSP go on
	beq.s	.next
	bsr	stream_limit
	bra.s	draw_holes
.next	move.l	later_at,a1
	cmpa.l	#later_list,a1
	beq	.none
	move.l	-(a1),a2
	move.l	a1,later_at
	move.l	a2,a1
	moveq	#0,d3
	moveq	#0,d4
	move.w	(a1)+,d3
	move.l	draw_table,a2
	movem.l	(a2,d3.l),d0-d1			; colours, texels; and in their top bytes
	move.l	d0,d2				; the pixels that a texel takes, 8.8
	clr.w	d2
	swap	d2				; if it stays the same: else 0.  Bit 15: some
	bclr	#15,d2				; texels change the colour behind them
	sne	d5
	andi.l	#$ffffff,d0
	move.l	d0,a4
	rol.l	#8,d1
	move.b	d1,d2
	clr.b	d1
	lsr.l	#8,d1
	move.l	d1,a5
	move.w	#LINE_BYTES,a0
	cmpi.w	#$280,d2
	bhs	.large
	tst.b	d5
	bne	.mixed
.row	move.w	(a1)+,d3
	andi.l	#$ffff,d3
	move.l	draw_base,a3
	lea	(a3,d3.l*8),a3
	bra	.span
	cnop	0,16
.more	TWO	d2,d7
	moveq	#2-1,d5
.half
	rept	PLEN/2
	move.w	d0,d3
	move.b	d1,d3
	move.b	(a5,d3.l),d4
	beq.s	*+6
	move.w	(a4,d4.l*2),(a2)
	addq.l	#2,a2
	add.l	d2,d0
	addx.b	d7,d1
	endr
	dbf	d5,.half
	dbf	d6,.more
	add.l	a0,a3
.span	move.w	(a1)+,d0
	bmi.s	.other
	lea	(a3,d0.w*2),a2
	move.w	(a1)+,d6
	moveq	#0,d3
	move.b	d6,d3
	lsr.w	#8,d6
	TWO	d0,d1
	TWO	d2,d7
	movem.w	(.starts,pc,d3.w),d3/d5		; texels that the first piece leaves out
	jmp	(.half,pc,d3.w)
.other	cmpi.w	#(C_ROW+1)<<8,d0
	blo	.row
	bra	.next
.none	rts

	; The same with texels from MIXES on, which are no colours: they say which table
	; changes the one behind them.  Every colour on the screen is one of the palette's,
	; so its number can be looked up again (screen_numbers), and the tables are the
	; game's own, with screen words for numbers.  a6 = the numbers, d5 = quarters to
	; come of a piece.  The loop and the four changes fit the instruction cache.
.mixed	lea	screen_numbers,a6
.mixed_row
	moveq	#0,d3
	move.w	(a1)+,d3
	move.l	draw_base,a3
	lea	(a3,d3.l*8),a3
	bra	.mixed_span
	cnop	0,16
.mixed_more
	TWO	d2,d7
	moveq	#4-1,d5
.quarter
.n	set	0
	rept	PLEN/4
	move.w	d0,d3
	move.b	d1,d3
	move.b	(a5,d3.l),d4
	beq.s	*+12
	cmpi.b	#MIXES,d4
	bhs.s	.change+.n*20
	move.w	(a4,d4.l*2),(a2)
	addq.l	#2,a2
	add.l	d2,d0
	addx.b	d7,d1
.n	set	.n+1
	endr
.quarter_end
	dbf	d5,.quarter
	dbf	d6,.mixed_more
	bra.s	.mixed_next
.change
.n	set	0
	rept	PLEN/4
	move.w	(a2),d3
	lsl.w	#8,d4
	move.b	(a6,d3.l),d4
	move.w	(data+PD_MIXES-MIXES*512,d4.l*2),(a2)
	moveq	#0,d4
	bra.s	.quarter+.n*26+20
.n	set	.n+1
	endr
.change_end
	if	(.quarter_end-.quarter)-4*26
	fail	"a texel's code is not 26 bytes long"
	endc
	if	(.change_end-.change)-4*20
	fail	"a change's code is not 20 bytes long"
	endc
.mixed_next
	add.l	a0,a3
.mixed_span
	move.w	(a1)+,d0
	bmi.s	.mixed_other
	lea	(a3,d0.w*2),a2
	move.w	(a1)+,d6
	moveq	#0,d3
	move.b	d6,d3
	lsr.w	#8,d6
	TWO	d0,d1
	TWO	d2,d7
	movem.w	(.starts+6,pc,d3.w),d3/d5
	jmp	(.quarter,pc,d3.w)
.mixed_other
	cmpi.w	#(C_ROW+1)<<8,d0
	blo	.mixed_row
	bra	.next

	; A texel takes a few pixels, all in rows at the same depth: runs.
	; a6 texel, d1 where it ends, d2 its pixels, both 16.16, d5 pixels done of d6
.large	lsl.l	#8,d2
.large_row
	moveq	#0,d3
	move.w	(a1)+,d3
	move.l	draw_base,a3
	lea	(a3,d3.l*8),a3
.large_span
	move.w	(a1)+,d0
	bmi	.large_other
	lea	(a3,d0.w*2),a2
	add.l	a0,a3
	move.w	(a1)+,d6
	moveq	#0,d3
	move.b	d6,d3
	lsr.w	#8,d6
	move.w	d6,d5
	lsl.w	#4,d6
	add.w	(.starts+4,pc,d3.w),d6		; so many pixels
	moveq	#0,d0
	move.w	(a1)+,d0			; U, fraction:whole
	move.w	(a1)+,d3			; V
	move.b	d0,d3
	lea	(a5,d3.l),a6
	lsr.w	#8,d0
	move.w	#256,d1
	sub.w	d0,d1
	move.l	d2,d0
	lsr.l	#8,d0
	mulu.w	d0,d1
	lea	(4,a1,d5.w*4),a1
	moveq	#0,d5
.texel	move.l	d1,d3
	swap	d3
	add.l	d2,d1
	cmp.w	d6,d3
	bls.s	.run
	move.w	d6,d3
.run	move.w	d3,d0
	sub.w	d5,d0
	move.w	d3,d5
	moveq	#0,d4
	move.b	(a6)+,d4
	beq.s	.hole
	cmpi.b	#MIXES,d4
	bhs.s	.large_change
	move.w	(a4,d4.l*2),d4
	neg.w	d0
	jmp	(.run_end,pc,d0.w*2)
	rept	28				; a texel at the nearest: 25.2
	move.w	d4,(a2)+
	endr
.run_end
	cmp.w	d6,d5
	bne.s	.texel
	bra	.large_span
.hole	lea	(a2,d0.w*2),a2
	cmp.w	d6,d5
	bne.s	.texel
	bra	.large_span
.large_change
	lsl.w	#8,d4
	moveq	#0,d3
	bra.s	.change_any
.change_one
	move.w	(a2),d3
	move.b	(screen_numbers,d3.l),d4
	move.w	(data+PD_MIXES-MIXES*512,d4.l*2),(a2)+
.change_any
	dbf	d0,.change_one
	cmp.w	d6,d5
	bne	.texel
	bra	.large_span
.large_other
	cmpi.w	#(C_ROW+1)<<8,d0
	blo	.large_row
	bra	.next
	cnop	0,4
.starts
.n	set	0
	rept	PLEN
	dc.w	(.n&(PLEN/2-1))*20,1-.n/(PLEN/2),PLEN-.n
	dc.w	(.n&(PLEN/4-1))*26,3-.n/(PLEN/4)	; in .mixed
	ds.b	STEP_BYTES-10
.n	set	.n+1
	endr
	bss
	cnop	0,4
later_at	ds.l	1
later_list ds.l	TRIANGLES
screen_numbers ds.b	65536			; of a screen word: its number in the palette
	text
	endc


; Wait until STREAM_AHEAD bytes from A1 on are in memory.  Sets A0 to the
; last place that has as many behind it.
stream_limit
	movem.l	d0-d1,-(sp)
	move.l	a1,d0
	add.l	#STREAM_AHEAD,d0		; the DMA has to be here
.look	btst	#0,HOST.w			; the DSP is through and has
	bne.s	.all				; flushed the DMA's buffer
	moveq	#0,d1				; high byte first: a carry between
	move.b	$ffff8909.w,d1			; the reads only ever gives less
	swap	d1
	move.b	$ffff890b.w,d1
	lsl.w	#8,d1
	move.b	$ffff890d.w,d1
	andi.w	#$fff0,d1
	cmp.l	d0,d1
	blo.s	.look
	sub.l	#STREAM_AHEAD,d1
	move.l	d1,a0
	movem.l	(sp)+,d0-d1
	rts
.all	movem.l	d2-d7/a0-a6,-(sp)
	lea	HOST.w,a5
	STAMP	4
	bsr	cache_on
	bsr	picture_done
	bsr	cache_off
	movem.l	(sp)+,d2-d7/a0-a6
	move.l	#$7fffffff,a0
	movem.l	(sp)+,d0-d1
	rts

	; For 256 pixels the entry 0 of the next table counts; behind the last one lies
	; xinv, whose entry 0 has to be 15 then.
	; For 0 to 255 pixels, for the DSP: the span's second unit << 8; pixels of
	; its first piece / 256; 2^11 / them; whole pieces after it
	cnop	0,4
persp_tables
	dc.l	0
.n	set	1
	rept	255
	dc.l	(((.n-1)>>4)<<16)!((PLEN-1-((.n-1)&15))*STEP_BYTES<<8)
.n	set	.n+1
	endr
	dc.l	15<<16
.n	set	1
	rept	255
	dc.l	(((.n-1)&15)+1)<<15
.n	set	.n+1
	endr
	dc.l	PLEN<<15
.n	set	1
	rept	255
	dc.l	(4096/(((.n-1)&15)+1)+1)>>1
.n	set	.n+1
	endr
	dc.l	4096/PLEN/2
.n	set	1
	rept	255
	dc.l	(.n-1)>>4
.n	set	.n+1
	endr
