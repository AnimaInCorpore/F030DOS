; -----------------------------------------------------------------------------
; Magic Carpet's landscape on a Falcon030: the DSP finds the pixels, the 68030 draws them
;
; For each picture the 68030 sends the DSP the eye and the 840 corners around it, fills
; the sky, and draws what comes back over the SSI and the sound DMA's record channel:
; commands and pairs of colours (dsp.asm has the format).  The DSP works one picture ahead.
; The machine's parts are the Descent flight demo's (../../descent/flight/flight.s), the
; drawing loops follow F030TREX's torus demo (TORUS_STREAM=pairs).
;
; Everything of the game is in LAND.DAT, which data.py makes from the player's CD.
;
; DOS: N/A - platform replacement; what it draws is in ../analysis/landscape.md, and in
; ../src/things.s what stands on it
;
; The carpet flies as the original's does (../src/flight.s), with its controls: the mouse steers,
; Up and Down fly on and back, Left and Right to the side.  W A S D steer without a mouse.
; Return shows a flight along a made way and gives the carpet back.  Space stops, Esc leaves.
; TEST: the pictures that TEST.CFG says, timed, for run.py
; -----------------------------------------------------------------------------
	include	"src/xbios.s"
	include	"land_dsp.i"

	xref	ssi_dma_claim
	xref	ssi_dma_release

WIDTH		equ	256
HEIGHT		equ	240
VIEW		equ	200			; rows of the 3D view
LINE_BYTES	equ	WIDTH*2
PAGE_BYTES	equ	LINE_BYTES*HEIGHT
PAGES		equ	3
CODE_BYTES	equ	160*1024		; two of them
DATA_BYTES	equ	960*1024		; LAND.DAT at most
PALETTES	equ	32			; each has 64 light rows of 256 pairs, a long each
PAIRS		equ	16			; the longest piece
FLUSH		equ	33			; as in dsp.asm

; LAND.DAT
D_LOADS		equ	4
D_PALETTES	equ	8			; 16 colours a light row, 64 rows each
D_PALETTES_N	equ	12
D_MAP		equ	20			; 256 x 256 corners, 24 bits each
D_FLIGHT	equ	24
D_FLIGHT_N	equ	28
D_SKY		equ	32			; colour of the sky, twice
D_EYES		equ	36			; the flight's places, as at eye:
D_SINE		equ	40			; 2048 a circle and a quarter more, 65536 = 1
D_ARCTANGENT	equ	48			; 257 words
D_START		equ	52			; the player's place: words x, y, z, direction
D_PLACES_N	equ	56			; all places; the flight's come first
D_THINGS	equ	60			; ../src/things.s: T_...
D_FIRST		equ	64			; cells that have some: words yyxx, thing
D_FIRST_N	equ	68
D_KINDS		equ	72			; K_...
D_PICTURES	equ	76			; a place for each: words width, height, a row: bytes from, to, pixels
D_LIGHT		equ	80			; 33 rows of 256 colours
D_WAYS		equ	84			; types of ground without shadows, pictures for a direction
D_SMALL		equ	88			; pictures of far trees, for thing_small
D_QUADS		equ	44			; what depends on the quadrant, Q_SIZE bytes each:
Q_FIRST		equ	0			; the far row's first corner from the eye's, x, y,
Q_COLUMN	equ	8			; P_COLUMN, P_ROW,
Q_CORNER	equ	16			; the corner that has the cell's tile,
Q_ALONG		equ	20			; whether a row runs along y,
Q_WAVES		equ	24			; the ways the waves go: columns, rows,
Q_THINGS	equ	32			; from a corner to the cell whose things are drawn there,
						; bytes x, y, and the same from the cell that is drawn,
Q_SIDE		equ	36			; and which way the cells and the rows go, words
Q_AHEAD		equ	38
Q_SIZE		equ	48
P_WAVES		equ	15*4			; a picture: 15 numbers, 61 waves,
P_START		equ	P_WAVES+61*4		; the far row's first corner,
P_COLUMN	equ	P_START+4		; steps x, y to the next one,
P_ROW		equ	P_COLUMN+4		; and from a row's end to the next row
PICTURE		equ	P_ROW+4

HOST		equ	$ffffa202		; status; data long at HOST+2
HOST_DATA	equ	2
HZ200		equ	$4ba
TCDR		equ	$fffffa23
BLANKS		equ	$466
KEY_ESC		equ	$01
KEY_W		equ	$11
KEY_RETURN	equ	$1c
KEY_A		equ	$1e
KEY_S		equ	$1f
KEY_D		equ	$20
KEY_SPACE	equ	$39
KEY_UP		equ	$48
KEY_LEFT	equ	$4b
KEY_RIGHT	equ	$4d
KEY_DOWN	equ	$50

TICK		equ	10			; of the game, in 1/200 s.  The original has one a picture,
LATE		equ	5			; at whatever rate.  Never more than so many at once
MOUSE_WIDE	equ	640			; its place, as the original's driver counts
MOUSE_HIGH	equ	400
KEY_ASIDE	equ	200			; W A S D: so far from the middle
KEY_ALONG	equ	110
EYE_HIGHEST	equ	8190			; as far as the DSP's numbers go
PLACE		equ	7*4			; of a place in the flight, as at eye:

SENDABLE macro				; room for one word
.s\@	btst	#1,(a5)
	beq.s	.s\@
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
	bsr	make_pairs
	move.l	game,a0
	move.l	a0,d0
	add.l	D_MAP(a0),d0
	move.l	d0,world+W_MAP
	bsr	things_open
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
	bsr	video_open
	move.w	#MOUSE_WIDE/2,mouse_x
	move.w	#MOUSE_HIGH/2,mouse_y
	bsr	keys_open
	ifnd	TEST
	bsr	fly_open
	endc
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
	move.l	#game_memory+4095,d0		; the palettes lie at multiples of 4 KB
	andi.w	#$f000,d0
	move.l	d0,game
	lea	text_file,a0
	move.l	d0,a1
	move.l	#DATA_BYTES,d1
	bsr	read_file
	lea	text_missing,a0
	move.l	game,a1
	cmpi.l	#"MCL4",(a1)
	bne.s	.bad
	ifd	TEST
	lea	text_config,a0
	lea	config,a1
	moveq	#config_end-config,d1
	bsr	read_file
	endc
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
	move.l	game,a0
	add.l	D_LOADS(a0),a0
.load	move.l	(a0)+,d0
	beq.s	.loaded
	move.l	(a0)+,d1
	move.l	(a0)+,d2
	bsr	dsp_load
	bra.s	.load
.loaded	moveq	#0,d0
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
	ifd	TEST
	bsr	check_numbers
	move.l	config_first,flight_at
	bsr	open_shots
	bsr	time
	move.l	d0,start_time
	endc
	bsr	motion
	bsr	order
	bsr	motion
.picture
	ifd	TEST
	bsr	time
	move.l	d0,mark_time
	endc
	bsr	dsp_answer			; one is complete
	tst.l	d0
	bmi	.dead
	move.l	d0,-(sp)
	bsr	dsp_answer
	lsl.l	#8,d0
	asr.l	#8,d0
	move.l	d0,sky_edge
	bsr	record_stop
	move.l	(sp)+,d0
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
	move.l	game,a0
	move.l	take_view,a1
	move.l	draw_page,a2
	bsr	things_ready
	bsr	fill_sky
	ifd	TEST
	bsr	time
	move.l	d0,d2
	sub.l	mark_time,d0
	add.l	d0,sky_time
	move.l	d2,mark_time
	endc
	tst.b	draw_bad
	bne.s	.skip
	movec	cacr,d0				; the data cache is on while this draws,
	ori.w	#$0900,d0			; and empty at first: the DMA writes past it
	movec	d0,cacr
	move.l	game,a0
	bsr	draw_pairs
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
	bsr	motion				; the picture after the next one
	addq.l	#1,pictures
	move.l	pictures,d0
	cmp.l	config_count,d0
	blo	.picture
	bra	close_shots
	else
	addq.l	#1,pictures
	bsr	motion				; the picture after the next one
	tst.b	leave
	beq	.picture
	bsr	dsp_answer
	bra	record_stop
	endc
.dead	st	dead
	bra	record_stop

; -----------------------------------------------------------------------------
; Where the carpet is
; -----------------------------------------------------------------------------
motion
	ifnd	TEST
	tst.b	show_flight
	bne.s	.recorded
	bsr	fly
	bra.s	.there
	endc
.recorded
	move.l	flight_at,d0
	move.l	game,a0
	move.l	d0,d1
	mulu.l	#PLACE,d1
	add.l	D_EYES(a0),d1
	lea	eye,a1
	add.l	a0,d1
	move.l	d1,a2
	moveq	#PLACE/4-1,d1
.word	move.l	(a2)+,(a1)+
	dbra	d1,.word
	tst.b	stopped
	bne.s	.there
	addq.l	#1,d0
	ifd	TEST
	cmp.l	D_PLACES_N(a0),d0
	else
	cmp.l	D_FLIGHT_N(a0),d0
	endc
	blo.s	.on
	moveq	#0,d0
.on	move.l	d0,flight_at
.there	lea	eye,a0
	lea	numbers,a1
	bsr.s	make_numbers
	lea	views,a2			; the view that is no longer drawn
	cmp.l	view_next,a2
	bne.s	.view
	lea	views+S_SIZE,a2
