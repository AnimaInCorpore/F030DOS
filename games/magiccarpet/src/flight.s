; -----------------------------------------------------------------------------
; The player's flight in Magic Carpet on the 68030, step for step as in CARPET.EXE (CD of 1994)
;
; The same functions as ../jsCarpet/flight.mjs, which has them in a more readable form;
; records: ../analysis/functions/flight.md.  Checked by ../tools/check_flight_68k.mjs, which
; runs flight_test.s in Hatari over the recorded flights of the original.
;
; Registers of all functions: a6 = the player, a5 = the world.  They change d0-d7, a0-a4.
; -----------------------------------------------------------------------------

; the player; the original's place in its thing or, with +, in the thing's extension
		rsreset
P_X		rs.w	1			; 48
P_Y		rs.w	1			; 4a
P_Z		rs.w	1			; 4c
P_DIRECTION	rs.w	1			; 1e	2048 a circle, 0 = towards smaller y
P_NOSE		rs.w	1			; 20
P_SPEED		rs.w	1			; 7e
P_ROLL_CHANGE	rs.w	1			; +4
P_PITCH_CHANGE	rs.w	1			; +6
P_WANTED	rs.w	1			; +c	speed
P_MOVED		rs.w	1			; +e
P_ASIDE		rs.w	1			; +10	speed to the right
P_PUSH		rs.w	1			; +16	speed that others have given it,
P_PUSH_TO	rs.w	1			; +18	and where to
P_SLOPE		rs.w	1			; +1c
P_PULLED_BY	rs.w	1			; +13a
P_ROLL		rs.w	1			; +147
P_PITCH		rs.w	1			; +149	positive = down
P_ADD_X		rs.w	1			; +198
P_ADD_Y		rs.w	1			; +19a
P_ADD_Z		rs.w	1			; +19c
P_KEYS		rs.w	1			; +0	1 forward, 2 back, 4 left, 8 right
P_SIZE		rs.w	0

; the world
		rsreset
W_MAP		rs.l	1			; 256 x 256 longs, y << 8 | x: type, (tile), height, (light)
W_SINE		rs.l	1			; 2560 longs, 2048 a circle, 65536 = 1
W_ARCTANGENT	rs.l	1			; 257 words: of 0/256 to 1, 2048 a circle
W_SIZE		rs.w	0

; what a picture is drawn from
		rsreset
V_X		rs.w	1
V_Y		rs.w	1
V_Z		rs.w	1
V_DIRECTION	rs.w	1
V_PITCH		rs.w	1
V_ROLL		rs.w	1
V_SIZE		rs.w	0

; Numbers of the program: its longs from 0x25b384 on, the player's kind of thing at 0x25daf0
FLIGHT_FASTER	equ	16
FLIGHT_SLOWEST	equ	-80
FLIGHT_FASTEST	equ	80
FLIGHT_FADING	equ	4
FLIGHT_ASIDE	equ	16
FLIGHT_FAR_LEFT	equ	-80
FLIGHT_FAR_RIGHT equ	80
FLIGHT_SETTLING	equ	4
FLIGHT_LOW	equ	128
FLIGHT_HIGH	equ	1024
FLIGHT_WALL	equ	8			; type of cell

; d0 = d0 / 2^n towards 0
TOWARDS_0 macro					; n
	tst.l	d0
	bpl.s	.positive\@
	addq.l	#(1<<\1)-1,d0
.positive\@
	asr.l	#\1,d0
	endm

; DOS: MC94_1:05590; record: ../analysis/functions/flight.md#5590
; The mouse's place d0 (0 to 639), d1 (0 to 399) as deflections to the right and up, -127 to 127
flight_deflection
	ext.l	d0
	subi.l	#320,d0
	lsl.l	#7,d0
	divs.w	#320,d0
	bsr.s	.limit
	exg	d0,d1
	ext.l	d0
	subi.l	#200,d0
	neg.l	d0
	lsl.l	#7,d0
	divs.w	#200,d0
	bsr.s	.limit
	exg	d0,d1
	rts
.limit	cmpi.w	#127,d0
	ble.s	.low
	moveq	#127,d0
.low	cmpi.w	#-127,d0
	bge.s	.done
	moveq	#-127,d0
.done	rts

; DOS: MC94_1:2a8b0, part 2b9d1-2ba60; record: ../analysis/functions/flight.md#2a8b0
; The tick's command: d0, d1 = deflections, d2 = keys.  Roll and pitch go a quarter of the way
; to twice the deflection.
flight_command
	move.w	d2,P_KEYS(a6)
	ext.l	d0
	add.l	d0,d0
	move.w	P_ROLL(a6),d3
	ext.l	d3
	sub.l	d3,d0
	TOWARDS_0 2
	move.w	d0,P_ROLL_CHANGE(a6)
	move.w	d1,d0
	ext.l	d0
	add.l	d0,d0
	move.w	P_PITCH(a6),d3
	ext.l	d3
	sub.l	d3,d0
	TOWARDS_0 2
	move.w	d0,P_PITCH_CHANGE(a6)
	rts

; DOS: MC94_1:2e080; record: ../analysis/functions/flight.md#2e080
; What the picture is drawn from, to a0.  d0 = tick counter: a push shakes the view
flight_view
	move.w	d0,d2
	move.w	P_X(a6),V_X(a0)
	move.w	P_Y(a6),V_Y(a0)
	move.w	P_Z(a6),V_Z(a0)
	move.w	P_DIRECTION(a6),V_DIRECTION(a0)
	move.w	P_ROLL(a6),V_ROLL(a0)
	move.w	P_PITCH(a6),d0
	ext.l	d0
	TOWARDS_0 1
	move.l	d0,d1
	move.w	P_PUSH(a6),d0
	ext.l	d0
	TOWARDS_0 3
	sub.l	d0,d1
	btst	#0,d2
	beq.s	.still
	move.w	P_PUSH(a6),d0
	ext.l	d0
	bpl.s	.right
	addi.l	#15,d0
.right	asr.l	#4,d0
	add.l	d0,d1
.still	move.w	d1,V_PITCH(a0)
	rts

; DOS: MC94_1:30e70, part 30e70-3104c; record: ../analysis/functions/flight.md#30e70
; The arrow keys as wanted speeds ahead and aside
flight_steer
	move.w	P_KEYS(a6),d0
	move.w	P_WANTED(a6),d1
	clr.w	P_MOVED(a6)
	moveq	#0,d2
	btst	#0,d0
	beq.s	.not_ahead
	cmpi.w	#FLIGHT_FASTEST,d1
	bge.s	.not_ahead
	moveq	#FLIGHT_FASTER,d2
.not_ahead
	btst	#1,d0
	beq.s	.not_back
	cmpi.w	#FLIGHT_SLOWEST,d1
	ble.s	.not_back
	moveq	#-FLIGHT_FASTER,d2
.not_back
	tst.w	d2
	beq.s	.aside
	add.w	d2,d1
	cmpi.w	#FLIGHT_SLOWEST,d1
	bge.s	.not_slowest
	moveq	#FLIGHT_SLOWEST,d1
.not_slowest
	cmpi.w	#FLIGHT_FASTEST,d1
	ble.s	.not_fastest
	moveq	#FLIGHT_FASTEST,d1
.not_fastest
	move.w	d1,P_WANTED(a6)
	move.w	#1,P_MOVED(a6)
.aside	move.w	P_ASIDE(a6),d1
	moveq	#FLIGHT_ASIDE,d2
	btst	#3,d0
	bne.s	.to_a_side
	moveq	#-FLIGHT_ASIDE,d2
	btst	#2,d0
	bne.s	.to_a_side
	tst.w	d1				; settles
	beq.s	.done
	bmi.s	.left
	subq.w	#FLIGHT_SETTLING,d1
	bgt.s	.within
	moveq	#0,d1
	bra.s	.within
.left	addq.w	#FLIGHT_SETTLING,d1
	blt.s	.within
	moveq	#0,d1
	bra.s	.within
