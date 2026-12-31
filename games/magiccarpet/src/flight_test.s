; -----------------------------------------------------------------------------
; Runs flight.s over recorded cases, for ../tools/check_flight_68k.mjs.  N/A - test program
;
; CASES.BIN: "MCF1", places of the map, the sine and the arctangent, number of cases, then
; the cases, 64 bytes each: which function, the player before it, x, y, keys, tick counter.
; RESULT.BIN: "MCF1", flight_open, ticks of flight_tick and their time in 1/38400 s, then for
; each case the player after it, the view, and d0, d1.
; -----------------------------------------------------------------------------
	text
	bra	start				; TOS begins at the first byte
	include	"flight.s"

		rsreset
C_WHICH		rs.w	1			; 1 deflection, 2 command, 3 view, 4 steer, 5 move,
C_PLAYER	rs.b	P_SIZE			; 6 a tick, from where the one before has ended, 7 the
C_X		rs.w	1			; place for the first one, 8 the eye
C_Y		rs.w	1
C_KEYS		rs.w	1
C_TURN		rs.w	1
CASE		equ	64

HZ200		equ	$4ba
TCDR		equ	$fffffa23
ROOM		equ	1200*1024

	text
start
	clr.l	-(sp)				; Super
	move.w	#$20,-(sp)
	trap	#1
	addq.l	#6,sp
	move.l	d0,old_ssp
	movec	cacr,d0
	ori.w	#$0101,d0
	movec	d0,cacr

	clr.w	-(sp)
	pea	name
	move.w	#61,-(sp)
	trap	#1
	addq.l	#8,sp
	move.w	d0,d3
	bmi	.end
	pea	cases
	move.l	#ROOM,-(sp)
	move.w	d3,-(sp)
	move.w	#63,-(sp)
	trap	#1
	lea	12(sp),sp
	move.w	d3,-(sp)
	move.w	#62,-(sp)
	trap	#1
	addq.l	#4,sp
	lea	cases,a3
	cmpi.l	#"MCF1",(a3)
	bne	.end

	lea	world,a5
	move.l	4(a3),d0
	add.l	a3,d0
	move.l	d0,W_MAP(a5)
	move.l	8(a3),d0
	add.l	a3,d0
	move.l	d0,W_SINE(a5)
	move.l	12(a3),d0
	add.l	a3,d0
	move.l	d0,W_ARCTANGENT(a5)
	move.l	16(a3),left
	lea	20(a3),a3
	move.l	a3,case_at
	move.l	#result+16,result_at
	move.l	#"MCF1",result

.case	move.l	case_at,a3
	move.l	result_at,a2
	moveq	#0,d0
	move.w	C_WHICH(a3),d0
	cmpi.w	#6,d0
	beq	.tick
	lea	player,a6
	cmpi.w	#7,d0
	beq.s	.take
	lea	one,a6
.take	lea	C_PLAYER(a3),a0
	move.l	a6,a1
	moveq	#P_SIZE/2-1,d1
.word	move.w	(a0)+,(a1)+
	dbra	d1,.word
	lea	.which(pc),a0
	move.l	(a0,d0.w*4),a4
	move.w	C_X(a3),d0
	move.w	C_Y(a3),d1
	move.w	C_KEYS(a3),d2
	lea	view,a0
	cmpa.l	#flight_view,a4
	bne.s	.go
	move.w	C_TURN(a3),d0
.go	jsr	(a4)
	bra	.keep
.nothing	rts
.eye	move.l	P_X(a6),V_X(a0)			; 8 the eye: the place is the view's, C_X and C_Y are how far off
	lea	pair,a1
	move.w	d0,(a1)
	move.w	d1,2(a1)
	bsr	flight_eye
	move.w	pair,d0
	move.w	pair+2,d1
	rts
	cnop	0,4
.which	dc.l	.nothing,flight_deflection,flight_command,flight_view,flight_steer,flight_move,.nothing,.nothing,.eye
.tick	lea	player,a6
	bsr	time
	move.l	d0,began
	move.w	C_X(a3),d0
	move.w	C_Y(a3),d1
	move.w	C_KEYS(a3),d2
	move.w	C_TURN(a3),d3
	lea	view,a0
	bsr	flight_tick
	bsr	time
	sub.l	began,d0
	add.l	d0,result+12
	addq.l	#1,result+8
.keep	move.l	result_at,a2
	move.l	a6,a0
	moveq	#P_SIZE/2-1,d2
.out	move.w	(a0)+,(a2)+
	dbra	d2,.out
	lea	view,a0
	moveq	#V_SIZE/2-1,d2
.out2	move.w	(a0)+,(a2)+
	dbra	d2,.out2
	move.w	d0,(a2)+
	move.w	d1,(a2)+
	addi.l	#CASE,case_at
	addi.l	#CASE,result_at
	subq.l	#1,left
	bne	.case
	move.l	flight_open,result+4

	clr.w	-(sp)
	pea	name_result
	move.w	#60,-(sp)
	trap	#1
	addq.l	#8,sp
	move.w	d0,d3
	bmi.s	.end
	pea	result
	move.l	result_at,d0
	subi.l	#result,d0
	move.l	d0,-(sp)
	move.w	d3,-(sp)
	move.w	#64,-(sp)
	trap	#1
	lea	12(sp),sp
	move.w	d3,-(sp)
	move.w	#62,-(sp)
	trap	#1
	addq.l	#4,sp
.end	move.l	old_ssp,-(sp)
	move.w	#$20,-(sp)
	trap	#1
	addq.l	#6,sp
	clr.w	-(sp)
	trap	#1

time						; as in ../bench/land.s
	move.l	HZ200.w,d0
	moveq	#0,d1
	move.b	TCDR.w,d1
	cmpi.b	#190,d1
	bhi.s	time
	cmp.l	HZ200.w,d0
	bne.s	time
	mulu.l	#192,d0
	addi.l	#192,d0
	sub.l	d1,d0
	rts

	data
name		dc.b	"CASES.BIN",0
name_result	dc.b	"RESULT.BIN",0
	even

	bss
	even
old_ssp		ds.l	1
left		ds.l	1
case_at		ds.l	1
result_at	ds.l	1
began		ds.l	1
world		ds.b	W_SIZE
player		ds.b	P_SIZE
one		ds.b	P_SIZE
view		ds.b	V_SIZE
pair		ds.w	2
	FLIGHT_VARIABLES
	cnop	0,4
cases		ds.b	ROOM
result		ds.b	700*1024
