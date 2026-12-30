; -----------------------------------------------------------------------------
; A walk through a level of Underworld II, steered with keyboard and mouse.  Takes the
; place of scene.s in a private copy of F030TREX's player (build.py).
; Target artefact: nothing here has a DOS counterpart.  Movement, collisions,
; keys, lens and light are placeholders, not the original's rules.
; CPU MC68030, assembler vasm (Motorola syntax), supervisor mode.
;
; For every picture the 68030 finds the tiles in view, from the eye's own outwards.
; A ray leaves a tile through a side that faces away from the eye, so it is one
; tile further each time, counted along the rows and columns: a queue brings all
; tiles in an order in which none hides one before it.  Each knows between which
; screen columns anything of it can show: what the sides leave open that lead to
; it.  Their surfaces go to the DSP in that order, corners relative to the eye.
;
; Looking up and down moves the horizon by whole rows, LOOK_MOST at most: upright
; edges stay upright, so the search by columns holds.  It is the depth times a factor
; in the matrix row that gives the DSP its rows.
;
; Units: 2048 a tile, 512 a step of height.  x goes east, y north; angles count
; from north, clockwise.  A tile is (x & 63) + y * 64.
; Switches: WALK_PATH   positions from a list, to compare with the film
;           WALK_LIST   writes the corners and triangles of picture n to WALK.LST
;           WALK_KEYS   keys from a list, WALK_STEPS steps a picture
;           WALK_LOG    where each picture was seen from: WALK.LOG at the end
; -----------------------------------------------------------------------------
UNIT		equ	2048
AROUND		equ	14			; tiles that the tables reach to a side
NEAR		equ	520			; the DSP takes nothing nearer than 501
DUCK		equ	NEAR*(HEIGHT/2+LOOK_MOST)*256/HIGH256+8	; the eye stays so far below the
						; ceiling, for that would show nearer.  Placeholder
CENTRE		equ	WIDTH/2

; What build.py knows of a tile
C_SIDES		equ	0			; a bit per side: n, s, e, w: this tile is open there
C_WALLS		equ	1			; closed by the next tile
C_STEPS		equ	2			; the next one's floor is higher, at a corner at least
C_KIND		equ	3			; 0: solid, 1: flat, 2-5: a diagonal, 6-9: slope
C_H		equ	4			; floor at the corners sw, se, ne, nw
C_FLOOR		equ	8			; textures
C_WALL		equ	9
C_TOP		equ	10			; highest corner of the floor
C_LOW		equ	11			; and lowest
C_STEP_TEX	equ	12			; of the next tile's, per side
C_STEP_H	equ	16			; per side its floor at the left and the right end
C_TREE		equ	24			; what is in it, 0: nothing; bit 31: a door too
C_BRIDGE	equ	28			; top of a bridge, in eighths of a step
C_DOOR		equ	29			; its number + 1
CELL		equ	32

; A corner of tiles, as this picture sees it
P_STAMP		equ	0			; the picture's
P_LO		equ	2			; first column of a side whose left end it is
P_HI		equ	4			; one after the last, if it is the right end
P_X		equ	6			; as the camera sees it, right
P_Z		equ	8			; and ahead
P_BAD		equ	10			; the DSP would not take it
P_XW		equ	12			; relative to the eye, << 8
P_YW		equ	16
P_V		equ	20			; per height, the corner's address in the DSP or 0
POINT		equ	64

; A tile in this picture
S_STAMP		equ	0
S_LO		equ	2			; columns in which it can show
S_HI		equ	4
S_TILE		equ	6			; its number, always
SEEN		equ	8

K_SW		equ	0			; the corners of the tile at A2
K_SE		equ	POINT
K_NW		equ	64*POINT
K_NE		equ	65*POINT

NORTH		equ	0			; bits of the sides, and their numbers
SOUTH		equ	1
EAST		equ	2
WEST		equ	3

VERTEX_ROOM	equ	200			; a tile never needs more
TRIANGLE_ROOM	equ	200

; -----------------------------------------------------------------------------
; Start: the texels of all light levels
; -----------------------------------------------------------------------------
make_triangle_table
	movem.l	d2-d7/a2-a4,-(sp)
	lea	seen,a0				; tiles know their numbers
	moveq	#0,d0
.number	clr.w	(a0)
	move.w	d0,S_TILE(a0)
	addq.l	#SEEN,a0
	addq.w	#1,d0
	cmpi.w	#4096,d0
	bne.s	.number
	lea	data+PD_CLUTS,a0		; the first light level leaves colours as they
	lea	screen_numbers,a1		; are.  Of numbers with one word the lowest
	move.w	#256-1,d1
	moveq	#0,d0
.back	move.w	(a0,d1.w*2),d0
	move.b	d1,(a1,d0.l)
	dbra	d1,.back
	if	DIRECT
	pea	text_wait
	move.w	#9,-(sp)
	trap	#1
	addq.l	#6,sp
	lea	data+PD_CLUTS,a1		; a light level's colours
	lea	lit_texels,a4
	moveq	#16-1,d7
.light	lea	data+PD_TEXELS,a0
	move.l	a4,a2
	move.w	#LIGHT_BYTES/8-1,d5
	moveq	#0,d0
.texel	rept	4
	move.b	(a0)+,d0
	move.w	(a1,d0.w*2),(a2)+
	endr
	dbra	d5,.texel
	lea	512(a1),a1
	add.l	#LIGHT_BYTES,a4
	dbra	d7,.light
	endc
	movem.l	(sp)+,d2-d7/a2-a4
	rts

engine_start
	lea	data+PD_START,a0
	move.l	(a0)+,pos_x
	move.l	(a0)+,pos_y
	move.w	(a0)+,heading
	clr.w	step
	clr.w	ticks
	clr.b	quit
	clr.l	speed_ahead			; and aside
	clr.w	speed_turn
	clr.l	mouse_x				; and mouse_y
	clr.w	look
	clr.w	picture
	bsr	doors_start
	clr.w	floor_now
	bsr	ground
	move.w	d0,floor_now			; once more: now it may be on a bridge
	bsr	ground
	move.w	d0,floor_now
	ext.l	d0
	lsl.l	#8,d0
	move.l	d0,pos_z
	ifd	WALK_KEYS
	move.l	#data+PD_KEYS,key_script
	clr.w	key_step
	endc
	ifd	WALK_LOG
	move.l	#walk_log,log_at
	endc
	rts

; -----------------------------------------------------------------------------
; One step of the motion, 10 ms
; -----------------------------------------------------------------------------
engine_step
	add.l	#STEP_TIME,due
	ifd	WALK_PATH
	addq.w	#4,ticks
	moveq	#0,d0
	move.w	step,d0				; a picture a step
	lsl.l	#4,d0
	lea	data+PD_PATH,a0
	add.l	d0,a0
	move.l	(a0)+,pos_x
	move.l	(a0)+,pos_y
	move.w	(a0)+,heading
	moveq	#0,d0
	move.w	(a0)+,d0
	lsl.l	#8,d0
	move.l	d0,pos_z
	move.w	(a0)+,look
	rts
	endc
	ifd	WALK_KEYS
	moveq	#WALK_STEPS-1,d0
.more	move.w	d0,-(sp)
	move.l	key_script,a0
	move.w	key_step,d1
.key	cmp.w	(a0),d1
	bne.s	.no_key
	addq.l	#2,a0
	move.w	(a0)+,d0
	move.w	(a0)+,d2
	cmpi.w	#128,d0				; 128, 129: the mouse, right and down
	blo.s	.a_key
	lea	mouse_x-128*2,a1
	add.w	d2,(a1,d0.w*2)
	bra.s	.key
.a_key	lea	keys,a1
	move.b	d2,(a1,d0.w)
	bra.s	.key
.no_key	move.l	a0,key_script
	addq.w	#1,key_step
	bsr	walk_step
	move.w	(sp)+,d0
	dbra	d0,.more
	rts
	endc

RUN_KEY		equ	$2a			; left shift
AHEAD		equ	2*UNIT*256/100		; two tiles a second, and
TURN		equ	120*65536/360/100	; 120 degrees

HELD	macro					; \1 or \2 down: \4 to \3
	tst.b	\1(a0)
	bne.s	.yes\@
	tst.b	\2(a0)
	beq.s	.no\@
.yes\@	\4.w	#\5,\3
.no\@
	endm