.view	move.l	a2,view_next
	lea	eye,a0
	lea	S_EYE(a2),a1
	moveq	#PLACE/4-1,d0
.eye	move.l	(a0)+,(a1)+
	dbra	d0,.eye
	move.l	game,a0
	lea	numbers,a1
	bra	things_find

; What the DSP has to know for the eye at a0, to a1.  As picture () in data.py, which
; has the reasons; run.py has them compared.
make_numbers
	movem.l	d2-d7/a2-a6,-(sp)
	move.l	game,a6
	move.l	a6,a5
	add.l	D_SINE(a6),a5
	move.l	eye_yaw-eye(a0),d0
	andi.l	#$7ff,d0
	addi.l	#$100,d0
	move.l	d0,d7
	moveq	#9,d1
	lsr.l	d1,d7
	andi.l	#3,d7				; quadrant
	andi.l	#$1ff,d0
	subi.l	#$100,d0
	andi.l	#$7ff,d0			; and the angle in it
	move.l	(a5,d0.l*4),d5			; sine
	move.l	512*4(a5,d0.l*4),d4		; cosine
	move.l	d7,d0
	mulu.w	#Q_SIZE,d0
	add.l	D_QUADS(a6),d0
	lea	(a6,d0.l),a4
	moveq	#0,d0				; the far row's first corner, to the side
	move.b	eye_x-eye+3(a0),d0		; and ahead
	moveq	#0,d1
	move.b	eye_y-eye+3(a0),d1
	btst	#0,d7
	beq.s	.straight
	exg	d0,d1
.straight
	btst	#1,d7
	bne.s	.side
	neg.l	d0
.side	subi.l	#$1300,d0
	move.w	d7,d2
	addq.w	#1,d2
	btst	#1,d2
	beq.s	.ahead
	neg.l	d1
	bra.s	.rows
.ahead	subi.l	#256,d1
.rows	addi.l	#20*256,d1
	move.l	d4,d2				; steps to the next corner and row
	lsl.l	#2,d2
	move.l	d5,d3
	lsl.l	#2,d3
	move.l	d2,(a1)+
	move.l	d3,(a1)+
	move.l	d3,(a1)+
	neg.l	d2
	move.l	d2,(a1)+
	move.l	d4,d2				; the corner, turned
	muls.l	d0,d2
	move.l	d5,d3
	muls.l	d1,d3
	sub.l	d3,d2
	asr.l	#6,d2
	move.l	d2,(a1)+
	muls.l	d0,d5
	muls.l	d1,d4
	add.l	d4,d5
	asr.l	#6,d5
	move.l	d5,(a1)+
	move.l	eye_z-eye(a0),d2
	moveq	#10,d3
	lsl.l	d3,d2
	move.l	d2,(a1)+
	move.l	eye_roll-eye(a0),d6
	andi.l	#$7ff,d6
	move.l	512*4(a5,d6.l*4),d2
	bsr	.fraction
	move.l	(a5,d6.l*4),d2
	bsr	.fraction
	move.l	d7,d2
	lsl.l	#3,d2
	move.l	d2,(a1)+
	move.l	Q_CORNER(a4),(a1)+
	move.l	eye_x-eye(a0),d2		; its place on the map
	lsr.l	#8,d2
	add.l	Q_FIRST(a4),d2
	move.l	eye_y-eye(a0),d3
	lsr.l	#8,d3
	add.l	Q_FIRST+4(a4),d3
	move.l	d2,d1
	add.l	d3,d1
	andi.l	#1,d1
	move.l	d1,(a1)+
	neg.l	d0				; cells left of the middle
	addi.l	#255,d0
	asr.l	#8,d0
	subq.l	#1,d0
	move.l	d0,(a1)+
	move.l	eye_pitch-eye(a0),d0		; the middle of the view: the pitch moves it,
	move.l	(a5,d6.l*4),d1			; before the roll
	muls.l	d0,d1
	asr.l	#7,d1
	neg.l	d1
	addi.l	#WIDTH/2*512+8,d1
	move.l	d1,(a1)+
	muls.l	512*4(a5,d6.l*4),d0
	asr.l	#7,d0
	neg.l	d0
	addi.l	#VIEW/2*512+8,d0
	move.l	d0,(a1)+
	move.w	d3,d4				; yyxx
	lsl.w	#8,d4
	move.b	d2,d4
	tst.l	Q_ALONG(a4)			; the waves of its columns, then of its rows
	beq.s	.along
	exg	d2,d3
.along	move.l	eye_turn-eye(a0),d5
	lsl.l	#6,d5
	lsl.l	#7,d2
	add.l	d5,d2
	lsl.l	#7,d3
	add.l	d5,d3
	move.l	Q_WAVES(a4),d5
	moveq	#40-1,d1
	bsr.s	.waves
	move.l	d3,d2
	move.l	Q_WAVES+4(a4),d5
	moveq	#21-1,d1
	bsr.s	.waves
	moveq	#0,d0
	move.w	d4,d0
	move.l	d0,(a1)+
	move.l	Q_COLUMN(a4),(a1)+
	move.l	Q_COLUMN+4(a4),(a1)+
	movem.l	(sp)+,d2-d7/a2-a6
	rts
.waves						; d1 + 1 from phase d2 on, d5 apart
	andi.l	#$7ff,d2
	move.l	(a5,d2.l*4),d0
	lsl.l	#7,d0
	cmpi.l	#$7fffff,d0
	ble.s	.wave
	move.l	#$7fffff,d0
.wave	move.l	d0,(a1)+
	add.l	d5,d2
	dbra	d1,.waves
	rts
.fraction
	lsl.l	#7,d2
	cmpi.l	#$7fffff,d2
	ble.s	.less
	move.l	#$7fffff,d2
.less	move.l	d2,(a1)+
	rts

	ifd	TEST
check_numbers				; at all places, and whether the mouse's packets arrive
	move.l	game,a4
	moveq	#0,d7
	lea	.packets(pc),a0
	bsr	mouse_event
	lea	.packets+4(pc),a0
	bsr	mouse_event
	lea	.packets+8(pc),a0
	bsr	mouse_event
	cmpi.l	#(MOUSE_WIDE-1)<<16+72,mouse_x	; 320 + 127 * 3, 200 - 128
	beq.s	.place
	addq.l	#1,bad_numbers
	bra.s	.place
.packets
	dc.b	$f8,127,-128,0,$f8,127,0,0,$f8,127,0,0
	even
.place	move.l	d7,d0
	mulu.l	#PLACE,d0
	add.l	D_EYES(a4),d0
	lea	(a4,d0.l),a0
	lea	numbers,a1
	bsr	make_numbers
	lea	numbers,a0
	move.l	d7,d0
	mulu.l	#PICTURE,d0
	add.l	D_FLIGHT(a4),d0
	lea	(a4,d0.l),a1
	moveq	#PICTURE/4-1,d2
.word	move.l	(a0)+,d0
	move.l	(a1)+,d1
	eor.l	d1,d0
	andi.l	#$ffffff,d0
	bne.s	.bad
	dbra	d2,.word
	bra.s	.good
.bad	addq.l	#1,bad_numbers
.good	addq.l	#1,d7
	cmp.l	D_PLACES_N(a4),d7
	blo.s	.place
	rts
	else

fly_open				; the player at the level's start, at rest
	move.l	game,a0
	lea	world,a1
	move.l	a0,d0
	add.l	D_SINE(a0),d0
	move.l	d0,W_SINE(a1)
	move.l	a0,d0
	add.l	D_ARCTANGENT(a0),d0
	move.l	d0,W_ARCTANGENT(a1)
	add.l	D_START(a0),a0
	lea	player,a1
	move.w	(a0)+,P_X(a1)
	move.w	(a0)+,P_Y(a1)
	move.w	(a0)+,P_Z(a1)
	move.w	(a0)+,P_DIRECTION(a1)
	bsr	game_tick
	bsr	game_tick
	move.l	HZ200.w,last_tick
	rts

; The game's ticks that are due, then the eye for the picture: between the last two ticks, as
; far as the time has gone on.  N/A - platform replacement: the original has a tick a picture
fly
	movem.l	d2-d7/a2-a6,-(sp)
	move.l	HZ200.w,d7
	tst.b	stopped
	beq.s	.goes_on
	move.l	d7,d0				; time stands still
	sub.l	part,d0
	move.l	d0,last_tick
.goes_on
	move.l	d7,d6
	sub.l	last_tick,d6
	cmpi.l	#LATE*TICK,d6
	bls.s	.due
	moveq	#LATE*TICK,d6
.due	cmpi.l	#TICK,d6
	blo.s	.done
	movem.l	d6/d7,-(sp)
	bsr	game_tick
	movem.l	(sp)+,d6/d7
	subi.l	#TICK,d6
	bra.s	.due
.done	move.l	d6,part
	sub.l	d6,d7
	move.l	d7,last_tick

	lsl.l	#8,d6
	divu.w	#TICK,d6			; 256ths of a tick
	lea	seen_before,a0
	lea	seen_now,a1
	moveq	#0,d0
	bsr.s	.between
	move.w	d0,eye_x+2
	bsr.s	.between
	move.w	d0,eye_y+2
	bsr.s	.between
	ext.l	d0
	cmpi.l	#EYE_HIGHEST,d0
	ble.s	.not_highest
	move.l	#EYE_HIGHEST,d0
