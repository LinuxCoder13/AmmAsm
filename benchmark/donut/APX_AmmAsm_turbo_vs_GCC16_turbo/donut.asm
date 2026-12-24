; ============================================================================
;  donut_max.asm - 3D пончик на AmmAsm: APX + AVX-512, минимум инструкций
;
;    ./aasm donut_max.asm -c donut_max.o && ld donut_max.o -o donut
;    sde64 -future -- ./donut
;
;  - AVX-512: 16 точек поверхности за итерацию. Fixed-point считается во float32:
;    все значения целые и < 2^24, поэтому результат бит-в-бит как у donut.asm,
;    а  v >> 10  это  round(v/1024 - 1023/2048)
;  - масштаб 1/1024 вшит в sin/cos, смещение округления вшито в константы
;  - z-buffer: cell = dword, развёрнут на 16, запись через cfcmova
;  - NDD в выводе кадра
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

k_off    dd 0.49951171875
k_off7   dd 0.49609375
k_1_1024 dd 0.0009765625
k_1_128  dd 0.0078125
k_2      dd 2.0
k_15     dd 15.0
k_34     dd 34.0
k_80     dd 80.0
k_250    dd 250
k_1000   dd 1000.0
k_1024   dd 1024.0
k_5120   dd 5120.0
k_65536  dd 65536.0
k_2p22   dd 4194304.0
k_glaze  dd 54528.0
k_dough  dd 45824.0

ang_a  dq 0
ang_b  dq 0

global _start

section .text

; r15: cells 0 | L[16] 7680 | idx[16] 7744 | val[16] 7808 | sin float[320] 8192 | текст 16384
render:
    xor ecx, ecx
.clear:
    vmovups [b=r15, i=rcx, s=1, d=0], zmm31
    vmovups [b=r15, i=rcx, s=1, d=64], zmm31
    vmovups [b=r15, i=rcx, s=1, d=128], zmm31
    vmovups [b=r15, i=rcx, s=1, d=192], zmm31
    vmovups [b=r15, i=rcx, s=1, d=256], zmm31
    vmovups [b=r15, i=rcx, s=1, d=320], zmm31
    vmovups [b=r15, i=rcx, s=1, d=384], zmm31
    vmovups [b=r15, i=rcx, s=1, d=448], zmm31
    add ecx, 512
    cmp ecx, 7680
    jne .clear
    vaddps zmm11, zmm31, [b=k_1_1024]{b}
    mov rcx, [b=ang_a]
    shr ecx, 2
    and ecx, 255
    vaddps zmm16, zmm31, [b=r15, i=rcx, s=4, d=8192]{b}
    vmulps zmm16, zmm16, zmm11
    mov rcx, [b=ang_a]
    shr ecx, 2
    add ecx, 64
    and ecx, 255
    vaddps zmm17, zmm31, [b=r15, i=rcx, s=4, d=8192]{b}
    vmulps zmm17, zmm17, zmm11
    mov rcx, [b=ang_b]
    shr ecx, 2
    and ecx, 255
    vaddps zmm18, zmm31, [b=r15, i=rcx, s=4, d=8192]{b}
    vmulps zmm18, zmm18, zmm11
    mov rcx, [b=ang_b]
    shr ecx, 2
    add ecx, 64
    and ecx, 255
    vaddps zmm19, zmm31, [b=r15, i=rcx, s=4, d=8192]{b}
    vmulps zmm19, zmm19, zmm11
    vaddps zmm25, zmm31, [b=k_off]{b}
    vaddps zmm26, zmm31, [b=k_34]{b}
    vaddps zmm27, zmm31, [b=k_15]{b}
    vaddps zmm28, zmm31, [b=k_2p22]{b}
    vaddps zmm29, zmm31, [b=k_80]{b}
    vaddps zmm30, zmm31, [b=k_1000]{b}
    vaddps zmm14, zmm31, [b=k_65536]{b}
    vaddps zmm13, zmm31, [b=k_off7]{b}
    vaddps zmm12, zmm31, [b=k_1_128]{b}
    lea rsi, [b=shade]
    xor r12d, r12d
.theta:
    vaddps zmm22, zmm31, [b=r15, i=r12, s=4, d=8192]{b}      ; sin(theta)
    vaddps zmm21, zmm31, [b=r15, i=r12, s=4, d=8448]{b}  ; cos(theta)
    vmulps zmm21, zmm21, zmm11
    vaddps zmm20, zmm31, [b=k_2]{b}
    vaddps zmm20, zmm20, zmm21
    vmulps zmm23, zmm22, zmm17
    vsubps zmm23, zmm23, zmm25
    vaddps zmm24, zmm31, [b=k_5120]{b}
    vaddps zmm24, zmm24, zmm23
    vmulps zmm22, zmm22, zmm16
    vaddps zmm22, zmm22, zmm25
    vaddps zmm15, zmm31, [b=k_dough]{b}
    vaddps zmm10, zmm31, [b=r15, i=r12, s=4, d=8192]{b}
    lea rcx, [b=sintab]
    cmp [b=rcx, i=r12, s=4], dword 1274
    jl .dough
    vaddps zmm15, zmm31, [b=k_glaze]{b}
.dough:
    xor ebx, ebx
.phi:
    vmovups zmm0, [b=r15, i=rbx, s=1, d=8448]   ; 16 x cos(phi)
    vmovups zmm1, [b=r15, i=rbx, s=1, d=8192]   ; 16 x sin(phi)
    vmulps zmm2, zmm20, zmm0
    vsubps zmm2, zmm2, zmm25
    vcvtps2dq zmm2, zmm2
    vcvtdq2ps zmm2, zmm2
    vmulps zmm3, zmm20, zmm1
    vsubps zmm3, zmm3, zmm25
    vcvtps2dq zmm3, zmm3
    vcvtdq2ps zmm3, zmm3
    vmulps zmm4, zmm21, zmm0
    vsubps zmm4, zmm4, zmm25
    vcvtps2dq zmm4, zmm4
    vcvtdq2ps zmm4, zmm4
    vmulps zmm5, zmm21, zmm1
    vsubps zmm5, zmm5, zmm25
    vcvtps2dq zmm5, zmm5
    vcvtdq2ps zmm5, zmm5
    vmulps zmm6, zmm3, zmm17
    vsubps zmm6, zmm6, zmm22
    vcvtps2dq zmm6, zmm6
    vcvtdq2ps zmm6, zmm6
    vmulps zmm7, zmm3, zmm16
    vaddps zmm7, zmm7, zmm24
    vcvtps2dq zmm7, zmm7
    vcvtdq2ps zmm7, zmm7
    vmulps zmm8, zmm2, zmm19
    vmulps zmm9, zmm6, zmm18
    vsubps zmm8, zmm8, zmm9
    vsubps zmm8, zmm8, zmm25
    vcvtps2dq zmm8, zmm8
    vcvtdq2ps zmm8, zmm8
    vmulps zmm9, zmm2, zmm18
    vmulps zmm10, zmm6, zmm19
    vaddps zmm9, zmm9, zmm10
    vsubps zmm9, zmm9, zmm25
    vcvtps2dq zmm9, zmm9
    vcvtdq2ps zmm9, zmm9
    vmulps zmm10, zmm5, zmm16
    vaddps zmm10, zmm10, zmm23
    vcvtps2dq zmm10, zmm10
    vcvtdq2ps zmm10, zmm10
    vmulps zmm6, zmm5, zmm17
    vsubps zmm6, zmm6, zmm22
    vcvtps2dq zmm6, zmm6
    vcvtdq2ps zmm6, zmm6
    vmulps zmm4, zmm4, zmm18
    vmulps zmm6, zmm6, zmm19
    vaddps zmm4, zmm4, zmm6
    vsubps zmm4, zmm4, zmm25
    vcvtps2dq zmm4, zmm4
    vcvtdq2ps zmm4, zmm4
    vsubps zmm4, zmm4, zmm10
    vmaxps zmm4, zmm4, zmm31
    vmulps zmm4, zmm4, zmm12
    vsubps zmm4, zmm4, zmm13
    vcvtps2dq zmm4, zmm4
    vmovdqu32 [b=r15, d=7680], zmm4
    vmulps zmm8, zmm8, zmm26
    vdivps zmm8, zmm8, zmm7
    vcvttps2dq zmm8, zmm8
    vcvtdq2ps zmm8, zmm8
    vmulps zmm9, zmm9, zmm27
    vdivps zmm9, zmm9, zmm7
    vcvttps2dq zmm9, zmm9
    vcvtdq2ps zmm9, zmm9
    vmulps zmm9, zmm9, zmm29
    vaddps zmm8, zmm8, zmm30
    vsubps zmm8, zmm8, zmm9
    vcvtps2dq zmm8, zmm8
    vmovdqu32 [b=r15, d=7744], zmm8
    vdivps zmm7, zmm28, zmm7
    vcvttps2dq zmm7, zmm7
    vcvtdq2ps zmm7, zmm7
    vmulps zmm7, zmm7, zmm14
    vaddps zmm7, zmm7, zmm15
    vcvtps2dq zmm7, zmm7
    vmovdqu32 [b=r15, d=7808], zmm7
    mov eax, [b=r15, d=7680]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7808]
    mov ecx, [b=r15, d=7744]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7684]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7812]
    mov ecx, [b=r15, d=7748]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7688]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7816]
    mov ecx, [b=r15, d=7752]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7692]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7820]
    mov ecx, [b=r15, d=7756]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7696]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7824]
    mov ecx, [b=r15, d=7760]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7700]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7828]
    mov ecx, [b=r15, d=7764]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7704]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7832]
    mov ecx, [b=r15, d=7768]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7708]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7836]
    mov ecx, [b=r15, d=7772]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7712]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7840]
    mov ecx, [b=r15, d=7776]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7716]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7844]
    mov ecx, [b=r15, d=7780]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7720]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7848]
    mov ecx, [b=r15, d=7784]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7724]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7852]
    mov ecx, [b=r15, d=7788]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7728]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7856]
    mov ecx, [b=r15, d=7792]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7732]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7860]
    mov ecx, [b=r15, d=7796]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7736]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7864]
    mov ecx, [b=r15, d=7800]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    mov eax, [b=r15, d=7740]
    movzx eax, byte [b=rsi, i=rax, s=1]
    add eax, [b=r15, d=7868]
    mov ecx, [b=r15, d=7804]
    cmp eax, [b=r15, i=rcx, s=4]
    cfcmova [b=r15, i=rcx, s=4], eax
    add ebx, 64
    cmp ebx, 1024
    jne .phi
    add r12d, 2
    cmp r12d, 256
    jne .theta
    lea rdi, [b=r15, d=16384]
    mov [b=rdi], dword 0x00485b1b   ; ESC [ H
    add rdi, 3
    xor ebx, ebx
    mov r12d, 80
    xor r13d, r13d
    mov r16d, 0x6d333132
    mov r17d, 0x6d393731
    mov r18, 0x3b353b38335b1b
.out:
    mov eax, [b=r15, i=rbx, s=4]
    test eax, eax
    je .empty
    shr ecx, eax, 8
    and ecx, 255
    cmp ecx, r13d
    je .char
    mov r13d, ecx
    mov [b=rdi], r18
    cmp ecx, 213
    cmovne edx, r16d, r17d
    mov [b=rdi, d=7], edx
    add rdi, 11
.char:
    mov [b=rdi], al
    jmp .next
.empty:
    mov [b=rdi], byte 32
.next:
    inc rdi
    inc ebx
    cmp ebx, r12d
    jne .out
    cmp ebx, 1920
    je .flush
    add r12d, 80
    mov [b=rdi], byte 10
    inc rdi
    jmp .out
.flush:
    lea rsi, [b=r15, d=16384]
    sub rdx, rdi, rsi
    mov edi, 1
    mov eax, 1
    syscall
    ret

_start:
    sub rsp, 65536
    mov r15, rsp
    vxorps zmm31, zmm31, zmm31

    ; один раз: sintab -> float, 320 значений (cos = sin + 64)
    lea rsi, [b=sintab]
    vaddps zmm2, zmm31, [b=k_1024]{b}
    xor ecx, ecx
.init:
    mov eax, ecx
    and eax, 255
    vmovups zmm0, [b=rsi, i=rax, s=4]
    vcvtdq2ps zmm0, zmm0
    vsubps zmm0, zmm0, zmm2
    vmovups [b=r15, i=rcx, s=4, d=8192], zmm0
    add ecx, 16
    cmp ecx, 320
    jne .init

    mov eax, 1
    mov edi, 1
    lea rsi, [b=s_init]
    mov edx, 18
    syscall

    mov r14d, 100               ; + счётчик кадров

frame:
    call render
    mov rax, [b=ang_a]
    add rax, 3
    mov [b=ang_a], rax
    mov rax, [b=ang_b]
    add rax, 1
    mov [b=ang_b], rax

    mov rax, 0x100000000
    mov [b=rsp, d=65520], rax
    lea rdi, [b=rsp, d=65520]
    mov esi, 1
    mov edx, 30
    mov eax, 7
    syscall
    test eax, eax
    jg quit
    dec r14d                    ; +
    je quit                     ; +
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