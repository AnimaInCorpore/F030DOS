# UWTAP.COM - a resident recorder for the DOS oracle.
#
# work/dos_tap.py replaces the three-byte prologue `push bp / mov bp,sp` of
# chosen functions in a COPY of UW2.EXE by `int 80h+id / nop`.  This program
# owns those vectors.  Each hit writes one record to C:\TAP.LOG, carries out
# the prologue it replaced and goes on in the function, so the game's own
# code, stack and registers are otherwise untouched.  The timer interrupt is
# masked while a record is written: the game's clock stands still for it.
#
# It can also be the mouse: with a script in `mice` it answers INT 33h as the
# driver would, functions 0, 3 and 0Bh, the only ones the game calls.  What the
# game read from the mouse and every key it took from its ring become records
# of their own, written at the next hit.
#
# Assemble: as --32, objcopy -O binary (work/dos_tap.py does both).
        .code16
        .intel_syntax noprefix
        .text
        .org 0
.set    ORG, 0x100
.set    HOOKS, 64
.set    F_PAL, 1                # append the 768 palette bytes at DS:[219Ch]
.set    F_DIRTY, 2              # the picture may have changed
.set    F_SCREEN, 4             # if dirty: append registers, DAC and planes
.set    F_ARGS, 8               # log eight words at the first far argument
.set    F_LAST, 16              # count down, then close the log
.set    F_QUIET, 32             # log only when dirty

start:  jmp     install

sig:    .ascii  "UWTAPCFG"
flags:  .fill   HOOKS,1,0
last:   .word   1               # F_LAST hits before the log is closed
max_dumps: .word 0              # 0: no limit
planes: .word   0x8000          # bytes of each plane in a screen record
setid:  .word   0xff,0xff       # these functions get another first argument
setval: .word   0,0             # ... on their first call
mice:   .fill   16*5,2,0xffff   # tick (long), way x, way y, buttons
        .long   0xffffffff

rec:                            # the record head, 48 bytes
r_mag:  .ascii  "TP"
r_id:   .byte   0
r_kind: .byte   0
r_tick: .long   0
r_ret:  .word   0,0
r_ax:   .word   0
r_bx:   .word   0
r_cx:   .word   0
r_dx:   .word   0
r_arg:  .fill   8,2,0
r_bios: .long   0
r_len:  .long   0
r_seq:  .long   0
rec_end:

video:  .fill   8,1,0           # CRTC 0C 0D 13 18 07 09, pel pan, map read
dac:    .fill   768,1,0
v_ip:   .word   0
v_cs:   .word   0
v_ss:   .word   0
v_sp:   .word   0
v_ds:   .word   0
v_psp:  .word   0
my_psp: .word   0
handle: .word   -1
dirty:  .byte   1
pic:    .byte   0
gc_i:   .byte   0
gc_m:   .byte   0
pending: .byte  0               # 1: the mouse, 2: a key
m_tick: .long   0
m_data: .word   0,0,0
k_tick: .long   0
k_data: .word   0,0,0
buttons: .word  0
next:   .word   mice+ORG
name:   .asciz  "C:\\TAP.LOG"
ended:  .asciz  "C:\\TAP.END"

        .altmacro
        .macro  stub n
        push    ax
        mov     al,\n
        .byte   0xe9                    # always the long form: stubs are equal
        .word   common-(.+2)
        .endm
stubs:
        .set    i,0
        .rept   HOOKS
        stub    %i
        .set    i,i+1
        .endr
stubs_end:

# stack here: AX IP CS FL [far return] arguments
common: mov     cs:[r_id+ORG],al
        pop     ax
        mov     cs:[r_ax+ORG],ax
        mov     cs:[r_bx+ORG],bx
        mov     cs:[r_cx+ORG],cx
        mov     cs:[r_dx+ORG],dx
        pop     word ptr cs:[v_ip+ORG]
        pop     word ptr cs:[v_cs+ORG]
        popf                            # interrupts as the caller had them
        cli
        mov     cs:[v_ss+ORG],ss
        mov     cs:[v_sp+ORG],sp
        mov     cs:[v_ds+ORG],ds
        push    bp
        push    si
        push    di
        push    es
        push    ds
        mov     bp,sp
        mov     bx,cs
        mov     ss,bx
        mov     sp,offset stack_top+ORG
        push    bp                      # the caller's stack pointer
        in      al,0x21                 # hold the timer
        mov     ah,al
        or      al,1
        out     0x21,al
        push    ax
        sti
        cld

        mov     bl,cs:[r_id+ORG]
        xor     bh,bh
        xor     si,si
10:     cmp     cs:[setid+ORG+si],bx
        jne     11f
        mov     word ptr cs:[setid+ORG+si],0xff
        mov     ax,cs:[setval+ORG+si]
        mov     es,cs:[v_ss+ORG]
        mov     di,cs:[v_sp+ORG]
        mov     es:[di+4],ax
11:     add     si,2
        cmp     si,4
        jb      10b
        cmp     byte ptr cs:[pending+ORG],0
        je      12f
        call    notes
        mov     bl,cs:[r_id+ORG]
        xor     bh,bh
12:     mov     al,cs:[flags+ORG+bx]
        mov     cs:[r_kind+ORG],al
        test    al,F_DIRTY
        jz      1f
        mov     byte ptr cs:[dirty+ORG],1
1:      test    al,F_QUIET
        jz      2f
        cmp     byte ptr cs:[dirty+ORG],0
        jne     2f
        test    al,F_LAST               # a quiet, clean hit still counts
        jz      out_
        jmp     count
2:      cmp     word ptr cs:[handle+ORG],-1
        jne     3f
        jmp     out_
3:
# tick, caller, arguments
        les     bx,[0x2148]             # DS is DGROUP in every hooked function
        mov     ax,es:[bx]
        mov     cs:[r_tick+ORG],ax
        mov     ax,es:[bx+2]
        mov     cs:[r_tick+2+ORG],ax
        mov     es,cs:[v_ss+ORG]
        mov     si,cs:[v_sp+ORG]
        mov     ax,es:[si]
        mov     cs:[r_ret+ORG],ax
        mov     ax,es:[si+2]
        mov     cs:[r_ret+2+ORG],ax
        test    byte ptr cs:[r_kind+ORG],F_ARGS
        jz      4f
        les     si,es:[si+4]            # the first argument is a far pointer
        sub     si,4
4:      add     si,4
        mov     di,offset r_arg+ORG
        mov     cx,8
5:      mov     ax,es:[si]
        mov     cs:[di],ax
        add     si,2
        add     di,2
        loop    5b
        push    ds
        xor     ax,ax
        mov     ds,ax
        mov     ax,[0x46c]
        mov     cs:[r_bios+ORG],ax
        mov     ax,[0x46e]
        mov     cs:[r_bios+2+ORG],ax
        pop     ds

        mov     byte ptr cs:[pic+ORG],0
        mov     word ptr cs:[r_len+ORG],0
        mov     word ptr cs:[r_len+2+ORG],0
        test    byte ptr cs:[r_kind+ORG],F_PAL
        jz      6f
        mov     word ptr cs:[r_len+ORG],768
6:      test    byte ptr cs:[r_kind+ORG],F_SCREEN
        jz      7f
        cmp     byte ptr cs:[dirty+ORG],0
        je      7f
        mov     byte ptr cs:[dirty+ORG],0
        mov     byte ptr cs:[pic+ORG],1
        mov     ax,cs:[planes+ORG]
        xor     dx,dx
        shl     ax,1
        rcl     dx,1
        shl     ax,1
        rcl     dx,1
        add     ax,776
        adc     dx,0
        mov     cs:[r_len+ORG],ax
        mov     cs:[r_len+2+ORG],dx
7:
        call    psp_in
        mov     dx,offset rec+ORG
        mov     cx,rec_end-rec
        push    ds
        push    cs
        pop     ds
        call    write
        pop     ds
        test    byte ptr cs:[r_kind+ORG],F_PAL
        jz      8f
        push    ds
        lds     dx,[0x219c]
        mov     cx,768
        call    write
        pop     ds
8:      cmp     byte ptr cs:[pic+ORG],0
        je      9f
        call    screen
9:      call    psp_out
        add     word ptr cs:[r_seq+ORG],1
        adc     word ptr cs:[r_seq+2+ORG],0

count:  test    byte ptr cs:[r_kind+ORG],F_LAST
        jz      out_
        dec     word ptr cs:[last+ORG]
        jnz     out_
        call    psp_in
        mov     bx,cs:[handle+ORG]
        mov     ah,0x3e
        int     0x21
        mov     word ptr cs:[handle+ORG],-1
        push    ds
        push    cs
        pop     ds
        mov     ah,0x3c
        xor     cx,cx
        mov     dx,offset ended+ORG
        int     0x21
        mov     bx,ax
        mov     ah,0x3e
        int     0x21
        pop     ds
        call    psp_out

out_:   cli
        pop     ax
        mov     al,ah
        out     0x21,al
        pop     bx
        mov     ss,cs:[v_ss+ORG]
        mov     sp,bx
        pop     ds
        pop     es
        pop     di
        pop     si
        pop     bp
        mov     ax,cs:[r_ax+ORG]
        mov     bx,cs:[r_bx+ORG]
        mov     cx,cs:[r_cx+ORG]
        mov     dx,cs:[r_dx+ORG]
        push    bp                      # the prologue the hook replaced
        mov     bp,sp
        sti
        ljmp    cs:[v_ip+ORG]

# the records of what the game read meanwhile
notes:  push    ds
        push    es
        push    cs
        pop     ds
        push    cs
        pop     es
        cmp     word ptr [handle+ORG],-1
        je      9f
        call    psp_in
        test    byte ptr [pending+ORG],1
        jz      1f
        mov     al,31
        mov     si,offset m_tick+ORG
        call    note
1:      test    byte ptr [pending+ORG],2
        jz      2f
        mov     al,60
        mov     si,offset k_tick+ORG
        call    note
2:      call    psp_out
9:      mov     byte ptr [pending+ORG],0
        pop     es
        pop     ds
        ret
note:   push    word ptr [r_id+ORG]
        mov     [r_id+ORG],al
        mov     byte ptr [r_kind+ORG],0
        mov     di,offset r_tick+ORG
        movsw
        movsw
        mov     di,offset r_arg+ORG
        movsw
        movsw
        movsw
        xor     ax,ax
        mov     [r_len+ORG],ax
        mov     [r_len+2+ORG],ax
        mov     dx,offset rec+ORG
        mov     cx,rec_end-rec
        call    write
        add     word ptr [r_seq+ORG],1
        adc     word ptr [r_seq+2+ORG],0
        pop     word ptr [r_id+ORG]
        ret

# the game's clock in BX:AX; changes DS
now:    mov     ds,cs:[v_ds+ORG]
        lds     bx,[0x2148]
        mov     ax,[bx]
        mov     bx,[bx+2]
        ret

# INT 80h+60 stands for `mov ah,[bx+10h]` at 2463Bh: BL is the key's scan code
key_hit:
        mov     ah,[bx+0x10]
        push    ax
        push    bx
        push    ds
        mov     cs:[k_data+ORG],bx
        call    now
        mov     cs:[k_tick+ORG],ax
        mov     cs:[k_tick+2+ORG],bx
        or      byte ptr cs:[pending+ORG],2
        pop     ds
        pop     bx
        pop     ax
        iret

mouse:  test    ax,ax
        jne     1f
        mov     ax,-1
        mov     bx,2
        iret
1:      cmp     ax,3
        jne     2f
        mov     bx,cs:[buttons+ORG]
        xor     cx,cx
        xor     dx,dx
        iret
2:      cmp     ax,0x0b
        jne     5f
        push    ax
        push    bx
        push    si
        push    ds
        xor     cx,cx
        xor     dx,dx
        call    now
        mov     si,cs:[next+ORG]
        cmp     bx,cs:[si+2]
        jb      4f
        ja      3f
        cmp     ax,cs:[si]
        jb      4f
