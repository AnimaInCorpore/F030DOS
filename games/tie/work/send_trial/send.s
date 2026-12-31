; Target artefact, no DOS counterpart: work/send_trial.py explains it.  The runs of a frame are drawn in 16-bit
; colours from what the DSP sends, in four ways, and timed with the 200 Hz clock.
HOST	equ	$ffffa204
HOST_FLAGS equ	$ffffa202
LINE	equ	640

	text
start	move.l	4(sp),a5
	lea	stack,sp
	clr.l	-(sp)
	move.w	#$20,-(sp)			; Super
	trap	#1
	addq.l	#6,sp
	move.w	#$24,-(sp)			; 320x200, 16 bits, RGB
	move.w	#3,-(sp)
	pea	screen
	pea	screen
	move.w	#5,-(sp)			; VsetScreen
	trap	#14
	lea	14(sp),sp
	move.w	#1,-(sp)
	pea	(dsp_end-dsp_code)/3.w
	pea	dsp_code
	move.w	#110,-(sp)			; Dsp_ExecBoot
	trap	#14
	lea	12(sp),sp
	move.l	#$3919,d0			; both caches on, both empty
	movec	d0,cacr

	lea	data,a6				; the DSP's lists: address, count, words
	move.l	(a6),d6
	lea	(a6,d6.l),a0
	move.l	(a0)+,d0			; how many words
	move.l	#$200,d1
	bsr	put
	move.l	d0,d1
	neg.l	d1
	bsr	put
.load	move.l	(a0)+,d1
	bsr	put
	subq.l	#1,d0
	bne.s	.load

	clr.w	-(sp)
	pea	name
	move.w	#$3c,-(sp)			; Fcreate
	trap	#1
	addq.l	#8,sp
	move.w	d0,handle

	lea	4(a6),a4			; a test: way, list, words, runs, times
.test	move.l	(a4),d0
	bmi	.done
	lea	screen,a0			; one frame on a black screen, kept
	move.l	#LINE*200/4-1,d1
.clear	clr.l	(a0)+
	subq.l	#1,d1
	bpl.s	.clear
	bsr	frame
	move.l	#1,d5
	move.l	$4ba.w,d0
.edge	cmp.l	$4ba.w,d0
	beq.s	.edge
	move.l	$4ba.w,-(sp)
	move.l	16(a4),d5
.again	move.l	d5,-(sp)
	bsr	frame
	move.l	(sp)+,d5
	subq.l	#1,d5
	bne.s	.again
	move.l	$4ba.w,d0
	sub.l	(sp)+,d0
	move.l	d0,ticks
	lea	ticks,a0
	moveq	#4,d0
	bsr	write
	lea	screen,a0
	move.l	#LINE*200,d0
	bsr	write
	lea	20(a4),a4
	bra	.test
.done	move.w	handle,-(sp)
	move.w	#$3e,-(sp)
	trap	#1
	addq.l	#4,sp
	clr.w	-(sp)
	pea	end_name
	move.w	#$3c,-(sp)
	trap	#1
	addq.l	#8,sp
.stay	bra.s	.stay

write	move.l	a0,-(sp)
	move.l	d0,-(sp)
	move.w	handle,-(sp)
	move.w	#$40,-(sp)
	trap	#1
	lea	12(sp),sp
	rts

put	btst	#1,HOST_FLAGS.w
	beq.s	put
	move.l	d1,HOST.w
	rts

frame	movem.l	a4/a6,-(sp)
	move.l	#$3919,d0			; what DMA wrote is not in the data cache
	movec	d0,cacr
	move.l	(a4),d0
	move.l	12(a4),d7			; runs
	subq.w	#1,d7
	cmpi.w	#2,d0
	bhs.s	.memory
	move.l	4(a4),d1
	bsr	put
	move.l	8(a4),d1
	bsr	put
	bra.s	.go
.memory	move.l	4(a4),a2
	add.l	#data,a2
.go	lea	screen,a4
	lea	HOST.w,a5
	jsr	([ways.l,pc,d0.w*4])
	movem.l	(sp)+,a4/a6
	rts
	cnop	0,4
ways	dc.l	spans,pieces,pairs,stored

; 0: host port, a run is place * 2 | (pixels << 15 | shade 4.11) | (ramp << 16 | step).  The 68030 steps the shade
	cnop	0,16
