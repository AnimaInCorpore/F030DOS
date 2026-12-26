; The high-detail terrain with the DSP, for a stock Falcon030 (TERRAIN_DSP=1,
; the default of the 68030 build without OPL2 music; empty in every other).
;
; It draws exactly what render_clear and render_terrain_ring (render.s) draw,
; and hands the objects the same archived horizons. The DSP kernel is
; src/dsp/terrain.asm, which says how the work is split. The proof and the
; figures are in docs/DSP-EXECUTION-PLAN.md, "2026-12-25: the terrain on the
; DSP" and the two sections of 2026-12-26.
;
; Two things are done only where they are needed. The sky and the ground base
; are painted after the terrain, where it leaves them in sight. The archive, 250
; rows of 192 bytes, stays in the DSP, and terrain_dsp_rows fetches the rows
; that this frame's objects can read (object_want_rows).
;
; A view that the row shear moves is drawn with it: the DSP has each row's final
; address, and the rows in which each column is in sight (render_view_shift).
;
; render_terrain_ring stays the reference and the fallback. It draws the frame
; whenever this module says so: at low detail, with a depth table other than
; HIGH.DTL's 250 rings, without a DSP, without 2 MB of free memory, and from
; the moment the DSP stops answering.
;
; Port accesses. A read always waits for RXDF, with one exception: the second
; word of a span is in the port before the 68030 has used the first. The cells
; are written without testing TXDE. The kernel takes a cell with a two-word
; fast interrupt, under a microsecond even behind its longest instruction. Two
; writes are at least five 16 MHz bus cycles apart, and the port holds two words.
;
; The file links late (tools/build-run.sh): its code would push the 16-bit
; branches between the older modules out of range.

        include "inc/comanche.s"
        include "inc/cpu.s"
        include "inc/gemdos.s"
        include "dsp/proto.inc"
        include "inc/colbase.s"

        ifne TERRAIN_DSP

        global  render_terrain_dsp, terrain_dsp_maps, terrain_dsp_tables
        global  terrain_dsp_watch, terrain_dsp_shutdown
        global  terrain_dsp_state, terrain_dsp_why
        global  terrain_dsp_rows, terrain_dsp_want
        xref    render_clear, render_terrain_ring
        xref    view_angle, sky_paint, sky_status, sky_enabled, sky_rgb
        xref    render_target, margin_left, margin_right, render_page_anchor
        xref    render_view_rows, view_rows, view_cols, view_moved, view_steady
        xref    view_sheared
        xref    original_height_map, original_colour_map, player_altitude
        xref    flight_palette, backdrop_dy, terrain_lowres, ring_silhouette
        xref    ring_steps, ring_a_table, ring_b_table, ring_page_table
        xref    dtl_file, flt_x, flt_y, view_sin, view_cos, frame_count

HSTAT   = $ffffa202                     ; bit 0 RXDF, bit 1 TXDE
HDATA   = $ffffa204                     ; 24 bits as a longword
HWORD   = $ffffa206                     ; the low 16 of them

TD_RINGS        = TERRAIN_DSP_RINGS     ; the kernel's RINGS
TD_BOOT_WORDS   = 512
TD_ABILITY      = $1234                 ; Dsp_ExecBoot: any number of our own
TD_HELLO        = $544452               ; the kernel's HELLO
TD_BLOCKS       = 128*128
TD_MAP_ROW      = 1024*2                ; the packed map's step from X to X+1
TD_VBLS         = 150                   ; no frame of the DSP's takes 2 seconds
TD_TOS_WORDS    = 512                   ; tosmem.asm's WORDS
TD_TOS_TRIES    = 500000                ; polls of the host port, about a second
; where the kernel keeps what td_const names: its PAL, S1 and S2
TD_PAL          = $0400
TD_ROW_TABLE    = $0500
TD_S1           = $0df0
TD_S2           = $0f80

; terrain_dsp_state
TD_UNTRIED      = 0
TD_OPEN         = 1
TD_OFF          = -1                    ; the 68030 draws from here on
; terrain_dsp_why, once it is off
TD_NO_DSP       = 1                     ; no DSP, or another program holds it
TD_NO_MEMORY    = 2
TD_NO_KERNEL    = 3                     ; it did not answer the boot
TD_LOST         = 4                     ; it stopped answering in a frame

        text

; Draw the terrain and the backdrop around it, if the DSP can. Out: d0.w = 0
; when they are drawn, 1 when render_clear and render_terrain_ring have to draw
; them. Clobbers d1.
; DOS: flat 0000D950-0000F317, the 192-column marcher.
; DOS symbol: inside loc_0000D94C
; Record: analysis/functions/falcon-attract.md#terrain-renderer
; Port: render_terrain_ring's work shared with the DSP, then td_backdrop.
; Preserved: every pixel that the row shear leaves in sight.
; Difference: a view that the shear moves is drawn with it (view_sheared). Only the archive's last row, and rows the DSP has no room
;   for, are in ring_silhouette on return; terrain_dsp_rows fetches others.
; Kind: adapted - DSP accelerator.
; Status: byte-identical to the CPU's and the original's; no hardware run yet.
render_terrain_dsp
        clr.w   td_rows_due
        moveq   #1,d0
        tst.w   terrain_dsp_state
        ble.s   .cpu
        tst.w   td_rings_ok
        beq.s   .cpu
        tst.w   terrain_lowres
        bne.s   .cpu
        moveq   #0,d0
        tst.w   view_moved
        beq.s   .rows
        move.w  view_steady,d0                  ; else draw with the shear
.rows
        jsr     render_view_rows
        movem.l d2-d7/a0-a6,-(sp)
        move.l  sp,td_stack
        move.w  #TD_VBLS,td_busy                ; arms terrain_dsp_watch
        tst.w   td_loaded
        bne.s   .loaded
        bsr     td_load
        tst.w   d0
        bne.s   .no_kernel
.loaded
        bsr     td_frame
        bsr     td_march
        clr.w   td_busy
        bsr     td_backdrop
        move.w  #1,td_rows_due
        moveq   #0,d0
        movem.l (sp)+,d2-d7/a0-a6
.cpu
        rts
.no_kernel
        moveq   #TD_NO_KERNEL,d0
        bra.s   td_give_up

; terrain_dsp_watch resumes here, with whatever the DSP left half painted.
td_lost
        move.l  td_stack,sp
        moveq   #TD_LOST,d0
td_give_up
        clr.w   td_busy
        move.w  d0,terrain_dsp_why
        move.w  #TD_OFF,terrain_dsp_state
        moveq   #1,d0
        movem.l (sp)+,d2-d7/a0-a6
        rts

; The rows of the horizon archive marked in terrain_dsp_want, a byte per ring,
; into ring_silhouette. Once a frame, before anything is drawn over the
; terrain: if the DSP stops answering here, the 68030 draws the frame again.
; Does nothing when the 68030 has drawn it anyway. Keeps every register.
; Kind: N/A - platform replacement (the archive is in the DSP's memory).
terrain_dsp_rows
        tst.w   td_rows_due
        beq.s   .out
        clr.w   td_rows_due
        movem.l d0-d1,-(sp)
        bsr.s   .fetch
        tst.w   d0
        beq.s   .there
        moveq   #0,d0
        jsr     render_view_rows
        bsr.s   .camera                         ; the objects may have moved it
        jsr     render_clear
        jsr     render_terrain_ring
        bsr.s   .camera
.there
        movem.l (sp)+,d0-d1
.out
        rts

; Out: d0.w = 0, or 1 from td_lost.
.fetch
        movem.l d2-d7/a0-a6,-(sp)
        move.l  sp,td_stack
        move.w  #TD_VBLS,td_busy
        bsr     td_ask
        clr.w   td_busy
        moveq   #0,d0
        movem.l (sp)+,d2-d7/a0-a6
        rts

; Exchange the camera with the one the frame was drawn from.
.camera
        movem.l d0-d1/a0-a2,-(sp)
        lea     td_camera,a0
        lea     td_camera_at,a1
        moveq   #TD_CAMERA-1,d1
.exchange
        movea.l (a1)+,a2
        move.l  (a2),d0
        move.l  (a0),(a2)
        move.l  d0,(a0)+
        dbra    d1,.exchange
        move.b  player_altitude,d0
        move.b  (a0),player_altitude
        move.b  d0,(a0)
        movem.l (sp)+,d0-d1/a0-a2
        rts

; Called by the VBL handler. If the DSP has kept render_terrain_dsp waiting for
; TD_VBLS frames, resume that routine at td_lost instead of in its wait loop.
; Only an interrupt out of this module's own loops may be redirected: elsewhere
; (TOS, another handler) the interrupted code has to finish first.
; In: the exception frame 4 bytes up the stack. Keeps every register.
; Kind: N/A - platform replacement (a guard against a DSP that hangs).
terrain_dsp_watch
        tst.w   td_busy
        beq.s   .out
        subq.w  #1,td_busy
        bne.s   .out
        move.w  #1,td_busy                      ; ask again at the next VBL
        cmpi.l  #td_waits,4+2(sp)
        bcs.s   .out
        cmpi.l  #td_waits_end,4+2(sp)
        bcc.s   .out
        move.l  #td_lost,4+2(sp)
.out
        rts

; Give the DSP back to TOS, with the memory TOS had there. The 68030's memory
; goes with the process. Interrupts have to be on: Dsp_ExecBoot waits for TOS's
; 200 Hz timer, for ever when it stands still.
; Kind: N/A - platform replacement.
terrain_dsp_shutdown
        clr.w   td_rows_due
        tst.w   td_locked
        beq.s   .out
        clr.w   td_locked
        movem.l d0-d3/a0-a2,-(sp)
        tst.w   td_tos_kept
        beq.s   .unlock
        clr.w   td_tos_kept
        moveq   #1,d3
        bsr.s   td_tos_memory
.unlock
        move.w  #105,-(sp)                      ; Dsp_Unlock
        trap    #14
        addq.l  #2,sp
        movem.l (sp)+,d0-d3/a0-a2
.out
        rts

; TOS's part of the DSP memory, which the kernel overwrites: see
; src/dsp/tosmem.asm. The waits count, since the VBL handler is gone at the end.
; In: d3.w = 0 keeps it in td_tos, 1 puts it back.
; Out: d0.w = 0, or -1 when the DSP does not answer. Clobbers d1-d2/a0-a2.
; Kind: N/A - platform replacement.
td_tos_memory
        move.w  #TD_ABILITY,-(sp)
        move.l  #TD_BOOT_WORDS,-(sp)
        pea     td_tosmem
        move.w  #110,-(sp)                      ; Dsp_ExecBoot
        trap    #14
        lea     12(sp),sp
        lea     HDATA,a0
        lea     HSTAT,a2
        lea     td_tos,a1
        move.w  #TD_TOS_WORDS-1,d2
.take
        move.l  #TD_TOS_TRIES,d1
.full
        btst    #0,(a2)                         ; RXDF
        bne.s   .word
        subq.l  #1,d1
        bne.s   .full
.silent
        moveq   #-1,d0
        rts
.word
        move.l  (a0),d0
        tst.w   d3
        bne.s   .taken
        move.l  d0,(a1)+
.taken
        dbra    d2,.take
        tst.w   d3
        beq.s   .done
        move.w  #TD_TOS_WORDS-1,d2
.put
        move.l  #TD_TOS_TRIES,d1
.empty
        btst    #2,(a2)                         ; TRDY: the DSP has the last one
        bne.s   .ready
        subq.l  #1,d1
        bne.s   .empty
        bra.s   .silent
.ready
        move.l  (a1)+,(a0)
        dbra    d2,.put
        move.l  #TD_TOS_TRIES,d1
.last
        btst    #2,(a2)
        bne.s   .done
        subq.l  #1,d1
        bne.s   .last
        bra.s   .silent
.done
        moveq   #0,d0
        rts

; ------------------------------------------------------- a new terrain family
; The two maps have just been loaded: build the DSP's views of them.
;   td_map     both maps in one word a cell, height << 8 | colour, at
;              X*2048 + Y*2, so one address and one bus cycle fetch a cell
;   td_blocks  the highest cell of each 8x8 block, at (Y*128 + X) & 16383 with
;              X counted from -64, as the kernel's signed positions index it
; Kind: N/A - platform replacement (a layout of the same maps).
terrain_dsp_maps
        movem.l d0-d7/a0-a4,-(sp)
        tst.w   terrain_dsp_state
        bmi     .out
        bne.s   .open
        bsr     td_open
        tst.w   terrain_dsp_state
        bmi     .out
.open
        clr.w   td_loaded                       ; the kernel holds the old blocks

        ; Two rows of both maps at a time, four cells each: the bytes of four
        ; longwords change places, and each longword written holds the cells
        ; (x,y) and (x,y+1).
        lea     original_height_map,a0
        lea     original_colour_map,a1
        movea.l td_map,a2
        move.l  #$ff00ff00,d6
        move.l  #$00ff00ff,d7
        lea     TD_MAP_ROW,a4
        move.w  #1024/2-1,td_count
.pair
        movea.l a2,a3
        move.w  #1024/4-1,td_count+2
.four
        move.l  1024(a0),d1                     ; heights of row y+1
        move.l  (a0)+,d0                        ; and of row y
        move.l  1024(a1),d3                     ; their colours
        move.l  (a1)+,d2
        ; d0 = x, x+1 of both rows, d4 = x+2, x+3
        move.l  d0,d4
        swap    d4
        move.w  d1,d4
        swap    d1
        move.w  d1,d0
        ; the same for the colours: d2 and d5
        move.l  d2,d5
        swap    d5
        move.w  d3,d5
        swap    d3
        move.w  d3,d2
        ; interleave heights and colours
        move.l  d0,d1
        and.l   d6,d1
        move.l  d2,d3
        and.l   d6,d3
        lsr.l   #8,d3
        or.l    d3,d1
        move.l  d1,(a3)                         ; x
        adda.l  a4,a3
        and.l   d7,d0
        lsl.l   #8,d0
        and.l   d7,d2
        or.l    d2,d0
        move.l  d0,(a3)                         ; x+1
        adda.l  a4,a3
        move.l  d4,d1
        and.l   d6,d1
        move.l  d5,d3
        and.l   d6,d3
        lsr.l   #8,d3
        or.l    d3,d1
        move.l  d1,(a3)                         ; x+2
        adda.l  a4,a3
        and.l   d7,d4
        lsl.l   #8,d4
        and.l   d7,d5
        or.l    d5,d4
        move.l  d4,(a3)                         ; x+3
        adda.l  a4,a3
        subq.w  #1,td_count+2
        bpl.s   .four
        lea     1024(a0),a0
        lea     1024(a1),a1
        addq.l  #4,a2
        subq.w  #1,td_count
        bpl     .pair

        lea     original_height_map,a0
        lea     td_blocks,a1
        moveq   #0,d4                           ; block row * 128
.block_row
        move.w  d4,d5
        moveq   #128-1,d6
.block
        movea.l a0,a2
        moveq   #0,d0
        moveq   #8-1,d7
.block_line
        rept    8
        cmp.b   (a2)+,d0
        bcc.s   *+6
        move.b  -1(a2),d0
        endr
        lea     1024-8(a2),a2
        dbra    d7,.block_line
        move.b  d0,(a1,d5.w)
        addq.l  #8,a0
        addq.w  #1,d5
        cmpi.w  #64,d6
        bne.s   .same_side
        subi.w  #128,d5                         ; X blocks 64..127 are -64..-1
        andi.w  #TD_BLOCKS-1,d5
.same_side
        dbra    d6,.block
        lea     1024*7(a0),a0
        addi.w  #128,d4
        cmpi.w  #TD_BLOCKS,d4
        bne.s   .block_row
.out
        movem.l (sp)+,d0-d7/a0-a4
        rts

; Find the DSP, take it, and get the packed map's memory: once a run.
; Out: terrain_dsp_state, terrain_dsp_why. Clobbers d0-d2/a0-a2.
td_open
        ; TOS names its sound hardware in the '_SND' cookie; bit 3 is the DSP.
        move.l  $5a0.w,d0
        beq.s   .no_dsp
        movea.l d0,a0
.cookie
        move.l  (a0)+,d0
        beq.s   .no_dsp
        move.l  (a0)+,d1
        cmpi.l  #'_SND',d0
        bne.s   .cookie
        btst    #3,d1
        beq.s   .no_dsp
        move.w  #104,-(sp)                      ; Dsp_Lock
        trap    #14
        addq.l  #2,sp
        tst.w   d0
        bne.s   .no_dsp
        move.w  #1,td_locked

        ; ST-RAM: the kernel sends 24-bit addresses.
        Mxalloc #1024*TD_MAP_ROW+2,#0
        moveq   #TD_NO_MEMORY,d1
        tst.l   d0
        ble.s   .off
        addq.l  #2,d0
        andi.b  #$fc,d0
        move.l  d0,td_map

        ; The kernel uses all of the DSP's memory, so what TOS and others left
        ; there goes: the subroutines for good, TOS's loader until the end.
        move.w  #117,-(sp)                      ; Dsp_FlushSubroutines
        trap    #14
        addq.l  #2,sp
        move.l  d3,-(sp)
        moveq   #0,d3
        bsr     td_tos_memory
        move.l  (sp)+,d3
        moveq   #TD_NO_KERNEL,d1
        tst.w   d0
        bne.s   .off
        move.w  #1,td_tos_kept
        move.w  #TD_OPEN,terrain_dsp_state
        rts
.no_dsp
        moveq   #TD_NO_DSP,d1
.off
        move.w  d1,terrain_dsp_why
        move.w  #TD_OFF,terrain_dsp_state
        bra     terrain_dsp_shutdown

; ---------------------------------------------------------- a new depth table
; dtl_rebuild has just built the projection pages: express each of HIGH.DTL's
; as one multiplication. The page row of k = (bias + height) & 255 is
;       page[k] = clamp((k*M*512 + C) >> 24, 0, 255)
; with the 24-bit M the 56001 multiplies by. M is half the ring's slope
; (00015B17's product), or one more. C is any value in the interval all 256
; entries of the page allow, so a ring that fits is exact by construction. If
; one does not, the 68030 keeps drawing.
; Out: td_rings_ok. The kernel compares rows - 1, hence the 1 << 24 taken off C.
; Kind: N/A - platform replacement (another form of the same table).
terrain_dsp_tables
        clr.w   td_rings_ok
        clr.w   td_loaded
        cmpi.w  #TD_RINGS,ring_steps
        beq.s   .high
        rts
.high
        movem.l d0-d7/a0-a4,-(sp)
        lea     dtl_file+2004,a0                ; the slopes, little-endian
        lea     ring_page_table,a1
        lea     td_rings,a2
        move.w  #TD_RINGS-1,td_count
.ring
        move.l  (a0)+,d0
        rol.w   #8,d0
        swap    d0
        rol.w   #8,d0
        move.l  #$03000000,d1                   ; DTL_PROJ_SCALAR
        mulu.l  d1,d2:d0
        lsr.l   #1,d2                           ; M
        cmpi.l  #$7fffff,d2
        bls.s   .m_ok
        move.l  #$7fffff,d2
.m_ok
        bsr.s   .fit
        tst.l   d6
        bmi.s   .again                          ; empty: the interval's width < 0
        bra.s   .fits
.again
        addq.l  #1,d2
        cmpi.l  #$7fffff,d2
        bhi     .none
        bsr.s   .fit
        tst.l   d6
        bmi     .none
.fits
        move.l  d2,(a2)+                        ; M
        ; C = the interval's middle - 1<<24, in two 24-bit words
        lsr.l   #1,d6
        roxr.l  #1,d7
        add.l   a4,d7
        move.l  a3,d1
        addx.l  d1,d6
        subi.l  #1<<24,d7
        moveq   #0,d1
        subx.l  d1,d6
        move.l  d7,d1
        andi.l  #$00ffffff,d1
        rol.l   #8,d7
        lsl.l   #8,d6
        move.b  d7,d6
        andi.l  #$00ffffff,d6
        move.l  d6,(a2)+                        ; C >> 24
        move.l  d1,(a2)+                        ; C & $ffffff
        lea     256(a1),a1
        subq.w  #1,td_count
        bpl.s   .ring
        move.w  #1,td_rings_ok
.none
        movem.l (sp)+,d0-d7/a0-a4
        rts

; The C interval of page a1 for M = d2. Out: a3:a4 = its lower end, d6:d7 =
; upper end - lower end (negative: no C fits). Clobbers d0/d1/d3-d5.
.fit
        movem.l d2/a0-a2,-(sp)
        movea.l a1,a0
        move.l  d2,d1
        moveq   #9,d0
        lsl.l   d0,d1                           ; d0:d1 = 512*M, a step of k
        moveq   #23,d0
        lsr.l   d0,d2
        movea.l d2,a2
        movea.l d1,a1
        moveq   #0,d0                           ; d0:d1 = k*512*M
        moveq   #0,d1
        movea.l #-$4000,a3                      ; a3:a4 = the lower end so far
        suba.l  a4,a4
        move.l  #$4000,d6                       ; d6:d7 = the upper end so far
        moveq   #0,d7
        move.w  #256-1,td_count+2
.entry
        moveq   #0,d3
        move.b  (a0)+,d3
        beq.s   .bottom                         ; row 0 sets no lower end
        ; lower = max(lower, (row << 24) - k*512*M)
        move.l  d3,d5
        ror.l   #8,d5
        moveq   #0,d4
        sub.l   d1,d5
        subx.l  d0,d4
        cmp.l   a3,d4
        blt.s   .bottom
        bgt.s   .raise
        cmp.l   a4,d5
        bls.s   .bottom
.raise
        movea.l d4,a3
        movea.l d5,a4
.bottom
        cmpi.b  #255,d3
        beq.s   .top                            ; row 255 sets no upper end
        ; upper = min(upper, ((row+1) << 24) - 1 - k*512*M)
        addq.l  #1,d3
        move.l  d3,d5
        ror.l   #8,d5
        subq.l  #1,d5
        moveq   #0,d4
        sub.l   d1,d5
        subx.l  d0,d4
        cmp.l   d6,d4
        bgt.s   .top
        blt.s   .lower
        cmp.l   d7,d5
        bcc.s   .top
.lower
        move.l  d4,d6
        move.l  d5,d7
.top
        add.l   a1,d1
        move.l  a2,d4
        addx.l  d4,d0
        subq.w  #1,td_count+2
        bpl.s   .entry
        sub.l   a4,d7
        move.l  a3,d4
        subx.l  d4,d6
        movem.l (sp)+,d2/a0-a2
        rts

; ----------------------------------------------------------------- the kernel
; Boot it and send what outlives a frame. Out: d0.w = 0, or -1 when it does not
; answer. A DSP that stops during the upload is terrain_dsp_watch's.
td_load
        move.w  #TD_ABILITY,-(sp)
        move.l  #TD_BOOT_WORDS,-(sp)
        pea     td_kernel
        move.w  #110,-(sp)                      ; Dsp_ExecBoot
        trap    #14
        lea     12(sp),sp
        lea     HDATA,a0
        lea     HSTAT,a6
        move.l  frame_count,d1
.hello
        btst    #0,(a6)
        bne.s   .answer
        move.l  frame_count,d0
        sub.l   d1,d0
        cmpi.l  #TD_VBLS/3,d0
        blt.s   .hello
.silent
        moveq   #-1,d0
        rts
.answer
        cmpi.l  #TD_HELLO,(a0)
        bne.s   .silent

        move.l  td_map,td_const_map
        bsr     td_send_start
        move.w  #1,td_loaded
        moveq   #0,d0
        rts

; Everything between td_waits and td_waits_end may wait for the DSP, and may be
; left at any instruction (terrain_dsp_watch).
td_waits

; Send \1.
TD_PUT  macro
.put\@  btst    #1,(a6)                         ; TXDE
        beq.s   .put\@
        move.l  \1,(a0)
        endm

td_send_start
        lea     td_const,a1
        moveq   #TD_CONST_WORDS-1,d0
.const
        TD_PUT  (a1)+
        dbra    d0,.const
        lea     td_blocks,a1
        move.w  #TD_BLOCKS-1,d0
.blocks
        moveq   #0,d1
        move.b  (a1)+,d1
        lsl.w   #8,d1
        TD_PUT  d1
        dbra    d0,.blocks
        lea     td_rings,a1
        move.w  #TD_RINGS*3-1,d0
.rings
        TD_PUT  (a1)+
        dbra    d0,.rings
        rts

; One frame's parameters.
td_frame
        lea     td_camera,a1                    ; for terrain_dsp_rows
        lea     td_camera_at,a2
        moveq   #TD_CAMERA-1,d0
.camera
        movea.l (a2)+,a0
        move.l  (a0),(a1)+
        dbra    d0,.camera
        move.b  player_altitude,(a1)

        ; Per source column, for the DSP: the highest page row in sight + 1,
        ; the lowest, page row -1's entry in the table of rows, and the column's
        ; place from VIEW_AT of a row; for td_backdrop a TD_COLUMN. The rows in
        ; sight are view_cols's, so the DSP sends no span the row shear hides.
        lea     backdrop_dy,a1
        lea     td_ends,a2
        lea     td_columns,a3
        lea     view_cols,a4
        moveq   #0,d5                           ; source column
.column
        move.w  render_page_anchor,d1
        addq.w  #1,d1
        sub.w   (a1)+,d1                        ; screen row 0's page row + 1
        move.w  (a4)+,d2
        move.w  (a4)+,d3
        move.w  d5,d4
        lsl.w   #2,d4
        ext.l   d4
        tst.w   view_sheared
        bne.s   .placed
        COLBASE
        move.l  a0,d4
        sub.l   view_rows+VIEW_AT,d4
.placed
        move.l  d4,TERRAIN_COLS*12(a2)          ; COL
        move.l  d4,(a3)+
        move.w  d1,d0
        ext.l   d0
        addi.l  #TD_ROW_TABLE,d0
        move.l  d0,TERRAIN_COLS*8(a2)           ; TOP
        move.w  d1,(a3)+
        move.w  d2,(a3)+
        move.w  d3,(a3)+
        move.w  d1,d0
        sub.w   d3,d0
        ext.l   d0
        move.l  d0,TERRAIN_COLS*4(a2)           ; LO
        sub.w   d2,d1
        ext.l   d1
        move.l  d1,(a2)+                        ; HI1
        addq.w  #1,d5
        cmpi.w  #TERRAIN_COLS,d5
        bne     .column

        lea     HDATA,a0
        lea     HSTAT,a6
        moveq   #0,d1                           ; a frame, no row
        TD_PUT  d1
        ; 0000D98C's page bias, NOT(altitude) >> 1 in a byte
        moveq   #0,d1
        move.b  player_altitude,d1
        lsr.w   #1,d1
        neg.w   d1
        addi.w  #127,d1
        andi.w  #$00ff,d1
        lsl.w   #8,d1
        TD_PUT  d1
        lea     td_ends,a1
        move.w  #TERRAIN_COLS*4-1,d0
.table
        TD_PUT  (a1)+
        dbra    d0,.table
        lea     flight_palette,a1
        moveq   #0,d1
        move.w  #256-1,d0
.palette
        move.w  (a1)+,d1
        TD_PUT  d1
        dbra    d0,.palette

        ; The table of rows, and their limits, TERRAIN_COLS words each.
        lea     view_rows+VIEW_AT,a1
        move.w  #TERRAIN_VIEW_ROWS-1,d0
.row_at
        TD_PUT  (a1)
        addq.l  #VIEW_ROW,a1
        dbra    d0,.row_at
        moveq   #TERRAIN_COLS-TERRAIN_VIEW_ROWS-1,d0
.no_row
        TD_PUT  d1
        dbra    d0,.no_row
        lea     view_rows+VIEW_LIMIT,a1
        moveq   #0,d1
        move.w  #TERRAIN_VIEW_ROWS-1,d0
.row_limit
        move.w  (a1),d1
        TD_PUT  d1
        addq.l  #VIEW_ROW,a1
        dbra    d0,.row_limit
        moveq   #TERRAIN_COLS-TERRAIN_VIEW_ROWS-1,d0
.no_limit
        TD_PUT  d1
        dbra    d0,.no_limit

        ; Per ring: column 0's position and the step to the next column, both
        ; in the original's 10.22 (0000D99B-0000D9E8). X goes out as the 32
        ; bits over 16 zeros, Y shifted down by 18: the block map's index wants
        ; X's block in the low bits of the high word and Y's cell seven up.
        lea     ring_a_table,a2
        lea     ring_b_table,a3
        move.l  view_sin,d3
        move.l  view_cos,d4
        movea.l flt_x,a4
        movea.l flt_y,a5
        move.w  #TD_RINGS-1,d7
.ring
        move.l  (a2)+,d0                        ; A: the step forward
        move.l  d0,d1
        muls.l  d3,d2:d0
        adda.l  d2,a4
        muls.l  d4,d2:d1
        suba.l  d2,a5
        move.l  (a3)+,d0                        ; B: the step between columns
        move.l  d0,d1
        muls.l  d4,d5:d0
        muls.l  d3,d6:d1
        move.l  d5,d0                           ; column 0 is 95 steps left
        muls.l  #-(TERRAIN_COLS/2-1),d0
        add.l   a4,d0
        move.l  d0,d1
        lsr.l   #8,d1
        TD_PUT  d1
        swap    d0
        clr.w   d0
        TD_PUT  d0
        move.l  d5,d1
        lsr.l   #8,d1
        TD_PUT  d1
        swap    d5
        clr.w   d5
        TD_PUT  d5
        move.l  d6,d0
        muls.l  #-(TERRAIN_COLS/2-1),d0
        add.l   a5,d0
        moveq   #18,d2
        move.l  d0,d1
        asr.l   d2,d1
        TD_PUT  d1
        lsl.l   #6,d0
        TD_PUT  d0
        move.l  d6,d1
        asr.l   d2,d1
        TD_PUT  d1
        lsl.l   #6,d6
        TD_PUT  d6
        dbra    d7,.ring
        rts

; The rings. a0 HDATA, a2 HWORD, a6 HSTAT, d4 = 0 (the RXDF bit), a5 the span
; writers, d6 the rings still to paint - 2.
TD_WAIT macro
.wait\@ btst    d4,(a6)
        beq.s   .wait\@
        endm

; One ring's list: a count, then that many addresses; each cell goes back.
; An entry of the unrolled loop is 8 bytes.
TD_FETCH macro
        TD_WAIT
        move.l  (a0),d7
        beq.s   .none\@
        move.w  d7,d0
        neg.w   d0
        andi.w  #7,d0
        addq.w  #7,d7
        lsr.w   #3,d7
        subq.w  #1,d7
        jmp     (.cells\@,pc,d0.w*8)
        cnop    0,4
.cells\@
        rept    8
        TD_WAIT
        move.l  (a0),a1
        move.w  (a1),(a2)
        endr
        dbra    d7,.cells\@
.none\@
        endm

td_march
        lea     HDATA,a0
        lea     HWORD,a2
        lea     HSTAT,a6
        move.w  #TD_RINGS,td_spill
        lea     td_rows,a5
        moveq   #0,d4
        TD_FETCH                                ; ring 0; no results yet
        move.w  #TD_RINGS-2,d6
.ring
        TD_FETCH                                ; ring b
        bsr     td_paint                        ; ring b-1
        dbra    d6,.ring
        bra     td_paint                        ; the last ring

; A span of n rows enters at 256-n: the kernel sends that number in the colour's
; high word. Up to TD_UNROLLED rows are one instruction each. One that is longer,
; or crosses a step of the shear, enters at 256-TD_UNROLLED-n.
TD_UNROLLED = 48
        cnop    0,4
td_rows
        rept    256-TD_UNROLLED
        bra.w   td_long
        endr
TD_ROW  set     TD_UNROLLED-1
        rept    TD_UNROLLED
        dc.w    $2340,TD_ROW*SCREEN_STRIDE      ; move.l d0,TD_ROW*SCREEN_STRIDE(a1)
TD_ROW  set     TD_ROW-1
        endr
td_next
        dbra    d7,td_span
        tst.w   d5
        bmi     td_row
        rts

; One ring's results: a count, the spans, and the ring's horizon if $8000 is
; in the count: the last ring, or one the DSP's log has no room for.
td_paint
        TD_WAIT
        move.w  (a2),d5
        moveq   #0,d7
        move.b  d5,d7
        beq.s   td_no_span
        subq.w  #1,d7
td_span
        TD_WAIT
        move.l  (a0),a1                         ; the top row's address
        move.l  (a0),d0                         ; 256-rows, colour
        move.w  d0,d1
        swap    d0
        move.w  d0,d2
        move.w  d1,d0
        jmp     (a5,d2.w*4)
td_no_span
        tst.w   d5
        bmi     td_row
        rts
td_row
        move.w  #TD_RINGS-2,d0
        sub.w   d6,d0                           ; this ring
        cmp.w   td_spill,d0
        bcc.s   td_read_row
        move.w  d0,td_spill                     ; the first: the DSP has those before
; Row d0 of the archive from the port. Clobbers d0/a3.
td_read_row
        mulu.w  #TERRAIN_COLS,d0
        lea     ring_silhouette,a3
        adda.l  d0,a3
        moveq   #TERRAIN_COLS/2/8-1,d0
.words
        rept    8
        TD_WAIT
        move.w  (a2),(a3)+
        endr
        dbra    d0,.words
        rts
td_long
        neg.w   d2
        addi.w  #256-TD_UNROLLED-1,d2           ; rows - 1
        tst.w   view_sheared
        bne.s   .steps
.row
        move.l  d0,(a1)
        lea     SCREEN_STRIDE(a1),a1
        dbra    d2,.row
        bra     td_next
; It crosses a step of the shear: look up where each of its rows is.
.steps
        move.l  a1,d1
        sub.l   render_target,d1
        divu.w  #SCREEN_STRIDE,d1               ; the top row
        lea     view_rows,a3
        lea     VIEW_AT(a3,d1.w*VIEW_ROW),a3
        suba.l  (a3),a1
        move.l  a1,d1                           ; the column
.step_row
        movea.l (a3),a1
        addq.l  #VIEW_ROW,a3
        adda.l  d1,a1
        move.l  d0,(a1)
        dbra    d2,.step_row
        bra     td_next

; The rows marked in terrain_dsp_want, nearest first: the DSP replays its log
; from the ring it answered last.
td_ask
        lea     HDATA,a0
        lea     HWORD,a2
        lea     HSTAT,a6
        lea     terrain_dsp_want,a1
        moveq   #0,d4
        moveq   #-1,d5                          ; the ring asked for last
        moveq   #0,d6
.ring
        cmp.w   td_spill,d6
        bcc.s   .out                            ; from here on they are here
        tst.b   (a1)+
        beq.s   .next
        moveq   #0,d1
        move.w  d6,d1
        sub.w   d5,d1
        TD_PUT  d1
        move.w  d6,d5
        move.w  d6,d0
        bsr     td_read_row
.next
        addq.w  #1,d6
        bra.s   .ring
.out
        rts
td_waits_end

; The backdrop where the terrain leaves it in sight: render_clear's picture,
; without the part that the terrain has covered.
;
; A column's terrain covers page rows [0, H), H its finished horizon, without a
; gap: each span starts where the one before ended. A strip's byte i belongs to
; page row 255 - i, byte-wrapped, so from the top the rest of a column is
;   page rows above 255      the ground base, when the nose is far down
;   255 down to 106          the strip
;   105 down to H            the ground base
; and below page row 0, when a column is lifted by more than 46 rows,
;   -1 down to -150          the strip again, then the base
; Of all this it paints the rows in which the column is in sight, piece by piece
; between the steps of the shear when the view is drawn with it.
; In: td_columns, view_rows, the archive's last row.
; DOS: flat 00016EC0-00017579 plus viewport fills 0001757E/0001CAD0.
; DOS symbol: inside sub_00016E41
; Record: analysis/functions/falcon-attract.md#terrain-renderer
; Port: render_clear's strips and fill at high detail, after the terrain.
; Preserved: the strip of each column, the row of each strip byte, the fill's
;   colour and its rows, and the no-sky path that is the fill alone.
; Difference: a pixel that the terrain covers is not painted first.
; Kind: adapted - platform surface port.
; Status: byte-identical to render_clear followed by the terrain.
TD_SKY_STRIP = SKY_IMAGE_ROWS*4                 ; bytes of a strip in sky_rgb
; A record of td_columns:
;   long   the column's place, from VIEW_AT of a row
;   word   the page row of screen row 0, + 1
;   words  the first screen row in sight, and the one after the last
TD_COLUMN = 10
td_backdrop
        moveq   #0,d7
        tst.w   sky_status
        bne.s   .sky_known
        tst.w   sky_enabled
        beq.s   .sky_known
        moveq   #1,d7
.sky_known
        move.w  d7,sky_paint                    ; the target view's sky reads it
        move.l  view_angle,d0                   ; 00017251, see render_clear
        not.l   d0
        subi.l  #$30000000,d0
        moveq   #23,d1
        lsr.l   d1,d0
        addi.w  #TERRAIN_COLS-1,d0              ; column 0's strip; they descend
        andi.w  #SKY_STRIPS-1,d0
        mulu.w  #TD_SKY_STRIP,d0
        lea     sky_rgb,a6
        adda.l  d0,a6
        move.w  flight_palette+510,d6           ; 0001757E's [0x2A37E]
        swap    d6
        move.w  flight_palette+510,d6
        move.l  #SCREEN_STRIDE,d1
        lea     view_rows,a0
        lea     td_columns,a3
        lea     ring_silhouette+(TD_RINGS-1)*TERRAIN_COLS,a5
        swap    d7
        move.w  #TERRAIN_COLS-1,d7              ; d7 = sky, column counter
.column
        moveq   #0,d0
        move.b  (a5)+,d0                        ; the finished horizon
        movea.l (a3)+,a4
        move.w  (a3)+,d2                        ; page row of screen row 0, + 1
        move.w  (a3)+,d3                        ; the next row to paint
        move.w  (a3)+,d5                        ; the end
        cmp.w   d5,d3
        bge     .next                           ; nowhere in sight
        move.w  d2,d4
        sub.w   d0,d4                           ; the terrain's first row
        cmp.w   d5,d4
        ble.s   .above
        move.w  d5,d4
.above
        btst    #16,d7
        beq.s   .above_base                     ; no sky: the fill alone
        move.w  d4,td_above
        subi.w  #256,d2                         ; screen row of the strip's top
        cmp.w   d4,d2
        bge.s   .above_base
        move.w  d2,d4
        bsr.s   .base_to
        move.w  -6(a3),d2
        subi.w  #256,d2
        move.w  d3,d0
        sub.w   d2,d0                           ; the strip's first byte in sight
        addi.w  #SKY_IMAGE_ROWS,d2
        move.w  td_above,d4
        cmp.w   d4,d2
        bge.s   .strip_end
        move.w  d2,d4
.strip_end
        bsr     .strip_to
        move.w  td_above,d4
.above_base
        bsr.s   .base_to

        move.w  -6(a3),d2                       ; below page row 0
        cmp.w   d5,d2
        bge.s   .next
        cmp.w   d2,d3
        bge.s   .below
        move.w  d2,d3
.below
        btst    #16,d7
        beq.s   .below_base
        move.w  d3,d0
        sub.w   d2,d0
        addi.w  #SKY_IMAGE_ROWS,d2
        move.w  d5,d4
        cmp.w   d4,d2
        bge.s   .below_end
        move.w  d2,d4
.below_end
        bsr     .strip_to
.below_base
        move.w  d5,d4
        bsr.s   .base_to
.next
        suba.w  #TD_SKY_STRIP,a6
        cmpa.l  #sky_rgb,a6
        bcc.s   .strip_ok
        adda.l  #SKY_STRIPS*TD_SKY_STRIP,a6
.strip_ok
        dbra    d7,.column
        rts

; Rows d3 to d4 in the base colour, if there are any. Out: d3, the next row.
; Clobbers d0/d2/d4/a1.
.base_to
        move.w  d4,d0
        sub.w   d3,d0
        ble.s   .base_done
.base_piece
        movea.l VIEW_AT(a0,d3.w*VIEW_ROW),a1
        move.w  VIEW_RUN(a0,d3.w*VIEW_ROW),d2
        adda.l  a4,a1
        cmp.w   d0,d2
        ble.s   .base_fits
        move.w  d0,d2
.base_fits
        add.w   d2,d3
        sub.w   d2,d0
        ; d2 rows: the loop's end first, 4 bytes a row
        move.w  d2,d4
        neg.w   d4
        andi.w  #15,d4
        subq.w  #1,d2
        lsr.w   #4,d2
        jmp     (.base,pc,d4.w*4)
        cnop    0,4
.base
        rept    16
        move.l  d6,(a1)
        adda.l  d1,a1
        endr
        dbra    d2,.base
        tst.w   d0
        bne.s   .base_piece
.base_done
        rts

; The same from byte d0 of the strip on. Clobbers a2 too.
.strip_to
        lea     (a6,d0.w*4),a2
        move.w  d4,d0
        sub.w   d3,d0
        ble.s   .strip_done
.strip_piece
        movea.l VIEW_AT(a0,d3.w*VIEW_ROW),a1
        move.w  VIEW_RUN(a0,d3.w*VIEW_ROW),d2
        adda.l  a4,a1
        cmp.w   d0,d2
        ble.s   .strip_fits
        move.w  d0,d2
.strip_fits
        add.w   d2,d3
        sub.w   d2,d0
        move.w  d2,d4
        neg.w   d4
        andi.w  #15,d4
        subq.w  #1,d2
        lsr.w   #4,d2
        jmp     (.strip,pc,d4.w*4)
        cnop    0,4
.strip
        rept    16
        move.l  (a2)+,(a1)
        adda.l  d1,a1
        endr
        dbra    d2,.strip
        tst.w   d0
        bne.s   .strip_piece
.strip_done
        rts

        ifne    TERRAIN_COLS-192
        fail    "the kernel walks 192 columns"
        endc

        data
        cnop    0,4
; Y:$00..$20 of the kernel, in the order of its equates.
td_const
        dc.l    0,TD_UNROLLED                   ; BIAS8, K48
        dc.l    0,0,0                           ; M, CC1, CC0
        dc.l    $1ff800,$0007fe                 ; MASKX, MASKY
        dc.l    $00ff00,$0000ff                 ; MASKH, MASKC
        dc.l    254,1                           ; C254, ONE
        dc.l    $000040,$003f80                 ; K17, MASKB
td_const_map
        dc.l    0,$008000                       ; MAPB, K8000
        dc.l    0,0,0                           ; UM, UC1, UC0
        dc.l    3,1                             ; HON, HLAST
        dc.l    0,0,0,0,0,0,0,0,0               ; FRMP..CELN
        dc.l    TD_S1,TD_S2                     ; ENDS1, ENDS2
        dc.l    TD_PAL,$000080                  ; PALY, K80
TD_CONST_WORDS = (*-td_const)/4
        ifne    TD_CONST_WORDS-33
        fail    "the kernel reads 33 constants"
        endc
; What render_clear and render_terrain_ring draw from, besides the altitude.
td_camera_at
        dc.l    view_sin,view_cos,view_angle,flt_x,flt_y
TD_CAMERA = (*-td_camera_at)/4
; build/dsp/terrain.bin, tools/build-dsp.sh: 512 words of three bytes.
td_kernel
        incbin  "build/dsp/terrain.bin"
td_tosmem
        incbin  "build/dsp/tosmem.bin"          ; src/dsp/tosmem.asm, the same way
        cnop    0,4

        bss
        cnop    0,4
td_map  ds.l    1
td_stack
        ds.l    1
td_count
        ds.w    2
terrain_dsp_state
        ds.w    1
terrain_dsp_why
        ds.w    1
td_locked
        ds.w    1
td_busy ds.w    1                               ; VBLs left to the DSP, 0 = idle
td_loaded
        ds.w    1                               ; the kernel holds this map and table
td_rings_ok
        ds.w    1
; The kernel's column tables, in its order; see td_frame.
td_ends ds.l    TERRAIN_COLS*4                  ; HI1, LO, TOP, COL
td_columns
        ds.b    TERRAIN_COLS*TD_COLUMN
td_above
        ds.w    1
        cnop    0,4
td_camera
        ds.l    TD_CAMERA+1                     ; and the altitude
td_tos  ds.l    TD_TOS_WORDS
td_tos_kept
        ds.w    1
td_rows_due
        ds.w    1                               ; the DSP holds a frame's archive
td_spill
        ds.w    1                               ; the first row it has sent itself
terrain_dsp_want
        ds.b    TD_RINGS
; Per ring: M, C >> 24, C & $ffffff.
td_rings
        ds.l    TD_RINGS*3
        cnop    0,4
td_blocks
        ds.b    TD_BLOCKS

        endc

        end
