; =============================================================================
; Descent flight demo: the DSP56001 turns the level into 68030 code
;
; The portal walk, clipping and edges are the benchmark's (../bench/dsp.asm); the
; drawing is F030TREX's new renderer (TREX/torus, OPTIMIZATION.md 3.22 and 3.23):
; the textures lie here, 14 colours each, 4 bits a texel, and for every picture the
; DSP sends the instructions that draw it, 16 bits at a time over the SSI:
;
;   movem.l d16(sp),d0-d7/a0-a5    another texture or light level
;   lea     xxx.l,a6               to a wall's first row,
;   lea     d16(a6),a6             to its next one
;   move.w  Rn,(a6)+               a pixel
;   move.l  Rn,(a6)+               two pixels of one colour
;   move.w  d16(sp),(a6)+          the same where the light changes fast: colours
;   move.l  d16(sp),(a6)+          straight out of the palettes
;
; and rts behind the last one.  The first unit of a picture is padding, FLUSH units
; of nop push the rts out of the DMA's FIFO.
;
; What is new against the torus: textures repeat, perspective is exact every 16
; pixels, light changes every 16, 8 or 2, textures lie in X and in Y memory, and the
; texel loop looks at two pixels at a time: equal ones become a move.l, others two
; move.w.  Where a texel is at least two pixels wide it is looked up once for two.
;
; Commands (first host word):
;   0 PING                       -> $445346
;   1 LOADX addr,count,words    2 LOADY addr,count,words
;   3 PICTURE  eye (3), matrix rows (9, x and z by .625), cell, page
;              the code over the SSI, then -> its units, FLUSH not counted
;   4 IDLE     the same without the code: -> the units there would have been;
;              nothing is sent, so the DSP's own time can be taken
;   5 INIT     once, when the program is there as a whole
;
; Memory (data.py has the same numbers):
; X:0      colour -> move.l (a unit)            Y:0     -> move.w
; X:$40    texel column -> its words            Y:$40   -> factor for the shift
; X:$100   cells: stamps, marks, order, windows Y:$100  clipping, work list, 1/n
; X:$376   textures: columns, X or Y, palette   Y:$200 = P:$200, the program
; X:$400   transmit ring                        Y:$900  corners
; X:$800   cells and their ways and walls       Y:$10e0 17 textures
; X:$1569  15 textures; X:$3ea9 is TOS's loader: not touched
;
; A texel coordinate has 9 fractional bits.  R4 and R5 count modulo 32768 in the
; block at 32768, so they repeat after 64 texels, and the column is at once its
; address in the table at L:$40.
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

CELLS		equ	90		; as many as data.py allows
COLUMN		equ	$40
SSTAMP		equ	$0100		; X: picture a cell was queued in
PEND		equ	SSTAMP+CELLS	; X: 1 while it is on the work list
QUEUE		equ	PEND+CELLS	; X: cells in the order found
SWIN		equ	QUEUE+CELLS	; X: a cell's window, four words
TEXTAB		equ	$0376		; X: three words a texture
XRING		equ	$0400
RING		equ	1024
CELLTAB		equ	$0800		; X: ways, walls: address | count << 16
CLIPA		equ	$0100		; Y: 9 corners of x y z u v l
CLIPB		equ	CLIPA+54
WORK		equ	CLIPB+54	; Y: 128
RECIP		equ	$01ec		; Y: 1/n for n = 0..16
VERTS		equ	$0900		; Y: stamp, x y z from the eye, x y z

MARGIN		equ	320		; units that stay in the ring: more than it can
					; lose until the next look
ROW_UNITS	equ	520		; the most a row can take
LEVEL		equ	$010000		; a piece is lit as a whole, if its light changes by
HALVES		equ	$020000		; up to one level, and in halves up to two
FLUSH		equ	33
WIDE		equ	256
HIGH		equ	200
NEAR		equ	640		; .625 of a unit

; ---- L internal: 48 bit
		org	l:$80
lval		ds	5		; left edge: x q uoz voz l
rval		ds	5		; right edge
lstep		ds	5		; a row's part
rstep		ds	5

; ---- X internal, short addresses
		org	x:$10
eye		ds	3		; these come with a picture
mat		ds	9
seg		ds	1
page		ds	1
kring		ds	1		; constants, from P memory
kmargin		ds	1
kroom		ds	1
k255		ds	1
k256		ds	1
kline		ds	1
konstx_end
stamp		ds	1
line		ds	1		; the row's address << 8: 16 bits of it
pos		ds	1		; where a6 will be, the same way
first		ds	1		; first pixel * 256
npix		ds	1		; pixels left * 256
wl		ds	1		; window * 256
wr		ds	1
u0		ds	1		; where a piece starts
light0		ds	1
t		ds	1		; along the row, 1 = the right edge
t0		ds	1
inv		ds	1		; 256 / width
yrow		ds	1
yend		ds	1
lyend		ds	1
ryend		ds	1
nv		ds	1
qtail		ds	1
lcur		ds	1
rcur		ds	1
tmp		ds	1
orm		ds	1
andm		ds	1
loopi		ds	1
newn		ds	1
srcb		ds	1
reccnt		ds	1
recptr		ds	1

; ---- Y internal, short addresses
		org	y:$10
kff00		ds	1
k8000		ds	1
k4000		ds	1
k15		ds	1
kff0000		ds	1
k200000		ds	1
kmovem		ds	1
kmovem2		ds	1
klea		ds	1
kleafar		ds	1
kr16		ds	1		; 1/16
k4096		ds	1		; 16 pixels * 256
k80		ds	1
k1		ds	1
kfull		ds	1
klevel		ds	1		; change of light that a piece takes in one,
khalves		ds	1		; and in two halves
k512		ds	1
kdirw		ds	1		; move.w d16(sp),(a6)+
kdirl		ds	1		; move.l d16(sp),(a6)+
konsty_end
dval		ds	4		; right - left: q uoz voz l
v0		ds	1
endx		ds	1
scale		ds	1		; 1 / pixels of the piece
pairs		ds	1
odd		ds	1
run		ds	1		; pairs to draw with one light,
left		ds	1		; and those of the piece after them
light		ds	1		; of a half or a pair of pixels, << 16,
dlight		ds	1		; its change to the next,
lbase		ds	1		; and its palette from the 68030's stack << 8
lsent		ds	1		; light level in the registers << 16
pal		ds	1		; its palettes from the 68030's stack << 8
far		ds	1		; not 0: the row needs an address of its own
mark		ds	1
total		ds	1
texnow		ds	1
spacenow	ds	1
idle		ds	1
segi		ds	1
top		ds	1
guard		ds	1
rec0		ds	1

; ---- internal, longer addresses
		org	x:$a0
attr		ds	12		; u v l of four corners
dist		ds	10
vofs		ds	4
dstb		ds	1
planes		ds	1
plane		ds	1
wx0		ds	1
wy0		ds	1
wx1		ds	1
wy1		ds	1
bx0		ds	1
bx1		ds	1
by0		ds	1
by1		ds	1
child		ds	1
whead		ds	1
wtail		ds	1
dy		ds	1
etfrac		ds	1
einv		ds	1

		org	y:$a0
SCR		ds	54		; 9 of sx sy q uoz voz l
dtmp		equ	$e0		; 3, a modulo buffer

		org	p:$0
		jmp	start
		org	p:$10			; SSI transmitter empty
		movep	x:(r7)+,x:<<M_TX
		nop
		movep	x:(r7)+,x:<<M_TX	; the same after an underrun
		nop

		org	p:$40
; =============================================================================
; The rows of a polygon.  All of this is on the chip.
; =============================================================================
row
		move	x:<yrow,x0
		move	x:<lyend,a
		cmp	x0,a	x:<ryend,b
		jle	<row_left
row_l		cmp	x0,b
		jle	<row_right
row_draw
		jsr	<look
		move	#lval,r0
		move	#rval,r1
		move	x:<k255,x1
		move	x:(r0)+,x0		; left x
		tfr	x0,a	x:(r1)+,y0	; right x
		add	x1,a	y:<kff00,y1
		and	y1,a	x:<wl,x1	; first pixel * 256
		cmp	x1,a
		tlt	x1,a
		tfr	y0,b	x:<k255,x1
		add	x1,b	a1,x:<first
		and	y1,b	x:<wr,x1
		cmp	x1,b
		tgt	x1,b
		move	a1,x1
		sub	x1,b	b1,y:<endx
		jle	<row_none
		move	b1,x:<npix
		sub	x0,a			; from the edge to the first pixel
		tfr	y0,b	a1,y1
		sub	x0,b			; width
		move	b1,x0
		move	x:<k256,b
		cmp	x0,b	#0,x1
		jge	<row_narrow
		andi	#$fe,ccr
		rep	#24
		div	x0,b
		move	b0,x1			; a pixel / width
		move	x:<k256,b
		cmp	y1,b	y:<k4000,y0
		jle	<row_divide		; the window cuts the row
		mpy	y0,y1,a			; from edge to pixel / width
		move	a0,y0
		mpy	x1,y0,a	x1,x:<inv
		move	a1,x1
row_t
		move	x1,x:<t0
		move	x1,x:<t
		move	#dval,r4		; right - left
		move	x:(r1)+,a
		move	x:(r0)+,x0
		sub	x0,a	x:(r0)+,x0
		move	x:(r1)+,b	a,y:(r4)+
		sub	x0,b	x:(r0)+,x0
		move	x:(r1)+,a	b,y:(r4)+
		sub	x0,a	x:(r0)+,x0
		move	x:(r1)+,b	a,y:(r4)+
		sub	x0,b
		move	b,y:(r4)+
		jsr	<evaluate
		move	y1,x:<u0
		move	x1,y:<v0
		move	b1,x:<light0

		; ---- where the row begins
		move	y:<far,a
		tst	a	x:<line,a
		jne	<row_far
		move	x:<first,x0
		add	x0,a	y:<klea,x1
		add	x0,a	x:<pos,x0
		sub	x0,a	x1,x:(r3)+	; lea d16(a6),a6
		move	a1,x:(r3)+
row_placed
		move	x:<line,a
		move	y:<endx,x0
		add	x0,a
		add	x0,a
		move	a1,x:<pos

		; ---- 16 pixels at a time
row_piece
		move	x:<npix,a
		move	y:<k4096,x0
		sub	x0,a
		jle	<row_last
		move	a1,x:<npix
		move	x:<inv,a		; 16 pixels on
		asl	a	x:<t,x0
		asl	a
		asl	a
		asl	a
		add	x0,a
		move	a1,x1
		move	a1,x:<t
		jsr	<evaluate
		move	y:<kr16,y0
		move	y:<kfull,a
		jsr	<piece
		jmp	<row_piece
row_last					; a = pixels * 256 - 4096
		add	x0,a	x:<k256,x0
		sub	x0,a	y:<k8000,y0	; steps to the last pixel
		jeq	<row_one
		move	a1,x0
		mpy	x0,y0,a	x:<inv,y0
		move	a1,x0			; (in the whole row, if it is short)
		move	a1,n5
		move	x0,x:<tmp
		; the last pixel of the row: t0 + (all its pixels - 1) / width
		move	y:<endx,a
		move	x:<first,x1
		sub	x1,a	x:<k256,x1
		sub	x1,a	y:<k8000,y1
		move	a1,x1
		mpy	x1,y1,a
		move	a1,x1
		mpy	x1,y0,a	x:<t0,x0
		asr	a
		move	a0,a
		add	x0,a
		move	a1,x1
		jsr	<evaluate
		move	#RECIP,r0
		move	n5,n0
		nop
		move	y:(r0+n0),y0
		move	x:<tmp,a
		move	y:<k1,x0
		add	x0,a
		jsr	<piece
		jmp	<row_next
row_one
		move	x:<light0,b
		move	x:<u0,y1
		move	y:<v0,x1
		move	y:<kr16,y0
		move	y:<k1,a
		jsr	<piece
row_next
		clr	a
		move	a1,y:<far
row_step
		; ---- one row on
		move	#lval,r0
		move	#lstep,r1
		move	#rval,r2
		move	#rstep,r5
		do	#5,row_stepped
		move	l:(r0),a
		move	l:(r1)+,x
		add	x,a	l:(r2),b
		move	l:(r5)+,y
		add	y,b	a10,l:(r0)+
		move	b10,l:(r2)+
row_stepped
		move	x:<line,a
		move	x:<kline,x0
		add	x0,a	x:<yrow,b
		move	a1,x:<line
		move	y:<k1,x0
		add	x0,b	x:<yend,x0
		cmp	x0,b	b1,x:<yrow
		jlt	<row
		rts
row_none	move	y:<k1,x0		; the reach of a lea is 63 rows
		move	x0,y:<far
		jmp	<row_step
row_left	jmp	>next_left
row_right	jmp	>next_right
row_narrow					; not wider than a pixel: x1 = 0
		move	x1,x:<inv
