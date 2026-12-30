; -----------------------------------------------------------------------------
; What stands and lies in the tiles: things.py has a tree for each tile.  Part of
; walk.s.  Target artefact: no DOS counterpart; how the objects look follows the
; original (analysis/data-formats.md), what one can do with them does not.
;
; A tree is walked from the eye on, so its surfaces go to the DSP the nearest first,
; before those of the tile, which are all farther away.  Pictures have see-through
; texels: they hide nothing and the 68030 draws them last (draw_persp.s, LATER).
; -----------------------------------------------------------------------------
N_NORMAL	equ	2			; a node: 1, its plane,
N_DIST		equ	8
N_FRONT		equ	12			; what is in front of it and behind it,
N_BACK		equ	16
N_SAME		equ	20			; its faces that look to the front, and
N_OTHER		equ	24			; to the back.  A leaf: 0, how many pictures
B_X		equ	0			; a picture's place in the tile
B_Y		equ	2
B_Z		equ	4
B_CUT		equ	6			; a bit per side where it goes on in the next tile
B_WHAT		equ	8			; its number, or with bit 31 a creature
BILL		equ	12
PIC_AT		equ	0			; a picture: its texels (bit 31: some change
						; the colour behind them),
PIC_LEFT	equ	4			; how far it goes from its place, in units,
PIC_RIGHT	equ	6
PIC_UP		equ	8
PIC_DOWN	equ	10
PIC_U		equ	12			; and in halves of a texel
PIC_V		equ	14
PIC_TEXEL	equ	16			; a texel's width in units
PICTURE		equ	18
THING_VERTICES	equ	VERTICES-350		; the rest is for the tiles
THING_TRIANGLES	equ	TRIANGLES-250
ANIM_TIME	equ	20			; placeholders: steps of 10 ms per picture of a
DOOR_TIME	equ	10			; creature, and per position of a door
DOOR_REACH	equ	3072			; from how far one can use it
DOOR_NEAR	equ	1400			; it does not close on the walker

; The things in the tile at a1, a2, whose trees are at d0.  Keeps d5-d7 and a0-a4
things
	movem.l	d5-d7/a0-a4,-(sp)
	move.l	S_LO(a0),tile_columns		; and S_HI
	move.l	P_XW(a2),d1
	asr.l	#8,d1
	move.w	d1,tile_x
	neg.w	d1
	move.w	d1,eye_x
	move.l	P_YW(a2),d1
	asr.l	#8,d1
	move.w	d1,tile_y
	neg.w	d1
	move.w	d1,eye_y
	move.w	K_SW+P_BAD(a2),d1
	or.w	K_SE+P_BAD(a2),d1
	or.w	K_NE+P_BAD(a2),d1
	or.w	K_NW+P_BAD(a2),d1
	move.w	d1,tile_bad
	move.w	tile_x,d1			; is it near enough for cut_corner to double?
	add.w	#3*UNIT,d1
	cmpi.w	#5*UNIT+1,d1
	scs	d2
	move.w	tile_y,d1
	add.w	#3*UNIT,d1
	cmpi.w	#5*UNIT+1,d1
	scs	d1
	and.b	d1,d2
	move.b	d2,can_double
	move.w	K_SW+P_Z(a2),d1			; its light, as for the floor
	asr.w	#1,d1
	move.w	K_NE+P_Z(a2),d2
	asr.w	#1,d2
	add.w	d2,d1
	moveq	#0,d2				; faces thinner than .6 pixels are left out
	tst.w	d1
	ble.s	.fine
	move.w	d1,d2
	mulu.w	#(6*65536/10)/LENS,d2
	swap	d2
.fine	move.w	d2,thing_fine
	asr.w	#8,d1
	move.l	(data+PD_LIGHT+128*4,d1.w*4),d2
	if	DIRECT
	add.l	#lit_texels,d2
	else
	add.l	#data+PD_CLUTS,d2
	endc
	move.l	d2,solid_light
	moveq	#0,d2
	move.w	(data+PD_SHADE+128*2,d1.w*2),d2
	add.l	#data+PD_CLUTS,d2
	move.l	d2,hole_light
	bclr	#31,d0
	beq.s	.root
	lea	data+PD_TREES,a1		; one tree for each position of the door
	add.l	d0,a1
	move.w	(a1),d1
	moveq	#0,d2
	move.b	(door_state,d1.w),d2
	move.l	4(a1,d2.w*4),d0
.root	bsr.s	visit_at
	clr.l	hole_bit
	movem.l	(sp)+,d5-d7/a0-a4
	rts

visit_at
	lea	data+PD_TREES,a1
	add.l	d0,a1
visit	tst.w	(a1)
	beq	leaf
	movem.w	N_NORMAL(a1),d0-d2
	muls.w	eye_x,d0
	muls.w	eye_y,d1
	muls.w	eye_z,d2
	add.l	d1,d0
	add.l	d2,d0
	sub.l	N_DIST(a1),d0
	bmi.s	.behind
	move.l	N_BACK(a1),-(sp)
	move.l	N_SAME(a1),-(sp)
	move.l	N_FRONT(a1),d0
	bra.s	.near
.behind	move.l	N_FRONT(a1),-(sp)
	move.l	N_OTHER(a1),-(sp)
	move.l	N_BACK(a1),d0
.near	beq.s	.own
	bsr.s	visit_at
.own	move.l	(sp)+,d0
	beq.s	.far
	bsr.s	faces
.far	move.l	(sp)+,d0
	bne.s	visit_at
	rts

THING_ROOM macro				; to \1 if there is none
	cmpa.l	#vertex_memory+THING_VERTICES*8,a5
	bhs	\1
	cmpi.l	#tri_memory+THING_TRIANGLES*20,tri_ptr
	bhs	\1
	endm
SEND_POINT macro				; \1, \2, \3 from the eye: \1 = its address
	ext.l	\1				; in the DSP
	lsl.l	#8,\1
	ext.l	\2
	lsl.l	#8,\2
	move.b	\3,\2
	lsr.w	#8,\3
	move.b	\3,\1
	move.l	\1,(a5)+
	move.l	\2,(a5)+
	move.l	a5,\1
	sub.l	#vertex_memory+8-2*DSP_XPROJ,\1
	lsr.l	#1,\1
	endm

; The faces in the list d0
faces	lea	data+PD_TREES,a1
	add.l	d0,a1
	move.w	(a1)+,d7
	subq.w	#1,d7
.face	move.w	(a1)+,d6			; so many corners
	move.w	(a1)+,d0
	cmp.w	thing_fine,d0
	bhs.s	.shows
	lea	(4,a1,d6.w*4),a1
	dbra	d7,.face
	rts
.shows	THING_ROOM .full
	move.l	(a1)+,d0			; its texture
	bmi.s	.hole
	if	DIRECT
	add.l	d0,d0
	add.l	solid_light,d0
	else
	add.l	#data+PD_TEXELS,d0
	move.l	solid_light,quad_colours
	endc
	clr.l	hole_bit
	bra.s	.texels
.hole	bclr	#31,d0
	add.l	#data+PD_SPRITES,d0
	move.l	hole_light,quad_colours
	move.l	#$800000,hole_bit
.texels	move.l	d0,quad_texels
	move.l	a1,a0				; for fan
	lea	thing_points,a3
	lea	data+PD_POINTS,a4
	move.w	d6,d4
	subq.w	#1,d4
	tst.w	tile_bad
	bne.s	.cut
	lea	corner_at,a2
	move.w	picture,d5
.point	move.w	(a1),d0
	addq.l	#4,a1
	cmp.w	(a3,d0.w*4),d5
	bne.s	.new
	moveq	#0,d1
	move.w	2(a3,d0.w*4),d1
.have	move.l	d1,(a2)+
	dbra	d4,.point
	bsr	fan
	dbra	d7,.face