spans	moveq	#0,d4
	lea	ramps,a3
.run	btst	#0,HOST_FLAGS.w
	beq.s	.run
	move.l	(a5),d2
	lea	(a4,d2.l),a0
	move.l	(a5),d0
	move.l	d0,d3
	andi.l	#$7fff,d0
	lsl.l	#5,d0
	swap	d0				; fraction << 16 | shade
	moveq	#15,d1
	lsr.l	d1,d3				; pixels
	move.l	(a5),d1
	move.l	d1,d2
	swap	d2
	lsl.w	#5,d2
	lea	(a3,d2.w),a1
	andi.l	#$ffff,d1
	lsl.l	#5,d1
	swap	d1
	move.w	d3,d2
	neg.w	d2
	andi.w	#15,d2
	subq.w	#1,d3
	lsr.w	#4,d3
	jmp	.pixels(pc,d2.w*8)
	cnop	0,4
.pixels	rept	16
	move.w	(a1,d0.w*2),(a0)+
	add.l	d1,d0
	addx.w	d4,d0
	endr
	dbf	d3,.pixels
	dbf	d7,.run
	rts

FILL	macro					; d0 = pixels, d1 = colour twice; uses d2
	lsr.w	#1,d0
	bcc.s	.even\@
	move.w	d1,(a0)+
.even\@	move.w	d0,d2
	beq.s	.none\@
	neg.w	d2
	andi.w	#15,d2
	subq.w	#1,d0
	lsr.w	#4,d0
	jmp	.longs\@(pc,d2.w*2)
.longs\@ rept	16
	move.l	d1,(a0)+
	endr
	dbf	d0,.longs\@
.none\@
	endm

; 1: host port, a run is (place << 8 | pieces), then (pixels << 16 | colour) for each
	cnop	0,16
pieces
.run	btst	#0,HOST_FLAGS.w
	beq.s	.run
	move.l	(a5),d2
	moveq	#0,d3
	move.b	d2,d3
	lsr.l	#8,d2
	lea	(a4,d2.l*2),a0
	subq.w	#1,d3
.piece	move.l	(a5),d0
	move.w	d0,d1
	swap	d1
	move.w	d0,d1
	swap	d0
	FILL
	dbf	d3,.piece
	dbf	d7,.run
	rts

; 2: from memory, where sound DMA would leave it: place, pixels, then ramp << 8 | shade << 4 | shade for each two
	cnop	0,16
pairs	lea	pair_table,a1
	moveq	#0,d0
	moveq	#0,d2
.run	move.w	(a2)+,d2
	lea	(a4,d2.l*2),a0
	move.w	(a2)+,d1
	lsr.w	#1,d1
	bcc.s	.even
	move.w	(a2)+,d0
	move.w	(a1,d0.l*4),(a0)+
	tst.w	d1
	beq.s	.next
.even	move.w	d1,d3
	neg.w	d3
	andi.w	#15,d3
	mulu.w	#6,d3
	subq.w	#1,d1
	lsr.w	#4,d1
	jmp	.two(pc,d3.w)
.two	rept	16
	move.w	(a2)+,d0
	move.l	(a1,d0.l*4),(a0)+
	endr
	dbf	d1,.two
.next	dbf	d7,.run
	rts

; 3: from memory: place, pieces, then pixels and colour for each
	cnop	0,16
stored	moveq	#0,d2
.run	moveq	#0,d2
	move.w	(a2)+,d2
	lea	(a4,d2.l*2),a0
	move.w	(a2)+,d3
	subq.w	#1,d3
.piece	move.l	(a2)+,d0
	move.w	d0,d1
	swap	d1
	move.w	d0,d1
	swap	d0
	FILL
	dbf	d3,.piece
	dbf	d7,.run
	rts

	data
name	dc.b	"RESULT.BIN",0
end_name dc.b	"END.BIN",0
	even
dsp_code incbin	"send.bin"
dsp_end
	cnop	0,4
ramps	incbin	"ramps.bin"
	cnop	0,4
pair_table incbin "pairs.bin"
	cnop	0,4
data	incbin	"data.bin"
	bss
	cnop	0,16
screen	ds.b	LINE*200
ticks	ds.l	1
handle	ds.w	1
	ds.l	2000
stack	ds.l	1
