; ============================================================================
;  donut_noapx.asm - 3D пончик на AmmAsm, обычный x86-64 (без APX)
;
;    ./aasm donut_noapx.asm -o donut
;    ./donut
;
;  Терминал от 80x24, 256 цветов. Выход: Enter.
;  Без libc, без float: fixed-point (1.0 = 1024), только syscalls.
; ============================================================================

section .data

sintab dd 1024, 1049, 1074, 1099, 1124, 1149, 1174, 1199, 1224, 1248, 1273, 1297, 1321, 1345, 1369, 1393
sintab1 dd 1416, 1439, 1462, 1484, 1507, 1529, 1550, 1572, 1593, 1614, 1634, 1654, 1674, 1693, 1712, 1730
sintab2 dd 1748, 1766, 1783, 1799, 1816, 1831, 1846, 1861, 1875, 1889, 1902, 1915, 1927, 1939, 1950, 1960
sintab3 dd 1970, 1979, 1988, 1996, 2004, 2011, 2017, 2023, 2028, 2033, 2037, 2040, 2043, 2045, 2047, 2048
sintab4 dd 2048, 2048, 2047, 2045, 2043, 2040, 2037, 2033, 2028, 2023, 2017, 2011, 2004, 1996, 1988, 1979
sintab5 dd 1970, 1960, 1950, 1939, 1927, 1915, 1902, 1889, 1875, 1861, 1846, 1831, 1816, 1799, 1783, 1766
sintab6 dd 1748, 1730, 1712, 1693, 1674, 1654, 1634, 1614, 1593, 1572, 1550, 1529, 1507, 1484, 1462, 1439
sintab7 dd 1416, 1393, 1369, 1345, 1321, 1297, 1273, 1248, 1224, 1199, 1174, 1149, 1124, 1099, 1074, 1049
sintab8 dd 1024, 999, 974, 949, 924, 899, 874, 849, 824, 800, 775, 751, 727, 703, 679, 655
sintab9 dd 632, 609, 586, 564, 541, 519, 498, 476, 455, 434, 414, 394, 374, 355, 336, 318
sintab10 dd 300, 282, 265, 249, 232, 217, 202, 187, 173, 159, 146, 133, 121, 109, 98, 88
sintab11 dd 78, 69, 60, 52, 44, 37, 31, 25, 20, 15, 11, 8, 5, 3, 1, 0
sintab12 dd 0, 0, 1, 3, 5, 8, 11, 15, 20, 25, 31, 37, 44, 52, 60, 69
sintab13 dd 78, 88, 98, 109, 121, 133, 146, 159, 173, 187, 202, 217, 232, 249, 265, 282
sintab14 dd 300, 318, 336, 355, 374, 394, 414, 434, 455, 476, 498, 519, 541, 564, 586, 609
sintab15 dd 632, 655, 679, 703, 727, 751, 775, 800, 824, 849, 874, 899, 924, 949, 974, 999

shade    db ".,-~:;=!*#$@"
s_init   db 27, "[?1049h", 27, "[?25l", 27, "[2J"
s_exit   db 27, "[0m", 27, "[?25h", 27, "[?1049l"

angA  dq 0
angB  dq 0
sinA  dq 0
cosA  dq 0
sinB  dq 0
cosB  dq 0
sinP  dq 0
cosP  dq 0
ptX   dq 0
ptY   dq 0
ptZ   dq 0

global _start

section .text

; rot: (r8, r9, r10) = (x, y, z) -> повернуть вокруг X на A, потом вокруг Z на B
;   портит rax rcx rdx rsi rdi r11
rot:
    mov rsi, [b=sinA]
    mov rdi, [b=cosA]
    mov rax, r9
    imul rax, rdi
    mov rdx, r10
    imul rdx, rsi
    sub rax, rdx
    sar rax, 10
    mov r11, rax                 ; r11 = y*cosA - z*sinA
    mov rax, r9
    imul rax, rsi
    mov rdx, r10
    imul rdx, rdi
    add rax, rdx
    sar rax, 10
    mov r10, rax                 ; z'  = y*sinA + z*cosA
    mov rsi, [b=sinB]
    mov rdi, [b=cosB]
    mov rax, r8
    imul rax, rdi
    mov rdx, r11
    imul rdx, rsi
    sub rax, rdx
    sar rax, 10
    mov rcx, rax                 ; x'  = x*cosB - y*sinB
    mov rax, r8
    imul rax, rsi
    mov rdx, r11
    imul rdx, rdi
    add rax, rdx
    sar rax, 10
    mov r9, rax                  ; y'  = x*sinB + y*cosB
    mov r8, rcx
    ret

; render: рисует и выводит один кадр
;   r15 = cells[80*24], текстовый буфер лежит в r15 + 16384
;   cell (qword) = (1/z << 16) | (цвет << 8) | символ
render:
    xor ecx, ecx
    xor eax, eax
.clear:
    mov [b=r15, i=rcx, s=8], rax
    inc rcx
    cmp rcx, 1920
    jb .clear

    ; ---- sin/cos углов A и B -----------------------------------------------
    lea rsi, [b=sintab]
    mov rcx, [b=angA]
    shr rcx, 2
    and ecx, 255
    mov eax, [b=rsi, i=rcx, s=4]
    sub rax, 1024
    mov [b=sinA], rax
    add ecx, 64
    and ecx, 255
    mov eax, [b=rsi, i=rcx, s=4]
    sub rax, 1024
    mov [b=cosA], rax
    mov rcx, [b=angB]
    shr rcx, 2
    and ecx, 255
    mov eax, [b=rsi, i=rcx, s=4]
    sub rax, 1024
    mov [b=sinB], rax
    add ecx, 64
    and ecx, 255
    mov eax, [b=rsi, i=rcx, s=4]
    sub rax, 1024
    mov [b=cosB], rax

    xor r12d, r12d               ; theta: по сечению трубки
.theta:
    lea rsi, [b=sintab]
    mov ebx, [b=rsi, i=r12, s=4]
    sub rbx, 1024                ; rbx = sin(theta)
    mov ecx, r12d
    add ecx, 64
    and ecx, 255
    mov r14d, [b=rsi, i=rcx, s=4]
    sub r14, 1024                ; r14 = cos(theta)

    xor r13d, r13d               ; phi: вокруг оси пончика
.phi:
    lea rsi, [b=sintab]
    mov eax, [b=rsi, i=r13, s=4]
    sub rax, 1024
    mov [b=sinP], rax
    mov ecx, r13d
    add ecx, 64
    and ecx, 255
    mov eax, [b=rsi, i=rcx, s=4]
    sub rax, 1024
    mov [b=cosP], rax

    ; ---- точка на поверхности ----------------------------------------------
    mov r8, r14
    add r8, 2048                 ; R2 + R1*cos(theta)
    mov r9, r8
    mov rax, [b=cosP]
    imul r8, rax
    sar r8, 10
    mov rax, [b=sinP]
    imul r9, rax
    sar r9, 10
    mov r10, rbx
    call rot
    add r10, 5120                ; отодвинуть от камеры
    mov [b=ptX], r8
    mov [b=ptY], r9
    mov [b=ptZ], r10

    ; ---- нормаль -> яркость, свет сверху и спереди -------------------------
    mov r8, r14
    mov rax, [b=cosP]
    imul r8, rax
    sar r8, 10
    mov r9, r14
    mov rax, [b=sinP]
    imul r9, rax
    sar r9, 10
    mov r10, rbx
    call rot
    mov rax, r9
    xor ecx, ecx
    sub rax, r10
    cmovl rax, rcx
    sar rax, 7                   ; 0..11
    lea rsi, [b=shade]
    movzx r11d, byte [b=rsi, i=rax, s=1]

    ; ---- цвет: глазурь 213, тесто 179 --------------------------------------
    mov eax, 179
    mov ecx, 213
    cmp rbx, 250
    cmovg eax, ecx
    shl eax, 8
    or r11, rax

    ; ---- проекция ----------------------------------------------------------
    mov r10, [b=ptZ]
    mov rax, [b=ptX]
    imul rax, rax, 34
    cqo
    idiv r10
    mov r8, rax
    add r8, 40                   ; экранный x
    mov rax, [b=ptY]
    imul rax, rax, 15
    cqo
    idiv r10
    mov r9d, 12
    sub r9, rax                  ; экранный y
    mov eax, 4194304
    cqo
    idiv r10                     ; rax = 1/z, больше = ближе
    shl rax, 16
    or r11, rax

    ; ---- границы + z-buffer ------------------------------------------------
    cmp r8, 80
    jae .skip
    cmp r9, 24
    jae .skip
    imul r9, r9, 80
    add r8, r9
    mov rax, [b=r15, i=r8, s=8]
    cmp r11, rax
    cmova rax, r11
    mov [b=r15, i=r8, s=8], rax
.skip:
    inc r13d
    cmp r13d, 256
    jb .phi
    add r12d, 2
    cmp r12d, 256
    jb .theta

    ; ---- cells -> текст с ANSI-цветами -------------------------------------
    lea rdi, [b=r15, d=16384]
    mov [b=rdi], byte 27
    mov [b=rdi, d=1], byte '['
    mov [b=rdi, d=2], byte 'H'
    add rdi, 3
    xor ebx, ebx                 ; индекс клетки
    xor r12d, r12d               ; колонка
    xor r13d, r13d               ; текущий цвет
.out:
    mov rax, [b=r15, i=rbx, s=8]
    test rax, rax
    je .empty
    mov ecx, eax
    shr ecx, 8
    and ecx, 255
    cmp ecx, r13d
    je .char
    mov r13d, ecx
    mov [b=rdi], byte 27
    mov [b=rdi, d=1], byte '['
    mov [b=rdi, d=2], byte '3'
    mov [b=rdi, d=3], byte '8'
    mov [b=rdi, d=4], byte ';'
    mov [b=rdi, d=5], byte '5'
    mov [b=rdi, d=6], byte ';'
    mov edx, 0x333132            ; "213"
    mov esi, 0x393731            ; "179"
    cmp ecx, 213
    cmovne edx, esi
    mov [b=rdi, d=7], edx
    mov [b=rdi, d=10], byte 'm'
    add rdi, 11
.char:
    mov [b=rdi], al
    jmp .next
.empty:
    mov [b=rdi], byte 32
.next:
    inc rdi
    inc ebx
    cmp ebx, 1920
    je .flush
    inc r12d
    cmp r12d, 80
    jne .out
    xor r12d, r12d
    mov [b=rdi], byte 10
    inc rdi
    jmp .out

.flush:
    mov rdx, rdi
    lea rsi, [b=r15, d=16384]
    sub rdx, rsi
    mov edi, 1
    mov eax, 1                   ; write
    syscall
    ret

_start:
    sub rsp, 65536
    mov r15, rsp

    mov eax, 1
    mov edi, 1
    lea rsi, [b=s_init]
    mov edx, 18
    syscall

frame:
    call render
    mov rax, [b=angA]
    add rax, 3
    mov [b=angA], rax
    mov rax, [b=angB]
    add rax, 1
    mov [b=angB], rax

    ; poll(stdin, 30 мс): и задержка между кадрами, и выход по Enter
    mov rax, 0x100000000         ; pollfd { fd = 0, events = POLLIN }
    mov [b=rsp, d=65520], rax
    lea rdi, [b=rsp, d=65520]
    mov esi, 1
    mov edx, 30
    mov eax, 7
    syscall
    test eax, eax
    jg quit
    jmp frame

quit:
    mov eax, 1
    mov edi, 1
    lea rsi, [b=s_exit]
    mov edx, 18
    syscall
    mov eax, 60
    xor edi, edi
    syscall