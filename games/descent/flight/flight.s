; -----------------------------------------------------------------------------
; Descent flight demo: level 1, drawn by code that the DSP writes
;
; The DSP has the cells between the start and the reactor and their textures, 14
; colours each.  For each picture the 68030 sends it where the ship is; the
; instructions that draw the picture come back over the SSI and the sound DMA's
; record channel (dsp.asm has the format).  The colours are in d0-d7/a0-a5, from
; tables here, one for each texture and light level, that lie around the stack:
; so the instruction that loads them has 3 units and not 4.  This is F030TREX's torus demo
; (TREX/torus/torus.s there, OPTIMIZATION.md 3.22 and 3.23) with a level in it.
;
; The DSP works one picture ahead: its code goes to one buffer while the 68030 runs
; the code in the other.  Code only runs when it is complete, when no unit was lost
; on the way, and after the instruction cache was emptied.
;
; Everything of the game is in FLIGHT.DAT, which data.py makes from the player's
; disc; its format is described there.  This program has nothing of it.
;
; Without a key the ship flies to the reactor by itself.  Arrows, A, Z (Y on a German
; keyboard), Q or E take over; Return gives it back; Space stops; Esc leaves.
;
; TEST      flies through the places of the file as TEST.CFG says, for run.py
; -----------------------------------------------------------------------------
	include	"src/xbios.s"
	include	"flight_dsp.i"

	xref	ssi_dma_claim
	xref	ssi_dma_release

WIDTH		equ	256
HEIGHT		equ	240
VIEW		equ	200			; rows of the 3D view, status below
LINE_BYTES	equ	WIDTH*2
PAGE_BYTES	equ	LINE_BYTES*HEIGHT
PAGES		equ	3
CODE_BYTES	equ	256*1024		; two of them
DATA_BYTES	equ	384*1024		; FLIGHT.DAT at most
FLUSH		equ	33			; as in dsp.asm
TEXTAB		equ	$376			; the same

; FLIGHT.DAT
D_LOADS		equ	4
D_PALETTES	equ	8
D_WHERE		equ	12
D_TEXTURES	equ	16
D_CELLS		equ	20
D_TOUR		equ	24
D_TOUR_N	equ	28
D_TEST		equ	32
D_TEST_N	equ	36
PLACE		equ	32			; bytes; 50 of the tour's a second

; the ship: places in 1/262144 unit, 50 steps a second
RADIUS		equ	640			; 1/256 unit
TURN		equ	570			; radians a step, 1 = 16384: 100 degrees/s
ROLL		equ	720
THRUST		equ	11			; 34 units/s
STEPS		equ	25			; a picture, at most
WAY		equ	16			; bytes of a way out in FLIGHT.DAT

HOST		equ	$ffffa202		; status; data long at HOST+2
HOST_DATA	equ	2
HZ200		equ	$4ba
TCDR		equ	$fffffa23
BLANKS		equ	$466
KEY_ESC		equ	$01
KEY_Q		equ	$10
KEY_E		equ	$12
KEY_RETURN	equ	$1c
KEY_A		equ	$1e
KEY_Z		equ	$2c
KEY_SPACE	equ	$39
KEY_UP		equ	$48
KEY_LEFT	equ	$4b
KEY_RIGHT	equ	$4d
KEY_DOWN	equ	$50

SENDABLE macro				; room for one word
.s\@	btst	#1,(a5)
	beq.s	.s\@
	endm
PLANE	macro				; d3 = place d0-d2 before the plane at \1
	move.w	(\1),d3
	muls.w	d0,d3
	move.w	2(\1),d4
	muls.w	d1,d4
	add.l	d4,d3
	move.w	4(\1),d4
	muls.w	d2,d4
	add.l	d4,d3
	sub.l	8(\1),d3
	endm

	text
start
	bsr	load_data
	tst.l	d0
	bne	.message
	bsr	supervisor
	bsr	check_machine
	tst.l	d0
	bne	.refuse
	; Dsp_ExecBoot from the supervisor may never come back on TOS 4.04
	; (F030Arcade PORTING.md), so boot the DSP in user mode.
	bsr	user
	bsr	dsp_boot
	move.l	d0,d3
	bsr	supervisor
	lea	text_locked,a0
	tst.l	d3
	bne	.refuse
	bsr	dsp_start
	lea	text_dsp,a0
	tst.l	d0
	bne	.unlock
	lea	code_memory,a0
	lea	code_memory+2*CODE_BYTES,a1
	bsr	ssi_dma_claim
	lea	text_dma,a0
	tst.l	d0
	bne	.unlock
	move.l	#page_memory+255,d0
	clr.b	d0
	move.l	d0,page_base
	bsr	write_help
	bsr	video_open
	bsr	keys_open
	movec	cacr,d0
	move.l	d0,old_cache
	bclr	#8,d0				; the DMA writes past the data cache
	movec	d0,cacr
	bsr	run
	move.l	old_cache,d0
	ori.w	#$0808,d0
	movec	d0,cacr
	bsr	keys_close
	bsr	video_close
	bsr	ssi_dma_release
	ifd	TEST
	bsr	write_results
	endc
	Dsp_Unlock
	moveq	#0,d3
	lea	text_stopped,a0
	tst.b	dead
	bne.s	.refuse
	bra.s	.leave
.unlock	move.l	a0,-(sp)
	Dsp_Unlock
	move.l	(sp)+,a0
.refuse	move.l	a0,message
	bsr	user
	move.l	message,a0
.message
	pea	(a0)
	move.w	#9,-(sp)
	trap	#1
	addq.l	#6,sp
	ifd	TEST
	bsr	write_results			; as many pictures as there are: run.py waits
	else
	move.w	#7,-(sp)
	trap	#1
	addq.l	#2,sp
	endc
	moveq	#1,d3
	bra.s	.end
.leave	bsr	user
.end	move.w	d3,-(sp)
	move.w	#76,-(sp)
	trap	#1

supervisor
	move.l	(sp)+,a3
	clr.l	-(sp)
	move.w	#$20,-(sp)
	trap	#1
	addq.l	#6,sp
	move.l	d0,old_ssp
	jmp	(a3)
user
	move.l	(sp)+,a3
	move.l	old_ssp,-(sp)
	move.w	#$20,-(sp)
	trap	#1
	addq.l	#6,sp
	jmp	(a3)

; d0 = 0 on a Falcon with a colour monitor, else a0 = message
check_machine
	lea	text_machine,a0
	move.l	$5a0.w,d0
	beq.s	.bad
	move.l	d0,a1
.cookie	move.l	(a1)+,d0
	beq.s	.bad
	move.l	(a1)+,d1
	cmpi.l	#"_MCH",d0
	bne.s	.cookie
	swap	d1
	cmpi.w	#3,d1
	bne.s	.bad
	Montype
	move.w	d0,monitor
	lea	text_monitor,a0
	tst.w	d0				; 0 = ST monochrome
	beq.s	.bad
	moveq	#0,d0
	rts
.bad	moveq	#1,d0
	rts

; -----------------------------------------------------------------------------
; Files
; -----------------------------------------------------------------------------
load_data				; d0 = 0, else a0 = message
	lea	text_file,a0
	lea	game,a1
	move.l	#DATA_BYTES,d1
	bsr	read_file
	lea	text_missing,a0
	cmpi.l	#"DFL1",game
	bne.s	.bad
	ifd	TEST
	lea	text_config,a0
	lea	config,a1
	moveq	#config_end-config,d1
	bsr	read_file
	endc
	move.l	#game+32768,d0			; the stack in the palettes' middle
	add.l	game+D_PALETTES,d0
	move.l	d0,palettes
	moveq	#0,d0
	rts
.bad	moveq	#1,d0
	rts

read_file				; a0 = name, a1 = where, d1 = bytes at most
	movem.l	d1/a1,-(sp)
	clr.w	-(sp)
	pea	(a0)
	move.w	#61,-(sp)			; Fopen
	trap	#1
	addq.l	#8,sp
	movem.l	(sp)+,d1/a1
	move.w	d0,d3
	bmi.s	.none
	pea	(a1)
	move.l	d1,-(sp)
	move.w	d3,-(sp)
	move.w	#63,-(sp)			; Fread
	trap	#1
	lea	12(sp),sp
	move.w	d3,-(sp)
	move.w	#62,-(sp)			; Fclose
	trap	#1
	addq.l	#4,sp
.none	rts

; -----------------------------------------------------------------------------
; DSP
; -----------------------------------------------------------------------------
dsp_boot				; d0 = 0, else another program has it
	Dsp_Lock
	tst.w	d0
	bne.s	.locked
	move.w	#1,-(sp)
	move.l	#512,-(sp)
	pea	dsp_image
	move.w	#110,-(sp)			; Dsp_ExecBoot
	trap	#14
	lea	12(sp),sp
	moveq	#0,d0
	rts
.locked	moveq	#1,d0
	rts

dsp_start				; fill its memory; d0 = 0 if it answers
	lea	HOST.w,a5
	moveq	#0,d0				; PING
	bsr	dsp_send
	bsr	dsp_answer
	cmpi.l	#$445346,d0
	bne	.dead
	moveq	#2,d0				; the rest of its program
	move.l	#$200,d1
	move.l	#DSP_REST,d2
	lea	dsp_image+3*512,a0
	bsr	dsp_load
	moveq	#5,d0				; INIT
	bsr	dsp_send
	lea	game,a0
	add.l	game+D_LOADS,a0
.load	move.l	(a0)+,d0
	beq.s	.loaded
	move.l	(a0)+,d1
	move.l	(a0)+,d2
	bsr	dsp_load
	bra.s	.load
.loaded						; its textures, and where their palettes are
	moveq	#1,d0
	bsr	dsp_send
	move.l	#TEXTAB,d0
	bsr	dsp_send
	move.l	game+D_TEXTURES,d2
	move.l	d2,d0
	add.l	d0,d0
	add.l	d2,d0
	bsr	dsp_send
	lea	game,a0
	add.l	game+D_WHERE,a0
.texture
	move.l	(a0)+,d0
	bsr	dsp_send
	move.l	(a0)+,d0
	bsr	dsp_send
	move.l	(a0)+,d0
	lsl.l	#8,d0
	bsr	dsp_send
	subq.l	#1,d2
	bne.s	.texture
	moveq	#0,d0
	rts
.dead	moveq	#1,d0
	rts

dsp_load				; d0 = command, d1 = address, d2 words at a0
	bsr.s	dsp_send
	move.l	d1,d0
	bsr.s	dsp_send
	move.l	d2,d0
	bsr.s	dsp_send
.word	SENDABLE
	move.l	(a0)+,HOST_DATA(a5)
	subq.l	#1,d2
	bne.s	.word
	rts
dsp_send				; d0, a5 = HOST
	SENDABLE
	move.l	d0,HOST_DATA(a5)
	rts
dsp_answer				; d0, or -1 after two seconds
	move.l	HZ200.w,d1
.wait	btst	#0,(a5)
	bne.s	.there
	move.l	HZ200.w,d0
	sub.l	d1,d0
	cmpi.l	#400,d0
	blo.s	.wait
	moveq	#-1,d0
	rts
.there	move.l	HOST_DATA(a5),d0
	andi.l	#$ffffff,d0
	rts

; -----------------------------------------------------------------------------
; Main loop
; -----------------------------------------------------------------------------
run
	lea	HOST.w,a5
	move.l	HZ200.w,d0
	move.l	d0,last_ticks
	move.l	d0,rate_ticks
	ifd	TEST
	bsr	open_shots
	bsr	time
	move.l	d0,start_time
	endc
	bsr	order
.picture
	ifd	TEST
	bsr	time
	move.l	d0,mark_time
	endc
	bsr	dsp_answer			; one is complete
	tst.l	d0
	bmi	.dead
	bsr	record_stop
	bsr	take
	ifd	TEST
	bsr	time
	sub.l	mark_time,d0
	add.l	d0,wait_time
	move.l	pictures,d0
	addq.l	#1,d0
	cmp.l	config_count,d0
	bhs.s	.no_order
	endc
	bsr	order				; the DSP makes the next one
.no_order
	ifd	TEST
	bsr	blank_page
	bsr	time
	move.l	d0,mark_time
	endc
	tst.b	draw_bad
	bne.s	.skip
	move.l	draw_code,a0
	; Empty both caches, and have the data cache on for this: all that the code
	; reads as data are the palettes, and those of four levels fit it at once.
	movec	cacr,d0
	ori.w	#$0908,d0
	movec	d0,cacr
	move.l	sp,old_sp
	move.l	palettes,sp
	jsr	2(a0)				; the first unit is padding
	move.l	old_sp,sp
	movec	cacr,d0
	bclr	#8,d0
	movec	d0,cacr
	lea	HOST.w,a5
.skip
	ifd	TEST
	bsr	time
	sub.l	mark_time,d0
	add.l	d0,code_time
	move.l	d0,picture_code
	bsr	keep_page
	bsr	time				; as if a game had to think
	move.l	d0,d2
