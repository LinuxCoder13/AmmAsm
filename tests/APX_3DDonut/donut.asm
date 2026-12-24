; ============================================================================
;  donut.asm - 3D пончик на AmmAsm + Intel APX
;
;    ./aasm donut.asm -o donut
;    sde64 -future -- ./donut          (или напрямую на CPU с APX)
;
;  Терминал от 80x24, 256 цветов. Выход: Enter.
;  Без libc, без float: fixed-point (1.0 = 1024), только syscalls.
;
;  Где APX:
;    EGPR         r16-r31: углы, матрица поворота, указатели на буферы
;    NDD          imul / sub / add / sar / shl / or / and / cmov в 3 операнда
;    CCMP         проверка границ экрана по X и Y одним переходом
;    CFCMOV       z-buffer: условная запись в память, без ветвления
;    ZU           {zu} setg - флаг "это глазурь"
;    PUSH2/POP2   пролог и эпилог render
;    JMPABS       переход на следующий кадр
; ============================================================================

global _start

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

section .text

; rot: (r16, r17, r18) = (x, y, z) -> повернуть вокруг X на A, потом вокруг Z на B
;   r24 = sinA  r25 = cosA  r26 = sinB  r27 = cosB.   портит r21-r23
rot:
    {nf} imul r21, r17, r25
    {nf} imul r22, r18, r24
    {nf} sub r21, r21, r22
    {nf} sar r21, r21, 10             ; r21 = y*cosA - z*sinA
    {nf} imul r22, r17, r24
    {nf} imul r23, r18, r25
    {nf} add r22, r22, r23
    {nf} sar r18, r22, 10             ; z'  = y*sinA + z*cosA
    {nf} imul r22, r16, r27
    {nf} imul r23, r21, r26
    {nf} sub r22, r22, r23
    {nf} sar r22, r22, 10             ; x'  = x*cosB - y*sinB
    {nf} imul r23, r16, r26
    {nf} imul r17, r21, r27
    {nf} add r23, r23, r17
    {nf} sar r17, r23, 10             ; y'  = x*sinB + y*cosB
    mov r16, r22
    ret

; render: рисует один кадр в r31 и выводит его
;   r28 = A  r29 = B  r30 = cells[80*24]  r31 = текстовый буфер
;   cell (qword) = (1/z << 16) | (цвет << 8) | символ
render:
    push r15
    push2 r14, r13
    push2 r12, rbx

    ; ---- очистить cells ----------------------------------------------------
    xor ecx, ecx
    xor eax, eax
.clear:
    mov [b=r30, i=rcx, s=8], rax
    inc rcx
    cmp rcx, 1920
    jb .clear

    ; ---- sin/cos углов A и B -----------------------------------------------
    lea rsi, [b=sintab]
    shr rcx, r28, 2
    and ecx, 255
    mov r24d, [b=rsi, i=rcx, s=4]
    sub r24, 1024
    add ecx, 64
    and ecx, 255
    mov r25d, [b=rsi, i=rcx, s=4]
    sub r25, 1024
    shr rcx, r29, 2
    and ecx, 255
    mov r26d, [b=rsi, i=rcx, s=4]
    sub r26, 1024
    add ecx, 64
    and ecx, 255
    mov r27d, [b=rsi, i=rcx, s=4]
    sub r27, 1024

    xor r12d, r12d               ; theta: по сечению трубки
.theta:
    lea rsi, [b=sintab]
    mov r15d, [b=rsi, i=r12, s=4]
    sub r15, 1024                ; r15 = sin(theta)
    add ecx, r12d, 64
    and ecx, 255
    mov r14d, [b=rsi, i=rcx, s=4]
    sub r14, 1024                ; r14 = cos(theta)
    add rbx, r14, 2048           ; rbx = R2 + R1*cos(theta)

    xor r13d, r13d               ; phi: вокруг оси пончика
.phi:
    lea rsi, [b=sintab]
    mov r20d, [b=rsi, i=r13, s=4]
    sub r20, 1024                ; r20 = sin(phi)
    add ecx, r13d, 64
    and ecx, 255
    mov r19d, [b=rsi, i=rcx, s=4]
    sub r19, 1024                ; r19 = cos(phi)

    ; ---- точка на поверхности ----------------------------------------------
    imul r16, rbx, r19
    sar r16, r16, 10
    imul r17, rbx, r20
    sar r17, r17, 10
    mov r18, r15
    call rot
    mov r8, r16
    mov r9, r17
    add r10, r18, 5120           ; отодвинуть от камеры

    ; ---- нормаль -> яркость, свет сверху и спереди -------------------------
    imul r16, r14, r19
    sar r16, r16, 10
    imul r17, r14, r20
    sar r17, r17, 10
    mov r18, r15
    call rot
    sub r17, r17, r18
    xor r21d, r21d
    cmp r17, 0
    cmovl r17, r17, r21
    sar r17, r17, 7              ; 0..11
    lea rsi, [b=shade]
    movzx r11d, byte [b=rsi, i=r17, s=1]

    ; ---- цвет: глазурь 213, тесто 179 --------------------------------------
    cmp r15, 250
    {zu} setg r23b
    mov eax, 179
    mov r21d, 213
    test r23d, r23d
    cmovne eax, eax, r21d
    shl eax, 8
    or r11, r11, rax

    ; ---- проекция ----------------------------------------------------------
    imul rax, r8, 34
    cqo
    idiv r10
    add r19, rax, 40             ; экранный x
    imul rax, r9, 15
    cqo
    idiv r10
    mov r20d, 12
    sub r20, r20, rax            ; экранный y
    mov eax, 4194304
    cqo
    idiv r10                     ; rax = 1/z, больше = ближе
    shl rax, rax, 16
    or r11, r11, rax

    ; ---- границы + z-buffer ------------------------------------------------
    cmp r19, 80
    ccmpb {dfv=} r20, 24         ; если x мимо, CF=0 и jae сработает
    jae .skip
    imul r20, r20, 80
    add r19, r19, r20
    cmp r11, [b=r30, i=r19, s=8]
    cfcmova [b=r30, i=r19, s=8], r11
.skip:
    inc r13d
    cmp r13d, 256
    jb .phi
    add r12d, 2
    cmp r12d, 256
    jb .theta

    ; ---- cells -> текст с ANSI-цветами -------------------------------------
    mov rdi, r31
    mov [b=rdi], byte 27
    mov [b=rdi, d=1], byte '['
    mov [b=rdi, d=2], byte 'H'
    add rdi, 3
    xor ebx, ebx                 ; индекс клетки
    xor r12d, r12d               ; колонка
    xor r13d, r13d               ; текущий цвет
.out:
    mov rax, [b=r30, i=rbx, s=8]
    test rax, rax
    je .empty
    shr ecx, eax, 8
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
    mov r16d, 0x333132           ; "213"
    mov r17d, 0x393731           ; "179"
    cmp ecx, 213
    cmovne r16d, r16d, r17d
    mov [b=rdi, d=7], r16d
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
    sub rdx, rdi, r31
    mov rsi, r31
    mov edi, 1
    mov eax, 1                   ; write
    syscall

    pop2 rbx, r12
    pop2 r13, r14
    pop r15
    ret

_start:
    sub rsp, 65536
    mov r30, rsp                 ; cells: 15360 байт
    add r31, rsp, 16384          ; текстовый буфер
    xor r28d, r28d
    xor r29d, r29d

    mov eax, 1
    mov edi, 1
    lea rsi, [b=s_init]
    mov edx, 18
    syscall

frame:
    call render
    add r28, 3
    add r29, 1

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
    jmpabs frame

quit:
    mov eax, 1
    mov edi, 1
    lea rsi, [b=s_exit]
    mov edx, 18
    syscall
    mov eax, 60
    xor edi, edi
    syscall