row_whole	tfr	y1,a	#>$7fffff,x1
		cmp	x0,a
		jge	<row_t
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,x1
		jmp	<row_t
row_divide	move	x1,x:<inv
		jmp	<row_whole
row_far		jmp	>far_row

; -----------------------------------------------------------------------------
; The row's values at t = x1: y1 = u, x1 = v (512 to a texel), b1 = light.
; u = uoz / q.  20 steps of the division give it in just these units.
; -----------------------------------------------------------------------------
evaluate
		move	#lval+1,r0
		move	#dval,r4
		nop
		move	x:(r0)+,a	y:(r4)+,y0
		macr	x1,y0,a	x:(r0)+,b	y:(r4)+,y0
		macr	x1,y0,b	a,x0
		andi	#$fe,ccr
		rep	#20
		div	x0,b
		move	x:(r0)+,a	y:(r4)+,y0
		macr	x1,y0,a	b0,y1
		andi	#$fe,ccr
		rep	#20
		div	x0,a
		move	x:(r0)+,b	y:(r4)+,y0
		mac	x1,y0,b	a0,x1
		rts

; -----------------------------------------------------------------------------
; Up to 16 pixels.  a = how many, y0 = 1 / steps, y1, x1 = u, v after these
; steps, b1 = the light there.  They have the light of their middle, their colours
; in registers.  Where it changes by more than a level, each half has its own, and
; by more than two, each pair of pixels: see steep.
; -----------------------------------------------------------------------------
piece
		lsr	a	a1,y:<odd	; (bit 0 of it)
		move	a1,y:<pairs
		move	a1,y:<run
		move	y0,y:<scale
		move	#0,r0
		move	x:<light0,x0
		move	b1,x:<light0
		sub	x0,b	x0,y:<light
		tfr	b,a	b1,y:<dlight
		asr	b	r0,y:<left
		add	x0,b	y:<klevel,x0	; the light in the middle
		abs	a	#>piece_flat,r0
		cmp	x0,a
		jgt	<piece_steep
		jsr	<set_light
piece_lit
		move	x:<u0,x0
		tfr	y1,a	y1,x:<u0
		sub	x0,a	y:<k8000,y1
		tfr	x0,b	a1,x0
		or	y1,b	y:<scale,y0
		mpy	x0,y0,a	b1,r4		; a step of u; r4 = u in the block
		move	x1,b
		move	y:<v0,x0
		sub	x0,b	x1,y:<v0
		tfr	x0,b	b1,x0
		or	y1,b	a1,n4
		mpy	x0,y0,b	b1,r5
		move	b1,n5
		jmp	(r0)
piece_flat
		abs	a	x:<k256,x0
		cmp	x0,a
		jge	<piece_fine
		abs	b	y:<pairs,a
		cmp	x0,b	y:<k15,y1
		jlt	<piece_coarse
piece_fine
		move	#>fine_run,r0
piece_run
		move	y:<k4000,y0		; >> 9
		move	y:<k15,y1
		move	(r3)-			; the unit before waits in b
		move	r4,x0
		move	r5,x1
		move	y:<run,a
		tst	a	x:(r3),b
		jmp	(r0)
fine_run
		jeq	<fine_odd
		do	a1,fine_end
		mpy	x0,y0,a	b,x:(r3)+	; column
		mpy	x1,y0,b	a1,r1		; row
		move	(r5)+n5
		move	l:(r1),x
		add	x1,b	(r4)+n4
		move	b1,r2
		nop
fetch_1		move	x:(r2),x1		; (x or y: see face_texture)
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
		and	y1,a	r6,x1
		eor	x1,a	a1,r6
		jeq	<fine_pair
		move	b,x:(r3)+	y:(r6),b
fine_next	move	r5,x1
fine_end
piece_next
		move	y:<left,a
		tst	a
		jne	<piece_half
fine_odd
		jclr	#0,y:<odd,fine_done
		mpy	x0,y0,a	b,x:(r3)+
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
fine_done	move	b,x:(r3)+
		rts
fine_pair	move	x:(r6),b
		jmp	<fine_next

piece_half					; the second half
		move	b,x:(r3)+
		move	a1,y:<run
		clr	a	y:<light,b
		move	y:<dlight,x0
		add	x0,b	a1,y:<left
		jsr	<set_light
		jmp	<piece_run
piece_steep	jmp	>steep_light

piece_coarse					; a texel is two pixels wide or wider
		tst	a	n4,b
		jeq	<piece_fine
		move	n5,a
		asl	b	#>coarse_run,r0
		asl	a	b1,n4
		move	a1,n5
		jmp	<piece_run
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
		move	x:(r6),b
coarse_end
		jmp	<piece_next

set_light					; b = light: its colours, if it is another
		move	y:<kff0000,x0
		and	x0,b	y:<lsent,a
		move	b1,x0
		cmp	x0,a
		jeq	<light_same
		move	x0,y:<lsent
		move	y:<k200000,y0		; a level is 64 bytes
		mpy	x0,y0,a	y:<kmovem,x0
		move	x0,x:(r3)+		; movem.l d16(sp),d0-d7/a0-a5
		move	y:<kmovem2,x0
		move	x0,x:(r3)+
		move	y:<pal,x0
		add	x0,a
		move	a1,x:(r3)+
light_same	rts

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
		dc	RING-1,MARGIN,RING-24-ROW_UNITS,255,256,$020000
constantsy
		dc	$ffff00,$008000,$004000,15,$ff0000,$200000
		dc	$4cef00,$3fff00,$4dee00,$4df900
		dc	$080000,4096,$80,1,16,LEVEL,HALVES,512,$3cef00,$2cef00

c_init
		move	#>constants,r4
		move	#kring,r0
		do	#konstx_end-kring,_x
		movem	p:(r4)+,x0
		move	x0,x:(r0)+
_x
		move	#kff00,r0
		do	#konsty_end-kff00,_y
		movem	p:(r4)+,x0
		move	x0,y:(r0)+
_y
		clr	a	#>-1,x0
		move	a1,x:<stamp
		move	a1,y:<spacenow		; the fetches are written for X
		move	x0,y:<texnow
		move	#>RING-1,m3
		move	m3,m7
		move	#>$7fff,m4		; (no harm below 32768)
		move	m4,m5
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
		move	#eye,r0
		do	#14,_e			; eye, matrix, cell, page
_w		jclr	#0,x:<<M_HSR,_w
		movep	x:<<M_HRX,x:(r0)+
_e
		move	x:<stamp,a
		move	#>1,x0
		add	x0,a	#>$ffffff,x1
		move	a1,x:<stamp
		move	x1,y:<lsent
		move	x0,y:<total		; the padding
		move	#>XRING,r3
		move	r3,r7
		move	r3,y:<mark
		jset	#0,y:<idle,_quiet
_tx		jclr	#6,x:<<M_SR,_tx
		movep	#0,x:<<M_TX
_quiet
		; the ship's cell, with the whole screen
		move	x:<seg,x0
		move	x0,x:QUEUE
		move	x0,y:WORK
		move	x0,n0
		move	#>SSTAMP,r0
		move	x:<stamp,x1
		move	x1,x:(r0+n0)
		move	#>PEND,r0
		move	#>1,x1
		move	x1,x:(r0+n0)
		move	x1,x:<qtail
		move	x1,x:wtail
		clr	a
		move	a1,x:whead
		jsr	window
		clr	a
		move	a1,x:(r2)+
		move	a1,x:(r2)+
		move	#>WIDE,x0
		move	x0,x:(r2)+
		move	#>HIGH,x0
		move	x0,x:(r2)+

; ---- the portal walk, near to far --------------------------------------
; A cell is walked through again when its window has grown.
walk
		move	x:whead,a
		move	x:wtail,x0
		cmp	x0,a
		jeq	walked
		move	a1,n0
		move	#>WORK,r0
		move	#>1,x0
		add	x0,a
		move	#>127,x0
		and	x0,a
		move	a1,x:whead
		move	y:(r0+n0),x0
		move	x0,x:<seg
		move	x0,n0
		move	#>PEND,r0
		clr	a
		move	a1,x:(r0+n0)
		move	#>CELLTAB,r1
		jsr	cell_open
_way
		move	x:<reccnt,a
		move	#>1,x0
		sub	x0,a
		jlt	walk
		move	a1,x:<reccnt
		jsr	do_way
		jmp	_way

; ---- the walls, far to near --------------------------------------------
walked
		move	x:<qtail,a
		move	a1,y:<segi
draw_next
		move	y:<segi,a
		move	#>1,x0
		sub	x0,a
		jlt	drawn
		move	a1,y:<segi
		move	a1,n0
		move	#>QUEUE,r0
		nop
		move	x:(r0+n0),x0
		move	x0,x:<seg
		move	#>CELLTAB+1,r1
		jsr	cell_open
		move	x:wx0,x0		; the window as rows need it: * 256
		move	y:<k80,y0
		mpy	x0,y0,a	x:wx1,x0
		mpy	x0,y0,b	a0,x:<wl
		move	b0,x:<wr
_wall
		move	x:<reccnt,a
		move	#>1,x0
		sub	x0,a
		jlt	draw_next
		move	a1,x:<reccnt
		jsr	do_wall
		jmp	_wall

drawn
		jsr	<look
		move	y:<total,a
		move	#>1,x0
		add	x0,a	#>$4e7500,x0	; rts
		move	a1,x1
		jset	#0,y:<idle,_answer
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
		jmp	main

; r2 = window of cell x0
window
		tfr	x0,a
		asl	a
		asl	a
		move	#>SWIN,x0
		add	x0,a
		move	a1,r2
		rts

; load x:seg's window; its records' address and number from the table at r1
cell_open
		move	x:<seg,x0
		jsr	window
		move	#wx0,r0
		do	#4,_w
		move	x:(r2)+,x0
		move	x0,x:(r0)+
_w
		move	x:<seg,a
		asl	a
		move	a1,n1
		nop
		nop
		move	x:(r1+n1),x0
		move	y:<k80,y0
		mpy	x0,y0,a	#>$ffff,x1
		move	a1,x:<reccnt
		tfr	x0,a
		and	x1,a
		move	a1,x:<recptr
		rts

; the corners' numbers of the record at r0, second word: vofs.  Leaves r0 behind
corners
		move	#>$000800,y0		; >> 12
		move	#>$000fff,y1
		move	#vofs,r1
		do	#2,_v
		move	x:(r0)+,x0
		tfr	x0,a
		and	y1,a
		move	a1,x:(r1)+
		mpy	x0,y0,a
		and	y1,a
		move	a1,x:(r1)+
_v
		rts

; =============================================================================
; A way into the next cell: its window is what of the side shows
; =============================================================================
do_way
		move	x:<recptr,r0
		move	#>3,x0
		move	x:<recptr,a
		add	x0,a
		move	a1,x:<recptr
		move	x:(r0)+,n1
		move	#>SSTAMP,r1
		move	n1,x:child
		move	x:<stamp,x0
		move	x:(r1+n1),a
		cmp	x0,a
		jne	_go
		; its window already holds ours: nothing to learn
		move	x:child,x0
		jsr	window
		move	x:(r2)+,a
		move	x:wx0,x0
		cmp	x0,a	x:wy0,x0
		jgt	_go
		move	x:(r2)+,a
		cmp	x0,a	x:wx1,x0
		jgt	_go
		move	x:(r2)+,a
		cmp	x0,a	x:wy1,x0
		jlt	_go
		move	x:(r2)+,a
		cmp	x0,a
		jlt	_go
		rts
_go
		jsr	corners
		move	#>4,x0
		move	x0,x:<nv
		clr	a			; no attributes
		move	#attr,r0
		rep	#12
		move	a1,x:(r0)+
		; no near plane: a way right at the eye still leads on
		move	#>30,x0
		move	x0,x:planes
		jsr	load_poly
		jsr	clip_project
		jne	_out

		; bounding box in pixels, cut to this cell's window
		move	x:<nv,a
		move	#>1,x0
		sub	x0,a	#SCR+1,r1	; y
		move	a1,x:<tmp
		move	#6,n1
		jsr	least_most
		move	a1,x:by0
		move	b1,x:by1
		move	#SCR,r1			; x
		jsr	least_most
		move	a1,x:bx0
		move	b1,x:bx1
		jsr	ceil8			; largest of it and the window's
		move	x:wx0,x0
		cmp	x0,a
		tlt	x0,a
		move	a1,x:bx0
		move	x:bx1,a
		jsr	ceil8
		move	x:wx1,x0
		cmp	x0,a
		tgt	x0,a
		move	a1,x:bx1
		move	x:bx0,x0
		cmp	x0,a
		jle	_out
		move	x:by0,a
		jsr	ceil8
		move	x:wy0,x0
		cmp	x0,a
		tlt	x0,a
		move	a1,x:by0
		move	x:by1,a
		jsr	ceil8
		move	x:wy1,x0
		cmp	x0,a
		tgt	x0,a
		move	a1,x:by1
		move	x:by0,x0
		cmp	x0,a
		jle	_out

		move	x:child,n1
		move	#>SSTAMP,r1
		move	x:<stamp,x0
		move	x:(r1+n1),a
		cmp	x0,a
		jeq	_union
		move	x0,x:(r1+n1)		; new: append to the drawing order
		move	x:<qtail,a
		move	a1,n1
		move	#>QUEUE,r1
		move	#>1,x0
		add	x0,a	x:child,x0
		move	x0,x:(r1+n1)
		move	a1,x:<qtail
		jsr	window
		move	x:bx0,x0
		move	x0,x:(r2)+
		move	x:by0,x0
		move	x0,x:(r2)+
		move	x:bx1,x0
		move	x0,x:(r2)+
		move	x:by1,x0
		move	x0,x:(r2)+
		jmp	_push
_union
		move	x:child,x0
		jsr	window
		move	#>1,x1
		clr	b	x:bx0,x0	; does it grow?
		move	x:(r2),a
		cmp	x0,a
		jle	_u1
		move	x0,x:(r2)
		move	x1,b1
_u1		move	(r2)+
		move	x:by0,x0
		move	x:(r2),a
		cmp	x0,a
		jle	_u2
		move	x0,x:(r2)
		move	x1,b1
_u2		move	(r2)+
		move	x:bx1,x0
		move	x:(r2),a
		cmp	x0,a
		jge	_u3
		move	x0,x:(r2)
		move	x1,b1
_u3		move	(r2)+
		move	x:by1,x0
		move	x:(r2),a
		cmp	x0,a
		jge	_u4
		move	x0,x:(r2)
		move	x1,b1
_u4		tst	b
		jeq	_out
_push						; x:child on the work list, unless it is
		move	x:child,n1
		move	#>PEND,r1
		nop
		move	x:(r1+n1),a
		tst	a	#>1,x0
		jne	_done
		move	x0,x:(r1+n1)
		move	x:wtail,a
		move	a1,n1
		move	#>WORK,r1
		add	x0,a	#>127,x0
		and	x0,a	x:child,x0
		move	a1,x:wtail
		move	x0,y:(r1+n1)
_done
_out
		rts

; a, b = the least and the most of the tmp + 1 values at r1, n1 apart
least_most
		move	y:(r1)+n1,x0
		tfr	x0,a
		tfr	x0,b
		do	x:<tmp,_e
		move	y:(r1)+n1,x0
		cmp	x0,a
		tgt	x0,a
		cmp	x0,b
		tlt	x0,b
_e
		rts

; a = ceil (a / 256), for a >= -255
ceil8
		move	x:<k255,x0
		add	x0,a	y:<k8000,y0
		move	a1,x0
		mpy	x0,y0,a
		move	a1,a
		rts

; =============================================================================
; A wall
; =============================================================================
do_wall
		jsr	<look			; the ring must not run dry
		move	x:<recptr,r0
		move	#>9,x0
		move	x:<recptr,a
		add	x0,a
		move	a1,x:<recptr
		move	x:(r0)+,x0
		move	x0,y:<rec0
		tfr	x0,a	#>15,x1
		and	x1,a
		move	a1,x:<nv
		jsr	corners			; (y0 = >> 12, y1 = $fff)
		; u, v (1/8 texel) and light (rows * 64), << 10
		move	#>$200,x1
		move	#attr,r1
		do	#4,_uv
		move	x:(r0)+,x0
		tfr	x0,a
		and	y1,a
		mpy	x0,y0,b	a1,x0
		mpy	x0,x1,a
		and	y1,b	a0,x:(r1)+
		move	b1,x0
		mpy	x0,x1,a
		move	a0,x:(r1)+
		move	(r1)+
_uv
		move	#attr+2,r1
		move	#3,n1
		do	#2,_li
		move	x:(r0)+,x0
		tfr	x0,a
		and	y1,a
		mpy	x0,y0,b	a1,x0
		mpy	x0,x1,a
		and	y1,b	a0,x:(r1)+n1
		move	b1,x0
		mpy	x0,x1,a
		move	a0,x:(r1)+n1
_li
		move	#>31,x0
		move	x0,x:planes
		jsr	load_poly
		jsr	clip_project
		jne	_out
		jsr	<look

		; ---- its texture
		move	y:<rec0,x0
		move	y:<k8000,y0		; >> 8
		mpy	x0,y0,a	y:<texnow,x0
		move	a1,a
		cmp	x0,a	a1,y:<texnow
		jeq	raster
		tfr	a,b	#>$ffffff,x0
		asl	a	x0,y:<lsent
		add	b,a	#>TEXTAB,x0
		add	x0,a
		move	a1,r0
		move	#COLUMN,r1
		move	x:(r0)+,a		; its column of words for each texel
		move	#>64,x0
		do	#10,_col
		rep	#6
		move	a1,x:(r1)+
		add	x0,a
_col
		rep	#4
		move	a1,x:(r1)+
		move	x:(r0)+,a		; does it lie in X or Y?
		move	x:(r0)+,x0
		move	x0,y:<pal
		move	y:<spacenow,x0
		cmp	x0,a	a1,y:<spacenow
		jeq	raster
		move	#>fetch_x,r0
		tst	a
		jeq	_x
		move	#>fetch_y,r0
_x
		nop
		movem	p:(r0),x0
		movem	x0,p:fetch_1
		movem	x0,p:fetch_2
		movem	x0,p:fetch_3
		movem	x0,p:fetch_4
		movem	x0,p:fetch_5
		movem	x0,p:fetch_6
		movem	x0,p:fetch_7
		jmp	raster
_out
		rts
fetch_x		move	x:(r2),x1
fetch_y		move	y:(r2),x1

; corners to CLIPA: seen from the eye, and attr
load_poly
		move	#>CLIPA,r4
		move	#attr,r2
		move	#vofs,r6
		move	x:<nv,y1
		do	y1,_c
		move	x:(r6)+,n1
		move	#>VERTS,r1
		move	x:<stamp,x0
		lua	(r1)+n1,r1
		nop
		move	y:(r1),a
		cmp	x0,a
		jsne	transform
		move	(r1)+
		do	#3,_p
		move	y:(r1)+,x0
		move	x0,y:(r4)+
_p
		do	#3,_a
		move	x:(r2)+,x0
		move	x0,y:(r4)+
_a
		nop
_c
		rts

; the vertex at r1, once a picture; r1 is kept
transform
		move	r1,x:<tmp
		move	x0,y:(r1)+
		move	#3,n1
		move	r1,r5			; (seen from the eye: there)
		move	r5,y:dtmp+3
		move	(r1)+n1
		move	#eye,r0
		move	y:(r1)+,a
		move	x:(r0)+,x0
		sub	x0,a	x:(r0)+,x0
		move	a1,y0			; what is x, y, z here
		move	y:(r1)+,a
		sub	x0,a	x:(r0)+,x0
		move	a1,y:dtmp+1
		move	y:(r1)+,a
		sub	x0,a
		move	a1,y:dtmp+2
		move	y0,y:dtmp
		move	y:dtmp+3,r1
		move	#dtmp,r5
		move	#2,m5
		nop
		move	x:(r0)+,x0	y:(r5)+,y0	; (r0 = mat)
		do	#3,_m
		mpy	x0,y0,a	x:(r0)+,x0	y:(r5)+,y0
		mac	x0,y0,a	x:(r0)+,x0	y:(r5)+,y0
		macr	x0,y0,a	x:(r0)+,x0	y:(r5)+,y0
		move	a,y:(r1)+
_m
		move	m4,m5
		move	x:<tmp,r1
		rts

; =============================================================================
; Clip CLIPA to the frustum, project to SCR.  eq: there is something, facing us
; =============================================================================
clip_project
		clr	a	#>31,x0
		move	a1,x:<orm
		move	x0,x:<andm
		move	#>CLIPA,r0
		move	#4,n0
		move	x:<nv,y1
		do	y1,_oc
		clr	b	y:(r0)+,x0	; x
		move	y:(r0)+,y0		; y
		move	y:(r0)+n0,a		; z
		move	a1,x1
		move	#>NEAR,y1
		sub	y1,a
		jge	_o1
		bset	#0,b1
_o1		tfr	x1,a
		add	x0,a
		jge	_o2
		bset	#1,b1
_o2		tfr	x1,a
		sub	x0,a
		jge	_o3
		bset	#2,b1
_o3		tfr	x1,a
		add	y0,a
		jge	_o4
		bset	#3,b1
_o4		tfr	x1,a
		sub	y0,a
		jge	_o5
		bset	#4,b1
_o5		move	x:<andm,a
		move	b1,x0
		and	x0,a
		move	a1,x:<andm
		move	x:<orm,a
		or	x0,a
		move	a1,x:<orm
_oc
		move	x:planes,x0
		move	x:<orm,a
		and	x0,a	x:<andm,b
		move	a1,x:<orm
		and	x0,b
		jne	_nothing		; all outside one plane
		move	#>CLIPA,x0
		move	x0,x:<srcb
		tst	a	#>CLIPB,x0
		jeq	_project
		move	x0,x:dstb
		clr	a
		move	a1,x:plane
_pl
		jclr	#0,x:<orm,_skip
		jsr	clip
		move	x:<nv,a
		move	#>3,x0
		cmp	x0,a
		jlt	_nothing
_skip
		move	x:plane,b
		move	#>1,x0
		add	x0,b	x:<orm,a
		lsr	a	b1,x:plane
		move	a1,x:<orm
		jne	_pl

_project
		move	x:<srcb,r0
		move	#SCR,r4
		move	x:<nv,y1
		do	y1,_pr
		move	y:(r0)+,a		; x
		move	a1,x1
		move	y:(r0)+,b		; y
		move	y:(r0)+,x0		; z
		abs	a	b1,y1
		; screen x = cx + hw * x / z.  |x| = z gives just below 1
		cmp	x0,a	#>$7fffff,y0
		jge	_x
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,y0
_x		tfr	x1,a	#>WIDE/2*256,x1
		tst	a	#>WIDE/2*256-128,a
		jlt	_xn
		mac	x1,y0,a
		jmp	_xd
_xn		mac	-x1,y0,a
_xd		move	a1,y:(r4)+
		; screen y = cy - hh * y / z
		abs	b	#>$7fffff,y0
		cmp	x0,b
		jge	_y
		andi	#$fe,ccr
		rep	#24
		div	x0,b
		move	b0,y0
_y		tfr	y1,b	#>HIGH/2*256,x1
		tst	b	#>HIGH/2*256-128,a
		jlt	_yn
		mac	-x1,y0,a
		jmp	_yd
_yn		mac	x1,y0,a
_yd		move	a1,y:(r4)+
		; q = near / z
		move	#>NEAR,a
		cmp	x0,a	#>$7fffff,y0
		jge	_q
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,y0
_q		move	y0,y:(r4)+
		move	y:(r0)+,x1		; u
		mpy	x1,y0,a	y:(r0)+,x1	; v
		mpy	x1,y0,b	a1,y:(r4)+
		move	b1,y:(r4)+
		move	y:(r0)+,x1		; light
		move	x1,y:(r4)+
_pr
		; area of the screen polygon: > 0 faces the viewer
		move	#SCR,r0
		move	#5,n0
		move	x:<nv,b
		move	#>2,x0
		sub	x0,b	y:(r0)+,x1	; x of the first
		move	y:(r0)+n0,y1		; y
		move	b1,x:tmp
		clr	b	y:(r0)+,a
		sub	x1,a
		move	a1,x:<newn		; dx of the one before
		move	y:(r0)+n0,a
		sub	y1,a
		move	a1,x:<loopi		; its dy
		do	x:tmp,_ar
		move	y:(r0)+,a
		sub	x1,a	x:<loopi,x0
		move	a1,y0			; dx
		mac	-x0,y0,b
		move	y:(r0)+n0,a
		sub	y1,a	x:<newn,x0
		move	y0,x:<newn
		move	a1,y0			; dy
		mac	x0,y0,b
		move	y0,x:<loopi
_ar
		tst	b
		jle	_nothing
		clr	a
		rts
_nothing
		move	#>1,a
		tst	a
		rts

; distance of the corner at r0 (x y z) from x:plane, in a; r0 kept
distance
		move	y:(r0)+,x0		; x
		move	y:(r0)+,y0		; y
		move	y:(r0)-,a		; z
		move	(r0)-
		move	x:plane,n1
		move	#>_table,r1
		nop
		jmp	(r1+n1)
_table
		jmp	<_near
		jmp	<_left
		jmp	<_right
		jmp	<_bottom
		jmp	<_top
_near		move	#>NEAR,x1
		sub	x1,a
		rts
_left		add	x0,a
		rts
_right		sub	x0,a
		rts
_bottom		add	y0,a
		rts
_top		sub	y0,a
		rts

; Sutherland-Hodgman against x:plane, from the buffer x:<srcb to x:dstb, swapping
clip
		move	x:<srcb,r0
		move	#dist,r2
		move	#6,n0
		move	x:<nv,y1
		do	y1,_di
		jsr	distance
		move	a1,x:(r2)+
		move	(r0)+n0
_di
		move	x:dstb,r4
		clr	a
		move	a1,x:<loopi
		move	a1,x:<newn
_edge
		move	x:<loopi,a
		move	#>1,x0
		add	x0,a	x:<nv,x0
		cmp	x0,a
		jlt	_j
		clr	a
_j		move	a1,y:<guard		; the next corner
		move	x:<loopi,n1
		move	#dist,r1
		nop
		move	x:(r1+n1),b
		tst	b
		jlt	_noti
		move	x:<loopi,a		; this one stays
		jsr	corner
		do	#6,_cp
		move	y:(r1)+,x0
		move	x0,y:(r4)+
_cp
		move	x:<newn,a
		move	#>1,x0
		add	x0,a
		move	a1,x:<newn
_noti
		move	x:<loopi,n1
		move	y:<guard,n2
		move	#dist,r1
		move	#dist,r2
		nop
		move	x:(r1+n1),a		; its distance, the next one's
		move	x:(r2+n2),b
		move	a1,x0
		move	b1,x1
		eor	x1,a
		jpl	_nocut			; same side
		tst	b
		jlt	_iin
		move	x1,x:<tmp		; the next one is inside
		move	x0,y:dtmp
		move	y:<guard,a
		jsr	corner
		move	r1,r2			; in
		move	x:<loopi,a
		jsr	corner
		move	r1,r5			; out
		jmp	_cut
_iin
		move	x0,x:<tmp
		move	x1,y:dtmp
		move	x:<loopi,a
		jsr	corner
		move	r1,r2
		move	y:<guard,a
		jsr	corner
		move	r1,r5
_cut
		move	x:<tmp,a		; t = in / (in - out)
		move	y:dtmp,x0
		sub	x0,a
		move	a1,x0
		move	x:<tmp,a
		cmp	x0,a	#>$7fffff,x1
		jge	_t
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,x1
_t
		do	#6,_ip
		move	y:(r2)+,x0
		move	y:(r5)+,a
		sub	x0,a
		move	a1,y1
		tfr	x0,a
		mac	x1,y1,a
		move	a1,y:(r4)+
_ip
		move	x:<newn,a
		move	#>1,x0
		add	x0,a
		move	a1,x:<newn
_nocut
		move	x:<loopi,a
		move	#>1,x0
		add	x0,a	x:<nv,x0
		move	a1,x:<loopi
		cmp	x0,a
		jlt	_edge
		move	x:<newn,x0
		move	x0,x:<nv
		move	x:<srcb,x0		; swap
		move	x:dstb,x1
		move	x1,x:<srcb
		move	x0,x:dstb
		rts

; r1 = address of corner a1 in the source buffer
corner
		asl	a
		move	a1,x0
		asl	a
		add	x0,a	x:<srcb,x0	; 6 a
		add	x0,a
		move	a1,r1
		rts

; =============================================================================
; The screen polygon in SCR as rows, inside the window
; =============================================================================
raster
		; its highest corner, least and most y
		move	#SCR+1,r0
		move	#6,n0
		move	x:<nv,a
		move	#>1,x0
		sub	x0,a	#0,r1
		move	a1,x:<tmp
		move	r1,r2
		move	y:(r0)+n0,x0
		tfr	x0,a
		tfr	x0,b
		do	x:<tmp,_mm
		move	(r1)+
		move	y:(r0)+n0,x0
		cmp	x0,b
		tlt	x0,b
		cmp	x0,a
		tgt	x0,a	r1,r2
_mm
		move	r2,y:<top
		move	b1,x:<tmp
		jsr	ceil8
		move	x:wy0,x0
		cmp	x0,a
		tlt	x0,a
		move	a1,x:<yrow
		move	x:<tmp,a
		jsr	ceil8
		move	x:wy1,x0
		cmp	x0,a
		tgt	x0,a
		move	a1,x:<yend
		move	x:<yrow,x0
		cmp	x0,a	x0,x:<lyend
		jle	_done
		move	x0,x:<ryend
		move	y:<top,x1
		move	x1,x:<lcur
		move	x1,x:<rcur
		; the row's address, 16 bits of it, eight bits up
		move	#>$010000,y0
		mpy	x0,y0,a	x:<page,x1
		move	a0,a
		move	y:<k80,y0
		mpy	x1,y0,b
		move	b0,x1
		add	x1,a	y:<k1,x0
		move	a1,x:<line
		move	x0,y:<far
		jmp	<row
_done
		rts

; ---- the next edge on the left; the corners go backwards there
next_left
		move	x:<nv,x0
		move	x0,y:<guard
_more
		move	y:<guard,a
		move	#>1,x0
		sub	x0,a
		jlt	_over
		move	a1,y:<guard
		move	x:<lcur,a
		move	a1,x:<tmp		; from
		sub	x0,a
		jge	_l1
		move	x:<nv,a
		sub	x0,a
_l1		move	a1,x:<lcur
		jsr	place
		move	(r1)+
		nop
		move	y:(r1),a
		jsr	ceil8
		move	a1,x:<lyend
		move	x:<yrow,x0
		cmp	x0,a
		jle	_more
		move	x:<tmp,a
		jsr	place
		move	r1,r0
		move	x:<lcur,a
		jsr	place
		move	#lval,r2
		move	#lstep,r5
		jsr	edge
		jmp	<row
_over
		rts				; from raster

next_right
		move	x:<nv,x0
		move	x0,y:<guard
_more
		move	y:<guard,a
		move	#>1,x0
		sub	x0,a
		jlt	_over
		move	a1,y:<guard
		move	x:<rcur,a
		move	a1,x:<tmp
		add	x0,a	x:<nv,x0
		cmp	x0,a
		jlt	_r1
		clr	a
_r1		move	a1,x:<rcur
		jsr	place
		move	(r1)+
		nop
		move	y:(r1),a
		jsr	ceil8
		move	a1,x:<ryend
		move	x:<yrow,x0
		cmp	x0,a
		jle	_more
		move	x:<tmp,a
		jsr	place
		move	r1,r0
		move	x:<rcur,a
		jsr	place
		move	#rval,r2
		move	#rstep,r5
		jsr	edge
		jmp	<row
_over
		rts

; r1 = address of screen corner a1
place
		asl	a
		move	a1,x0
		asl	a
		add	x0,a	#>SCR,x0
		add	x0,a
		move	a1,r1
		rts

; edge from the corner at r0 to the one at r1: values at row yrow -> r2,
; change a row -> r5 (both 48 bit, x q uoz voz l)
edge
		move	(r0)+
		move	(r1)+
		move	y:(r0)-,x0		; y a
		move	y:(r1)-,a		; y b
		sub	x0,a	x:<yrow,b
		move	a1,x:dy
		move	b1,x1
		move	y:<k80,y0
		mpy	x1,y0,b	a1,x1
		move	b0,a
		sub	x0,a	#>$7fffff,x0	; to the first row
		cmp	x1,a
		jge	_t
		andi	#$fe,ccr
		rep	#24
		div	x1,a
		move	a0,x0
_t		move	x0,x:etfrac
		clr	b	x:<k256,a
		cmp	x1,a
		jge	_inv
		andi	#$fe,ccr
		rep	#24
		div	x1,a
		move	a0,b
_inv		move	b1,x:einv
		move	#2,n0
		move	n0,n1
		move	x:etfrac,x1
		move	x:einv,y1
		; x
		move	y:(r0)+n0,x0
		move	y:(r1)+n1,a
		sub	x0,a
		move	a1,y0
		tfr	x0,a
		mac	x1,y0,a
		mpy	y1,y0,b	a10,l:(r2)+
		move	b10,l:(r5)+
		; q uoz voz l
		do	#4,_at
		move	y:(r0)+,x0
		move	y:(r1)+,a
		sub	x0,a
		move	a1,y0
		tfr	x0,a
		mac	x1,y0,a
		mpy	y1,y0,b	a10,l:(r2)+
		move	b10,l:(r5)+
_at
		rts

; -----------------------------------------------------------------------------
; A piece whose light changes fast: move.w d16(sp),(a6)+ takes a pixel's colour out of
; the palette for its light, move.l two of one colour.  That is twice the code of a
; pixel from a register, but no 14 registers to load for a few pixels.
; -----------------------------------------------------------------------------
steep_light					; a = its change
		move	y:<khalves,x0
		cmp	x0,a	y:<pairs,a
		jgt	steep_pairs
		move	y:<k1,x0
		cmp	x0,a
		jle	steep_pairs
		lsr	a	a1,x0		; halves: a quarter in, and half on
		tfr	x0,a	a1,y:<run
		move	y:<run,x0
		sub	x0,a	y:<dlight,b
		asr	b	a1,y:<left
		asr	b	b1,y:<dlight
		move	y:<light,x0
		add	x0,b
		move	b1,y:<light
		jsr	<set_light
		jmp	<piece_lit
steep_pairs
		move	y:<dlight,x0
		move	y:<scale,y0
		mpy	x0,y0,a	y:<light,b	; a pixel's change
		add	a,b	#>steep,r0
		asl	a	b1,y:<light	; between the first two
		move	a1,y:<dlight
		jmp	piece_lit
steep
		move	y:<pairs,a
		tst	a
		jeq	steep_odd
		do	a1,steep_end
		jsr	steep_base
		mpy	x0,y0,a			; column
		mpy	x1,y0,b	a1,r1		; row
		move	(r5)+n5
		move	l:(r1),x
		add	x1,b	(r4)+n4
		move	b1,r2
		nop
fetch_5		move	x:(r2),x1
		mpy	x1,x0,a	r4,x0
		and	y1,a	r5,x1
		mpy	x0,y0,a	a1,r6
		mpy	x1,y0,b	a1,r1
		move	(r5)+n5
		move	l:(r1),x
		add	x1,b	(r4)+n4
		move	b1,r2
		move	y:<k512,y0
fetch_6		move	x:(r2),x1
		mpy	x1,x0,a	r6,x1
		and	y1,a
		eor	x1,a	a1,x0		; x1, x0 = the two colours
		jeq	steep_pair
		move	y:<lbase,a0
		mac	x1,y0,a	y:<kdirw,x1	; 4 bytes a colour
		move	x1,x:(r3)+
		move	a0,x:(r3)+
		move	y:<lbase,a0
		mac	x0,y0,a	x1,x:(r3)+
		jmp	steep_next
steep_pair
		move	y:<lbase,a0
		mac	x1,y0,a	y:<kdirl,x1
		move	x1,x:(r3)+
steep_next	move	a0,x:(r3)+
steep_end
steep_odd
		jclr	#0,y:<odd,steep_done
		jsr	steep_base
		mpy	x0,y0,a
		mpy	x1,y0,b	a1,r1
		nop
		move	l:(r1),x
		add	x1,b
		move	b1,r2
		move	y:<k512,y0
fetch_7		move	x:(r2),x1
		mpy	x1,x0,a
		and	y1,a
		move	a1,x1
		move	y:<lbase,a0
		mac	x1,y0,a	y:<kdirw,x1
		move	x1,x:(r3)+
		move	a0,x:(r3)+
steep_done	rts

steep_base					; the pair's palette; x0, x1, y0, y1 for a texel
		move	y:<light,a
		move	y:<kff0000,x0
		and	x0,a	y:<k200000,y0	; a level is 64 bytes
		move	a1,x0
		mpy	x0,y0,a	y:<pal,x0
		add	x0,a	y:<light,b
		move	y:<dlight,x0
		add	x0,b	a1,y:<lbase
		move	b1,y:<light
		move	y:<k4000,y0		; >> 9
		move	y:<k15,y1
		move	r4,x0
		move	r5,x1
		rts

; a wall's first row, or one after empty rows: lea xxx.l,a6
far_row
		move	x:<yrow,x0
		move	#>$100,y0
		mpy	x0,y0,a	x:<first,x1	; row * 512 (in a0), pixel * 256
		move	a0,a
		move	x:<page,x0
		add	x0,a	#>$010000,y0
		mpy	x1,y0,b
		move	b1,x0			; >> 7
		add	x0,a	y:<k80,y0
		move	a1,x0
		mpy	x0,y0,a	y:<kleafar,x1	; the address << 8
		move	x1,x:(r3)+
		move	a1,x0
		mpy	x0,y0,b
		move	b0,x:(r3)+
		move	a0,x:(r3)+
		jmp	<row_placed

		end
