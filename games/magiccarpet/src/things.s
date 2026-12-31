; -----------------------------------------------------------------------------
; Magic Carpet's things on a 68030: trees, creatures, balls, and their shadows
;
; Which cell's things are drawn when is the DSP's business (../bench/dsp.asm, things): it sends a
; command between two cells.  Place, size, picture and pixels are the original's to the last bit, but for
; far trees while the view leans (thing_small); bench/things.py is the model of both, the original's way
; compared with pictures of the original, and run.py compares this with it.
;
; Needs of the program that includes this: WIDTH, VIEW, LINE_BYTES (512), the offsets D_... and Q_...
; into LAND.DAT, P_START in the DSP's numbers, and flight.s.  K_SMALL and the tables behind D_SMALL: data.py, small ().
; -----------------------------------------------------------------------------

THING_FAR	equ	5120*5120		; the squares of distances: nothing is drawn from here on,
THING_FOG	equ	3840*3840		; full light up to here,
THING_DARK	equ	4864*4864		; none from here on
THING_NEAR	equ	$40
THING_SCALE	equ	162			; sqrt (WIDTH^2 + VIEW^2) / 2, as the original
THING_HIDDEN	equ	$21			; flags: any of these, and it is not drawn
GRID_ROWS	equ	20
GRID_CELLS	equ	39			; that are drawn, of 40 places in a row

; a thing in LAND.DAT
T_NEXT		equ	0			; the next one in the cell, 0 ends
T_X		equ	2
T_Y		equ	4
T_Z		equ	6
T_KIND		equ	8
T_DIRECTION	equ	10
T_STEP		equ	12			; which picture of a sequence
T_FLAGS		equ	14
T_SIZE		equ	16
THING_GROUND	equ	15			; bit of T_FLAGS: it has K_SMALL and stands on the ground
; a kind
K_FIRST		equ	0			; picture
K_TALL		equ	2
K_LOOK		equ	4			; how the picture is chosen
K_SMALL		equ	6			; where its table for thing_small is, or 0
K_SIZE		equ	8

; what is seen from an eye: made ahead, as the DSP works ahead
S_EYE		equ	0			; as at eye:
S_BITS		equ	S_EYE+7*4		; for the DSP: a bit for each cell with things
S_CELLS		equ	S_BITS+GRID_ROWS*8	; a cell's first thing, the top bit: no shadows here
S_SIZE		equ	S_CELLS+GRID_ROWS*40*2

; a row that is to be drawn
R_COLUMN	equ	0			; in the picture, the fraction in the upper half
R_PIXELS	equ	4			; - 1, and the fraction of the tilt
R_PICTURE	equ	8			; the row there: bytes first, last + 1 that is not clear, pixels
R_SCREEN	equ	12
R_SIZE		equ	16

; the picture that is drawn, a6 = now
	rsreset
N_THINGS	rs.l	1			; tables
N_KINDS		rs.l	1
N_PICTURES	rs.l	1
N_LIGHT		rs.l	1
N_WAYS		rs.l	1
N_SMALL		rs.l	1
N_VIEW		rs.l	1
N_PAGE		rs.l	1
N_SIN		rs.l	1			; the direction,
N_COS		rs.l	1
N_ROLL_SIN	rs.l	1			; the roll,
N_ROLL_COS	rs.l	1
N_SLANT		rs.l	1			; its tangent, 65536 = 1, positive,
N_LEFT		rs.l	1			; a byte, -1: the horizon falls to the right
N_BESIDE	rs.w	1			; for thing_small: who is so far to the side is out of view,
N_VERSINE	rs.w	1			; 65536 - the roll's cosine (a carpet leans by less than 45 degrees),
N_LEAN		rs.w	1			; half the tangent, with its sign,
N_STEP		rs.l	1			; how far a row begins beside the one above << 16
N_SPREAD	rs.w	1			; the same without its sign
N_WAY		rs.w	1			; and which loops: 0 the horizon rises, 8 it falls, 16 it is level
N_THING		rs.l	1			; the thing: its record,
N_SIDE		rs.l	1			; to the side on the screen, ahead,
N_AHEAD		rs.l	1
N_ROW		rs.w	1			; row of light, 32 = as it is,
N_TALL		rs.w	1
N_PICTURE	rs.l	1			; its picture,
N_BARE		rs.b	1			; no shadow here
N_MIRROR	rs.b	1
N_UPRIGHT	rs.b	1
N_SHADOW	rs.b	1			; this is the shadow
N_TOP		rs.l	1			; as it is drawn: the first row where x is 0, going on,
N_X		rs.l	1			; its first column << 16, and a row's shift
N_SHIFT		rs.l	1
N_COLUMNS	rs.l	1
N_ACROSS	rs.l	1			; steps in the picture << 16
N_DOWN		rs.l	1
N_V		rs.l	1
N_FROM		rs.w	1			; columns to a pixel of the picture * 256, rounded down
N_TO		rs.w	1			; and up
N_TILT		rs.l	1			; N_SLANT, or 0
N_ROWS		rs.w	1
N_STRIDE	rs.w	1			; from row to row in the picture
N_CLIP		rs.b	1			; it reaches over the upper or lower edge
N_FALLS		rs.b	1			; N_LEFT, or for upright ones -1
N_COLOURS	rs.b	1			; the picture has colours, not numbers (kinds with K_SMALL, near)
		rs.b	1
N_SIZE		rs.b	0

THINGS_VARIABLES macro
		cnop	0,4
now		ds.b	N_SIZE
first_at	ds.w	257			; for things_find
rows		ds.b	(2*VIEW+WIDTH)*R_SIZE
	endm

; -----------------------------------------------------------------------------
; Target artefact: where the tables are.  a0 = LAND.DAT.  Changes d0-d2, a0, a1
; -----------------------------------------------------------------------------
things_open
	lea	now,a1
	move.l	a0,d0
	add.l	D_THINGS(a0),d0
	move.l	d0,N_THINGS(a1)
	move.l	a0,d0
	add.l	D_KINDS(a0),d0
	move.l	d0,N_KINDS(a1)
	move.l	a0,d0
	add.l	D_PICTURES(a0),d0
	move.l	d0,N_PICTURES(a1)
	move.l	a0,d0
	add.l	D_LIGHT(a0),d0
	move.l	d0,N_LIGHT(a1)
	move.l	a0,d0
	add.l	D_WAYS(a0),d0
	move.l	d0,N_WAYS(a1)
	move.l	a0,d0
	add.l	D_SMALL(a0),d0
	subi.l	#SMALL_TABLE,d0
	move.l	d0,N_SMALL(a1)
	move.l	a0,a1				; how many of the cells with things have a smaller y, for y = 0 to 256
	add.l	D_FIRST(a0),a1
	move.l	D_FIRST_N(a0),d1
	lea	first_at,a0
	moveq	#0,d0
	moveq	#0,d2
.y	cmp.w	d1,d0
	bhs.s	.is
	cmp.b	(a1,d0.w*4),d2
	bls.s	.is
	addq.w	#1,d0
	bra.s	.y
.is	move.w	d0,(a0)+
	addq.w	#1,d2
	cmpi.w	#256,d2
	blo.s	.y
	move.w	d1,(a0)+
	rts

; -----------------------------------------------------------------------------
; Which cells of the DSP's grid have things.  a0 = LAND.DAT, a1 = the DSP's numbers, a2 = where to
; Target artefact: the original looks into a map of first things at every cell (MC94_1:19050);
; here the cells that have some look for their place in the grid.
; record: ../analysis/functions/sprites.md#19050
; -----------------------------------------------------------------------------
things_find
	movem.l	d2-d7/a2-a6,-(sp)
	lea	S_BITS(a2),a3
	move.l	a3,a5
	moveq	#GRID_ROWS*2-1,d0
.clear	clr.l	(a5)+
	dbra	d0,.clear
	lea	S_CELLS(a2),a2
	move.l	9*4(a1),d0			; 8 * quadrant
	mulu.w	#Q_SIZE/8,d0
	add.l	D_QUADS(a0),d0
	lea	(a0,d0.l),a4
	move.w	P_START+2(a1),d6		; yyxx of the far row's first corner,
	move.w	d6,d7
	lsr.w	#8,d7
	add.b	Q_THINGS(a4),d6			; and of the cell whose things are drawn there
	add.b	Q_THINGS+1(a4),d7
	moveq	#GRID_ROWS-1,d3			; the ys that come into question: d2 to d2 + d3
	move.w	Q_AHEAD(a4),d4
	tst.l	Q_ALONG(a4)
	beq.s	.rows
	moveq	#GRID_CELLS-1,d3
	move.w	Q_SIDE(a4),d4
.rows	moveq	#0,d2
	move.b	d7,d2
	tst.w	d4
	bpl.s	.up
	sub.b	d3,d2
.up	add.w	d2,d3
	lea	first_at,a6
	cmpi.w	#255,d3
	bls.s	.one_part
	move.w	d3,-(sp)
	move.w	#255,d3				; the map goes on at its other side
	bsr.s	.part
	move.w	(sp)+,d3
	subi.w	#256,d3
	moveq	#0,d2
.one_part
	bsr.s	.part
	movem.l	(sp)+,d2-d7/a2-a6
	rts

.part	move.w	2(a6,d3.w*2),d5			; the cells with y from d2 to d3
	move.w	(a6,d2.w*2),d0
	sub.w	d0,d5
	subq.w	#1,d5
	bmi	.none
	move.l	a0,a5
	add.l	D_FIRST(a0),a5
	lea	(a5,d0.w*4),a5
	tst.l	Q_ALONG(a4)
	bne.s	.along_y
.x	move.w	(a5)+,d0			; yyxx
	move.w	(a5)+,d1
	move.b	d0,d2				; steps to the side
	sub.b	d6,d2
	lsr.w	#8,d0				; and away from the far row
	sub.b	d7,d0
	tst.w	Q_AHEAD(a4)
	bpl.s	.x_down
	neg.b	d0
.x_down	tst.w	Q_SIDE(a4)
	bpl.s	.x_right
	neg.b	d2
.x_right
	cmpi.b	#GRID_CELLS,d2
	bhs.s	.x_no
	bsr.s	.here
.x_no	dbra	d5,.x
	rts
.along_y
	move.w	(a5)+,d0
	move.w	(a5)+,d1
	move.b	d0,d2
	sub.b	d6,d2
	lsr.w	#8,d0
	sub.b	d7,d0
	exg	d0,d2
	tst.w	Q_AHEAD(a4)
	bpl.s	.y_down
	neg.b	d0
.y_down	cmpi.b	#GRID_ROWS,d0
	bhs.s	.y_no
	tst.w	Q_SIDE(a4)
	bpl.s	.y_right
	neg.b	d2
.y_right
	bsr.s	.here
.y_no	dbra	d5,.along_y
.none	rts

.here	andi.w	#$ff,d0				; row d0, cell d2, first thing d1, its cell at -4(a5)
	andi.w	#$ff,d2
	moveq	#0,d3				; the type of the cell that is drawn here
	move.b	-4(a5),d3
	sub.b	Q_THINGS+3(a4),d3
	lsl.w	#8,d3
	move.b	-3(a5),d3
	sub.b	Q_THINGS+2(a4),d3
	lsl.l	#2,d3
	add.l	D_MAP(a0),d3
	moveq	#0,d4
	move.b	(a0,d3.l),d4
	add.l	D_WAYS(a0),d4
	tst.b	(a0,d4.l)
	beq.s	.shadows
	bset	#15,d1
.shadows
	move.w	d0,d3
	mulu.w	#40,d3
	add.w	d2,d3
	move.w	d1,(a2,d3.w*2)
	move.w	d2,d3				; three bytes of each long
	lsr.w	#3,d3
	addq.w	#1,d3
	cmpi.w	#24,d2
	blo.s	.first_long
	addq.w	#1,d3
.first_long
	lsl.w	#3,d0
	add.w	d0,d3
	not.w	d2
	bset	d2,(a3,d3.w)
	rts

; -----------------------------------------------------------------------------
; Before a picture is drawn.  a0 = LAND.DAT, a1 = view (S_...), a2 = page
; DOS: MC94_1:18580, the lines of a leaning view, here without a table; record: ../analysis/functions/sprites.md#18580
; -----------------------------------------------------------------------------
things_ready
	movem.l	d2/d3/a3/a6,-(sp)
	lea	now,a6
	move.l	a1,N_VIEW(a6)
	move.l	a2,N_PAGE(a6)
	add.l	D_SINE(a0),a0
	move.l	S_EYE+3*4(a1),d0
	andi.l	#$7ff,d0
	move.l	(a0,d0.l*4),N_SIN(a6)
	move.l	512*4(a0,d0.l*4),N_COS(a6)
	move.l	S_EYE+4*4(a1),d0
	andi.l	#$7ff,d0
	move.l	512*4(a0,d0.l*4),d2
	move.l	d2,N_ROLL_COS(a6)
	move.l	(a0,d0.l*4),d1
	move.l	d1,N_ROLL_SIN(a6)
	st	N_LEFT(a6)
	neg.l	d1
	bpl.s	.left
	sf	N_LEFT(a6)
	neg.l	d1
.left	lsl.l	#8,d1
	asr.l	#8,d2
	divs.l	d2,d1
	move.l	d1,N_SLANT(a6)

	move.l	N_ROLL_SIN(a6),d2		; for thing_small
	move.l	#65536,d3
	sub.l	N_ROLL_COS(a6),d3
	move.w	d3,N_VERSINE(a6)
	move.l	d2,d3				; sine * cosine
	muls.l	N_ROLL_COS(a6),d3
	swap	d3
	ext.l	d3
	move.l	d3,N_STEP(a6)			; (to the left if the horizon falls)
	bpl.s	.spread
	neg.l	d3
