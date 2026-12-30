| The picture mode of the benchmark (video_open in ../bench/bench.s, RGB), black,
| so that the Videl takes the memory it would take, and both caches on.
	.globl	video_open, video_close, caches_on

	.text
video_open:
	movem.l	%d2-%d7/%a2-%a6,-(%sp)
	move.w	#-1,-(%sp)		| VsetMode: only ask
	move.w	#88,-(%sp)
	trap	#14
	addq.l	#4,%sp
	move.w	%d0,old_mode
	move.w	#2,-(%sp)		| Physbase
	trap	#14
	addq.l	#2,%sp
	move.l	%d0,old_screen
	move.b	0xffff8260.w,old_shift
	move.w	0xffff8266.w,old_spshift
	move.w	0xffff820a.w,old_sync
	move.l	0xffff820e.w,old_width
	move.l	0xffff8264.w,old_scroll
	movem.l	0xffff8282.w,%d0-%d2
	movem.l	%d0-%d2,old_htiming
	movem.l	0xffff82a2.w,%d0-%d2
	movem.l	%d0-%d2,old_vtiming
	move.l	0xffff82c0.w,old_control
	move.l	0xffff9800.w,old_border
	move.w	#37,-(%sp)		| Vsync
	trap	#14
	addq.l	#2,%sp
	clr.l	0xffff9800.w
	move.l	#screen,%d0
	bsr	video_base
	move.l	#0x00c70076,0xffff8282.w
	move.l	#0x003f001e,0xffff8286.w
	move.l	#0x007600ab,0xffff828a.w
	move.l	#0x0271022f,0xffff82a2.w
	move.l	#0x004f004f,0xffff82a6.w
	move.l	#0x022f026b,0xffff82aa.w
	move.w	#0x200,0xffff820a.w
	move.w	#0x185,0xffff82c0.w
	clr.w	0xffff8266.w
	move.w	#0x100,0xffff8266.w
	clr.w	0xffff82c2.w
	move.w	#256,0xffff8210.w
	clr.w	0xffff820e.w
	movem.l	(%sp)+,%d2-%d7/%a2-%a6
	rts

video_close:
	movem.l	%d2-%d7/%a2-%a6,-(%sp)
	move.l	old_border,0xffff9800.w
	movem.l	old_htiming,%d0-%d2
	movem.l	%d0-%d2,0xffff8282.w
	movem.l	old_vtiming,%d0-%d2
	movem.l	%d0-%d2,0xffff82a2.w
	move.l	old_control,0xffff82c0.w
	move.l	old_scroll,0xffff8264.w
	move.l	old_width,0xffff820e.w
	clr.w	0xffff8266.w
	move.w	old_spshift,0xffff8266.w
	btst	#7,old_mode+1
	beq.s	1f
	move.b	old_shift,0xffff8260.w
1:	move.w	old_sync,0xffff820a.w
	move.l	old_screen,%d0
	bsr	video_base
	move.l	old_cacr,%d0
	movec	%d0,%cacr
	movem.l	(%sp)+,%d2-%d7/%a2-%a6
	rts

video_base:
	swap	%d0
	move.b	%d0,0xffff8201.w
	swap	%d0
	move.w	%d0,%d1
	lsr.w	#8,%d1
	move.b	%d1,0xffff8203.w
	move.b	%d0,0xffff820d.w
	rts

caches_on:
	movec	%cacr,%d0
	move.l	%d0,old_cacr
	or.w	#0x0909,%d0		| both on, and cleared
	movec	%d0,%cacr
	rts

	.bss
	.even
old_screen:	.ds.l	1
old_width:	.ds.l	1
old_scroll:	.ds.l	1
old_htiming:	.ds.l	3
old_vtiming:	.ds.l	3
old_control:	.ds.l	1
old_border:	.ds.l	1
old_cacr:	.ds.l	1
old_mode:	.ds.w	1
old_spshift:	.ds.w	1
old_sync:	.ds.w	1
old_shift:	.ds.w	1
	.balign	4
screen:	.ds.b	256*240*2