.full	rts
.new	lea	(a4,d0.w*8),a6
	move.w	(a6)+,d1
	add.w	tile_x,d1
	move.w	(a6)+,d2
	add.w	tile_y,d2
	move.w	(a6),d3
	sub.w	eye_z,d3
	SEND_POINT d1,d2,d3
	move.w	d5,(a3,d0.w*4)
	move.w	d1,2(a3,d0.w*4)
	bra.s	.have

.cut	move.b	can_double,doubled
	lea	cut_a,a2
.corner	move.w	(a1)+,d0
	lea	(a4,d0.w*8),a6
	move.w	(a6)+,d0
	add.w	tile_x,d0
	move.w	(a6)+,d1
	add.w	tile_y,d1
	move.w	(a6),d2
	sub.w	eye_z,d2
	moveq	#0,d3
	move.b	(a1)+,d3
	moveq	#0,d5
	move.b	(a1)+,d5
	bsr.s	cut_corner
	dbra	d4,.corner
	exg	d6,d7
	bsr	cut_polygon
	clr.b	doubled
	exg	d6,d7
	dbra	d7,.face
	rts

; Corner d0, d1, d2 from the eye with U and V d3, d5 for cut_polygon, to (a2)+.
; Changes d0-d3 and d5.  Twice as far away and twice as large looks the same, and
; the DSP takes it where it would be too near.
cut_corner
	tst.b	doubled
	beq.s	.as_it_is
	add.w	d0,d0
	add.w	d1,d1
	add.w	d2,d2
.as_it_is
	move.w	d0,(a2)+
	move.w	d1,(a2)+
	move.w	d2,(a2)+
	move.w	d3,(a2)+
	move.w	d5,(a2)+
	bsr.s	camera
	move.w	d2,(a2)+
	move.w	d0,(a2)+
	sub.w	#NEAR,d0
	move.w	d0,(a2)+
	rts

; d0, d1 from the eye: d2 = to the right, d0 = ahead.  Changes d1 and d3
camera
	move.w	d0,d2
	muls.w	view_cos,d2
	move.w	d1,d3
	muls.w	view_sin,d3
	sub.l	d3,d2
	lsl.l	#2,d2
	swap	d2
	muls.w	view_sin,d0
	muls.w	view_cos,d1
	add.l	d1,d0
	lsl.l	#2,d0
	swap	d0
	rts

; The surface with the d6 corners in corner_at: a fan of triangles.  Their U and V
; are the third and fourth byte of every four at a0.  Changes d0-d4, a0, a2-a3, a6
fan
	move.l	tri_ptr,a6
	move.l	table_ptr,a3
	lea	corner_at,a2
	move.l	(a2)+,d3			; all from the first one
	or.l	hole_bit,d3
	move.b	2(a0),d4
	move.b	3(a0),d2
	move.w	d6,d1
	subq.w	#3,d1
.next	addq.l	#4,a0
	move.l	4(a2),(a6)+			; the DSP wants them turned round
	move.l	(a2)+,(a6)+
	move.l	d3,(a6)+
	moveq	#0,d0
	move.b	4+2(a0),d0
	lsl.w	#8,d0
	move.b	2(a0),d0
	lsl.l	#8,d0
	move.b	d4,d0
	move.l	d0,(a6)+
	moveq	#0,d0
	move.b	4+3(a0),d0
	lsl.w	#8,d0
	move.b	3(a0),d0
	lsl.l	#8,d0
	move.b	d2,d0
	move.l	d0,(a6)+
	move.l	quad_colours,(a3)+
	move.l	quad_texels,(a3)+
	dbra	d1,.next
	move.l	a6,tri_ptr
	move.l	a3,table_ptr
	rts

; The pictures in the leaf a1, the nearest first
leaf	move.w	2(a1),d7
	addq.l	#4,a1
	subq.w	#1,d7
	lea	leaf_list,a4			; ahead, to the right, which
.look	move.w	B_X(a1),d0
	add.w	tile_x,d0
	move.w	B_Y(a1),d1
	add.w	tile_y,d1
	bsr	camera
	cmpi.w	#NEAR/2,d0
	blt.s	.next				; too near, or behind
	move.l	a4,a3
