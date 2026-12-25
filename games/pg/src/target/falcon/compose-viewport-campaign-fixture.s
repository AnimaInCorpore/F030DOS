; N/A - resource-backed target harness for the x86-translated compositor sub_00014BF6
; (tools/x86x). Not game flow. The harness places the captured DOS state at its DOS virtual
; addresses: the arena at $1E0000 (so pointers stored in DOS memory are valid native
; addresses), shape images and the destination bitmap where DOS held them. It calls the
; generated compositor and writes the arena windows, bitmap, four screen
; snapshots and the present-call log. The selected present boundary invokes
; the target viewport adapter, not the full original sub_000481AB.
;
; Fixed isolated Hatari 4 MB fixture layout: arena $1E0000..$310000,
; input $320000..$380000 and output $380000..$3E0000. This is not a
; production memory allocator or a proof these ranges are safe on hardware.
; Input COMPIN.BIN (big-endian longs): ncases, caseBytes, windows with raw
; captured bytes, shape count with { virtual image address, exact file length },
; then bitmap pointer, stride and region. Both campaign images are read from disk.
; Shape contents come from separate GEMDOS file reads, not input records.
        include "compose-input.inc"
ARENA           equ $1E0000
ARENA_END       equ $310000
INPUT_BASE      equ $320000
OUTPUT_BASE     equ $380000
SCREEN_BASE     equ $280000
        section text,code
        xdef _main
_main:
        lea     stack_end,sp
        lea     program_end,a0
        cmpa.l  #ARENA,a0
        bcc     .failed                 ; the program must sit below the arena
        lea     fixture_palette,a0
        bsr     pg_videl_begin
        tst.l   d0
        bne     .failed
        bsr     load_input
        movea.l #INPUT_BASE,a5
        movea.l #OUTPUT_BASE,a6
        move.l  (a5)+,d7
        subq.l  #1,d7
        move.l  d7,remaining
.case:
        move.l  (a5)+,d0                ; caseBytes
        lea     (a5,d0.l),a0
        move.l  a0,next_case
        bsr     clear_arena
        bsr     load_screen
        move.l  (a5)+,d5                ; windows
        move.l  d5,nwin
        lea     wins,a4
        subq.l  #1,d5
.win:
        move.l  (a5)+,d0
        move.l  (a5)+,d1
        move.l  d0,(a4)+
        move.l  d1,(a4)+
        movea.l #ARENA,a1
        adda.l  d0,a1
        bsr     copy_in
        dbra    d5,.win
        move.l  (a5)+,d5                ; resource shapes
        clr.w   shape_index
        subq.l  #1,d5
.shape:
        movea.l (a5)+,a3                ; target virtual image address
        move.l  (a5)+,d4                ; original file length
        lea     shape_paths,a0
        move.w  shape_index,d0
        add.w   d0,d0
        add.w   d0,d0
        movea.l (a0,d0.w),a0
        addq.w  #1,shape_index
        clr.w   -(sp)
        move.l  a0,-(sp)
        move.w  #$3d,-(sp)
        trap    #1
        addq.l  #8,sp
        tst.l   d0
        bmi     .failed
        move.w  d0,shape_handle
        move.l  a3,-(sp)
        move.l  d4,-(sp)
        move.w  shape_handle,-(sp)
        move.w  #$3f,-(sp)
        trap    #1
        lea     12(sp),sp
        cmp.l   d4,d0
        bne     .failed
        move.w  shape_handle,-(sp)
        move.w  #$3e,-(sp)
        trap    #1
        addq.l  #4,sp
        tst.l   d0
        bne     .failed
        dbra    d5,.shape
; Produce the descriptor and four records with target startup code in a
; separate scratch arena. Only those verified fields are copied into the
; captured pre-compose arena; unrelated captured runtime state is preserved.
        lea     startup_scratch,a0
        bsr     sub_0001039E_graphics
        lea     startup_scratch,a0
        adda.l  #$c61c,a0
        movea.l #$1ec61c,a1
        move.l  #100,d0
        bsr     copy_generated
        lea     startup_scratch,a0
        adda.l  #$c3c4,a0
        movea.l #$1ec3c4,a1
        move.l  #20,d0
        bsr     copy_generated
        lea     startup_scratch,a0
        adda.l  #$28ee6,a0
        movea.l #$208ee6,a1
        move.l  #2,d0
        bsr     copy_generated
        lea     startup_scratch,a0
        adda.l  #$28eea,a0
        movea.l #$208eea,a1
        move.l  #1,d0
        bsr     copy_generated
        lea     startup_scratch,a0
        adda.l  #$ccbc,a0
        movea.l #$1eccbc,a1
        move.l  #1,d0
        bsr     copy_generated
; The generated x86 routine dereferences a native pointer. Encode the actual
; target back-buffer address in LE; normalize to DOS only for final comparison.
        lea     pg_backbuffer_pixels,a0
        move.l  a0,d0
        movea.l #$1ec3c4,a1
        bsr     store_le32
        movea.l (a5)+,a3                ; captured DOS pixel pointer
        cmpa.l  #$21cb5d,a3
        bne     screen_failed
        lea     pg_backbuffer_pixels,a3
        move.l  (a5)+,reg_stride
        move.l  (a5)+,d0                ; regionStart
        lea     (a3,d0.l),a3
        move.l  a3,reg_ptr
        move.l  (a5)+,reg_w
        move.l  (a5)+,reg_h
; Generate the full pre-compose image from the shipped CAMPMAP resource.
; The selected flag draw supplies the observed later pixel changes.
        bsr     load_campmap
        movem.l d0-d7/a0-a6,-(sp)
        movea.l #ARENA,a0
        movea.l #$1ec61c,a1
        lea     campmap_image,a2
        moveq   #0,d0
        moveq   #0,d1
        moveq   #0,d2
        bsr     sub_00058AB4
        movem.l (sp)+,d0-d7/a0-a6
        bsr     load_flags
; Seed rows 5..7 from the captured later graphics state, then allocate the
; selected flag viewport with the target startup rectangle allocator. Earlier
; rows 0..4 were already generated by target graphics startup.
        movea.l #$1ec680,a0
        lea     startup_scratch,a1
        adda.l  #$c680,a1
        move.l  #60,d0
        bsr     copy_generated
        movea.l #$1ecc4b,a0
        lea     startup_scratch,a1
        adda.l  #$cc4b,a1
        move.l  #3,d0
        bsr     copy_generated
        movem.l d0-d7/a0-a6,-(sp)
        lea     startup_scratch,a6
        move.l  #340,d0
        move.l  #127,d1
        move.l  #360,d2
        move.l  #140,d3
        bsr     pg_backbuffer_rectangle
        cmpi.l  #8,d0
        bne     screen_failed
        bsr     write_flag_viewport
        movem.l (sp)+,d0-d7/a0-a6
        movem.l d0-d7/a0-a6,-(sp)
        movea.l #ARENA,a0
        lea     startup_scratch,a1
        adda.l  #$c6bc,a1
        lea     flags_image,a2
        moveq   #15,d0
        moveq   #-20,d1
        moveq   #-36,d2
        bsr     sub_00058AB4
        movem.l (sp)+,d0-d7/a0-a6
        clr.l   present_count
        clr.l   present_log
        clr.l   present_log+4
        move.l  a5,save_a5
        move.l  a6,save_a6
        movea.l #ARENA,a0
        bsr     sub_00014BF6
; DOS comparison view only: restore captured virtual pixel pointer.
        move.l  #$21cb5d,d0
        movea.l #$1ec3c4,a1
        bsr     store_le32
        movea.l save_a6,a6
        movea.l save_a5,a5
        ; outputs: windows after, bitmap region after, present log, present count
        lea     wins,a4
        move.l  nwin,d5
        subq.l  #1,d5
.wout:
        move.l  (a4)+,d0
        move.l  (a4)+,d1
        lea     ARENA,a1
        adda.l  d0,a1
        bsr     copy_out
        dbra    d5,.wout
        movea.l reg_ptr,a1
        bsr     region_out
        lea     present_log,a1
        moveq   #7,d0
.plog:
        move.b  (a1)+,(a6)+
        dbra    d0,.plog
        move.l  present_count,d0
        bsr     write_u32_le
        movea.l next_case,a5
        subq.l  #1,remaining
        bpl     .case
        bsr     write_output
        bsr     write_screen
        bsr     write_video_header
; Hold the active Videl frame for debugger inspection; restore on key.
        move.w  #8,-(sp)
        trap    #1
        addq.l  #2,sp
        bsr     pg_videl_end
        clr.w   -(sp)
        move.w  #$4c,-(sp)
        trap    #1
.failed:
        move.w  #1,-(sp)
        move.w  #$4c,-(sp)
        trap    #1

; present boundary stub: logs AL of every call (the DOS function is not translated).
boundary_sub_000481AB:
        movem.l d0-d7/a0-a6,-(sp)
        move.l  d0,d5
        andi.l  #$ff,d5
        move.l  present_count,d7
        cmpi.l  #8,d7
        bcc     .log_full
        lea     present_log,a1
        move.b  d5,(a1,d7.w)
.log_full:
        addq.l  #1,d7
        move.l  d7,present_count
; Four bytes are temporarily normalized only while the target adapter runs.
; The translated DOS body and subsequent output keep the captured DOS pointer.
        movea.l #$1ec3c4,a3
        move.l  (a3),-(sp)
        clr.b   (a3)
        clr.b   1(a3)
        move.b  #$27,2(a3)
        clr.b   3(a3)
        move.l  d5,d0
        mulu.w  #20,d0
        movea.l #$1ec61c,a4
        adda.l  d0,a4
        lea     4(a4),a0
        bsr     pg_present_le32
        move.l  d0,d1
        lea     8(a4),a0
        bsr     pg_present_le32
        move.l  d0,d2
        lea     12(a4),a0
        bsr     pg_present_le32
        move.l  d0,d3
        lea     16(a4),a0
        bsr     pg_present_le32
        move.l  d0,d4
        move.l  d5,d0
        movea.l #ARENA,a0
        movea.l #SCREEN_BASE,a1
        bsr     pg_present_viewport
        tst.l   d0
        bne     screen_failed
        move.l  (sp)+,(a3)
        movea.l #SCREEN_BASE,a0
        bsr     pg_videl_show
        bsr     write_step_video
        bsr     write_step_screen
        movem.l (sp)+,d0-d7/a0-a6
        rts
screen_failed:
        move.w #6,-(sp)
        move.w #$4c,-(sp)
        trap #1
load_campmap:
        movem.l d0-d7/a0-a6,-(sp)
        clr.w -(sp)
        pea campmap_path
        move.w #$3d,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi screen_failed
        move.w d0,shape_handle
        pea campmap_image
        move.l #146648,-(sp)
        move.w shape_handle,-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #146648,d0
        bne screen_failed
        move.w shape_handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne screen_failed
        movem.l (sp)+,d0-d7/a0-a6
        rts
load_flags:
        movem.l d0-d7/a0-a6,-(sp)
        clr.w -(sp)
        pea flags_path
        move.w #$3d,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi screen_failed
        move.w d0,shape_handle
        pea flags_image
        move.l #7035,-(sp)
        move.w shape_handle,-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #7035,d0
        bne screen_failed
        move.w shape_handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne screen_failed
        movem.l (sp)+,d0-d7/a0-a6
        rts
; Write target-produced viewport row and owner byte for independent comparison.
write_flag_viewport:
        lea startup_scratch,a0
        adda.l #$c6bc,a0
        lea flag_record,a1
        moveq #19,d0
.copy:
        move.b (a0)+,(a1)+
        dbra d0,.copy
        lea startup_scratch,a0
        adda.l #$cc4e,a0
        move.b (a0),(a1)
        clr.w -(sp)
        pea flag_record_path
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi screen_failed
        move.w d0,shape_handle
        pea flag_record
        move.l #21,-(sp)
        move.w shape_handle,-(sp)
        move.w #$40,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #21,d0
        bne screen_failed
        move.w shape_handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne screen_failed
        rts