.to_a_side
	add.w	d2,d1
.within	cmpi.w	#FLIGHT_FAR_LEFT,d1
	bge.s	.not_left
	moveq	#FLIGHT_FAR_LEFT,d1
.not_left
	cmpi.w	#FLIGHT_FAR_RIGHT,d1
	ble.s	.not_right
	moveq	#FLIGHT_FAR_RIGHT,d1
.not_right
	move.w	d1,P_ASIDE(a6)
.done	rts

; DOS: MC94_1:61e00 (called through MC94_1:00bc0); record: ../analysis/functions/flight.md#61e00
; d0 = height of the ground at the place a4, on the triangle that is drawn there.  Changes d1-d7, a0
flight_ground
	move.l	W_MAP(a5),a0
	moveq	#0,d1
	move.w	2(a4),d1			; yyvv
	moveq	#0,d3
	move.b	d1,d3				; v
	move.b	(a4),d1				; yyxx
	moveq	#0,d2
	move.b	1(a4),d2			; u
	moveq	#0,d4
	moveq	#0,d5
	moveq	#0,d6
	moveq	#0,d7
	move.b	2(a0,d1.l*4),d4			; here
	addq.b	#1,d1
	move.b	2(a0,d1.l*4),d5			; at x + 1
	addi.w	#256,d1
	move.b	2(a0,d1.l*4),d7			; at both
	subq.b	#1,d1
	move.b	2(a0,d1.l*4),d6			; at y + 1
	move.b	(a4),d0
	add.b	2(a4),d0
	btst	#0,d0
	beq.s	.even
	move.w	d2,d0
	add.w	d3,d0
	cmpi.w	#256,d0
	bhs.s	.beyond
	sub.w	d4,d5				; the corner here
	muls.w	d2,d5
	sub.w	d4,d6
	muls.w	d3,d6
	add.l	d6,d5
	bra.s	.rise
.beyond	sub.w	d7,d5				; the one across: from y + 1, and one short of the edge
	not.b	d3
	muls.w	d3,d5
	sub.w	d6,d7
	muls.w	d2,d7
	add.l	d7,d5
	move.w	d6,d4
	bra.s	.rise
.even	cmp.w	d3,d2
	bls.s	.below
	sub.w	d5,d7
	muls.w	d3,d7
	sub.w	d4,d5
	muls.w	d2,d5
	add.l	d7,d5
	bra.s	.rise
.below	sub.w	d6,d7
	muls.w	d2,d7
	move.w	d6,d5
	sub.w	d4,d5
	muls.w	d3,d5
	add.l	d7,d5
.rise	asr.l	#3,d5
	move.w	d4,d0
	lsl.w	#5,d0
	add.w	d5,d0
	rts

; DOS: MC94_1:2e420; record: ../analysis/functions/flight.md#2e420
; Moves the place a4 by d2 in the direction d0, down the slope d1.  Changes d0-d3, a0
flight_travel
	ext.l	d2
	beq.s	.done
	move.l	W_SINE(a5),a0
	andi.l	#$7ff,d1
	beq.s	.level
	move.l	(a0,d1.l*4),d3
	muls.l	d2,d3
	swap	d3
	sub.w	d3,4(a4)
	muls.l	512*4(a0,d1.l*4),d2
	swap	d2
	ext.l	d2
.level	andi.l	#$7ff,d0
	move.l	(a0,d0.l*4),d3
	muls.l	d2,d3
	swap	d3
	add.w	d3,(a4)
	muls.l	512*4(a0,d0.l*4),d2
	swap	d2
	sub.w	d2,2(a4)
.done	rts

; DOS: MC94_1:3cc33; record: ../analysis/functions/flight.md#3cc33
; d0 = direction of the step d0, d1: 0 to $800.  Changes d1, d2, a0
flight_towards
	ext.l	d0
	ext.l	d1
	move.l	d0,d2
	or.l	d1,d2
	beq.s	.done
	tst.l	d0
	bpl.s	.right
	neg.l	d0
	tst.l	d1
	bpl.s	.left_down
	neg.l	d1
	bsr.s	.part				; left, up
	bcs.s	.left_up_long
	addi.w	#$600,d0
	rts