.sort	cmpa.l	#leaf_list,a3
	beq.s	.here
	cmp.w	-8(a3),d0
	bge.s	.here
	move.l	-8(a3),(a3)
	move.l	-4(a3),4(a3)
	subq.l	#8,a3
	bra.s	.sort
.here	move.w	d0,(a3)+
	move.w	d2,(a3)+
	move.l	a1,(a3)
	addq.l	#8,a4
.next	lea	BILL(a1),a1
	dbra	d7,.look
	lea	leaf_list,a3
	bra.s	.any
.one	move.w	(a3)+,bill_ahead
	move.w	(a3)+,bill_right
	move.l	(a3)+,a1
	movem.l	a3-a4,-(sp)
	bsr.s	billboard
	movem.l	(sp)+,a3-a4
.any	cmpa.l	a4,a3
	bne.s	.one
	rts

; The picture a1, square to the way the camera looks
billboard
	THING_ROOM .none
	move.l	B_WHAT(a1),d0
	bclr	#31,d0
	beq.s	.number
	lea	data+PD_TREES,a0		; a creature: its side that shows
	lea	(a0,d0.l),a2
	move.w	heading,d1
	rol.w	#5,d1				; 32nds of a turn
	move.w	(a2)+,d2
	sub.w	d1,d2
	andi.w	#31,d2
	moveq	#0,d3
	move.b	(data+PD_ANGLES,d2.w),d3
	lsl.w	#4,d3
	moveq	#0,d1
	move.w	(a2)+,d1
	add.w	anim,d1
	move.l	(a2),d2
	lea	(a0,d2.l),a2
	add.w	d3,a2
	divu.w	(a2)+,d1			; and which of its pictures
	swap	d1
	moveq	#0,d0
	move.w	(a2,d1.w*2),d0
.number	mulu.w	#PICTURE,d0
	lea	data+PD_PICTURES,a2
	add.l	d0,a2

	; From d4 to d5 along the line to the right through its place
	move.w	PIC_LEFT(a2),d4
	ext.l	d4
	neg.l	d4
	move.w	PIC_RIGHT(a2),d5
	ext.l	d5
	move.w	bill_ahead,d3			; anything of it in the picture?
	mulu.w	#WIDTH/2+1,d3
	move.w	bill_right,d0
	add.w	d5,d0
	muls.w	#LENS,d0
	add.l	d3,d0
	ble	.none
	move.w	bill_right,d0
	add.w	d4,d0
	muls.w	#LENS,d0
	cmp.l	d3,d0
	bge	.none
	move.w	B_CUT(a1),d6
	beq.s	.whole
	btst	#NORTH,d6
	beq.s	.not_n
	move.w	view_sin,d0
	neg.w	d0
	move.w	#UNIT,d1
	sub.w	B_Y(a1),d1
	bsr	limit
.not_n	btst	#SOUTH,d6
	beq.s	.not_s
	move.w	view_sin,d0
	move.w	B_Y(a1),d1
	bsr	limit
.not_s	btst	#EAST,d6
	beq.s	.not_e
	move.w	view_cos,d0
	move.w	#UNIT,d1
	sub.w	B_X(a1),d1
	bsr	limit
.not_e	btst	#WEST,d6
	beq.s	.not_w
	move.w	view_cos,d0
	neg.w	d0
	move.w	B_X(a1),d1
	bsr	limit
.not_w	cmp.l	d4,d5
	ble	.none				; it is in the other tiles
.whole
	; Which columns and rows can show it?  The 68030 can draw only so many of
	; these pixels
	move.w	bill_ahead,d3
	move.w	bill_right,d0
	add.w	d4,d0
	muls.w	#LENS,d0
	divs.w	d3,d0
	add.w	#CENTRE-1,d0
	cmp.w	tile_columns,d0
	bge.s	.from_lo
	move.w	tile_columns,d0
.from_lo
	move.w	bill_right,d1
	add.w	d5,d1
	muls.w	#LENS,d1
	divs.w	d3,d1
	add.w	#CENTRE+2,d1
	cmp.w	tile_columns+2,d1
	ble.s	.to_hi
	move.w	tile_columns+2,d1
