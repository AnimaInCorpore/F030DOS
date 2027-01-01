# PGTEST.COM, for a PC: starts PANZER.EXE and plays the steps of PG.KEY, as rt/falcon/test.s does on the Falcon
# (what a step is stands there).  Built and used by box86.py.  Keys go through the keyboard controller, the mouse is
# this program's own INT 33h, and the game's questions for a key are counted at INT 21h, AH = 0B, as there.  The clock is
# the real-time clock's interrupt, 128 a second: the game leaves it alone.
# When each step was done goes to C:\TIMES.BIN, pictures to C:\SHOTx.BIN: 307200 bytes and 768 of colours.
# Target artefact: no DOS counterpart.
.code16
.intel_syntax noprefix
.set BUTTON, 422*640+594-4*65536        # the lowest button, 32 x 18 pixels, in the card's fourth 64K
.set PAUSE, 19                  # 0.15 s, as rt/falcon/test.s's TEST_PAUSE
.globl _start
_start: jmp init
steps:  .word stepbuf
ticks:  .long 0
polls:  .long 0
until:  .long 0
late:   .long 0
button: .long 0
asked:  .long 0
askedat: .long 0
pause:  .long 0
since:  .long 0
waits:  .byte 0
down:   .byte 0                 # the key is down
wants:  .byte 0                 # 1 a picture, 2 the end
shots:  .byte 0
spaces: .word 0
mx:     .word 320*8
my:     .word 240*8
x0:     .word 0
x1:     .word 639*8
y0:     .word 0
y1:     .word 479*8
mb:     .word 0
mmask:  .word 0
mcall:  .long 0
old21:  .long 0
oldss:  .word 0
oldsp:  .word 0
intss:  .word 0
intsp:  .word 0

int33:  cmp ax,0
        je 1f
        cmp ax,0x21
        je 1f
        cmp ax,3
        je 2f
        cmp ax,0x0c
        je 3f
        cmp ax,4                # the game puts the pointer to the middle of the map itself
        je 4f
        cmp ax,7
        je 7f
        cmp ax,8
        je 8f
        iret
4:      mov cs:[mx],cx
        mov cs:[my],dx
        call inside
        iret
7:      mov cs:[x0],cx
        mov cs:[x1],dx
        call inside
        iret
8:      mov cs:[y0],cx
        mov cs:[y1],dx
        call inside
        iret
1:      mov ax,0xffff
        mov bx,2
        iret
2:      mov bx,cs:[mb]
        mov cx,cs:[mx]
        mov dx,cs:[my]
        iret
3:      mov cs:[mmask],cx
        mov cs:[mcall],dx
        mov cs:[mcall+2],es
        iret

inside: push ax
        mov ax,cs:[mx]
        cmp ax,cs:[x0]
        jge 1f
        mov ax,cs:[x0]
1:      cmp ax,cs:[x1]
        jle 1f
        mov ax,cs:[x1]
1:      mov cs:[mx],ax
        mov ax,cs:[my]
        cmp ax,cs:[y0]
        jge 1f
        mov ax,cs:[y0]
1:      cmp ax,cs:[y1]
        jle 1f
        mov ax,cs:[y1]
1:      mov cs:[my],ax
        pop ax
        ret

int21:  cmp ah,0x0b
        jne 1f
        inc dword ptr cs:[polls]
        cmp byte ptr cs:[wants],0
        jne 2f
1:      jmp dword ptr cs:[old21]
2:      cli                     # DOS is not at work now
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
        jmp 1b
finish: lea dx,[name_times]
        call create
        lea dx,[times]
        mov cx,timesend-times
        mov ah,0x40
        int 0x21
        mov ah,0x3e
        int 0x21
        mov ah,0x0d
        int 0x21
        lea si,[magic]          # 86Box's unit tester knows a way out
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
create: mov ah,0x3c
        xor cx,cx
        int 0x21
        mov bx,ax
        ret

picture: inc byte ptr [shots]
        mov al,[shots]
        add al,'a'-1
        mov [name_shot+7],al
        lea dx,[name_shot]
        call create
        mov dx,0x3cd
        in al,dx
        push ax
        xor si,si               # 32K a time
1:      mov ax,si
        shr ax,1
        mov ah,al
        shl ah,4
        or al,ah
        mov dx,0x3cd
        out dx,al
        mov ax,si
        and ax,1
        shl ax,15
        mov dx,ax
        mov cx,32768
        cmp si,9
        jne 2f
        mov cx,307200-9*32768
2:      push ds
        mov ax,0xa000
        mov ds,ax
        mov ah,0x40
        int 0x21
        pop ds
        inc si
        cmp si,10
        jb 1b
        pop ax
        mov dx,0x3cd
        out dx,al
        mov dx,0x3c7
        xor al,al
        out dx,al
        mov dx,0x3c9
        mov cx,768
        lea di,[colours]
3:      in al,dx
        mov [di],al
        inc di
        loop 3b
        lea dx,[colours]
        mov cx,768
        mov ah,0x40
        int 0x21
        mov ah,0x3e
        int 0x21
        ret

int70:  push ax
        mov al,0x0c
        out 0x70,al
        in al,0x71
        mov cs:[intss],ss
        mov cs:[intsp],sp
        mov ax,cs
        mov ss,ax
        lea sp,[intstack]
        pushad
        push ds
        push es
        push cs
        pop ds
        cld
        inc dword ptr [ticks]
        mov eax,[polls]
        cmp eax,[asked]
        je 2f
        mov [asked],eax
        mov eax,[ticks]
        mov ebx,eax
        xchg ebx,[askedat]
        sub eax,ebx
        cmp eax,PAUSE
        jb 2f
        mov eax,[ticks]
        mov [pause],eax
2:      cmp byte ptr [wants],0
        jne 1f
        call step
1:      pop es
        pop ds
        popad
        mov ss,cs:[intss]
        mov sp,cs:[intsp]
        mov al,0x20
        out 0xa0,al
        out 0x20,al
        pop ax
        iret

step:   mov si,[steps]
        movzx ebx,word ptr [si+2]
        mov ax,[si]
        cmp ax,0
        je s_end
        dec ax
        je s_ticks
        dec ax
        je s_polls
        dec ax
        je s_key
        dec ax
        je s_mouse
        dec ax
        je s_picture
        dec ax
        je s_button
# as there: the time of this step is the end of the last pause
        call hundredths
        mov eax,[ticks]
        cmp byte ptr [waits],0
        jne 1f
        mov byte ptr [waits],1
        mov [since],eax
        push ebx
        movzx ebx,word ptr [si+4]
        call hundredths
        mov eax,[ticks]
        add ebx,eax
        mov [late],ebx
        pop ebx
1:      cmp eax,[late]
        jns 3f
        mov edx,eax
        sub edx,[askedat]
        cmp edx,PAUSE
        jae rts
        mov edx,[pause]
        cmp edx,[since]
        jns 2f
        mov edx,[since]
2:      sub eax,edx
        cmp eax,ebx
        jb rts
3:      mov byte ptr [waits],0
        call done
        mov eax,[pause]
        mov [times+di],eax
        jmp step
s_end:  mov byte ptr [wants],2
        ret
s_picture: call done
        mov byte ptr [wants],1
        ret
s_ticks: call hundredths
        mov eax,[ticks]
        jmp wait
s_polls: cmp byte ptr [waits],0
        jne 1f
        push ebx
        movzx ebx,word ptr [si+4]
        call hundredths
        add ebx,[ticks]
        mov [late],ebx
        pop ebx
1:      mov eax,[ticks]
        cmp eax,[late]
        js 2f
        mov eax,[until]         # so be it
        cmp byte ptr [waits],0
        jne wait
2:      mov eax,[polls]
wait:   cmp byte ptr [waits],0
        jne 1f
        mov byte ptr [waits],1
        add ebx,eax
        mov [until],ebx
1:      cmp eax,[until]
        js rts
        mov byte ptr [waits],0
next:   call done
        jmp step
rts:    ret
# ebx: hundredths of a second as ticks
hundredths: shl ebx,7
        mov eax,ebx
        xor edx,edx
        mov ecx,100
        div ecx
        mov ebx,eax
        ret
done:   mov di,[steps]
        mov eax,[ticks]
        sub di,offset stepbuf
        shr di,1
        mov [times+di],eax
        add word ptr [steps],8
        ret
s_key:  mov al,[si+3]
        call key
        jnz rts
        jmp next
# al = scan code: down, and at the next tick up.  Zero: that is done
key:    xor byte ptr [down],0x80
        jnz 1f
        or al,0x80
1:      mov bl,al
        call empty
        mov al,0xd2
        out 0x64,al
        call empty
        mov al,bl
        out 0x60,al
        call empty
        cmp byte ptr [down],0
        ret
empty:  mov cx,20000
1:      in al,0x64
        test al,2
        loopnz 1b
        ret
s_mouse: shl bx,3
        mov [mx],bx
        mov bx,[si+4]
        shl bx,3
        mov [my],bx
        call inside
        mov bx,[si+6]
        mov ax,1                # moved; 2 pressed, 4 let go
        cmp bx,[mb]
        je 1f
        mov al,3
        ja 1f
        mov al,5
1:      mov [mb],bx
        test ax,[mmask]
        jz next
        mov cx,[mx]
        mov dx,[my]
        push ds
        call dword ptr [mcall]
        pop ds
        jmp next
s_button: mov dx,0x3cd
        in al,dx
        push ax
        mov al,0x44
        out dx,al
        push ds
        mov ax,0xa000
        mov ds,ax
        mov di,BUTTON
        xor eax,eax
        mov dx,18
1:      mov cx,8
2:      rol eax,1
        add eax,[di]
        add di,4
        loop 2b
        add di,640-32
        dec dx
        jnz 1b
        pop ds
        mov edi,eax
        pop ax
        mov dx,0x3cd
        out dx,al
        cmp bx,0
        jne 3f
        mov [button],edi
        jmp next
3:      cmp byte ptr [down],0
        jne 5f
        cmp edi,[button]
        je 6f
        cmp byte ptr [waits],0
        jne 4f
        mov byte ptr [waits],1
        mov word ptr [spaces],0
        jmp 7f
4:      mov eax,[ticks]
        cmp eax,[until]
        js rts
        inc word ptr [spaces]
        mov ax,[spaces]
        cmp ax,[si+4]
        ja 6f
5:      mov al,0x39
        call key
        jnz rts
        mov si,[steps]
        movzx ebx,word ptr [si+2]
7:      call hundredths
        add ebx,[ticks]
        mov [until],ebx
        ret
6:      mov byte ptr [waits],0
        jmp next

name_times: .asciz "C:\\TIMES.BIN"
name_shot: .asciz "C:\\SHOTx.BIN"
name_steps: .asciz "PG.KEY"
name_game: .asciz "PANZER.EXE"
tail:   .byte 0,13
        .balign 2
params: .word 0,tail,0,0x5c,0,0x6c,0

init:   lea sp,[stacktop]
        mov bx,(endall-_start+0x100+15)>>4
        mov ah,0x4a
        int 0x21
        lea di,[times]
        mov cx,endall-times-256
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
        mov ax,0x3521
        int 0x21
        mov [old21],bx
        mov [old21+2],es
        lea dx,[int21]
        mov ax,0x2521
        int 0x21
        lea dx,[int33]
        mov ax,0x2533
        int 0x21
        lea dx,[int70]
        mov ax,0x2570
        int 0x21
        cli
        mov al,0x0a
        out 0x70,al
        mov al,0x29             # 128 a second
        out 0x71,al
        mov al,0x0b
        out 0x70,al
        in al,0x71
        or al,0x40
        mov ah,al
        mov al,0x0b
        out 0x70,al
        mov al,ah
        out 0x71,al
        mov al,0x0c
        out 0x70,al
        in al,0x71
        in al,0xa1
        and al,0xfe
        out 0xa1,al
        in al,0x21
        and al,0xfb
        out 0x21,al
        sti
        push cs
        pop es
        mov [params+4],cs
        mov [params+8],cs
        mov [params+12],cs
        lea bx,[params]
        lea dx,[name_game]
        mov ax,0x4b00
        int 0x21
        mov bx,cs               # the game has ended, or did not start
        mov ds,bx
        mov ss,bx
        lea sp,[stacktop]
        mov [times],ax
        jmp finish
1:      mov ax,0x4c01
        int 0x21
        .balign 4
times:  .space 2048             # a long for each of 512 steps
timesend:
colours: .space 768
stepbuf: .space 4096
stepend: .space 512
intstack: .space 1024
stacktop:
endall:
