; Selected executable selector and country-stream data seam. Host setup identifies the DOS binary; this
; bounded target reader does not authenticate it or parse LE fixups at runtime.
        section text,code
pg_read_executable_data:
        movem.l d0-d7/a0-a6,-(sp)
        clr.w -(sp)
        pea pg_executable_path
        move.w #$3d,-(sp)
        trap #1
        addq.l #8,sp
        tst.l d0
        bmi pg_resource_error
        move.w d0,d6
        clr.w -(sp)
        move.w d6,-(sp)
        move.l #$7f333,-(sp)
        move.w #$42,-(sp)
        trap #1
        lea 10(sp),sp
        cmpi.l #$7f333,d0
        bne pg_resource_error
        pea pg_executable_selectors
        move.l #15,-(sp)
        move.w d6,-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #15,d0
        bne pg_resource_error
; Load the initialized object-2 country word stream into the relocated arena.
; Offset/extent are specific to the selected hashed DOS executable.
        clr.w -(sp)
        move.w d6,-(sp)
        move.l #$bd748,-(sp)
        move.w #$42,-(sp)
        trap #1
        lea 10(sp),sp
        cmpi.l #$bd748,d0
        bne pg_resource_error
        movea.l a6,a0
        adda.l #$24a4,a0
        move.l a0,-(sp)
        move.l #1240,-(sp)
        move.w d6,-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #1240,d0
        bne pg_resource_error
; Read selected initialized object-2 filename templates, preserving unrelated
; bytes in the combined scratch window. The offsets are build-specific.
        clr.w -(sp)
        move.w d6,-(sp)
        move.l #$bc620,-(sp)
        move.w #$42,-(sp)
        trap #1
        lea 10(sp),sp
        cmpi.l #$bc620,d0
        bne pg_resource_error
        pea pg_executable_templates
        move.l #253,-(sp)
        move.w d6,-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmpi.l #253,d0
        bne pg_resource_error
        lea pg_executable_templates,a1
        movea.l a6,a0
        adda.l #$137c,a0
        moveq #16,d4
.copy_scenario_template:
        move.b (a1)+,(a0)+
        dbra d4,.copy_scenario_template
        lea pg_executable_templates+$28,a1
        movea.l a6,a0
        adda.l #$13a4,a0
        moveq #14,d4
.copy_scenario_map_template:
        move.b (a1)+,(a0)+
        dbra d4,.copy_scenario_map_template
        lea pg_executable_templates+$37,a1
        movea.l a6,a0
        adda.l #$13b3,a0
        moveq #17,d4
.copy_equipment_template:
        move.b (a1)+,(a0)+
        dbra d4,.copy_equipment_template
        lea pg_executable_templates+$ed,a1
        movea.l a6,a0
        adda.l #$1469,a0
        moveq #15,d4
.copy_map_template:
        move.b (a1)+,(a0)+
        dbra d4,.copy_map_template
; Two more initialized slices consumed by naming and class assignment.
        move.l #$bd47a,d0
        move.l #120,d1
        movea.l a6,a0
        adda.l #$21d6,a0
        bsr pg_executable_read_slice
        move.l #$bbebc,d0
        move.l #16,d1
        movea.l a6,a0
        adda.l #$c18,a0
        bsr pg_executable_read_slice
        move.l #$bdeb7,d0
        move.l #512,d1
        movea.l a6,a0
        adda.l #$2c13,a0
        bsr pg_executable_read_slice
        move.w d6,-(sp)
        move.w #$3e,-(sp)
        trap #1
        addq.l #4,sp
        tst.l d0
        bne pg_resource_error
        movem.l (sp)+,d0-d7/a0-a6
        rts
; d0=file offset, d1=length, a0=destination, d6=open GEMDOS handle.
pg_executable_read_slice:
        movem.l d2-d3/a0,-(sp)
        move.l d0,d2
        move.l d1,d3
        clr.w -(sp)
        move.w d6,-(sp)
        move.l d2,-(sp)
        move.w #$42,-(sp)
        trap #1
        lea 10(sp),sp
        cmp.l d2,d0
        bne pg_resource_error
        move.l a0,-(sp)
        move.l d3,-(sp)
        move.w d6,-(sp)
        move.w #$3f,-(sp)
        trap #1
        lea 12(sp),sp
        cmp.l d3,d0
        bne pg_resource_error
        movem.l (sp)+,d2-d3/a0
        rts
        section data,data
pg_executable_path: dc.b "EXE\PANZER.EXE",0
        even
        section bss,bss
pg_executable_selectors: ds.b 15
pg_executable_templates: ds.b 253
        even
        section text,code