.to_hi	sub.w	d0,d1
	ble	.none
	move.w	d1,bill_wide
	move.w	B_Z(a1),d0
	sub.w	eye_z,d0
	move.w	d0,d1
	sub.w	PIC_DOWN(a2),d0
	move.w	d0,bill_low
	add.w	PIC_UP(a2),d1
	move.w	d1,bill_up
	muls.w	#HIGH256/256+1,d1
	divs.w	d3,d1
	bvs	.none
	neg.w	d1
	add.w	horizon,d1
	add.w	#HEIGHT/2-1,d1			; first row
	bpl.s	.from_top
	moveq	#0,d1
.from_top
	muls.w	#HIGH256/256+1,d0
	divs.w	d3,d0
	bvs	.none
	neg.w	d0
	add.w	horizon,d0
	add.w	#HEIGHT/2+2,d0			; after the last one
	cmpi.w	#HEIGHT,d0
	ble.s	.to_bottom
	move.w	#HEIGHT,d0
.to_bottom
	sub.w	d1,d0
	ble	.none
	mulu.w	bill_wide,d0
	sub.l	d0,sprite_room
	bmi	.none

	; How many pixels a texel takes, 8.8, goes into the top bytes of the texels'
	; and the colours' addresses: for draw_holes
	move.w	PIC_TEXEL(a2),d0
	mulu.w	#LENS*4,d0
	lsl.l	#6,d0
	divu.w	d3,d0
	move.l	PIC_AT(a2),d1
	smi	d2
	add.l	#data+PD_SPRITES,d1
	move.l	d1,quad_texels
	move.b	d0,quad_texels
	lsr.w	#8,d0
	andi.w	#$80,d2				; 25.2 pixels at most: this bit is free
	or.w	d2,d0
	move.w	d0,bill_zoom
	move.w	bill_ahead,d0
	lsr.w	#8,d0
	moveq	#0,d1
	move.w	(data+PD_SHADE+128*2,d0.w*2),d1
	add.l	#data+PD_CLUTS,d1
	move.l	d1,quad_colours
	move.b	bill_zoom+1,quad_colours
	move.l	#$800000,hole_bit

	move.w	PIC_LEFT(a2),d1			; U at both ends
	move.w	d1,d2
	add.w	PIC_RIGHT(a2),d2
	move.w	d4,d0
	add.w	d1,d0
	mulu.w	PIC_U(a2),d0
	divu.w	d2,d0
	addq.w	#2,d0				; the first texel is the border
	move.w	d0,bill_u
	move.w	d5,d0
	add.w	d1,d0
	mulu.w	PIC_U(a2),d0
	divu.w	d2,d0
	addq.w	#2,d0
	move.w	d0,bill_u+2
	lea	bill_spot,a0			; and where they are
	move.w	d4,d0
	bsr	.spot
	move.w	d5,d0
	bsr	.spot

	move.w	bill_ahead,d0			; would the DSP take it?
	cmp.w	whole_now,d0
	blt	.cut
	mulu.w	#SIDE8,d0
	lsr.l	#3,d0
	move.w	bill_right,d1
	ext.l	d1
	move.l	d1,d2
	add.l	d4,d1
	bpl.s	.plus
	neg.l	d1
.plus	add.l	d5,d2
	bpl.s	.plus2
	neg.l	d2
.plus2	cmp.l	d0,d1
	bgt	.cut
	cmp.l	d0,d2
	bgt	.cut

	lea	corner_at,a3
CORNER_OF macro					; end \1, height \2
	move.w	bill_spot+\1*4,d1
	move.w	bill_spot+\1*4+2,d2
	move.w	\2,d3
	SEND_POINT d1,d2,d3
	move.l	d1,(a3)+
	endm
	CORNER_OF 0,bill_low
	CORNER_OF 1,bill_low
	CORNER_OF 1,bill_up
	CORNER_OF 0,bill_up
	lea	bill_uv,a0
	move.b	bill_u+1,d0
	move.b	bill_u+3,d1
	move.b	PIC_V+1(a2),d2
	move.b	d0,2(a0)
	move.b	d2,3(a0)
	move.b	d1,4+2(a0)
	move.b	d2,4+3(a0)
	move.b	d1,8+2(a0)
	move.b	#2,8+3(a0)
	move.b	d0,12+2(a0)
	move.b	#2,12+3(a0)
	moveq	#4,d6
	bra	fan
