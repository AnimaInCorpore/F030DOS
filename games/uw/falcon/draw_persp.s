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
.end	move.l	(sp)+,a5
	bra	cache_on

	CODE_AT	.h_row,C_ROW
	CODE_AT	.h_end,C_END
	CODE_AT	.h_tri,C_TRI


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
