; Selected DOS CAMPMAP draw. Fixture-only GEMDOS loading and storage.
; The generated x86-translated shape routine is not a full startup port.
        section text,code
        xdef _main
_main:
        lea stack_end,sp
        lea shape_path,a0
        lea image,a1
        move.l #146648,d4
        bsr read_file
        lea pixels_path,a0
        lea pixels,a1
        move.l #307200,d4
        bsr read_file
        lea desc,a3
        lea pixels,a0
        move.l a0,d0
        bsr put_le32
        move.l #639,d0
        bsr put_le32
        move.l #479,d0
        bsr put_le32
        moveq #0,d0
        bsr put_le32
        bsr put_le32
        lea clip,a3
        lea desc,a0
        move.l a0,d0
        bsr put_le32
        moveq #0,d0
        bsr put_le32
        bsr put_le32
        move.l #639,d0
        bsr put_le32
        move.l #479,d0
        bsr put_le32
        lea arena,a0
        lea clip,a1
        lea image,a2
        moveq #0,d0
        moveq #0,d1
        moveq #0,d2
        bsr sub_00058AB4
        lea result_path,a0
        lea pixels,a1
        move.l #307200,d4
        bsr write_file
        clr.w -(sp)
        move.w #$4c,-(sp)
        trap #1
failed:
        move.w #1,-(sp)
        move.w #$4c,-(sp)
        trap #1
read_file:
        move.l a1,buffer_ptr
        clr.w -(sp)
        move.l a0,-(sp)
        move.w #$3d,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi failed
        move.w d0,handle
        movea.l buffer_ptr,a1
        move.l a1,-(sp)
        move.l d4,-(sp)
        move.w handle,-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmp.l d4,d0
        bne failed
        bra close_file
write_file:
        move.l a1,buffer_ptr
        clr.w -(sp)
        move.l a0,-(sp)
        move.w #$3c,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi failed
        move.w d0,handle
        movea.l buffer_ptr,a1
        move.l a1,-(sp)
        move.l d4,-(sp)
        move.w handle,-(sp)
        move.w #$40,-(sp)
        trap #1
        lea 12(sp),sp
        cmp.l d4,d0
        bne failed
close_file:
        move.w handle,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne failed
        rts
put_le32:
        move.b d0,(a3)+
        lsr.l #8,d0
        move.b d0,(a3)+
        lsr.l #8,d0
        move.b d0,(a3)+
        lsr.l #8,d0
        move.b d0,(a3)+
        rts
        include "shape.s"
        section data,data
shape_path: dc.b "CAMPMAP.SHP",0
pixels_path: dc.b "PIXELS.IN",0
result_path: dc.b "PIXELS.OUT",0
        even
        section bss,bss
        even
handle: ds.w 1
buffer_ptr: ds.l 1
desc: ds.b 20
clip: ds.b 20
arena: ds.b $33240
image: ds.b 146648
pixels: ds.b 307200
stack: ds.b 8192
stack_end:
