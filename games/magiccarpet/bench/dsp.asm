; =============================================================================
; Magic Carpet's landscape: the DSP56001 turns the grid into pairs of colours
;
; DOS: MC94_1:19050 (grid) and MC94_1:622e3 (triangle); record: ../analysis/landscape.md
; What the original does with the grid: 21 rows of 40 corners
; around the eye, turned within a quadrant, projected to whole pixels; two triangles
; a cell, far to near, texture and light linear on the screen; fog from cell 15 to 19.
;
; The tiles lie here, 16 colours each out of 32 palettes, 4 bits a texel.  Over the SSI
; go commands of two 16-bit words to loops that the 68030 has (land.s, draw_pairs), as
; in F030TREX's torus demo with TORUS_STREAM=pairs (OPTIMIZATION.md 3.23a):
;
;   entry for n pixels, 256 * y + x, then a word of two colours (left + 16 * right) for
;                                    each pair and one for a last single pixel
;   PAIR_PAL, 64 * palette + light   the pairs' colours from here on
;   PAIR_THING, 40 * row + column    here the things of that cell are drawn (row 0 is the far one)
;   PAIR_END, $4e75                  the end
;
; A triangle's steps are the same in all of its rows, and its corners are whole
; pixels, so a row needs no division.
;
; Commands (first host word):
;   0 PING                       -> $445346
;   1 LOADX addr,count,words    2 LOADY addr,count,words
;   3 PICTURE  15 numbers, waves (40 + 21), 840 corners, far row first, and for 20 rows
;              of cells two words with a bit a cell, from the left: something stands there
;              the commands over the SSI, then -> its units, FLUSH not counted, and how far
;              up the ground reaches at least (lowest), pixels * 512 before pitch and roll
;   4 IDLE     the same without sending, to time the DSP by itself
;   5 INIT     once, when the program is there as a whole
;
; Memory (data.py has the same numbers):
; X:0      colour -> right of a pair            Y:0     -> left of one, shifted for the SSI
; X:$40    texel column -> its words            Y:$40   -> factor for the shift
;                                               Y:$a0   pixels -> entry
; L:$e0    the cells with things
; X:$100   two rows of corners                  Y:$100  their flags, waves
; X:$240   tiles: words, X or Y, palette        Y:$200 = P:$200, the program
; X:$400   5 tiles                              Y:$900  the picture's corners
; X:$800   transmit ring                        Y:$c48  texture corners
; X:$1000  62 tiles, X:$3ea9 is TOS's loader    Y:$d48  67 tiles
;                                               Y:$800  1 / n for n < 256
;
; Numbers: a place on the map has 10 fractional bits (256 to a cell), a pixel 9,
; a texel and a light row 17.  A corner from the 68030: wave (1 bit), tile (7),
; height (8), turn of the tile (3), light - 28 (5).
; =============================================================================

M_PBC		equ	$ffe0
M_PCC		equ	$ffe1
M_PCDDR		equ	$ffe3
M_PCD		equ	$ffe5
M_HSR		equ	$ffe9
M_HRX		equ	$ffeb
M_HTX		equ	$ffeb
M_CRA		equ	$ffec
M_CRB		equ	$ffed
M_SR		equ	$ffee
M_TX		equ	$ffef
M_BCR		equ	$fffe
M_IPR		equ	$ffff

COLUMN		equ	$40
ROWA		equ	$0100		; X: 40 corners of x y light word
ROWB		equ	ROWA+160
TEXTAB		equ	$0240		; X: three words a tile
XRING		equ	$0800		; at a multiple of its size
RING		equ	2048
FLAGA		equ	$0100		; Y: 40 flags
FLAGB		equ	FLAGA+40
WAVES		equ	FLAGB+40	; Y: 40 along a row, 21 for the rows
MAP		equ	$0900		; Y
UVTAB		equ	$0c48		; Y: 32 times u v of four corners
RECIP		equ	$0800		; Y
HEADS		equ	$00a0		; Y
STAND		equ	$00e0		; L: 20 rows of 40 bits

PAIR_PAL	equ	222		; places in land.s's draw_pairs
PAIR_END	equ	238
PAIR_THING	equ	240

MARGIN		equ	320		; units that stay in the ring: more than it can
					; lose until the next look
ROW_UNITS	equ	520		; the most a row can take
FLUSH		equ	33
WIDE		equ	256
HIGH		equ	200
SCALE		equ	162		; sqrt (WIDE^2 + HIGH^2) / 2, as the original
EDGE		equ	$287000		; 18 cells: the outermost corners of the ground that is
					; drawn are farther, at 20 or at the sides of the grid
BESIDE		equ	192*512		; half the view's diagonal, and to the next corner
LIMIT		equ	$020000		; change of light a piece may have,
KEEP		equ	$020000		; and how far off loaded colours may be

; ---- L internal: 48 bit
		org	l:$10
xl		ds	1		; left edge, its step a row
xls		ds	1
xr		ds	1
xrs		ds	1

; ---- X internal, short addresses
		org	x:$14
colx		ds	1		; these come with a picture: a step along a row,
colz		ds	1
rowx		ds	1		; one to the next row,
rowz		ds	1
curx		ds	1		; the far row's first corner,
curz		ds	1
eyeh		ds	1
rcos		ds	1
rsin		ds	1
quad		ds	1		; 8 * quadrant
tcorner		ds	1		; the corner whose word has the cell's tile
parity		ds	1		; of the far row's first cell
leftn		ds	1		; cells left of the middle
midx		ds	1		; the middle of the view, moved by the pitch,
midy		ds	1		; * 512, and 8 for the rounding
kmask		ds	1		; constants, from P memory
kring		ds	1
kmargin		ds	1
kroom		ds	1
kline		ds	1
konstx_end
ll		ds	1		; at the left edge
ul		ds	1
vl		ds	1
ut		ds	1		; at the row's first pixel
vt		ds	1
lt		ds	1
line		ds	1		; the row's first pixel << 8, 256 a row
addr		ds	1		; and the piece's
palbase		ds	1		; the tile's palette * 64 << 8
yrow		ds	1		; * 512
yend		ds	1
lhalf		ds	1		; half a piece's light step
dl8		ds	1		; 8 times a pixel's
tmp		ds	1

; ---- Y internal, short addresses
		org	y:$14
kwide		ds	1
k8000		ds	1
k4000		ds	1
k15		ds	1
k100		ds	1
k200		ds	1
kfe0000		ds	1
k10000		ds	1
kkeep		ds	1
kpal		ds	1
konsty_end
ls		ds	1		; a row's steps at the left edge
us		ds	1
vs		ds	1
left		ds	1		; pixels left * 512
plen		ds	1		; a piece * 512
pstep		ds	1		; the same << 8
ppairs		ds	1
phead		ds	1
coarse		ds	1		; a texel is two pixels wide or wider
lsent		ds	1		; light of the colours in use
chunk		ds	1		; rows from one look to the next * 512
nrows		ds	1
mark		ds	1
total		ds	1
idle		ds	1
dl		ds	1		; a pixel's steps
du		ds	1
dv		ds	1

; ---- internal, longer addresses
		org	x:$80
C		ds	20		; four corners of x y light u v
vx		ds	1
vz		ds	1
vx0		ds	1
q		ds	1
hh		ds	1
wb		ds	1
farv		ds	1
nearv		ds	1
vbuf		ds	1
mapp		ds	1
word		ds	1
wbp		ds	1
ci		ds	1
pj		ds	1
rowsleft	ds	1
pa		ds	1		; a triangle's corners from top to bottom
pb		ds	1
pc		ds	1
side		ds	1
known		ds	1		; the cell's tile is set up
texnow		ds	1
spacenow	ds	1
edgef		ds	1
stepu		ds	1
stepv		ds	1
standp		ds	1		; the row's cells with things,
rowkey		ds	1		; 40 * row << 8
lowest		ds	1		; of the far corners in the view, how far up,
keepl		ds	1

		org	y:$80
raws		ds	4
farf		ds	1
nearf		ds	1
fbuf		ds	1
d2		ds	1

		org	l:$f4
stand		ds	1		; and what is left of them

		org	p:$0
		jmp	start
		org	p:$10			; SSI transmitter empty
		movep	x:(r7)+,x:<<M_TX
		nop
		movep	x:(r7)+,x:<<M_TX	; the same after an underrun
		nop

		org	p:$40
; =============================================================================
; The rows from x:<yrow to x:<yend.  All of this is on the chip.
; =============================================================================
rows
		move	x:<yend,a
		move	x:<yrow,x0
		sub	x0,a	y:<chunk,x1
		cmp	x1,a	x0,b
		tgt	x1,a
		move	a1,y1
		add	y1,b	y:<k4000,y0
		mpy	y1,y0,a	b1,x:<yrow
		move	a1,y:<nrows
		jsr	<look
		do	y:<nrows,rows_end
		move	x:<xl,a			; whole pixels (without the lower 24 bits: an
		move	x:<xr,b			; empty row has to be seen as one)
		move	x:<kmask,x1
		and	x1,a	y:<kwide,x0
		and	x1,b	x:<ll,y1
		cmp	x0,b	y1,x:<lt
		tgt	x0,b
		tst	a	x:<ul,x0
		jlt	<row_clip
		move	x:<vl,x1
row_in						; from a to b; x0, x1 = u, v
		move	a1,y1
		sub	y1,b	y:<k8000,y0	; 9 fractional bits, in the block at 32768
		jle	<row_next
		asr	a	b1,y:<left
		move	x:<line,y1
		add	y1,a
		mpy	x0,y0,a	a1,x:<addr
		mpy	x1,y0,b
		or	y0,a
		or	y0,b	a1,r4
		move	b1,r5

piece
		move	y:<left,a
		move	y:<plen,x0
		sub	x0,a	x:<lt,b
		jge	<piece_whole
		add	x0,a	a1,y:<left	; the last m pixels: left < 0 from here
		move	y:<k4000,y0
		move	a1,x1
		mpy	x1,y0,a	y:<k100,y0
		lsr	a	a1,r6
		mpy	x1,y0,a	a1,r0		; m / 32 in a0
		move	a0,x0
		move	x:<dl8,y0
		mac	x0,y0,b	y:(r6+n6),y1
		mac	x0,y0,b
piece_light					; b = light in the middle, y1 = the command,
		move	y:<lsent,x0		; r0 = pairs.  Other colours, unless those in
		tfr	b,a			; use are close enough
		sub	x0,a	y:<kkeep,x0
		abs	a
		cmp	x0,a	#0,a
		jgt	<light_new
light_ok
		move	y1,x:(r3)+
		move	y:<k4000,y0		; >> 9
		move	y:<k15,y1
		move	r4,x0
		move	r5,x1
		move	r0,a
		tst	a	x:<addr,b
		jeq	<run_end
		jset	#0,y:<coarse,coarse_run
		do	a1,fine_end
		mpy	x0,y0,a	b,x:(r3)+	; column
		mpy	x1,y0,b	a1,r1		; row
		move	(r5)+n5
		move	l:(r1),x
		add	x1,b	(r4)+n4
		move	b1,r2
		nop
fetch_1		move	x:(r2),x1		; (x or y: see cell_tile)
		mpy	x1,x0,a	r4,x0
		and	y1,a	r5,x1
		mpy	x0,y0,a	a1,r6
		mpy	x1,y0,b	a1,r1
		move	(r5)+n5
		move	l:(r1),x
		add	x1,b	(r4)+n4
		move	b1,r2
		move	y:(r6),b
fetch_2		move	x:(r2),x1
		mpy	x1,x0,a	r4,x0
		and	y1,a	r5,x1
		move	a1,r1
		nop
		move	x:(r1),a
		add	a,b
fine_end
run_end
		move	b,x:(r3)+
		move	y:<left,a
		tst	a
		jgt	<piece_more
		jclr	#9,y:<left,row_next
		mpy	x0,y0,a			; one more
		mpy	x1,y0,b	a1,r1
		nop
		move	l:(r1),x
		add	x1,b
		move	b1,r2
		nop
fetch_3		move	x:(r2),x1
		mpy	x1,x0,a
		and	y1,a
		move	a1,r6
		nop
		move	y:(r6),b
		move	b,x:(r3)+

row_next
		move	l:<xl,a
		move	l:<xls,x
		add	x,a	x:<ul,b
		move	a10,l:<xl
		move	l:<xr,a
		move	l:<xrs,x
		add	x,a	y:<us,x0
		move	a10,l:<xr
		add	x0,b	x:<vl,a
		move	b1,x:<ul
		move	y:<vs,x0
		add	x0,a	x:<ll,b
		move	a1,x:<vl
		move	y:<ls,x0
		add	x0,b	x:<line,a
		move	b1,x:<ll
		move	x:<kline,x0
		add	x0,a
		move	a1,x:<line
rows_end
		move	x:<yrow,a
		move	x:<yend,x0
		cmp	x0,a
		jlt	<rows
		rts

piece_more
		move	x:<addr,a
		move	y:<pstep,x0
		add	x0,a
		move	a1,x:<addr
		jmp	<piece
piece_whole
		move	a1,y:<left
		move	x:<lhalf,x0
		add	x0,b	y:<phead,y1
		move	b1,x1
		add	x0,b	y:<ppairs,r0
		move	b1,x:<lt
		tfr	x1,b
		jmp	<piece_light

coarse_run
		do	a1,coarse_end
		mpy	x0,y0,a	b,x:(r3)+
		mpy	x1,y0,b	a1,r1
		move	(r5)+n5
		move	l:(r1),x
		add	x1,b	(r4)+n4
		move	b1,r2
		nop
fetch_4		move	x:(r2),x1
		mpy	x1,x0,a	r4,x0
		and	y1,a	r5,x1
		move	a1,r6
		nop
		move	l:(r6),ab
		add	a,b
coarse_end
		jmp	<run_end

light_new
		tst	b	y:<kfe0000,x0
		tmi	a,b
		and	x0,b	y:<k10000,a
		move	b1,x0
		add	x0,a	y:<k4000,y0
		mpy	x0,y0,a	a1,y:<lsent	; >> 9: a level is one, for the SSI
		move	x:<palbase,x0
		add	x0,a	y:<kpal,x0
		move	x0,x:(r3)+
		move	a1,x:(r3)+
		jmp	<light_ok

row_clip					; the row starts left of the view
		tst	b
		jle	<row_next
		neg	a	b1,x:<tmp
		move	a1,y0
		move	y:<du,x0
		mpy	x0,y0,a	x:<ul,b
		rep	#14
		asl	a
		add	a,b	y:<dv,x0
		move	b1,x:<ut
		mpy	x0,y0,a	x:<vl,b
		rep	#14
		asl	a
		add	a,b	y:<dl,x0
		move	b1,x:<vt
		mpy	x0,y0,a	x:<ll,b
		rep	#14
		asl	a
		add	a,b	x:<ut,x0
		move	b1,x:<lt
		clr	a	x:<tmp,b
		move	x:<vt,x1
		jmp	<row_in

; -----------------------------------------------------------------------------
; Transmit ring.  The SSI interrupt sends a unit whenever the transmitter is free.
; A fast interrupt cannot test for the end, so the sender is off while fewer than
; MARGIN units are left.  R3 writes, R7 reads, both modulo RING.  Counts what has
; been written and waits until a row fits.  Changes a, x0.
; -----------------------------------------------------------------------------
look
		move	r3,a
		move	y:<mark,x0
		sub	x0,a	x:<kring,x0
		and	x0,a	y:<total,x0
		add	x0,a	r3,y:<mark
		move	a1,y:<total
		jset	#0,y:<idle,look_idle
look_more
		move	r3,a
		move	r7,x0
		sub	x0,a	x:<kring,x0
		and	x0,a	x:<kmargin,x0
		move	a1,a
		cmp	x0,a	x:<kroom,x0
		jlt	<look_low
		bset	#14,x:<<M_CRB
		cmp	x0,a
		jgt	<look_more
		rts
look_low	bclr	#14,x:<<M_CRB
look_idle	rts

; -----------------------------------------------------------------------------
; Commands.  Dsp_ExecBoot loads only what is on the chip: the rest comes by LOADY
; -----------------------------------------------------------------------------
start
		movep	#0,x:<<M_BCR		; Falcon's DSP RAM needs no wait states
		movep	#1,x:<<M_PBC		; host interface
		movep	#0,x:<<M_CRB
		movep	#$4000,x:<<M_CRA	; 16-bit words
		movep	#$0140,x:<<M_PCC	; SCK and STD to the SSI
		movep	#$0020,x:<<M_PCDDR	; PC5 is the frame line, by hand
		movep	#$1a00,x:<<M_CRB	; transmit, network mode, synchronous
		movep	#$0020,x:<<M_PCD	; raise the frame line
		movep	#$3000,x:<<M_IPR	; its interrupt at level 2
		andi	#$fc,mr
main
		jsr	<getw
		move	x0,n0
		move	#>commands,r0
		nop
		jmp	(r0+n0)
commands
		jmp	<c_ping
		jmp	<c_loadx
		jmp	<c_loady
		jmp	<c_picture
		jmp	<c_idle
		jmp	<c_init

getw
		jclr	#0,x:<<M_HSR,getw
		movep	x:<<M_HRX,x0
		rts

c_ping
		jclr	#1,x:<<M_HSR,c_ping
		movep	#$445346,x:<<M_HTX
		jmp	<main
c_loadx
		jsr	<getw
		move	x0,r0
		jsr	<getw
		do	x0,_e
_w		jclr	#0,x:<<M_HSR,_w
		movep	x:<<M_HRX,x:(r0)+
_e
		jmp	<main
c_loady
		jsr	<getw
		move	x0,r0
		jsr	<getw
		do	x0,_e
_w		jclr	#0,x:<<M_HSR,_w
		movep	x:<<M_HRX,y:(r0)+
_e
		jmp	<main
onchip_end

; =============================================================================
; The rest lies in external memory, where a fetch and a data access take turns
; =============================================================================
		org	p:$200
constants
		dc	$fffe00,RING-1,MARGIN,RING-24-ROW_UNITS,$010000
constantsy
		dc	WIDE*512,$008000,$004000,15,$100,$200,$fe0000,$010000
		dc	KEEP,PAIR_PAL*256

c_init
		move	#>constants,r4
		move	#kmask,r0
		do	#konstx_end-kmask,_x
		movem	p:(r4)+,x0
		move	x0,x:(r0)+
_x
		move	#kwide,r0
		do	#konsty_end-kwide,_y
		movem	p:(r4)+,x0
		move	x0,y:(r0)+
_y
		clr	a	#>-1,x0
		move	a1,x:spacenow		; the fetches are written for X
		move	x0,x:texnow
		move	#>RING-1,m3
		move	m3,m7
		move	#>$7fff,m4		; (no harm below 32768)
		move	m4,m5
		move	#HEADS,n6
		jmp	main

; =============================================================================
; One picture
; =============================================================================
c_idle
		move	#>1,x0
		jmp	picture
c_picture
		move	#>0,x0
picture
		move	x0,y:<idle
		move	#colx,r0
		do	#15,_p
_pw		jclr	#0,x:<<M_HSR,_pw
		movep	x:<<M_HRX,x:(r0)+
_p
		move	#>WAVES,r0
		do	#61,_a
_aw		jclr	#0,x:<<M_HSR,_aw
		movep	x:<<M_HRX,y:(r0)+
_a
		move	#>MAP,r0
		move	r0,x:mapp
		do	#840,_m
_mw		jclr	#0,x:<<M_HSR,_mw
		movep	x:<<M_HRX,y:(r0)+
_m
		move	#>STAND,r0
		move	r0,x:standp
		do	#20,_s
_s1		jclr	#0,x:<<M_HSR,_s1
		movep	x:<<M_HRX,x:(r0)
_s2		jclr	#0,x:<<M_HSR,_s2
		movep	x:<<M_HRX,y:(r0)+
_s
		clr	a
		move	a1,x:rowkey
		move	#>$800000,x1
		move	#>1,x0
		move	x1,y:<lsent
		move	x0,y:<total		; the padding
		move	#>$7fffff,x0
		move	x0,x:lowest
		move	#>XRING,r3
		move	r3,r7
		move	r3,y:<mark
		jset	#0,y:<idle,_quiet
_tx		jclr	#6,x:<<M_SR,_tx
		movep	#0,x:<<M_TX
_quiet
		move	#>WAVES+40,x0
		move	x0,x:wbp
		move	x:<parity,x0
		move	x0,x:pj
		move	#>ROWA,x0
		move	x0,x:farv
		move	x0,x:vbuf
		move	#>FLAGA,x0
		move	x0,y:farf
		move	x0,y:fbuf
		move	#>ROWB,x0
		move	x0,x:nearv
		move	#>FLAGB,x0
		move	x0,y:nearf
		jsr	corners
		move	#>20,x0
		move	x0,x:rowsleft
next_row
		move	x:nearv,x0
		move	x0,x:vbuf
		move	y:nearf,x0
		move	x0,y:fbuf
		jsr	corners
		jsr	<look
		; ---- the row's cells: from the left to the middle, then from the right
		move	x:standp,r0
		nop
		move	l:(r0),a
		move	a10,l:stand
		clr	a	x:<leftn,x0
		move	a1,x:ci
		cmp	x0,a
		jge	_right
_left		jsr	cell
		move	l:stand,a		; the leftmost bit
		asl	a
		move	a10,l:stand
		jscs	things
		move	x:ci,a
		move	#>1,x0
		add	x0,a	x:<leftn,x0
		move	a1,x:ci
		cmp	x0,a
		jlt	_left
_right		move	x:standp,r0
		nop
		move	l:(r0)+,a		; cell 38 to the right end
		rep	#9
		asr	a
		move	a10,l:stand
		move	r0,x:standp
		move	#>38,a
		move	a1,x:ci
_more		move	x:<leftn,x0
		cmp	x0,a
		jlt	_swap
		jsr	cell
		move	l:stand,a
		asr	a
		move	a10,l:stand
		jscs	things
		move	x:ci,a
		move	#>1,x0
		sub	x0,a
		move	a1,x:ci
		jmp	_more
_swap
		move	x:nearv,x0
		move	x:farv,x1
		move	x0,x:farv
		move	x1,x:nearv
		move	y:nearf,x0
		move	y:farf,x1
		move	x0,y:farf
		move	x1,y:nearf
		move	x:rowkey,a
		move	#>40*256,x0
		add	x0,a
		move	a1,x:rowkey
		move	x:pj,a
		move	#>1,x0
		eor	x0,a
		move	a1,x:pj
		move	x:rowsleft,a
		sub	x0,a
		move	a1,x:rowsleft
		jne	next_row

		jsr	<look
		move	y:<total,a
		move	#>2,x0
		add	x0,a	#>PAIR_END*256,x0
		move	a1,x1
		jset	#0,y:<idle,_answer
		move	x0,x:(r3)+
		move	#>$4e7500,x0		; rts
		move	x0,x:(r3)+
		move	#>$4e7100,x0		; nop
		rep	#FLUSH
		move	x0,x:(r3)+
		bset	#14,x:<<M_CRB
_drain		move	r7,a
		move	r3,x0
		cmp	x0,a
		jne	_drain
		bclr	#14,x:<<M_CRB
_last		jclr	#6,x:<<M_SR,_last
_answer		jclr	#1,x:<<M_HSR,_answer
		movep	x1,x:<<M_HTX
_answer2	jclr	#1,x:<<M_HSR,_answer2
		movep	x:lowest,x:<<M_HTX
		jmp	main

; =============================================================================
; A row of 40 corners to x:vbuf and y:fbuf
; flags: 1 behind the eye or too far, 2 left, 4 right, 8 above, 16 below the view
; =============================================================================
corners
		jsr	<look			; the ring must not run dry
		move	x:mapp,r0
		move	x:vbuf,r4
		move	y:fbuf,r5
		move	#>WAVES,r1
		move	x:wbp,r2
		move	#4,n4
		move	x:<curx,a
		move	a1,x:vx
		move	x:<rowx,x0
		add	x0,a	x:<curz,b
		move	a1,x:<curx
		move	b1,x:vz
		move	x:<rowz,x0
		add	x0,b	y:(r2)+,x0
		move	b1,x:<curz
		move	x0,x:wb
		move	r2,x:wbp
		do	#40,_corner
		move	x:vx,x0
		move	x:vz,y0
		mpy	x0,x0,a	x0,x:vx0
		mac	y0,y0,a	y0,x1		; the distance's square, 1 = 8192 squared
		tfr	x0,b	x:<colx,y0
		move	a,y:d2
		add	y0,b	x:<colz,y0
		tfr	x1,b	b1,x:vx
		add	y0,b	y:(r0)+,y1
		move	b1,x:vz
		move	#>$320000,y0		; 20 cells
		cmp	y0,a	y:(r1)+,x0	; (the column's wave)
		jge	_cull
		tfr	x1,a	#>-256*1024,y0
		cmp	y0,a	#>128*1024,y0
		jle	_cull
		cmp	y0,a
		tlt	y0,a
		move	a1,x1
		move	#>SCALE*512,a		; half the scale / z
		andi	#$fe,ccr
		rep	#24
		div	x1,a
		move	a0,x:q
		; ---- height over the eye, light
		tfr	y1,a	#>$00ff00,x1
		and	x1,a	#>$40,y0
		move	a1,x1
		mpy	x1,y0,b	#>$1f,x1
		move	b0,b
		tfr	y1,a	x:<eyeh,y0
		sub	y0,b
		and	x1,a	#>$010000,y0
		move	a1,x1
		mpy	x1,y0,a	#>28*$20000+$10000,x1
		move	a0,a
		add	x1,a	x:wb,x1
		jclr	#23,y1,_still
		mpyr	x0,x1,b	b1,x:hh		; the waves: 8 rows of light, 64 of height
		move	b,x0			; (b, not b1: -1 * -1 is limited)
		move	x:hh,b
		move	#>$100000,y0
		mac	x0,y0,a	#>$010000,y0
		mac	-x0,y0,b
_still
		move	b,x:hh
		move	a1,x0			; the light
		; ---- fog from cell 15 to 19
		move	y:d2,b
		move	#>$1c2000,x1		; 15 cells
		cmp	x1,b	#>$2d2000,a	; 19
		jle	_near
		move	#>EDGE,x1
		cmp	x1,b
		jsge	far_edge
		sub	b,a	#>$787878,y0	; 1 / the difference / 8
		jle	_fogged
		move	a1,x1
		mpy	x1,y0,a
		asl	a
		asl	a
		asl	a
		move	a,x1
		mpy	x0,x1,a
		jmp	_lit
_fogged		clr	a
		jmp	_lit
_near		tfr	x0,a
_lit		move	a1,x:<lt
		; ---- to the screen
		move	x:vx0,x0
		move	x:q,y0
		mpy	x0,y0,a	x:hh,x1
		mpy	x1,y0,b	a,x0
		move	b,x1
		move	y1,x:word
		move	x:<rcos,y0
		move	x:<rsin,y1
		move	x:<midx,a
		mac	x0,y0,a	x:<midy,b
		mac	-x1,y1,a
		mac	-x1,y0,b
		mac	-x0,y1,b	x:<kmask,x0
		and	x0,a
		and	x0,b	a1,x0
		move	b1,x1
		move	x0,x:(r4)+
		move	x1,x:(r4)+
		clr	b	x:<lt,y0
		move	y0,x:(r4)+
		move	x:word,y0
		move	y0,x:(r4)+
		tfr	x0,a	#>WIDE*512,y0
		tst	a
		jge	_f1
		bset	#1,b1
_f1		cmp	y0,a	#>HIGH*512,y0
		jlt	_f2
		bset	#2,b1
_f2		tfr	x1,a
		tst	a
		jge	_f3
		bset	#3,b1
_f3		cmp	y0,a
		jlt	_f4
		bset	#4,b1
_f4		move	b1,y:(r5)+
		jmp	_next
_cull
		move	#>1,x0
		move	x0,y:(r5)+
		move	(r4)+n4
_next		nop
_corner
		move	r0,x:mapp
		rts

; Where the ground ends: no sky is seen below the lowest of its outermost corners.
; Keeps x0, y1, a, b.  Target artefact, for land.s, fill_sky
far_edge
		move	x0,x:keepl
		move	x:vx0,x1
		move	x:q,y0
		mpy	x1,y0,a	#>BESIDE,x0
		abs	a	x:hh,x1
		cmp	x0,a	x:lowest,x0
		jgt	_no
		mpy	x1,y0,a
		cmp	x0,a
		jge	_no
		move	a,x:lowest
_no		move	x:keepl,x0
		move	#>$2d2000,a
		rts

; =============================================================================
; The things of cell x:ci are drawn now, whether the cell itself was drawn or not,
; unless its far left corner is out of reach.  DOS: MC94_1:19050; record:
; ../analysis/functions/sprites.md#19050
; =============================================================================
things
		move	x:ci,x0
		move	y:farf,a
		add	x0,a
		move	a1,r2
		nop
		jset	#0,y:(r2),_no
		jsr	<look
		move	#>PAIR_THING*256,x0
		move	x0,x:(r3)+
		move	x:ci,x0
		move	#>$80,y0
		mpy	x0,y0,a	x:rowkey,x0
		move	a0,a
		add	x0,a
		move	a1,x:(r3)+
_no		rts

; =============================================================================
; A cell, x:ci from the left: its corners are C and C+5 far, C+10 and C+15 near
; =============================================================================
CORNER_TO	macro
		move	x:(r0)+,x0
		move	x0,x:(r1)+
		move	x:(r0)+,x0
		move	x0,x:(r1)+
		move	x:(r0)+,x0
		move	x0,x:(r1)+n1
		move	x:(r0)+,x0
		move	x0,y:(r6)+
		endm

cell
		move	x:ci,x0
		move	y:farf,a
		add	x0,a	y:nearf,b
		add	x0,b	a1,r2
		move	b1,r5
		nop
		move	y:(r2)+,x0
		tfr	x0,a
		tfr	x0,b	y:(r2),x0
		or	x0,a
		and	x0,b	y:(r5)+,x0
		or	x0,a
		and	x0,b	y:(r5),x0
		or	x0,a
		and	x0,b
		jset	#0,a1,_out
		tst	b
		jne	_out
		jsr	<look			; (nothing may be drawn for a long time)
		move	x:ci,a
		asl	a	#C,r1
		asl	a	#raws,r6
		move	a1,y1
		move	x:farv,x0
		add	x0,a	#3,n1
		move	a1,r0
		move	x:nearv,b
		CORNER_TO
		CORNER_TO
		add	y1,b	#8,n0
		move	#>4,x0
		add	x0,b
		move	b1,r0
		nop
		CORNER_TO
		move	(r0)-n0
		CORNER_TO
		clr	a	x:ci,x1
		move	a1,x:known
		move	x:pj,a
		eor	x1,a
		jclr	#0,a1,_even
		move	#C,r0
		move	#C+15,r1
		move	#C+5,r2
		jsr	triangle
		move	#C+15,r0
		move	#C+10,r1
		move	#C+5,r2
		jmp	triangle
_even
		move	#C,r0
		move	#C+10,r1
		move	#C+5,r2
		jsr	triangle
		move	#C,r0
		move	#C+15,r1
		move	#C+10,r2
		jmp	triangle
_out		rts

; the cell's texture corners, tile and palettes; r0-r2 are kept
cell_tile
		move	a1,x:known		; (not 0)
		move	x:<tcorner,n4
		move	#raws,r4
		move	#C+3,r5
		move	y:(r4+n4),a
		move	a1,x1
		move	#>$e0,x0		; its turn * 32, the quadrant * 8
		and	x0,a	x:<quad,x0
		add	x0,a	#>UVTAB,x0
		add	x0,a	#4,n5
		move	a1,r4
		nop
		do	#4,_uv
		move	y:(r4)+,x0
		move	x0,x:(r5)+
		move	y:(r4)+,x0
		move	x0,x:(r5)+n5
_uv
		tfr	x1,a	#>$7f0000,x0
		and	x0,a	#>$80,y0
		move	a1,x0
		mpy	x0,y0,a	x:texnow,x0
		move	a1,a
		cmp	x0,a	a1,x:texnow
		jeq	_done
		tfr	a,b
		asl	a	#>TEXTAB,x0
		add	b,a	#>32,y0
		add	x0,a	#COLUMN,r5
		move	a1,r4
		nop
		move	x:(r4)+,a
		move	a1,x:COLUMN+63		; (rounding may leave the tile)
		do	#5,_col
		rep	#6
		move	a1,x:(r5)+
		add	y0,a
_col
		rep	#4
		move	a1,x:(r5)+
		move	x:(r4)+,a
		move	x:(r4)+,x0		; the colours may stay, if the palette does
		move	x:<palbase,b
		cmp	x0,b	x0,x:<palbase
		jeq	_same
		move	#>$800000,x0
		move	x0,y:<lsent
_same		move	x:spacenow,x0
		cmp	x0,a	a1,x:spacenow
		jeq	_done
		move	#>fetch_x,r4
		tst	a
		jeq	_x
		move	#>fetch_y,r4
_x
		nop
		movem	p:(r4),x0
		movem	x0,p:fetch_1
		movem	x0,p:fetch_2
		movem	x0,p:fetch_3
		movem	x0,p:fetch_4
_done		rts
fetch_x		move	x:(r2),x1
fetch_y		move	y:(r2),x1

; =============================================================================
; A triangle, its corners at r0, r1, r2
; =============================================================================
triangle
		move	x:(r0)+,x0		; does it face us?
		move	x:(r0)-,y0
		move	x:(r1)+,a
		sub	x0,a	x:(r1)-,b
		sub	y0,b	a1,x1
		move	b1,y1
		move	x:(r2)+,a
		sub	x0,a	x:(r2)-,b
		sub	y0,b	a1,x0
		move	b1,y0
		mpy	x1,y0,a
		mac	-x0,y1,a	x:known,b
		jge	_out
		tst	b	#>1,a
		jseq	cell_tile
		; ---- from top to bottom: r0, r1, r2
		move	#1,n0
		move	n0,n1
		move	n0,n2
		move	x:(r0+n0),a
		move	x:(r1+n1),x0
		cmp	x0,a
		jle	_s1
		move	r0,x1
		move	r1,r0
		move	x1,r1
_s1		move	x:(r2+n2),x0
		move	x:(r1+n1),a
		cmp	x0,a
		jle	_s2
		move	r1,x1
		move	r2,r1
		move	x1,r2
_s2		move	x:(r0+n0),a
		move	x:(r1+n1),x0
		cmp	x0,a
		jle	_s3
		move	r0,x1
		move	r1,r0
		move	x1,r1
_s3		move	r0,x:pa
		move	r1,x:pb
		move	r2,x:pc
		move	x:(r2+n2),b		; is any of it in the view?
		tst	b	x:(r0+n0),x0
		jle	_out
		tfr	x0,a	#>HIGH*512,x1
		cmp	x1,a
		jge	_out
		sub	x0,b	x:(r1+n1),a
		jeq	_out
		; ---- how far down is the middle corner, and how far from the long edge?
		sub	x0,a	b1,x0
		cmp	x0,a	#>$7fffff,x1
		jge	_r
		move	a1,y1
		move	#>256*512,b
		cmp	x0,b	y:<k4000,y0
		jle	_slow
		mpy	x0,y0,a	#>RECIP,x0	; rows * 1 / rows
		add	x0,a
		mpy	y1,y0,b	a1,r4
		move	b1,x1
		move	y:(r4),x0
		mpy	x1,x0,a
		asr	a
		move	a0,x1
		jmp	_r
_slow		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,x1
_r
		move	x:(r0)+,x0
		move	x:(r2)+,a
		sub	x0,a	x:(r1)+,b
		sub	x0,b	a1,y0
		mac	-x1,y0,b	(r0)+
		move	b1,x0
		move	x0,x:side
		tfr	x0,b	(r1)+
		abs	b	(r2)+
		jeq	_out
		move	#>32*512,x0
		cmp	x0,b	#>8*512,x0
		jlt	_rows
		move	#>512,x0
_rows		move	x0,y:<chunk
		move	b1,x0			; 1 / width, 0 below a pixel
		clr	b	y:<k200,a
		cmp	x0,a
		jgt	_w
		move	#>$7fffff,b
		jeq	_w
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,b
_w		move	x:side,a
		tst	a	b1,y1
		jpl	_right
		neg	b
		move	b1,y1
_right
		; ---- a pixel's steps of light, u, v
		move	#dl,r4
		do	#3,_grad
		move	x:(r0)+,x0
		move	x:(r2)+,a
		sub	x0,a	x:(r1)+,b
		sub	x0,b	a1,y0
		mac	-x1,y0,b
		move	b1,x0
		mpyr	x0,y1,b
		move	b1,y:(r4)+
_grad
		move	y:<dl,a
		asl	a
		asl	a
		asl	a
		move	a,x:<dl8
		; ---- how long a piece may be
		move	x:<dl8,a
		tfr	a,b	#>LIMIT/4,x0
		abs	b	#>HEADS+32,r4
		cmp	x0,b	#>32*512,x1
		jle	_long
		move	#>LIMIT/2,x0
		cmp	x0,b	#>16*512,x1
		move	#>HEADS+16,r4
		jle	_len
		asr	a	#>8*512,x1
		move	#>HEADS+8,r4
		jmp	_len
_long		asl	a
_len		move	a1,x:<lhalf
		move	x1,y:<plen
		move	x1,a
		asr	a	y:(r4),x0
		move	a1,y:<pstep
		move	x0,y:<phead
		move	a1,x0
		move	y:<k4000,y0
		mpy	x0,y0,a	#0,r6
		move	a1,y:<ppairs
		move	y:<k8000,y0		; 9 fractional bits; twice as much, if the
		move	y:<du,x0		; same texel does for two pixels
		mpyr	x0,y0,a	y:<dv,x0
		mpyr	x0,y0,b
		move	a1,x0
		move	b1,x1
		abs	a	#>256,y0
		cmp	y0,a
		jge	_fine
		abs	b
		cmp	y0,b
		jge	_fine
		tfr	x0,a	#1,r6
		tfr	x1,b
		asl	a
		asl	b	a1,x0
		move	b1,x1
_fine		move	r6,y:<coarse
		move	x0,x:stepu
		move	x1,x:stepv
		; ---- where it begins
		move	x:pa,r4
		move	#1,n4
		clr	b
		move	x:(r4+n4),a
		tst	a	#>$40,y0
		tmi	b,a
		move	a1,x:<yrow
		move	a1,x0
		mpy	x0,y0,a
		move	a0,x:<line
		; ---- the long edge
		move	x:pc,r5
		jsr	edge_side
		; ---- down to the middle corner, and on
		move	x:pa,r4
		move	x:pb,r5
		jsr	_part
		move	x:pb,r4
		move	x:pc,r5
_part
		move	#1,n5
		move	#>HIGH*512,x0
		move	x:(r5+n5),a
		cmp	x0,a	x:<yrow,x1
		tgt	x0,a
		cmp	x1,a	a1,x:<yend
		jle	_out
		move	x:side,a		; the other side
		neg	a
		jsr	edge_of
		move	x:stepu,n4
		move	x:stepv,n5
		jmp	<rows
_out		rts

; The edge from the corner at r4 to the one at r5: its place in row yrow and its
; step.  On the left the light and the texture go with it.
edge_side
		move	x:side,a
edge_of						; a > 0: left
		move	#1,n4
		tst	a	#xl,r6
		jgt	_left
		move	#xr,r6
_left		move	a1,x:edgef
		move	n4,n5
		move	x:(r4+n4),x0
		move	x:(r5+n5),a
		sub	x0,a	x:<yrow,b
		sub	x0,b	a1,x0		; rows down, and rows in all
		tfr	b,a
		clr	b
		tst	a
		jle	_top
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,b
_top		move	b1,x1
		move	#>256*512,a
		cmp	x0,a	y:<k4000,y0
		jle	_slow
		mpy	x0,y0,a	#>RECIP,x0
		add	x0,a
		move	a1,r1
		nop
		move	y:(r1),y1
		jmp	_one
_slow		move	y:<k200,a
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,y1
_one
		move	#2,n4
		move	n4,n5
		move	x:(r4)+n4,x0
		move	x:(r5)+n5,a
		sub	x0,a	#>1,b		; 1/512 pixel more: 1 / rows is cut off, and
		add	x0,b	a1,y0		; edges in one line, some of them exact, have
		tfr	b,a			; to meet the same pixels
		mac	x1,y0,a
		mpy	y1,y0,b	a10,l:(r6)+
		move	b10,l:(r6)+
		move	x:edgef,a
		tst	a	#ll,r1
		jle	_x
		move	#ls,r2
		do	#3,_x
		move	x:(r4)+,x0
		move	x:(r5)+,a
		sub	x0,a
		move	a1,y0
		tfr	x0,a
		macr	x1,y0,a
		mpyr	y1,y0,b	a1,x:(r1)+
		move	b1,y:(r2)+
_x
		rts

		end
