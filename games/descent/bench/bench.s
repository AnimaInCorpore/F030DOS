; =============================================================================
; Descent level fly-through benchmark: the 68030's part.
;
; The DSP (dsp.asm) does the geometry and sends spans; the 68030 only copies
; texels.  The spans come either over the host port, a chunk at a time, which
; the 68030 copies to RAM and draws from while the DSP computes the next one,
; or over the DSP's SSI into ST-RAM by the Falcon's DMA record channel, where
; the 68030 reads them as they arrive.
;
; CONFIG.BIN says what to run (longs): count, then per run
;   mode      0: 256x240, 1: 128x120, every pixel 2x2, 2: 256x200, the 40
;             rows below it left for a status bar
;   kernel    0: light per pixel, 1: light per 16 pixels, 2: draw nothing,
;             3: check what the DMA brings (flags 4 too), draw nothing;
;             to rehearse a failure, 4: hang, 5: bus error
;   flags     1: read chunks without polling each word, 2: data cache on,
;             4: the spans come by DMA, 8: the check spoils a word,
;             16: magnified texels in pairs (modes 0 and 2 by DMA, kernels
;             0 and 1), 32: textures stored already shaded (by DMA, kernel 1;
;             kernel 2 then times the DSP alone), 64: the way is flown twice
;             and the second time timed, when every shaded texture is there,
;             128: textures of near cells are shaded ahead (with 32, kernel 1)
;   pictures  how many of the way's
;   dump      write every n-th picture to Prr_nnn.RAW (host port: after the
;             timed run; DMA: on the way, so its times are then no times)
; LIGHT.BIN, if it is there, is light that moves (tools/light.py makes it).
; STEPS.BIN, if it is there: how long the game's own step takes before each
; picture by DMA, in ticks (fight.py --show); that time is waited.
; Trr.BIN: a run's ticks for shading ahead before the start; when each of its
; pictures was done, in ticks from the start; and how many textures had been
; shaded by then.
; RESULT.BIN: a header of 16 longs and 12 longs a run (run.py names them),
; RESULT.TXT the same for a person.  Both are written again before and after
; every run, so that a machine that stops keeps what it had.  A watchdog on
; the 200 Hz timer and catches on the bus error and its neighbours end the
; program in order and say where.
; =============================================================================

HOST_ISR	equ	$ffffa202
HOST_DATA	equ	$ffffa204
HZ200		equ	$4ba
TCDR		equ	$fffffa23

LEVEL_BYTES	equ	128*1024
TEXFILE_BYTES	equ	128*16384	; TEX.BIN: 64 rows of 256 a texture
TEX_BYTES	equ	128*65536	; in RAM four times over, so no mask
	ifnd	TILES
TILES		equ	512		; shaded textures kept, 8 KB each, in the
	endc				; same place but for TEX.BIN at its end
NEAR		equ	TILES*7/8	; of them for near cells, shaded ahead
AHEAD_EACH	equ	3		; shaded in one picture, if there are any
CELLS		equ	900		; the original's most in a level
CELL_WORDS	equ	32768
LIGHT_BYTES	equ	2048*1024	; LIGHT.BIN
PATH_BYTES	equ	4800*52		; both: tools/light.py knows them, too
CHUNK_BYTES	equ	8192
SCREEN_BYTES	equ	256*240*2
DOG		equ	20*200		; 200 Hz without a new picture: stuck
CHECK_WAIT	equ	5*38400		; for the DSP's word in the check

H_MAGIC		equ	0		; RESULT.BIN's header
H_STATE		equ	4		; 0 running, 1 finished, 2 stuck, 3 error
H_PLANNED	equ	8
H_CURRENT	equ	12		; the run under way, from 1
H_MONITOR	equ	16
H_TOS		equ	20
H_MCH		equ	24
H_SND		equ	28
H_CLAIM		equ	32		; 1 claimed, 2 claiming, -n failed at n
H_CHECK		equ	36		; 1 passed, -1 differs, -2 no answer
H_CPICT		equ	40
H_CWORD		equ	44
H_CVALUES	equ	48		; expected, got
H_CRASH		equ	52		; vector, offset into the program
H_FAULT		equ	56
H_WORDS		equ	60		; words the check compared
H_SIZE		equ	64
R_STATUS	equ	16		; a run's record: 0 not run, 1 done,
R_TIMES		equ	20		; 2 skipped, 3 under way; total, draw,
R_SIZE		equ	48		; wait, copy, words, paddings, checked
SHADE_WORDS	equ	34*256
RUNS		equ	32
REC_BYTES	equ	512*1024	; one picture's stream by DMA, two buffers
SLICE		equ	2048		; stream bytes drawn between two looks
MARGIN		equ	256		; bytes behind the DMA: more than a span

SOUND_CONTROL	equ	$ffff8901

		xref	ssi_dma_claim	; F030TREX's TREX/m68030/ssi_dma.s
		xref	ssi_dma_release
		xref	ssi_dma_claim_stage

SENDABLE	macro
.tx\@		btst	#1,HOST_ISR.w
		beq.s	.tx\@
		endm
READABLE	macro
.rx\@		btst	#0,HOST_ISR.w
		beq.s	.rx\@
		endm

		text

start		movea.l	4(sp),a5
		lea	stack_top,sp
		move.l	#$100,d0
		add.l	$c(a5),d0
		add.l	$14(a5),d0
		add.l	$1c(a5),d0
		move.l	d0,-(sp)
		move.l	a5,-(sp)
		clr.w	-(sp)
		move.w	#$4a,-(sp)		; Mshrink
		trap	#1
		lea	12(sp),sp

		lea	name_config,a0
		lea	config,a1
		move.l	#4+RUNS*20,d0
		bsr	load
		lea	name_level,a0
		lea	level,a1
		move.l	#LEVEL_BYTES,d0
		bsr	load
		lea	name_tex,a0
		lea	textures+TEX_BYTES-TEXFILE_BYTES,a1
		move.l	#TEXFILE_BYTES,d0
		bsr	load
		sf	repeated
		bsr	cells_build
		lea	name_shade,a0
		lea	shade,a1
		move.l	#SHADE_WORDS*2,d0
		bsr	load
		lea	name_path,a0
		lea	path,a1
		move.l	#PATH_BYTES,d0
		bsr	load
		lea	name_light,a0
		lea	lights,a1
		move.l	#LIGHT_BYTES,d0
		bsr	load_any
		sne	lit
		lea	name_steps,a0
		lea	steps,a1
		move.l	#PATH_BYTES/52*4,d0
		bsr	load_any
		sne	paced
		bsr	scale_path

		move.w	#89,-(sp)		; VgetMonitor
		trap	#14
		addq.l	#2,sp
		move.w	d0,monitor
		lea	t_mono,a0
		tst.w	d0
		beq	fail

		bsr	dsp_boot
		bsr	level_upload

		; every pixel 2x2: a long of two equal words per colour
		lea	shade,a0
		lea	shade2,a1
		move.w	#SHADE_WORDS-1,d0
.double		move.w	(a0),(a1)+
		move.w	(a0)+,(a1)+
		dbra	d0,.double

		bsr	results_init
		clr.b	claimed

		clr.l	-(sp)
		move.w	#$20,-(sp)		; Super
		trap	#1
		addq.l	#6,sp
		move.l	d0,old_ssp
		movec	cacr,d0
		move.l	d0,old_cacr

		bsr	machine_info
		bsr	hooks_on
		bsr	video_open
		move.l	#DOG,dog

		clr.l	run_number
.runs		move.l	run_number,d0
		cmp.l	config,d0
		bhs	.all
		mulu.w	#R_SIZE,d0
		lea	results+H_SIZE,a0
		adda.l	d0,a0
		move.l	a0,cur_record
		move.l	run_number,d0
		mulu.w	#20,d0
		lea	config+4,a0
		adda.l	d0,a0
		move.l	a0,cur_config
		move.l	run_number,d0
		addq.l	#1,d0
		move.l	d0,results+H_CURRENT
		bsr	may_run
		movea.l	cur_record,a1
		tst.l	d0
		beq.s	.skip
		move.l	#3,R_STATUS(a1)
		bsr	report
		movea.l	cur_config,a0
		bsr	run
		bsr	save_times
		movea.l	cur_record,a1
		move.l	#1,R_STATUS(a1)
		lea	t_total,a0
		lea	R_TIMES(a1),a1
		moveq	#7-1,d0
.times		move.l	(a0)+,(a1)+
		dbra	d0,.times
		bra.s	.next
.skip		move.l	#2,R_STATUS(a1)
.next		bsr	report
		addq.l	#1,run_number
		bra	.runs
.all		move.l	#1,results+H_STATE
		bra.s	finish

; the watchdog or an exception comes here
stuck		lea	stack_top,sp
		move.l	#2,results+H_STATE

finish		clr.l	dog
		bsr	hooks_off
		tst.b	claimed
		beq.s	.quiet
		bsr	record_stop
.quiet		bsr	video_close
		move.l	old_cacr,d0
		movec	d0,cacr
		bsr	report

		move.l	old_ssp,-(sp)
		move.w	#$20,-(sp)
		trap	#1
		addq.l	#6,sp
		tst.b	claimed
		beq.s	.unclaimed
		bsr	ssi_dma_release
.unclaimed	move.w	#105,-(sp)		; Dsp_Unlock
		trap	#14
		addq.l	#2,sp
		pea	text_buf
		move.w	#9,-(sp)		; Cconws
		trap	#1
		addq.l	#6,sp
		bsr	wait_key
		clr.w	-(sp)
		trap	#1

; d0 = 1 if the run at cur_config can be done.  The sound DMA is claimed
; when a run first needs it: what comes before is then safe already.
may_run		tst.b	dsp_dead
		bne	.no
		movea.l	cur_config,a0
		btst	#2,11(a0)		; flags
		beq.s	.yes
		tst.l	results+H_CHECK		; did the check fail
		bmi.s	.no
		tst.b	claimed
		bne.s	.yes
		tst.l	results+H_CLAIM
		bmi.s	.no
		move.l	#2,results+H_CLAIM
		movea.l	cur_record,a1
		move.l	#3,R_STATUS(a1)
		bsr	report
		lea	record,a0
		lea	record+REC_BYTES,a1
		bsr	ssi_dma_claim
		move.l	#DOG,dog
		tst.l	d0
		bne.s	.failed
		st	claimed
		move.l	#1,results+H_CLAIM
.yes		moveq	#1,d0
		rts
.failed		move.l	ssi_dma_claim_stage,d0
		neg.l	d0
		move.l	d0,results+H_CLAIM
.no		moveq	#0,d0
		rts

; -----------------------------------------------------------------------------
; One run.  a0 = its five longs
; -----------------------------------------------------------------------------
run		movem.l	(a0),d0-d4
		move.l	d0,r_mode
		move.l	d1,r_kernel
		move.l	d2,r_flags
		move.l	d3,r_pictures
		move.l	d4,r_dump

		cmpi.l	#4,d1			; rehearsals
		beq	hang
		cmpi.l	#5,d1
		beq	crash

		move.l	d2,d5
		lsr.l	#2,d5
		and.l	#1,d5
		move.l	d5,r_dma

		; the camera for this height
		lea	path,a0
		cmpi.l	#2,d0
		bne.s	.way
		lea	path_low,a0
.way		move.l	a0,r_path

		; kernel and its shade table
		mulu.w	#9,d5
		move.l	d0,d6
		mulu.w	#3,d6
		add.l	d6,d5
		add.l	d1,d5
		lea	kernels,a0
		move.l	(a0,d5.l*4),r_draw
		lea	shade,a1
		btst	#0,d0
		beq.s	.single
		lea	shade2,a1
.single		btst	#4,r_flags+3		; pairs: 256 wide by DMA only
		beq.s	.exact
		btst	#0,d0
		bne.s	.exact
		tst.l	r_dma
		beq.s	.exact
		btst	#5,r_flags+3
		bne.s	.exact
		cmpi.l	#2,d1
		bhs.s	.exact
		lea	kernels_p,a0
		move.l	(a0,d1.l*4),r_draw
		lea	shade2,a1
.exact		move.l	a1,r_shade

		; textures as this run draws them
		sf	r_tiles
		sf	r_ahead
		btst	#5,r_flags+3
		beq.s	.repeated
		tst.l	r_dma
		beq.s	.repeated
		move.l	r_kernel,d0		; these two only
		subq.l	#1,d0
		cmp.l	#1,d0
		bhi.s	.repeated
		st	r_tiles
		bsr	tiles_open
		cmpi.l	#1,r_kernel
		bne.s	.textures
		lea	draw_tiles,a0
		move.l	a0,r_draw
		btst	#7,r_flags+3
		sne	r_ahead
		bra.s	.textures
.repeated	bsr	tile_textures
.textures
		; the DSP's screen
		moveq	#2,d0
		bsr	dsp_send
		move.l	r_dma,d0
		mulu.w	#3,d0
		add.l	r_mode,d0
		tst.b	r_tiles
		beq.s	.nottiles
		addq.l	#3,d0
.nottiles	mulu.w	#44,d0
		lea	setups,a0
		adda.l	d0,a0
		moveq	#11-1,d1
.setup		move.l	(a0)+,d0
		bsr	dsp_send
		dbra	d1,.setup
		tst.b	r_tiles
		beq.s	.set
		; and what shaded tiles need on top: tile_setup, but no pairs unless
		; asked for, and none where every pixel is doubled anyway
		lea	tile_setup,a0
		moveq	#(tile_coarse-tile_setup)/4-1,d1
.constant	move.l	(a0)+,d0
		bsr	dsp_send
		dbra	d1,.constant
		move.l	(a0)+,d0
		lea	tile_commands,a0
		btst	#0,r_mode+3
		beq.s	.wide
		lea	tile_commands2,a0
		moveq	#0,d0
.wide		btst	#4,r_flags+3
		bne.s	.coarse
		moveq	#0,d0
.coarse		bsr	dsp_send
		moveq	#8-1,d1
.command	move.l	(a0)+,d0
		bsr	dsp_send
		dbra	d1,.command
.set

		lea	screen_a,a0
		move.l	#(3*SCREEN_BYTES)/4,d0
.clear		clr.l	(a0)+
		subq.l	#1,d0
		bne.s	.clear
		move.l	#screen_a,screen
		move.l	#screen_b,shown
		move.l	#screen_c,spare
		move.l	shown,d0		; black, and not the one drawn into
		bsr	video_base

		; data cache: off unless asked for (texel reads rarely hit)
		move.l	old_cacr,d0
		bclr	#8,d0
		btst	#1,r_flags+3
		beq.s	.cache
		bset	#8,d0
.cache		bset	#11,d0			; clear it either way
		movec	d0,cacr

		clr.l	t_ready
		tst.b	r_ahead
		beq.s	.unready
		bsr	gettime			; as while loading a level
		neg.l	d0
		move.l	d0,t_ready
		clr.l	picture
		bsr	near_look
.ready		bsr	near_tile
		beq.s	.isready
		bsr	shade_tile
		bra.s	.ready
.isready	bsr	gettime
		add.l	d0,t_ready
.unready	btst	#6,r_flags+3
		beq.s	.once
		bsr	clear_times
		bsr	gettime
		move.l	d0,t_start
		clr.l	picture
		bsr	run_dma			; to have the shaded textures there
.once		bsr	clear_times
		clr.l	picture
		move.l	#textures+32768,cur_texture
		cmpi.l	#3,r_kernel
		beq	run_check
		bsr	gettime
		move.l	d0,t_start
		tst.l	r_dma
		bne	run_dma
		moveq	#0,d0
		bsr	send_frame
.picture	bsr	receive
		tst.b	last
		beq.s	.draw
		; the DSP is free: give it the next picture now
		move.l	picture,d0
		addq.l	#1,d0
		cmp.l	r_pictures,d0
		bhs.s	.draw
		bsr	send_frame
.draw		bsr	draw_chunk
		tst.b	last
		beq.s	.picture
		bsr	flip
		addq.l	#1,picture
		move.l	picture,d0
		cmp.l	r_pictures,d0
		blo.s	.picture
		bsr	gettime
		sub.l	t_start,d0
		move.l	d0,t_total

		; pictures for the checks, not timed
		tst.l	r_dump
		beq	.done
		movem.l	t_total,d0-d6
		movem.l	d0-d6,t_keep
		clr.l	picture
.dump		bsr	blank_screen
		move.l	picture,d0
		bsr	send_frame
.dumping	bsr	receive
		bsr	draw_chunk
		tst.b	last
		beq.s	.dumping
		bsr	save_picture
		move.l	r_dump,d0
		add.l	d0,picture
		move.l	picture,d0
		cmp.l	r_pictures,d0
		blo.s	.dump
		movem.l	t_keep,d0-d6
		movem.l	d0-d6,t_total
.done		rts

clear_times	clr.l	t_total
		clr.l	t_draw
		clr.l	t_wait
		clr.l	t_copy
		clr.l	t_words
		clr.l	t_pads
		clr.l	t_checked
		rts

hang		bra.s	hang
crash		clr.w	$e00000			; into the ROM
		rts

; -----------------------------------------------------------------------------
; The DMA's words against the same words over the host port, a picture at a
; time.  Nothing is drawn: a stream that arrives wrong is not run.
; -----------------------------------------------------------------------------
run_check	bsr	gettime
		move.l	d0,t_start
.picture	moveq	#3,d0			; the reference first
		bsr	dsp_route
		move.l	picture,d0
		bsr	send_frame
		lea	record+REC_BYTES,a3
.chunk		bsr	receive
		lea	chunk,a0
		bra.s	.next
.word		move.l	(a0)+,d0
		move.w	d0,(a3)+
.next		cmpa.l	chunk_end,a0
		blo.s	.word
		tst.b	last
		beq.s	.chunk

		moveq	#1,d0			; the same by DMA
		bsr	dsp_route
		lea	record,a0
		bsr	record_start
		move.l	picture,d0
		bsr	send_frame
		bsr	gettime
		move.l	d0,d3
.wait		btst	#0,HOST_ISR.w
		bne.s	.sent
		bsr	gettime
		sub.l	d3,d0
		cmp.l	#CHECK_WAIT,d0
		blt.s	.wait			; signed: the clock can step back
		bsr	record_pointer		; d1
		bsr	record_stop
		move.l	#-2,results+H_CHECK
		st	dsp_dead
		move.l	picture,results+H_CPICT
		bra	.keep
.sent		move.l	HOST_DATA.w,d0
		bsr	record_pointer		; d1: what is in RAM
		bsr	record_stop
		movea.l	d1,a2
		movec	cacr,d0
		bset	#11,d0
		movec	d0,cacr
		btst	#3,r_flags+3		; rehearsal: spoil a word
		beq.s	.compare
		cmpi.l	#3,picture
		bne.s	.compare
		addq.w	#1,record+200
.compare	lea	record,a0
		lea	record+REC_BYTES,a1
		; every word of the reference, in order; a $fffe that is not the
		; next of them is padding
.same		cmpa.l	a3,a1
		bhs.s	.equal
		cmpa.l	a2,a0
		bhs	.short
		move.w	(a0)+,d0
		cmp.w	(a1),d0
		bne.s	.other
		addq.l	#2,a1
		bra.s	.same
.other		cmp.w	#$fffe,d0
		bne	.differs
		addq.l	#1,t_pads
		bra.s	.same
.equal		move.l	a1,d0
		sub.l	#record+REC_BYTES,d0
		lsr.l	#1,d0
		add.l	d0,results+H_WORDS
		add.l	d0,t_words
		addq.l	#1,t_checked
		; a mark on the screen for every picture
		movea.l	screen,a0
		move.l	picture,d0
		lea	(a0,d0.l*2),a0
		adda.l	#120*512,a0
		move.w	#$ffff,(a0)
		move.w	#$ffff,4*512(a0)
		movea.l	screen,a0
		bsr	video_show
		addq.l	#1,picture
		move.l	picture,d0
		cmp.l	r_pictures,d0
		blo	.picture
		move.l	#1,results+H_CHECK
		bra	.time
.differs	moveq	#0,d1
		move.w	(a1),d1			; expected
		swap	d1
		move.w	d0,d1
		move.l	d1,results+H_CVALUES
.short		move.l	#-1,results+H_CHECK
		move.l	picture,results+H_CPICT
		move.l	a1,d0
		sub.l	#record+REC_BYTES,d0
		lsr.l	#1,d0
		move.l	d0,results+H_CWORD
		move.l	a2,d1
.keep		; what came and what should have: for the desk
		move.l	#DOG,dog
		move.l	a3,a6
		lea	name_faildma,a0
		lea	record,a1
		move.l	d1,d0
		sub.l	a1,d0
		bls.s	.nodma
		cmp.l	#REC_BYTES,d0
		bhi.s	.nodma
		bsr	save
.nodma		lea	name_failref,a0
		lea	record+REC_BYTES,a1
		move.l	a6,d0
		sub.l	a1,d0
		bsr	save
.time		bsr	gettime
		sub.l	t_start,d0
		move.l	d0,t_total
		rts

; d0 = transport
dsp_route	move.l	d0,d1
		moveq	#5,d0
		bsr	dsp_send
		move.l	d1,d0
		bra	dsp_send

blank_screen	movea.l	screen,a0
		move.w	#SCREEN_BYTES/4-1,d0
.blank		move.l	#$f81ff81f,(a0)+	; magenta: what stays is a hole
		dbra	d0,.blank
		rts

; -----------------------------------------------------------------------------
; The run with the spans coming by DMA.  The DSP works a picture ahead: while
; picture n is drawn from one buffer, the DMA records picture n+1 into the
; other.  The stream is read behind the DMA's write pointer, so a picture is
; drawn as it arrives.  The DSP says over the host port when a picture is out.
; Pictures for the checks (every r_dump-th) are saved on the way.
; -----------------------------------------------------------------------------
run_dma		clr.l	dma_sent
		clr.l	dma_done
		clr.l	dump_next
.picture	tst.l	r_dump
		beq.s	.plain
		move.l	picture,d0
		cmp.l	dump_next,d0
		bne.s	.plain
		bsr	blank_screen
.plain		move.w	#AHEAD_EACH,ahead_left
		bsr	near_look
		move.l	picture,d0
		bsr	dma_buffer
		move.l	a0,dma_base
		move.l	a0,dma_pos
		clr.b	eop
		clr.b	waiting
		cmpi.l	#2,r_kernel
		beq	.nothing

.more		bsr	dma_service
		bsr	dma_limit		; d1
		cmp.l	dma_pos,d1
		bhi.s	.new
		tst.b	waiting
		bne.s	.more
		bsr	shade_ahead		; better than waiting
		bne.s	.more
		bsr	gettime
		move.l	d0,wait_from
		st	waiting
		bra.s	.more
.new		tst.b	waiting
		beq.s	.draw
		clr.b	waiting
		move.l	d1,chunk_end
		bsr	gettime
		sub.l	wait_from,d0
		add.l	d0,t_wait
		move.l	chunk_end,d1
.draw		move.l	d1,chunk_end
		movea.l	dma_pos,a4
		bsr	draw_from
		move.l	a4,dma_pos
		tst.b	eop
		beq.s	.more
		move.l	dma_pos,d0
		sub.l	dma_base,d0
		lsr.l	#1,d0
		add.l	d0,t_words
		bra.s	.shown

		; nothing drawn: wait until the picture is in RAM
.nothing	bsr	gettime
		move.l	d0,wait_from
.idle		bsr	dma_service
		move.l	picture,d0
		cmp.l	dma_done,d0
		bhs.s	.idle
		bsr	gettime
		sub.l	wait_from,d0
		add.l	d0,t_wait

.shown		tst.l	r_dump
		beq.s	.flip
		move.l	picture,d0
		cmp.l	dump_next,d0
		bne.s	.flip
		bsr	save_picture
		move.l	r_dump,d0
		add.l	d0,dump_next
.flip		bsr	flip
.ahead		bsr	shade_ahead
		beq.s	.enough
		bsr	dma_service
		bra.s	.ahead
.enough		tst.b	paced
		beq.s	.next
		bsr	gettime
		move.l	picture,d1
		add.l	(steps,d1.l*4),d0
		move.l	d0,step_end
.step		bsr	gettime
		cmp.l	step_end,d0
		blt.s	.step
.next		addq.l	#1,picture
		move.l	picture,d0
		cmp.l	r_pictures,d0
		blo	.picture
		; the DSP's last word, then the channel off
.tail		bsr	dma_service
		move.l	dma_done,d0
		cmp.l	r_pictures,d0
		blo.s	.tail
		bsr	record_stop
		bsr	gettime
		sub.l	t_start,d0
		move.l	d0,t_total
		rts

; the DSP's word that a picture is out; the next picture to the DSP when it
; has nothing to do and that picture's buffer is free
dma_service	btst	#0,HOST_ISR.w
		beq.s	.free
		move.l	HOST_DATA.w,d0
		addq.l	#1,dma_done
.free		move.l	dma_sent,d0
		cmp.l	r_pictures,d0
		bhs.s	.done
		cmp.l	dma_done,d0		; it is still at one
		bne.s	.done
		move.l	picture,d1
		addq.l	#1,d1
		cmp.l	d1,d0			; the buffer is being drawn from
		bhi.s	.done
		bsr	dma_buffer
		bsr	record_start
		move.l	dma_sent,d0
		bsr	send_frame
		addq.l	#1,dma_sent
.done		rts

; a0 = the buffer of picture d0
dma_buffer	lea	record,a0
		btst	#0,d0
		beq.s	.first
		adda.l	#REC_BYTES,a0
.first		rts

; d1 = up to where the picture's stream may be read now
dma_limit	movec	cacr,d0			; the data cache does not see the DMA
		bset	#11,d0
		movec	d0,cacr
		move.l	dma_pos,d1		; nothing
		move.l	picture,d0
		cmp.l	dma_done,d0
		blo.s	.whole
		cmp.l	dma_sent,d0
		bhs.s	.done			; not started
		bsr.s	record_pointer
		and.w	#$fff0,d1
		sub.l	#MARGIN,d1
		bra.s	.slice
.whole		move.l	dma_base,d1
		add.l	#REC_BYTES,d1
.slice		move.l	dma_pos,d0
		add.l	#SLICE,d0
		cmp.l	d0,d1
		ble.s	.done
		move.l	d0,d1
.done		rts

; d1 = the record pointer, high byte first: a carry between the reads only
; ever gives less
record_pointer	moveq	#0,d1
		move.b	$ffff8909.w,d1
		swap	d1
		move.b	$ffff890b.w,d1
		lsl.w	#8,d1
		move.b	$ffff890d.w,d1
		rts

; record into the REC_BYTES at a0, once
record_start	move.b	SOUND_CONTROL.w,d0
		andi.b	#$8f,d0			; off, and no loop
		ori.b	#$80,d0			; the record channel's registers
		move.b	d0,SOUND_CONTROL.w
		move.l	a0,d1
		swap	d1
		move.b	d1,$ffff8903.w
		swap	d1
		move.w	d1,d2
		lsr.w	#8,d2
		move.b	d2,$ffff8905.w
		move.b	d1,$ffff8907.w
		add.l	#REC_BYTES,d1
		swap	d1
		move.b	d1,$ffff890f.w
		swap	d1
		move.w	d1,d2
		lsr.w	#8,d2
		move.b	d2,$ffff8911.w
		move.b	d1,$ffff8913.w
		ori.b	#$10,d0
		move.b	d0,SOUND_CONTROL.w
		rts

record_stop	move.b	SOUND_CONTROL.w,d0
		andi.b	#$8f,d0
		move.b	d0,SOUND_CONTROL.w
		rts

; The way for 256x200: the DSP's view is as high as y' = z', so less height at
; the same scale takes a smaller z', and x' with it: 200/240 of the matrix's
; first and last row.
scale_path	lea	path,a0
		lea	path_low,a1
		move.w	#PATH_BYTES/52-1,d2
.picture	moveq	#13-1,d1		; eye 12-10, rows 9-7 6-4 3-1, segment
.word		move.l	(a0)+,d0
		cmpi.w	#10,d1
		bhs.s	.same
		tst.w	d1
		beq.s	.same
		cmpi.w	#7,d1
		bhs.s	.scale
		cmpi.w	#4,d1
		bhs.s	.same
.scale		lsl.l	#8,d0			; 24 bits, signed
		asr.l	#8,d0
		muls.l	#5,d0
		divs.l	#6,d0
		and.l	#$ffffff,d0
.same		move.l	d0,(a1)+
		dbra	d1,.word
		dbra	d2,.picture
		rts

send_frame	; d0 = picture
		move.l	#DOG,dog		; a new picture: not stuck
		tst.b	lit
		beq.s	.still
		bsr.s	send_light
.still		mulu.w	#52,d0
		movea.l	r_path,a0
		adda.l	d0,a0
		moveq	#3,d0
		bsr	dsp_send
		moveq	#13-1,d1
.word		move.l	(a0)+,d0
		bsr	dsp_send
		dbra	d1,.word
		rts

; the faces whose light changes in picture d0, into the DSP's level
send_light	move.l	d0,-(sp)
		lea	lights,a0
		movem.l	(a0,d0.l*4),d1/a1	; from, to
		adda.l	a0,a1
		adda.l	d1,a0
		bra.s	.next
.face		moveq	#1,d0			; LOAD
		bsr.s	dsp_send
		moveq	#0,d0			; X
		bsr.s	dsp_send
		move.l	(a0)+,d0
		bsr.s	dsp_send
		moveq	#2,d0
		bsr.s	dsp_send
		move.l	(a0)+,d0
		bsr.s	dsp_send
		move.l	(a0)+,d0
		bsr.s	dsp_send
.next		cmpa.l	a1,a0
		blo.s	.face
		move.l	(sp)+,d0
		rts

dsp_send	SENDABLE
		move.l	d0,HOST_DATA.w
		rts

; a chunk from the DSP into RAM; x:last
receive		bsr	gettime
		move.l	d0,d5
		READABLE
		bsr	gettime
		move.l	d0,d6
		sub.l	d5,d0
		add.l	d0,t_wait
		move.l	HOST_DATA.w,d2
		bclr	#23,d2
		sne	last
		andi.l	#$7fffff,d2
		add.l	d2,t_words
		lea	chunk,a0
		lea	HOST_DATA.w,a1
		subq.w	#1,d2
		bmi.s	.end
		btst	#0,r_flags+3
		bne.s	.fast
.polled		READABLE
		move.l	(a1),(a0)+
		dbra	d2,.polled
		bra.s	.end
.fast		READABLE
.burst		move.l	(a1),(a0)+
		dbra	d2,.burst
.end		move.l	a0,chunk_end
		bsr	gettime
		sub.l	d6,d0
		add.l	d0,t_copy
		rts

draw_chunk	lea	chunk,a4
draw_from	bsr	gettime
		move.l	d0,-(sp)
		movea.l	r_shade,a1
		movea.l	r_draw,a0
		moveq	#0,d7
		jsr	(a0)
		bsr	gettime
		sub.l	(sp)+,d0
		add.l	d0,t_draw
		rts

; time in 1/38400 s: the 200 Hz count and Timer C's down counter
gettime		move.l	HZ200.w,d0
		moveq	#0,d1
		move.b	TCDR.w,d1
		cmp.l	HZ200.w,d0
		bne.s	gettime
		mulu.l	#192,d0
		add.l	#192,d0
		sub.l	d1,d0
		rts

draw_none	rts

; -----------------------------------------------------------------------------
; The drawing loops.  In: a1 = shade table, a4 = stream, d7 = 0.
; d0 = U swapped (fraction high, texel low), d1 = its step, d2 = U at the last
; 16-pixel boundary, d3 = V step, d4 = index, d5 = pixels left | loop count,
; d6 = light | texel, a0 = the middle of the texture's 64 KB (d4.w is signed,
; and the 64 rows repeat), a2 = screen, a3 = V 8.8, a5/a6 = light.
; gouraud: light every pixel; flat: light once every 16 pixels; a 2: doubled;
; a _w: the 16-bit stream that comes by DMA; a _p: that, and where the DSP says
; that every texel is two pixels wide or wider (U's lowest bit), one look-up
; writes two pixels.
;
; The instruction cache holds 256 bytes, and code goes by its address modulo
; 256.  So what a full piece of 16 pixels runs through, .piece to .turn, lies in
; one stretch no longer than that; the rest is before and after it.  (With the
; end-of-span code in the middle a picture took a tenth longer.)  The loop for
; pairs lies 256 bytes on from the loop for pixels, not from the head that both
; use: a wall drawn in pairs stays in the cache as well.
; -----------------------------------------------------------------------------
PIXEL_GOURAUD	macro
		move.w	a3,d4
		move.b	d0,d4
		move.w	a5,d6
		move.b	(a0,d4.w),d6
		move.w	(a1,d6.w*2),(a2)+
		adda.w	d3,a3
		adda.w	a6,a5
		add.l	d1,d0
		addx.w	d7,d0
		endm

PIXEL_FLAT	macro
		move.w	a3,d4
		move.b	d0,d4
		move.b	(a0,d4.w),d6
		move.w	(a1,d6.w*2),(a2)+
		adda.w	d3,a3
		add.l	d1,d0
		addx.w	d7,d0
		endm

; the same from the table of longs, which the pairs need
PIXEL_GOURAUDL	macro
		move.w	a3,d4
		move.b	d0,d4
		move.w	a5,d6
		move.b	(a0,d4.w),d6
		move.w	(a1,d6.w*4),(a2)+
		adda.w	d3,a3
		adda.w	a6,a5
		add.l	d1,d0
		addx.w	d7,d0
		endm

PIXEL_FLATL	macro
		move.w	a3,d4
		move.b	d0,d4
		move.b	(a0,d4.w),d6
		move.w	(a1,d6.w*4),(a2)+
		adda.w	d3,a3
		add.l	d1,d0
		addx.w	d7,d0
		endm

; two pixels of one texel; the steps of U and V are two pixels' here
PAIR_GOURAUD	macro
		move.w	a3,d4
		move.b	d0,d4
		move.w	a5,d6
		move.b	(a0,d4.w),d6
		move.l	(a1,d6.w*4),(a2)+
		adda.w	d3,a3
		lea	(a5,a6.w*2),a5
		add.l	d1,d0
		addx.w	d7,d0
		endm

PAIR_FLAT	macro
		move.w	a3,d4
		move.b	d0,d4
		move.b	(a0,d4.w),d6
		move.l	(a1,d6.w*4),(a2)+
		adda.w	d3,a3
		add.l	d1,d0
		addx.w	d7,d0
		endm

PIXEL_GOURAUD2	macro
		move.w	a3,d4
		move.b	d0,d4
		move.w	a5,d6
		move.b	(a0,d4.w),d6
		move.l	(a1,d6.w*4),d4
		move.l	d4,(a2)+
		move.l	d4,508(a2)
		adda.w	d3,a3
		adda.w	a6,a5
		add.l	d1,d0
		addx.w	d7,d0
		endm

PIXEL_FLAT2	macro
		move.w	a3,d4
		move.b	d0,d4
		move.b	(a0,d4.w),d6
		move.l	(a1,d6.w*4),d4
		move.l	d4,(a2)+
		move.l	d4,508(a2)
		adda.w	d3,a3
		add.l	d1,d0
		addx.w	d7,d0
		endm

NOTHING		macro
		endm
LIGHT16_SPAN	macro				; a6: the light's step for 16 pixels
		move.w	d0,d4
		lsl.w	#4,d4
		movea.w	d4,a6
		endm
LIGHT16_PIECE	macro
		move.w	a5,d6
		adda.w	a6,a5
		endm

; name, pixel, span, piece, 1 = the DMA's words, pixels a loop (8 or 4: what
; fits the cache), 1 = pairs, pair
KERNEL		macro
\1		movea.l	cur_texture,a0
		bra.s	.item\@
	ifeq	\5
.tex\@		swap	d0			; number * 65536
		clr.w	d0
		andi.l	#$7fffffff,d0
		movea.l	d0,a0
		adda.l	#textures+32768,a0
		move.l	a0,cur_texture
.item\@		cmpa.l	chunk_end,a4
		bhs	.done\@
		move.l	(a4)+,d0
		btst	#23,d0
		bne.s	.tex\@
		movea.l	screen,a2
		adda.l	d0,a2
		move.l	(a4)+,d5		; pixels
		move.l	(a4)+,d0
		movea.w	d0,a5			; light
		move.l	(a4)+,d0
		movea.w	d0,a6
		\3
		move.l	(a4)+,d2		; U
		move.l	d2,d0
		swap	d0
		move.l	(a4)+,d1
		movea.w	d1,a3			; V
	else
.command\@	cmp.w	#$fffe,d0
		beq.s	.pad\@			; padding
		bhi.s	.end\@			; $ffff: the picture's end
		and.w	#$7f,d0			; $f000 | texture
		swap	d0
		movea.l	d0,a0
		adda.l	#textures+32768,a0
		move.l	a0,cur_texture
.item\@		cmpa.l	chunk_end,a4
		bhs.s	.done\@
		moveq	#0,d0
		move.w	(a4)+,d0
		cmp.w	#$f000,d0
		bhs.s	.command\@
		movea.l	screen,a2
		add.l	d0,d0			; pixels to bytes
		adda.l	d0,a2
		moveq	#0,d5
		move.w	(a4)+,d5		; pixels
		movea.w	(a4)+,a5		; light
		movea.w	(a4)+,a6
	ifne	\9
		move.w	a6,d0
		\3
	endc
		moveq	#0,d0
		move.w	(a4)+,d2		; U 8.8
		move.w	d2,d0
		lsl.l	#8,d0
		swap	d0
		movea.w	(a4)+,a3		; V
	endc
		bra.s	.piece\@
	ifne	\5
.pad\@		addq.l	#1,t_pads
		bra.s	.item\@
.end\@		st	eop
	endc
.done\@		rts

.skip\@		dc.w	0,1*(.two\@-.loop\@),2*(.two\@-.loop\@),3*(.two\@-.loop\@)
	ifeq	\6-8
		dc.w	4*(.two\@-.loop\@),5*(.two\@-.loop\@),6*(.two\@-.loop\@),7*(.two\@-.loop\@)
	endc
.last\@		subq.w	#1,d5
		ext.l	d5			; none left after this
		move.w	d5,d4
		lsr.w	#1+\6/4,d5		; by 8 or 4
		and.w	#\6-1,d4
		eor.w	#\6-1,d4
		add.w	d4,d4
		move.w	.skip\@(pc,d4.w),d4
		jmp	.loop\@(pc,d4.w)

		cnop	0,16
.piece\@	\4
	ifeq	\5
		move.l	(a4)+,d1		; U 16 pixels on
		move.l	d1,d4
		sub.l	d2,d4
		move.l	d1,d2
		lsl.l	#8,d4			; 24 bit difference / 16
		asr.l	#8,d4
		asr.l	#4,d4
		move.l	d4,d1
		swap	d1
		move.l	(a4)+,d3		; V 16 pixels on
		sub.w	a3,d3
	else
		move.w	(a4)+,d4		; U 16 pixels on
		move.w	d4,d1
		sub.w	d2,d1
		move.w	d4,d2
		ext.l	d1
		move.w	(a4)+,d3		; V 16 pixels on
		sub.w	a3,d3
	ifne	\7
		lsr.w	#1,d4
		bcs.w	.pairs\@
	endc
.pixels\@	lsl.l	#4,d1			; 8.8 difference / 16, as 8.16
		swap	d1
	endc
		asr.w	#4,d3
		cmp.w	#16,d5
		ble.s	.last\@
		sub.w	#16,d5
		swap	d5
		move.w	#16/\6-1,d5
.loop\@		\2
.two\@		\2
	rept	\6-2
		\2
	endr
		dbra	d5,.loop\@
		swap	d5
		tst.w	d5
		bne	.piece\@
.turn\@		bra	.item\@
		assert	(.turn\@-.piece\@)<=256,"\1 does not fit the instruction cache"

	ifne	\7
		ds.b	256+(.pixels\@-.piece\@)-(*-.piece\@)
.pairs\@	lsl.l	#5,d1			; steps of two pixels
		swap	d1
		asr.w	#3,d3
		cmp.w	#16,d5
		ble.s	.lastp\@
		sub.w	#16,d5
		swap	d5
		move.w	#1,d5
		bra.s	.loopp\@
.skipp\@	dc.w	0,1*(.twop\@-.loopp\@),2*(.twop\@-.loopp\@),3*(.twop\@-.loopp\@)
.lastp\@	lsr.w	#1,d5			; pairs, and perhaps a pixel
		bcc.s	.even\@
		swap	d5
		move.w	#-1,d5
		swap	d5
		bra.s	.go\@
.even\@		ext.l	d5
.go\@		subq.w	#1,d5
		bmi	.one\@
		move.w	d5,d4
		lsr.w	#2,d5
		and.w	#3,d4
		eor.w	#3,d4
		add.w	d4,d4
		move.w	.skipp\@(pc,d4.w),d4
		jmp	.loopp\@(pc,d4.w)
.loopp\@	\8
.twop\@		\8
		\8
		\8
		dbra	d5,.loopp\@
		swap	d5
		tst.w	d5
		bgt	.piece\@
.turnp\@	beq	.item\@
		assert	(.turnp\@-.pairs\@)+(.pixels\@-.piece\@)<=256,"\1 pairs do not fit the instruction cache"
.one\@		\2				; the odd pixel at the end
		bra	.item\@
	endc
		endm

		cnop	0,16
		KERNEL	draw_gouraud,PIXEL_GOURAUD,NOTHING,NOTHING,0,8,0,NOTHING,0
		cnop	0,16
		KERNEL	draw_flat,PIXEL_FLAT,LIGHT16_SPAN,LIGHT16_PIECE,0,8,0,NOTHING,1
		cnop	0,16
		KERNEL	draw_gouraud2,PIXEL_GOURAUD2,NOTHING,NOTHING,0,4,0,NOTHING,0
		cnop	0,16
		KERNEL	draw_flat2,PIXEL_FLAT2,LIGHT16_SPAN,LIGHT16_PIECE,0,4,0,NOTHING,1
		cnop	0,16
		KERNEL	draw_gouraud_w,PIXEL_GOURAUD,NOTHING,NOTHING,1,8,0,NOTHING,0
		cnop	0,16
		KERNEL	draw_flat_w,PIXEL_FLAT,LIGHT16_SPAN,LIGHT16_PIECE,1,8,0,NOTHING,1
		cnop	0,16
		KERNEL	draw_gouraud2_w,PIXEL_GOURAUD2,NOTHING,NOTHING,1,4,0,NOTHING,0
		cnop	0,16
		KERNEL	draw_flat2_w,PIXEL_FLAT2,LIGHT16_SPAN,LIGHT16_PIECE,1,4,0,NOTHING,1
		cnop	0,16
		KERNEL	draw_gouraud_p,PIXEL_GOURAUDL,NOTHING,NOTHING,1,8,1,PAIR_GOURAUD,0
		cnop	0,16
		KERNEL	draw_flat_p,PIXEL_FLATL,LIGHT16_SPAN,LIGHT16_PIECE,1,8,1,PAIR_FLAT,1

; -----------------------------------------------------------------------------
; Drawing from textures that are stored already shaded: transport 5 (dsp.asm).
; A texel costs one look-up instead of two.  The stream is a chain of commands:
; each ends by reading the next one's word, the distance from c_base to jump.
;
; d0 = U's fraction | V 8.8, d1 = their steps, d2 = U's texel, d3 = its step (the
; DSP allows for what V's addition carries into U), d4 = index, d5 = loops, d6 =
; two pixels, d7 = $3f3f, a0 = tile, a1 = tile_table, a2 = screen, a3 = c_base,
; a4 = stream, a5 = chunk_end, a6 = the screen's middle.
;
; A tile is 64 rows of 64 colours, the rows 512 bytes apart: the index is V's
; texel and U's as they stand, and four tiles lie side by side.  Inside one copy
; of the texture that is all.  A piece that goes over an edge has both texels cut
; to six bits at every pixel (c_masked).
;
; For each kind of piece 1 to 15 pixels have an entry each, 32 bytes apart, that
; jumps into the loop.  Behind them is the head for 16 pixels, and right before
; it (TILE_FIRST) what a piece from another tile goes through.  The heads and
; loops for pixels and for pairs and c_span share the 256 bytes of instruction
; cache; c_masked, one piece in six, has to push some of it out.
; -----------------------------------------------------------------------------
NEXT		macro
		move.w	(a4)+,d4
		jmp	(a3,d4.w)
		endm

INDEX		macro
		move.w	d0,d4
		move.b	d2,d4
		endm

STEP		macro
		add.l	d1,d0
		addx.w	d3,d2
		endm

T_ONE		macro
		INDEX
		move.w	(a0,d4.w*2),(a2)+
		STEP
		endm

T_TWO		macro				; one long costs less than two words
		INDEX
		move.w	(a0,d4.w*2),d6
		STEP
		swap	d6
		INDEX
		move.w	(a0,d4.w*2),d6
		STEP
		move.l	d6,(a2)+
		endm

M_ONE		macro
		INDEX
		and.w	d7,d4
		move.w	(a0,d4.w*2),(a2)+
		STEP
		endm

M_TWO		macro
		INDEX
		and.w	d7,d4
		move.w	(a0,d4.w*2),d6
		STEP
		swap	d6
		INDEX
		and.w	d7,d4
		move.w	(a0,d4.w*2),d6
		STEP
		move.l	d6,(a2)+
		endm

T_PAIR		macro				; one texel, two pixels
		INDEX
		move.w	(a0,d4.w*2),d4
		move.w	d4,(a2)+
		STEP
		move.w	d4,(a2)+
		endm

D_ONE		macro				; one texel, 2x2 pixels
		INDEX
		move.w	(a0,d4.w*2),d4
		move.w	d4,d6
		swap	d4
		move.w	d6,d4
		move.l	d4,(a2)+
		STEP
		move.l	d4,508(a2)
		endm

DM_ONE		macro
		INDEX
		and.w	d7,d4
		move.w	(a0,d4.w*2),d4
		move.w	d4,d6
		swap	d4
		move.w	d6,d4
		move.l	d4,(a2)+
		STEP
		move.l	d4,508(a2)
		endm

STEPS		macro
		move.l	(a4)+,d1
		move.w	(a4)+,d3
		endm

; Base, head, loop, where to go when the tile is not there; ends at the head
TILE_FIRST	macro
		ds.b	\1+512-10-*
\2_tile		move.w	(a4)+,d4
		move.l	(a1,d4.w*4),d4
		beq.s	\2_none
		movea.l	d4,a0
		endm
NO_TILE		macro				; in the free bytes of entry 14
	ifeq	T_N-14
\1_none		bsr	make_tile
		bra.s	\1_tile
	endc
		endm

; Entries for a loop of four times two pixels: base, name, macro for one pixel,
; bytes of two
ENTRIES_TWO	macro
T_N		set	0
		rept	15
T_N		set	T_N+1
		ds.b	\1+T_N*32-*
	ifeq	T_N-1
		STEPS
		\3
		NEXT
	else
		moveq	#(T_N/2-1)/4,d5
		STEPS
	ifne	T_N&1
		\3
	endc
	ifeq	T_N-15
		bra.s	\2_loop+((4-((T_N/2)&3))&3)*\4
	else
		bra.w	\2_loop+((4-((T_N/2)&3))&3)*\4
	endc
	endc
		NO_TILE	\2
		endr
		TILE_FIRST	\1,\2
		endm

; Entries for a loop of eight times one: base, name, bytes of one
ENTRIES_ONE	macro
T_N		set	0
		rept	15
T_N		set	T_N+1
		ds.b	\1+T_N*32-*
		moveq	#(T_N-1)/8,d5
		STEPS
		bra.w	\2_loop+((8-(T_N&7))&7)*\3
		NO_TILE	\2
		endr
		TILE_FIRST	\1,\2
		endm

draw_tiles	lea	c_base,a3
		lea	tile_table,a1
		movea.l	chunk_end,a5
		movea.l	screen,a6
		adda.l	#61440,a6
		movea.l	cur_tile,a0
		move.w	#$3f3f,d7
		NEXT

c_end		st	eop
		move.l	a0,cur_tile
		rts
c_wait		subq.l	#2,a4			; it has not all arrived
		move.l	a0,cur_tile
		rts
c_pad		addq.l	#1,t_pads
		cmpa.l	a5,a4
		blo.s	.on
		move.l	a0,cur_tile
		rts
.on		NEXT

		cnop	0,256
c_base
c_pixels	ENTRIES_TWO	c_pixels,px,T_ONE,28
px_head		moveq	#1,d5
		STEPS
px_loop		rept	4
		T_TWO
		endr
		dbra	d5,px_loop
		NEXT
px_end
		ds.b	10			; pair_tile: 512 bytes on from px_end
c_pairs
T_N		set	0
		rept	15
T_N		set	T_N+1
		ds.b	c_pairs+T_N*32-*
	ifeq	T_N&1
		moveq	#(T_N/2-1)/4,d5
		STEPS
		bra.w	pair_loop+((4-((T_N/2)&3))&3)*16
	else
		STEPS				; the last pixel is a single one
		bra.w	pair_odd+(7-T_N/2)*16
	endc
		NO_TILE	pair
		endr
		TILE_FIRST	c_pairs,pair
		moveq	#1,d5
		STEPS
pair_loop	rept	4
		T_PAIR
		endr
		dbra	d5,pair_loop
		NEXT

c_span		cmpa.l	a5,a4
		bhs.s	c_wait2
		movea.w	(a4)+,a2
		lea	(a6,a2.w*2),a2
c_uv		move.l	(a4)+,d0
		move.w	(a4)+,d2
		NEXT
		assert	((pair_tile-px_end)&255)==0,"c_pairs has to follow c_pixels in the cache"
		assert	(px_end-px_tile)+(*-pair_tile)<=256,"pixels, pairs and c_span do not fit the instruction cache"
c_tile		move.w	(a4)+,d4
		move.l	(a1,d4.w*4),d4
		beq.s	c_none
		movea.l	d4,a0
		NEXT
c_none		bsr	make_tile
		bra.s	c_tile
c_wait2		bra	c_wait

pair_odd	rept	7
		T_PAIR
		endr
		INDEX
		move.w	(a0,d4.w*2),(a2)+
		NEXT

		cnop	0,256
		ds.b	128
c_masked	ENTRIES_TWO	c_masked,mask,M_ONE,32
		moveq	#1,d5
		STEPS
mask_loop	rept	4
		M_TWO
		endr
		dbra	d5,mask_loop
		NEXT

; every pixel 2x2
		cnop	0,256
c2_pixels	ENTRIES_ONE	c2_pixels,px2,24
		moveq	#1,d5
		STEPS
px2_loop	rept	8
		D_ONE
		endr
		dbra	d5,px2_loop
		NEXT
c2_span		cmpa.l	a5,a4
		bhs.s	c_wait3
		movea.w	(a4)+,a2
		lea	(a6,a2.w*2),a2
c2_uv		move.l	(a4)+,d0
		move.w	(a4)+,d2
		NEXT
		assert	(*-px2_tile)<=256,"the doubled pixels do not fit the instruction cache"
c_wait3		bra	c_wait

		cnop	0,256
c2_masked	ENTRIES_ONE	c2_masked,mask2,26
		moveq	#1,d5
		STEPS
mask2_loop	rept	8
		DM_ONE
		endr
		dbra	d5,mask2_loop
		NEXT
		assert	(*-mask2_tile)<=256,"the doubled wrapped pixels do not fit the instruction cache"

; The tile whose number has just been read is not there: make it.  a4 goes back
; to that number
make_tile	movem.l	d0-d3/a0-a3,-(sp)
		moveq	#0,d3
		move.w	-(a4),d3
		bsr.s	shade_tile
		movem.l	(sp)+,d0-d3/a0-a3
		rts

; Make tile d3 (texture * 64 | light) in place of the oldest; shading ahead, of
; the oldest that no near cell has, and never of the one the stream is at
shade_tile	bsr	gettime
		sub.l	d0,t_copy
		subq.w	#1,ahead_left
		addq.l	#1,t_checked
		lea	tile_table,a1
		lea	tile_near,a2
		move.w	near_mark,(a2,d3.l*2)	; in view, if not near: keep it a while
		move.l	next_slot,d1
		tst.b	r_ahead
		beq.s	.here
		lea	slot_owner,a3
		move.w	#TILES-1,d2
.look		move.w	(a3,d1.l*2),d0
		bmi.s	.here			; free
		move.l	(a1,d0.w),a0
		cmpa.l	cur_tile,a0
		beq.s	.on
		tst.w	d2			; all are near: then the oldest
		bmi.s	.here
		lsr.w	#1,d0
		move.w	(a2,d0.w),d0
		cmp.w	near_mark,d0
		bne.s	.here
.on		subq.w	#1,d2
		addq.l	#1,d1
		cmp.l	#TILES,d1
		blo.s	.look
		moveq	#0,d1
		bra.s	.look
.here		move.l	d1,d0
		addq.l	#1,d0
		cmp.l	#TILES,d0
		blo.s	.slot
		moveq	#0,d0
.slot		move.l	d0,next_slot
		lea	slot_owner,a2
		lea	(a2,d1.l*2),a2
		move.w	(a2),d0
		bmi.s	.free
		clr.l	(a1,d0.w)
.free		move.w	d3,d0
		lsl.w	#2,d0
		move.w	d0,(a2)
		lea	textures,a0
		move.l	d1,d2
		lsr.l	#2,d1			; four to 32 KB
		lsl.l	#8,d1
		lsl.l	#7,d1
		adda.l	d1,a0
		and.w	#3,d2
		lsl.w	#7,d2
		adda.w	d2,a0
		move.l	a0,(a1,d0.w)
		move.l	d3,d0
		lsr.w	#6,d0
		lsl.l	#8,d0
		lsl.l	#6,d0
		lea	textures+TEX_BYTES-TEXFILE_BYTES,a2
		adda.l	d0,a2
		and.w	#63,d3
		lsl.w	#8,d3
		add.w	d3,d3
		lea	shade,a1
		adda.w	d3,a1
		moveq	#64-1,d2
		moveq	#0,d0
.row		moveq	#8-1,d1
.texels		rept	8
		move.b	(a2)+,d0
		move.w	(a1,d0.w*2),(a0)+
		endr
		dbra	d1,.texels
		lea	192(a2),a2
		lea	512-128(a0),a0
		dbra	d2,.row
		bsr	gettime
		add.l	d0,t_copy
		rts

; -----------------------------------------------------------------------------
; Shading ahead.  A face's light lies between that of its corners, so a cell's
; faces say which tiles it can ever need.  Whenever the camera is in another
; cell, a walk through the portals marks the tiles of the nearest cells, up to
; NEAR of them, and lists those that are not there.  AHEAD_EACH a picture are
; made then, nearest cells first, less what the picture itself had to make; if
; the DSP lets the 68030 wait, in that time.
; -----------------------------------------------------------------------------
; the level as the 68030 needs it, from LEVEL.DSP's first block: for each cell
; its portals' cells, -1, its faces' tiles, -1.  (dsp.asm names the records.)
cells_build	lea	level+12,a5		; the words for X from $100 on
		move.l	(a5),d7
		and.l	#$ffff,d7
		sub.l	#$100,d7		; the first cell's record follows the
		lea	cell_lists,a0		; table: so many cells
		lea	cell_data,a1
		movea.l	a5,a4
		cmp.l	#CELLS,d7
		bhi	.full
.cell		move.l	a1,(a0)+
		move.l	(a4),d0
		and.l	#$ffff,d0
		lea	-$100*4(a5,d0.l*4),a2
		movea.l	a2,a3
		move.w	(a4),d6			; records
		bra.s	.nextportal
.portals	move.l	(a2),d0
		btst	#1,d0
		beq.s	.face
		lsr.l	#8,d0
		move.w	d0,(a1)+
		lea	3*4(a2),a2
		bra.s	.nextportal
.face		lea	9*4(a2),a2
.nextportal	dbra	d6,.portals
		move.w	#-1,(a1)+
		move.w	(a4),d6
		addq.l	#4,a4
		bra.s	.nextface
.faces		move.l	(a3),d0
		btst	#1,d0
		beq.s	.lights
		lea	3*4(a3),a3
		bra.s	.nextface
.lights		lsr.l	#8,d0
		lsl.w	#6,d0			; texture * 64
		move.l	7*4(a3),d1		; the light at two corners, 1/64 rows
		move.l	8*4(a3),d3		; and at two more
		lea	9*4(a3),a3
		move.l	d1,d2
		move.l	d3,d4
		lsr.l	#8,d2
		lsr.l	#4,d2
		lsr.l	#8,d4
		lsr.l	#4,d4
		and.w	#$fff,d1
		and.w	#$fff,d3
		cmp.w	d1,d2
		bhs.s	.sorted
		exg	d1,d2
.sorted		cmp.w	d3,d4
		bhs.s	.sorted2
		exg	d3,d4
.sorted2	cmp.w	d1,d3
		bhs.s	.least
		move.w	d3,d1
.least		cmp.w	d2,d4
		bls.s	.most
		move.w	d4,d2
.most		lsr.w	#6,d1			; from this row
		lsr.w	#6,d2			; to this
.tile		move.w	d0,d3
		or.w	d1,d3
		move.w	d3,(a1)+
		addq.w	#1,d1
		cmp.w	d2,d1
		bls.s	.tile
		cmpa.l	#cell_data+CELL_WORDS*2-1024,a1
		bhs.s	.full
.nextface	dbra	d6,.faces
		move.w	#-1,(a1)+
		subq.l	#1,d7
		bne	.cell
		rts
.full		lea	t_cells,a0
		bra	fail

; the camera of this picture: if its cell is another, look what is near
near_look	tst.b	r_ahead
		beq.s	.same
		move.l	picture,d0
		mulu.w	#52,d0
		movea.l	r_path,a0
		move.l	48(a0,d0.l),d0
		cmp.l	near_cell,d0
		bne.s	.walk
.same		rts
.walk		move.l	d0,near_cell
		bsr	gettime
		sub.l	d0,t_copy
		move.l	near_cell,d0
		addq.w	#1,near_mark		; (after 65,536 cells an old mark may
		move.w	near_mark,d7		; pass for this one: a tile less ahead)
		lea	cell_seen,a3
		lea	cell_queue,a0
		movea.l	a0,a1
		move.w	d0,(a1)+
		move.w	d7,(a3,d0.w*2)
		lea	near_list,a2
		move.l	a2,near_next
		lea	tile_near,a4
		lea	tile_table,a5
		lea	cell_lists,a6
		move.w	#NEAR-1,d6
.cell		cmpa.l	a1,a0
		bhs.s	.done
		move.w	(a0)+,d0
		move.l	(a6,d0.w*4),d1
		exg	d1,a6
.portal		move.w	(a6)+,d0
		bmi.s	.tile
		cmp.w	(a3,d0.w*2),d7
		beq.s	.portal
		move.w	d7,(a3,d0.w*2)
		move.w	d0,(a1)+
		bra.s	.portal
.tile		move.w	(a6)+,d0
		bmi.s	.nextcell
		cmp.w	(a4,d0.w*2),d7
		beq.s	.tile
		move.w	d7,(a4,d0.w*2)
		tst.l	(a5,d0.w*4)
		bne.s	.there
		move.w	d0,(a2)+
.there		dbra	d6,.tile
		bra.s	.done
.nextcell	movea.l	d1,a6
		bra.s	.cell
.done		move.l	a2,near_end
		bsr	gettime
		add.l	d0,t_copy
		rts

; d3 = the next tile to make ahead; zero flag: there is none
near_tile	movea.l	near_next,a0
		moveq	#0,d3
.look		cmpa.l	near_end,a0
		bhs.s	.none
		move.w	(a0)+,d3
		tst.l	(tile_table,d3.l*4)	; made since, for a picture
		bne.s	.look
		move.l	a0,near_next
		moveq	#1,d0
		rts
.none		move.l	a0,near_next
		moveq	#0,d0
		rts

; make one, if this picture may; zero flag: none made
shade_ahead	tst.b	r_ahead
		beq.s	.none
		tst.w	ahead_left
		ble.s	.none
		bsr.s	near_tile
		beq.s	.none
		bsr	shade_tile
		moveq	#1,d0
		rts
.none		moveq	#0,d0
		rts

; none there yet
tiles_open	bsr	gather_textures
		lea	tile_table,a0
		move.w	#128*64-1,d0
.table		clr.l	(a0)+
		dbra	d0,.table
		lea	slot_owner,a0
		move.w	#TILES-1,d0
.slots		move.w	#-1,(a0)+
		dbra	d0,.slots
		clr.l	next_slot
		clr.l	cur_tile		; the first picture's stream names one
		move.l	#-1,near_cell
		move.l	#near_list,near_next
		move.l	#near_list,near_end
		rts

; -----------------------------------------------------------------------------
; 256 x 240, 16-bit colour, wide pixels.  The register values are F030TREX's
; (TREX/ps1/ps1_demo.s, video_open): RGB/TV 50 Hz, VGA 60 Hz lines doubled.
video_open	move.w	#-1,-(sp)		; VsetMode: only ask
		move.w	#88,-(sp)
		trap	#14
		addq.l	#4,sp
		move.w	d0,old_mode
		move.w	#2,-(sp)		; Physbase
		trap	#14
		addq.l	#2,sp
		move.l	d0,old_screen
		move.b	$ffff8260.w,old_shift
		move.w	$ffff8266.w,old_spshift
		move.w	$ffff820a.w,old_sync
		move.l	$ffff820e.w,old_width
		move.l	$ffff8264.w,old_scroll
		movem.l	$ffff8282.w,d0-d2
		movem.l	d0-d2,old_htiming
		movem.l	$ffff82a2.w,d0-d2
		movem.l	d0-d2,old_vtiming
		move.l	$ffff82c0.w,old_control
		move.l	$ffff9800.w,old_border

		move.w	#37,-(sp)		; Vsync
		trap	#14
		addq.l	#2,sp
		clr.l	$ffff9800.w		; black border
		move.l	#screen_b,d0
		bsr	video_base
		cmpi.w	#2,monitor
		beq.s	.vga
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
.vga		move.l	#$00fc00a9,$ffff8282.w
		move.l	#$002502f3,$ffff8286.w
		move.l	#$00a800c0,$ffff828a.w
		move.l	#$041903ff,$ffff82a2.w
		move.l	#$003f003f,$ffff82a6.w
		move.l	#$03ff0415,$ffff82aa.w
		move.w	#$200,$ffff820a.w
		move.w	#$182,$ffff82c0.w
		moveq	#5,d0
.common		clr.w	$ffff8266.w
		move.w	#$100,$ffff8266.w
		move.w	d0,$ffff82c2.w
		move.w	#256,$ffff8210.w
		clr.w	$ffff820e.w
		rts

video_close	move.l	old_border,$ffff9800.w
		movem.l	old_htiming,d0-d2
		movem.l	d0-d2,$ffff8282.w
		movem.l	old_vtiming,d0-d2
		movem.l	d0-d2,$ffff82a2.w
		move.l	old_control,$ffff82c0.w
		move.l	old_scroll,$ffff8264.w
		move.l	old_width,$ffff820e.w
		clr.w	$ffff8266.w
		move.w	old_spshift,$ffff8266.w
		; writing the ST shift mode puts the Videl into ST compatibility:
		; only a desktop that was in it gets that
		btst	#7,old_mode+1
		beq.s	.falcon
		move.b	old_shift,$ffff8260.w
.falcon		move.w	old_sync,$ffff820a.w
		move.l	old_screen,d0
		bra.s	video_base
video_show	move.l	a0,d0
video_base					; d0 = address; the low byte goes last
		swap	d0
		move.b	d0,$ffff8201.w
		swap	d0
		move.w	d0,d1
		lsr.w	#8,d1
		move.b	d1,$ffff8203.w
		move.b	d0,$ffff820d.w
		rts

; Show the picture just drawn.  The Videl takes a new address at the next
; frame only, so the one it replaces stays on the screen for a while yet: the
; next picture goes into the third buffer, which has been off the screen for
; a picture's time.  (Two buffers flickered: a frame of half a picture each.)
flip		bsr	gettime
		sub.l	t_start,d0
		movea.l	picture,a0
		move.l	d0,(pic_times,a0.l*4)
		move.l	r_pictures,d0
		add.l	d0,a0			; right behind the times
		move.l	t_checked,(pic_times,a0.l*4)
		move.l	screen,d0
		move.l	spare,screen
		move.l	shown,spare
		move.l	d0,shown
		bra	video_base

; every texture from 16 KB to 64 KB, in place: the file lies at the end
tile_textures	tas	repeated
		bne.s	.there
		move.l	#DOG,dog
		lea	textures+TEX_BYTES-TEXFILE_BYTES,a0
		lea	textures,a1
		moveq	#128-1,d2
.texture	moveq	#4-1,d1
.copy		movea.l	a0,a2
		move.w	#16384/4-1,d0
.long		move.l	(a2)+,(a1)+
		dbra	d0,.long
		dbra	d1,.copy
		lea	16384(a0),a0
		dbra	d2,.texture
.there		rts

; back to TEX.BIN at the end, last texture first
gather_textures	tst.b	repeated
		beq.s	.there
		sf	repeated
		move.l	#DOG,dog
		lea	textures+TEX_BYTES-65536,a0
		lea	textures+TEX_BYTES-16384,a1
		moveq	#128-1,d2
.texture	movea.l	a0,a2
		movea.l	a1,a3
		move.w	#16384/4-1,d0
.long		move.l	(a2)+,(a3)+
		dbra	d0,.long
		suba.l	#65536,a0
		lea	-16384(a1),a1
		dbra	d2,.texture
.there		rts

dsp_boot	move.w	#104,-(sp)		; Dsp_Lock
		trap	#14
		addq.l	#2,sp
		lea	t_dsp,a0
		tst.w	d0
		bne	fail
		pea	dsp_y_free
		pea	dsp_x_free
		move.w	#106,-(sp)		; Dsp_Available
		trap	#14
		lea	10(sp),sp
		move.l	dsp_y_free,-(sp)
		move.l	dsp_x_free,-(sp)
		move.w	#107,-(sp)		; Dsp_Reserve
		trap	#14
		lea	10(sp),sp
		move.w	#113,-(sp)		; Dsp_RequestUniqueAbility
		trap	#14
		addq.l	#2,sp
		move.w	d0,d3
		move.l	#dsp_buffer+$ffff,d0
		andi.l	#$ffff0000,d0
		move.l	d0,-(sp)
		move.w	d3,-(sp)
		pea	name_lod
		move.w	#108,-(sp)		; Dsp_LoadProg
		trap	#14
		lea	12(sp),sp
		lea	t_load,a0
		tst.w	d0
		bne	fail
		rts

level_upload	clr.b	dsp_dead
		pea	.ping(pc)
		move.w	#38,-(sp)		; Supexec
		trap	#14
		addq.l	#6,sp
		lea	t_dead,a0
		tst.b	dsp_dead
		bne	fail
		rts
.ping		moveq	#4,d0
		bsr	dsp_send
		move.l	HZ200.w,d1
		add.l	#2*200,d1
.answer		btst	#0,HOST_ISR.w
		bne.s	.there
		cmp.l	HZ200.w,d1
		bhi.s	.answer
		bra.s	.dead
.there		move.l	HOST_DATA.w,d0
		andi.l	#$ffffff,d0
		cmpi.l	#$445343,d0
		bne.s	.dead
		lea	level,a0
.block		move.l	(a0)+,d2		; space, or -1
		bmi.s	.loaded
		moveq	#1,d0
		bsr	dsp_send
		move.l	d2,d0
		bsr	dsp_send
		move.l	(a0)+,d0		; address
		bsr	dsp_send
		move.l	(a0)+,d2		; words
		move.l	d2,d0
		bsr	dsp_send
.word		move.l	(a0)+,d0
		bsr	dsp_send
		subq.l	#1,d2
		bne.s	.word
		bra.s	.block
.loaded		rts
.dead		st	dsp_dead
		rts

; a0 = what is wrong.  Only before the screen is touched.
fail		move.l	a0,-(sp)
		pea	t_fail
		move.w	#9,-(sp)		; Cconws
		trap	#1
		addq.l	#6,sp
		move.w	#9,-(sp)		; the string is on the stack
		trap	#1
		addq.l	#6,sp
		bsr	wait_key
		move.w	#1,-(sp)
		move.w	#$4c,-(sp)
		trap	#1

wait_key	move.w	#7,-(sp)		; Crawcin
		trap	#1
		addq.l	#2,sp
		rts

; -----------------------------------------------------------------------------
; a0 = name, a1 = buffer, d0 = its size
load		movem.l	d0/a1,-(sp)
		clr.w	-(sp)
		move.l	a0,-(sp)
		move.w	#$3d,-(sp)		; Fopen
		trap	#1
		addq.l	#8,sp
		movem.l	(sp)+,d1/a1
		tst.l	d0
		bmi.s	.missing
		move.w	d0,d3
		move.l	a0,-(sp)
		move.l	a1,-(sp)
		move.l	d1,-(sp)
		move.w	d3,-(sp)
		move.w	#$3f,-(sp)		; Fread
		trap	#1
		lea	12(sp),sp
		movea.l	(sp)+,a0
		tst.l	d0
		ble.s	.missing
		move.w	d3,-(sp)
		move.w	#$3e,-(sp)		; Fclose
		trap	#1
		addq.l	#4,sp
		rts
.missing	bra	fail			; a0: the name

; load, for a file that need not be there: ne if it is
load_any	movem.l	d0/a0-a1,-(sp)
		clr.w	-(sp)
		move.l	a0,-(sp)
		move.w	#$3d,-(sp)		; Fopen
		trap	#1
		addq.l	#8,sp
		tst.l	d0
		bmi.s	.none
		move.w	d0,-(sp)
		move.w	#$3e,-(sp)
		trap	#1
		addq.l	#4,sp
		movem.l	(sp)+,d0/a0-a1
		bsr	load
		moveq	#1,d0
		rts
.none		lea	12(sp),sp
		moveq	#0,d0
		rts

; a0 = name, a1 = data, d0 = bytes.  The runs go on if the disk does not
; take it.
save		movem.l	d0/a1,-(sp)
		clr.w	-(sp)
		move.l	a0,-(sp)
		move.w	#$3c,-(sp)		; Fcreate
		trap	#1
		addq.l	#8,sp
		movem.l	(sp)+,d1/a1
		tst.l	d0
		bmi.s	.failed
		move.w	d0,d3
		move.l	a1,-(sp)
		move.l	d1,-(sp)
		move.w	d3,-(sp)
		move.w	#$40,-(sp)		; Fwrite
		trap	#1
		lea	12(sp),sp
		move.w	d3,-(sp)
		move.w	#$3e,-(sp)
		trap	#1
		addq.l	#4,sp
.failed		rts

; the picture just drawn -> Prr_nnn.RAW
save_picture	move.l	run_number,d0
		lea	name_picture+1,a0
		moveq	#2-1,d1
		bsr.s	decimal
		move.l	picture,d0
		lea	name_picture+4,a0
		moveq	#3-1,d1
		bsr.s	decimal
		lea	name_picture,a0
		movea.l	screen,a1
		move.l	#SCREEN_BYTES,d0
		bra.s	save

; when each picture was done, in ticks from the start
save_times	cmpi.l	#3,r_kernel
		bhs.s	.none
		move.l	run_number,d0
		lea	name_times+1,a0
		moveq	#2-1,d1
		bsr.s	decimal
		lea	name_times,a0
		lea	t_ready,a1		; and pic_times behind it
		move.l	r_pictures,d0
		add.l	d0,d0
		addq.l	#1,d0
		lsl.l	#2,d0
		bra.w	save
.none		rts

; d0 as d1+1 digits at a0
decimal		lea	1(a0,d1.w),a0
.digit		divul.l	#10,d2:d0
		add.b	#'0',d2
		move.b	d2,-(a0)
		dbra	d1,.digit
		rts

; -----------------------------------------------------------------------------
; The results: RESULT.BIN as it stands, RESULT.TXT from it.
; -----------------------------------------------------------------------------
results_init	lea	results,a0
		move.w	#(H_SIZE+RUNS*R_SIZE)/4-1,d0
.zero		clr.l	(a0)+
		dbra	d0,.zero
		move.l	#'DBN2',results+H_MAGIC
		move.l	config,results+H_PLANNED
		move.w	monitor,results+H_MONITOR+2
		move.l	config,d7		; what each run is
		lea	config+4,a0
		lea	results+H_SIZE,a1
.run		movem.l	(a0),d0-d3
		movem.l	d0-d3,(a1)
		lea	20(a0),a0
		lea	R_SIZE(a1),a1
		subq.l	#1,d7
		bne.s	.run
		rts

; supervisor mode: the TOS version and the cookies that matter here
machine_info	movea.l	$4f2.w,a0		; the OS header
		move.w	2(a0),results+H_TOS+2
		move.l	$5a0.w,d0		; the cookie jar
		beq.s	.done
		movea.l	d0,a0
.cookie		move.l	(a0)+,d0
		beq.s	.done
		move.l	(a0)+,d1
		cmp.l	#'_MCH',d0
		bne.s	.snd
		move.l	d1,results+H_MCH
.snd		cmp.l	#'_SND',d0
		bne.s	.cookie
		move.l	d1,results+H_SND
		bra.s	.cookie
.done		rts

report		movem.l	d0-d7/a0-a6,-(sp)
		lea	name_result,a0
		lea	results,a1
		move.l	config,d0
		mulu.w	#R_SIZE,d0
		add.l	#H_SIZE,d0
		bsr	save
		bsr	make_text
		lea	name_text,a0
		lea	text_buf,a1
		move.l	text_len,d0
		bsr	save
		movem.l	(sp)+,d0-d7/a0-a6
		rts

PUT		macro				; a string
		lea	\1,a0
		bsr	puts
		endm
NUM		macro				; value, decimals, width
		move.l	\1,d0
		moveq	#\2,d1
		moveq	#\3,d2
		bsr	putnum
		endm
HEX		macro				; value, digits
		move.l	\1,d0
		moveq	#\2,d2
		bsr	puthex
		endm

make_text	lea	text_buf,a6
		PUT	t_title
		move.l	results+H_MONITOR,d0
		moveq	#4,d1
		lea	t_monitors,a0
		bsr	putfield
		PUT	t_tos
		HEX	results+H_TOS,4
		PUT	t_mch
		HEX	results+H_MCH,8
		PUT	t_snd
		HEX	results+H_SND,8
		PUT	t_newline
		; how it ended
		move.l	results+H_STATE,d0
		beq.s	.going
		cmp.l	#1,d0
		beq	.finished
		cmp.l	#2,d0
		beq.s	.stuck
		PUT	t_exception
		moveq	#0,d0
		move.b	results+H_CRASH,d0
		NUM	d0,0,0
		PUT	t_at
		HEX	results+H_CRASH,6
		PUT	t_address
		HEX	results+H_FAULT,8
		PUT	t_in_run
		bra.s	.number
.going		PUT	t_running
		bra.s	.number
.stuck		PUT	t_stuck
.number		NUM	results+H_CURRENT,0,0
		PUT	t_newline
		bra.s	.claim
.finished	PUT	t_finished
.claim		move.l	results+H_CLAIM,d0
		beq.s	.checked
		cmp.l	#1,d0
		beq.s	.checked
		cmp.l	#2,d0
		beq.s	.claiming
		PUT	t_unclaimed
		move.l	results+H_CLAIM,d0
		neg.l	d0
		NUM	d0,0,0
		PUT	t_newline
		bra.s	.checked
.claiming	PUT	t_claiming
.checked	move.l	results+H_CHECK,d0
		beq	.table
		cmp.l	#1,d0
		bne.s	.failed
		PUT	t_passed
		move.l	results+H_WORDS,d0
		NUM	d0,0,0
		PUT	t_newline
		bra	.table
.failed		cmp.l	#-2,d0
		bne.s	.differs
		PUT	t_silent
		NUM	results+H_CPICT,0,0
		PUT	t_newline
		bra.s	.table
.differs	PUT	t_failed
		NUM	results+H_CPICT,0,0
		PUT	t_word
		NUM	results+H_CWORD,0,0
		tst.l	results+H_CVALUES
		bne.s	.values
		PUT	t_ends
		bra.s	.table
.values		PUT	t_expected
		move.l	results+H_CVALUES,d0
		clr.w	d0
		swap	d0
		moveq	#4,d2
		bsr	puthex
		PUT	t_got
		HEX	results+H_CVALUES,4
		PUT	t_newline
.table		PUT	t_head
		moveq	#0,d7			; the run
		lea	results+H_SIZE,a5
.run		cmp.l	results+H_PLANNED,d7
		bhs	.end
		move.l	d7,d0
		addq.l	#1,d0
		NUM	d0,0,2
		move.b	#' ',(a6)+
		move.l	(a5),d0			; mode
		moveq	#8,d1
		lea	t_modes,a0
		bsr	putfield
		move.l	4(a5),d0		; kernel
		moveq	#6,d1
		lea	t_kernels,a0
		bsr	putfield
		moveq	#2,d0			; DMA
		btst	#2,11(a5)
		beq.s	.port
		moveq	#0,d1
		btst	#5,11(a5)
		beq.s	.unshaded
		moveq	#2,d1			; from shaded textures
.unshaded	add.l	d1,d0
		btst	#4,11(a5)
		beq.s	.route
		addq.l	#1,d0			; drawn in pairs
		bra.s	.route
.port		moveq	#0,d0			; port
		btst	#0,11(a5)
		bne.s	.route
		moveq	#1,d0			; polled
.route		moveq	#6,d1
		lea	t_routes,a0
		bsr	putfield
		move.l	R_STATUS(a5),d0
		cmp.l	#1,d0
		beq.s	.done
		cmp.l	#3,d0
		bne.s	.other
		tst.l	results+H_STATE
		bne.s	.other
		moveq	#4,d0			; under way
.other		moveq	#14,d1
		lea	t_status,a0
		bsr	putfield
		bra	.line
.done		cmpi.l	#3,4(a5)
		bne.s	.times
		moveq	#5,d0			; the check: passed
		tst.l	results+H_CHECK
		bpl.s	.other
		moveq	#6,d0
		bra.s	.other
.times		move.l	R_TIMES(a5),d6		; total
		beq.s	.line
		move.l	12(a5),d0		; pictures
		mulu.l	#3840000,d0
		divu.l	d6,d0
		NUM	d0,2,7
		move.l	d6,d0
		mulu.l	#25,d0
		divu.l	#96,d0
		divu.l	12(a5),d0
		NUM	d0,1,8
.line		PUT	t_newline
		lea	R_SIZE(a5),a5
		addq.l	#1,d7
		bra	.run
.end		move.l	a6,d0
		sub.l	#text_buf,d0
		move.l	d0,text_len
		clr.b	(a6)			; for Cconws
		rts

puts		move.b	(a0)+,d0
		beq.s	.end
		move.b	d0,(a6)+
		bra.s	puts
.end		rts

; entry d0 of the d1 bytes wide ones at a0
putfield	mulu.w	d1,d0
		adda.l	d0,a0
		subq.w	#1,d1
.char		move.b	(a0)+,(a6)+
		dbra	d1,.char
		rts

; d0 unsigned, d1 digits after the point, right-aligned in d2 columns
putnum		movem.l	d0-d5/a0,-(sp)
		lea	number_end,a0		; built from the right
		moveq	#0,d4			; characters
		moveq	#0,d5			; digits
.digit		divul.l	#10,d3:d0
		add.b	#'0',d3
		move.b	d3,-(a0)
		addq.w	#1,d4
		addq.w	#1,d5
		cmp.w	d1,d5
		bne.s	.more
		move.b	#'.',-(a0)
		addq.w	#1,d4
.more		tst.l	d0
		bne.s	.digit
		cmp.w	d1,d5
		bls.s	.digit			; a digit before the point
		sub.w	d4,d2
		ble.s	.copy
		subq.w	#1,d2
.pad		move.b	#' ',(a6)+
		dbra	d2,.pad
.copy		subq.w	#1,d4
.char		move.b	(a0)+,(a6)+
		dbra	d4,.char
		movem.l	(sp)+,d0-d5/a0
		rts

; the low d2 hex digits of d0
puthex		movem.l	d1-d3,-(sp)
		subq.w	#1,d2
.digit		move.w	d2,d3
		lsl.w	#2,d3
		move.l	d0,d1
		lsr.l	d3,d1
		and.w	#15,d1
		move.b	t_hex(pc,d1.w),(a6)+
		dbra	d2,.digit
		movem.l	(sp)+,d1-d3
		rts
t_hex		dc.b	'0123456789ABCDEF'

; -----------------------------------------------------------------------------
; A machine that stops: the 200 Hz timer counts dog down, send_frame sets it
; again.  At zero, and on the errors below, the program goes to its end.  Only
; its own code is left that way, never a call into TOS.
; -----------------------------------------------------------------------------
hooks_on	move.w	sr,-(sp)
		ori.w	#$700,sr
		lea	hooked,a0
		lea	old_timerc,a1
.next		movea.l	(a0)+,a2
		move.l	(a2),(a1)+
		move.l	(a0)+,(a2)
		tst.l	(a0)
		bne.s	.next
		move.w	(sp)+,sr
		rts

hooks_off	move.w	sr,-(sp)
		ori.w	#$700,sr
		lea	hooked,a0
		lea	old_timerc,a1
.next		movea.l	(a0)+,a2
		addq.l	#4,a0
		move.l	(a1)+,(a2)
		tst.l	(a0)
		bne.s	.next
		move.w	(sp)+,sr
		rts

watch		tst.l	dog
		beq.s	.chain
		subq.l	#1,dog
		bne.s	.chain
		cmpi.l	#start,2(sp)
		blo.s	.later
		cmpi.l	#text_end,2(sp)
		bhs.s	.later
		move.l	#stuck,2(sp)		; where the interrupt returns to
		bra.s	.chain
.later		addq.l	#1,dog
.chain		move.l	old_timerc,-(sp)
		rts

CATCH		macro				; name, vector
catch_\1	cmpi.l	#start,2(sp)
		blo.s	.chain\@
		cmpi.l	#text_end,2(sp)
		bhs.s	.chain\@
		moveq	#\2,d0
		bra	crashed
.chain\@	move.l	old_\1,-(sp)
		rts
		endm

		CATCH	bus,2
		CATCH	address,3
		CATCH	illegal,4
		CATCH	divide,5
		CATCH	linef,11

crashed		swap	d0
		lsl.l	#8,d0
		move.l	2(sp),d1
		sub.l	#start,d1
		or.l	d1,d0
		move.l	d0,results+H_CRASH	; vector, offset
		move.l	16(sp),results+H_FAULT	; a bus error's address
		lea	stack_top,sp
		move.w	#$2300,sr
		move.l	#3,results+H_STATE
		bra	finish
text_end

		data

; cx8 hw8 cy8 hh8 ky kx base width height near transport; near: 1 unit * 0.75,
; at 256x200 * 0.625, as the camera's z (see scale_path)
setups		dc.l	128*256-128,128*256,120*256-128,120*256,512,2,0,256,240,768,0
		dc.l	64*256-128,64*256,60*256-128,60*256,1024,4,0,128,120,768,0
		dc.l	128*256-128,128*256,100*256-128,100*256,512,2,0,256,200,640,0
		; by DMA: ky and kx in pixels
		dc.l	128*256-128,128*256,120*256-128,120*256,256,1,0,256,240,768,1
		dc.l	64*256-128,64*256,60*256-128,60*256,512,2,0,128,120,768,1
		dc.l	128*256-128,128*256,100*256-128,100*256,256,1,0,256,200,640,1
		; for shaded tiles: offsets from the screen's middle
		dc.l	128*256-128,128*256,120*256-128,120*256,256,1,-30720,256,240,768,5
		dc.l	64*256-128,64*256,60*256-128,60*256,512,2,-30720,128,120,768,5
		dc.l	128*256-128,128*256,100*256-128,100*256,256,1,-30720,256,200,640,5

; dsp.asm's TCONST: constants, then the limit for pairs, then the commands as
; distances from c_base, eight bits up as the DSP sends them
COMMAND		macro
		dc.l	((\1-c_base)&$ffff)<<8
		endm
tile_setup	dc.l	1,2,16,$40,$80,$ff,$100,$400,$1000,$4000,$8000,$20ff,$40000
		dc.l	$7ffff,$f80000,$ffff00,$ffffe0,$fffffe
		dc.l	512<<8,(512-10)<<8
tile_coarse	dc.l	$10000
tile_commands	COMMAND	c_span
		COMMAND	c_uv
		COMMAND	c_tile
		COMMAND	c_pixels
		COMMAND	c_masked
		COMMAND	c_pairs
		COMMAND	c_pad
		COMMAND	c_end
tile_setup_end
; every pixel 2x2
tile_commands2	COMMAND	c2_span
		COMMAND	c2_uv
		COMMAND	c_tile
		COMMAND	c2_pixels
		COMMAND	c2_masked
		dc.l	0
		COMMAND	c_pad
		COMMAND	c_end

; by transport, mode, kernel
kernels		dc.l	draw_gouraud,draw_flat,draw_none
		dc.l	draw_gouraud2,draw_flat2,draw_none
		dc.l	draw_gouraud,draw_flat,draw_none
		dc.l	draw_gouraud_w,draw_flat_w,draw_none
		dc.l	draw_gouraud2_w,draw_flat2_w,draw_none
		dc.l	draw_gouraud_w,draw_flat_w,draw_none

kernels_p	dc.l	draw_gouraud_p,draw_flat_p	; in pairs

name_config	dc.b	'CONFIG.BIN',0
name_text	dc.b	'RESULT.TXT',0
name_faildma	dc.b	'FAILDMA.RAW',0
name_failref	dc.b	'FAILREF.RAW',0
name_level	dc.b	'LEVEL.DSP',0
name_tex	dc.b	'TEX.BIN',0
name_shade	dc.b	'SHADE.BIN',0
name_path	dc.b	'PATH.BIN',0
name_light	dc.b	'LIGHT.BIN',0
name_steps	dc.b	'STEPS.BIN',0
name_result	dc.b	'RESULT.BIN',0
name_lod	dc.b	'DSP.LOD',0
name_times	dc.b	'T00.BIN',0
name_picture	dc.b	'P00_000.RAW',0
t_fail		dc.b	'benchmark: ',0
t_mono		dc.b	'needs a colour monitor or VGA',13,10,0
t_cells		dc.b	'LEVEL.DSP has too many cells or lights',13,10,0
t_dead		dc.b	'the DSP does not answer',13,10,0
t_dsp		dc.b	'the DSP is in use (Dsp_Lock)',13,10,0
t_load		dc.b	'DSP.LOD is missing or does not load',13,10,0
		even

t_title		dc.b	'DESCENT fly-through benchmark 2',13,10,0
t_monitors	dc.b	'monoRGB VGA TV  '
t_tos		dc.b	', TOS ',0
t_mch		dc.b	', _MCH ',0
t_snd		dc.b	13,10,'_SND ',0
t_newline	dc.b	13,10,0
t_running	dc.b	'running run ',0
t_finished	dc.b	'finished',13,10,0
t_stuck		dc.b	'STOPPED: nothing happened in run ',0
t_exception	dc.b	'STOPPED: exception ',0
t_at		dc.b	' at +',0
t_address	dc.b	13,10,'address ',0
t_in_run	dc.b	' in run ',0
t_unclaimed	dc.b	'sound DMA not claimed, stage ',0
t_claiming	dc.b	'claiming the sound DMA did not return',13,10,0
t_passed	dc.b	'DMA check passed, words: ',0
t_silent	dc.b	'DMA check FAILED: no answer, picture ',0
t_failed	dc.b	'DMA check FAILED: picture ',0
t_word		dc.b	', word ',0
t_ends		dc.b	13,10,'the stream ends there',13,10,0
t_expected	dc.b	13,10,'expected ',0
t_got		dc.b	', got ',0
t_head		dc.b	13,10,'run size    light spans     fps  ms/pic',13,10,0
t_modes		dc.b	'256x240 128x120 256x200 '
t_kernels	dc.b	'pixel 16 px none  check hang  crash '
t_routes	dc.b	'port  poll  DMA   pairs tiles tilep '
t_status	dc.b	'  not run     ','              ','  skipped     ','  stopped here'
		dc.b	'  running     ','  passed      ','  FAILED      '
		even
; vector, handler; the old ones go to old_timerc and on, in this order
hooked		dc.l	$114,watch,$8,catch_bus,$c,catch_address
		dc.l	$10,catch_illegal,$14,catch_divide,$2c,catch_linef,0

		bss

old_ssp		ds.l	1
old_cacr	ds.l	1
old_screen	ds.l	1
old_width	ds.l	1
old_scroll	ds.l	1
old_control	ds.l	1
old_border	ds.l	1
old_htiming	ds.l	3
old_vtiming	ds.l	3
old_spshift	ds.w	1
old_sync	ds.w	1
monitor		ds.w	1
old_mode	ds.w	1
old_shift	ds.b	1
		even
dsp_x_free	ds.l	1
dsp_y_free	ds.l	1
screen		ds.l	1
cur_texture	ds.l	1
shown		ds.l	1
spare		ds.l	1
chunk_end	ds.l	1
r_mode		ds.l	1
r_path		ds.l	1
r_kernel	ds.l	1
r_flags		ds.l	1
r_pictures	ds.l	1
r_dump		ds.l	1
r_draw		ds.l	1
r_shade		ds.l	1
run_number	ds.l	1
picture		ds.l	1
t_start		ds.l	1
t_total		ds.l	1		; these five stay together
t_draw		ds.l	1
t_wait		ds.l	1
t_copy		ds.l	1
t_words		ds.l	1
t_pads		ds.l	1
t_checked	ds.l	1
t_keep		ds.l	7
r_dma		ds.l	1
cur_tile	ds.l	1
next_slot	ds.l	1
near_cell	ds.l	1		; the walk began here
near_next	ds.l	1		; its list: from here
near_end	ds.l	1		; to here
near_mark	ds.w	1		; what it marked cells and tiles with
ahead_left	ds.w	1		; tiles this picture may still make ahead
dma_sent	ds.l	1		; pictures the DSP was given
dma_done	ds.l	1		; pictures it has sent
dma_base	ds.l	1
dma_pos		ds.l	1
dump_next	ds.l	1
wait_from	ds.l	1
cur_config	ds.l	1
cur_record	ds.l	1
dog		ds.l	1		; 200 Hz left; 0: off
text_len	ds.l	1
old_timerc	ds.l	1
old_bus		ds.l	1
old_address	ds.l	1
old_illegal	ds.l	1
old_divide	ds.l	1
old_linef	ds.l	1
last		ds.b	1
eop		ds.b	1
waiting		ds.b	1
claimed		ds.b	1
dsp_dead	ds.b	1
r_tiles		ds.b	1
r_ahead		ds.b	1
lit		ds.b	1		; there is a LIGHT.BIN
paced		ds.b	1		; and a STEPS.BIN
repeated	ds.b	1		; the textures lie four times over
		even
config		ds.l	1+RUNS*5
results		ds.b	H_SIZE+RUNS*R_SIZE
text_buf	ds.b	4096
number		ds.b	16
number_end
		ds.b	4096
stack_top	ds.l	1
chunk		ds.b	CHUNK_BYTES
		cnop	0,4
tile_table	ds.l	128*64		; by texture, light: the tile, or 0
slot_owner	ds.w	TILES		; its place there * 4, or -1
tile_near	ds.w	128*64		; by texture, light: near_mark, if near
near_list	ds.w	NEAR
cell_seen	ds.w	CELLS
cell_queue	ds.w	CELLS
cell_lists	ds.l	CELLS
cell_data	ds.w	CELL_WORDS
record		ds.b	2*REC_BYTES
shade		ds.w	SHADE_WORDS
shade2		ds.l	SHADE_WORDS
level		ds.b	LEVEL_BYTES
t_ready		ds.l	1		; shading ahead before the start
pic_times	ds.l	PATH_BYTES/52*2
steps		ds.l	PATH_BYTES/52
step_end	ds.l	1
path		ds.b	PATH_BYTES
path_low	ds.b	PATH_BYTES
lights		ds.b	LIGHT_BYTES
dsp_buffer	ds.b	65536*2
		cnop	0,4
screen_a	ds.b	SCREEN_BYTES
screen_b	ds.b	SCREEN_BYTES
screen_c	ds.b	SCREEN_BYTES
textures	ds.b	TEX_BYTES