.spread	move.w	d3,N_SPREAD(a6)
	tst.l	d2
	bpl.s	.beside
	neg.l	d2
.beside	mulu.w	#VIEW/2,d2			; the farthest corner of the view, to the side
	move.l	N_ROLL_COS(a6),d3
	lsl.l	#7,d3				; WIDTH / 2
	add.l	d3,d2
	swap	d2
	addq.w	#3,d2
	move.w	d2,N_BESIDE(a6)
	lsr.l	#1,d1
	moveq	#16,d3
	tst.l	N_SLANT(a6)
	beq.s	.way
	moveq	#8,d3
	tst.b	N_LEFT(a6)
	bne.s	.way
	moveq	#0,d3
	neg.w	d1
.way	move.w	d1,N_LEAN(a6)
	move.w	d3,N_WAY(a6)
	movem.l	(sp)+,d2/d3/a3/a6
	rts

; -----------------------------------------------------------------------------
; The things of a cell, each after its shadow.  d1 = 40 * row + cell.  Changes all but a6, a7
; DOS: MC94_1:1c600; record: ../analysis/functions/sprites.md#1c600
; -----------------------------------------------------------------------------
things_cell
	move.l	a6,-(sp)
	lea	now,a6
	move.l	N_VIEW(a6),a0
	move.w	S_CELLS(a0,d1.w*2),d7
	smi	N_BARE(a6)
	andi.w	#$7fff,d7
things_thing
	moveq	#0,d0
	move.w	d7,d0
	lsl.l	#4,d0				; T_SIZE
	move.l	N_THINGS(a6),a3
	add.l	d0,a3
	move.l	a3,N_THING(a6)
	move.w	T_FLAGS(a3),d0
	andi.w	#THING_HIDDEN,d0
	bne	thing_next
	move.l	N_VIEW(a6),a0
	move.w	T_X(a3),d2			; from the eye: to the side and ahead
	sub.w	S_EYE+2(a0),d2
	ext.l	d2
	move.w	S_EYE+6(a0),d3
	sub.w	T_Y(a3),d3
	ext.l	d3
	move.l	N_COS(a6),d4
	move.l	N_SIN(a6),d5
	move.l	d4,d0
	muls.l	d2,d0
	move.l	d5,d1
	muls.l	d3,d1
	sub.l	d1,d0
	swap	d0
	ext.l	d0				; d0 = side
	muls.l	d3,d4
	muls.l	d2,d5
	add.l	d4,d5
	swap	d5
	ext.l	d5				; d5 = ahead
	cmpi.l	#THING_NEAR,d5
	ble	thing_next
	move.l	d0,d1
	muls.w	d1,d1
	move.l	d5,d2
	muls.w	d2,d2
	add.l	d2,d1
	cmpi.l	#THING_FAR,d1
	bge	thing_next
	moveq	#32,d2				; the light
	cmpi.l	#THING_FOG,d1
	ble.s	.light
	moveq	#0,d2
	subi.l	#THING_DARK,d1
	bge.s	.light
	neg.l	d1
	lsl.l	#5,d1
	divu.l	#THING_DARK-THING_FOG,d1
	move.l	d1,d2
.light	move.w	d2,N_ROW(a6)
	move.l	d5,N_AHEAD(a6)
	muls.w	#THING_SCALE,d0
	divs.w	d5,d0				; (nearer than THING_NEAR nothing is drawn)
	ext.l	d0
	move.l	d0,N_SIDE(a6)

	move.l	N_KINDS(a6),a1			; which picture
	moveq	#0,d0
	move.w	T_KIND(a3),d0
	lea	(a1,d0.l*8),a1			; K_SIZE
	move.w	K_SMALL(a1),d0
	sne	N_COLOURS(a6)
	bne	thing_small
thing_usual
	move.w	K_TALL(a1),N_TALL(a6)
	sf	N_MIRROR(a6)
	sf	N_UPRIGHT(a6)
	moveq	#0,d1
	move.w	K_FIRST(a1),d1
	moveq	#0,d0
	move.b	K_LOOK(a1),d0
	cmpi.w	#1,d0				; 0, 1: always the same
	bls	.chosen
	cmpi.w	#$15,d0				; the same, upright
	beq.s	.upright
	bhi.s	.upright_step			; one of a sequence, upright
	cmpi.w	#$11,d0
	blo.s	.step				; one of a sequence
	move.w	T_DIRECTION(a3),d2		; 16 ways to look at it
	sub.w	S_EYE+3*4+2(a0),d2
	lsr.w	#7,d2
	andi.w	#15,d2
	cmpi.w	#$12,d0
	beq.s	.way				; 16 pictures
	blo.s	.eight
	move.l	N_WAYS(a6),a2			; 5 or 3, by a table
	lea	256(a2),a2
	cmpi.w	#$13,d0
	beq.s	.five
	lea	16(a2),a2
.five	moveq	#0,d3
	move.b	(a2,d2.w),d3
	add.w	d3,d1
	cmpi.w	#8,d2
	shs	N_MIRROR(a6)
	bra.s	.chosen
.eight	cmpi.w	#8,d2
	blo.s	.way
	st	N_MIRROR(a6)
	neg.w	d2
	addi.w	#15,d2
.way	add.w	d2,d1
	bra.s	.chosen
.upright_step
	st	N_UPRIGHT(a6)
.step	add.w	T_STEP(a3),d1
	bra.s	.chosen
.upright
	st	N_UPRIGHT(a6)
.chosen
	move.l	N_PICTURES(a6),a1
	move.l	(a1,d1.l*4),d1
	beq	thing_next			; (none: LAND.DAT has all that can come)
	add.l	d1,a1
	move.l	a1,N_PICTURE(a6)

	tst.b	N_BARE(a6)			; a shadow: not for sequences that stand upright
	bne.s	.no_shadow
	cmpi.w	#$15,d0
	bhi.s	.no_shadow
	cmpi.w	#4,N_ROW(a6)			; nor where it would not be darker
	blo.s	.no_shadow
	move.b	N_UPRIGHT(a6),-(sp)
	sf	N_UPRIGHT(a6)
	st	N_SHADOW(a6)
	move.w	d7,-(sp)
	lea	T_X(a3),a4
	lea	world,a5
	bsr	flight_ground
	ext.l	d0
	bsr	thing_place
	lea	now,a6
	move.w	(sp)+,d7
	move.b	(sp)+,N_UPRIGHT(a6)
	move.l	N_THING(a6),a3
.no_shadow
	sf	N_SHADOW(a6)
	move.w	d7,-(sp)
	move.w	T_Z(a3),d0
	ext.l	d0
	bsr	thing_place
	lea	now,a6
	move.w	(sp)+,d7
	move.l	N_THING(a6),a3
thing_next
	move.w	T_NEXT(a3),d7
	bne	things_thing
	move.l	(sp)+,a6
	rts

; -----------------------------------------------------------------------------
; A tree and its shadow, if it is far enough for the ready pictures (LAND.DAT, small () in data.py);
; else back to thing_usual.  d0 = K_SMALL, d2 = row of light, d5 = ahead, a0 = view, a1 = kind, a3 = thing
; DOS: MC94_1:1c600, MC94_1:1ad60; record: ../analysis/functions/sprites.md#1ad60
; Not to the last bit when the view leans: there a picture keeps its rows and columns, where the original
; has 1 / cosine as many rows and cosine as many columns, and it lies on its foot, not on its upper left corner.
; -----------------------------------------------------------------------------
SMALL		equ	48			; as in data.py: the largest,
SMALL_FOG	equ	512			; from a table to the one for the fog,
SMALL_TABLE	equ	1024			; and to the next one

thing_small
	tst.w	T_FLAGS(a3)			; THING_GROUND
	bpl	thing_usual
	move.w	d0,d4
	moveq	#0,d7
	move.w	K_TALL(a1),d7
	mulu.w	#THING_SCALE,d7
	divu.w	d5,d7				; its height
	move.w	N_SIDE+2(a6),d0
	move.w	d0,d1				; out of the view?  It is at most 5/4 as wide
	bpl.s	.right
	neg.w	d1
.right	move.w	d7,d3
	lsr.w	#2,d3
	add.w	d7,d3
	lsr.w	#1,d3
	add.w	N_BESIDE(a6),d3
	cmp.w	d3,d1
	bgt	thing_next
	cmpi.w	#SMALL,d7
	bhi	thing_usual
	move.l	N_SMALL(a6),a2
	lea	(a2,d4.w),a4
	cmpi.w	#32,d2
	beq.s	.lit
	lea	SMALL_FOG(a4),a4
.lit	lea	(a4,d7.w*8),a4
	move.l	(a4)+,d4
	beq	thing_usual

	move.w	T_Z(a3),d1			; its foot: d2, d3
	sub.w	S_EYE+2*4+2(a0),d1
	muls.w	#THING_SCALE,d1
	divs.w	d5,d1
	add.w	S_EYE+6*4+2(a0),d1
	move.l	N_ROLL_SIN(a6),d5
	move.w	N_VERSINE(a6),d6
	move.w	d0,d2				; side * cosine - up * sine, >> 16
	muls.w	d6,d2
	move.w	d1,d3
	ext.l	d3
	muls.l	d5,d3
	add.l	d3,d2
	neg.l	d2
	swap	d2
	add.w	d0,d2
	addi.w	#WIDTH/2,d2
	move.w	d0,d3
	ext.l	d3
	muls.l	d5,d3				; side * sine + up * cosine
	move.l	d3,d0
	move.w	d1,d3
	muls.w	d6,d3
	sub.l	d3,d0
	swap	d0
	add.w	d1,d0
	moveq	#VIEW/2,d3
	sub.w	d0,d3

	lea	(a2,d4.l),a1
	add.l	(a4),a2				; the shadow's picture
	move.w	(a1)+,d6			; columns
	move.w	d7,d0				; it reaches at most d0 to the sides,
	mulu.w	N_SPREAD(a6),d0
	swap	d0
	move.w	d6,d1
	lsr.w	#1,d1
	add.w	d1,d0
	addq.w	#2,d0
	moveq	#0,d4				; which loops
	move.w	d2,d5
	add.w	d0,d5
	bmi	thing_next
	cmpi.w	#WIDTH,d5
	blt.s	.in_right
	moveq	#2,d4				; over an edge at the side
.in_right
	move.w	d2,d5
	sub.w	d0,d5
	bpl.s	.in_left
	moveq	#2,d4
.in_left
	cmpi.w	#WIDTH,d5
	bge	thing_next
	mulu.w	N_SLANT+2(a6),d0		; and d0 up and down
	swap	d0
	add.w	d7,d0
	addq.w	#3,d0
	move.w	d3,d5
	sub.w	d0,d5
	bpl.s	.in_top
	moveq	#4,d4				; over the upper or the lower one
.in_top	cmpi.w	#VIEW,d5
	bge	thing_next
	move.w	d3,d5
	add.w	d0,d5
	bmi	thing_next
	cmpi.w	#VIEW,d5
	blt.s	.in_bottom
	moveq	#4,d4
.in_bottom
	add.w	N_WAY(a6),d4

	move.w	d2,d0				; the foot's row, where x is 0
	muls.w	N_LEAN(a6),d0
	add.l	d0,d0
	swap	d0
	sub.w	d0,d3
	ext.l	d3
	lsl.l	#8,d3
	add.l	d3,d3
	move.l	N_PAGE(a6),a3
	add.l	d3,a3
	move.l	N_STEP(a6),a4
	move.w	d6,d5				; its middle column's place
	lsr.w	#1,d5
	neg.w	d5
	add.w	d2,d5
	subq.w	#1,d6				; the shadow has one column less
	lsr.w	#1,d6
	sub.w	d6,d2
	move.w	N_SLANT+2(a6),d6
	lea	LINE_BYTES.w,a5
	cmpi.w	#8,N_WAY(a6)
	bge.s	.falls
	lea	-LINE_BYTES.w,a5
.falls	tst.b	N_BARE(a6)
	bne.s	.no_shadow
	moveq	#0,d0
	move.w	N_ROW(a6),d0
	lsr.w	#2,d0
	beq.s	.no_shadow			; nothing would be darker
	movem.l	d4/d5/d7/a1/a3,-(sp)
	move.l	a2,a0
	neg.w	d0
	addi.w	#32,d0
	move.l	d0,a1				; what it leaves of 32 parts
	move.w	d2,d5
	swap	d5
	clr.w	d5
	lsr.w	#2,d7
	subq.w	#1,d7
	cmpi.w	#24,d0
	bne.s	.far_shadow
	move.w	small_near(pc,d4.w),d4
	jsr	small_near(pc,d4.w)
	bra.s	.shadow_there
.far_shadow
	move.w	small_far(pc,d4.w),d4
	jsr	small_far(pc,d4.w)
.shadow_there
	movem.l	(sp)+,d4/d5/d7/a1/a3
	lea	now,a6
.no_shadow
	move.l	a1,a0
	swap	d5				; its first row
	clr.w	d5
	moveq	#1,d0
	add.w	d7,d0
	move.l	a4,d1
	muls.w	d0,d1
	sub.l	d1,d5
	lsl.l	#8,d0
	add.l	d0,d0
	sub.l	d0,a3
	moveq	#0,d0
	move.w	N_ROW(a6),d0
	cmpi.w	#32,d0
	beq.s	.as_it_is
	lsl.l	#8,d0
	add.l	d0,d0
	move.l	N_LIGHT(a6),a1
	add.l	d0,a1
	move.w	small_fogged(pc,d4.w),d4
	jsr	small_fogged(pc,d4.w)
	bra.s	.there
.as_it_is
	move.w	small_lit(pc,d4.w),d4
	jsr	small_lit(pc,d4.w)
.there	lea	now,a6
	move.l	N_THING(a6),a3
	bra	thing_next

; The loops.  a0 = picture, a1 = its light, or a far shadow's factor, a3 = the row's place on the screen where x is 0,
; d5 = x of its column 0 << 16, a4 = its step, d6 = the tilt, a5 = the line it leads to, d7 = rows - 1
; DOS: MC94_1:1ad60; record: ../analysis/functions/sprites.md#1ad60
SMALL_WAYS macro				; \1 = what is drawn
small_\1
	dc.w	.rises-small_\1,.rises_side-small_\1,.rises_edge-small_\1,0
	dc.w	.falls-small_\1,.falls_side-small_\1,.falls_edge-small_\1,0
	dc.w	.level-small_\1,.level_side-small_\1,.falls_edge-small_\1,0
.rises		SMALL_ROWS \1,sub,0
.falls		SMALL_ROWS \1,add,0
.level		SMALL_ROWS \1,level,0
.rises_side	SMALL_ROWS \1,sub,1
.falls_side	SMALL_ROWS \1,add,1
.level_side	SMALL_ROWS \1,level,1
.rises_edge	SMALL_ROWS \1,sub,2
.falls_edge	SMALL_ROWS \1,add,2
	endm

SMALL_ROWS macro				; \2 = add, sub, or level: no tilt; \3 = 1: clip at the sides, 2: everywhere
.row\@	move.w	(a0)+,d1
	bmi	.empty\@
	move.w	(a0)+,d4
	ifne	\3
	lea	2(a0,d4.w*2),a6			; the next row
	endc
	move.l	d5,d0
	swap	d0
	add.w	d0,d1				; x
	ifne	\3
	bpl.s	.from\@
	add.w	d1,d4
	bmi	.next\@
	add.w	d1,d1
	suba.w	d1,a0
	moveq	#0,d1
.from\@	move.w	#WIDTH-1,d0
	sub.w	d1,d0
	bmi	.next\@
	cmp.w	d0,d4
	ble.s	.to\@
	move.w	d0,d4
.to\@
	endc
	ifc	"\2","level"
	lea	(a3,d1.w*2),a2
	else
	move.w	d1,d2
	mulu.w	d6,d2				; the tilt there: rows, and a fraction
	move.l	d2,d3
	lsr.l	#7,d3
	andi.w	#-LINE_BYTES,d3
	move.l	a3,a2
	\2.l	d3,a2
	lea	(a2,d1.w*2),a2
	endc
.pixel\@
	ifc	"\1","lit"
	move.w	(a0)+,d0
	beq.s	.clear\@
	ifeq	\3-2
	INSIDE	.clear\@
	endc
	move.w	d0,(a2)+
	endc
	ifc	"\1","fogged"
	move.w	(a0)+,d0
	beq.s	.clear\@
	ifeq	\3-2
	INSIDE	.clear\@
	endc
	move.w	(a1,d0.w),(a2)+
	endc
	ifc	"\1","near"
	tst.w	(a0)+
	beq.s	.clear\@
	ifeq	\3-2
	INSIDE	.clear\@
	endc
	move.w	(a2),d0				; darker by a quarter
	lsr.w	#1,d0
	andi.w	#$7bef,d0
	move.w	d0,d3
	lsr.w	#1,d3
	andi.w	#$7bef,d3
	add.w	d3,d0
	move.w	d0,(a2)+
	endc
	ifc	"\1","far"
	tst.w	(a0)+
	beq.s	.clear\@
	ifeq	\3-2
	INSIDE	.clear\@
	endc
	move.w	(a2),d3				; green in the upper half, red and blue in the lower
	move.w	d3,d0
	swap	d3
	move.w	d0,d3
	andi.l	#$07e0f81f,d3
	move.l	a1,d0
	mulu.l	d0,d3
	lsr.l	#5,d3
	andi.l	#$07e0f81f,d3
	move.w	d3,d0
	swap	d3
	or.w	d3,d0
	move.w	d0,(a2)+
	endc
	SMALL_STEP \2,.pixel\@,.line\@
.next\@
	ifne	\3
	move.l	a6,a0
	endc
.empty\@
	add.l	a4,d5
	lea	LINE_BYTES(a3),a3
	dbra	d7,.row\@
	rts
.clear\@
	addq.l	#2,a2
	SMALL_STEP \2,.pixel\@,.line\@
	bra.s	.next\@
	ifnc	"\2","level"
.line\@	add.l	a5,a2
	dbra	d4,.pixel\@
	bra.s	.next\@
	endc
	endm

SMALL_STEP macro				; to the next pixel
	ifnc	"\1","level"
	add.w	d6,d2
	bcs.s	\3
	endc
	dbra	d4,\2
	endm

INSIDE	macro					; is a2 in the view?  Changes d3
	move.l	a2,d3
	sub.l	now+N_PAGE,d3
	cmpi.l	#VIEW*LINE_BYTES,d3
	bhs.s	\1
	endm

	SMALL_WAYS lit
	SMALL_WAYS fogged
	SMALL_WAYS near
	SMALL_WAYS far

; -----------------------------------------------------------------------------
; Where it lies in the picture, and its rows.  d0 = height of its foot.  Changes all but a6, a7
; DOS: MC94_1:1c600 (size and place), MC94_1:1ad60 (corner, steps, clipping);
; record: ../analysis/functions/sprites.md#1ad60
; -----------------------------------------------------------------------------
thing_place
	move.l	N_VIEW(a6),a0
	move.l	N_AHEAD(a6),d7
	sub.l	S_EYE+2*4(a0),d0
	muls.l	#THING_SCALE,d0
	divs.l	d7,d0
	add.l	S_EYE+6*4(a0),d0		; the pitch: * WIDTH >> 8
	move.l	N_SIDE(a6),d1
	move.l	N_ROLL_COS(a6),d4
	move.l	N_ROLL_SIN(a6),d5
	move.l	d1,d2				; its foot on the screen: d2, d3
	muls.l	d4,d2
	move.l	d0,d3
	muls.l	d5,d3
	sub.l	d3,d2
	swap	d2
	ext.l	d2
	addi.l	#WIDTH/2,d2
	muls.l	d5,d1
	muls.l	d4,d0
	add.l	d0,d1
	swap	d1
	ext.l	d1
	moveq	#VIEW/2,d3
	sub.l	d1,d3
	move.l	N_PICTURE(a6),a1		; its size: d6, d7
	moveq	#0,d1
	move.w	N_TALL(a6),d1
	mulu.w	#THING_SCALE,d1
	divu.l	d7,d1
	move.l	d1,d7
	moveq	#0,d6
	move.w	(a1),d6
	mulu.l	d1,d6
	moveq	#0,d0
	move.w	2(a1),d0
	divu.l	d0,d6
	tst.b	N_SHADOW(a6)
	beq.s	.thing
	lsr.l	#2,d7				; the shadow's: a quarter as high
	beq	.none
	tst.l	d6
	beq	.none
	move.l	d6,d0				; it begins at the foot
	muls.l	d4,d0
	moveq	#17,d1
	asr.l	d1,d0
	sub.l	d0,d2
	move.l	d6,d0
	muls.l	d5,d0
	neg.l	d0
	asr.l	d1,d0
	sub.l	d0,d3
	bra.s	.leaning
.thing	addq.l	#1,d6
	addq.l	#1,d7
	tst.b	N_UPRIGHT(a6)
	beq.s	.not_upright
	move.l	d6,d0				; upright: only its foot has turned
	add.l	d7,d0
	lsr.l	#2,d0
	muls.l	d0,d5
	swap	d5
	ext.l	d5
	neg.l	d5
	sub.l	d0,d5
	add.l	d5,d2
	muls.l	d0,d4
	swap	d4
	ext.l	d4
	neg.l	d4
	sub.l	d0,d4
	add.l	d4,d3
	clr.l	N_SHIFT(a6)
	clr.l	N_TILT(a6)
	st	N_FALLS(a6)
	move.l	d6,d4				; columns and rows
	move.l	d7,d5
	bra	.steps
.not_upright
	move.l	d6,d0				; the upper left corner
	muls.l	d4,d0
	asr.l	#1,d0
	move.l	d7,d1
	muls.l	d5,d1
	add.l	d1,d0
	swap	d0
	ext.l	d0
	sub.l	d0,d2
	move.l	d7,d0
	muls.l	d4,d0
	move.l	d6,d1
	muls.l	d5,d1
	asr.l	#1,d1
	sub.l	d1,d0
	swap	d0
	ext.l	d0
	sub.l	d0,d3
.leaning
	move.l	d5,d0				; how far a row begins beside the one above:
	bpl.s	.sine				; the way its left edge leans, over its rows
	neg.l	d0
.sine	mulu.l	d7,d0
	move.l	d7,d5				; rows
	swap	d5
	divu.l	d4,d5
	beq	.none
	divu.l	d5,d0
	mulu.l	d6,d4				; columns
	clr.w	d4
	swap	d4
	tst.l	d4
	beq	.none
	move.l	N_SLANT(a6),d1
	move.l	d1,N_TILT(a6)
	muls.l	d2,d1				; the row in which it begins, where x is 0
	swap	d1
	ext.l	d1
	move.b	N_LEFT(a6),N_FALLS(a6)
	beq.s	.rises
	neg.l	d0
	sub.l	d1,d3
	bra.s	.shift
.rises	add.l	d1,d3
	subq.l	#1,d3
.shift	move.l	d0,N_SHIFT(a6)

; d2 = x, d3 = top, d4 = columns, d5 = rows.  First, which rows can be seen at all?
.steps	move.l	d5,d6				; the first columns of the first and the last row
	subq.l	#1,d6
	muls.l	N_SHIFT(a6),d6
	swap	d6
	ext.l	d6
	add.l	d2,d6
	move.l	d2,d7
	cmp.l	d6,d7
	ble.s	.ordered
	exg	d6,d7
.ordered					; d7 = the leftmost, d6 = the rightmost
	add.l	d4,d6
	ble	.none
	cmpi.l	#WIDTH,d7
	bge	.none
	tst.l	d7
	bpl.s	.from_0
	moveq	#0,d7
.from_0	cmpi.l	#WIDTH,d6
	ble.s	.to_width
	move.l	#WIDTH,d6
.to_width
	subq.l	#1,d6
	move.l	N_TILT(a6),d0			; how far the tilt takes a row down, or up
	mulu.l	d0,d7
	swap	d7
	ext.l	d7
	mulu.l	d0,d6
	swap	d6
	ext.l	d6
	tst.b	N_FALLS(a6)
	bne.s	.down
	exg	d6,d7
	neg.l	d6
	neg.l	d7
.down	add.l	d3,d7				; the least and the most y of the first row
	add.l	d3,d6
	moveq	#0,d0				; the rows from d0 to before d1
	sub.l	d6,d0
	bpl.s	.first_row
	moveq	#0,d0
.first_row
	move.l	#VIEW,d1
	sub.l	d7,d1
	cmp.l	d5,d1
	ble.s	.last_row
	move.l	d5,d1
.last_row
	add.l	d0,d7				; does it reach over the edge above
	smi	N_CLIP(a6)
	add.l	d1,d6				; or below?
	cmpi.l	#VIEW,d6
	ble.s	.within
	st	N_CLIP(a6)
.within	move.l	d1,d7
	sub.l	d0,d7
	ble	.none
	move.w	d7,N_ROWS(a6)
	add.l	d0,d3
	move.l	d3,N_TOP(a6)
	move.l	d0,d1
	muls.l	N_SHIFT(a6),d1
	swap	d2
	clr.w	d2
	add.l	d1,d2
	move.l	d2,N_X(a6)
	move.l	d4,N_COLUMNS(a6)
	move.l	(a1),d1				; steps in the picture
	clr.w	d1
	divu.l	d4,d1
	move.l	d1,N_ACROSS(a6)
	move.l	#1<<24,d3
	divu.l	d1,d3
	move.w	d3,N_FROM(a6)
	addq.w	#1,d3
	move.w	d3,N_TO(a6)
	move.l	(a1),d1
	swap	d1
	clr.w	d1
	divu.l	d5,d1
	tst.b	N_SHADOW(a6)
	beq.s	.upwards
	subq.l	#1,d5				; the shadow has the lowest row first
	sub.l	d0,d5
	move.l	d5,d0
	mulu.l	d1,d0
	neg.l	d1
	bra.s	.v
.upwards
	mulu.l	d1,d0
.v	move.l	d0,N_V(a6)
	move.l	d1,N_DOWN(a6)
	bra.s	thing_rows
.none	rts

; -----------------------------------------------------------------------------
; The rows, in two loops that fit into the instruction cache.  First, for each row the columns between
; the first and the last pixel that is not clear, clipped; counted from the right for a mirrored picture.
; DOS: MC94_1:1ad60; record: ../analysis/functions/sprites.md#1ad60
;
; a4 = row of the picture, a3 = step in rows, d6 = its fraction, d5 = first column << 16, a5 = its step,
; a2 = where the row would be on the screen without tilt, a1 = where to, d7 = rows - 1
; -----------------------------------------------------------------------------
ROWS	macro					; \1 = 1: mirrored, \2 = 1: the horizon falls, \3 = 1: clip
.row\@	moveq	#0,d4
	move.b	1(a4),d4
	beq	.next\@				; nothing in it
	mulu.w	N_TO(a6),d4			; columns d1 to before d4
	lsr.l	#8,d4
	addq.w	#1,d4
	cmp.w	N_COLUMNS+2(a6),d4
	bls.s	.narrow\@
	move.w	N_COLUMNS+2(a6),d4
.narrow\@
	moveq	#0,d1
	move.b	(a4),d1
	mulu.w	N_FROM(a6),d1
	lsr.l	#8,d1
	move.l	d5,d0
	swap	d0				; where column 0 is on the screen
	move.w	d0,d2
	ifeq	\1
	add.w	d1,d2				; d2 = where the first one is
	bpl.s	.inside\@
	moveq	#0,d2
	move.w	d0,d1
	neg.w	d1
.inside\@
	add.w	d0,d4
	cmpi.w	#WIDTH,d4
	ble.s	.in_too\@
	move.w	#WIDTH,d4
.in_too\@
	sub.w	d2,d4
	else
	sub.w	d1,d2
	cmpi.w	#WIDTH,d2
	blt.s	.inside\@
	move.w	#WIDTH-1,d2
	move.w	d0,d1
	sub.w	d2,d1
.inside\@
	addq.w	#1,d0
	cmp.w	d0,d4
	ble.s	.in_too\@
	move.w	d0,d4
.in_too\@
	sub.w	d1,d4
	endc
	ble.s	.next\@
	ifne	\3				; does it begin and end in the view?
	move.w	d2,d0
	mulu.w	N_TILT+2(a6),d0
	swap	d0
	ifeq	\2
	neg.w	d0
	endc
	add.w	N_TOP+2(a6),d0
	cmpi.w	#VIEW,d0
	bhs.s	.cut\@
	move.w	d2,d0
	ifeq	\1
	add.w	d4,d0
	else
	sub.w	d4,d0
	endc
	mulu.w	N_TILT+2(a6),d0
	swap	d0
	ifeq	\2
	neg.w	d0
	endc
	add.w	N_TOP+2(a6),d0
	cmpi.w	#VIEW,d0
	blo.s	.whole\@
.cut\@	bsr	thing_clip
	ble.s	.next\@
.whole\@
	endc
	subq.w	#1,d4
	swap	d4
	moveq	#0,d3
	move.w	d2,d3
	mulu.w	N_TILT+2(a6),d3			; the tilt there: rows, and a fraction
	move.w	d3,d4
	lsr.l	#7,d3				; LINE_BYTES a row
	andi.w	#-LINE_BYTES,d3
	move.l	a2,a0
	ifeq	\2
	sub.l	d3,a0
	else
	add.l	d3,a0
	endc
	lea	(a0,d2.w*2),a0
	mulu.l	N_ACROSS(a6),d1
	swap	d1
	move.l	d1,(a1)+
	move.l	d4,(a1)+
	move.l	a4,(a1)+
	move.l	a0,(a1)+
.next\@	add.l	a5,d5
	lea	LINE_BYTES(a2),a2
	add.l	a3,a4
	add.w	N_DOWN+2(a6),d6
	bcc.s	.same\@
	add.w	N_STRIDE(a6),a4
.same\@
	ifne	\3
	addq.l	#1,N_TOP(a6)
	endc
	dbra	d7,.row\@
	bra	thing_pixels
	endm

thing_rows
	move.w	(a1),d2				; from row to row in the picture
	tst.b	N_COLOURS(a6)
	beq.s	.numbers
	add.w	d2,d2
.numbers
	addq.w	#2,d2
	move.w	d2,N_STRIDE(a6)
	lea	4(a1),a4
	move.w	N_V(a6),d0
	mulu.w	d2,d0
	add.l	d0,a4
	move.w	N_DOWN(a6),d0
	muls.w	d2,d0
	move.l	d0,a3
	move.w	N_V+2(a6),d6
	move.l	N_X(a6),d5
	move.l	N_SHIFT(a6),a5
	move.l	N_TOP(a6),d0
	lsl.l	#8,d0
	add.l	d0,d0
	move.l	N_PAGE(a6),a2
	add.l	d0,a2
	lea	rows,a1
	move.w	N_ROWS(a6),d7
	subq.w	#1,d7
	tst.b	N_MIRROR(a6)
	bne	.mirrored
	tst.b	N_CLIP(a6)
	bne	.clip
	tst.b	N_FALLS(a6)
	bne	.falls
	ROWS	0,0,0
.falls	ROWS	0,1,0
.clip	tst.b	N_FALLS(a6)
	bne	.falls_clip
	ROWS	0,0,1
.falls_clip
	ROWS	0,1,1
.mirrored
	move.w	N_COLUMNS+2(a6),d0		; its column 0 is the last one
	subq.w	#1,d0
	swap	d0
	clr.w	d0
	add.l	d0,d5
	tst.b	N_CLIP(a6)
	bne	.mirrored_clip
	tst.b	N_FALLS(a6)
	bne	.mirrored_falls
	ROWS	1,0,0
.mirrored_falls
	ROWS	1,1,0
.mirrored_clip
	tst.b	N_FALLS(a6)
	bne	.mirrored_falls_clip
	ROWS	1,0,1
.mirrored_falls_clip
	ROWS	1,1,1

; A row that may reach over the upper or lower edge: d2 = its first pixel on the screen, d4 = pixels,
; d1 = its first column.  The same of what is inside, d4 also as flags.  Changes d0, d3
; DOS: MC94_1:1ad60, its clipping; record: ../analysis/functions/sprites.md#1ad60
thing_clip
	movem.l	d5-d7,-(sp)
	move.l	N_TILT(a6),d6
	beq.s	.all				; its rows have been chosen
	move.w	d2,d5				; from column d5 to before d7
	move.w	d2,d7
	tst.b	N_MIRROR(a6)
	beq.s	.right
	addq.w	#1,d7
	move.w	d7,d5
	sub.w	d4,d5
	bra.s	.ends
.right	add.w	d4,d7
.ends	move.l	N_TOP(a6),d0
	move.l	d0,d3
	tst.b	N_FALLS(a6)
	beq.s	.rising
	neg.l	d0				; from the column that is in row 0
	neg.l	d3				; to the one that is in row VIEW
	addi.l	#VIEW,d3
	bra.s	.both
.rising	subi.l	#VIEW-1,d0
	addq.l	#1,d3
.both	tst.l	d3
	ble.s	.nothing
	tst.l	d0
	ble.s	.from
	bsr.s	.divide
	ext.l	d5
	cmp.l	d0,d5
	bge.s	.from
	cmpi.l	#WIDTH,d0
	bge.s	.nothing
	move.w	d0,d5
.from	move.l	d3,d0
	bsr.s	.divide
	ext.l	d7
	cmp.l	d0,d7
	ble.s	.to
	move.w	d0,d7
.to	tst.b	N_MIRROR(a6)
	beq.s	.from_left
	add.w	d2,d1
	subq.w	#1,d7
	move.w	d7,d2
	sub.w	d7,d1
	addq.w	#1,d7
	bra.s	.count
.from_left
	sub.w	d2,d1
	move.w	d5,d2
	add.w	d5,d1
.count	move.w	d7,d4
	sub.w	d5,d4
.all	movem.l	(sp)+,d5-d7			; (leaves the flags)
	tst.w	d4
	rts
.nothing
	moveq	#0,d4
	bra.s	.all
.divide	swap	d0				; 65536 * d0 / tilt, rounded up
	clr.w	d0
	add.l	d6,d0
	subq.l	#1,d0
	divu.l	d6,d0
	rts

; -----------------------------------------------------------------------------
; Then the pixels of the rows, up to a1, to the right, or to the left for a mirrored picture.
; DOS: MC94_1:1ad60; record: ../analysis/functions/sprites.md#1ad60
;
; a0 = row of the picture, a1 = colours, a2 = screen, d1 = column (its fraction in the upper half),
; d2 = fraction of the row, d3, d6 = their steps, a5 = a line, d4 = pixels - 1, d7 = 0,
; a3 = the next row, a4 = the end of them, a6 = for a shadow: how much is left of 32
; -----------------------------------------------------------------------------
TAKE	macro					; the next row
	movem.l	(a3)+,d1/d4/a0/a2
	ifnc	"\1","add"
	addq.l	#2,a2
	endc
	move.w	d4,d2
	swap	d4
	endm

STEP	macro					; \1 = add or sub, \2 = the loop, \3 = for the next row
	add.l	d3,d1
	addx.w	d7,d1
	\1.w	d6,d2
	bcs.s	.line\@
	dbra	d4,\2
	cmp.l	a4,a3
	bne.s	\3
	rts
.line\@	\1.l	a5,a2
	dbra	d4,\2
	cmp.l	a4,a3
	bne.s	\3
	rts
	endm

COLOURS	macro					; as PIXELS add, for a picture that has colours
	tst.w	d6
	beq.s	.level\@
.row\@	TAKE	add
.pixel\@	move.w	2(a0,d1.w*2),d0
	beq.s	.clear\@
	move.w	d0,(a2)+
	STEP	add,.pixel\@,.row\@
.clear\@
	addq.l	#2,a2
	STEP	add,.pixel\@,.row\@
.level\@
	TAKE	add
.flat\@	move.w	2(a0,d1.w*2),d0
	beq.s	.none\@
	move.w	d0,(a2)+
	add.l	d3,d1
	addx.w	d7,d1
	dbra	d4,.flat\@
	cmp.l	a4,a3
	bne.s	.level\@
	rts
.none\@	addq.l	#2,a2
	add.l	d3,d1
	addx.w	d7,d1
	dbra	d4,.flat\@
	cmp.l	a4,a3
	bne.s	.level\@
	rts
	endm

PIXELS	macro					; \1 = add or sub, \2 = (a2)+ or -(a2), \3 = addq or subq
	moveq	#0,d0
	tst.w	d6
	beq.s	.level\@
.row\@	TAKE	\1
.pixel\@	move.b	2(a0,d1.w),d0
	beq.s	.clear\@
	move.w	(a1,d0.w*2),\2
	STEP	\1,.pixel\@,.row\@
.clear\@
	\3.l	#2,a2
	STEP	\1,.pixel\@,.row\@
.level\@
	TAKE	\1
.flat\@	move.b	2(a0,d1.w),d0
	beq.s	.none\@
	move.w	(a1,d0.w*2),\2
	add.l	d3,d1
	addx.w	d7,d1
	dbra	d4,.flat\@
	cmp.l	a4,a3
	bne.s	.level\@
	rts
.none\@	\3.l	#2,a2
	add.l	d3,d1
	addx.w	d7,d1
	dbra	d4,.flat\@
	cmp.l	a4,a3
	bne.s	.level\@
	rts
	endm

TEST_b	macro
	tst.b	2(a0,d1.w)
	endm
TEST_w	macro
	tst.w	2(a0,d1.w*2)
	endm

SHADOW	macro					; \1 = add or sub, \2 = 0 or -2, \3 = 2 or 0: before and after, \4 = b or w
	cmpa.w	#24,a6
	bne.s	.far\@
.row\@	TAKE	\1
.near\@	TEST_\4				; what is there gets darker by a quarter
	beq.s	.clear\@
	move.w	\2(a2),d0
	lsr.w	#1,d0
	andi.w	#$7bef,d0
	move.w	d0,d5
	lsr.w	#1,d5
	andi.w	#$7bef,d5
	add.w	d5,d0
	move.w	d0,\2(a2)
.clear\@
	lea	\3+\2(a2),a2
	STEP	\1,.near\@,.row\@
.far\@	TAKE	\1
.next\@	TEST_\4
	beq.s	.nothing\@
	move.w	\2(a2),d0			; green in the upper half, red and blue in the lower
	move.w	d0,d5
	swap	d5
	move.w	d0,d5
	andi.l	#$07e0f81f,d5
	move.l	a6,d0
	mulu.l	d0,d5
	lsr.l	#5,d5
	andi.l	#$07e0f81f,d5
	move.w	d5,d0
	swap	d5
	or.w	d5,d0
	move.w	d0,\2(a2)
.nothing\@
	lea	\3+\2(a2),a2
	STEP	\1,.next\@,.far\@
	endm

thing_pixels
	move.l	a1,a4
	lea	rows,a3
	cmp.l	a4,a3
	beq	.none
	moveq	#0,d0
	move.w	N_ROW(a6),d0
	move.l	d0,d5
	lsl.l	#8,d0
	add.l	d0,d0
	move.l	N_LIGHT(a6),a1
	add.l	d0,a1
	lea	LINE_BYTES.w,a5
	tst.b	N_FALLS(a6)
	bne.s	.line
	lea	-LINE_BYTES.w,a5
.line	move.l	N_ACROSS(a6),d3
	swap	d3
	move.l	N_TILT(a6),d6
	moveq	#0,d7
	move.b	N_MIRROR(a6),d0
	tst.b	N_SHADOW(a6)
	beq	.picture
	lsr.l	#2,d5				; what a shadow leaves: 32 - light / 4 parts of 32
	moveq	#32,d4
	sub.l	d5,d4
	move.l	d4,a6
	tst.b	d0
	bne	.left_shadow
	tst.b	N_COLOURS+now
	bne	.shadow_of_colours
	SHADOW	add,0,2,b
.shadow_of_colours
	SHADOW	add,0,2,w
.left_shadow
	SHADOW	sub,-2,0,b
.picture
	tst.b	d0
	bne	.left
	tst.b	N_COLOURS(a6)
	bne	.colours
	PIXELS	add,(a2)+,addq
.colours
	COLOURS
.left	PIXELS	sub,-(a2),subq
.none	rts