.not_highest
	move.l	d0,eye_z
	move.w	(a0)+,d1			; a direction: the shorter way round
	move.w	(a1)+,d0
	sub.w	d1,d0
	lsl.w	#5,d0
	asr.w	#5,d0
	muls.w	d6,d0
	asr.l	#8,d0
	add.w	d1,d0
	andi.l	#$7ff,d0
	move.l	d0,eye_yaw
	bsr.s	.between
	ext.l	d0
	move.l	d0,eye_pitch
	bsr.s	.between
	andi.l	#$7ff,d0
	move.l	d0,eye_roll
	move.l	turn,d0
	andi.l	#31,d0
	move.l	d0,eye_turn
	movem.l	(sp)+,d2-d7/a2-a6
	rts
.between
	move.w	(a0)+,d1
	move.w	(a1)+,d0
	sub.w	d1,d0
	muls.w	d6,d0
	asr.l	#8,d0
	add.w	d1,d0
	rts

; A tick of the game: what the player asks for, the flight, and what is seen of it
game_tick
	lea	seen_now,a0
	lea	seen_before,a1
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	bsr.s	controls
	addq.l	#1,turn
	move.l	turn,d3
	lea	player,a6
	lea	world,a5
	lea	seen_now,a0
	bsr	flight_tick
	lea	seen_now,a0
	lea	eye_off,a1
	bsr	flight_eye
	lea	seen_now,a0
	move.w	eye_off,d0
	add.w	d0,V_X(a0)
	move.w	eye_off+2,d0
	add.w	d0,V_Y(a0)
	addi.w	#128,V_Z(a0)			; as the original looks from
	lea	HOST.w,a5
	rts

; d0, d1 = place of the mouse, d2 = keys, as flight_tick wants them
; DOS: MC94_1:06660, part 06bee-06c42, the arrow keys; record: ../analysis/functions/flight.md#5590
controls
	lea	keys,a0
	moveq	#0,d2
	tst.b	KEY_UP(a0)
	beq.s	.not_up
	addq.w	#1,d2
.not_up	tst.b	KEY_DOWN(a0)
	beq.s	.not_down
	addq.w	#2,d2
.not_down
	tst.b	KEY_LEFT(a0)
	beq.s	.not_left
	addq.w	#4,d2
.not_left
	tst.b	KEY_RIGHT(a0)
	beq.s	.not_right
	addq.w	#8,d2
.not_right
	move.w	#MOUSE_WIDE/2,d0		; N/A - platform replacement: keys in place of the mouse
	move.w	#MOUSE_HIGH/2,d1
	moveq	#0,d3
	tst.b	KEY_D(a0)
	beq.s	.not_d
	addi.w	#KEY_ASIDE,d0
	st	d3
.not_d	tst.b	KEY_A(a0)
	beq.s	.not_a
	subi.w	#KEY_ASIDE,d0
	st	d3
.not_a	tst.b	KEY_S(a0)
	beq.s	.not_s
	addi.w	#KEY_ALONG,d1
	st	d3
.not_s	tst.b	KEY_W(a0)
	beq.s	.not_w
	subi.w	#KEY_ALONG,d1
	st	d3
.not_w	tst.b	d3
	bne.s	.by_keys
	tst.b	keys_steer			; let go: to the middle
	bne.s	.by_keys
	move.w	mouse_x,d0
	move.w	mouse_y,d1
	rts
.by_keys
	move.b	d3,keys_steer
	move.w	d0,mouse_x
	move.w	d1,mouse_y
	rts
	endc

; Have the DSP make a picture for the next page, into the other buffer.
order
	move.l	game,a4
	lea	numbers,a3
	move.l	view_next,order_view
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
	ifd	TEST
	moveq	#4,d0				; IDLE: only think about it
	btst	#1,config_flags+3
	bne.s	.command
	endc
	bsr	record_start
	moveq	#3,d0				; PICTURE
.command
	bsr	dsp_send
	move.l	a3,a0
	moveq	#15+61-1,d2
	bsr.s	.numbers
	; the corners around the eye; the map repeats after 256
	move.l	a4,a1
	add.l	D_MAP(a4),a1
	moveq	#0,d1
	move.w	P_START+2(a3),d1		; yyxx
	move.b	P_COLUMN+1(a3),d4		; x and y to the next one,
	move.b	P_COLUMN+3(a3),d5
	lsl.w	#8,d5
	move.b	P_ROW+1(a3),d6			; and to the next row
	move.b	P_ROW+3(a3),d7
	lsl.w	#8,d7
	lea	HOST_DATA(a5),a2
	moveq	#21-1,d3
.row	SENDABLE
	moveq	#40-1,d2
.corner	move.l	(a1,d1.l*4),(a2)
	add.b	d4,d1
	add.w	d5,d1
	dbra	d2,.corner
	add.b	d6,d1
	add.w	d7,d1
	dbra	d3,.row
	move.l	order_view,a0			; which cells have things
	lea	S_BITS(a0),a0
	moveq	#GRID_ROWS*2-1,d2
.numbers
	SENDABLE
	move.l	(a0)+,HOST_DATA(a5)
	dbra	d2,.numbers
	rts

; The sky, down to a line that leans with the view, below the lowest of the ground's far corners.
; N/A - platform replacement: the original clears its picture as a whole
SKY_BLOCK	equ	40			; bytes at a time
fill_sky
	lea	now,a6
	move.l	N_VIEW(a6),a0
	move.l	S_EYE+6*4(a0),d0		; pitch
	lsl.l	#8,d0
	add.l	d0,d0
	add.l	sky_edge,d0
	cmpi.l	#400*512,d0
	ble.s	.not_above
	move.l	#400*512,d0
.not_above
	cmpi.l	#-400*512,d0
	bge.s	.not_below
	move.l	#-400*512,d0
.not_below
	lsl.l	#8,d0
	move.l	N_ROLL_COS(a6),d1
	asr.l	#8,d1
	divs.l	d1,d0
	move.l	#(VIEW/2+2)*512,d2		; d2 = its row in the middle of the view << 16
	sub.l	d0,d2
	lsl.l	#7,d2
	moveq	#0,d0				; d0 = rows from the middle to a side << 16
	moveq	#0,d1				; d1 = 65536 / its slope << 16
	move.l	N_SLANT(a6),d3
	cmpi.l	#256,d3
	bhs.s	.leans
	addi.l	#$10000,d2			; as good as level
	bra.s	.level
.leans	move.l	d3,d0
	lsl.l	#7,d0
	moveq	#1,d4
	divu.l	d3,d4:d1
.level	move.l	d1,sky_step
	move.l	d2,d7				; d7 = rows of sky all the way
	sub.l	d0,d7
	bpl.s	.some
	moveq	#-1,d7
.some	clr.w	d7
	swap	d7
	addq.w	#1,d7
	add.l	d2,d0				; d0 = rows of sky, all or a part
	ble	.none
	addi.l	#$ffff,d0
	clr.w	d0
	swap	d0
	cmpi.w	#VIEW,d0
	ble.s	.rows
	move.w	#VIEW,d0
.rows	cmp.w	d0,d7
	ble.s	.whole_rows
	move.w	d0,d7
.whole_rows
	sub.w	d7,d0
	move.w	d0,-(sp)			; the others
	moveq	#0,d3				; how far it goes in the first of these << 16
	move.w	d7,d3
	swap	d3
	sub.l	d3,d2
	muls.l	d1,d1:d2
	move.w	d1,d2
	swap	d2
	addi.l	#(WIDTH/2)<<16,d2
	move.l	d2,-(sp)
	move.l	draw_page,a5
	move.l	d7,d0
	lsl.l	#8,d0
	add.l	d0,d0
	add.l	d0,a5
	move.l	game,a1
	move.l	D_SKY(a1),d1
	move.l	d1,d2
	move.l	d1,d3
	move.l	d1,d4
	move.l	d1,d5
	move.l	d1,d6
	move.l	d1,a1
	move.l	d1,a2
	move.l	d1,a3
	move.l	d1,a4
	tst.b	N_LEFT(a6)
	sne	d0
	move.l	d1,a6
	move.w	d7,-(sp)			; the whole rows, from the last one up
	beq.s	.no_whole
	move.l	a5,a0
	move.b	d0,-(sp)
	move.w	2(sp),d0
	subq.w	#1,d0
	move.l	d1,d7
.row	rept	10				; 480 bytes
	movem.l	d1-d7/a1-a4/a6,-(a0)
	endr
	movem.l	d1-d7/a1,-(a0)			; and 32
	dbra	d0,.row
	move.b	(sp)+,d0
.no_whole
	addq.l	#2,sp
	move.l	d1,d7
	move.l	(sp)+,d1			; what is left of a row, << 16
	tst.w	(sp)
	beq.s	.done
	tst.b	d0
	beq.s	.on_the_left
.on_the_right
	move.l	d1,d2
	swap	d2
	sub.l	sky_step,d1
	move.l	sky_part(pc,d2.w*4),d2
	lea	LINE_BYTES(a5),a5
	move.l	a5,a0
	jsr	sky_blocks(pc,d2.w)
	subq.w	#1,(sp)
	bne.s	.on_the_right
.done	addq.l	#2,sp
.none	lea	HOST.w,a5
	rts
.on_the_left
	move.l	d1,d2
	swap	d2
	sub.l	sky_step,d1
	move.l	sky_part(pc,d2.w*4),d2
	move.l	a5,a0
	swap	d2
	add.w	d2,a0
	swap	d2
	lea	LINE_BYTES(a5),a5
	jsr	sky_blocks(pc,d2.w)
	subq.w	#1,(sp)
	bne.s	.on_the_left
	bra.s	.done

sky_blocks					; down from a0, all of a row or its last blocks
	movem.l	d3-d7/a1-a3,-(a0)
	rept	LINE_BYTES/SKY_BLOCK
	movem.l	d3-d7/a1-a4/a6,-(a0)
	endr
	rts
	; for -1 to WIDTH pixels: bytes, and where to begin in sky_blocks
SKY_PART macro
	ifgt	(\1)-LINE_BYTES/SKY_BLOCK
	dc.w	LINE_BYTES,0
	else
	dc.w	(\1)*SKY_BLOCK,4*(1+LINE_BYTES/SKY_BLOCK-(\1))
	endc
	endm
	SKY_PART 0
sky_part
PIXELS_OF_SKY	set	0
	rept	WIDTH+2
	SKY_PART (PIXELS_OF_SKY+1+SKY_BLOCK/2-1)/(SKY_BLOCK/2)
PIXELS_OF_SKY	set	PIXELS_OF_SKY+1
	endr

; What the DSP has sent, from the second unit on.  A command's first word is a distance
; from .even, its second one the pixel or the palette.  All of it fits into the instruction
; cache at once.  d1, d3 stay below 65536.
NEXT	macro
	move.w	(a0)+,d0
	move.w	(a0)+,d1
	lea	(a2,d1.l*2),a6
	jmp	(a5,d0.w)
	endm
draw_pairs
	move.l	draw_code,a0
	addq.l	#2,a0				; the first unit is padding
	move.l	draw_page,a2
	lea	pair_table,a4
	lea	.even(pc),a5
	moveq	#0,d1
	moveq	#0,d3
	NEXT
	cnop	0,16
.even	rept	PAIRS
	move.w	(a0)+,d3
	move.l	(a1,d3.l*4),(a6)+
	endr
	NEXT
.odd	rept	PAIRS
	move.w	(a0)+,d3
	move.l	(a1,d3.l*4),(a6)+
	endr
	move.w	(a0)+,d3
	move.w	(a1,d3.l*4),(a6)+
	NEXT
.pal	move.l	(a4,d1.l*4),a1
	NEXT
.end	rts
.thing	bra	things_command
	ifne	.odd-.even-108			; dsp.asm and data.py have these numbers
	fail	"draw_pairs: .odd"
	endc
	ifne	.pal-.even-222
	fail	"draw_pairs: .pal"
	endc
	ifne	.end-.even-238
	fail	"draw_pairs: .end"
	endc
	ifne	.thing-.even-240
	fail	"draw_pairs: .thing"
	endc
things_command				; d1 = 40 * row + cell
	movem.l	a0-a2/a4/a5,-(sp)
	ifd	TEST
	btst	#2,config_flags+3
	bne.s	.without
	endc
	bsr	things_cell
.without
	movem.l	(sp)+,a0-a2/a4/a5
	moveq	#0,d1
	moveq	#0,d3
	NEXT

; All pairs of the 16 colours, left + 16 * right, of each palette and light row.
make_pairs
	move.l	game,a0
	move.l	D_PALETTES_N(a0),d0
	lsl.l	#6,d0
	add.l	D_PALETTES(a0),a0
	lea	pair_memory,a1
	lea	pair_table,a2
.row	move.l	a1,(a2)+
	move.l	a0,a3
	moveq	#16-1,d1
.right	move.w	(a3)+,d2
	move.l	a0,a4
	moveq	#16-1,d3
.left	move.w	(a4)+,(a1)+
	move.w	d2,(a1)+
	dbra	d3,.left
	dbra	d1,.right
	lea	32(a0),a0
	subq.l	#1,d0
	bne.s	.row
	rts

; What the DSP has sent becomes what is drawn.  d0 = units it has sent, up to and
; with the rts, which only marks the end.  If one was lost, it is not where it has to be,
; and the commands would draw anywhere.  If the DSP's ring had run dry, it would have gone
; round once more, 1024 units: far more than the FLUSH nops (and one that the
; transmitter may still take before it is switched off).
take
	move.l	order_code,a0
	move.l	a0,draw_code
	move.l	order_base,draw_page
	move.l	order_view,take_view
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
; Keyboard and mouse: TOS's scan code vector lies before the table Kbdvbase returns
; -----------------------------------------------------------------------------
keys_open
	move.w	#34,-(sp)			; Kbdvbase
	trap	#14
	addq.l	#2,sp
	move.l	d0,a0
	move.l	16(a0),old_mouse
	move.l	#mouse_event,16(a0)
	move.l	-(a0),old_keys
	move.l	a0,key_vector
	move.l	#key_event,(a0)
	rts
keys_close
	move.l	key_vector,a0
	move.l	old_keys,(a0)
	move.l	old_mouse,20(a0)
	rts
mouse_event				; a0 = packet: buttons, steps to the right and down
	movem.l	d0/d1,-(sp)
	move.b	1(a0),d0
	ext.w	d0
	add.w	mouse_x,d0
	bpl.s	.not_left
	moveq	#0,d0
.not_left
	cmpi.w	#MOUSE_WIDE-1,d0
	ble.s	.not_right
	move.w	#MOUSE_WIDE-1,d0
.not_right
	move.w	d0,mouse_x
	move.b	2(a0),d1
	ext.w	d1
	add.w	mouse_y,d1
	bpl.s	.not_up
	moveq	#0,d1
.not_up	cmpi.w	#MOUSE_HIGH-1,d1
	ble.s	.not_down
	move.w	#MOUSE_HIGH-1,d1
.not_down
	move.w	d1,mouse_y
	movem.l	(sp)+,d0/d1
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
	not.b	show_flight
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

	include	"../src/flight.s"
	include	"../src/things.s"

; -----------------------------------------------------------------------------
	data
	even
dsp_image	incbin	"land_dsp.bin"
	even
text_file	dc.b	"LAND.DAT",0
text_missing	dc.b	"LAND.DAT is missing. It is made from your Magic Carpet CD:",13,10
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
	endc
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
dead		ds.b	1
show_flight	ds.b	1
keys_steer	ds.b	1			; W A S D were held at the last tick
draw_bad	ds.b	1
order_half	ds.b	1
	even
page_base	ds.l	1
order_base	ds.l	1			; page and buffer the DSP works for
order_code	ds.l	1
order_page	ds.w	1
draw_page	ds.l	1			; and the 68030
draw_code	ds.l	1
flip_blank	ds.l	1
flight_at	ds.l	1
eye						; where it is seen from:
eye_x		ds.l	1			; 65536 a side of the map
eye_y		ds.l	1
eye_z		ds.l	1
eye_yaw		ds.l	1			; 2048 a circle
eye_roll	ds.l	1
eye_turn	ds.l	1			; of the sea
eye_pitch	ds.l	1			; positive looks down
numbers		ds.b	PICTURE			; and what the DSP has to know for it
player		ds.b	P_SIZE
world		ds.b	W_SIZE
seen_before	ds.b	V_SIZE			; the views of the last two ticks,
seen_now	ds.b	V_SIZE
eye_off		ds.w	2			; and how far the eye is off the player
	FLIGHT_VARIABLES
	THINGS_VARIABLES
view_next	ds.l	1			; what is seen from an eye (S_...): of the picture after next,
order_view	ds.l	1			; of the one on order,
take_view	ds.l	1			; and of the one that is drawn
views		ds.b	2*S_SIZE
turn		ds.l	1			; ticks
last_tick	ds.l	1			; when it was,
part		ds.l	1			; and how long ago for the last picture
mouse_x		ds.w	1
mouse_y		ds.w	1
old_mouse	ds.l	1
sky_edge	ds.l	1			; no sky below this: pixels * 512 before pitch and roll
sky_step	ds.l	1			; pixels a row that its edge moves << 16
game		ds.l	1
	ifd	TEST
start_time	ds.l	1
mark_time	ds.l	1
picture_code	ds.l	1
picture_units	ds.l	1
shots		ds.w	1
config						; TEST.CFG
config_first	ds.l	1
config_count	ds.l	1
config_flags	ds.l	1			; 1 keep the pictures, 2 the DSP alone, 4 no things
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
sky_time	ds.l	1
bad_numbers	ds.l	1			; places whose numbers are not data.py's
times		ds.l	3*MAX_TEST		; when shown, drawing, units
	endc
results_end
	cnop	0,4
game_memory	ds.b	DATA_BYTES+4096
pair_table	ds.l	PALETTES*64		; where the pairs of a palette and light are
pair_memory	ds.l	PALETTES*64*256
code_memory	ds.b	2*CODE_BYTES
page_memory	ds.b	PAGES*PAGE_BYTES+256