.none	rts
.cut	move.b	can_double,doubled
	move.w	PIC_V(a2),bill_v
	lea	cut_a,a2
CUT_OF	macro					; end \1, height \2, V \3
	movem.w	bill_spot+\1*4,d0-d1
	move.w	\2,d2
	move.w	bill_u+\1*2,d3
	move.w	\3,d5
	bsr	cut_corner
	endm
	CUT_OF	0,bill_low,bill_v
	CUT_OF	1,bill_low,bill_v
	CUT_OF	1,bill_up,#2
	CUT_OF	0,bill_up,#2
	moveq	#4,d7
	bsr	cut_polygon
	clr.b	doubled
	rts

.spot	move.w	d0,d1				; d0 along the line, from the eye, to (a0)+
	muls.w	view_cos,d0
	lsl.l	#2,d0
	swap	d0
	add.w	B_X(a1),d0
	add.w	tile_x,d0
	move.w	d0,(a0)+
	muls.w	view_sin,d1
	lsl.l	#2,d1
	swap	d1
	neg.w	d1
	add.w	B_Y(a1),d1
	add.w	tile_y,d1
	move.w	d1,(a0)+
	rts

; Of d4 to d5 only that where d0 (2.14) times it is not above d1.  Changes d0-d2
limit	ext.l	d1
	ext.l	d0
	beq.s	.along
	moveq	#14,d2
	asl.l	d2,d1
	divs.l	d0,d1
	tst.w	d0
	bmi.s	.from
	cmp.l	d1,d5
	ble.s	.rest
	move.l	d1,d5
.rest	rts
.from	cmp.l	d1,d4
	bge.s	.rest
	move.l	d1,d4
	rts
.along	tst.l	d1
	bpl.s	.rest
	move.l	d4,d5				; nothing
	rts

; -----------------------------------------------------------------------------
; Doors: the space bar or a button of the mouse opens and closes the one ahead.
; Placeholders: no keys, locks or weight.  One step of 10 ms; changes d0-d7, a0-a2
; -----------------------------------------------------------------------------
D_TILE		equ	0
D_STATE		equ	2			; 0: closed, 4: open
D_X		equ	4			; its middle in the tile, and the way
D_Y		equ	6			; through it, 2.14
D_NX		equ	8
D_NY		equ	10
D_COLUMN	equ	12
D_ROW		equ	14
DOOR		equ	16

doors_start
	if	DOORS
	lea	data+PD_DOORS,a0
	lea	door_state,a1
	lea	door_goal,a2
	moveq	#DOORS-1,d1
.door	move.b	D_STATE+1(a0),d0
	move.b	d0,(a1)+
	move.b	d0,(a2)+
	lea	DOOR(a0),a0
	dbra	d1,.door
	clr.w	door_wait
	clr.b	use_was
	clr.b	mouse_button
	endc
	rts

doors_step
	if	DOORS
	move.b	keys+$39,d0
	or.b	mouse_button,d0
	move.b	use_was,d1
	move.b	d0,use_was
	beq.s	.not_used
	tst.b	d1
	bne.s	.not_used			; it is still held
	bsr	use_door
.not_used
	subq.w	#1,door_wait
	bpl.s	.done
	move.w	#DOOR_TIME-1,door_wait
	lea	data+PD_DOORS,a0
	lea	door_state,a1
	lea	door_goal,a2
	moveq	#DOORS-1,d7
.door	move.b	(a2)+,d0
	cmp.b	(a1),d0
	beq.s	.stays
	bhi.s	.opens
	bsr.s	from_door
	cmpi.l	#DOOR_NEAR,d0
	bge.s	.closes
	cmpi.l	#-DOOR_NEAR,d0
	ble.s	.closes
	cmpi.l	#DOOR_NEAR,d1
	bge.s	.closes
	cmpi.l	#-DOOR_NEAR,d1
	bgt.s	.stays
.closes	subq.b	#1,(a1)
	bra.s	.stays
.opens	addq.b	#1,(a1)
.stays	addq.l	#1,a1
	lea	DOOR(a0),a0
	dbra	d7,.door
.done	endc
	rts

	if	DOORS
from_door					; d0, d1 = from the walker to door a0
	moveq	#11,d2
	move.w	D_COLUMN(a0),d0
	ext.l	d0
	lsl.l	d2,d0
	add.w	D_X(a0),d0
	move.w	D_ROW(a0),d1
	ext.l	d1
	lsl.l	d2,d1
	add.w	D_Y(a0),d1
	move.l	pos_x,d2
	asr.l	#8,d2
	sub.l	d2,d0
	move.l	pos_y,d2
	asr.l	#8,d2
	sub.l	d2,d1
	rts

use_door					; the nearest one ahead
	move.w	heading,d0
	lsr.w	#4,d0
	lea	data+PD_SINE,a1
	move.w	(a1,d0.w*2),d4
	move.w	1024*2(a1,d0.w*2),d5
	lea	data+PD_DOORS,a0
	moveq	#-1,d3
	move.w	#DOOR_REACH,d6
	moveq	#0,d7
.door	bsr.s	from_door
	cmpi.l	#4096,d0
	bge.s	.next
	cmpi.l	#-4096,d0
	ble.s	.next
	cmpi.l	#4096,d1
	bge.s	.next
	cmpi.l	#-4096,d1
	ble.s	.next
	move.w	d0,d2
	muls.w	d5,d2
	move.w	d1,a2
	muls.w	d4,d0
	muls.w	d5,d1
	add.l	d1,d0				; ahead
	move.w	a2,d1
	muls.w	d4,d1
	sub.l	d1,d2				; to the right
	bpl.s	.plus
	neg.l	d2
.plus	cmp.l	d2,d0
	ble.s	.next				; more than 45 degrees aside, or behind
	lsl.l	#2,d0
	swap	d0
	cmp.w	d6,d0
	bge.s	.next
	move.w	d0,d6
	move.w	d7,d3
.next	lea	DOOR(a0),a0
	addq.w	#1,d7
	cmpi.w	#DOORS,d7
	bne.s	.door
	tst.w	d3
	bmi.s	.none
	eori.b	#4,(door_goal,d3.w)
.none	rts
	endc

	bss
	cnop	0,4
solid_light	ds.l	1			; of this tile: for the texels, or the colours
hole_light	ds.l	1			; colours for see-through ones
hole_bit	ds.l	1			; for a triangle's third address
sprite_room	ds.l	1			; so many more pixels for pictures
corner_at	ds.l	16
leaf_list	ds.l	2*40			; MOST_IN_LEAF in things.py
bill_uv		ds.l	4
bill_spot	ds.w	4
bill_u		ds.w	2
bill_v		ds.w	1
bill_wide	ds.w	1
bill_zoom	ds.w	1
tile_columns	ds.w	2			; it can show from one to before the other
thing_fine	ds.w	1
bill_low	ds.w	1
bill_up		ds.w	1
bill_ahead	ds.w	1
bill_right	ds.w	1
tile_x		ds.w	1			; from the eye to the tile, and back
tile_y		ds.w	1
eye_x		ds.w	1
eye_y		ds.w	1
tile_bad	ds.w	1
view_sin	ds.w	1
view_cos	ds.w	1
ticks		ds.w	1			; steps since the start
anim		ds.w	1			; which picture of the creatures it is
door_wait	ds.w	1
door_state	ds.b	32
door_goal	ds.b	32
can_double	ds.b	1
doubled		ds.b	1
use_was		ds.b	1
mouse_button	ds.b	1
	cnop	0,4
thing_points	ds.w	2*THING_POINTS		; the picture that sent it, address in the DSP
	text