; Fixture-specific translation from the adapter's target logical back-buffer
; pointer to the DOS-addressed physical bitmap staged by this fixture.
pg_bitmap_address:
        cmpi.l #$270000,d0
        bne screen_failed
        lea pg_backbuffer_pixels,a0
        rts
; Load the captured first present-entry screen into a non-overlapping buffer.
load_screen:
        movem.l d0-d7/a0-a6,-(sp)
        clr.w -(sp)
        pea screen_in_name
        move.w #$3d,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi screen_failed
        move.w d0,screen_handle
        pea SCREEN_BASE
        move.l #307200,-(sp)
        move.w screen_handle,-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #307200,d0
        bne screen_failed
        move.w screen_handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne screen_failed
        movem.l (sp)+,d0-d7/a0-a6
        rts
; Fixture-only snapshot of the active planar buffer after each copy.
write_step_video:
        move.l present_count,d0
        subq.l #1,d0
        cmpi.l #3,d0
        bhi screen_failed
        add.w d0,d0
        add.w d0,d0
        lea video_step_names,a0
        movea.l (a0,d0.w),a0
        clr.w -(sp)
        move.l a0,-(sp)
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi screen_failed
        move.w d0,screen_handle
        move.l pg_videl_fb,-(sp)
        move.l #307200,-(sp)
        move.w screen_handle,-(sp)
        move.w #$40,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #307200,d0
        bne screen_failed
        move.w screen_handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne screen_failed
        rts
write_video_header:
        move.w #2,-(sp)
        trap #14
        addq.l #2,sp
        move.l d0,video_header
        move.w #-1,-(sp)
        move.w #88,-(sp)
        trap #14
        addq.l #4,sp
        move.w d0,video_header+4
        move.w pg_videl_monitor,video_header+6
        clr.w -(sp)
        pea video_header_name
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi screen_failed
        move.w d0,screen_handle
        pea video_header
        move.l #8,-(sp)
        move.w screen_handle,-(sp)
        move.w #$40,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #8,d0
        bne screen_failed
        move.w screen_handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        rts
; Fixture-only snapshots after each target viewport copy.
write_step_screen:
        move.l present_count,d0
        subq.l #1,d0
        cmpi.l #3,d0
        bhi screen_failed
        add.w d0,d0
        add.w d0,d0
        lea screen_step_names,a0
        movea.l (a0,d0.w),a0
        clr.w -(sp)
        move.l a0,-(sp)
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi screen_failed
        move.w d0,screen_handle
        pea SCREEN_BASE
        move.l #307200,-(sp)
        move.w screen_handle,-(sp)
        move.w #$40,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #307200,d0
        bne screen_failed
        move.w screen_handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne screen_failed
        rts
write_screen:
        clr.w -(sp)
        pea screen_out_name
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi screen_failed
        move.w d0,screen_handle
        pea SCREEN_BASE
        move.l #307200,-(sp)
        move.w screen_handle,-(sp)
        move.w #$40,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #307200,d0
        bne screen_failed
        move.w screen_handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        rts

; Fixture-only bytewise copying and little-endian store helpers.
copy_generated:
        move.b (a0)+,(a1)+
        subq.l #1,d0
        bne copy_generated
        rts
store_le32:
        move.l d0,d7
        move.b d7,(a1)+
        lsr.l #8,d7
        move.b d7,(a1)+
        lsr.l #8,d7
        move.b d7,(a1)+
        lsr.l #8,d7
        move.b d7,(a1)
        rts
; copy_in: a1 = destination, d1 = length, a5 = source (advanced past the even-padded bytes)
copy_in:
        tst.l   d1
        beq     .pad
        move.l  d1,d0
.l:
        move.b  (a5)+,(a1)+
        subq.l  #1,d0
        bne     .l
.pad:
        btst    #0,d1
        beq     .done
        addq.l  #1,a5
.done:
        rts
; copy_out: a1 = source, d1 = length, a6 = output
copy_out:
        tst.l   d1
        beq     .done
        move.l  d1,d0
.l:
        move.b  (a1)+,(a6)+
        subq.l  #1,d0
        bne     .l
.done:
        rts
; region_in / region_out: rows of reg_w bytes, reg_h rows, reg_stride apart, a1 = first byte
region_in:
        move.l  reg_h,d5
        subq.l  #1,d5
.row:
        move.l  reg_w,d0
        subq.l  #1,d0
.px:
        move.b  (a5)+,(a1)+
        dbra    d0,.px
        adda.l  reg_stride,a1
        suba.l  reg_w,a1
        dbra    d5,.row
        move.l  reg_w,d0
        mulu.w  reg_h+2,d0
        btst    #0,d0
        beq     .done
        addq.l  #1,a5
.done:
        rts
region_out:
        move.l  reg_h,d5
        subq.l  #1,d5
.row:
        move.l  reg_w,d0
        subq.l  #1,d0
.px:
        move.b  (a1)+,(a6)+
        dbra    d0,.px
        adda.l  reg_stride,a1
        suba.l  reg_w,a1
        dbra    d5,.row
        rts
clear_arena:
        movea.l #ARENA,a0
        move.l  #(ARENA_END-ARENA)/4-1,d0
        moveq   #0,d1
.l:
        move.l  d1,(a0)+
        subq.l  #1,d0
        bpl     .l
        rts
; N/A - harness file and byte-order adapters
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
        move.l  #$60000,-(sp)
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
        include "viewport-present.s"
        include "c2p.s"
        include "videl-adapter.s"
        include "geometry.s"
        include "startup-viewport.s"
        include "graphics-boot.s"
        include "compose.s"
pg_viewport_unproven: bra screen_failed

        section data,data
video_header_name: dc.b "VIDHDR.OUT",0
video_step_1: dc.b "VPL1.OUT",0
video_step_2: dc.b "VPL2.OUT",0
video_step_3: dc.b "VPL3.OUT",0
video_step_4: dc.b "VPL4.OUT",0
        even
video_step_names: dc.l video_step_1,video_step_2,video_step_3,video_step_4
fixture_palette: incbin "palette.bin"
        even
screen_in_name: dc.b "SCRIN.BIN",0
screen_out_name: dc.b "SCREEN.OUT",0
screen_step_1: dc.b "SCN1.OUT",0
screen_step_2: dc.b "SCN2.OUT",0
screen_step_3: dc.b "SCN3.OUT",0
screen_step_4: dc.b "SCN4.OUT",0
        even
screen_step_names: dc.l screen_step_1,screen_step_2,screen_step_3,screen_step_4
shape_paths: dc.l shape_right,shape_top,shape_left,shape_bottom
shape_right: dc.b "DAT\RIGHT.SHP",0
shape_top: dc.b "DAT\TOP.SHP",0
shape_left: dc.b "DAT\LEFT.SHP",0
shape_bottom: dc.b "DAT\BOTTOM.SHP",0
campmap_path: dc.b "DAT\CAMPMAP.SHP",0
flags_path: dc.b "DAT\FLAGS.SHP",0
flag_record_path: dc.b "FLAGREC.OUT",0
        even
in_name:  dc.b "COMPIN.BIN",0
out_name: dc.b "COMPOUT.BIN",0
        even
        section bss,bss
        even
shape_index: ds.w 1
shape_handle: ds.w 1
screen_handle: ds.w 1
        even
video_header: ds.b 8
startup_scratch: ds.b $33240
        even
pg_backbuffer_pixels: ds.b 307200
campmap_image: ds.b 146648
flags_image: ds.b 7035
        even
flag_record: ds.b 21
        even
handle:        ds.w 1
remaining:     ds.l 1
next_case:     ds.l 1
nwin:          ds.l 1
save_a5:       ds.l 1
save_a6:       ds.l 1
result_size:   ds.l 1
reg_ptr:       ds.l 1
reg_stride:    ds.l 1
reg_w:         ds.l 1
reg_h:         ds.l 1
present_count: ds.l 1
present_log:   ds.b 8
wins:          ds.l 32
stack:         ds.b 8192
stack_end:
program_end:   ds.b 2