.left_up_long
	neg.w	d0
	addi.w	#$800,d0
	rts
.left_down
	bsr.s	.part
	bcs.s	.left_down_long
	neg.w	d0
	addi.w	#$600,d0
	rts
.left_down_long
	addi.w	#$400,d0
	rts
.right	tst.l	d1
	bpl.s	.right_down
	neg.l	d1
	bsr.s	.part				; right, up
	bcs.s	.done
	neg.w	d0
	addi.w	#$200,d0
.done	rts
.right_down
	bsr.s	.part
	bcs.s	.right_down_long
	addi.w	#$200,d0
	rts
.right_down_long
	neg.w	d0
	addi.w	#$400,d0
	rts
.part	cmp.l	d1,d0				; arctangent of the shorter by the longer one;
	bhs.s	.wide				; carry: it is y that is longer
	lsl.l	#8,d0
	divu.l	d1,d0
	move.l	W_ARCTANGENT(a5),a0
	move.w	(a0,d0.l*2),d0
	ori.b	#1,ccr
	rts
.wide	lsl.l	#8,d1
	divu.l	d0,d1
	move.l	W_ARCTANGENT(a5),a0
	move.w	(a0,d1.l*2),d0
	andi.b	#$fe,ccr
	rts

; DOS: MC94_1:3cd7a; record: ../analysis/functions/flight.md#3cd7a
; d0 = square root of d0, cut off.  Changes d1-d3
flight_root
	tst.l	d0
	beq.s	.done
	bfffo	d0{0:32},d1
	neg.w	d1
	addi.w	#33,d1				; never too small to begin with
	lsr.w	#1,d1
	moveq	#1,d2
	lsl.l	d1,d2
.closer	move.l	d0,d3
	divu.l	d2,d3
	cmp.l	d2,d3
	bhs.s	.found
	add.l	d3,d2
	lsr.l	#1,d2
	bra.s	.closer
.found	move.l	d2,d0
.done	rts

; DOS: MC94_1:2e770; record: ../analysis/functions/flight.md#2e770
; d0 = angle between the directions d0 and d1, 0 to $400
flight_between
	andi.w	#$7ff,d0
	andi.w	#$7ff,d1
	sub.w	d1,d0
	bpl.s	.positive
	neg.w	d0
.positive
	cmpi.w	#$400,d0
	bls.s	.done
	neg.w	d0
	addi.w	#$800,d0
.done	rts

; DOS: MC94_1:2fa40 (with MC94_1:2e6b0, 2e6e0, 2e8a0, 00480); record: ../analysis/functions/flight.md#2fa40
; Keeps the new place a4 out of walls and off the ground.  d0 = 0: there is no way on
flight_allowed
	st	flight_free
	bsr	.wall
	bne.s	.height
	move.w	(a4),d5				; the step
	sub.w	P_X(a6),d5
	ext.l	d5
	move.w	2(a4),d6
	sub.w	P_Y(a6),d6
	ext.l	d6
	move.w	4(a4),d7
	sub.w	P_Z(a6),d7
	ext.l	d7
	move.w	d5,d0
	move.w	d6,d1
	bsr	flight_towards
	move.w	d0,flight_direction
	muls.l	d5,d5
	muls.l	d6,d6
	add.l	d6,d5
	move.l	d5,d0
	bsr	flight_root
	neg.l	d0
	move.w	d0,d1
	move.w	d7,d0
	neg.w	d0
	bsr	flight_towards
	move.w	d0,flight_down
	muls.l	d7,d7
	add.l	d7,d5
	move.l	d5,d0
	bsr	flight_root
	move.w	d0,flight_distance
	move.w	flight_direction,d6
	andi.w	#$fe00,d6
	bsr.s	.along
	bsr.s	.wall
	bne.s	.height
	addi.w	#512,d6
	andi.w	#$7ff,d6
	bsr.s	.along
	bsr.s	.wall
	sne	flight_free
