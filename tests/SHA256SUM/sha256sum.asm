; sha256.asm - SHA-256 for AmmAsm
; usage: ./sha256 file.bin
;
; frame (rbp):  +0 H[8]   +32 W[64]   +288 out[72]   +360 buf[65536 + 128]

; Note: no bswap used
; Yes it is writen by Claude because Iam toooo lazy to do by my self
section .text
global _start

_start:
    ; CLI: [rsp] = argc, [rsp+8] = argv[0], [rsp+16] = argv[1]
    mov rax, [b=rsp]
    cmp rax, 2
    jne usage
    mov r15, [b=rsp, d=16]       ; file name (take it BEFORE moving rsp)

    sub rsp, 66048
    mov rbp, rsp

    mov rax, 2                   ; open(name, O_RDONLY)
    mov rdi, r15
    xor rsi, rsi
    xor rdx, rdx
    syscall
    cmp rax, 0
    jl err_open
    mov r12, rax                 ; fd

    lea rsi, [b=sha_h0]          ; H = initial values
    xor rcx, rcx
.init:
    mov eax, [b=rsi, i=rcx, s=4]
    mov [b=rbp, i=rcx, s=4], eax
    inc rcx
    cmp rcx, 8
    jb .init

    xor r13, r13                 ; bytes in buf
    xor r14, r14                 ; total bytes in file

.read:
    xor rax, rax                 ; read(fd, buf + r13, 65536 - r13)
    mov rdi, r12
    lea rsi, [b=rbp, i=r13, s=1, d=360]
    mov rdx, 65536
    sub rdx, r13
    syscall
    cmp rax, 0
    jl err_read
    je .eof
    add r13, rax
    add r14, rax
    cmp r13, 65536
    jb .read                     ; short read: keep filling

    xor rbx, rbx                 ; full buffer: 1024 blocks
.full:
    lea rsi, [b=rbp, i=rbx, s=1, d=360]
    call compress
    add rbx, 64
    cmp rbx, 65536
    jb .full
    xor r13, r13
    jmp .read

.eof:
    ; padding: 0x80, zeros up to 56 mod 64, 64-bit big-endian bit length
    mov [b=rbp, i=r13, s=1, d=360], byte 0x80
    inc r13
.zero:
    mov rax, r13
    and rax, 63
    cmp rax, 56
    je .len
    mov [b=rbp, i=r13, s=1, d=360], byte 0
    inc r13
    jmp .zero
.len:
    mov rax, r14
    shl rax, 3                   ; length in bits
    mov rcx, 7                   ; store from the last byte backwards
.lenb:
    lea rdx, [b=rbp, i=r13, s=1, d=360]
    mov [b=rdx, i=rcx, s=1], al
    shr rax, 8
    dec rcx
    cmp rcx, 0
    jge .lenb
    add r13, 8                   ; now r13 is a multiple of 64

    xor rbx, rbx
.last:
    lea rsi, [b=rbp, i=rbx, s=1, d=360]
    call compress
    add rbx, 64
    cmp rbx, r13
    jb .last

    mov rax, 3                   ; close(fd)
    mov rdi, r12
    syscall

    ; ---- H[0..7] -> 64 hex chars ----
    lea rsi, [b=hexd]
    xor rcx, rcx                 ; word index
    xor rdi, rdi                 ; output position
.word:
    mov edx, [b=rbp, i=rcx, s=4]
    mov r8, 8                    ; 8 nibbles, high one first
.nib:
    rol edx, 4
    mov eax, edx
    and eax, 15
    mov bl, [b=rsi, i=rax, s=1]
    mov [b=rbp, i=rdi, s=1, d=288], bl
    inc rdi
    dec r8
    jne .nib
    inc rcx
    cmp rcx, 8
    jb .word

    mov [b=rbp, d=352], byte 32  ; two spaces, like sha256sum
    mov [b=rbp, d=353], byte 32

    mov rax, 1                   ; write(1, hex, 64)
    mov rdi, 1
    lea rsi, [b=rbp, d=288]
    mov rdx, 64
    syscall
    mov rax, 1                   ; two spaces
    mov rdi, 1
    lea rsi, [b=rbp, d=352]
    mov rdx, 2
    syscall

    xor rdx, rdx                 ; strlen(name)
.slen:
    cmp [b=r15, i=rdx, s=1], byte 0
    je .pname
    inc rdx
    jmp .slen
.pname:
    mov rax, 1
    mov rdi, 1
    mov rsi, r15
    syscall

    mov [b=rbp, d=354], byte 10
    mov rax, 1
    mov rdi, 1
    lea rsi, [b=rbp, d=354]
    mov rdx, 1
    syscall

    mov rax, 60                  ; exit(0)
    xor rdi, rdi
    syscall