3:      mov     cs:[m_tick+ORG],ax
        mov     cs:[m_tick+2+ORG],bx
        mov     cx,cs:[si+4]
        mov     dx,cs:[si+6]
        mov     ax,cs:[si+8]
        mov     cs:[buttons+ORG],ax
        mov     cs:[m_data+ORG],cx
        mov     cs:[m_data+2+ORG],dx
        mov     cs:[m_data+4+ORG],ax
        add     word ptr cs:[next+ORG],10
        or      byte ptr cs:[pending+ORG],1
4:      pop     ds
        pop     si
        pop     bx
        pop     ax
5:      iret

# our own PSP owns the log's handle
psp_in: mov     ah,0x62
        int     0x21
        mov     cs:[v_psp+ORG],bx
        mov     bx,cs:[my_psp+ORG]
        mov     ah,0x50
        int     0x21
        ret
psp_out:
        mov     bx,cs:[v_psp+ORG]
        mov     ah,0x50
        int     0x21
        ret
write:  mov     bx,cs:[handle+ORG]
        mov     ah,0x40
        int     0x21
        ret

# CRTC start, offset, line compare and pel pan, then the DAC and the planes
screen: push    ds
        push    cs
        pop     ds
        mov     dx,0x3d4
        in      al,dx
        push    ax
        mov     si,offset crtc_list+ORG
        mov     di,offset video+ORG
        mov     cx,6
1:      mov     dx,0x3d4
        mov     al,[si]
        out     dx,al
        inc     dx
        in      al,dx
        mov     [di],al
        inc     si
        inc     di
        loop    1b
        pop     ax
        mov     dx,0x3d4
        out     dx,al
        mov     dx,0x3da
        in      al,dx
        mov     dx,0x3c0
        mov     al,0x33                 # pel pan, display left on
        out     dx,al
        inc     dx
        in      al,dx
        mov     [di],al
        mov     dx,0x3da
        in      al,dx
        mov     dx,0x3c7                # the DAC as the VGA has it
        xor     al,al
        out     dx,al
        mov     dx,0x3c9
        mov     cx,768
        mov     di,offset dac+ORG
2:      in      al,dx
        mov     [di],al
        inc     di
        loop    2b
        mov     dx,offset video+ORG
        mov     cx,776
        call    write
        mov     dx,0x3ce
        in      al,dx
        mov     [gc_i+ORG],al
        mov     al,4
        out     dx,al
        inc     dx
        in      al,dx
        mov     [gc_m+ORG],al
        xor     cx,cx
3:      push    cx
        mov     dx,0x3ce
        mov     al,4
        out     dx,al
        inc     dx
        mov     al,cl
        out     dx,al
        mov     cx,cs:[planes+ORG]
        mov     ax,0xa000
        mov     ds,ax
        xor     dx,dx
        call    write
        pop     cx
        inc     cx
        cmp     cx,4
        jb      3b
        push    cs
        pop     ds
        mov     dx,0x3ce
        mov     al,4
        out     dx,al
        inc     dx
        mov     al,[gc_m+ORG]
        out     dx,al
        dec     dx
        mov     al,[gc_i+ORG]
        out     dx,al
        pop     ds
        ret
crtc_list: .byte 0x0c,0x0d,0x13,0x18,0x07,0x09

        .fill   512,1,0
        .balign 2
stack_top:

install:
        mov     ah,0x62
        int     0x21
        mov     [my_psp+ORG],bx
        mov     ah,0x3c
        xor     cx,cx
        mov     dx,offset name+ORG
        int     0x21
        jc      9f
        mov     [handle+ORG],ax
        xor     ax,ax
        mov     es,ax
        mov     di,0x80*4
        mov     ax,offset stubs+ORG
        mov     cx,HOOKS
1:      mov     es:[di],ax
        mov     es:[di+2],cs
        add     di,4
        add     ax,(stubs_end-stubs)/HOOKS
        loop    1b
        mov     word ptr es:[(0x80+60)*4],offset key_hit+ORG
        cmp     word ptr [mice+2+ORG],0xffff
        je      2f
        mov     word ptr es:[0x33*4],offset mouse+ORG
        mov     es:[0x33*4+2],cs
2:      mov     dx,(install-start+ORG+15)/16+1
        mov     ax,0x3100
        int     0x21
9:      mov     ax,0x4c01
        int     0x21