TOWARDS	macro					; speed \1 gets nearer to \2
	sub.w	\1,\2
	move.w	\2,d3
	asr.w	#3,\2
	bne.s	.go\@
	tst.w	d3				; the last bit of the way
	beq.s	.go\@
	moveq	#1,\2
.go\@	add.w	\2,\1
	endm

walk_step
	movem.l	d2-d7,-(sp)
	addq.w	#1,ticks
	bsr	doors_step
	lea	keys,a0
	tst.b	1(a0)				; Esc
	beq.s	.stay
	st	quit
.stay	moveq	#0,d0
	moveq	#0,d1
	moveq	#0,d2
	HELD	$48,$11,d0,add,AHEAD		; up, W
	HELD	$50,$1f,d0,sub,AHEAD		; down, S
	HELD	$20,$34,d1,add,AHEAD*3/4	; D, .
	HELD	$1e,$33,d1,sub,AHEAD*3/4	; A, ,
	HELD	$4d,$12,d2,add,TURN		; right, E
	HELD	$4b,$10,d2,sub,TURN		; left, Q
	tst.b	RUN_KEY(a0)
	beq.s	.slow
	add.w	d0,d0
.slow	TOWARDS	speed_ahead,d0
	TOWARDS	speed_aside,d1
	TOWARDS	speed_turn,d2
	move.w	speed_turn,d0
	add.w	d0,heading
	move.w	mouse_x,d0			; what came since: more may come meanwhile
	sub.w	d0,mouse_x
	muls.w	#MOUSE_TURN,d0
	add.w	d0,heading
	move.w	mouse_y,d0
	sub.w	d0,mouse_y
	muls.w	#MOUSE_LOOK,d0
	move.w	look,d1
	ext.l	d1
	sub.l	d0,d1				; away from the user looks up
	cmpi.l	#LOOK_MOST*256,d1
	ble.s	.not_up
	move.l	#LOOK_MOST*256,d1
.not_up	cmpi.l	#-LOOK_MOST*256,d1
	bge.s	.not_down
	move.l	#-LOOK_MOST*256,d1
.not_down
	move.w	d1,look

	move.w	heading,d0			; along x and y
	lsr.w	#4,d0
	lea	data+PD_SINE,a0
	move.w	(a0,d0.w*2),d4
	move.w	1024*2(a0,d0.w*2),d5
	move.w	speed_ahead,d2
	move.w	speed_aside,d3
	move.w	d2,d6
	or.w	d3,d6
	beq	.fall
	move.w	d2,d6
	muls.w	d4,d6
	move.w	d3,d0
	muls.w	d5,d0
	add.l	d0,d6
	muls.w	d5,d2
	muls.w	d4,d3
	sub.l	d3,d2
	moveq	#14,d0
	asr.l	d0,d6				; east
	asr.l	d0,d2
	move.l	d2,d7				; north

	move.l	pos_x,d0			; one after the other: along a wall
	add.l	d6,d0				; the other one goes on
	move.l	pos_y,d1
	bsr	room_at
	beq.s	.x_done
	move.l	d6,d2				; round a corner and along a diagonal:
	asr.l	#1,d2				; half the way, and half aside
	move.l	pos_x,d0
	add.l	d2,d0
	move.l	pos_y,d1
	add.l	d2,d1
	bsr	room_at
	beq.s	.x_done
	move.l	d6,d2
	asr.l	#1,d2
	move.l	pos_x,d0
	add.l	d2,d0
	move.l	pos_y,d1
	sub.l	d2,d1
	bsr	room_at
.x_done	move.l	pos_x,d0
	move.l	pos_y,d1
	add.l	d7,d1
	bsr	room_at
	beq.s	.y_done
	move.l	d7,d2
	asr.l	#1,d2
	move.l	pos_x,d0
	add.l	d2,d0
	move.l	pos_y,d1
	add.l	d2,d1
	bsr	room_at
	beq.s	.y_done
	move.l	d7,d2
	asr.l	#1,d2
	move.l	pos_x,d0
	sub.l	d2,d0
	move.l	pos_y,d1
	add.l	d2,d1
	bsr	room_at
.y_done
	bsr	ground
	move.w	d0,floor_now
.fall	move.w	floor_now,d0			; up and down smoothly
	ext.l	d0
	lsl.l	#8,d0
	sub.l	pos_z,d0
	asr.l	#4,d0
	add.l	d0,pos_z
	movem.l	(sp)+,d2-d7
	rts

; The mouse: TOS calls mousevec of KBDVECS with a packet at a0, header, right, down.
; build.py has keys_open and keys_close call these; key_vector is 4 before KBDVECS.
mouse_open
	move.l	key_vector,a0
	move.l	4+16(a0),old_mouse
	move.l	#mouse_event,4+16(a0)
	rts
mouse_close
	move.l	key_vector,a0
	move.l	old_mouse,4+16(a0)
	rts
mouse_event
	move.w	d0,-(sp)
	move.b	(a0),d0
	andi.b	#3,d0
	move.b	d0,mouse_button
	move.b	1(a0),d0
	ext.w	d0
	add.w	d0,mouse_x
	move.b	2(a0),d0
	ext.w	d0
	add.w	d0,mouse_y
	move.w	(sp)+,d0
	rts

; Is there room for the walker at d0, d1?  Then it goes there, and Z = 1.  Its four
; corners need a floor that is not much higher than its own, and a ceiling.
; Changes d0-d5 and a0-a1.
WIDE_TO_SIDE	equ	614			; .3 tile: the near plane cuts no wall
CLIMB		equ	512+64
TALL		equ	1500
DOOR_THICK	equ	128			; to either side
room_at
	move.l	d0,try_x
	move.l	d1,try_y
	asr.l	#8,d0
	asr.l	#8,d1
	add.l	#WIDE_TO_SIDE,d0
	add.l	#WIDE_TO_SIDE,d1
	bsr	floor_at
	bne.s	.no
	sub.l	#2*WIDE_TO_SIDE,d0
	bsr	floor_at
	bne.s	.no
	sub.l	#2*WIDE_TO_SIDE,d1
	bsr	floor_at
	bne.s	.no
	add.l	#2*WIDE_TO_SIDE,d0
	bsr	floor_at
	bne.s	.no
	ifnd	WALK_EMPTY
	bsr.s	thing_at
	bne.s	.no
	endc
	move.l	try_x,pos_x
	move.l	try_y,pos_y
	moveq	#0,d0
.no	rts

	ifnd	WALK_EMPTY
; Does something solid stand at try_x, try_y?  Z = 0: yes.  It does not hold a walker
; who is in it already and leaves.  Changes d0-d5 and a0-a1
STEP_OVER	equ	128
thing_at
	move.l	try_y,d1
	asr.l	#8,d1
	move.l	d1,d2
	lsr.l	#5,d2
	andi.w	#$ffc0,d2
	move.l	try_x,d0
	asr.l	#8,d0
	move.l	d0,d3
	lsr.l	#8,d3
	lsr.l	#3,d3
	or.w	d3,d2				; the tile
	lea	data+PD_SOLIDS,a0
	moveq	#0,d3
	move.w	(a0,d2.w*2),d3
	beq.s	.free
	lea	(a0,d3.l*2),a0
	andi.w	#UNIT-1,d0
	andi.w	#UNIT-1,d1
	move.w	(a0)+,d5
	subq.w	#1,d5
.thing	move.w	d0,d2
	sub.w	(a0),d2
	bpl.s	.plus_x
	neg.w	d2
.plus_x	cmp.w	4(a0),d2
	bge.s	.next
	move.w	d1,d3
	sub.w	2(a0),d3
	bpl.s	.plus_y
	neg.w	d3
.plus_y	cmp.w	6(a0),d3
	bge.s	.next
	move.w	floor_now,d4
	add.w	#STEP_OVER,d4
	cmp.w	10(a0),d4
	bge.s	.next				; it is below the walker
	add.w	#TALL-STEP_OVER,d4
	cmp.w	8(a0),d4
	ble.s	.next				; or above
	bsr.s	.was				; nearer than before?
	blt.s	.stop
.next	lea	12(a0),a0
	dbra	d5,.thing
.free	moveq	#0,d3
	rts
.stop	moveq	#1,d3
	rts

	; N = pos_x, pos_y are not in the thing at a0, or (d2, d3) is nearer to it
.was	movem.l	d0-d1,-(sp)
	move.l	pos_x,d4
	asr.l	#8,d4
	add.w	d4,d0
	move.l	try_x,d4
	asr.l	#8,d4
	sub.w	d4,d0
	sub.w	(a0),d0
	bpl.s	.was_x
	neg.w	d0
