# The disk's first sector: reads KERNEL.SYS, which lies in one piece, to 0060:0000 and starts it as
# FreeDOS's own boot sector does: BL = the drive, SS:BP = 1FE0:7C00 with the partition's first sector.
.code16
.intel_syntax noprefix
.globl _start
_start: cli
        xor ax,ax
        mov ds,ax
        mov ax,0x3000                   # out of the way
        mov es,ax
        mov ss,ax
        mov sp,0x7c00
        sti
        cld
        mov si,sp
        mov di,sp
        mov cx,256
        rep movsw
        ljmp 0x3000,0x7c00+away-_start
away:   mov ax,0x1fe0
        mov es,ax
        mov bx,0x7c00
        mov eax,63
        call sector
        mov ax,0x60
        mov es,ax
        mov cx,cs:[count+0x7c00]
        mov eax,cs:[first+0x7c00]
1:      xor bx,bx
        call sector
        inc eax
        mov dx,es
        add dx,32
        mov es,dx
        loop 1b
        mov ax,0x1fe0
        mov ds,ax
        cli
        mov ss,ax
        mov bp,0x7c00
        lea sp,[bp-0x60]
        sti
        mov es,ax
        mov bl,0x80
        ljmp 0x60,0
# eax = sector -> es:bx
sector: pushad
        push bx
        xor edx,edx
        mov ecx,63
        div ecx
        mov cl,dl
        inc cl
        xor edx,edx
        mov ebx,16
        div ebx
        mov dh,dl
        mov dl,0x80
        mov ch,al
        shl ah,6
        or cl,ah
        pop bx
        mov ax,0x0201
        int 0x13
        jc 2f
        popad
        ret
2:      mov ax,0x0e21
        int 0x10
        hlt
        jmp 2b
        .org 0x1b0
count:  .word 0
first:  .long 0
        .org 0x1fe
        .byte 0x55,0xaa
