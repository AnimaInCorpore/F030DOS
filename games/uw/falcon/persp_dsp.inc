; -----------------------------------------------------------------------------
; Textures with their perspective, for F030TREX's PS1 player; mkdsp.py puts these
; routines in the place of the player's own.  rows and planes follow the player's
; rows_out and shade.  Target artefact: no DOS counterpart.  1/z, U/z and V/z are planes over the picture:
;   A + B * column / 256 + C * row / 256
; A run goes out as its first texel and the steps for each PLEN pixels of it.
; The first piece takes what is over, so all others are whole.  Between pieces U
; and V are exact to 1/16 texel, and a step over 16 pixels in Q8.8 is just the
; difference in 1/16 texels: the host's sums are then exactly right there.
; U and V go through the divisions as (U + 128) / 512, which is never negative.
; -----------------------------------------------------------------------------
;;; variables
plane		equ	lights		; PERSP: A, B, C of 1/z, U/z and V/z
sq		equ	pstate		; their steps over a whole piece,
su		equ	pstate+1
sv		equ	pstate+2
pu		equ	pstate+3	; U/z and V/z where the next piece starts,
pv		equ	pstate+4
pu0		equ	pstate+5	; and U and V there, in 1/16 texels
pv0		equ	pstate+6
ref		equ	pstate		; set-up: the first corner's row,
dx01		equ	pstate+1	; X of the other two less its own
dx02		equ	pstate+2
pinv		equ	us		; 1/2 of the inverse of the triangle's size
flip		equ	kr		; takes the 128 texels away again
;;; rows
rows_out
	do	b1,rows_end
	move	l:(r0)+,x		; X1 = columns, X0 = those to be seen
	tfr	x0,a
	tst	a
	jeq	<row_skip
	cmp	x1,a
	jne	<row_part
	move	l:(r2)+,x		; X1 = first column
	jsset	#23,x:<lastbank,newrow
	move	x:(r2)+,a
	sub	x1,a	x:<kdiff,y0
	sub	y0,a	x:<xoff,b
	add	x1,b	a1,y1		; Y1 = pixels
	move	b1,x1
	jsr	<prun
row_next
	nop
rows_end
	rts
row_skip
	bset	#23,x:<lastbank		; the next span needs its row
	move	(r2)+n2
	jmp	<row_next

; A row that is partly covered: A1 = the columns to be seen.  They are turned
; until bit 23 is the row's first one; a row in two words goes on at the left.
row_part
	move	a1,a0
	move	l:(r2)+,x		; X1 = first column
	move	(r2)+
	tfr	x1,b	#>tabs+23,y0
	sub	y0,b	x:<kn24,y1
	jgt	<part_turn
	add	y1,b
part_turn
	asr	a	#0,r4
	rep	b1
	asl	a
	move	a1,a
	tst	a
	jmi	<part_first
part_skip
	lsl	a	(r4)+		; hidden pixels
	jpl	<part_skip
part_first
	move	r4,x:<runk
part_length
	lsl	a	(r4)+		; visible ones
	jmi	<part_length
	move	x,l:<xr
	move	a1,y:<pnew		; and what follows them
	move	r4,y:<pk
	jsset	#23,x:<lastbank,newrow
	move	r4,b
	move	x:<runk,y0
	sub	y0,b	x1,a
	add	y0,a	x:<xoff,x0
	add	x0,a	b1,y1
	move	a1,x1
	jsr	<prun
	move	y:<pnew,a
	tst	a
	jeq	<row_next
	bset	#23,x:<lastbank		; the same row once more
	move	y:<rows,x0		; and the rows to come
	move	#>ROWS,y0
	mpy	x0,y0,a	#>20,x0
	move	a0,a
	add	x0,a
	move	a1,x1
	jsr	<ring_wait
	move	l:<xr,x
	move	y:<pnew,a
	move	y:<pk,r4
	jmp	<part_skip
;;; planes
; The planes of the triangle whose corners are in Y:c0, c1 and c2.  R0, R2 and R4
; at the corners' rows, rows and 1/z in X:xproj.
planes_q
	move	x:(r0)+,x0
	move	x0,y:<ref		; the first corner's row
	move	(r2)+
	move	x:(r0),a
	asr	a	x:(r2),b
	asr	a
	asr	b	a1,y:<c0+2
	asr	b	x:(r4),a
	asr	a	b1,y:<c1+2
	asr	a
	move	a1,y:<c2+2
	rts
