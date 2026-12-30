# UWTEST.COM, for a PC: starts UW2.EXE and plays the steps of UW2.KEY, as rt/falcon/test.s does on the
# Falcon: a step is four words, what a b c.  Built and used by box86.py.  Keys go through the keyboard controller, the mouse is this
# program's own INT 33h, drawn views are counted at 2FD68.
# Results go to C:\RESULT.TXT, pictures to C:\SHOTn.BIN: four planes of 16000 bytes and 768 of colours.
.code16
.intel_syntax noprefix
.set VIEWAT, 0x2FD68-0x2E00       # the names of the translation count from the start of the file
.set DGSEG, 0x6608
.globl _start
_start: jmp init
steps:  .word stepbuf
views:  .long 0
asked:  .long 0
until:  .long 0
nextask: .long 0
tries:  .word 0
waits:  .byte 0
hooked: .byte 0
wants:  .byte 0                 # 1 a picture, 2 the end
shots:  .byte 0
loadseg: .word 0
dgroup: .word 0
buttons: .word 0
mdx:    .word 0
mdy:    .word 0
old1c:  .long 0
oldss:  .word 0
oldsp:  .word 0
result: .word text

# the view begins: push bp / mov bp,sp are these three bytes
int61:  push bp
        mov bp,sp
        push ax
        mov ax,[bp]
        mov [bp+6],ax
        inc dword ptr cs:[views]
        pop ax
        lea sp,[bp+2]
        lea bp,[bp+6]
        sti
        retf

int33:  cmp ax,0
        je m_reset
        cmp ax,3
        je m_state
        cmp ax,0x0b
        je m_moved
        iret
m_reset: mov ax,0xffff
        mov bx,2
        mov word ptr cs:[mdx],0
        mov word ptr cs:[mdy],0
        iret
m_state: mov bx,cs:[buttons]
        mov cx,320
        mov dx,100
        iret
m_moved: inc dword ptr cs:[asked]
        cmp byte ptr cs:[hooked],0
        je m_hook
        cmp byte ptr cs:[wants],0
        jne m_wants
m_give: mov cx,cs:[mdx]
        mov dx,cs:[mdy]
        mov word ptr cs:[mdx],0
        mov word ptr cs:[mdy],0
        iret
m_hook: pusha
        push ds
        push es
        mov ah,0x62
        int 0x21
        add bx,0x10
        mov cs:[loadseg],bx
        mov ax,bx
        add ax,DGSEG
        mov cs:[dgroup],ax
        add bx,VIEWAT>>4
        mov es,bx
        mov di,VIEWAT&15
        cmp word ptr es:[di],0x8b55
        jne 1f
        cmp word ptr es:[di+2],0x6aec
        jne 1f
        mov word ptr es:[di],0x61cd
        mov byte ptr es:[di+2],0x90
        mov byte ptr cs:[hooked],1
1:      pop es
        pop ds
        popa
        jmp m_give
m_wants: cli
        mov cs:[oldss],ss
        mov cs:[oldsp],sp
        push cs
        pop ss
        lea sp,[stacktop]
        sti
        pushad
        push ds
        push es
        push cs
        pop ds
        cmp byte ptr [wants],2
        je finish
        call picture
        mov byte ptr [wants],0
        pop es
        pop ds
        popad
        cli
        mov ss,cs:[oldss]
        mov sp,cs:[oldsp]
        sti
        jmp m_give
finish: lea dx,[name_result]
        lea si,[text]
        mov cx,[result]
        sub cx,si
        call file
        mov ah,0x0d
        int 0x21
        # the unit tester's way out
        lea si,[magic]
        mov cx,7
        cld
2:      lodsb
        out 0x80,al
        loop 2b
        mov dx,0x7e0
        mov al,4
        out dx,al
        inc dx
        xor al,al
        out dx,al
3:      cli
        hlt
        jmp 3b
magic:  .byte '8','6','B','o','x',0xe0,0x07
# dx = name, si = text, cx = length
file:   push cx
        mov ah,0x3c
        xor cx,cx
        int 0x21
        pop cx
        jc 1f
        mov bx,ax
        mov dx,si
        mov ah,0x40
        int 0x21
        mov ah,0x3e
        int 0x21
1:      ret
picture: inc byte ptr [shots]
        mov al,[shots]
        add al,'a'-1
        mov [name_shot+7],al
        lea dx,[name_shot]
        mov ah,0x3c
        xor cx,cx
        int 0x21
        jc 9f
        mov bx,ax
        mov dx,0x3d4
        in al,dx
        push ax
        mov al,0x0c
        out dx,al
        inc dx
        in al,dx
        mov ah,al
        dec dx
        mov al,0x0d
        out dx,al
        inc dx
        in al,dx
        mov si,ax
        dec dx
        pop ax
        out dx,al
        mov dx,0x3ce
        in al,dx
        push ax
        mov al,4
        out dx,al
        inc dx
        in al,dx
        push ax
        dec dx
        mov al,5
        out dx,al
        inc dx
        in al,dx
        push ax
        and al,0xf7
        out dx,al
        xor di,di
1:      mov dx,0x3ce
        mov ax,di
        mov ah,al
        mov al,4
        out dx,ax
        mov cx,16000
        push ds
        mov ax,0xa000
        mov ds,ax
        mov dx,si
        mov ah,0x40
        int 0x21
        pop ds
        inc di
        cmp di,4
        jb 1b
        mov dx,0x3ce
        pop cx
        mov ah,cl
        mov al,5
        out dx,ax
        pop cx
        mov ah,cl
        mov al,4
        out dx,ax
        pop ax
        out dx,al
        mov dx,0x3c7
        xor al,al
        out dx,al
        mov dx,0x3c9
        mov cx,768
        lea di,[colours]
2:      in al,dx
        mov [di],al
        inc di
        loop 2b
        lea dx,[colours]
        mov cx,768
        mov ah,0x40
        int 0x21
        mov ah,0x3e
        int 0x21
9:      ret

int1c:  pushad
        push ds
        push es
        push cs
        pop ds
        cld
step:   cmp byte ptr [wants],0
        jne rts
        mov si,[steps]
        movzx ebx,word ptr [si+2]
        mov ax,[si]
        cmp ax,0
        je s_end
        dec ax
        je s_ticks
        dec ax
        je s_views
        dec ax
        je s_key
        dec ax
        je next                 # 4: not used
        dec ax
        je s_log
        dec ax
        je s_asked
        dec ax
        je s_picture
        dec ax
        je s_aim
        dec ax
        jne next
        mov es,[dgroup]
        mov ax,[si+4]
        cmp word ptr [si+6],0
        je 1f
        or ax,es:[bx]
1:      mov es:[bx],ax
        jmp next
s_end:  mov byte ptr [wants],2
        jmp rts
s_picture: mov byte ptr [wants],1
        add word ptr [steps],8
        jmp rts
s_ticks: push 0x40
        pop es
        mov eax,es:[0x6c]
        imul eax,eax,225
        shr eax,4               # 256 a second
        jmp wait
s_views: mov eax,[views]
        jmp wait
s_asked: mov eax,[asked]
wait:   cmp byte ptr [waits],0
        jne 1f
        mov byte ptr [waits],1
        add ebx,eax
        mov [until],ebx
1:      cmp eax,[until]
        jl rts
        mov byte ptr [waits],0
        jmp next
s_key:  call empty
        mov al,0xd2
        out 0x64,al
        call empty
        mov al,bl
        out 0x60,al
        call empty
        add word ptr [steps],8
        jmp rts                 # one a tick
s_aim:  mov eax,[asked]
        cmp eax,[nextask]
        jl rts
        mov es,[dgroup]
        mov cx,es:[0x268]
        sub bx,cx
        mov dx,199
        sub dx,es:[0x26a]
        neg dx
        add dx,[si+4]
        mov ax,bx
        or ax,dx
        je 1f
        cmp word ptr [tries],12
        je 1f
        inc word ptr [tries]
        add bx,bx
        add dx,dx
        add [mdx],bx
        add [mdy],dx
        mov eax,[asked]
        add eax,6
        mov [nextask],eax
        jmp rts
1:      mov word ptr [tries],0
        mov dword ptr [nextask],0
        mov ax,[si+6]
        mov [buttons],ax
        jmp next
s_log:  push ds
        pop es
        mov di,[result]
        mov eax,ebx
        call hex
        push 0x40
        pop fs
        mov eax,fs:[0x6c]
        call hex
        mov eax,[views]
        call hex
        xor eax,eax             # the clock's minutes and seconds
        mov al,2
        out 0x70,al
        in al,0x71
        mov ah,al
        xor al,al
        out 0x70,al
        in al,0x71
        call hex
        mov ax,0x0a0d
        stosw
        mov [result],di
next:   add word ptr [steps],8
        jmp step
rts:    pop es
        pop ds
        popad
        iret
empty:  push cx
        mov cx,20000
1:      in al,0x64
        test al,2
        loopnz 1b
        pop cx
        ret
hex:    mov cx,8
1:      rol eax,4
        push ax
        and al,15
        add al,'0'
        cmp al,'9'
        jbe 2f
        add al,39
2:      stosb
        pop ax
        loop 1b
        mov al,' '
        stosb
        ret

name_result: .asciz "C:\\RESULT.TXT"
name_shot: .asciz "C:\\SHOTx.BIN"
name_steps: .asciz "UW2.KEY"
name_game: .asciz "UW2.EXE"
tail:   .byte 0,13
        .balign 2
params: .word 0,tail,0,0x5c,0,0x6c,0

init:   lea sp,[stacktop]
        mov bx,(endall-_start+0x100+15)>>4
        mov ah,0x4a
        int 0x21
        lea di,[text]
        mov cx,endall-text
        xor al,al
        rep stosb
        lea dx,[name_steps]
        mov ax,0x3d00
        int 0x21
        jc 1f
        mov bx,ax
        lea dx,[stepbuf]
        mov cx,stepend-stepbuf-8
        mov ah,0x3f
        int 0x21
        mov ah,0x3e
        int 0x21
        mov ax,0x351c
        int 0x21
        lea dx,[int1c]
        mov ax,0x251c
        int 0x21
        lea dx,[int33]
        mov ax,0x2533
        int 0x21
        lea dx,[int61]
        mov ax,0x2561
        int 0x21
        push cs
        pop es
        mov [params+4],cs
        mov [params+8],cs
        mov [params+12],cs
        lea bx,[params]
        lea dx,[name_game]
        mov ax,0x4b00
        int 0x21
1:      mov ax,0x4c01
        int 0x21
        .balign 2
text:   .space 2048
colours: .space 768
stepbuf: .space 12288
stepend: .space 1024
stacktop:
endall:
