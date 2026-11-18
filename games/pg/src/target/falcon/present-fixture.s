; N/A - target contract harness for the x86-translated present path sub_000481AB -> sub_0004A485
; (tools/x86x), not game flow. State sits at its DOS virtual addresses (data window at $1E0000, so
; every pointer DOS stored is a valid native address) on a 14 MB Falcon030. The display driver is
; not translated: its calls arrive through the generated indirect-call dispatcher and are served by
; adapters here: export 11 (BlitRectToScreen) by the validated gfx_copy_rect on a 640x480 chunky
; screen model, export 5 (WaitVsync) by a logged no-op. Any other target stops the run. Every
; adapter call is logged and compared with the DOS call log.
;
; Input COMPIN.BIN (big-endian longs): ncases, then per case: al, nignore { offset len } (window ranges
; not compared: the dead DOS stack frames below the entry stack pointer) and five
; sparse deltas (window before, screen before, low memory before, window after, screen after), each
; nranges { offset len bytes(even) }. The harness keeps one shadow copy of window and screen:
; shadow + before-delta = the DOS state at the call; shadow + after-delta = the DOS result.
; Output COMPOUT.BIN per case (little-endian longs): window mismatch count and the first 8
; { offset, native<<8 | expected }, the same for the screen, the call count and 8 x { id, 5 args }.
        include "present-input.inc"
ARENA           equ $1E0000
WINDOW_BYTES    equ $220000
SCREEN_BYTES    equ 640*480
INPUT_BASE      equ $600000
SCREEN          equ $500000
SHADOW_W        equ $A00000
SHADOW_S        equ $C30000
OUTPUT_BASE     equ $D00000
CASE_OUT        equ 4+64+4+64+4+192
        section text,code
        xdef _main
_main:
        lea     stack_end,sp
        lea     program_end,a0
        cmpa.l  #ARENA,a0
        bcc     fail_layout             ; the program must sit below the arena
        bsr     load_input
        moveq   #1,d0
        bsr     progress
        movea.l #INPUT_BASE,a5
        movea.l #OUTPUT_BASE,a6
        movea.l #SHADOW_W,a0
        move.l  #(WINDOW_BYTES+SCREEN_BYTES+$10000)/4-1,d0
        moveq   #0,d1
.zero:
        move.l  d1,(a0)+
        subq.l  #1,d0
        bpl     .zero
        move.l  (a5)+,d7
        subq.l  #1,d7
        move.l  d7,remaining
.case:
        move.l  (a5)+,case_al
        move.l  (a5)+,nignore
        move.l  a5,ignore_ptr
        move.l  nignore,d0
        lsl.l   #3,d0
        adda.l  d0,a5
        movea.l #SHADOW_W,a1
        bsr     apply_delta             ; window before
        movea.l #SHADOW_S,a1
        bsr     apply_delta             ; screen before
        lea     x86_lowmem,a1
        bsr     apply_delta             ; DOS low memory (the mouse state at $4F0)
        ; the DOS state at the call -> data window and screen model
        movea.l #SHADOW_W,a0
        movea.l #ARENA,a1
        move.l  #WINDOW_BYTES/4-1,d0
        bsr     copy_longs
        movea.l #SHADOW_S,a0
        movea.l #SCREEN,a1
        move.l  #SCREEN_BYTES/4-1,d0
        bsr     copy_longs
        clr.l   call_count
        move.l  a5,save_a5
        move.l  a6,save_a6
        moveq   #2,d0
        bsr     progress
        move.l  case_al,d0
        movea.l #ARENA,a0
        bsr     sub_000481AB
        moveq   #3,d0
        bsr     progress
        movea.l save_a6,a6
        movea.l save_a5,a5
        movea.l #SHADOW_W,a1
        bsr     apply_delta             ; window after (DOS result)
        movea.l #SHADOW_S,a1
        bsr     apply_delta             ; screen after
        bsr     mask_ignored
        movea.l #ARENA,a0
        movea.l #SHADOW_W,a1
        move.l  #WINDOW_BYTES/4,d6
        bsr     compare
        bsr     emit_compare
        movea.l #SCREEN,a0
        movea.l #SHADOW_S,a1
        move.l  #SCREEN_BYTES/4,d6
        bsr     compare
        bsr     emit_compare
        move.l  call_count,d0
        bsr     write_u32_le
        lea     call_log,a0
        move.w  #(8*24)-1,d0
.log:
        move.b  (a0)+,(a6)+
        dbra    d0,.log
        subq.l  #1,remaining
        bpl     .case
        bsr     write_output
        clr.w   -(sp)
        move.w  #$4c,-(sp)
        trap    #1
fail_layout:
        move.w  #1,-(sp)
        move.w  #$4c,-(sp)
        trap    #1
stop_unknown:                           ; an indirect call to a target without translated code or adapter
        move.w  #4,-(sp)
        move.w  #$4c,-(sp)
        trap    #1
stop_refused:                           ; gfx_copy_rect refused: outside the measured domain
        move.w  #5,-(sp)
        move.w  #$4c,-(sp)
        trap    #1

; apply_delta: a5 = delta stream (advanced), a1 = base
apply_delta:
        move.l  (a5)+,d5
        beq     .done
        subq.l  #1,d5
.range:
        move.l  (a5)+,d0
        move.l  (a5)+,d1
        lea     (a1,d0.l),a2
        move.l  d1,d0
.byte:
        move.b  (a5)+,(a2)+
        subq.l  #1,d0
        bne     .byte
        btst    #0,d1
        beq     .next
        addq.l  #1,a5
.next:
        subq.l  #1,d5
        bpl     .range
.done:
        rts
; copy_longs: a0 source, a1 destination, d0 = longs - 1
copy_longs:
        move.l  (a0)+,(a1)+
        subq.l  #1,d0
        bpl     copy_longs
        rts
; mask_ignored: the ignored window ranges take the expected bytes (nothing is compared there)
mask_ignored:
        move.l  nignore,d5
        beq     .done
        subq.l  #1,d5
        movea.l ignore_ptr,a3
.range:
        move.l  (a3)+,d0
        move.l  (a3)+,d1
        lea     ARENA,a1
        adda.l  d0,a1
        lea     SHADOW_W,a2
        adda.l  d0,a2
.byte:
        move.b  (a2)+,(a1)+
        subq.l  #1,d1
        bne     .byte
        subq.l  #1,d5
        bpl     .range
.done:
        rts
; compare: a0 native, a1 expected, d6 = longs. Out: d3 = mismatching bytes, entries in cmp_list
compare:
        moveq   #0,d3
        movea.l a0,a4
        lea     cmp_list,a2
        moveq   #0,d4
        move.w  #15,d0
.clr:
        move.l  d4,(a2)+
        dbra    d0,.clr
        subq.l  #1,d6
.long:
        cmpm.l  (a0)+,(a1)+
        beq     .next
        subq.l  #4,a0
        subq.l  #4,a1
        moveq   #3,d5
.byte:
        move.b  (a0)+,d0
        move.b  (a1)+,d1
        cmp.b   d0,d1
        beq     .bnext
        addq.l  #1,d3
        cmpi.l  #8,d3
        bhi     .bnext
        move.l  d3,d4
        subq.l  #1,d4
        lsl.l   #3,d4
        lea     cmp_list,a3
        adda.l  d4,a3
        move.l  a0,d4
        subq.l  #1,d4
        sub.l   a4,d4
        move.l  d4,(a3)+
        moveq   #0,d4
        move.b  d0,d4
        lsl.w   #8,d4
        move.b  d1,d4
        move.l  d4,(a3)
.bnext:
        dbra    d5,.byte
.next:
        subq.l  #1,d6
        bpl     .long
        rts
; emit_compare: d3 and cmp_list to the output, little-endian
emit_compare:
        move.l  d3,d0
        bsr     write_u32_le
        lea     cmp_list,a3
        moveq   #15,d5
.e:
        move.l  (a3)+,d0
        bsr     write_u32_le
        dbra    d5,.e
        rts
; N/A - harness file and byte-order adapters
; progress: d0 = stage marker, written to PROGRESS.OUT (diagnostic breadcrumb, not a result)
progress:
        movem.l d0-d2/a0-a2,-(sp)
        move.b  d0,prog_byte
        clr.w   -(sp)
        pea     prog_name
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi     .done
        move.w  d0,prog_handle
        pea     prog_byte
        move.l  #1,-(sp)
        move.w  prog_handle,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        move.w  prog_handle,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
.done:
        movem.l (sp)+,d0-d2/a0-a2
        rts
load_input:
        clr.w   -(sp)
        pea     in_name
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi     .fail
        move.w  d0,handle
        pea     INPUT_BASE
        move.l  #$400000,-(sp)
        move.w  handle,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        tst.l   d0
        ble     .fail
        move.w  handle,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        rts
.fail:
        move.w  #2,-(sp)
        move.w  #$4c,-(sp)
        trap    #1
write_output:
        clr.w   -(sp)
        pea     out_name
        move.w  #$3c,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi     .fail
        move.w  d0,handle
        move.l  a6,d0
        sub.l   #OUTPUT_BASE,d0
        move.l  d0,result_size
        pea     OUTPUT_BASE
        move.l  d0,-(sp)
        move.w  handle,-(sp)
        move.w  #$40,-(sp)
        trap    #1
        lea     12(sp),sp
        cmp.l   result_size,d0
        bne     .fail
        move.w  handle,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        rts
.fail:
        move.w  #3,-(sp)
        move.w  #$4c,-(sp)
        trap    #1
write_u32_le:
        move.b  d0,(a6)+
        lsr.l   #8,d0
        move.b  d0,(a6)+
        lsr.l   #8,d0
        move.b  d0,(a6)+
        lsr.l   #8,d0
        move.b  d0,(a6)+
        rts
        include "draw.s"
        include "present.s"

; ---- display-driver adapters (after the generated code, which defines the LD32LE macro) ----
; icall_extra: the DOS pointer is in d7; the stack is the DOS layout (return address, then the
; little-endian arguments), so an adapter returns with rts to the translated caller.
        xdef icall_extra
icall_extra:
        cmpi.l  #$21AFCD,d7
        beq     adapter_driver11
        cmpi.l  #$219BFE,d7
        beq     adapter_driver5
        bra     stop_unknown
; log_call: d0 = export id, a3 = the five argument bytes' address (zero args if a3 = 0)
log_call:
        move.l  call_count,d1
        addq.l  #1,call_count
        cmpi.l  #8,d1
        bcc     .done
        mulu.w  #24,d1
        lea     call_log,a1
        adda.l  d1,a1
        move.b  d0,(a1)+
        clr.b   (a1)+
        clr.b   (a1)+
        clr.b   (a1)+
        moveq   #19,d1
        move.l  a3,d0
        beq     .zero
        movea.l a3,a2
.copy:
        move.b  (a2)+,(a1)+
        dbra    d1,.copy
        rts
.zero:
        clr.b   (a1)+
        dbra    d1,.zero
.done:
        rts
adapter_driver5:
        movem.l d0-d7/a0-a6,-(sp)
        moveq   #5,d0
        suba.l  a3,a3
        bsr     log_call
        movem.l (sp)+,d0-d7/a0-a6
        rts
adapter_driver11:
        movem.l d0-d7/a0-a6,-(sp)       ; 15 registers: the arguments start at 64(sp)
        lea     64(sp),a3
        moveq   #11,d0
        bsr     log_call
        LD32LE  0,a3,d3                 ; rect*
        movea.l d3,a4
        LD32LE  0,a4,d4                 ; descriptor*
        movea.l d4,a5
        lea     ndesc,a1
        moveq   #4,d5
.desc:
        LD32LE  0,a5,d0
        move.l  d0,(a1)+
        addq.l  #4,a5
        dbra    d5,.desc
        lea     nrect,a1
        LD32LE  4,a4,d0
        move.l  d0,(a1)+
        LD32LE  8,a4,d0
        move.l  d0,(a1)+
        LD32LE  12,a4,d0
        move.l  d0,(a1)+
        LD32LE  16,a4,d0
        move.l  d0,(a1)+
        LD32LE  4,a3,d0
        move.l  d0,(a1)+
        LD32LE  8,a3,d0
        move.l  d0,(a1)+
        LD32LE  12,a3,d0
        move.l  d0,(a1)+
        LD32LE  16,a3,d0
        move.l  d0,(a1)+
        lea     ndesc,a0
        movea.l #SCREEN,a1
        lea     nrect,a2
        moveq   #0,d0
        bsr     gfx_copy_rect
        tst.l   d0
        bne     stop_refused
        movem.l (sp)+,d0-d7/a0-a6
        rts

        section data,data
in_name:  dc.b "COMPIN.BIN",0
out_name: dc.b "COMPOUT.BIN",0
prog_name: dc.b "PROGRESS.OUT",0
        even
        section bss,bss
        even
x86_lowmem:    ds.b $1000               ; DOS linear addresses 0..$FFF (the generated code rebases $4F0.. here)
handle:        ds.w 1
prog_handle:   ds.w 1
prog_byte:     ds.b 2
remaining:     ds.l 1
nignore:       ds.l 1
ignore_ptr:    ds.l 1
case_al:       ds.l 1
save_a5:       ds.l 1
save_a6:       ds.l 1
result_size:   ds.l 1
call_count:    ds.l 1
call_log:      ds.b 8*24
cmp_list:      ds.l 16
ndesc:         ds.l 5
nrect:         ds.l 8
stack:         ds.b 16384
stack_end:
program_end:   ds.b 2