.was_x	move.l	pos_y,d4
	asr.l	#8,d4
	add.w	d4,d1
	move.l	try_y,d4
	asr.l	#8,d4
	sub.w	d4,d1
	sub.w	2(a0),d1
	bpl.s	.was_y
	neg.w	d1
.was_y	moveq	#-1,d4
	cmp.w	4(a0),d0
	bge.s	.outside
	cmp.w	6(a0),d1
	bge.s	.outside
	add.w	d2,d3
	add.w	d1,d0
	cmp.w	d0,d3
	bra.s	.compared
.outside
	tst.w	d4
.compared
	movem.l	(sp)+,d0-d1
	rts
	endc

ground						; d0 = floor below the walker
	move.l	pos_x,d0
	move.l	pos_y,d1
	asr.l	#8,d0
	asr.l	#8,d1
	bsr.s	floor_at
	move.w	d2,d0
	rts

; d2 = floor at d0, d1 in units, and Z = 0 if one cannot step there.  Keeps d0-d1.
floor_at
	move.l	d1,d2
	lsr.l	#5,d2				; row * 64
	andi.w	#$ffc0,d2
	move.l	d0,d3
	lsr.l	#8,d3
	lsr.l	#3,d3
	or.w	d3,d2				; the tile
	ext.l	d2
	lsl.l	#5,d2
	lea	data+PD_CELLS,a0
	add.l	d2,a0
	moveq	#0,d2
	move.b	C_KIND(a0),d2
	beq	.shut
	move.w	#UNIT-1,d3			; where in it
	and.w	d0,d3
	move.w	#UNIT-1,d4
	and.w	d1,d4
	moveq	#0,d5
	jmp	(.kinds-2,pc,d2.w*2)
.kinds	bra.s	.flat
	bra.s	.se
	bra.s	.sw
	bra.s	.ne
	bra.s	.nw
	bra.s	.up_n
	bra.s	.up_s
	bra.s	.up_e
	bra.s	.up_w
.sw	eori.w	#UNIT-1,d3			; x + y < a tile
	cmp.w	d3,d4
	bgt	.shut
	bra.s	.flat
.se	cmp.w	d3,d4				; y < x
	bgt	.shut
	bra.s	.flat
.ne	eori.w	#UNIT-1,d3
	cmp.w	d3,d4
	blt	.shut
	bra.s	.flat
.nw	cmp.w	d3,d4
	blt	.shut
	bra.s	.flat
.up_n	move.w	d4,d5
	bra.s	.slope
.up_s	eori.w	#UNIT-1,d4
	move.w	d4,d5
	bra.s	.slope
.up_e	move.w	d3,d5
	bra.s	.slope
.up_w	eori.w	#UNIT-1,d3
	move.w	d3,d5
.slope	lsr.w	#2,d5
.flat	moveq	#0,d2
	move.b	C_LOW(a0),d2
	moveq	#9,d3
	lsl.w	d3,d2
	add.w	d5,d2
	moveq	#0,d3
	move.b	C_BRIDGE(a0),d3
	beq.s	.no_bridge
	lsl.w	#6,d3
	move.w	d3,d4
	sub.w	floor_now,d4
	cmpi.w	#CLIMB,d4
	bgt.s	.no_bridge			; it leads over the walker's head
	cmp.w	d2,d3
	ble.s	.no_bridge
	move.w	d3,d2
.no_bridge
	if	DOORS
	moveq	#0,d3
	move.b	C_DOOR(a0),d3
	beq.s	.no_door
	cmpi.b	#4,(door_state-1,d3.w)
	bhs.s	.no_door
	lsl.w	#4,d3
	lea	data+PD_DOORS-DOOR,a0
	add.w	d3,a0
	move.w	#UNIT-1,d3			; how far from the plane of the door
	and.w	d0,d3
	sub.w	D_X(a0),d3
	muls.w	D_NX(a0),d3
	move.w	#UNIT-1,d4
	and.w	d1,d4
	sub.w	D_Y(a0),d4
	muls.w	D_NY(a0),d4
	add.l	d4,d3
	bpl.s	.this_side
	neg.l	d3
.this_side
	cmpi.l	#DOOR_THICK*16384,d3
	blt.s	.shut
.no_door
	endc
	cmpi.w	#16*512-TALL,d2
	bgt.s	.shut
	move.w	d2,d3
	sub.w	floor_now,d3
	cmpi.w	#CLIMB,d3
	bgt.s	.shut
	moveq	#0,d3
	rts
.shut	moveq	#1,d3
	rts

; -----------------------------------------------------------------------------
; A picture for the DSP.  a5 = HOST, the DSP is idle.
; -----------------------------------------------------------------------------
send_frame
	move.w	step,d0				; the tables that nobody reads now
	andi.w	#1,d0
	move.w	d0,d1
	mulu.w	#TRIANGLES*8,d1
	add.l	#triangle_table,d1
	move.l	d1,table_ptr
	move.l	a5,-(sp)
	bsr	build_view
	move.l	(sp)+,a5
	STAMP	0
	ifd	WALK_LOG
	bsr	log_view
	endc
	moveq	#3,d0
	bsr	dsp_send
	lea	view_matrix,a0
	moveq	#12-1,d1
.matrix	SENDABLE
	move.l	(a0)+,HOST_DATA(a5)
	dbra	d1,.matrix
	move.l	vertex_end,d2
	lea	vertex_memory,a0
	sub.l	a0,d2
	lsr.l	#3,d2				; corners, two words each
	move.l	d2,d0
	bsr	dsp_send
	add.l	d2,d2
	bsr.s	send_words
	move.l	tri_ptr,d2
	lea	tri_memory,a0
	sub.l	a0,d2
	divu.w	#20,d2				; five words each
	ext.l	d2
	move.l	d2,d0
	bsr	dsp_send
	mulu.w	#5,d2
	bsr.s	send_words
	addq.w	#1,step				; of the next one
	rts

; d2 words from a0.  The DSP only stores them, which takes it a third of the time
; that the 68030 needs for one: it is asked before every eighth.
send_words
	move.w	d2,d1
	lsr.w	#3,d1
	bra.s	.next8
.eight	SENDABLE2
	rept	8
	move.l	(a0)+,HOST_DATA(a5)
	endr
.next8	dbra	d1,.eight
	andi.w	#7,d2
	bra.s	.next
.one	SENDABLE
	move.l	(a0)+,HOST_DATA(a5)
.next	dbra	d2,.one
	rts

; -----------------------------------------------------------------------------
; The tiles in view and their surfaces: vertex_memory, tri_memory, table_ptr
;
; a0 this tile in S_, a1 in C_, a2 its south-west corner in P_, a3 queue, a4 its
; end, a5 the next corner for the DSP, d5 the picture's stamp, d7 where the tile
; is: column + 32 * row, from the eye's own at 14, 14
; -----------------------------------------------------------------------------
build_view
	addq.w	#1,picture
	bne.s	.stamped
	move.w	#1,picture			; every 65536 pictures none is known
	lea	points,a0
	move.w	#4096-1,d0
.forget	clr.w	(a0)
	lea	POINT(a0),a0
	dbra	d0,.forget
	lea	seen,a0
	move.w	#4096-1,d0
.unsee	clr.w	(a0)
	addq.l	#SEEN,a0
	dbra	d0,.unsee
	lea	thing_points,a0
	move.w	#THING_POINTS-1,d0
.unsent	clr.l	(a0)+
	dbra	d0,.unsent
.stamped
	; Camera
	move.w	look,d0
	add.w	#128,d0
	asr.w	#8,d0
	move.w	d0,horizon			; so many rows below the middle
	move.w	d0,d1
	add.w	#HEIGHT/2+1,d1			; rows above it, and below
	move.l	#HIGH256,d2
	divu.w	d1,d2
	move.w	d2,row_up
	move.w	#HEIGHT/2+1,d1
	sub.w	d0,d1
	move.l	#HIGH256,d2
	divu.w	d1,d2
	move.w	d2,row_down
	tst.w	d0
	bpl.s	.up
	neg.w	d0
.up	move.w	(data+PD_WHOLE,d0.w*2),whole_now

	move.w	heading,d0
	lsr.w	#4,d0
	lea	data+PD_SINE,a0
	move.w	(a0,d0.w*2),d6			; sine and cosine, 2.14
	move.w	1024*2(a0,d0.w*2),d7
	move.w	d6,view_sin
	move.w	d7,view_cos
	moveq	#0,d0
	move.w	ticks,d0
	divu.w	#ANIM_TIME,d0
	move.w	d0,anim
	move.l	#3*WIDTH*HEIGHT,sprite_room
	lea	view_matrix,a1
	clr.l	(a1)+				; depth: 0, sin, 0, cos
	move.w	d6,d0
	ext.l	d0
	add.l	d0,d0
	move.l	d0,(a1)+
	clr.l	(a1)+
	move.w	d7,d0
	ext.l	d0
	add.l	d0,d0
	move.l	d0,(a1)+
	moveq	#14,d2
	clr.l	(a1)+				; to the right: its factor for y first
	move.w	d6,d0
	muls.w	#LENS_X,d0
	move.w	d7,d1
	muls.w	#LENS_MID,d1
	sub.l	d0,d1
	asr.l	d2,d1
	move.l	d1,(a1)+
	move.w	d7,d0
	muls.w	#LENS_X,d0
	move.w	d6,d1
	muls.w	#LENS_MID,d1
	add.l	d0,d1
	asr.l	d2,d1
	move.l	d1,(a1)+
	clr.l	(a1)+
	clr.l	(a1)+				; down: and the horizon's rows / 1000 of the
	move.w	horizon,d3			; depth
	muls.w	#8389,d3
	asr.l	#8,d3
	move.w	d6,d0
	muls.w	d3,d0
	add.l	#8192,d0
	asr.l	d2,d0
	move.l	d0,(a1)+
	move.l	#-LENS_Y,(a1)+
	move.w	d7,d0
	muls.w	d3,d0
	add.l	#8192,d0
	asr.l	d2,d0
	move.l	d0,(a1)+

	; Heights as the eye sees them, and from which depth on they show
	move.l	pos_z,d0
	asr.l	#8,d0
	add.w	#EYE,d0
	cmpi.w	#16*512-DUCK,d0
	ble.s	.eye
	move.w	#16*512-DUCK,d0
.eye	move.w	d0,eye_z
	neg.w	d0
	lea	heights,a0
	lea	height_words,a1
	lea	need_up,a2
	lea	need_down,a3
	lea	need_floor,a4
	moveq	#17-1,d3
.height	move.w	d0,(a0)+
	moveq	#0,d1
	move.w	d0,d1
	lsr.w	#8,d1
	move.l	d1,(a1)+
	moveq	#0,d1
	move.b	d0,d1
	move.l	d1,(a1)+
	moveq	#0,d1				; what is above, below
	moveq	#0,d2
	move.w	#$7fff,d4			; a floor above the eye never shows
	tst.w	d0
	beq.s	.level
	bmi.s	.below
	move.w	d0,d1
	mulu.w	row_up,d1
	lsr.l	#8,d1
	cmpi.l	#$7fff,d1
	ble.s	.level
	move.w	#$7fff,d1
	bra.s	.level
.below	move.w	d0,d2
	neg.w	d2
	mulu.w	row_down,d2
	lsr.l	#8,d2
	cmpi.l	#$7fff,d2
	ble.s	.near
	move.w	#$7fff,d2
.near	move.w	d2,d4
.level	move.w	d1,(a2)+
	move.w	d2,(a3)+
	move.w	d4,(a4)+
	add.w	#512,d0
	dbra	d3,.height

	; Columns and rows of corners, turned and not: x cos, x sin, x
	move.l	pos_x,d0
	asr.l	#8,d0
	move.l	pos_y,d1
	asr.l	#8,d1
	move.w	#UNIT-1,d2
	and.w	d0,d2
	move.w	#UNIT-1,d3
	and.w	d1,d3
	moveq	#11,d4
	lsr.l	d4,d0
	lsr.l	#5,d1
	andi.w	#$ffc0,d1
	or.w	d0,d1
	move.w	d1,eye_tile
	lea	columns,a0
	bsr	turned
	lea	rows_of,a0
	move.w	d3,d2
	bsr	turned

	; The eye's tile
	lea	vertex_memory,a5
	move.l	#tri_memory,tri_ptr
	move.w	#$7fff,hole_lo
	move.w	#-$7fff,hole_hi
	lea	queue,a3
	lea	queue,a4
	move.w	picture,d5
	moveq	#0,d0
	move.w	eye_tile,d0
	lea	(seen,d0.l*8),a0
	move.w	d5,(a0)
	clr.w	S_LO(a0)
	move.w	#WIDTH,S_HI(a0)
	move.w	d0,(a4)+
	move.w	#AROUND*33,(a4)+

.tile	cmpa.l	a4,a3
	beq	.through
	cmpa.l	#vertex_memory+(VERTICES-VERTEX_ROOM)*8,a5
	bhi	.through
	move.l	tri_ptr,d0
	cmpi.l	#tri_memory+(TRIANGLES-TRIANGLE_ROOM)*20,d0
	bhi	.through
	moveq	#0,d0
	move.w	(a3)+,d0
	move.w	(a3)+,d7
	lea	(seen,d0.l*8),a0
	lsl.l	#5,d0
	lea	data+PD_CELLS,a1
	add.l	d0,a1
	add.l	d0,d0
	lea	points,a2
	add.l	d0,a2

AT	macro					; the corner \1 is known, \2 from d7
	cmp.w	\1+P_STAMP(a2),d5
	beq.s	.known\@
	lea	\1(a2),a6
	move.w	d7,d0
	if	\2
	add.w	#\2,d0
	endc
	bsr	see_point
.known\@
	endm
	AT	K_SW,0
	AT	K_SE,1
	AT	K_NW,32
	AT	K_NE,33

	; d6 = depth of its farthest corner, d4 = is any one not for the DSP
	move.w	K_SW+P_Z(a2),d6
	move.w	K_SE+P_Z(a2),d0
	cmp.w	d6,d0
	ble.s	.far1
	move.w	d0,d6
.far1	move.w	K_NW+P_Z(a2),d0
	cmp.w	d6,d0
	ble.s	.far2
	move.w	d0,d6
.far2	move.w	K_NE+P_Z(a2),d0
	cmp.w	d6,d0
	ble.s	.far3
	move.w	d0,d6
.far3
	; What is in it is nearer than its own surfaces
	ifnd	WALK_EMPTY
	move.l	C_TREE(a1),d0
	beq.s	.no_things
	tst.w	d6
	ble.s	.no_things
	bsr	things
.no_things
	endc
	; The wall across a tile: before the floor and the ceiling that it hides
	move.b	C_KIND(a1),d0
	subq.b	#2,d0
	cmpi.b	#4,d0
	bhs.s	.no_diagonal
	movem.l	d6/a0-a1,-(sp)
	moveq	#0,d1
	move.b	d0,d1
	moveq	#16,d2
	moveq	#16,d3
	move.b	C_WALL(a1),d0
	move.b	C_H(a1),wall_low
	move.b	C_H(a1),wall_low+1
	movem.l	(.across,pc,d1.w*8),a0-a1
	add.l	a2,a0
	add.l	a2,a1
	move.w	P_Z(a0),d4
	cmp.w	P_Z(a1),d4
	bge.s	.deep
	move.w	P_Z(a1),d4
.deep	tst.w	d4
	ble.s	.behind
	bsr	upright
.behind	movem.l	(sp)+,d6/a0-a1
.no_diagonal

	; Light of floor and ceiling: by the depth of the tile's middle
	move.w	K_SW+P_Z(a2),d0
	asr.w	#1,d0
	move.w	K_NE+P_Z(a2),d1
	asr.w	#1,d1
	add.w	d1,d0
	asr.w	#8,d0
	move.l	(data+PD_LIGHT+128*4,d0.w*4),tile_light

	moveq	#0,d0
	move.b	C_TOP(a1),d0
	cmpi.b	#6,C_KIND(a1)
	bhs.s	.is_slope
	cmp.w	(need_floor,d0.w*2),d6
	bgt.s	.floor
	bra	.no_floor
.is_slope
	cmp.w	(need_down,d0.w*2),d6
	ble	.no_floor
.floor	moveq	#0,d0
	move.b	C_FLOOR(a1),d0
	bsr	tile_texture
	move.w	K_SW+P_BAD(a2),d0
	or.w	K_SE+P_BAD(a2),d0
	or.w	K_NE+P_BAD(a2),d0
	or.w	K_NW+P_BAD(a2),d0
	bne.s	.cut_floor
CORNER	macro					; address of corner \1 at height \2 to \3
	lea	\1(a2),a6
	moveq	#0,d4
	move.b	\2,d4
	moveq	#0,\3
	move.w	P_V(a6,d4.w*2),\3
	bne.s	.have\@
	bsr	new_vertex
	move.l	d4,\3
.have\@
	endm
	CORNER	K_SW,C_H(a1),d0
	CORNER	K_SE,C_H+1(a1),d1
	CORNER	K_NE,C_H+2(a1),d2
	CORNER	K_NW,C_H+3(a1),d3
	bsr	square
	bra.s	.no_floor
.cut_floor
	lea	cut_corners,a6
	moveq	#0,d0
CUT	macro					; corner \1 at height \2, U and V \3, \4
	lea	\1(a2),\5
	move.l	\5,(a6)+
	move.b	\2,d0
	move.w	d0,(a6)+
	move.l	#(\3<<16)!\4,(a6)+
	endm
	move.l	a0,-(sp)
	CUT	K_SW,C_H(a1),0,255,a0
	CUT	K_SE,C_H+1(a1),255,255,a0
	CUT	K_NE,C_H+2(a1),255,0,a0
	CUT	K_NW,C_H+3(a1),0,0,a0
	move.l	(sp)+,a0
	bsr	cut_square
.no_floor
	cmp.w	need_up+16*2,d6
	ble	.no_ceiling
	moveq	#CEILING,d0
	bsr	tile_texture
	move.w	K_SW+P_BAD(a2),d0
	or.w	K_SE+P_BAD(a2),d0
	or.w	K_NE+P_BAD(a2),d0
	or.w	K_NW+P_BAD(a2),d0
	bne.s	.cut_ceiling
	CORNER	K_SW,#16,d0
	CORNER	K_NW,#16,d1
	CORNER	K_NE,#16,d2
	CORNER	K_SE,#16,d3
	bsr	square
	bra.s	.no_ceiling
.cut_ceiling
	lea	cut_corners,a6
	moveq	#0,d0
	move.l	a0,-(sp)
	CUT	K_SW,#16,0,255,a0
	CUT	K_NW,#16,255,255,a0
	CUT	K_NE,#16,255,0,a0
	CUT	K_SE,#16,0,0,a0
	move.l	(sp)+,a0
	bsr	cut_square
.no_ceiling

	; The sides that rays leave through
	move.b	(data+PD_AROUND,d7.w),d6
	and.b	C_SIDES(a1),d6

; Side \1 with its left end \2 and right end \3 as seen from inside, their heights
; \4 and \5, the next tile \6 further and \7 in d7
SIDE	macro
	btst	#\1,d6
	beq	.none\@
	move.w	\2+P_Z(a2),d4			; the farther end's depth
	move.w	\3+P_Z(a2),d2
	cmp.w	d2,d4
	bge.s	.far\@
	move.w	d2,d4
.far\@	tst.w	d4
	ble	.none\@				; all behind
	move.w	S_LO(a0),d0
	move.w	S_HI(a0),d1
	cmp.w	\2+P_LO(a2),d0
	bge.s	.lo\@
	move.w	\2+P_LO(a2),d0
.lo\@	cmp.w	\3+P_HI(a2),d1
	ble.s	.hi\@
	move.w	\3+P_HI(a2),d1
.hi\@	cmp.w	d1,d0
	bge	.none\@				; nothing of it in these columns
	btst	#\1,C_WALLS(a1)
	bne.s	.wall\@
	move.w	d7,d2
	add.w	#\7,d2
	tst.b	(data+PD_AROUND,d2.w)
	beq.s	.beyond\@
	lea	\6*SEEN(a0),a6
	cmp.w	(a6),d5
	beq.s	.known\@
	move.w	d5,(a6)+
	move.w	d0,(a6)+
	move.w	d1,(a6)+
	move.w	(a6),(a4)+
	move.w	d2,(a4)+
	bra.s	.step\@
.known\@ cmp.w	S_LO(a6),d0
	bge.s	.same\@
	move.w	d0,S_LO(a6)
.same\@	cmp.w	S_HI(a6),d1
	ble.s	.step\@
	move.w	d1,S_HI(a6)
.step\@	btst	#\1,C_STEPS(a1)
	beq.s	.none\@
	move.b	C_STEP_H+\1*2(a1),d2
	move.b	C_STEP_H+\1*2+1(a1),d3
	move.b	C_STEP_TEX+\1(a1),d0
	bra.s	.put\@
.beyond\@
	cmp.w	hole_lo,d0
	bge.s	.wide\@
	move.w	d0,hole_lo
.wide\@	cmp.w	hole_hi,d1
	ble.s	.none\@
	move.w	d1,hole_hi
	bra.s	.none\@
.wall\@	moveq	#16,d2
	moveq	#16,d3
	move.b	C_WALL(a1),d0
.put\@	movem.l	a0-a1,-(sp)
	move.b	\4(a1),wall_low
	move.b	\5(a1),wall_low+1
	lea	\2(a2),a0
	lea	\3(a2),a1
	bsr	upright
	movem.l	(sp)+,a0-a1
.none\@
	endm
	SIDE	NORTH,K_NW,K_NE,C_H+3,C_H+2,64,32
	SIDE	SOUTH,K_SE,K_SW,C_H+1,C_H,-64,-32
	SIDE	EAST,K_NE,K_SE,C_H+2,C_H+1,1,1
	SIDE	WEST,K_SW,K_NW,C_H,C_H+3,-1,-1

	bra	.tile
.across	dc.l	K_SW,K_NE,K_NW,K_SE,K_SE,K_NW,K_NE,K_SW

.through
	move.l	a5,vertex_end
	cmpa.l	#vertex_memory,a5		; the DSP's loops do not take none
	bne.s	.some
	clr.l	(a5)+
	clr.l	(a5)+
	move.l	a5,vertex_end
.some	move.l	tri_ptr,a0
	cmpa.l	#tri_memory,a0
	bne.s	.drawn
	moveq	#3-1,d0
.none	move.l	#DSP_XPROJ,(a0)+
	dbra	d0,.none
	clr.l	(a0)+
	clr.l	(a0)+
	move.l	a0,tri_ptr
.drawn	move.w	step,d0				; for clear_page
	andi.w	#1,d0
	move.w	hole_lo,(hole_of,d0.w*4)
	move.w	hole_hi,(hole_of+2,d0.w*4)
	move.w	horizon,d1			; in these rows
	add.w	#HOLE_FIRST,d1
	move.w	d1,d2
	add.w	#HOLE_ROWS,d2
	tst.w	d1
	bpl.s	.top
	moveq	#0,d1
.top	cmpi.w	#HEIGHT,d2
	ble.s	.bottom
	move.w	#HEIGHT,d2
.bottom	sub.w	d1,d2
	move.w	d1,(hole_rows,d0.w*4)
	move.w	d2,(hole_rows+2,d0.w*4)
	rts

; Table a0: 30 corners of tiles, the eye's own from AROUND on, d2 = the eye's
; place in its tile: along the axis * cos, * sin, both << 16, and << 8
turned
	movem.l	d3-d4,-(sp)
	move.w	#-AROUND*UNIT,d0
	sub.w	d2,d0
	move.w	d0,d1
	ext.l	d1
	lsl.l	#8,d1
	move.w	d0,d2
	muls.w	d7,d0
	lsl.l	#2,d0
	muls.w	d6,d2
	lsl.l	#2,d2
	move.w	d7,d3				; a tile further
	ext.l	d3
	moveq	#13,d4
	lsl.l	d4,d3
	move.w	d6,a1
	move.l	a1,d6
	lsl.l	d4,d6
	moveq	#2*AROUND+2-1,d4
.next	move.l	d0,(a0)+
	move.l	d2,(a0)+
	move.l	d1,(a0)+
	addq.l	#4,a0
	add.l	d3,d0
	add.l	d6,d2
	add.l	#UNIT<<8,d1
	dbra	d4,.next
	move.w	a1,d6
	movem.l	(sp)+,d3-d4
	rts

; Corner d0 (as d7) in P_ at a6, seen by the camera.  Changes d0-d4 and a6.
see_point
	move.w	d5,(a6)
	move.w	d0,d1
	andi.w	#31,d0
	lsl.w	#4,d0
	lsr.w	#1,d1
	andi.w	#$fff0,d1
	move.l	a1,-(sp)
	move.l	a0,-(sp)
	lea	(columns,d0.w),a0
	lea	(rows_of,d1.w),a1
	move.l	8(a0),P_XW(a6)
	move.l	8(a1),P_YW(a6)
	move.l	(a0),d3
	sub.l	4(a1),d3
	swap	d3				; to the right
	move.l	4(a0),d2
	add.l	(a1),d2				; ahead
	move.l	(sp)+,a0
	move.l	(sp)+,a1
	move.w	d3,P_X(a6)
	tst.l	d2
	ble.s	.behind
	swap	d2
	tst.w	d2
	bne.s	.ahead
	moveq	#1,d2				; next to nothing is still ahead
.ahead	move.w	d2,P_Z(a6)
	move.w	d3,d0
	muls.w	#LENS,d0			; its column
	divs.w	d2,d0
	bvs.s	.aside
	cmpi.w	#8000,d0
	bgt.s	.right
	cmpi.w	#-8000,d0
	blt.s	.left
.column	add.w	#CENTRE-1,d0
	move.w	d0,P_LO(a6)
	addq.w	#3,d0
	move.w	d0,P_HI(a6)
	; The DSP wants it ahead, and not too far aside
	moveq	#1,d0
	cmp.w	whole_now,d2
	blt.s	.bad
	move.w	d2,d1
	mulu.w	#SIDE8,d1
	lsr.l	#3,d1
	ext.l	d3
	bpl.s	.plus
	neg.l	d3
.plus	cmp.l	d1,d3
	bgt.s	.bad
	moveq	#0,d0
.bad	move.w	d0,P_BAD(a6)
	bra.s	.clear
.aside	tst.w	d3
	bmi.s	.left
.right	move.w	#8000,d0
	bra.s	.column
.left	move.w	#-8000,d0
	bra.s	.column
.behind	swap	d2
	move.w	d2,P_Z(a6)
	move.w	#-$7fff,P_LO(a6)
	move.w	#$7fff,P_HI(a6)
	move.w	#1,P_BAD(a6)
.clear	lea	P_V(a6),a6			; no height of it has gone out yet
	rept	8
	clr.l	(a6)+
	endr
	clr.w	(a6)
	rts

; Corner a6 at height d4 goes to the DSP: d4 = its address there
new_vertex
	move.l	d0,-(sp)
	move.l	P_XW(a6),d0
	or.l	(height_words,d4.w*8),d0
	move.l	d0,(a5)+
	move.l	P_YW(a6),d0
	or.l	(height_words+4,d4.w*8),d0
	move.l	d0,(a5)+
	move.l	a5,d0
	sub.l	#vertex_memory+8-2*DSP_XPROJ,d0
	lsr.l	#1,d0				; four words there for eight bytes here
	move.w	d0,P_V(a6,d4.w*2)
	move.l	d0,d4
	move.l	(sp)+,d0
	rts

; Texture d0 (its number is the low byte) in the light of the tile
tile_texture
	andi.w	#$ff,d0
	move.l	(data+PD_PLACE,d0.w*4),d0
	if	DIRECT
	add.l	d0,d0
	add.l	tile_light,d0
	add.l	#lit_texels,d0
	else
	add.l	#data+PD_TEXELS,d0
	move.l	tile_light,quad_colours
	add.l	#data+PD_CLUTS,quad_colours
	endc
	move.l	d0,quad_texels
	rts

; A whole texture on the corners d0-d3: left and right below, right and left above.
; UV are quarters of a texel.
square
	move.l	#$0000ffff,uv_low		; V of the corners 3, 2, 1, 0
quad					; the same with V in uv_low
	move.l	tri_ptr,a6
	move.l	d2,(a6)+			; the DSP wants them turned round
	move.l	d1,(a6)+
	move.l	d0,(a6)+
	move.l	#$ffff00,(a6)+
	move.l	uv_low,d1
	move.l	d1,(a6)+			; the host port takes the low three
	move.l	d3,(a6)+
	move.l	d2,(a6)+
	move.l	d0,(a6)+
	move.l	#$00ff00,(a6)+
	move.l	d1,d0
	lsr.l	#8,d0
	move.b	d1,d0
	move.l	d0,(a6)+
	move.l	a6,tri_ptr
	move.l	table_ptr,a6
	move.l	quad_texels,d0
	if	DIRECT
	addq.l	#4,a6
	move.l	d0,(a6)+
	addq.l	#4,a6
	move.l	d0,(a6)+
	else
	move.l	quad_colours,d1
	move.l	d1,(a6)+
	move.l	d0,(a6)+
	move.l	d1,(a6)+
	move.l	d0,(a6)+
	endc
	move.l	a6,table_ptr
	rts

; An upright surface from the corner a0 on the left to a1, from wall_low to the
; heights d2 and d3 (bytes; low bytes of words that are else 0 or 16), with texture
; d0, whose farther end is at depth d4.  The texture begins again at every fourth
; height, counted from the ceiling: a piece for each.  Keeps d5-d7, a2-a4.
upright
	movem.l	d5-d7/a2-a4,-(sp)
	andi.w	#$ff,d2
	andi.w	#$ff,d3
	move.w	d2,d5
	move.w	d3,d6
	move.w	P_Z(a0),d1			; light by the depth of its middle
	asr.w	#1,d1
	move.w	P_Z(a1),d2
	asr.w	#1,d2
	add.w	d2,d1
	asr.w	#8,d1
	move.l	(data+PD_LIGHT+128*4,d1.w*4),tile_light
	bsr	tile_texture
	move.w	P_BAD(a0),d0
	or.w	P_BAD(a1),d0
	move.w	d0,a4				; must it be cut?
	move.w	d4,a3				; depth
	moveq	#16,d7				; the piece's upper end
	move.w	d5,d0
	cmp.w	d6,d0
	bge.s	.highest
	move.w	d6,d0
.highest
	subq.w	#4,d7				; the first one that has any of it
	cmp.w	d7,d0
	ble.s	.highest
	addq.w	#4,d7
	bra.s	.piece

.lower	subq.w	#4,d7
.piece	moveq	#0,d0				; d0-d3: its corners' heights
	move.b	wall_low,d0
	moveq	#0,d1
	move.b	wall_low+1,d1
	cmp.w	d7,d0
	blt.s	.some
	cmp.w	d7,d1
	bge	.end				; below the floor on both sides
.some	move.w	d5,d3
	cmp.w	d7,d3
	ble.s	.top3
	move.w	d7,d3
.top3	move.w	d6,d2
	cmp.w	d7,d2
	ble.s	.top2
	move.w	d7,d2
.top2	move.w	d7,d4
	subq.w	#4,d4
	cmp.w	d4,d0
	bge.s	.low0
	move.w	d4,d0
.low0	cmp.w	d4,d1
	bge.s	.low1
	move.w	d4,d1
.low1	cmp.w	d0,d3				; a slope may leave one end nothing
	bge.s	.left
	move.w	d0,d3
.left	cmp.w	d1,d2
	bge.s	.right
	move.w	d1,d2
.right	move.w	a3,d4
	cmp.w	d0,d1				; above the picture?
	blt.s	.by1
	cmp.w	(need_up,d0.w*2),d4
	bra.s	.above
.by1	cmp.w	(need_up,d1.w*2),d4
.above	ble.s	.lower
	cmp.w	d2,d3				; below it?  Then so is the rest
	bgt.s	.by3
	cmp.w	(need_down,d2.w*2),d4
	bra.s	.below
.by3	cmp.w	(need_down,d3.w*2),d4
.below	ble	.end
	move.w	a4,d4
	bne	.cut

TEXEL_ROW macro					; V at height \1 to place \2 of uv_low
	move.w	d7,d4
	sub.w	\1,d4
	move.b	(fourths,pc,d4.w),uv_low+\2
	endm
	TEXEL_ROW d3,0
	TEXEL_ROW d2,1
	TEXEL_ROW d1,2
	TEXEL_ROW d0,3
UPON	macro					; corner of a wall: \1 its point, \2 height
	move.w	\2,d4				; and result
	moveq	#0,\2
	move.w	P_V(\1,d4.w*2),\2
	bne.s	.have\@
	move.l	\1,a6
	bsr	new_vertex
	move.l	d4,\2
.have\@
	endm
	UPON	a0,d0
	UPON	a1,d1
	UPON	a1,d2
	UPON	a0,d3
	bsr	quad
	bra	.lower

.cut	lea	cut_corners,a6
HALF	macro					; corner \1 at height \2, U \3
	move.l	\1,(a6)+
	move.w	\2,(a6)+
	move.w	#\3,(a6)+
	move.w	d7,d4
	sub.w	\2,d4
	lsl.w	#6,d4
	cmpi.w	#255,d4
	ble.s	.fits\@
	move.w	#255,d4