.busy	bsr	time
	sub.l	d2,d0
	cmp.l	config_busy,d0
	blt.s	.busy
	else
	bsr	show_state
	endc
.blank	move.l	BLANKS.w,d0			; the page before the last one has
	cmp.l	flip_blank,d0			; to be off the screen
	beq.s	.blank
	move.l	d0,flip_blank
	move.l	draw_page,d0
	bsr	video_base
	ifd	TEST
	bsr	time
	sub.l	start_time,d0
	move.l	d0,all_time
	move.l	pictures,d1
	lsl.l	#2,d1
	lea	times,a0
	add.l	d1,a0
	move.l	d0,(a0)
	move.l	picture_code,4*MAX_TEST(a0)
	move.l	picture_units,2*4*MAX_TEST(a0)
	addq.l	#1,pictures
	move.l	pictures,d0
	cmp.l	config_count,d0
	blo	.picture
	bra	close_shots
	else
	addq.l	#1,pictures
	tst.b	leave
	beq	.picture
	bsr	dsp_answer
	bra	record_stop
	endc
.dead	st	dead
	bra	record_stop

; Have the DSP make a picture for the next page, into the other buffer.
order
	bsr	motion
	moveq	#0,d0
	move.w	order_page,d0
	addq.w	#1,d0
	cmpi.w	#PAGES,d0
	blo.s	.page
	moveq	#0,d0
.page	move.w	d0,order_page
	mulu.l	#PAGE_BYTES,d0
	add.l	page_base,d0
	move.l	d0,order_base
	move.l	#code_memory,d1
	not.b	order_half
	beq.s	.first
	add.l	#CODE_BYTES,d1
.first	move.l	d1,order_code
	moveq	#3,d0				; PICTURE
	ifd	TEST
	btst	#1,config_flags+3
	beq.s	.real
	moveq	#4,d0				; IDLE: only think about it
	bra.s	.command
.real
	endc
	bsr	record_start
	moveq	#3,d0
.command
	bsr	dsp_send
	lea	eye,a0
	moveq	#3-1,d2
.eye	move.l	(a0)+,d0
	bsr	dsp_send
	dbra	d2,.eye
	; as fractions; the view is 256 pixels by 200 at the scale of 240 rows, and
	; its pixels are not square: right and forward by .625, up by 1
	lea	ship_mat,a0
	move.w	#320,d1
	bsr.s	.row
	move.w	#512,d1
	bsr.s	.row
	move.w	#320,d1
	bsr.s	.row
	moveq	#0,d0
	move.w	ship_cell,d0
	bsr	dsp_send
	move.l	order_base,d0
	bra	dsp_send
.row	moveq	#3-1,d2
.word	move.w	(a0)+,d0
	muls.w	d1,d0
	cmpi.l	#$7fffff,d0
	ble.s	.fits
	move.l	#$7fffff,d0
.fits	bsr	dsp_send
	dbra	d2,.word
	rts

; What the DSP has sent becomes what is drawn.  d0 = units it has sent, up to and
; with the rts.  If one was lost, the rts is not where it has to be, and the code
; would do anything but draw.  If the DSP's ring had run dry, it would have gone
; round once more, 1024 units: far more than the FLUSH nops (and one that the
; transmitter may still take before it is switched off).
take
	move.l	order_code,a0
	move.l	a0,draw_code
	move.l	order_base,draw_page
	move.w	order_page,draw_index
	add.l	d0,units
	st	draw_bad
	ifd	TEST
	move.l	d0,picture_units
	btst	#1,config_flags+3
	bne.s	.idle
	endc
	moveq	#0,d1
	move.b	$ffff8909.w,d1
	swap	d1
	move.b	$ffff890b.w,d1
	lsl.w	#8,d1
	move.b	$ffff890d.w,d1
	sub.l	a0,d1
	lsr.l	#1,d1				; units in memory
	sub.l	d0,d1
	cmpi.l	#2*FLUSH,d1
	bhi.s	.bad
	cmpi.w	#$4e75,-2(a0,d0.l*2)
	bne.s	.bad
	cmpi.l	#$4e714e71,(a0,d0.l*2)
	bne.s	.bad
	sf	draw_bad
.idle	rts
.bad	addq.l	#1,errors
	move.l	pictures,bad_picture
	move.l	d0,bad_units
	move.l	d1,bad_flush
	rts

; -----------------------------------------------------------------------------
; Where the ship is
; -----------------------------------------------------------------------------
motion
	ifd	TEST
	btst	#2,config_flags+3
	bne.s	robot
	move.l	step,d0
	addq.l	#1,step
	mulu.l	config_step,d0
	add.l	config_first,d0
	lea	game,a0
	add.l	game+D_TEST,a0
	bra	from_place

; From a place of the list on, somebody plays with the keys.  Where the ship gets
; to is kept for run.py.
robot
	move.l	step,d0
	addq.l	#1,step
	tst.l	d0
	bne.s	.fly
	move.l	config_first,d0
	move.l	d0,chance
	lea	game,a0
	add.l	game+D_TEST,a0
	bsr	from_place
	bra.s	.note
.fly	andi.w	#3,d0				; other keys every fourth picture
	bne.s	.same
	lea	keys,a0
	lea	robot_keys,a1
	move.l	chance,d1
	mulu.l	#1664525,d1
	addi.l	#1013904223,d1
	move.l	d1,chance
	moveq	#8-1,d2
.key	moveq	#0,d0
	move.b	(a1)+,d0
	add.l	d1,d1				; each is down one time in four,
	scs	d3
	add.l	d1,d1
	scs	d4
	and.b	d4,d3
	move.b	d3,(a0,d0.w)
	dbra	d2,.key
	tst.b	chance
	bmi.s	.same
	st	keys+KEY_A			; but it goes forward most of the time
.same	moveq	#7,d0
	bsr	fly
.note	move.l	step,d0
	subq.l	#1,d0
	lsl.l	#5,d0
	lea	robot_log,a1
	add.l	d0,a1
	lea	eye,a0
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.w	ship_cell,(a1)+
	lea	ship_mat,a0
	moveq	#9-1,d0
.word	move.w	(a0)+,(a1)+
	dbra	d0,.word
	rts
	else
	move.l	HZ200.w,d0
	move.l	d0,d1
	sub.l	last_ticks,d0
	lsr.l	#2,d0				; steps of 1/50 s
	move.l	d0,d2
	lsl.l	#2,d2
	add.l	d2,last_ticks
	cmpi.l	#STEPS,d0
	bls.s	.few
	moveq	#STEPS,d0
.few	tst.b	stopped
	beq.s	.go
	moveq	#0,d0
.go	lea	keys,a0
	move.b	KEY_UP(a0),d1
	or.b	KEY_DOWN(a0),d1
	or.b	KEY_LEFT(a0),d1
	or.b	KEY_RIGHT(a0),d1
	or.b	KEY_A(a0),d1
	or.b	KEY_Z(a0),d1
	or.b	KEY_Q(a0),d1
	or.b	KEY_E(a0),d1
	beq.s	.no_hand
	tst.b	by_hand
	bne.s	.no_hand
	st	by_hand
	addq.w	#1,state
	clr.l	ship_speed
	clr.l	ship_speed+4
	clr.l	ship_speed+8
	clr.l	rates
	clr.w	rates+4
.no_hand
	tst.b	give_back
	beq.s	.hand
	sf	give_back
	tst.b	by_hand
	beq.s	.hand
	sf	by_hand
	addq.w	#1,state
	bsr	nearest_place
.hand	tst.b	by_hand
	bne	fly
	add.l	tour_at,d0
	cmp.l	game+D_TOUR_N,d0
	blo.s	.on
	moveq	#0,d0				; from the start again
.on	move.l	d0,tour_at
	lea	game,a0
	add.l	game+D_TOUR,a0
	endc

from_place				; number d0 of those at a0
	lsl.l	#5,d0
	add.l	d0,a0
	lea	eye,a1
	lea	ship_pos,a2
	moveq	#3-1,d1
.axis	move.l	(a0)+,d0
	move.l	d0,(a1)+
	lsl.l	#8,d0
	move.l	d0,(a2)+
	dbra	d1,.axis
	move.w	(a0)+,ship_cell
	lea	ship_mat,a1
	moveq	#9-1,d1
.word	move.w	(a0)+,(a1)+
	dbra	d1,.word
	rts

	ifnd	TEST
nearest_place				; tour_at = where the tour comes closest
	movem.l	d0-d7/a2,-(sp)
	lea	game,a0
	add.l	game+D_TOUR,a0
	movem.l	ship_pos,d0-d2
	asr.l	#8,d0
	asr.l	#8,d1
	asr.l	#8,d2
	moveq	#0,d6
	move.l	#$7fffffff,d5
.place	move.l	(a0),d3				; the sum of the three distances does
	sub.l	d0,d3
	bpl.s	.x
	neg.l	d3
.x	move.l	4(a0),d4
	sub.l	d1,d4
	bpl.s	.y
	neg.l	d4
.y	add.l	d4,d3
	move.l	8(a0),d4
	sub.l	d2,d4
	bpl.s	.z
	neg.l	d4
.z	add.l	d4,d3
	cmp.l	d5,d3
	bhs.s	.farther
	move.l	d3,d5
	move.l	d6,tour_at
.farther
	lea	PLACE(a0),a0
	addq.l	#1,d6
	cmp.l	game+D_TOUR_N,d6
	blo.s	.place
	movem.l	(sp)+,d0-d7/a2
	rts
	endc

; d0 steps by the keys
fly
	movem.l	d2-d7/a2-a5,-(sp)
	tst.l	d0
	beq	.there
	move.w	d0,d7
	subq.w	#1,d7
.step	move.w	d7,-(sp)
	lea	keys,a5
	lea	rates,a4
	moveq	#KEY_RIGHT,d0			; yaw
	moveq	#KEY_LEFT,d1
	move.w	#TURN,d2
	bsr	.rate
	lea	mat_f,a0
	lea	mat_r,a1
	bsr	turn
	moveq	#KEY_DOWN,d0			; pitch, as with a stick
	moveq	#KEY_UP,d1
	move.w	#TURN,d2
	bsr	.rate
	lea	mat_f,a0
	lea	mat_u,a1
	bsr	turn
	moveq	#KEY_E,d0			; roll
	moveq	#KEY_Q,d1
	move.w	#ROLL,d2
	bsr	.rate
	lea	mat_u,a0
	lea	mat_r,a1
	bsr	turn

	moveq	#0,d2				; thrust
	tst.b	KEY_A(a5)
	beq.s	.not_a
	moveq	#THRUST,d2
.not_a	tst.b	KEY_Z(a5)
	beq.s	.not_z
	subi.w	#THRUST*3/4,d2
.not_z	lea	mat_f,a0
	lea	ship_speed,a1
	lea	ship_pos,a2
	moveq	#3-1,d1
.axis	move.w	(a0)+,d0
	muls.w	d2,d0
	sub.l	(a1),d0
	asr.l	#4,d0				; there in a third of a second
	add.l	(a1),d0
	move.l	d0,(a1)+
	add.l	d0,(a2)+
	dbra	d1,.axis
	bsr	touch
	move.w	(sp)+,d7
	dbra	d7,.step
	bsr	square
.there
	; the eye, not right in a way out: seen edge on, it would lead nowhere
	lea	ship_pos,a0
	lea	eye,a1
	moveq	#3-1,d1
.eye	move.l	(a0)+,d0
	asr.l	#8,d0
	move.l	d0,(a1)+
	dbra	d1,.eye
	bsr	locate
	bra.s	.next_way
.way	PLANE	a3
	bmi.s	.clear
	move.l	12(a3),d4
	sub.l	d3,d4
	ble.s	.clear
	moveq	#14,d3
	asr.l	d3,d4				; so much is missing
	lea	eye,a1
	moveq	#12,d5
	rept	3
	move.w	(a3)+,d3
	muls.w	d4,d3
	asr.l	d5,d3
	add.l	d3,(a1)+
	endr
	subq.l	#6,a3
.clear	lea	WAY(a3),a3
.next_way
	dbra	d6,.way
	movem.l	(sp)+,d2-d7/a2-a5
	rts

.rate	moveq	#0,d3				; keys d0 (+) and d1 (-), full d2
	tst.b	(a5,d0.w)
	beq.s	.not_more
	add.w	d2,d3
.not_more
	tst.b	(a5,d1.w)
	beq.s	.not_less
	sub.w	d2,d3
.not_less
	move.w	(a4),d0
	sub.w	d0,d3
	bpl.s	.up
	subq.w	#7,d3				; so that it comes to rest
.up	asr.w	#3,d3
	add.w	d3,d0
	move.w	d0,(a4)+
	rts

turn					; (a0) goes to (a1) by the angle d0, 1 = 16384
	moveq	#14,d5
	moveq	#3-1,d1
.axis	move.w	(a0),d2
	move.w	(a1),d3
	move.w	d3,d4
	muls.w	d0,d4
	asr.l	d5,d4
	add.w	d2,d4
	move.w	d4,(a0)+
	muls.w	d0,d2
	asr.l	d5,d2
	sub.w	d2,d3
	move.w	d3,(a1)+
	dbra	d1,.axis
	rts

square					; the axes at right angles, their length 1
	lea	mat_f,a0
	bsr.s	unit
	lea	mat_u,a0
	lea	mat_f,a1
	lea	mat_r,a2
	bsr.s	cross
	lea	mat_r,a0
	bsr.s	unit
	lea	mat_f,a0
	lea	mat_r,a1
	lea	mat_u,a2
cross					; (a2) = (a0) x (a1)
	moveq	#14,d5
	movem.w	(a0),d0-d2
	move.w	d1,d3
	muls.w	4(a1),d3
	move.w	d2,d4
	muls.w	2(a1),d4
	sub.l	d4,d3
	asr.l	d5,d3
	move.w	d3,(a2)
	move.w	d2,d3
	muls.w	(a1),d3
	move.w	d0,d4
	muls.w	4(a1),d4
	sub.l	d4,d3
	asr.l	d5,d3
	move.w	d3,2(a2)
	muls.w	2(a1),d0
	muls.w	(a1),d1
	sub.l	d1,d0
	asr.l	d5,d0
	move.w	d0,4(a2)
	rts
unit					; (a0) is almost 1 long: by (3 - its square) / 2
	movem.w	(a0),d0-d2
	muls.w	d0,d0
	muls.w	d1,d1
	muls.w	d2,d2
	add.l	d1,d0
	add.l	d2,d0
	moveq	#15,d1
	asr.l	d1,d0
	neg.w	d0
	addi.w	#24576,d0
	moveq	#14,d1
	moveq	#3-1,d2
.axis	move.w	(a0),d3
	muls.w	d0,d3
	asr.l	d1,d3
	cmpi.l	#16384,d3
	ble.s	.fits
	move.w	#16384,d3
.fits	move.w	d3,(a0)+
	dbra	d2,.axis
	rts

; a2 = the ship's cell, d0-d2 = its place there in 1/256 unit, a3 = the d6 ways out
locate
	lea	game,a2
	add.l	game+D_CELLS,a2
	moveq	#0,d0
	move.w	ship_cell,d0
	move.l	(a2,d0.l*4),d0
	lea	game,a2
	add.l	d0,a2
	move.l	a2,a3
	moveq	#10,d5
	movem.l	ship_pos,d0-d2
	move.l	(a3)+,d3
	lsl.l	#8,d3
	sub.l	d3,d0
	asr.l	d5,d0
	move.l	(a3)+,d3
	lsl.l	#8,d3
	sub.l	d3,d1
	asr.l	d5,d1
	move.l	(a3)+,d3
	lsl.l	#8,d3
	sub.l	d3,d2
	asr.l	d5,d2
	move.w	(a3),d6
	addq.l	#4,a3
	rts

; Into the next cell if the ship has left this one, and away from the walls
touch
	moveq	#4-1,d7
.cell	bsr.s	locate
	bra.s	.next_way
.way	PLANE	a3
	bpl.s	.inside
	move.w	6(a3),ship_cell
	dbra	d7,.cell
	bra.s	.settled
.inside	lea	WAY(a3),a3
.next_way
	dbra	d6,.way
.settled
	bsr	locate
	lsl.w	#4,d6				; behind the ways, WAY bytes each
	add.w	d6,a3
	move.w	14(a2),d6			; walls
	bra	.next_wall
.wall	PLANE	a3
	move.w	6(a3),d5
	cmpi.l	#RADIUS<<14,d3
	bge	.away
	tst.l	d3
	bpl.s	.near
	btst	#8,d5				; behind a neighbour's wall is no matter
	beq	.away
	cmpi.l	#-(RADIUS<<14),d3
	ble	.away
.near	move.l	d3,d7
	suba.l	a0,a0				; the edge that it is farthest beyond
	suba.l	a1,a1
	lea	12(a3),a4
	andi.w	#$ff,d5
	subq.w	#1,d5
.edge	PLANE	a4
	cmp.l	a1,d3
	bge.s	.within
	move.l	d3,a1
	move.l	a4,a0
.within	lea	12(a4),a4
	dbra	d5,.edge
	moveq	#14,d5
	asr.l	d5,d7				; 1/256 unit before the wall
	lea	push,a2
	move.l	a0,d3
	bne.s	.beyond
	move.l	(a3),(a2)			; the wall itself
	move.w	4(a3),4(a2)
	move.w	#RADIUS,d5
	sub.w	d7,d5
	bra.s	.push
.beyond	move.l	a1,d3
	asr.l	d5,d3				; so far beyond the edge (< 0)
	cmpi.l	#-RADIUS,d3
	ble	.done
	tst.w	d7
	bmi	.done
	move.w	d3,d4
	muls.w	d4,d4
	move.w	d7,d5
	muls.w	d5,d5
	add.l	d5,d4
	cmpi.l	#RADIUS*RADIUS,d4
	bhs	.done
	; d5 = root of d4
	movem.l	d0-d1,-(sp)
	moveq	#0,d5
	move.w	#512,d0
.bit	add.w	d0,d5
	move.w	d5,d1
	mulu.w	d1,d1
	cmp.l	d4,d1
	bls.s	.keep
	sub.w	d0,d5
.keep	lsr.w	#1,d0
	bne.s	.bit
	tst.w	d5
	beq	.on_it
	rept	3
	move.w	(a3)+,d0			; from the edge to the ship
	muls.w	d7,d0
	move.w	(a0)+,d1
	muls.w	d3,d1
	add.l	d1,d0
	divs.w	d5,d0
	move.w	d0,(a2)+
	endr
	subq.l	#6,a2
	movem.l	(sp)+,d0-d1
	neg.w	d5
	addi.w	#RADIUS,d5
.push						; d5 along (a2)
	lea	ship_pos,a0
	move.w	(a2),d3
	muls.w	d5,d3
	move.l	d3,d4
	asr.l	#4,d4
	add.l	d4,(a0)+
	moveq	#14,d7
	asr.l	d7,d3
	add.w	d3,d0
	move.w	2(a2),d3
	muls.w	d5,d3
	move.l	d3,d4
	asr.l	#4,d4
	add.l	d4,(a0)+
	asr.l	d7,d3
	add.w	d3,d1
	move.w	4(a2),d3
	muls.w	d5,d3
	move.l	d3,d4
	asr.l	#4,d4
	add.l	d4,(a0)+
	asr.l	d7,d3
	add.w	d3,d2
	lea	ship_speed,a0			; and no speed into the wall
	moveq	#0,d5
	rept	3
	move.l	(a0)+,d3
	asr.l	#8,d3
	muls.w	(a2)+,d3
	add.l	d3,d5
	endr
	asr.l	d7,d5
	bpl.s	.done
	subq.l	#6,a2
	lea	ship_speed,a0
	rept	3
	move.w	(a2)+,d3
	muls.w	d5,d3
	asr.l	#6,d3
	sub.l	d3,(a0)+
	endr
.done	move.l	a4,a3
	bra.s	.next_wall
.on_it	movem.l	(sp)+,d0-d1
	bra.s	.done
.away	andi.w	#$ff,d5
	addq.w	#1,d5
	mulu.w	#12,d5
	add.l	d5,a3
.next_wall
	dbra	d6,.wall
	rts

; -----------------------------------------------------------------------------
; Record DMA.  Only the record half of the sound registers is touched.
; -----------------------------------------------------------------------------
record_start				; d1 = buffer
	move.b	$ffff8901.w,d0
	andi.b	#$8f,d0
	ori.b	#$80,d0				; select the record registers
	move.b	d0,$ffff8901.w
	move.l	d1,d2
	add.l	#CODE_BYTES,d2
	swap	d1
	move.b	d1,$ffff8903.w
	swap	d1
	move.w	d1,-(sp)
	move.b	(sp)+,$ffff8905.w
	move.b	d1,$ffff8907.w
	swap	d2
	move.b	d2,$ffff890f.w
	swap	d2
	move.w	d2,-(sp)
	move.b	(sp)+,$ffff8911.w
	move.b	d2,$ffff8913.w
	ori.b	#$10,d0
	move.b	d0,$ffff8901.w
	rts

record_stop				; keeps d0
	andi.b	#$8f,$ffff8901.w
	rts

; -----------------------------------------------------------------------------
; The lines below the view
; -----------------------------------------------------------------------------
write_help				; on all pages
	move.l	page_base,a6
	moveq	#PAGES-1,d7
.page	lea	text_help,a0
	lea	VIEW*LINE_BYTES+4*LINE_BYTES+4(a6),a1
	move.w	#$8410,d2
	moveq	#4-1,d6
.line	move.l	a1,-(sp)
	bsr	write
	move.l	(sp)+,a1
	lea	9*LINE_BYTES(a1),a1
	dbra	d6,.line
	add.l	#PAGE_BYTES,a6
	dbra	d7,.page
	rts

	ifnd	TEST
; Pictures a second over the last second, who flies, and the pictures that were not
; drawn because a unit was lost, if there are any.  Only when it has changed.
show_state
	addq.l	#1,rate_pictures
	move.l	HZ200.w,d0
	move.l	d0,d1
	sub.l	rate_ticks,d0
	cmpi.l	#200,d0
	blo.s	.old
	move.l	d1,rate_ticks
	move.l	rate_pictures,d1
	clr.l	rate_pictures
	mulu.l	#2000,d1			; tenths
	divu.l	d0,d1
	cmp.w	rate,d1
	beq.s	.old
	move.w	d1,rate
	addq.w	#1,state
.old	lea	page_state,a0
	move.w	draw_index,d0
	lea	(a0,d0.w*2),a0
	move.w	state,d0
	cmp.w	(a0),d0
	beq	.shown
	move.w	d0,(a0)
	lea	line_rate,a0
	moveq	#0,d0
	move.w	rate,d0
	bsr.s	.digits
	move.b	2(a0),3(a0)			; 12.3
	move.b	#".",2(a0)
	cmpi.b	#"0",(a0)
	bne.s	.tens
	move.b	#" ",(a0)
.tens
	lea	line_errors,a0
	move.l	errors,d0
	beq.s	.good
	bsr.s	.digits
.good	move.l	draw_page,a1
	lea	VIEW*LINE_BYTES+4*LINE_BYTES+4+30*12(a1),a1
	lea	line_rate,a0
	move.w	#$ffff,d2
	bsr	write
	move.l	draw_page,a1
	lea	VIEW*LINE_BYTES+13*LINE_BYTES+4+30*12(a1),a1
	lea	text_auto,a0
	tst.b	by_hand
	beq.s	.auto
	lea	text_hand,a0
.auto	bsr	write
	move.l	draw_page,a1
	lea	VIEW*LINE_BYTES+22*LINE_BYTES+4+38*12(a1),a1
	lea	line_errors,a0
	bra	write
.shown	rts
.digits					; three of d0 to (a0)
	divu.w	#100,d0
	addi.b	#"0",d0
	move.b	d0,(a0)
	clr.w	d0
	swap	d0
	divu.w	#10,d0
	addi.b	#"0",d0
	move.b	d0,1(a0)
	swap	d0
	addi.b	#"0",d0
	move.b	d0,2(a0)
	rts
	endc

write					; the text at a0 to a1 in colour d2; a0 behind it
	moveq	#0,d0
	move.b	(a0)+,d0
	beq.s	.end
	lea	font_blank,a2
	cmpi.b	#" ",d0
	beq.s	.glyph
	lea	font_point,a2
	subi.w	#"0",d0
	bmi.s	.glyph
	cmpi.w	#10,d0
	blo.s	.digit
	subq.w	#"A"-"0"-10,d0
.digit	mulu.w	#7,d0
	lea	font,a2
	add.l	d0,a2
.glyph	moveq	#7-1,d1
.row	move.b	(a2)+,d3
	moveq	#6-1,d4
.dot	clr.w	d5
	btst	#4,d3
	beq.s	.dark
	move.w	d2,d5
.dark	move.w	d5,(a1)+
	add.b	d3,d3
	dbra	d4,.dot
	lea	LINE_BYTES-12(a1),a1
	dbra	d1,.row
	lea	-7*LINE_BYTES+12(a1),a1
	bra.s	write
.end	rts

; -----------------------------------------------------------------------------
; Video: 256x240 true colour with wide pixels, as in F030TREX's ps1_demo.s
; -----------------------------------------------------------------------------
video_open
	Physbase
	move.l	d0,old_physbase
	move.b	$ffff8260.w,old_shift
	move.w	$ffff8266.w,old_spshift
	move.w	$ffff820a.w,old_sync
	move.l	$ffff820e.w,old_width
	move.l	$ffff8264.w,old_scroll
	movem.l	$ffff8282.w,d0-d3
	movem.l	d0-d3,old_htiming
	movem.l	$ffff82a2.w,d0-d3
	movem.l	d0-d3,old_vtiming
	move.l	$ffff82c0.w,old_control
	move.l	$ffff9800.w,old_border
	clr.l	$ffff9800.w			; black border
	move.l	page_base,d0
	bsr	video_base
	cmpi.w	#2,monitor
	beq.s	.vga
	; RGB/TV, 50 Hz, 25.175 MHz / 4 per pixel; lines $4f..$22f
	move.l	#$00c70076,$ffff8282.w
	move.l	#$003f001e,$ffff8286.w
	move.l	#$007600ab,$ffff828a.w
	move.l	#$0271022f,$ffff82a2.w
	move.l	#$004f004f,$ffff82a6.w
	move.l	#$022f026b,$ffff82aa.w
	move.w	#$200,$ffff820a.w
	move.w	#$185,$ffff82c0.w
	moveq	#0,d0
	bra.s	.common
.vga	; 60 Hz, 32 MHz / 2 per pixel, every line shown twice
	move.l	#$00fc00a9,$ffff8282.w
	move.l	#$002502f3,$ffff8286.w
	move.l	#$00a800c0,$ffff828a.w
	move.l	#$041903ff,$ffff82a2.w
	move.l	#$003f003f,$ffff82a6.w
	move.l	#$03ff0415,$ffff82aa.w
	move.w	#$200,$ffff820a.w
	move.w	#$182,$ffff82c0.w
	moveq	#5,d0
.common	clr.w	$ffff8266.w
	move.w	#$100,$ffff8266.w
	move.w	d0,$ffff82c2.w
	move.w	#WIDTH,$ffff8210.w
	clr.w	$ffff820e.w
	rts

video_close
	move.l	old_border,$ffff9800.w
	movem.l	old_htiming,d0-d3
	movem.l	d0-d3,$ffff8282.w
	movem.l	old_vtiming,d0-d3
	movem.l	d0-d3,$ffff82a2.w
	move.l	old_control,$ffff82c0.w
	move.l	old_scroll,$ffff8264.w
	move.l	old_width,$ffff820e.w
	clr.w	$ffff8266.w
	move.w	old_spshift,$ffff8266.w
	move.b	old_shift,$ffff8260.w
	move.w	old_sync,$ffff820a.w
	move.l	old_physbase,d0
video_base				; d0 = address; the low byte goes last
	swap	d0
	move.b	d0,$ffff8201.w
	swap	d0
	move.w	d0,-(sp)
	move.b	(sp)+,$ffff8203.w
	move.b	d0,$ffff820d.w
	rts

; -----------------------------------------------------------------------------
; Keyboard: TOS's scan code vector lies before the table Kbdvbase returns
; -----------------------------------------------------------------------------
keys_open
	move.w	#34,-(sp)			; Kbdvbase
	trap	#14
	addq.l	#2,sp
	move.l	d0,a0
	move.l	-(a0),old_keys
	move.l	a0,key_vector
	move.l	#key_event,(a0)
	rts
keys_close
	move.l	key_vector,a0
	move.l	old_keys,(a0)
	rts
key_event				; d0.b = scan code, bit 7 = released
	movem.l	d0/a0,-(sp)
	lea	keys,a0
	andi.w	#$ff,d0
	bclr	#7,d0
	bne.s	.up
	tst.b	(a0,d0.w)
	bne.s	.held
	st	(a0,d0.w)
	cmpi.b	#KEY_ESC,d0			; kept: a short press fits between two looks
	bne.s	.not_esc
	st	leave
.not_esc
	cmpi.b	#KEY_RETURN,d0
	bne.s	.not_return
	st	give_back
.not_return
	cmpi.b	#KEY_SPACE,d0
	bne.s	.held
	not.b	stopped
.held	movem.l	(sp)+,d0/a0
	rts
.up	sf	(a0,d0.w)
	movem.l	(sp)+,d0/a0
	rts

	ifd	TEST
; -----------------------------------------------------------------------------
; What run.py wants to know.  Times in 1/38400 s, as the benchmark's.
; -----------------------------------------------------------------------------
MAX_TEST	equ	1024
time
	move.l	HZ200.w,d0
	moveq	#0,d1
	move.b	TCDR.w,d1			; 192 to 1
	cmpi.b	#190,d1				; just started again: HZ200 may be behind
	bhi.s	time
	cmp.l	HZ200.w,d0
	bne.s	time
	mulu.l	#192,d0
	addi.l	#192,d0
	sub.l	d1,d0
	rts

blank_page				; pixels that nothing draws will show
	btst	#0,config_flags+3
	beq.s	.no
	move.l	draw_page,a0
	move.w	#VIEW*LINE_BYTES/4-1,d0
.fill	move.l	#$f81ff81f,(a0)+
	dbra	d0,.fill
.no	rts

open_shots
	btst	#0,config_flags+3
	beq.s	.no
	clr.w	-(sp)
	pea	text_shots
	move.w	#60,-(sp)			; Fcreate
	trap	#1
	addq.l	#8,sp
	move.w	d0,shots
	lea	HOST.w,a5
.no	rts
keep_page
	btst	#0,config_flags+3
	beq.s	.no
	move.l	draw_page,-(sp)
	move.l	#VIEW*LINE_BYTES,-(sp)
	move.w	shots,-(sp)
	move.w	#64,-(sp)			; Fwrite
	trap	#1
	lea	12(sp),sp
	lea	HOST.w,a5
.no	rts
close_shots
	btst	#0,config_flags+3
	beq.s	.no
	move.w	shots,-(sp)
	move.w	#62,-(sp)			; Fclose
	trap	#1
	addq.l	#4,sp
.no	rts

write_results
	clr.w	-(sp)
	pea	text_results
	move.w	#60,-(sp)
	trap	#1
	addq.l	#8,sp
	move.w	d0,d3
	bmi.s	.none
	pea	results
	move.l	#results_end-results,-(sp)
	move.w	d3,-(sp)
	move.w	#64,-(sp)
	trap	#1
	lea	12(sp),sp
	move.w	d3,-(sp)
	move.w	#62,-(sp)
	trap	#1
	addq.l	#4,sp
.none	rts
	endc

; -----------------------------------------------------------------------------
	data
	even
dsp_image	incbin	"flight_dsp.bin"
	even
text_file	dc.b	"FLIGHT.DAT",0
text_missing	dc.b	"FLIGHT.DAT is missing. It is made from your Descent CD:",13,10
		dc.b	"see the README.",13,10,0
