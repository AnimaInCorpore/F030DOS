; -----------------------------------------------------------------------------
; Magic Carpet's landscape on a Falcon030, drawn by code that the DSP writes
;
; For each picture of a recorded flight the 68030 sends the DSP the eye and the 840
; corners around it, fills the sky, and runs the code that comes back over the SSI and
; the sound DMA's record channel (dsp.asm has the format).  The DSP works one picture
; ahead.  The machine's parts are the Descent flight demo's
; (../../descent/flight/flight.s).
;
; Everything of the game is in LAND.DAT, which data.py makes from the player's CD.
;
; DOS: N/A - platform replacement; what it draws is in ../analysis/landscape.md
;
; Space stops, Esc leaves.  TEST: the pictures that TEST.CFG says, timed, for run.py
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
CODE_BYTES	equ	256*1024		; two of them
DATA_BYTES	equ	1400*1024		; LAND.DAT at most
FLUSH		equ	33			; as in dsp.asm
TEXTAB		equ	$240			; the same

; LAND.DAT
D_LOADS		equ	4
D_PALETTES	equ	8			; 4 KB a tile, 64 bytes a light row
D_TILES		equ	12			; words, X or Y
D_TILES_N	equ	16
D_MAP		equ	20			; 256 x 256 corners, 24 bits each
D_FLIGHT	equ	24
D_FLIGHT_N	equ	28
D_SKY		equ	32			; colour of the sky, twice
P_WAVES		equ	14*4			; a picture: 14 numbers, 61 waves,
P_START		equ	P_WAVES+61*4		; the far row's first corner,
P_COLUMN	equ	P_START+4		; steps x, y to the next one,
P_ROW		equ	P_COLUMN+4		; and from a row's end to the next row
P_SKY		equ	P_ROW+4			; rows that may show the sky
PICTURE		equ	P_SKY+4

HOST		equ	$ffffa202		; status; data long at HOST+2
HOST_DATA	equ	2
HZ200		equ	$4ba
TCDR		equ	$fffffa23
BLANKS		equ	$466
KEY_ESC		equ	$01
KEY_RETURN	equ	$1c
KEY_SPACE	equ	$39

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
	move.l	#game_memory+4095,d0		; the palettes lie at multiples of 4 KB
	andi.w	#$f000,d0
	move.l	d0,game
	lea	text_file,a0
	move.l	d0,a1
	move.l	#DATA_BYTES,d1
	bsr	read_file
	lea	text_missing,a0
	move.l	game,a1
	cmpi.l	#"MCL1",(a1)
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
.loaded						; its tiles, and where their palettes are
	moveq	#1,d0
	bsr	dsp_send
	move.l	#TEXTAB,d0
	bsr	dsp_send
	move.l	game,a1
	move.l	D_TILES_N(a1),d2
	move.l	d2,d0
	add.l	d0,d0
	add.l	d2,d0
	bsr	dsp_send
	move.l	D_TILES(a1),a0
	add.l	a1,a0
	add.l	D_PALETTES(a1),a1
	move.l	a1,d3
.texture
	move.l	(a0)+,d0
	bsr	dsp_send
	move.l	(a0)+,d0
	bsr	dsp_send
	move.l	d3,d0
	add.l	#4096,d3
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
	ifd	TEST
	move.l	config_first,flight_at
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
	move.l	draw_code,a0
	movec	cacr,d0				; empty both caches; the data cache is on
	ori.w	#$0908,d0			; for the palettes
	movec	d0,cacr
	move.l	a7,old_sp
	jsr	2(a0)				; the first unit is padding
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
	move.l	flight_at,d0
	move.l	game,a4
	move.l	d0,d1
	mulu.l	#PICTURE,d1
	add.l	D_FLIGHT(a4),d1
	lea	(a4,d1.l),a3			; a3 = the picture's numbers
	tst.b	stopped
	bne.s	.stay
	addq.l	#1,d0
	cmp.l	D_FLIGHT_N(a4),d0
	blo.s	.stay
	moveq	#0,d0
.stay	move.l	d0,flight_at
	move.l	order_sky,take_sky
	move.l	P_SKY(a3),order_sky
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
	moveq	#9-1,d2
	bsr.s	.numbers
	move.l	order_base,d0			; the tenth is the page
	bsr	dsp_send
	addq.l	#4,a0
	moveq	#4+61-1,d2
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
	rts
.numbers
	SENDABLE
	move.l	(a0)+,HOST_DATA(a5)
	dbra	d2,.numbers
	rts

fill_sky				; the rows that may show it
	move.l	take_sky,d0
	beq.s	.none
	move.l	draw_page,a0
	move.l	d0,d1
	lsl.l	#8,d1
	add.l	d1,d1
	add.l	d1,a0				; from the bottom
	move.l	game,a1
	move.l	D_SKY(a1),d1
	move.l	d1,d2
	move.l	d1,d3
	move.l	d1,d4
	move.l	d1,d5
	move.l	d1,d6
	move.l	d1,d7
	move.l	d1,a1
	move.l	d1,a2
	move.l	d1,a3
	move.l	d1,a4
	move.l	d1,a6
	subq.w	#1,d0
.row	rept	10				; 480 bytes
	movem.l	d1-d7/a1-a4/a6,-(a0)
	endr
	movem.l	d1-d7/a1,-(a0)			; and 32
	dbra	d0,.row
.none	rts

; What the DSP has sent becomes what is drawn.  d0 = units it has sent, up to and
; with the rts.  If one was lost, the rts is not where it has to be, and the code
; would do anything but draw.  If the DSP's ring had run dry, it would have gone
; round once more, 1024 units: far more than the FLUSH nops (and one that the
; transmitter may still take before it is switched off).
take
	move.l	order_code,a0
	move.l	a0,draw_code
	move.l	order_base,draw_page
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
draw_bad	ds.b	1
order_half	ds.b	1
	even
old_sp		ds.l	1
page_base	ds.l	1
order_base	ds.l	1			; page and buffer the DSP works for
order_code	ds.l	1
order_page	ds.w	1
draw_page	ds.l	1			; and the 68030
draw_code	ds.l	1
flip_blank	ds.l	1
flight_at	ds.l	1
order_sky	ds.l	1			; rows of sky of the picture on order,
take_sky	ds.l	1			; and of the one that is drawn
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
config_flags	ds.l	1			; 1 keep the pictures, 2 the DSP alone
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
times		ds.l	3*MAX_TEST		; when shown, drawing, units
	endc
results_end
	cnop	0,4
game_memory	ds.b	DATA_BYTES+4096
code_memory	ds.b	2*CODE_BYTES
page_memory	ds.b	PAGES*PAGE_BYTES+256