; ---- errors (message to stderr, exit 1) ----
usage:
    lea rsi, [b=m_usage]
    mov rdx, 23
    jmp die
err_open:
    lea rsi, [b=m_open]
    mov rdx, 20
    jmp die
err_read:
    lea rsi, [b=m_read]
    mov rdx, 19
die:
    mov rax, 1
    mov rdi, 2
    syscall
    mov rax, 60
    mov rdi, 1
    syscall

; ============================================================================
; compress(rsi = 64-byte block), state at [rbp]
; a..h = r8d..r15d, rcx = round. clobbers rax rcx rdx rsi rdi
; ============================================================================
compress:
    push rbx
    push r12
    push r13
    push r14
    push r15

    ; W[0..15] = big-endian words of the block (no bswap needed)
    xor rcx, rcx
.load:
    mov eax, [b=rsi, i=rcx, s=4]
    mov edx, eax
    ror eax, 8
    and eax, 0xFF00FF00
    rol edx, 8
    and edx, 0x00FF00FF
    or eax, edx
    mov [b=rbp, i=rcx, s=4, d=32], eax
    inc rcx
    cmp rcx, 16
    jb .load

.sched:
    ; s0 = ror7 ^ ror18 ^ shr3  of W[i-15]
    mov eax, [b=rbp, i=rcx, s=4, d=-28]
    mov edx, eax
    mov edi, eax
    ror eax, 7
    ror edx, 18
    shr edi, 3
    xor eax, edx
    xor eax, edi
    ; s1 = ror17 ^ ror19 ^ shr10 of W[i-2]
    mov ebx, [b=rbp, i=rcx, s=4, d=24]
    mov edx, ebx
    mov edi, ebx
    ror ebx, 17
    ror edx, 19
    shr edi, 10
    xor ebx, edx
    xor ebx, edi
    add eax, ebx
    add eax, [b=rbp, i=rcx, s=4, d=-32]   ; W[i-16]
    add eax, [b=rbp, i=rcx, s=4, d=4]     ; W[i-7]
    mov [b=rbp, i=rcx, s=4, d=32], eax
    inc rcx
    cmp rcx, 64
    jb .sched

    mov r8d,  [b=rbp]
    mov r9d,  [b=rbp, d=4]
    mov r10d, [b=rbp, d=8]
    mov r11d, [b=rbp, d=12]
    mov r12d, [b=rbp, d=16]
    mov r13d, [b=rbp, d=20]
    mov r14d, [b=rbp, d=24]
    mov r15d, [b=rbp, d=28]

    lea rsi, [b=sha_k]
    xor rcx, rcx
.round:
    ; T1 = h + S1(e) + Ch(e,f,g) + K[i] + W[i]   -> eax
    mov eax, r12d
    ror eax, 6
    mov ebx, r12d
    ror ebx, 11
    xor eax, ebx
    mov ebx, r12d
    ror ebx, 25
    xor eax, ebx
    mov ebx, r13d
    xor ebx, r14d
    and ebx, r12d
    xor ebx, r14d
    add eax, ebx
    add eax, r15d
    add eax, [b=rsi, i=rcx, s=4]
    add eax, [b=rbp, i=rcx, s=4, d=32]
    ; T2 = S0(a) + Maj(a,b,c)   -> edx
    mov edx, r8d
    ror edx, 2
    mov ebx, r8d
    ror ebx, 13
    xor edx, ebx
    mov ebx, r8d
    ror ebx, 22
    xor edx, ebx
    mov ebx, r8d
    or ebx, r9d
    and ebx, r10d
    mov edi, r8d
    and edi, r9d
    or ebx, edi
    add edx, ebx

    mov r15d, r14d              ; h = g
    mov r14d, r13d              ; g = f
    mov r13d, r12d              ; f = e
    mov r12d, r11d              ; e = d + T1
    add r12d, eax
    mov r11d, r10d              ; d = c
    mov r10d, r9d               ; c = b
    mov r9d, r8d                ; b = a
    mov r8d, eax                ; a = T1 + T2
    add r8d, edx

    inc rcx
    cmp rcx, 64
    jb .round

    add [b=rbp], r8d
    add [b=rbp, d=4], r9d
    add [b=rbp, d=8], r10d
    add [b=rbp, d=12], r11d
    add [b=rbp, d=16], r12d
    add [b=rbp, d=20], r13d
    add [b=rbp, d=24], r14d
    add [b=rbp, d=28], r15d

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret


section .data

sha_h0:
    dd 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    dd 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
sha_k:
    dd 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    dd 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    dd 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    dd 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    dd 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    dd 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    dd 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    dd 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
hexd:    db "0123456789abcdef"
m_usage: db "usage: ./sha256 <file>", 10
m_open:  db "sha256: cannot open", 10
m_read:  db "sha256: read error", 10