.height	bsr	flight_ground
	addi.w	#FLIGHT_LOW,d0
	cmp.w	4(a4),d0
	ble.s	.over
	move.w	d0,4(a4)
.over	move.b	flight_free,d0
	rts
.wall	move.l	W_MAP(a5),a0			; equal: in a wall
	moveq	#0,d0
	move.w	2(a4),d0
	move.b	(a4),d0
	cmpi.b	#FLIGHT_WALL,(a0,d0.l*4)
	rts
.along	move.l	P_X(a6),(a4)			; the step along the axis d6: shorter, the more it is turned
	move.w	P_Z(a6),4(a4)
	move.w	flight_direction,d0
	move.w	d6,d1
	bsr	flight_between
	moveq	#0,d2
	move.w	d0,d2
	neg.l	d2
	addi.l	#512,d2
	moveq	#0,d0
	move.w	flight_distance,d0
	muls.l	d0,d2
	bpl.s	.forward
	addi.l	#511,d2
.forward
	moveq	#9,d0
	asr.l	d0,d2
	move.w	d6,d0
	move.w	flight_down,d1
	bra	flight_travel

; DOS: MC94_1:2fc00; record: ../analysis/functions/flight.md#2fc00
; The player's move of a tick.  The part 2ff48-300a1, pulled by another thing, is not there yet:
; flight_open counts how often it would have been needed
flight_move
	tst.w	P_PULLED_BY(a6)
	beq.s	.alone
	addq.l	#1,flight_open
.alone	lea	flight_place,a4
	move.l	P_X(a6),(a4)
	move.w	P_Z(a6),4(a4)
	move.w	P_PITCH_CHANGE(a6),d0
	add.w	d0,P_PITCH(a6)
	move.w	P_ROLL(a6),d0
	add.w	P_ROLL_CHANGE(a6),d0
	move.w	d0,P_ROLL(a6)
	ext.l	d0
	TOWARDS_0 3
	add.w	P_DIRECTION(a6),d0
	andi.w	#$7ff,d0
	move.w	d0,P_DIRECTION(a6)
	move.w	P_SPEED(a6),d0
	cmp.w	P_WANTED(a6),d0
	beq.s	.as_fast
	blt.s	.faster
	subi.w	#2*FLIGHT_FASTER,d0
.faster	addi.w	#FLIGHT_FASTER,d0
	move.w	d0,P_SPEED(a6)
.as_fast
	bsr	flight_ground
	move.w	P_Z(a6),d1			; how high over the usual limit
	ext.l	d1
	ext.l	d0
	sub.l	d0,d1
	subi.l	#FLIGHT_HIGH,d1			; (* 1024 / 1024)
	move.w	P_PITCH(a6),d0
	andi.w	#$7ff,d0
	move.w	d0,P_NOSE(a6)
	cmpi.w	#$400,d0
	ble.s	.nose
	subi.w	#$800,d0
.nose	move.w	P_SLOPE(a6),d2
	move.w	P_SPEED(a6),d3
	beq.s	.standing
	tst.w	d0
	beq.s	.slope
	eor.w	d0,d3
	bpl.s	.down
	cmpi.l	#256,d1				; climbing: less so towards the limit, and down above it
	ble.s	.not_above
	move.l	#256,d1
.not_above
	cmpi.l	#-256,d1
	bge.s	.not_below
	move.l	#-256,d1
.not_below
	neg.l	d1
	muls.w	d1,d0
	bpl.s	.climbs
	addi.l	#255,d0
.climbs	asr.l	#8,d0
	move.w	d0,d2
	bra.s	.slope
.down	move.w	P_PITCH(a6),d2
	bra.s	.slope
.standing
	tst.l	d1
	ble.s	.slope
	subq.w	#8,4(a4)