text_machine	dc.b	"This demo needs an Atari Falcon030.",13,10,0
text_monitor	dc.b	"This demo needs a colour monitor.",13,10,0
text_locked	dc.b	"The DSP is in use by another program.",13,10,0
text_dsp	dc.b	"The DSP did not start.",13,10,0
text_dma	dc.b	"The sound DMA is in use or has no route from the DSP.",13,10,0
text_stopped	dc.b	"The DSP has stopped sending.",13,10,0
	ifd	TEST
text_config	dc.b	"TEST.CFG",0
text_results	dc.b	"TEST.RES",0
text_shots	dc.b	"SHOTS.BIN",0
robot_keys	dc.b	KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_Q,KEY_E,KEY_A,KEY_Z
	endc
text_help	dc.b	"DRAWN BY CODE FROM THE DSP",0
		dc.b	"ARROWS TURN  Q E ROLL",0
		dc.b	"A FORWARD  Z BACK  SPACE STOP",0
		dc.b	"RETURN AUTOMATIC  ESC END",0
	ifnd	TEST
line_rate	dc.b	"00.0 FPS",0
text_auto	dc.b	"AUTOMATIC",0
text_hand	dc.b	"YOU FLY  ",0
line_errors	dc.b	"   ",0
	endc
; 5x7: digits, letters
font	dc.b	$0e,$11,$13,$15,$19,$11,$0e, $04,$0c,$04,$04,$04,$04,$0e
	dc.b	$0e,$11,$01,$02,$04,$08,$1f, $1f,$02,$04,$02,$01,$11,$0e
	dc.b	$02,$06,$0a,$12,$1f,$02,$02, $1f,$10,$1e,$01,$01,$11,$0e
	dc.b	$06,$08,$10,$1e,$11,$11,$0e, $1f,$01,$02,$04,$08,$08,$08
	dc.b	$0e,$11,$11,$0e,$11,$11,$0e, $0e,$11,$11,$0f,$01,$02,$0c
	dc.b	$0e,$11,$11,$1f,$11,$11,$11, $1e,$11,$11,$1e,$11,$11,$1e	; A
	dc.b	$0e,$11,$10,$10,$10,$11,$0e, $1e,$11,$11,$11,$11,$11,$1e
	dc.b	$1f,$10,$10,$1e,$10,$10,$1f, $1f,$10,$10,$1e,$10,$10,$10
	dc.b	$0e,$11,$10,$17,$11,$11,$0e, $11,$11,$11,$1f,$11,$11,$11
	dc.b	$0e,$04,$04,$04,$04,$04,$0e, $07,$02,$02,$02,$02,$12,$0c
	dc.b	$11,$12,$14,$18,$14,$12,$11, $10,$10,$10,$10,$10,$10,$1f
	dc.b	$11,$1b,$15,$15,$11,$11,$11, $11,$19,$15,$13,$11,$11,$11
	dc.b	$0e,$11,$11,$11,$11,$11,$0e, $1e,$11,$11,$1e,$10,$10,$10
	dc.b	$0e,$11,$11,$11,$15,$12,$0d, $1e,$11,$11,$1e,$14,$12,$11
	dc.b	$0f,$10,$10,$0e,$01,$01,$1e, $1f,$04,$04,$04,$04,$04,$04
	dc.b	$11,$11,$11,$11,$11,$11,$0e, $11,$11,$11,$11,$11,$0a,$04
	dc.b	$11,$11,$11,$15,$15,$1b,$11, $11,$11,$0a,$04,$0a,$11,$11
	dc.b	$11,$11,$0a,$04,$04,$04,$04, $1f,$01,$02,$04,$08,$10,$1f
font_blank	dc.b	0,0,0,0,0,0,0
font_point	dc.b	0,0,0,0,0,$0c,$0c
	even

	bss
	even
old_ssp		ds.l	1
old_cache	ds.l	1
message		ds.l	1
old_physbase	ds.l	1
old_width	ds.l	1
old_scroll	ds.l	1
old_control	ds.l	1
old_border	ds.l	1
old_htiming	ds.l	4
old_vtiming	ds.l	4
old_spshift	ds.w	1
old_sync	ds.w	1
old_shift	ds.w	1
monitor		ds.w	1
old_keys	ds.l	1
key_vector	ds.l	1
keys		ds.b	128
stopped		ds.b	1
leave		ds.b	1
give_back	ds.b	1
by_hand		ds.b	1
dead		ds.b	1
draw_bad	ds.b	1
order_half	ds.b	1
	even
palettes	ds.l	1
old_sp		ds.l	1
page_base	ds.l	1
order_base	ds.l	1			; page and buffer the DSP works for
order_code	ds.l	1
order_page	ds.w	1
draw_page	ds.l	1			; and the 68030
draw_code	ds.l	1
draw_index	ds.w	1
flip_blank	ds.l	1
last_ticks	ds.l	1
rate_ticks	ds.l	1
rate_pictures	ds.l	1
rate		ds.w	1
state		ds.w	1			; counts what the status lines show
page_state	ds.w	PAGES
tour_at		ds.l	1
eye		ds.l	3			; 1/1024 unit
ship_pos	ds.l	3			; 1/262144 unit
ship_speed	ds.l	3			; the same a step
rates		ds.w	3			; yaw, pitch, roll a step
ship_mat
mat_r		ds.w	3			; right, up, forward; 1 = 16384
mat_u		ds.w	3
mat_f		ds.w	3
ship_cell	ds.w	1
push		ds.w	3
	ifd	TEST
step		ds.l	1
start_time	ds.l	1
mark_time	ds.l	1
picture_code	ds.l	1
picture_units	ds.l	1
shots		ds.w	1
chance		ds.l	1
config						; TEST.CFG
config_first	ds.l	1
config_count	ds.l	1
config_step	ds.l	1
config_flags	ds.l	1			; 1 keep the pictures, 2 the DSP alone, 4 robot
config_busy	ds.l	1			; time that a game would take
config_end
	endc
results						; TEST.RES
pictures	ds.l	1
errors		ds.l	1
units		ds.l	1
bad_picture	ds.l	1			; the last one that was not drawn,
bad_units	ds.l	1			; what the DSP says it has sent, and
bad_flush	ds.l	1			; what the DMA has got beyond it
	ifd	TEST
all_time	ds.l	1
code_time	ds.l	1
wait_time	ds.l	1
times		ds.l	3*MAX_TEST		; when shown, drawing, units
robot_log	ds.b	PLACE*MAX_TEST
	endc
results_end
	cnop	0,4
game		ds.b	DATA_BYTES
code_memory	ds.b	2*CODE_BYTES
page_memory	ds.b	PAGES*PAGE_BYTES+256