planes
	move	#c0+2,r5		; U/z and V/z at the corners
	move	#>$20,y0
	move	#>$200000,y1
	do	#3,planes_corners
	move	y:(r5)+,x1
	do	#2,planes_uv
	move	y:(r5),x0
	move	y1,a0
	mac	x0,y0,a
	move	a0,x0
	mpyr	x1,x0,a
	move	a,y:(r5)+
planes_uv
	move	(r5)+
	move	(r5)+
planes_corners
	move	y:<c0+1,y0
	move	y:<c1+1,a
	sub	y0,a	y:<c2+1,b
	sub	y0,b	a,y0
	move	y0,y:<dx01
	move	b,y1
	move	y1,y:<dx02
	move	y:<dy02,x0
	move	y:<dy01,x1
	mpy	x0,y0,a	#64,r5
	mac	-x1,y1,a		; twice the triangle's size
	tst	a
	rep	#30
	norm	r5,a
	move	a1,x0
	move	r5,x1			; 64 - the places it went up
	move	#>60,b
	sub	x1,b	#>$3fffff,a
	andi	#$fe,ccr
	rep	#24
	div	x0,a
	move	a0,a
	tst	b
	jgt	<planes_count
	neg	b	#>1,x1		; a very large one: fewer places
	add	x1,b
	rep	b1
	asr	a
	move	x1,b
planes_count
	move	b1,n0
	move	a1,y:<pinv
planes_try
	andi	#$bf,ccr		; L tells if a number was too large
	move	#c0+2,r4
	move	#5,n4
	move	#plane,r5
	do	#3,planes_end
	move	y:(r4)+n4,x0
	move	y:(r4)+n4,a
	sub	x0,a	y:(r4)-n4,b
	sub	x0,b	a,x0
	move	b,x1
	move	(r5)+
	move	y:<dy02,y0
	mpy	x0,y0,a	y:<dy01,y1
	mac	-x1,y1,a
	rep	n0
	asl	a
	move	a,y1
	move	y:<pinv,y0
	mpy	y0,y1,a
	asl	a
	asl	a
	move	a,y:(r5)+
	move	y:<dx01,y0
	mpy	x1,y0,a	y:<dx02,y1
	mac	-x0,y1,a
	rep	n0
	asl	a
	move	a,y1
	move	y:<pinv,y0
	mpy	y0,y1,a
	asl	a
	asl	a
	move	a,y:(r5)-
	move	y:(r5)+,x0		; B, and C in A
	move	a,x1
	move	y:<c0+1,y0
	mpy	x0,y0,a	y:<ref,y1
	mac	x1,y1,a	x:<k8,y0
	asl	a	(r4)-n4
	asl	a	(r5)-
	asl	a	(r5)-
	mac	-x0,y0,a	y:(r4)+,b	; a column's middle is at column + 1
	sub	a,b
	move	b,y:(r5)+
	move	(r5)+
	move	(r5)+
planes_end
	jls	<planes_halve
	move	#>$080000,y0
	move	y:<plane+1,x0
	mpyr	x0,y0,a	y:<plane+4,x0
	mpyr	x0,y0,b	a,y:<sq
	move	y:<plane+7,x0
	mpyr	x0,y0,a	b,y:<su
	move	a,y:<sv
	move	#>$800000,x0
	move	x0,y:<flip
	move	#>256,n4
	move	#3,n5
	rts
; A wall close by and seen from its edge: 1/z changes too much from column to
; column.  Only the planes' ratios count, so all of them are halved.
planes_halve
	move	#c0+2,r4
	do	#3,halve_corners
	do	#3,halve_values
	move	y:(r4),a
	asr	a
	move	a,y:(r4)+
halve_values
	move	(r4)+
	move	(r4)+
halve_corners
	jmp	<planes_try
;;; prun
; Y1 pixels from column X1 on, in the row of the loop this is called from.
; Keeps R0, R1, R2, R6 and N2.  N4 = 256 and N5 = 3 since planes.
prun
	move	y1,r4
	move	x:<k16,y0
	mpy	x1,y0,a	(r4)+n4		; C_PERS = 0
	move	a0,x:(r3)+
	move	x:(r4)+n4,x0		; whole pieces, and where the first starts
	move	x0,x:(r3)+
	move	x:<yend,a
	move	lc,x0
	sub	x0,a	#>$4000,y1
	move	a1,y0
	mpy	y0,y1,a	#plane,r5
	mpy	x1,y1,b	a0,x0		; X0 = row, X1 = column, / 256
	move	b0,x1
	move	y:(r5)+,a
	move	y:(r5)+,y0
	mac	x1,y0,a	y:(r5)+,y0
	macr	x0,y0,a	y:(r5)+,b
	move	y:(r5)+,y0
	mac	x1,y0,b	y:(r5)+,y0
	macr	x0,y0,b	a,y1
	move	y:(r5)+,a
	move	y:(r5)+,y0
	mac	x1,y0,a	y:(r5)+,y0
	macr	x0,y0,a	b,y:<pu
	move	y1,x1			; X1 = 1/z from here on
	move	a,y:<pv
	move	y:<pu,a
	move	#>$8000,y1		; flips U's top bit, and 2^-8
	andi	#$fe,ccr
	rep	#14
	div	x1,a
	move	a0,x0
	move	y1,a0
	move	#>$080008,y0		; both bytes in their places at once
	mac	x0,y0,a	x0,y:<pu0
	move	a0,x:(r3)+		; U, its fraction in the upper byte
	move	y:<pv,a
	andi	#$fe,ccr
	rep	#14
	div	x1,a
	move	a0,x0
	move	y:<flip,a0
	move	x:<k12,y0
	mac	x0,y0,a	x0,y:<pv0
	move	a0,x:(r3)+		; V
	move	#plane+1,r5
	move	x:(r4)+n4,x0		; pixels of the first piece / 256
	tfr	x1,a	y:(r5)+n5,y0
	macr	x0,y0,a	y:(r5)+n5,y0
	move	y:<pu,b
	macr	x0,y0,b	y:(r5)+n5,y0
	move	a,x1
	move	y:<pv,a
	macr	x0,y0,a	b,y:<pu
	move	a,y:<pv
	move	x:(r4)+n4,y0		; 2^11 / its pixels
	move	y:<pu,a
	andi	#$fe,ccr
	rep	#14
	div	x1,a
	move	a0,b			; U where the piece ends
	move	y:<pu0,x0
	sub	x0,b	b1,y:<pu0
	move	b1,x0
	mpy	x0,y0,b
	move	b0,x0
	mpyr	x0,y1,b			; to 1/256 texel
	move	b1,x0
	move	x0,b0			; whole texels in the lower byte
	mac	x0,y1,b	y:<pv,a		; and the fraction in the upper
	move	b0,x:(r3)+
	andi	#$fe,ccr
	rep	#14
	div	x1,a
	move	a0,b			; and V
	move	y:<pv0,x0
	sub	x0,b	b1,y:<pv0
	move	b1,x0
	mpy	x0,y0,b
	move	x:(r4),a		; whole pieces
	tst	a	b0,x:(r3)+
	jeq	<prun_end
	move	x:<k16,y0		; 2^11 / 16
	do	a1,prun_end
	tfr	x1,a	y:<sq,x0
	add	x0,a	y:<su,x0
	move	a,x1
	move	y:<pu,b
	add	x0,b	y:<sv,x0
	move	y:<pv,a
	add	x0,a	b,y:<pu
	move	a,y:<pv
	move	y:<pu,a
	andi	#$fe,ccr
	rep	#14
	div	x1,a
	move	a0,b			; U where the piece ends
	move	y:<pu0,x0
	sub	x0,b	b1,y:<pu0
	move	b1,x0
	move	x0,b0
	mac	x0,y1,b	y:<pv,a
	move	b0,x:(r3)+
	andi	#$fe,ccr
	rep	#14
	div	x1,a
	move	a0,b			; and V
	move	y:<pv0,x0
	sub	x0,b	b1,y:<pv0
	move	b1,x0
	mpy	x0,y0,b
	move	b0,x:(r3)+
prun_end
	rts
;;; run_out
; One run of the current row: X:runk pixels after X:sx, X:runn long.
run_out
	move	#>40,x1			; more units than one can take
	jsr	<ring_wait
	jsset	#23,x:<lastbank,newrow
	move	x:<runk,x0
	move	x:<sx,a
	add	x0,a	x:<runn,y1
	move	a1,x1
	jmp	<prun

;;; wl_whole
wl_whole
	clr	a	x:<cn,x0
	move	a1,x:<runk
	move	x0,x:<runn
	jsr	<run_out