.fits\@	move.w	d4,(a6)+
	endm
	HALF	a0,d0,0
	HALF	a1,d1,255
	HALF	a1,d2,255
	HALF	a0,d3,0
	bsr.s	cut_square
	bra	.lower
.end	movem.l	(sp)+,d5-d7/a2-a4
	rts

fourths	dc.b	0,64,128,192,255,0		; V so many heights below the upper end

; -----------------------------------------------------------------------------
; A surface near the eye: what lies ahead of the near plane and between two planes
; to the sides that are farther apart than the picture is wide.  cut_corners: per
; corner its point, height, U and V.  A new corner is on the line from the one that
; stays, so two surfaces with the same edge cut it at the same place.
; -----------------------------------------------------------------------------
Q_X		equ	0			; a corner: words relative to the eye,
Q_Y		equ	2
Q_H		equ	4
Q_U		equ	6
Q_V		equ	8
Q_RIGHT		equ	10			; as the camera sees it,
Q_AHEAD		equ	12
Q_IN		equ	14			; and how far inside the plane
CORNER_BYTES	equ	16

cut_square
	movem.l	d0-d7/a0-a4,-(sp)
	lea	cut_corners,a0
	lea	cut_a,a1
	moveq	#4-1,d7
.corner	move.l	(a0)+,a2
	move.l	P_XW(a2),d0
	asr.l	#8,d0
	move.w	d0,(a1)+
	move.l	P_YW(a2),d0
	asr.l	#8,d0
	move.w	d0,(a1)+
	move.w	(a0)+,d0
	move.w	(heights,d0.w*2),(a1)+
	move.l	(a0)+,(a1)+
	move.w	P_X(a2),(a1)+
	move.w	P_Z(a2),d0
	move.w	d0,(a1)+
	sub.w	#NEAR,d0
	move.w	d0,(a1)+
	dbra	d7,.corner
	moveq	#4,d7
	bra	cut_some
cut_polygon					; the same with the d7 corners in cut_a
	movem.l	d0-d7/a0-a4,-(sp)
	tst.b	doubled				; one still too near, as a door that swings
	beq.s	cut_some			; past the eye: all of it twice as far and as
.nearer	lea	cut_a,a0			; large again, as long as it fits.  Then no
	move.w	d7,d1				; difference of two corners is above 32764
	subq.w	#1,d1
	moveq	#0,d6				; is one too near?
.corner	movem.w	Q_X(a0),d2-d4
	add.w	#8191,d2
	add.w	#8191,d3
	add.w	#8191,d4
	cmpi.w	#2*8191,d2
	bhi.s	cut_some
	cmpi.w	#2*8191,d3
	bhi.s	cut_some
	cmpi.w	#2*8191,d4
	bhi.s	cut_some
	or.w	Q_IN(a0),d6
	lea	CORNER_BYTES(a0),a0
	dbra	d1,.corner
	tst.w	d6
	bpl.s	cut_some
	lea	cut_a,a0
	move.w	d7,d1
	subq.w	#1,d1
.twice	movem.w	Q_X(a0),d2-d4
	add.w	d2,d2
	add.w	d3,d3
	add.w	d4,d4
	movem.w	d2-d4,Q_X(a0)
	movem.w	Q_RIGHT(a0),d2-d3
	add.w	d2,d2
	add.w	d3,d3
	move.w	d3,d4
	sub.w	#NEAR,d4
	movem.w	d2-d4,Q_RIGHT(a0)
	lea	CORNER_BYTES(a0),a0
	dbra	d1,.twice
	bra.s	.nearer
cut_some
	lea	cut_a,a0
	lea	cut_b,a1
	bsr	cut_plane
	beq	.nothing
	moveq	#-1,d6
	bsr	.sides
	bsr	cut_plane
	beq	.nothing
	moveq	#0,d6
	bsr	.sides
	bsr	cut_plane
	beq	.nothing

	move.l	a0,a2				; near ones may reach too far up or down
	move.w	d7,d0
	subq.w	#1,d0
	move.w	whole_now,d1
	tst.b	doubled				; twice as far and as large: that does not
	beq.s	.near				; hold for them
	move.w	#$7fff,d1
.near	cmp.w	Q_AHEAD(a2),d1
	bgt.s	.high
	lea	CORNER_BYTES(a2),a2
	dbra	d0,.near
	bra.s	.whole
.high	moveq	#-1,d6
	bsr	.tall
	bsr	cut_plane
	beq	.nothing
	moveq	#0,d6
	bsr	.tall
	bsr	cut_plane
	beq	.nothing
.whole
	move.l	a0,-(sp)			; its corners go out
	lea	cut_at,a1
	move.w	d7,d6
	subq.w	#1,d6
.out	move.w	Q_X(a0),d0
	ext.l	d0
	lsl.l	#8,d0
	move.w	Q_Y(a0),d1
	ext.l	d1
	lsl.l	#8,d1
	move.w	Q_H(a0),d2
	move.b	d2,d1
	lsr.w	#8,d2
	move.b	d2,d0
	move.l	d0,(a5)+
	move.l	d1,(a5)+
	move.l	a5,d0
	sub.l	#vertex_memory+8-2*DSP_XPROJ,d0
	lsr.l	#1,d0
	move.l	d0,(a1)+
	lea	CORNER_BYTES(a0),a0
	dbra	d6,.out

	move.l	(sp)+,a0			; and a fan of triangles
	lea	cut_at,a1
	move.l	tri_ptr,a2
	move.l	table_ptr,a3
	move.l	(a1)+,d3			; all from the first one
	or.l	hole_bit,d3
	move.w	Q_U(a0),d4
	move.w	Q_V(a0),d5
	lea	CORNER_BYTES(a0),a0
	subq.w	#3,d7
.fan	move.l	4(a1),(a2)+
	move.l	(a1)+,(a2)+
	move.l	d3,(a2)+
	moveq	#0,d0
	move.w	CORNER_BYTES+Q_U(a0),d0
	lsl.l	#8,d0
	move.b	Q_U+1(a0),d0
	lsl.l	#8,d0
	move.b	d4,d0
	move.l	d0,(a2)+
	moveq	#0,d0
	move.w	CORNER_BYTES+Q_V(a0),d0
	lsl.l	#8,d0
	move.b	Q_V+1(a0),d0
	lsl.l	#8,d0
	move.b	d5,d0
	move.l	d0,(a2)+
	move.l	quad_colours,(a3)+
	move.l	quad_texels,(a3)+
	lea	CORNER_BYTES(a0),a0
	dbra	d7,.fan
	move.l	a2,tri_ptr
	move.l	a3,table_ptr
.nothing
	movem.l	(sp)+,d0-d7/a0-a4
	rts

; How far the d7 corners at a0 are inside the plane at the right (d6 < 0) or left
.sides	movem.l	d7/a0,-(sp)
	subq.w	#1,d7
.side	move.w	Q_AHEAD(a0),d0
	muls.w	#SIDE8,d0
	asr.l	#3,d0
	move.w	Q_RIGHT(a0),d1
	ext.l	d1
	tst.w	d6
	bpl.s	.plus
	neg.l	d1
.plus	add.l	d1,d0
	asr.l	#1,d0				; halves, for they are to fit a word
	move.w	d0,Q_IN(a0)
	lea	CORNER_BYTES(a0),a0
	dbra	d7,.side
	movem.l	(sp)+,d7/a0
	rts

; The same for the plane above (d6 < 0) or below: STEEP times the depth
.tall	movem.l	d7/a0,-(sp)
	subq.w	#1,d7
.one	move.w	Q_AHEAD(a0),d0
	mulu.w	#STEEP,d0
	move.w	Q_H(a0),d1
	ext.l	d1
	tst.w	d6
	bpl.s	.up
	neg.l	d1
.up	add.l	d1,d0
	asr.l	#2,d0				; quarters, to fit a word
	move.w	d0,Q_IN(a0)
	lea	CORNER_BYTES(a0),a0
	dbra	d7,.one
	movem.l	(sp)+,d7/a0
	rts

; The d7 corners at a0 without those outside the plane: d7 = how many, a0 where
; they are, a1 the other place.  Z = nothing is left
cut_plane
	move.l	a0,a2
	move.w	d7,d0
	subq.w	#1,d0
	moveq	#0,d1
	moveq	#-1,d2
.look	move.w	Q_IN(a2),d3
	or.w	d3,d1
	and.w	d3,d2
	lea	CORNER_BYTES(a2),a2
	dbra	d0,.look
	tst.w	d1
	bpl	.left				; all are inside
	tst.w	d2
	bpl.s	.some
	moveq	#0,d7
	rts
.some	movem.l	a0-a1,-(sp)
	move.w	d7,d0				; the first one once more at the end
	lsl.w	#4,d0
	lea	(a0,d0.w),a2
	movem.l	(a0),d1-d4
	movem.l	d1-d4,(a2)
	subq.w	#1,d7
	moveq	#0,d6				; those that stay
.next	tst.w	Q_IN(a0)
	bmi.s	.out
	movem.l	(a0),d1-d4
	movem.l	d1-d4,(a1)
	lea	CORNER_BYTES(a1),a1
	addq.w	#1,d6
	tst.w	CORNER_BYTES+Q_IN(a0)
	bpl.s	.done
	move.l	a0,a2				; from this one to the next
	lea	CORNER_BYTES(a0),a3
	bra.s	.between
.out	tst.w	CORNER_BYTES+Q_IN(a0)
	bmi.s	.done
	lea	CORNER_BYTES(a0),a2		; from the next to this one
	move.l	a0,a3
.between
	move.w	Q_IN(a2),d3
	beq.s	.done				; it lies on the plane itself: is there
	move.w	d3,d4
	sub.w	Q_IN(a3),d4
	moveq	#7-1,d5
.word	move.w	(a2)+,d0
	move.w	(a3)+,d1
	sub.w	d0,d1
	muls.w	d3,d1
	divs.w	d4,d1
	add.w	d1,d0
	move.w	d0,(a1)+
	dbra	d5,.word
	clr.w	(a1)+
	addq.w	#1,d6
.done	lea	CORNER_BYTES(a0),a0
	dbra	d7,.next
	movem.l	(sp)+,a0-a1
	exg	a0,a1
	move.w	d6,d7
	cmpi.w	#3,d7
	bhs.s	.left
	moveq	#0,d7
.left	tst.w	d7
	rts

; -----------------------------------------------------------------------------
; Give a page back what no surface will cover: columns with tiles too far away
; -----------------------------------------------------------------------------
clear_page
	move.w	drawn_step,d0
	andi.w	#1,d0
	move.w	d0,d1
	mulu.w	#TRIANGLES*8,d1
	add.l	#triangle_table,d1
	move.l	d1,draw_table
	move.w	(hole_of,d0.w*4),d1
	move.w	(hole_of+2,d0.w*4),d2
	sub.w	d1,d2
	ble.s	.none
	move.l	draw_base,a0
	move.w	(hole_rows,d0.w*4),d3
	mulu.w	#LINE_BYTES,d3
	add.l	d3,a0
	lea	(a0,d1.w*2),a0
	move.w	#LINE_BYTES,d3
	sub.w	d2,d3
	sub.w	d2,d3
	subq.w	#1,d2
	move.w	(hole_rows+2,d0.w*4),d4
	subq.w	#1,d4
.row	move.w	d2,d1
.pixel	clr.w	(a0)+
	dbra	d1,.pixel
	add.w	d3,a0
	dbra	d4,.row
.none	rts

	include	"walk_things.s"

front_points
music_open
music_switch
music_start
music_fill_from
	rts
music_where
	moveq	#-1,d0
	rts
music_close
	ifd	WALK_LOG
	clr.w	-(sp)
	pea	name_log
	move.w	#60,-(sp)
	trap	#1
	addq.l	#8,sp
	move.w	d0,d3
	pea	walk_log
	move.l	log_at,d0
	sub.l	#walk_log,d0
	move.l	d0,-(sp)
	move.w	d3,-(sp)
	move.w	#64,-(sp)
	trap	#1
	lea	12(sp),sp
	move.w	d3,-(sp)
	move.w	#62,-(sp)
	trap	#1
	addq.l	#4,sp
	endc
	ifd	WALK_LIST
	clr.w	-(sp)
	pea	name_list
	move.w	#60,-(sp)
	trap	#1
	addq.l	#8,sp
	move.w	d0,d3
	pea	walk_list
	move.l	#(VERTICES*2+TRIANGLES*5)*4,-(sp)
	move.w	d3,-(sp)
	move.w	#64,-(sp)
	trap	#1
	lea	12(sp),sp
	move.w	d3,-(sp)
	move.w	#62,-(sp)
	trap	#1
	addq.l	#4,sp
	endc
	rts

	ifd	WALK_LOG
LOG_MOST	equ	2000
LOG		equ	18+2+32
log_view					; x, y, height of the eye, heading, corners, triangles,
							; horizon, the creatures' picture, the doors
	move.l	log_at,a0
	cmpa.l	#walk_log+LOG_MOST*LOG,a0
	bhs.s	.full
	move.l	pos_x,(a0)+
	move.l	pos_y,(a0)+
	move.w	eye_z,(a0)+
	move.w	heading,(a0)+
	move.l	vertex_end,d0
	sub.l	#vertex_memory,d0
	lsr.l	#3,d0
	move.w	d0,(a0)+
	move.l	tri_ptr,d0
	sub.l	#tri_memory,d0
	divu.w	#20,d0
	move.w	d0,(a0)+
	move.w	horizon,(a0)+
	move.w	anim,(a0)+
	lea	door_state,a1
	moveq	#32/4-1,d0
.doors	move.l	(a1)+,(a0)+
	dbra	d0,.doors
	move.l	a0,log_at
	ifd	WALK_LIST
	cmpi.w	#WALK_LIST,step
	bne.s	.full
	lea	vertex_memory,a0		; and vertex_memory and tri_memory of one
	lea	walk_list,a1			; picture
	move.w	#VERTICES*2+TRIANGLES*5-1,d0
.list	move.l	(a0)+,(a1)+
	dbra	d0,.list
	endc
.full	rts
name_log	dc.b	"WALK.LOG",0
	ifd	WALK_LIST
name_list	dc.b	"WALK.LST",0
	endc
	even
	endc
	if	DIRECT
text_wait	dc.b	"Lighting the textures...",13,10,0
	even
	endc

	bss
	cnop	0,4
draw_table	ds.l	1			; of the picture being drawn
table_ptr	ds.l	1			; of the one being built
tri_ptr		ds.l	1
vertex_end	ds.l	1
quad_texels	ds.l	1
quad_colours	ds.l	1
tile_light	ds.l	1
uv_low		ds.l	1
hole_of		ds.w	2*2			; columns, first and after the last
hole_rows	ds.w	2*2			; rows, first and how many
old_mouse	ds.l	1
try_x		ds.l	1
try_y		ds.l	1
view_matrix	ds.l	12
height_words	ds.l	17*2
columns		ds.l	(2*AROUND+2)*4
rows_of		ds.l	(2*AROUND+2)*4
cut_corners	ds.b	4*10
	cnop	0,4
cut_a		ds.b	16*CORNER_BYTES			; MOST_CORNERS in things.py, one more for
cut_b		ds.b	16*CORNER_BYTES			; each plane, and the first one again
cut_at		ds.l	16
key_script	ds.l	1
log_at		ds.l	1
heights		ds.w	17
need_up		ds.w	17
need_down	ds.w	17
need_floor	ds.w	17
speed_ahead	ds.w	1
speed_aside	ds.w	1
speed_turn	ds.w	1
heading		ds.w	1
mouse_x		ds.w	1			; moves not yet used
mouse_y		ds.w	1
look		ds.w	1			; the horizon, rows << 8, and
horizon		ds.w	1			; whole ones of this picture
row_up		ds.w	1			; depth of what is in the first row, by
row_down	ds.w	1			; its height * 256; in the last one
whole_now	ds.w	1			; nearer than this: to be cut
floor_now	ds.w	1
eye_z		ds.w	1
eye_tile	ds.w	1
picture		ds.w	1
hole_lo		ds.w	1
hole_hi		ds.w	1
key_step	ds.w	1
wall_low	ds.b	2
	cnop	0,4
queue		ds.w	2*1024
seen		ds.b	4096*SEEN
points		ds.b	4096*POINT
vertex_memory	ds.l	VERTICES*2
tri_memory	ds.l	TRIANGLES*5
	if	DIRECT
lit_texels	ds.b	16*LIGHT_BYTES
	endc
	ifd	WALK_LOG
walk_log	ds.b	LOG_MOST*LOG
	ifd	WALK_LIST
walk_list	ds.l	VERTICES*2+TRIANGLES*5
	endc
	endc
	text
