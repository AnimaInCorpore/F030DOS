; =============================================================================
; Descent level fly-through benchmark: the DSP56001's part.
;
; The DSP holds the whole level (convert.py's LEVEL.DSP) and turns a camera
; into a stream of textured, perspective-correct spans: portal walk with a
; screen window per segment as in Descent, segments drawn far to near, faces
; clipped to the view frustum.
;
; Commands (first host word):
;   1 LOAD   space (0 X, 1 Y), address, count, words
;   2 SETUP  cx8 hw8 cy8 hh8 ky kx base width height near transport, for
;            transport 5 then TCONST's constants
;   3 FRAME  eye (3), matrix rows (9), start segment     -> the spans
;   4 PING                                               -> $445343
;   5 ROUTE  transport, leaving the SSI as SETUP made it
;
; transport 0, the host port: chunks, each a count (bit 23: the picture's
; last) and that many words:
;   $800000 | texture                  the spans that follow use this one
;   offset, n, light, dlight, U, V, then per started 16 pixels U, V
; offset: screen bytes.  light, dlight: rows of the fade table, 8.8.
; U: texels 8.16 mod 256; V: texels 8.8.  Each further U, V belongs 16 pixels
; on (for the last piece extrapolated), so the step is the difference >> 4.
;
; transport 1, the SSI to the Falcon's DMA record channel: the same stream in
; 16-bit words, sent by the transmit interrupt while the next chunk is made.
;   $fffe           padding, one before each picture
;   $f000 | texture
;   offset, n, light, dlight, U, V, then per started 16 pixels U, V
;   $fffe           padding again at the end of each chunk
;   $ffff           the picture's end, then FLUSH words of $fffe that push
;                   the real ones out of the DMA's FIFO
; offset: pixels, not bytes (the 68030 sends ky, kx, base halved).  U: texels
; 8.8 mod 256, but its lowest bit is a flag: in the 16 pixels up to this U, V
; neither moves by 8 texels or more, so every texel is two pixels wide or wider
; and the 68030 may draw them in pairs.  (In a span's first U it says nothing.)
; When the last word is gone the DSP puts one word on the host
; port.  The route (SSI, crossbar, record) is F030TREX's (TREX/ps1).
;
; transport 5, the same way: spans for textures that are stored already shaded,
; a tile of 64 x 64 colours for each texture and light level in use.  Light is
; taken every 16 pixels.  Everything is laid out for the 68030 to do little: a
; command is the distance it jumps, and the steps come ready made.
;   span     offset (pixels from the screen's middle), U, V
;   uv       U, V anew (the next piece begins in another copy of the texture)
;   tile     texture * 64 | light level       the pieces that follow use it
;   piece    dU, dV                           1 to 16 pixels
;   piece    tile, dU, dV                     16 pixels, from another tile
;   pad, end
; U and V go as three words: U's fraction, V 8.8, U's texel; dU and dV the same
; (see span_t).  There are three kinds of piece: inside one copy of the texture
; (no wrapping needed), across an edge (wrapped at every pixel) and in pairs
; (steps of two pixels).  U and V run on from piece to piece in the 68030; the
; DSP keeps the same sums.
;
; transport 3 (ROUTE only): transport 1's words over the host port, in chunks as
; in transport 0, without the paddings at chunk ends.  The 68030 checks what the
; DMA brought against them.
; =============================================================================

M_PBC		equ	$ffe0
M_HSR		equ	$ffe9
M_HRX		equ	$ffeb
M_HTX		equ	$ffeb
M_BCR		equ	$fffe
M_PCC		equ	$ffe1
M_PCDDR		equ	$ffe3
M_PCD		equ	$ffe5
M_CRA		equ	$ffec
M_CRB		equ	$ffed
M_SR		equ	$ffee
M_TX		equ	$ffef
M_IPR		equ	$ffff

SEND		equ	$1c00		; Y: 1024, the chunk on its way out
SENDEND		equ	$2000		; bit 13 set only here: the last word
FLUSH		equ	32
COARSE		equ	$010000		; 8 texels in 16 pixels (1 = 1024 texels)
DCHUNK		equ	944		; CHUNK by DMA: a span and the end fit

SEGTAB		equ	$0100		; X: level records
BUF		equ	$3400		; X: stream chunk
CHUNK		equ	1536		; words, plus at most one span
RECIP		equ	$0e00		; Y: 1/n for n = 0..319
VWORLD		equ	$1000		; Y: the level's vertices
VVIEW		equ	$2000		; Y: the same, transformed
VSTAMP		equ	$2c00		; Y: picture a vertex was transformed in,
					; at its offset in VWORLD: up to 3 x 994
SSTAMP		equ	$3800		; Y: picture a segment was queued in
PEND		equ	$3920		; Y: 1 while a segment is on the work list
SWIN		equ	$3a40		; Y: its window, four words
QUEUE		equ	$3ec0		; Y: segments in the order found
WORK		equ	$0d00		; Y: 256, to walk through (P ends below: Makefile)
TBUF		equ	$0600		; transport 5: two chunks, this far apart
TCHUNK		equ	1024		; each: this, plus a span and the end
MAXSEGS		equ	100

; n7: the transport; bit 0: 16-bit words, bit 1: they go by the host port,
; bit 2: spans for shaded tiles.
; r6: the SSI interrupt's, only, while it is on.
; ---- X internal ---------------------------------------------------------
eye		equ	$00		; 3
mat		equ	$03		; 9
cx8		equ	$0c		; SETUP from here
hw8		equ	$0d
cy8		equ	$0e
hh8		equ	$0f
ky		equ	$10
kx		equ	$11
base		equ	$12
scrw		equ	$13
scrh		equ	$14
near		equ	$15
stamp		equ	$16
whead		equ	$17
qtail		equ	$18
recptr		equ	$19
reccnt		equ	$1a
rec0		equ	$1b
nv		equ	$1c
wx0		equ	$1d
wy0		equ	$1e
wx1		equ	$1f
wy1		equ	$20
child		equ	$21
vofs		equ	$22		; 4
orm		equ	$26
andm		equ	$27
plane		equ	$28
cnt		equ	$29
top		equ	$2a
yrow		equ	$2b
yend		equ	$2c
span_n		equ	$2d
span_x		equ	$2e
width		equ	$2f
tfrac		equ	$30
inv		equ	$31
u0		equ	$32
v0		equ	$33
rem		equ	$34
uend		equ	$35
vend		equ	$36
segi		equ	$37
recat		equ	$38		; this record's first word
visible		equ	$39
seg		equ	$3a
guard		equ	$3b
newn		equ	$3c
loopi		equ	$3d
rtype		equ	$3e
tmp		equ	$3f

; 48-bit values (L memory: X and Y at the same address)
lval		equ	$40		; 5: x q uoz voz l, left edge
lstep		equ	$45		; 5
rval		equ	$4a		; 5: right edge
rstep		equ	$4f		; 5
sval		equ	$54		; 4: q uoz voz l, span
sgrad		equ	$58		; 4
cur		equ	$5c		; 3: q uoz voz, piece

lcur		equ	$60
lyend		equ	$61
rcur		equ	$62
ryend		equ	$63
srcb		equ	$64
dstb		equ	$65
planes		equ	$66		; which of the five clip planes apply
wtail		equ	$67
dist		equ	$68		; 10
pu		equ	$72		; the last U, V sent
pv		equ	$73
attr		equ	$74		; 12: u v l of four corners
tconst		equ	$80		; TCONSTS: transport 5's constants
tbuf		equ	$a0		; the chunk being filled
tlimit		equ	$a1		; no new span from here on

; ---- Y internal ---------------------------------------------------------
CLIPA		equ	$00		; 9 vertices of x y z u v l
CLIPB		equ	$60
SCR		equ	$a0		; 9 of sx sy q uoz voz l
dtmp		equ	$e0		; 3, a modulo buffer

; Transport 5 while a face is drawn, where CLIPA was: constants copied from
; tconst (the 68030 sends them in this order), then variables
k1		equ	$00
k2		equ	$01
k16		equ	$02
k40		equ	$03
k80		equ	$04
k255		equ	$05
k256		equ	$06
k400		equ	$07
k1000		equ	$08
k4000		equ	$09
k8000		equ	$0a
k8447		equ	$0b		; the last light level, 8.8
k40000		equ	$0c
k7ffff		equ	$0d		; 64 texels - 1 (a texel is 8192)
kf8		equ	$0e		; $f80000: which copy of the texture
kff00		equ	$0f		; $ffff00
kffe0		equ	$10		; $ffffe0
kfffe		equ	$11		; $fffffe
kfull		equ	$12		; 16 pixels as a command
kfold		equ	$13		; the same with a tile
kcoarse		equ	$14		; COARSE, or 0: no pairs
cspan		equ	$15		; commands, eight bits up as all words are
cuv		equ	$16
ctile		equ	$17
cpx		equ	$18		; + pixels * 32: a piece
cmask		equ	$19
cpair		equ	$1a
YCONSTS		equ	$1b
cpad		equ	$1b		; these two in X only
cend		equ	$1c
TCONSTS		equ	$1d
lx		equ	$20		; left edge
lt		equ	$21		; light, 8.8
dl16		equ	$22		; its step for 16 pixels
ttex		equ	$23		; texture * 64, eight bits up
tsent		equ	$24		; the tile the 68030 has
ue		equ	$25		; u, v at the end of the last piece
ve		equ	$26
us		equ	$27		; U, V as the 68030 has them
vs		equ	$28
us0		equ	$29
vs0		equ	$2a
state		equ	$2b		; bit 0: uv before the next, 1: the last piece
ncmd		equ	$2c		; pixels, thirteen bits up
k19		equ	$2d		; pixels - 1, nineteen bits up
g16		equ	$54		; L: q uoz voz for 16 pixels (sval's place)

		org	p:$0
		jmp	start

		org	p:$10			; SSI transmitter empty
		jsr	<ssi_send
		nop
		jsr	<ssi_send		; the same after an underrun
		nop

		org	p:$40			; the first 512 words are on the chip

; one word of transport 5 to the DMA: it lies ready, and bit 0, which is not
; sent, marks the chunk's last
ssi_t
		jset	#0,x:(r6),_last
		movep	x:(r6)+,x:<<M_TX
		rti
_last
		movep	x:(r6)+,x:<<M_TX
		bclr	#14,x:<<M_CRB
		rti

; =============================================================================
; One row of the polygon, transport 5.  The same sums as span, eval and emit_uv,
; and what draw_flat makes of them.  A texel of u, v is 8192 here (they are
; fractions, 1 = 1024 texels); the 68030 has U to 1/65536 texel, V to 1/256.
;
; The 68030 keeps U's fraction and V in the halves of one long, V below, and
; steps both by one addition.  When V falls, that carries 1 into U's fraction at
; every step: dU goes out smaller by as much.
; =============================================================================
span_t
		move	#lval,r0
		move	#rval,r1
		move	y:<k255,x1
		move	y:<k8000,y1
		move	x:(r0)+,x0		; left x, right x
		move	x:(r1)+,y0
		tfr	y0,b
		sub	x0,b
		move	b1,x:<width
		tfr	x0,a	x0,y:<lx
		add	x1,a
		move	a1,x0
		mpy	x0,y1,a			; first pixel
		move	a1,x0
		tfr	x0,a	x:<wx0,x0
		cmp	x0,a
		tlt	x0,a
		tfr	y0,b	a1,x:<span_x
		add	x1,b
		move	b1,y0
		mpy	y1,y0,b			; the one after the last
		move	b1,x0
		tfr	x0,b	x:<wx1,x0
		cmp	x0,b
		tgt	x0,b
		move	a1,x0
		sub	x0,b
		jle	_none
		move	b1,x:<rem

		move	r7,a			; room for it?
		move	x:tlimit,x0
		cmp	x0,a
		jlt	_room
		jsr	flush_t
_room
		move	x:<span_x,x0
		move	y:<k80,y0
		mpy	x0,y0,a			; << 8
		move	a0,x0
		tfr	x0,a	y:<lx,x0
		sub	x0,a	x:<width,x0
		move	#>$7fffff,x1		; from the edge to the pixel / width
		cmp	x0,a
		jge	_t
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,x1
_t
		clr	b	y:<k256,y1	; a pixel / width, 0 if narrower
		tfr	y1,a	b,y1
		cmp	x0,a
		jge	_narrow
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,y1
_narrow
		move	#cur,r2
		move	#sgrad,r3
		do	#3,_at			; q uoz voz: value, change a pixel
		move	x:(r1)+,a
		move	x:(r0),x0
		sub	x0,a	l:(r0)+,b
		move	a1,y0
		mac	x1,y0,b
		mpy	y1,y0,a	b10,l:(r2)+
		move	a10,l:(r3)+
_at
		move	x:(r1),a		; light
		move	x:(r0),x0
		sub	x0,a	l:(r0),b
		move	a1,y0
		mac	x1,y0,b
		mpy	y1,y0,a	y:<k8000,y0
		move	b1,x0
		mpy	x0,y0,b	#0,x1		; 8.8, clamped
		tst	b
		tlt	x1,b
		move	y:<k8447,x1
		cmp	x1,b
		tgt	x1,b
		move	a1,x0			; its step towards zero, * 16
		tfr	x0,a	b1,y:<lt
		abs	a
		move	a1,x1
		mpy	x1,y0,a	#>8,y0
		move	a1,x1
		mpy	x1,y0,a
		move	a0,x1
		tfr	x1,a
		jclr	#23,x0,_up
		neg	a
_up
		move	a1,y:<dl16

		move	x:<yrow,x0		; where: base + y * ky + x * kx
		move	x:<ky,y0
		mpy	x0,y0,a	x:<span_x,x0
		move	x:<kx,y0
		mac	x0,y0,a	x:<base,x1
		asr	a	y:<k80,y0
		move	a0,x0
		tfr	x1,a
		add	x0,a	y:<cspan,x1
		move	a1,x0
		mpy	x0,y0,a	x1,x:(r7)+
		move	a0,x:(r7)+

		move	#cur,r0
		clr	a
		move	a1,y:<state
		jsr	ev			; u, v at the first pixel
		move	x1,y:<ue
		move	x1,y:<us
		tfr	y1,b	y1,y:<ve
		move	y:<kffe0,x0
		and	x0,b
		move	b1,y:<vs
		jsr	_uv

		move	x:<rem,a
		move	y:<k16,x0
		cmp	x0,a
		jle	_last
		move	#sgrad,r1
		move	#g16,r2
		do	#3,_g
		move	l:(r1)+,b
		asl	b
		asl	b
		asl	b
		asl	b
		move	b10,l:(r2)+
_g
		move	#>$780000,x1
		move	x1,y:<k19

; ---- 16 pixels.  a = pixels left, x0 = 16
_full
		sub	x0,a	#cur,r0
		move	a1,x:<rem
		move	y:<kfull,x1
		move	x1,y:<ncmd
		move	#g16,r1
		move	l:(r0),a
		move	l:(r1)+,x
		add	x,a	l:(r1)+,x
		move	a10,l:(r0)+
		move	l:(r0),b
		add	x,b	l:(r1)+,x
		move	y:<k1,y0
		cmp	y0,a	b10,l:(r0)+
		tlt	y0,a
		move	a1,y0
		tst	b
		jlt	_un
		cmp	y0,b
		jge	_us
		andi	#$fe,ccr
		rep	#24
		div	y0,b
		move	l:(r0),a
_u		add	x,a	b0,x1		; x1 = u 16 pixels on
		tst	a	a10,l:(r0)+
		jlt	_vn
		cmp	y0,a
		jge	_vs
		andi	#$fe,ccr
		rep	#24
		div	y0,a
_v		move	a0,y1			; y1 = v

; ---- a piece.  x1, y1 = u, v 16 pixels on
_piece
		move	y:<lt,b			; the light here
		tfr	b,a	y:<dl16,x0
		add	x0,b	y:<kff00,x0
		and	x0,a	y:<ttex,x0
		or	x0,a	y:<tsent,x0
		eor	x0,a	b1,y:<lt
		jne	_tile
_lit		jset	#0,y:<state,_anew
_based		move	r7,r4			; the command comes here
_ready
		tfr	x1,a	y:<ue,x0
		sub	x0,a	x1,y:<ue
		tfr	y1,b	y:<ve,y0
		sub	y0,b	y1,y:<ve
		abs	a	a1,x0		; x0 = change of u
		move	y:<kcoarse,y0
		cmp	y0,a	x:(r7)+,a	; (a: anything, r7 one on)
		jge	_fine
		abs	b
		cmp	y0,b
		jlt	_pair
_fine
		tfr	y1,b	y:<kffe0,x1
		and	x1,b	y:<vs,y0
		sub	y0,b	y:<k2,x1
		tfr	x0,a	b1,y0		; V may have run past the 1024th
		sub	x1,a	y:<kff00,y1	; texel: half the change, not of the
		tfr	y0,b	y:<k40,x1	; change less 2048
		asr	b
		and	y1,b			; dV
		tpl	x0,a			; does V fall?
		move	a1,y0
		mpy	x1,y0,a	y:<k4000,x1
		mpy	x1,y0,a	a0,x:(r7)+	; dU's fraction
		and	y1,a	b1,x:(r7)+
		tfr	x0,a	a1,x:(r7)+	; its texels
		asl	b	y:<kfffe,x1	; both 16 pixels on
		and	x1,a	y:<us,x1
		add	x1,a	y:<vs,y0
		add	y0,b	a1,y:<us
		eor	x1,a	b1,y:<vs	; in the same copy still?
		eor	y0,b
		move	b1,y1
		or	y1,a	y:<kf8,y1
		and	y1,a
		jne	_edge
_inside		move	y:<cpx,a
_command	move	y:<ncmd,x0
		add	x0,a
		move	a1,x:(r4)
		jset	#1,y:<state,_none
		move	x:<rem,a
		move	y:<k16,x0
		cmp	x0,a
		jgt	_full

; ---- the rest of the row.  a = pixels left
_last
		bset	#1,y:<state
		move	a1,x0
		move	y:<k1000,y0
		mpy	x0,y0,b	y:<k1,x0
		sub	x0,a	b0,y:<ncmd
		move	a1,x0
		move	y:<k40000,y0
		mpy	x0,y0,b	a1,n5		; steps to the last pixel
		tst	a	b0,y:<k19
		jeq	_one
		move	a1,y1
		move	#cur,r0
		move	#sgrad,r1
		do	#3,_en
		move	l:(r1)+,x
		move	l:(r0),a
		rep	y1
		add	x,a
		move	a10,l:(r0)+
_en
		move	#cur,r0
		move	#RECIP,r5
		jsr	ev
		tfr	x1,a	y:<ue,x0	; 16 pixels on at the same rate
		sub	x0,a	y1,b
		move	a1,x1
		move	y:(r5+n5),y1
		mpy	y1,x1,a	y:<ve,y0
		asl	a
		asl	a
		asl	a
		asl	a
		add	x0,a
		sub	y0,b	a1,x1
		move	b1,x0
		mpy	x0,y1,b
		asl	b
		asl	b
		asl	b
		asl	b
		add	y0,b
		move	b1,y1
		jmp	_piece
_one
		move	y:<ue,x1
		move	y:<ve,y1
		jmp	_piece

; two pixels a texel or more.  x0 = change of u, y1 = v
_pair
		tfr	y1,b	y:<kffe0,x1
		and	x1,b	y:<vs,y0
		sub	y0,b	y:<k1,x1
		tfr	x0,a	y:<kff00,y1
		sub	x1,a	y:<k80,x1
		and	y1,b			; dV for two pixels
		tpl	x0,a
		move	a1,y0
		mpy	x1,y0,a	y:<k8000,x1
		mpy	x1,y0,a	a0,x:(r7)+
		and	y1,a	b1,x:(r7)+
		tfr	x0,a	a1,x:(r7)+
		move	y:<us,x1
		add	x1,a	y:<vs,y0
		add	y0,b	a1,y:<us
		eor	x1,a	b1,y:<vs
		eor	y0,b
		move	b1,y1
		or	y1,a	y:<kf8,y1
		and	y1,a
		jne	_pedge
_pinside	move	y:<cpair,a
		jmp	_command

; The next piece begins in another copy of the texture.  Does this one's last
; pixel lie there, too?  x1, y0 = U, V at the start
_edge
		move	y:<k19,y1
		jsr	_reach
		jeq	_inside
		move	y:<cmask,a
		jmp	_command
_pedge
		move	x1,y:<us0
		move	y0,y:<vs0
		move	y:<k19,a
		move	#>$700000,y1
		and	y1,a
		move	a1,y1
		jsr	_reach
		jeq	_pinside
		move	y:<us0,x1		; it does: no pairs
		move	x1,y:<us
		move	y:<vs0,y0
		move	y0,y:<vs
		move	y:<ve,y1
		move	(r7)-
		move	(r7)-
		move	(r7)-
		jmp	_fine

; y1 = steps << 19: eq if still in the copy after them.  x0 is kept
_reach
		bset	#0,y:<state
		move	x0,y:<lx
		move	y:<us,a
		sub	x1,a
		move	a1,x0
		tfr	x1,a
		mac	x0,y1,a
		eor	x1,a	y:<vs,b
		sub	y0,b
		move	b1,x1
		tfr	y0,b
		mac	x1,y1,b
		eor	y0,b	y:<lx,x0
		move	b1,x1
		or	x1,a	y:<kf8,x1
		and	x1,a
		rts

; Another light: a = tile ^ x0.  A piece of 16 has it behind its command
_tile
		eor	x0,a	y:<ctile,x0
		move	a1,y:<tsent
		jset	#1,y:<state,_alone
		jclr	#0,y:<state,_with
		move	y:<cuv,x0
		move	x0,x:(r7)+
		jsr	_uv
		move	y:<tsent,a
_with		move	y:<kfold,x0
		move	x0,y:<ncmd
		move	r7,r4
		move	(r7)+
		move	a1,x:(r7)
		jmp	_ready
_alone		move	x0,x:(r7)+
		move	a1,x:(r7)+
		jmp	_lit

; The 68030's U, V anew, in the texture's first copy.  x1, y1 are kept
_anew
		move	y:<cuv,x0
		move	x0,x:(r7)+
		jsr	_uv
		jmp	_based
_uv
		bclr	#0,y:<state
		move	y:<us,a
		move	y:<k7ffff,x0
		and	x0,a	y:<vs,b
		and	x0,b	a1,x0
		move	y:<k400,y0
		mpy	x0,y0,a	y:<k40000,y0
		asl	b	a0,x:(r7)+	; U's fraction
		asl	b
		asl	b
		mpy	x0,y0,a	y:<kff00,x0
		and	x0,a	b1,x:(r7)+	; V
		move	a1,x:(r7)+		; U's texel
		rts

_un		clr	b	l:(r0),a
		jmp	_u
_us		move	#>$7fffff,x1
		move	x1,b0
		move	l:(r0),a
		jmp	_u
_vn		clr	a
		jmp	_v
_vs		move	#>$7fffff,y1
		jmp	_piece
_none
		rts

; x1, y1 = u, v at cur (r0): uoz / q, voz / q
ev
		move	y:<k1,y0
		move	l:(r0)+,a
		cmp	y0,a	l:(r0)+,b
		tlt	y0,a
		move	a1,y0
		move	#0,x1
		tst	b	#0,y1
		jlt	_u
		cmp	y0,b
		jge	_us
		andi	#$fe,ccr
		rep	#24
		div	y0,b
		move	b0,x1
_u		move	l:(r0)+,a
		tst	a
		jlt	_v
		cmp	y0,a
		jge	_vs
		andi	#$fe,ccr
		rep	#24
		div	y0,a
		move	a0,y1
_v		rts
_us		move	#>$7fffff,x1
		jmp	_u
_vs		move	#>$7fffff,y1
		rts

; the chunk to the interrupt as soon as that has sent the one before, and on
; in the other buffer
flush_t
		jset	#14,x:<<M_CRB,flush_t
		move	x:tconst+cpad,x0	; padding ends it, as in flush_dma
		move	x0,x:(r7)
		bset	#0,x:(r7)
		move	x:tbuf,x0
		move	x0,r6
		move	#>2*BUF+TBUF,a
		sub	x0,a
		move	a1,x:tbuf
		move	a1,r7
		move	#>TCHUNK,x0
		add	x0,a
		move	a1,x:tlimit
		bset	#14,x:<<M_CRB
		rts

start
		movep	#0,x:<<M_BCR		; no wait states
		movep	#1,x:<<M_PBC		; host interface
		move	#>0,n7
		; reciprocals
		move	#RECIP,r0
		move	#>$7fffff,x0
		move	x0,y:(r0)+
		move	x0,y:(r0)+
		move	#>2,b
		do	#318,_rt
		move	b1,x0
		clr	a
		move	#>1,a1
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,y:(r0)+
		move	#>1,x0
		add	x0,b
_rt
		clr	a
		move	a1,x:<stamp

main
		jsr	getw
		move	x0,a
		move	#>1,x1
		cmp	x1,a
		jeq	c_load
		move	#>2,x1
		cmp	x1,a
		jeq	c_setup
		move	#>3,x1
		cmp	x1,a
		jeq	c_frame
		move	#>5,x1
		cmp	x1,a
		jeq	c_route
		move	#>$445343,x0		; PING
		jsr	putw
		jmp	main

getw
		jclr	#0,x:<<M_HSR,getw
		movep	x:<<M_HRX,x0
		rts

putw
		jclr	#1,x:<<M_HSR,putw
		movep	x0,x:<<M_HTX
		rts

c_route
		jsr	getw
		move	x0,n7
		jmp	main

c_load
		jsr	getw
		move	x0,x:<tmp
		jsr	getw
		move	x0,r1
		jsr	getw
		move	x0,y1
		move	x:<tmp,a
		tst	a
		jne	_y
		do	y1,_xe
		jsr	getw
		move	x0,x:(r1)+
		nop
_xe
		jmp	main
_y
		do	y1,_ye
		jsr	getw
		move	x0,y:(r1)+
		nop
_ye
		jmp	main

c_setup
		move	#cx8,r1
		do	#10,_e
		jsr	getw
		move	x0,x:(r1)+
		nop
_e
		jsr	getw
		move	x0,n7
		jclr	#0,n7,main
		movep	#0,x:<<M_CRB
		move	#>$0d0000+ssi_send,x0	; jsr <ssi_send
		move	#>$fffe00,x1
		jclr	#2,n7,_old
		move	#tconst,r1
		do	#TCONSTS,_tc
		jsr	getw
		move	x0,x:(r1)+
		nop
_tc
		move	#>BUF,x0
		move	x0,x:tbuf
		move	#>BUF+TCHUNK,x0
		move	x0,x:tlimit
		move	#>$0d0000+ssi_t,x0
		move	x:tconst+cpad,x1
_old		move	x0,p:$10
		move	x0,p:$12
		movep	#$4000,x:<<M_CRA	; 16-bit words
		movep	#$0140,x:<<M_PCC	; SCK and STD to the SSI
		movep	#$0020,x:<<M_PCDDR	; PC5 is the frame line, by hand
		movep	#$1a00,x:<<M_CRB	; transmit, network mode, synchronous
		movep	#$0020,x:<<M_PCD	; raise the frame line
		movep	#$3000,x:<<M_IPR	; its interrupt at level 2
		andi	#$fc,mr
		; the first word by hand: the clock runs only for a word that is
		; there, and the interrupt only comes after a clock
		movep	x1,x:<<M_TX
		jmp	main

; one word to the DMA.  CRB bit 14 is the interrupt's enable.
ssi_send
		movep	y:(r6)+,x:<<M_TX
		jclr	#13,r6,_more
		bclr	#14,x:<<M_CRB		; that was the chunk's last
_more
		rti

; =============================================================================
; One picture
; =============================================================================
c_frame
		move	#eye,r1
		do	#12,_e			; eye, then the matrix
		jsr	getw
		move	x0,x:(r1)+
		nop
_e
		jsr	getw
		move	x0,x:<seg

		move	x:<stamp,a
		move	#>1,x0
		add	x0,a
		move	a1,x:<stamp
		move	#BUF,r7
		jclr	#0,n7,_nopad
		move	#>$00fffe,x0
		jclr	#2,n7,_pad
		move	x:tbuf,r7
		move	x:tconst+cpad,x0
_pad
		move	x0,x:(r7)+
_nopad
		clr	a			; or the first span's U would tell
		move	a1,x:pu			; what was sent before
		move	a1,x:pv

		; the start segment, with the whole screen
		move	x:<seg,x0
		move	x0,y:QUEUE
		move	x0,y:WORK
		move	x0,n0
		move	#SSTAMP,r0
		move	#PEND,r1
		move	x0,n1
		move	x:<stamp,x1
		move	x1,y:(r0+n0)
		move	#>1,x1
		move	x1,y:(r1+n1)
		move	x1,x:<qtail
		move	x1,x:wtail
		clr	a
		move	a1,x:<whead
		jsr	winaddr
		clr	a
		move	a1,y:(r2)+
		move	a1,y:(r2)+
		move	x:<scrw,x0
		move	x0,y:(r2)+
		move	x:<scrh,x0
		move	x0,y:(r2)+

; ---- the portal walk, near to far --------------------------------------
; A segment is walked through again when its window has grown.
walk
		move	x:<whead,a
		move	x:wtail,x0
		cmp	x0,a
		jeq	walked
		move	a1,n0
		move	#WORK,r0
		move	#>1,x0
		add	x0,a
		move	#>255,x0
		and	x0,a
		move	a1,x:<whead
		move	y:(r0+n0),x0
		move	x0,x:<seg
		move	x0,n0
		move	#PEND,r0
		clr	a
		move	a1,y:(r0+n0)
		jsr	segment_open
_rec
		move	x:<reccnt,a
		tst	a
		jeq	walk
		jsr	next_record
		move	x:<rtype,a
		move	#>2,x0
		cmp	x0,a
		jne	_next
		jsr	do_portal
_next
		move	x:<reccnt,a
		move	#>1,x0
		sub	x0,a
		move	a1,x:<reccnt
		jmp	_rec

; ---- the faces, far to near --------------------------------------------
walked
		move	x:<qtail,a
		move	a1,x:<segi
draw_next
		move	x:<segi,a
		move	#>1,x0
		sub	x0,a
		jlt	drawn
		move	a1,x:<segi
		move	a1,n0
		move	#QUEUE,r0
		nop
		move	y:(r0+n0),x0
		move	x0,x:<seg
		jsr	segment_open
_rec
		move	x:<reccnt,a
		tst	a
		jeq	draw_next
		jsr	next_record
		move	x:<rtype,a
		move	#>1,x0
		cmp	x0,a
		jne	_next
		jsr	do_face
_next
		move	x:<reccnt,a
		move	#>1,x0
		sub	x0,a
		move	a1,x:<reccnt
		jmp	_rec

drawn
		jclr	#0,n7,_end
		jset	#2,n7,_tiles
		move	#>$00ffff,x0
		move	x0,x:(r7)+
		jclr	#1,n7,_dma
_end
		move	#>$800000,x0
		jsr	flush
		jmp	main
_dma
		move	#>$00fffe,x0		; padding: skipped, should any of it
		rep	#FLUSH			; turn up in the next buffer
		move	x0,x:(r7)+
		jsr	flush_dma
		jmp	_all
_tiles
		move	x:tconst+cend,x0
		move	x0,x:(r7)+
		move	x:tconst+cpad,x0
		rep	#FLUSH
		move	x0,x:(r7)+
		jsr	flush_t
_all		jset	#14,x:<<M_CRB,_all	; all handed to the SSI
_last		jclr	#6,x:<<M_SR,_last	; and the last word taken
		move	#>1,x0
		jsr	putw
		jmp	main

; r2 = window of segment x0
winaddr
		move	x0,a
		asl	a
		asl	a
		move	a1,n2
		move	#SWIN,r2
		nop
		lua	(r2)+n2,r2
		rts

; load x:seg's window, record pointer and count
segment_open
		move	x:<seg,x0
		jsr	winaddr
		move	#wx0,r0
		nop
		do	#4,_w
		move	y:(r2)+,x0
		move	x0,x:(r0)+
_w
		move	x:<seg,n0
		move	#SEGTAB,r0
		nop
		move	x:(r0+n0),x0
		move	x0,a
		move	#>$ffff,x1
		and	x1,a
		move	a1,x:<recptr
		move	#>$000080,y0		; >> 16
		mpy	x0,y0,a
		move	a1,x:<reccnt
		rts

; decode the record at x:recptr: rtype, nv, vofs, rec0; step past it
next_record
		move	x:<recptr,a
		move	a1,x:<recat
		move	a1,r0
		nop
		move	x:(r0)+,x0
		move	x0,x:<rec0
		move	x0,a
		move	#>3,x1
		and	x1,a
		move	a1,x:<rtype
		move	#>$080000,y0		; >> 4
		mpy	x0,y0,a
		move	#>15,x1
		and	x1,a
		move	a1,x:<nv
		move	#>$000800,y0		; >> 12
		move	#>$000fff,y1
		move	#vofs,r1
		do	#2,_v
		move	x:(r0)+,x0
		move	x0,a
		and	y1,a
		move	a1,x:(r1)+
		mpy	x0,y0,a
		and	y1,a
		move	a1,x:(r1)+
_v
		move	x:<rtype,a
		move	#>1,x0
		cmp	x0,a
		jne	_portal
		move	x:<recat,a
		move	#>9,x0
		add	x0,a
		move	a1,x:<recptr
		rts
_portal
		move	x:<recat,a
		move	#>3,x0
		add	x0,a
		move	a1,x:<recptr
		rts

; =============================================================================
; A way into the next segment: its window is what of the side shows
; =============================================================================
do_portal
		move	x:<rec0,x0
		move	#>$008000,y0		; >> 8
		mpy	x0,y0,a
		move	a1,x:<child
		move	a1,n0
		move	#SSTAMP,r0
		move	x:<stamp,x0
		move	y:(r0+n0),a
		cmp	x0,a
		jne	_go
		; its window already holds ours: nothing to learn
		move	x:<child,x0
		jsr	winaddr
		move	y:(r2)+,a
		move	x:<wx0,x0
		cmp	x0,a
		jgt	_go
		move	y:(r2)+,a
		move	x:<wy0,x0
		cmp	x0,a
		jgt	_go
		move	y:(r2)+,a
		move	x:<wx1,x0
		cmp	x0,a
		jlt	_go
		move	y:(r2)+,a
		move	x:<wy1,x0
		cmp	x0,a
		jlt	_go
		rts
_go
		; corners without attributes
		clr	a
		move	#attr,r0
		rep	#12
		move	a1,x:(r0)+
		; no near plane: a portal right at the eye still leads on
		move	#>30,x0
		move	x0,x:planes
		jsr	load_poly
		jsr	clip_project
		move	x:<visible,a
		tst	a
		jeq	_out

		; bounding box in pixels, cut to this segment's window
		move	#SCR,r0
		move	#>5,n0
		move	y:(r0)+,x0		; sx
		move	x0,x:<span_x		; min x
		move	x0,x:<width		; max x
		move	y:(r0)+n0,x0		; sy
		move	x0,x:<tfrac		; min y
		move	x0,x:<inv		; max y
		move	x:<nv,a
		move	#>1,x0
		sub	x0,a
		move	a1,y1
		do	y1,_bb
		move	y:(r0)+,x0
		move	x:<span_x,a
		cmp	x0,a
		jle	_nx0
		move	x0,x:<span_x
_nx0		move	x:<width,a
		cmp	x0,a
		jge	_nx1
		move	x0,x:<width
_nx1		move	y:(r0)+n0,x0
		move	x:<tfrac,a
		cmp	x0,a
		jle	_ny0
		move	x0,x:<tfrac
_ny0		move	x:<inv,a
		cmp	x0,a
		jge	_ny1
		move	x0,x:<inv
_ny1		nop
_bb
		move	x:<span_x,a		; x0 = max (ceil, wx0)
		jsr	ceil8
		move	x:<wx0,x0
		cmp	x0,a
		jge	_a
		move	x0,a
_a		move	a1,x:<span_x
		move	x:<width,a		; x1 = min (ceil, wx1)
		jsr	ceil8
		move	x:<wx1,x0
		cmp	x0,a
		jle	_b
		move	x0,a
_b		move	a1,x:<width
		move	x:<tfrac,a
		jsr	ceil8
		move	x:<wy0,x0
		cmp	x0,a
		jge	_c
		move	x0,a
_c		move	a1,x:<tfrac
		move	x:<inv,a
		jsr	ceil8
		move	x:<wy1,x0
		cmp	x0,a
		jle	_d
		move	x0,a
_d		move	a1,x:<inv

		move	x:<span_x,a
		move	x:<width,x0
		cmp	x0,a
		jge	_out
		move	x:<tfrac,a
		move	x:<inv,x0
		cmp	x0,a
		jge	_out

		move	x:<child,n0
		move	#SSTAMP,r0
		move	x:<stamp,x0
		move	y:(r0+n0),a
		cmp	x0,a
		jeq	_union
		; new: append to the drawing order
		move	x:<qtail,a
		move	#>MAXSEGS,x0
		cmp	x0,a
		jge	_out
		move	x:<stamp,x0
		move	x0,y:(r0+n0)
		move	a1,n3
		move	#QUEUE,r3
		move	#>1,x0
		add	x0,a
		move	x:<child,x0
		move	x0,y:(r3+n3)
		move	a1,x:<qtail
		move	x:<child,x0
		jsr	winaddr
		move	x:<span_x,x0
		move	x0,y:(r2)+
		move	x:<tfrac,x0
		move	x0,y:(r2)+
		move	x:<width,x0
		move	x0,y:(r2)+
		move	x:<inv,x0
		move	x0,y:(r2)+
		jmp	push
_union
		move	x:<child,x0
		jsr	winaddr
		move	#>1,x1
		clr	b			; does it grow?
		move	x:<span_x,x0		; min x0
		move	y:(r2),a
		cmp	x0,a
		jle	_u1
		move	x0,y:(r2)
		move	x1,b1
_u1		move	(r2)+
		move	x:<tfrac,x0		; min y0
		move	y:(r2),a
		cmp	x0,a
		jle	_u2
		move	x0,y:(r2)
		move	x1,b1
_u2		move	(r2)+
		move	x:<width,x0		; max x1
		move	y:(r2),a
		cmp	x0,a
		jge	_u3
		move	x0,y:(r2)
		move	x1,b1
_u3		move	(r2)+
		move	x:<inv,x0		; max y1
		move	y:(r2),a
		cmp	x0,a
		jge	_u4
		move	x0,y:(r2)
		move	x1,b1
_u4
		tst	b
		jeq	_out
		jmp	push
_out
		rts

; x:child on the work list, unless it is
push
		move	x:<child,n0
		move	#PEND,r0
		nop
		move	y:(r0+n0),a
		tst	a
		jne	_done
		move	#>1,x0
		move	x0,y:(r0+n0)
		move	x:wtail,a
		move	a1,n1
		move	#WORK,r1
		add	x0,a
		move	#>255,x0
		and	x0,a
		move	a1,x:wtail
		move	x:<child,x0
		move	x0,y:(r1+n1)
_done
		rts

; a = ceil (a / 256), for a >= -255
ceil8
		move	#>255,x0
		add	x0,a
		move	a1,x0
		move	#>$008000,y0
		mpy	x0,y0,a
		move	a1,x0
		move	x0,a
		rts

; =============================================================================
; A wall
; =============================================================================
do_face
		; corner attributes: u, v (1/8 texel) and light (rows * 64), << 10
		move	x:<recat,a
		move	#>3,x0
		add	x0,a
		move	a1,r0
		move	#attr,r1
		move	#>$000800,y0		; >> 12
		move	#>$000fff,y1
		do	#4,_uv
		move	x:(r0)+,x0
		move	x0,a
		and	y1,a
		rep	#10
		asl	a
		move	a1,x:(r1)+
		mpy	x0,y0,a
		and	y1,a
		rep	#10
		asl	a
		move	a1,x:(r1)+
		move	(r1)+
_uv
		move	#attr+2,r1
		move	#>3,n1
		do	#2,_li
		move	x:(r0)+,x0
		move	x0,a
		and	y1,a
		rep	#10
		asl	a
		move	a1,x:(r1)+n1
		mpy	x0,y0,a
		and	y1,a
		rep	#10
		asl	a
		move	a1,x:(r1)+n1
_li
		move	#>31,x0
		move	x0,x:planes
		jsr	load_poly
		jsr	clip_project
		move	x:<visible,a
		tst	a
		jeq	_out
		jset	#2,n7,_tiles
		jsr	room
		move	x:<rec0,x0
		move	#>$008000,y0		; texture number
		mpy	x0,y0,a
		move	#>$800000,x0
		jclr	#0,n7,_host
		move	#>$00f000,x0
_host
		or	x0,a
		move	a1,x:(r7)+
		jsr	raster
_out
		rts
_tiles
		move	#tconst,r0
		move	#k1,r1
		do	#YCONSTS,_k
		move	x:(r0)+,x0
		move	x0,y:(r1)+
_k
		move	x:<rec0,x0		; texture number << 8
		move	y:<k8000,y0
		mpy	x0,y0,a
		move	a1,x0
		move	#>$002000,y0
		mpy	x0,y0,a
		move	a0,y:<ttex
		move	#>$ffffff,x0
		move	x0,y:<tsent
		jmp	raster

; corners to CLIPA: transformed position and attr
load_poly
		move	#CLIPA,r4
		clr	a
		move	a1,x:<loopi
_c
		move	x:<loopi,n0
		move	#vofs,r0
		nop
		move	x:(r0+n0),x0
		jsr	getv			; r3 = view coordinates
		move	y:(r3)+,x0
		move	x0,y:(r4)+
		move	y:(r3)+,x0
		move	x0,y:(r4)+
		move	y:(r3)+,x0
		move	x0,y:(r4)+
		move	x:<loopi,a		; three attributes a corner
		move	a,x0
		asl	a
		add	x0,a
		move	a1,n0
		move	#attr,r0
		nop
		lua	(r0)+n0,r0
		nop
		move	x:(r0)+,x0
		move	x0,y:(r4)+
		move	x:(r0)+,x0
		move	x0,y:(r4)+
		move	x:(r0)+,x0
		move	x0,y:(r4)+
		move	x:<loopi,a
		move	#>1,x0
		add	x0,a
		move	a1,x:<loopi
		move	x:<nv,x0
		cmp	x0,a
		jlt	_c
		rts

; transform vertex at offset x0 once a picture; r3 = its view coordinates
getv
		move	x0,n3
		move	x0,n2
		move	#VSTAMP,r2
		move	#VVIEW,r3
		move	x:<stamp,x0
		move	y:(r2+n2),a
		lua	(r3)+n3,r3
		cmp	x0,a
		jeq	_done
		move	x0,y:(r2+n2)
		move	#VWORLD,r2
		move	#eye,r0
		move	#dtmp,r5
		lua	(r2)+n2,r2
		move	#2,m5
		do	#3,_d
		move	y:(r2)+,a
		move	x:(r0)+,x0
		sub	x0,a
		move	a1,y:(r5)+
_d
		move	#mat,r0
		move	r3,r2
		do	#3,_m
		clr	a	x:(r0)+,x0	y:(r5)+,y0
		mac	x0,y0,a	x:(r0)+,x0	y:(r5)+,y0
		mac	x0,y0,a	x:(r0)+,x0	y:(r5)+,y0
		macr	x0,y0,a
		move	a,y:(r2)+
_m
		move	#$ffff,m5
_done
		rts

; =============================================================================
; Clip CLIPA to the frustum, project to SCR, x:visible = faces the viewer
; =============================================================================
clip_project
		clr	a
		move	a1,x:<visible
		move	a1,x:<orm
		move	#>31,x0
		move	x0,x:<andm
		move	#CLIPA,r0
		move	#>3,n0
		move	x:<nv,y1
		do	y1,_oc
		clr	b
		move	y:(r0)+,x0		; x
		move	y:(r0)+,y0		; y
		move	y:(r0)+,x1		; z
		move	(r0)+n0
		move	x1,a
		move	x:<near,y1
		sub	y1,a
		jge	_o1
		bset	#0,b1
_o1		move	x1,a
		add	x0,a
		jge	_o2
		bset	#1,b1
_o2		move	x1,a
		sub	x0,a
		jge	_o3
		bset	#2,b1
_o3		move	x1,a
		add	y0,a
		jge	_o4
		bset	#3,b1
_o4		move	x1,a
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
		and	x0,a
		move	a1,x:<orm
		move	x:<andm,a
		and	x0,a
		move	a1,x:<andm
		tst	a
		jne	_out			; all outside one plane

		move	#>CLIPA,x0
		move	x0,x:srcb
		move	#>CLIPB,x0
		move	x0,x:dstb
		clr	a
		move	a1,x:<plane
_pl
		move	x:<orm,a
		move	x:<plane,x0
		move	a1,x1
		move	x1,a
		tst	a
		jeq	_project
		jclr	#0,x1,_skip
		jsr	clip
		move	x:<nv,a
		move	#>3,x0
		cmp	x0,a
		jlt	_out
_skip
		move	x:<orm,a
		lsr	a
		move	a1,x:<orm
		move	x:<plane,a
		move	#>1,x0
		add	x0,a
		move	a1,x:<plane
		jmp	_pl

_project
		move	x:srcb,r0
		move	#SCR,r4
		nop
		move	x:<nv,y1
		do	y1,_pr
		move	y:(r0)+,x1		; x
		move	x1,x:<tmp
		move	y:(r0)+,x1		; y
		move	x1,x:<tfrac
		move	y:(r0)+,x0		; z, udiv's divisor
		; screen x = cx + hw * x / z
		move	x:<tmp,a
		abs	a
		jsr	udiv
		move	x1,y0
		move	x:<tmp,a
		tst	a
		move	y0,a
		jge	_px
		neg	a
_px		move	a1,y0
		move	x:<hw8,x1
		mpy	x1,y0,a
		move	x:<cx8,x1
		add	x1,a
		move	a1,y:(r4)+
		; screen y = cy - hh * y / z
		move	x:<tfrac,a
		abs	a
		jsr	udiv
		move	x1,y0
		move	x:<tfrac,a
		tst	a
		move	y0,a
		jge	_py
		neg	a
_py		move	a1,y0
		move	x:<hh8,x1
		mpy	x1,y0,a
		neg	a
		move	x:<cy8,x1
		add	x1,a
		move	a1,y:(r4)+
		; q = near / z
		move	x:<near,a
		jsr	udiv
		move	x1,y0
		move	y0,y:(r4)+
		move	y:(r0)+,x1		; u
		mpy	x1,y0,a
		move	a1,y:(r4)+
		move	y:(r0)+,x1		; v
		mpy	x1,y0,a
		move	a1,y:(r4)+
		move	y:(r0)+,x1		; light
		move	x1,y:(r4)+
_pr
		; area of the screen polygon: > 0 faces the viewer
		move	#SCR,r0
		move	#>5,n0
		move	y:(r0)+,x1		; x0
		move	y:(r0)+n0,y1		; y0
		move	y:(r0)+,a
		sub	x1,a
		move	a1,x:<tmp		; dx previous
		move	y:(r0)+n0,a
		sub	y1,a
		move	a1,x:<tfrac		; dy previous
		clr	b
		move	x:<nv,a
		move	#>2,x0
		sub	x0,a
		move	a1,x:<guard
		do	x:<guard,_ar
		move	y:(r0)+,a
		sub	x1,a
		move	a1,y0			; dx
		move	y:(r0)+n0,a
		sub	y1,a
		move	a1,x0			; dy
		move	y0,x:<width
		move	x0,x:<inv
		move	x:<tmp,y0		; dx0 * dy1
		mac	x0,y0,b
		move	x:<tfrac,x0		; - dy0 * dx1
		move	x:<width,y0
		mac	-x0,y0,b
		move	x:<width,x0
		move	x0,x:<tmp
		move	x:<inv,x0
		move	x0,x:<tfrac
_ar
		tst	b
		jle	_out
		move	#>1,x0
		move	x0,x:<visible
_out
		rts

; a1 / x0 (both >= 0) as a fraction in x1, $7fffff if not below 1
udiv
		cmp	x0,a
		jge	_sat
		andi	#$fe,ccr
		rep	#24
		div	x0,a
		move	a0,x1
		rts
_sat
		move	#>$7fffff,x1
		rts

; distance of the vertex at r0 (x y z) from x:plane, in a; r0 kept
distance
		move	y:(r0)+,x0		; x
		move	y:(r0)+,y0		; y
		move	y:(r0),a		; z
		move	(r0)-
		move	(r0)-
		move	x:<plane,n5
		move	#_table,r5
		nop
		jmp	(r5+n5)
_table
		jmp	<_near
		jmp	<_left
		jmp	<_right
		jmp	<_bottom
		jmp	<_top
_near		move	x:<near,x1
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

; Sutherland-Hodgman against x:plane, from buffer x:cur to x:cur+1, swapping
clip
		move	x:srcb,r0
		move	#dist,r1
		move	#>6,n0
		move	x:<nv,y1
		do	y1,_di
		jsr	distance
		move	a1,x:(r1)+
		move	(r0)+n0
_di
		move	x:dstb,r4
		clr	a
		move	a1,x:<loopi
		move	a1,x:<newn
_edge
		move	x:<loopi,a
		move	#>1,x0
		add	x0,a
		move	x:<nv,x0
		cmp	x0,a
		jlt	_j
		clr	a
_j		move	a1,x:<guard		; j = (i + 1) mod nv
		move	x:<loopi,n1
		move	a1,n2
		move	#dist,r1
		move	#dist,r2
		nop
		move	x:(r1+n1),b		; di
		tst	b
		jlt	_noti
		; copy vertex i
		move	x:<loopi,a
		jsr	vaddr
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
		move	x:<guard,n2
		move	#dist,r1
		move	#dist,r2
		nop
		move	x:(r1+n1),a		; di
		move	x:(r2+n2),b		; dj
		move	a1,x0
		move	b1,x1
		eor	x1,a
		jpl	_nocut			; same sign
		tst	b
		jlt	_iin
		; j is inside
		move	x1,x:<tmp		; din = dj
		move	x0,x:<tfrac		; dout = di
		move	x:<guard,a
		jsr	vaddr
		move	r1,r2			; in
		move	x:<loopi,a
		jsr	vaddr
		move	r1,r3			; out
		jmp	_cut
_iin
		move	x0,x:<tmp		; din = di
		move	x1,x:<tfrac
		move	x:<loopi,a
		jsr	vaddr
		move	r1,r2
		move	x:<guard,a
		jsr	vaddr
		move	r1,r3
_cut
		move	x:<tmp,a		; t = din / (din - dout)
		move	x:<tfrac,x0
		sub	x0,a
		move	a1,x0
		move	x:<tmp,a
		jsr	udiv
		do	#6,_ip
		move	y:(r2)+,x0		; in
		move	y:(r3)+,a		; out
		sub	x0,a
		move	a1,y1
		move	x0,a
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
		add	x0,a
		move	a1,x:<loopi
		move	x:<nv,x0
		cmp	x0,a
		jlt	_edge
		move	x:<newn,x0
		move	x0,x:<nv
		move	x:srcb,x0		; swap
		move	x:dstb,x1
		move	x1,x:srcb
		move	x0,x:dstb
		rts

; r1 = address of vertex a1 in the source buffer
vaddr
		asl	a
		move	a1,x0
		asl	a
		add	x0,a			; 6 a
		move	x:srcb,x0
		add	x0,a
		move	a1,r1
		rts

; =============================================================================
; The screen polygon in SCR as spans, inside the window
; =============================================================================
raster
		; top vertex, lowest and highest y
		move	#SCR+1,r0
		move	#>6,n0
		clr	a
		move	a1,x:<top
		move	a1,x:<loopi
		move	y:(r0)+n0,x0
		move	x0,x:<tfrac		; min
		move	x0,x:<inv		; max
_mm
		move	x:<loopi,a
		move	#>1,x0
		add	x0,a
		move	a1,x:<loopi
		move	x:<nv,x0
		cmp	x0,a
		jge	_mmx
		move	y:(r0)+n0,x0
		move	x:<tfrac,a
		cmp	x0,a
		jle	_n1
		move	x0,x:<tfrac
		move	x:<loopi,x1
		move	x1,x:<top
_n1		move	x:<inv,a
		cmp	x0,a
		jge	_mm
		move	x0,x:<inv
		jmp	_mm
_mmx
		move	x:<tfrac,a
		jsr	ceil8
		move	x:<wy0,x0
		cmp	x0,a
		jge	_y0
		move	x0,a
_y0		move	a1,x:<yrow
		move	x:<inv,a
		jsr	ceil8
		move	x:<wy1,x0
		cmp	x0,a
		jle	_y1
		move	x0,a
_y1		move	a1,x:<yend
		move	x:<yrow,x0
		cmp	x0,a
		jle	_done
		move	x0,x:lyend
		move	x0,x:ryend
		move	x:<top,x0
		move	x0,x:lcur
		move	x0,x:rcur
_row
		; left chain goes backwards through the corners
		move	x:<nv,x0
		move	x0,x:<guard
_la
		move	x:lyend,a
		move	x:<yrow,x0
		cmp	x0,a
		jgt	_ra0
		move	x:<guard,a
		move	#>1,x0
		sub	x0,a
		jlt	_done
		move	a1,x:<guard
		move	x:lcur,a
		move	a1,x:<tmp		; from
		move	#>1,x0
		sub	x0,a
		jge	_l1
		move	x:<nv,a
		sub	x0,a
_l1		move	a1,x:lcur
		jsr	saddr			; r1 = corner
		move	(r1)+
		nop
		move	y:(r1),a
		jsr	ceil8
		move	a1,x:lyend
		move	x:<yrow,x0
		cmp	x0,a
		jle	_la
		move	x:<tmp,a
		jsr	saddr
		move	r1,r0
		move	x:lcur,a
		jsr	saddr
		move	#lval,r2
		move	#lstep,r3
		jsr	edge
_ra0
		move	x:<nv,x0
		move	x0,x:<guard
_ra
		move	x:ryend,a
		move	x:<yrow,x0
		cmp	x0,a
		jgt	_span
		move	x:<guard,a
		move	#>1,x0
		sub	x0,a
		jlt	_done
		move	a1,x:<guard
		move	x:rcur,a
		move	a1,x:<tmp
		move	#>1,x0
		add	x0,a
		move	x:<nv,x0
		cmp	x0,a
		jlt	_r1
		clr	a
_r1		move	a1,x:rcur
		jsr	saddr
		move	(r1)+
		nop
		move	y:(r1),a
		jsr	ceil8
		move	a1,x:ryend
		move	x:<yrow,x0
		cmp	x0,a
		jle	_ra
		move	x:<tmp,a
		jsr	saddr
		move	r1,r0
		move	x:rcur,a
		jsr	saddr
		move	#rval,r2
		move	#rstep,r3
		jsr	edge
_span
		jset	#2,n7,_tiles
		jsr	span
_step
		; one row on
		move	#lval,r0
		move	#lstep,r1
		move	#rval,r2
		move	#rstep,r3
		do	#5,_st
		move	l:(r0),a
		move	l:(r1)+,x
		add	x,a
		move	a10,l:(r0)+
		move	l:(r2),b
		move	l:(r3)+,y
		add	y,b
		move	b10,l:(r2)+
_st
		move	x:<yrow,a
		move	#>1,x0
		add	x0,a
		move	a1,x:<yrow
		move	x:<yend,x0
		cmp	x0,a
		jlt	_row
_done
		rts
_tiles
		jsr	span_t
		jmp	_step

; r1 = address of screen corner a1
saddr
		asl	a
		move	a1,x0
		asl	a
		add	x0,a
		move	#>SCR,x0
		add	x0,a
		move	a1,r1
		rts

; edge from the corner at r0 to the one at r1: values at row yrow -> r2,
; change a row -> r3 (both 48 bit, x q uoz voz l)
edge
		move	(r0)+
		move	(r1)+
		move	y:(r0)-,x0		; sy a
		move	y:(r1)-,a		; sy b
		sub	x0,a
		move	a1,x:<width		; dy
		move	x:<yrow,a
		rep	#8
		asl	a
		move	(r0)+
		move	y:(r0)-,x0		; sy a
		sub	x0,a			; prestep
		move	x:<width,x0
		jsr	udiv
		move	x1,x:<tfrac
		clr	a
		move	a1,x:<inv
		move	x:<width,a
		move	#>256,x0
		cmp	x0,a
		jle	_noinv
		move	x:<width,x0
		move	#>256,a
		jsr	udiv
		move	x1,x:<inv
_noinv
		move	#>2,n0
		move	#>2,n1
		; x
		move	y:(r0)+n0,x0
		move	y:(r1)+n1,a
		sub	x0,a
		move	a1,y0
		move	x:<tfrac,x1
		move	x0,a
		mac	x1,y0,a
		move	a10,l:(r2)+
		move	x:<inv,x1
		mpy	x1,y0,a
		move	a10,l:(r3)+
		; q uoz voz l
		do	#4,_at
		move	y:(r0)+,x0
		move	y:(r1)+,a
		sub	x0,a
		move	a1,y0
		move	x:<tfrac,x1
		move	x0,a
		mac	x1,y0,a
		move	a10,l:(r2)+
		move	x:<inv,x1
		mpy	x1,y0,a
		move	a10,l:(r3)+
_at
		rts

; one row of the polygon
span
		move	x:lval,a		; left x (x:lval is the high word)
		jsr	ceil8
		move	x:<wx0,x0
		cmp	x0,a
		jge	_x0
		move	x0,a
_x0		move	a1,x:<span_x
		move	x:rval,a
		jsr	ceil8
		move	x:<wx1,x0
		cmp	x0,a
		jle	_x1
		move	x0,a
_x1		move	x:<span_x,x0
		sub	x0,a
		jle	_out
		move	a1,x:<span_n
		move	x:rval,a
		move	x:lval,x0
		sub	x0,a
		move	a1,x:<width
		move	x:<span_x,a
		rep	#8
		asl	a
		move	x:lval,x0
		sub	x0,a			; prestep
		move	x:<width,x0
		jsr	udiv
		move	x1,x:<tfrac
		clr	a
		move	a1,x:<inv
		move	x:<width,a
		move	#>256,x0
		cmp	x0,a
		jle	_noinv
		move	x:<width,x0
		move	#>256,a
		jsr	udiv
		move	x1,x:<inv
_noinv
		move	#lval+1,r0
		move	#rval+1,r1
		move	#sval,r2
		move	#sgrad,r3
		do	#4,_at
		move	x:(r1)+,a
		move	x:(r0),x0
		sub	x0,a
		move	a1,y0			; right - left
		move	l:(r0)+,a
		move	x:<tfrac,x1
		mac	x1,y0,a
		move	a10,l:(r2)+
		move	x:<inv,x1
		mpy	x1,y0,a
		move	a10,l:(r3)+
_at
		jsr	room
		; offset = base + y * ky + x * kx
		move	x:<yrow,x0
		move	x:<ky,y0
		mpy	x0,y0,a
		asr	a
		move	x:<span_x,x0
		move	x:<kx,y0
		mpy	x0,y0,b
		asr	b
		move	a0,x0
		move	b0,a
		add	x0,a
		move	x:<base,x0
		add	x0,a
		move	a1,x:(r7)+
		move	x:<span_n,x0
		move	x0,x:(r7)+
		; light: rows 8.8 at the first pixel, clamped, and its step
		move	x:sval+3,x0
		move	#>$008000,y0
		mpy	x0,y0,a
		tst	a
		jge	_l0
		clr	a
_l0		move	#>8447,x0
		cmp	x0,a
		jle	_l1
		move	x0,a
_l1		move	a1,x:(r7)+
		move	x:sgrad+3,a		; towards zero, so it cannot overrun
		abs	a
		move	a1,x0
		mpy	x0,y0,a
		move	a1,x0
		move	x:sgrad+3,a
		tst	a
		move	x0,a
		jge	_dl
		neg	a
_dl		move	a1,x:(r7)+

		; perspective: exact every 16 pixels
		move	#sval,r0
		move	#cur,r1
		do	#3,_cp
		move	l:(r0)+,a
		move	a10,l:(r1)+
_cp
		move	x:<span_n,x0
		move	x0,x:<rem
		jsr	eval			; u0 v0
		move	x:<u0,x0
		move	x:<v0,y0
		jsr	emit_uv
_piece
		move	x:<rem,a
		move	#>16,x0
		cmp	x0,a
		jle	_last
		sub	x0,a
		move	a1,x:<rem
		move	#cur,r0
		move	#sgrad,r1
		do	#3,_ad
		move	l:(r1)+,b
		rep	#4
		asl	b
		move	l:(r0),a
		add	b,a
		move	a10,l:(r0)+
_ad
		jsr	eval
		move	x:<u0,x0
		move	x:<v0,y0
		jsr	emit_uv
		jmp	_piece
_last
		move	#>1,x0
		sub	x0,a			; m - 1 steps to the last pixel
		jgt	_more
		move	x:<u0,x0
		move	x:<v0,y0
		jsr	emit_uv
		rts
_more
		move	a1,y1
		move	a1,n5
		move	#cur,r0
		move	#sgrad,r1
		do	#3,_en
		move	l:(r1)+,x
		move	l:(r0),a
		rep	y1
		add	x,a
		move	a10,l:(r0)+
_en
		move	x:<u0,x0
		move	x0,x:<uend
		move	x:<v0,x0
		move	x0,x:<vend
		jsr	eval			; at the last pixel
		move	#RECIP,r5
		nop
		move	y:(r5+n5),y1		; 1 / (m - 1)
		move	x:<u0,a
		move	x:<uend,x0
		sub	x0,a
		move	a1,x1
		mpy	y1,x1,a
		rep	#4
		asl	a
		add	x0,a
		move	a1,x:<u0
		move	x:<v0,a
		move	x:<vend,x0
		sub	x0,a
		move	a1,x1
		mpy	y1,x1,a
		rep	#4
		asl	a
		add	x0,a
		move	a1,x:<v0
		move	x:<u0,x0
		move	x:<v0,y0
		jsr	emit_uv
_out
		rts

; u0, v0 = uoz / q, voz / q at cur
eval
		move	x:cur,a
		move	#>1,x0
		cmp	x0,a
		jge	_q
		move	x0,a
_q		move	a1,x0
		move	l:cur+1,a
		tst	a
		jge	_u
		clr	a
_u		jsr	udiv
		move	x1,x:<u0
		move	l:cur+2,a
		tst	a
		jge	_v
		clr	a
_v		jsr	udiv
		move	x1,x:<v0
		rts

; x0 = u, y0 = v (texels / 1024 as fractions) -> the stream
emit_uv
		jset	#0,n7,_dma
		move	x0,a
		asl	a
		asl	a
		asl	a			; 8.16 mod 256
		move	a1,x:(r7)+
_v
		move	#>$040000,x0		; >> 5: 8.8
		mpy	x0,y0,a
		move	a1,x:(r7)+
		rts
_dma
		; 8.8 mod 256, as V, but the lowest bit says that u and v are less
		; than COARSE from the last ones: texels at least two pixels wide
		move	#>$020000,x1
		mpy	x0,x1,a		x:pu,b
		move	a1,y1			; U without its lowest bit
		sub	x0,b		x:pv,a
		abs	b		x0,x:pu
		sub	y0,a		y0,x:pv
		abs	a		#>COARSE,x1
		cmp	b,a
		tlt	b,a			; the larger of the two
		cmp	x1,a			; carry: it is less
		move	y1,a
		rol	a
		move	a1,x:(r7)+
		jmp	_v

; send the chunk if another span might not fit
room
		move	r7,a
		move	#>BUF+CHUNK,x0
		jclr	#0,n7,_cmp
		move	#>BUF+DCHUNK,x0
_cmp
		cmp	x0,a
		jlt	_ok
		clr	a
		move	a1,x0
		jsr	flush
_ok
		rts

; send what is in the buffer; x0 = $800000 on the last chunk
flush
		jclr	#0,n7,_host
		jclr	#1,n7,flush_dma
_host
		move	r7,a
		move	#>BUF,x1
		sub	x1,a
		move	a1,x:<cnt
		move	a1,y1
		or	x0,a
		move	a1,x0
		jsr	putw
		move	#BUF,r7
		move	x:<cnt,a
		tst	a
		jeq	_none
		move	#BUF,r6
		nop
		do	y1,_f
_w		jclr	#1,x:<<M_HSR,_w
		movep	x:(r6)+,x:<<M_HTX
		nop
_f
_none
		rts

; Hand the buffer (not empty) to the SSI interrupt: copied to end at SENDEND,
; each word up by eight bits, as the SSI sends the upper sixteen.  A padding
; word ends it: the frame line stays up while the next chunk is made, and if a
; real Falcon then clocks the last word again and again, that is harmless.
flush_dma
		jset	#14,x:<<M_CRB,flush_dma	; the one before is still going
		move	#>$00fffe,x0
		move	x0,x:(r7)+
		move	r7,a
		move	#>BUF,x0
		sub	x0,a
		move	a1,y1
		move	#>SENDEND,a
		sub	y1,a
		move	a1,r4
		move	a1,r6
		move	#BUF,r0
		move	#>$000080,y0
		do	y1,_c
		move	x:(r0)+,x0
		mpy	x0,y0,a
		move	a0,y:(r4)+
_c
		move	#BUF,r7
		bset	#14,x:<<M_CRB
		rts

		end