.slope	andi.w	#$7ff,d2
	move.w	d2,P_SLOPE(a6)
	move.w	d2,d1
	move.w	P_DIRECTION(a6),d0
	move.w	P_SPEED(a6),d2
	bsr	flight_travel
	move.w	P_ASIDE(a6),d2
	beq.s	.not_aside
	move.w	P_DIRECTION(a6),d0
	addi.w	#512,d0
	moveq	#0,d1
	bsr	flight_travel
.not_aside
	move.w	P_PUSH(a6),d2
	beq.s	.not_pushed
	cmpi.w	#128,d2
	ble.s	.push
	move.w	#128,d2
.push	move.w	d2,P_PUSH(a6)
	move.w	P_PUSH_TO(a6),d0
	moveq	#0,d1
	bsr	flight_travel
	move.w	P_PUSH(a6),d2
	bmi.s	.push_back
	subq.w	#FLIGHT_FADING,d2
	bra.s	.fades
.push_back
	addq.w	#FLIGHT_FADING,d2
.fades	move.w	d2,d0
	bpl.s	.size
	neg.w	d0
.size	cmpi.w	#4,d0
	bge.s	.pushes
	moveq	#0,d2
.pushes	move.w	d2,P_PUSH(a6)
.not_pushed
	move.w	P_ADD_X(a6),d0
	add.w	d0,(a4)
	move.w	P_ADD_Y(a6),d0
	add.w	d0,2(a4)
	move.w	P_ADD_Z(a6),d0
	add.w	d0,4(a4)
	clr.l	P_ADD_X(a6)
	clr.w	P_ADD_Z(a6)
	bsr	flight_allowed
	tst.b	d0
	beq.s	.stays
	move.l	(a4),P_X(a6)
	move.w	4(a4),P_Z(a6)
.stays	rts

; DOS: MC94_1:1f6e0, part 1f6e0-1f7de; record: ../analysis/functions/flight.md#1f6e0
; The eye keeps away from slopes: the words x, y at a1 go an eighth of the way.  a0 = the view.
; Changes d0-d4, a2
flight_eye
	move.l	W_MAP(a5),a2
	moveq	#0,d0
	move.w	V_Y(a0),d0
	subi.w	#128,d0
	move.w	V_X(a0),d1
	subi.w	#128,d1
	lsr.w	#8,d1
	move.b	d1,d0				; yyxx of the first of four corners
	moveq	#0,d1
	moveq	#0,d2
	moveq	#0,d3
	move.b	2(a2,d0.l*4),d1			; here,
	move.w	d1,d2
	addq.b	#2,d0
	move.b	2(a2,d0.l*4),d3			; at x + 2,
	sub.w	d3,d1
	add.w	d3,d2
	addi.w	#2*256,d0
	move.b	2(a2,d0.l*4),d3			; at both,
	sub.w	d3,d1
	sub.w	d3,d2
	subq.b	#2,d0
	move.b	2(a2,d0.l*4),d3			; at y + 2
	add.w	d3,d1
	sub.w	d3,d2
	bsr.s	.follow
	move.w	d2,d1
.follow	add.w	d1,d1
	moveq	#100,d4
	cmp.w	d4,d1
	ble.s	.not_more
	move.w	d4,d1
.not_more
	neg.w	d4
	cmp.w	d4,d1
	bge.s	.not_less
	move.w	d4,d1
.not_less
	sub.w	(a1),d1
	asr.w	#3,d1
	add.w	d1,(a1)+
	rts

; N/A - platform replacement: one tick of the route in the original's order (MC94_1:22e80)
; d0, d1 = the mouse's place, d2 = keys, d3 = tick counter, a0 = where the view goes
flight_tick
	movem.l	d3/a0,-(sp)
	bsr	flight_deflection
	bsr	flight_command
	movem.l	(sp)+,d0/a0
	bsr	flight_view			; from the place before the move
	bsr	flight_steer
	bra	flight_move

; to be put into the program's bss
FLIGHT_VARIABLES macro
flight_open	ds.l	1			; must stay 0
flight_place	ds.w	3			; x, y, z on the way
flight_direction ds.w	1
flight_down	ds.w	1
flight_distance	ds.w	1
flight_free	ds.b	1
	even
	endm
