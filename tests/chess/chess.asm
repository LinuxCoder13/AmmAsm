; ===================================================================================
;                       AmmAsm Chess - BMI build (no APX)
; ===================================================================================
;
;  Same game as chess.asm, without APX, so it runs natively without SDE.
;  Needs BMI1 + BMI2 (Intel Haswell+, AMD Excavator / Zen+).
;
;  Console chess, human vs human, full rules:
;    castling, en passant, promotion, check / checkmate / stalemate,
;    50-move rule, insufficient material (K v K, K+N v K, K+B v K).
;
;  Board: bitboards + a 64-byte mailbox for printing and capture lookup.
;
;  BMI1 / BMI2:
;    tzcnt + blsr      walk the set bits of a bitboard (pieces, targets)
;    andn              targets = attacks & ~own
;    pext              sliding attacks: rtab[roff[sq] + pext(occ, rmask[sq])]
;    pdep              table init: enumerate every occupancy subset of a mask
;    shlx / shrx       1 << sq, bit tests, flag shifts
;
;  Registers: System V.  rbx rbp r12-r15 callee-saved, the rest scratch.
;  Every function is entered with rsp = 8 mod 16; functions that call libc
;  push an odd number of registers (or sub rsp) to keep rsp 16-aligned.
;
;  Build:  ./aasm chess_bmi.asm -c chess.o
;          gcc -nostartfiles -no-pie chess.o -o chess
;  Run:    ./chess
;
;  Input:  e2e4   e7e8q (promotion, queen by default)   e1g1 (castling)
;          moves  help  quit
; ===================================================================================

extern printf
extern fflush
extern fgets
extern fdopen
extern strcspn
extern strcasecmp
extern memcpy
extern memset
extern exit

global _start

macro POS_BYTES() {200}

; ============================================================================
;  Position (global pos, 200 bytes)
;    +0    dq bb[12]        index = color*6 + type
;                           type: 0 P  1 N  2 B  3 R  4 Q  5 K
;                           color: 0 white  1 black
;    +96   dq occ[2]        all white / all black pieces
;    +112  db board[64]     0 = empty, else 1 + color*6 + type
;    +176  dd side          side to move
;    +180  dd castle        1 = white O-O  2 = white O-O-O  4 = black O-O  8 = black O-O-O
;    +184  dd ep            en passant target square, 64 = none
;    +188  dd halfmove      for the 50-move rule
;    +192  dd fullmove
;
;  Square: a1 = 0, h1 = 7, a8 = 56.   file = sq & 7, rank = sq >> 3
;  Move (dword): from | to << 6 | promo << 12      promo: 0 none 1 N 2 B 3 R 4 Q
; ============================================================================

section .data

mcount  dd 0
lcount  dd 0

; --- start position (mailbox codes) ---------------------------------------
ib1 db 4, 2, 3, 5, 6, 3, 2, 4
ib2 db 1, 1, 1, 1, 1, 1, 1, 1
ib3 db 0, 0, 0, 0, 0, 0, 0, 0
ib4 db 0, 0, 0, 0, 0, 0, 0, 0
ib5 db 0, 0, 0, 0, 0, 0, 0, 0
ib6 db 0, 0, 0, 0, 0, 0, 0, 0
ib7 db 7, 7, 7, 7, 7, 7, 7, 7
ib8 db 10, 8, 9, 11, 12, 9, 8, 10

; --- castle rights kept after a move touches a square: castle &= cm[from] & cm[to]
cm1 db 13, 15, 15, 15, 12, 15, 15, 14
cm2 db 15, 15, 15, 15, 15, 15, 15, 15
cm3 db 15, 15, 15, 15, 15, 15, 15, 15
cm4 db 15, 15, 15, 15, 15, 15, 15, 15
cm5 db 15, 15, 15, 15, 15, 15, 15, 15
cm6 db 15, 15, 15, 15, 15, 15, 15, 15
cm7 db 15, 15, 15, 15, 15, 15, 15, 15
cm8 db 7, 15, 15, 15, 3, 15, 15, 11

; --- direction tables (file delta, rank delta) ----------------------------
rook_df   dd 1, 0xFFFFFFFF, 0, 0
rook_dr   dd 0, 0, 1, 0xFFFFFFFF
bish_df   dd 1, 1, 0xFFFFFFFF, 0xFFFFFFFF
bish_dr   dd 1, 0xFFFFFFFF, 1, 0xFFFFFFFF
knight_df dd 1, 2, 2, 1, 0xFFFFFFFF, 0xFFFFFFFE, 0xFFFFFFFE, 0xFFFFFFFF
knight_dr dd 2, 1, 0xFFFFFFFF, 0xFFFFFFFE, 0xFFFFFFFE, 0xFFFFFFFF, 1, 2
king_df   dd 1, 1, 1, 0, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0
king_dr   dd 1, 0, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0, 1, 1
wpawn_df  dd 0xFFFFFFFF, 1
wpawn_dr  dd 1, 1
bpawn_df  dd 0xFFFFFFFF, 1
bpawn_dr  dd 0xFFFFFFFF, 0xFFFFFFFF

; --- text -----------------------------------------------------------------------
; piece glyphs, 4 bytes per board code 0..12 (UTF-8 + NUL):
; empty, then P N B R Q K for white and for black.  Both colours use the filled
; glyphs; the colour comes from the foreground escape code.
glyphs  db 32, 0, 0, 0
gw      db 0xE2, 0x99, 0x9F, 0,  0xE2, 0x99, 0x9E, 0,  0xE2, 0x99, 0x9D, 0
gw2     db 0xE2, 0x99, 0x9C, 0,  0xE2, 0x99, 0x9B, 0,  0xE2, 0x99, 0x9A, 0
gb      db 0xE2, 0x99, 0x9F, 0,  0xE2, 0x99, 0x9E, 0,  0xE2, 0x99, 0x9D, 0
gb2     db 0xE2, 0x99, 0x9C, 0,  0xE2, 0x99, 0x9B, 0,  0xE2, 0x99, 0x9A, 0
prch    db " nbrq", 0
s_fgw   db "38;5;231;1", 0
s_fgb   db "38;5;16;1", 0
s_white db "White", 0
s_black db "Black", 0
s_r     db "r", 0
s_crlf  db 13, 10, 0
s_quit  db "quit", 0
s_exit  db "exit", 0
s_moves db "moves", 0
s_help  db "help", 0

fmt_cell   db 27, "[48;5;%d;%sm %s ", 0
fmt_rank   db " %d ", 0
fmt_rowend db 27, "[0m %d", 10, 0
fmt_mv     db "%c%c%c%c%c ", 0
m_files    db "    a  b  c  d  e  f  g  h", 10, 0
m_nl       db 10, 0

m_banner   db 10, "  AmmAsm Chess (BMI build)", 10, "  Type help for commands.", 10, 10, 0
m_help     db "  e2e4    move a piece", 10, "  e7e8q   promote (q r b n, queen if omitted)", 10, "  e1g1    castle (move the king two squares)", 10, "  moves   list legal moves", 10, "  quit    leave", 10, 0
m_prompt   db "%s to move (move %d): ", 0
m_check    db "  Check!", 10, 0
m_mate     db "  Checkmate! %s wins.", 10, 0
m_stale    db "  Stalemate. Draw.", 10, 0
m_fifty    db "  Draw by the 50-move rule.", 10, 0
m_material db "  Draw: insufficient material.", 10, 0
m_illegal  db "  Illegal move. Type moves to list the legal ones.", 10, 0
m_badinput db "  Cannot parse that. Example: e2e4 or e7e8q", 10, 0
m_bye      db "Bye.", 10, 0

section .bss

pos        resb 200
backup     resb 200

knight_att resq 64
king_att   resq 64
pawn_att   resq 128              ; [color*64 + sq]

rmask      resq 64
bmask      resq 64
roff       resq 64               ; first entry of each square in rtab / btab
boff       resq 64
rtab       resq 102400           ; rook attacks indexed by pext
btab       resq 5248             ; bishop attacks indexed by pext

mlist      resd 256              ; pseudo-legal moves
legal      resd 256              ; legal moves
inbuf      resb 128
g_in       resq 1                ; FILE* for stdin

section .text

; ============================================================================
;  Table initialisation
; ============================================================================

; leaper_init(rdi = table, rsi = df list, rdx = dr list, ecx = count)
;   table[sq] = every (f + df, r + dr) that lands on the board.
;     rbx = sq   rbp = k   r12 = count   r9 = f   r10 = r
leaper_init:
    push rbx
    push rbp
    push r12
    mov r12d, ecx
    xor ebx, ebx
.sq:
    mov r9d, ebx
    and r9d, 7
    mov r10d, ebx
    shr r10d, 3
    xor eax, eax
    xor ebp, ebp
.k:
    mov r8d, [b=rsi, i=rbp, s=4]
    add r8d, r9d
    mov r11d, [b=rdx, i=rbp, s=4]
    add r11d, r10d
    cmp r8d, 7                   ; off board if f > 7 or r > 7 (unsigned)
    ja .skip
    cmp r11d, 7
    ja .skip
    lea rcx, [b=r8, i=r11, s=8]
    mov r8d, 1
    shlx r8, r8, rcx
    or rax, r8
.skip:
    inc ebp
    cmp ebp, r12d
    jb .k
    mov [b=rdi, i=rbx, s=8], rax
    inc ebx
    cmp ebx, 64
    jb .sq
    pop r12
    pop rbp
    pop rbx
    ret

; ray_mask(ecx = sq, rsi = df[4], rdi = dr[4]) -> rax
;   relevant occupancy: ray squares whose next square is still on the board.
;   keeps rbx rbp r12-r15, clobbers rcx rdx r8-r11
ray_mask:
    push rbx
    mov edx, ecx
    and edx, 7                   ; f0
    shr ecx, 3                   ; r0
    xor eax, eax
    xor ebx, ebx                 ; direction
.dir:
    mov r8d, edx
    mov r9d, ecx
.step:
    mov r10d, [b=rsi, i=rbx, s=4]
    mov r11d, [b=rdi, i=rbx, s=4]
    add r8d, r10d
    add r9d, r11d
    add r10d, r8d                ; square after this one
    add r11d, r9d
    cmp r10d, 7
    ja .next
    cmp r11d, 7
    ja .next
    lea r10, [b=r8, i=r9, s=8]
    mov r11d, 1
    shlx r11, r11, r10
    or rax, r11
    jmp .step
.next:
    inc ebx
    cmp ebx, 4
    jb .dir
    pop rbx
    ret

; ray_att(ecx = sq, rdx = occ, rsi = df[4], rdi = dr[4]) -> rax
;   slow ray walk, stops on the first blocker (blocker included).
;   keeps rbx rbp r12-r15 rdx, clobbers rcx r8-r11
ray_att:
    push rbx
    push rbp
    mov ebp, ecx
    and ebp, 7                   ; f0
    shr ecx, 3                   ; r0
    xor eax, eax
    xor ebx, ebx
.dir:
    mov r8d, ebp
    mov r9d, ecx
.step:
    add r8d, [b=rsi, i=rbx, s=4]
    add r9d, [b=rdi, i=rbx, s=4]
    cmp r8d, 7
    ja .next
    cmp r9d, 7
    ja .next
    lea r10, [b=r8, i=r9, s=8]
    mov r11d, 1
    shlx r11, r11, r10
    or rax, r11
    test r11, rdx
    je .step
.next:
    inc ebx
    cmp ebx, 4
    jb .dir
    pop rbp
    pop rbx
    ret

; slider_init(rdi = mask table, rsi = offset table, rdx = attack table,
;             rcx = df[4], r8 = dr[4])
;   for every square: mask, then every subset of the mask via pdep,
;   attack set stored at off[sq] + subset index (= pext(subset, mask)).
;     rbp = sq   r12 = mask   r13 = subset index   r14 = attacks
;     r15 = running offset   rbx = entries
;     [rsp] masks  [rsp+8] offsets  [rsp+16] df  [rsp+24] dr
slider_init:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    mov [b=rsp], rdi
    mov [b=rsp, d=8], rsi
    mov r14, rdx
    mov [b=rsp, d=16], rcx
    mov [b=rsp, d=24], r8
    xor ebp, ebp
    xor r15d, r15d
.sq:
    mov ecx, ebp
    mov rsi, [b=rsp, d=16]
    mov rdi, [b=rsp, d=24]
    call ray_mask
    mov r12, rax
    mov rcx, [b=rsp]
    mov [b=rcx, i=rbp, s=8], r12
    mov rcx, [b=rsp, d=8]
    mov [b=rcx, i=rbp, s=8], r15
    mov rbx, r12                 ; bit count with blsr
    xor ecx, ecx
.cnt:
    test rbx, rbx
    je .cnt_done
    blsr rbx, rbx
    inc ecx
    jmp .cnt
.cnt_done:
    mov ebx, 1
    shlx rbx, rbx, rcx           ; entries = 1 << bits
    xor r13d, r13d
.sub:
    pdep rdx, r13, r12           ; subset number -> occupancy
    mov ecx, ebp
    mov rsi, [b=rsp, d=16]
    mov rdi, [b=rsp, d=24]
    call ray_att
    lea rcx, [b=r15, i=r13, s=1]
    mov [b=r14, i=rcx, s=8], rax
    inc r13
    cmp r13, rbx
    jb .sub
    add r15, rbx
    inc ebp
    cmp ebp, 64
    jb .sq
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

init_tables:
    sub rsp, 8
    lea rdi, [b=knight_att]
    lea rsi, [b=knight_df]
    lea rdx, [b=knight_dr]
    mov ecx, 8
    call leaper_init
    lea rdi, [b=king_att]
    lea rsi, [b=king_df]
    lea rdx, [b=king_dr]
    mov ecx, 8
    call leaper_init
    lea rdi, [b=pawn_att]
    lea rsi, [b=wpawn_df]
    lea rdx, [b=wpawn_dr]
    mov ecx, 2
    call leaper_init
    lea rdi, [b=pawn_att, d=512]
    lea rsi, [b=bpawn_df]
    lea rdx, [b=bpawn_dr]
    mov ecx, 2
    call leaper_init
    lea rdi, [b=rmask]
    lea rsi, [b=roff]
    lea rdx, [b=rtab]
    lea rcx, [b=rook_df]
    lea r8, [b=rook_dr]
    call slider_init
    lea rdi, [b=bmask]
    lea rsi, [b=boff]
    lea rdx, [b=btab]
    lea rcx, [b=bish_df]
    lea r8, [b=bish_dr]
    call slider_init
    add rsp, 8
    ret

; init_pos() - start position from ib1..ib8
init_pos:
    push rbx
    lea rdi, [b=pos]
    xor esi, esi
    mov edx, POS_BYTES()
    call memset
    lea rbx, [b=pos]
    lea r8, [b=ib1]
    xor ecx, ecx
.l:
    movzx eax, byte [b=r8, i=rcx, s=1]
    mov [b=rbx, i=rcx, s=1, d=112], al
    test eax, eax
    je .n
    mov edx, 1
    shlx rdx, rdx, rcx
    dec eax
    or [b=rbx, i=rax, s=8], rdx
    xor r9d, r9d
    mov r10d, 1
    cmp eax, 6
    cmovae r9d, r10d             ; color = index >= 6
    or [b=rbx, i=r9, s=8, d=96], rdx
.n:
    inc ecx
    cmp ecx, 64
    jb .l
    mov [b=rbx, d=180], dword 15
    mov [b=rbx, d=184], dword 64
    mov [b=rbx, d=192], dword 1
    pop rbx
    ret

; ============================================================================
;  Attacks
; ============================================================================

; rook_att(rcx = sq, rdx = occ) -> rax      leaf, clobbers r8 r9
rook_att:
    lea r8, [b=rmask]
    mov r8, [b=r8, i=rcx, s=8]
    pext rax, rdx, r8
    lea r9, [b=roff]
    add rax, [b=r9, i=rcx, s=8]
    lea r9, [b=rtab]
    mov rax, [b=r9, i=rax, s=8]
    ret

; bishop_att(rcx = sq, rdx = occ) -> rax    leaf, clobbers r8 r9
bishop_att:
    lea r8, [b=bmask]
    mov r8, [b=r8, i=rcx, s=8]
    pext rax, rdx, r8
    lea r9, [b=boff]
    add rax, [b=r9, i=rcx, s=8]
    lea r9, [b=btab]
    mov rax, [b=r9, i=rax, s=8]
    ret

; attacked(rcx = sq, edx = attacker color) -> eax = 1 / 0
;   keeps rbx rbp rcx rsi rdi r12-r15, clobbers rax rdx r8-r11
attacked:
    imul r10d, edx, 48
    lea r11, [b=pos]
    add r10, r11                 ; r10 = &bb[by*6]
    mov eax, edx                 ; a pawn of the other color on sq hits these
    xor eax, 1
    shl eax, 6
    add eax, ecx
    lea r8, [b=pawn_att]
    mov rax, [b=r8, i=rax, s=8]
    and rax, [b=r10]
    jne .yes
    lea r8, [b=knight_att]
    mov rax, [b=r8, i=rcx, s=8]
    and rax, [b=r10, d=8]
    jne .yes
    lea r8, [b=king_att]
    mov rax, [b=r8, i=rcx, s=8]
    and rax, [b=r10, d=40]
    jne .yes
    mov rdx, [b=r11, d=96]
    or rdx, [b=r11, d=104]       ; all pieces
    call bishop_att
    mov r11, [b=r10, d=16]
    or r11, [b=r10, d=32]        ; bishops | queens
    test rax, r11
    jne .yes
    call rook_att
    mov r11, [b=r10, d=24]
    or r11, [b=r10, d=32]        ; rooks | queens
    test rax, r11
    setne al
    movzx eax, al
    ret
.yes:
    mov eax, 1
    ret

; in_check(edx = color) -> eax = 1 / 0
in_check:
    imul r8d, edx, 48
    lea r9, [b=pos]
    mov r8, [b=r9, i=r8, s=1, d=40]
    tzcnt rcx, r8                ; king square
    xor edx, 1
    jmp attacked

; ============================================================================
;  Move generation
; ============================================================================

; add_pawn_move(ecx = from, edx = to)   r14 = list  r15 = count
;   on the last rank emits four promotions (Q R B N).
;   clobbers rax r10 r11 only
add_pawn_move:
    mov eax, edx
    shl eax, 6
    or eax, ecx
    mov r10d, edx
    shr r10d, 3
    mov r11d, 7                  ; promotion rank: 7 white, 0 black
    cmp [b=pos, d=176], dword 0
    je .w
    xor r11d, r11d
.w:
    cmp r10d, r11d
    je .promo
    mov [b=r14, i=r15, s=4], eax
    inc r15d
    ret
.promo:
    mov r10d, 4
.pl:
    mov r11d, r10d
    shl r11d, 12
    or r11d, eax
    mov [b=r14, i=r15, s=4], r11d
    inc r15d
    dec r10d
    jne .pl
    ret

; gen_pseudo() -> mlist / mcount  (pseudo-legal moves for the side to move)
;     rbx = &pos   rbp = &bb[side*6] (later: back rank base)
;     r12 = piece type (later: castle rights)   r13 = piece set
;     r14 = list   r15 = count
;     [rsp] side  [rsp+8] own  [rsp+16] enemy  [rsp+24] all  [rsp+32] enemy color
gen_pseudo:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    lea r14, [b=mlist]
    xor r15d, r15d
    lea rbx, [b=pos]
    mov eax, [b=rbx, d=176]
    mov [b=rsp], eax
    mov rcx, [b=rbx, i=rax, s=8, d=96]
    mov [b=rsp, d=8], rcx
    xor eax, 1
    mov [b=rsp, d=32], eax
    mov rdx, [b=rbx, i=rax, s=8, d=96]
    mov [b=rsp, d=16], rdx
    or rcx, rdx
    mov [b=rsp, d=24], rcx
    mov eax, [b=rsp]
    imul ebp, eax, 48
    add rbp, rbx

; ---- pawns -------------------------------------------------------------------
    mov r13, [b=rbp]
.pawn:
    test r13, r13
    je .pieces
    tzcnt rcx, r13               ; from
    blsr r13, r13
    mov r8d, 8                   ; push direction
    cmp [b=rsp], dword 0
    je .pd
    mov r8d, -8
.pd:
    mov edx, ecx
    add edx, r8d
    cmp [b=rbx, i=rdx, s=1, d=112], byte 0
    jne .pcap
    call add_pawn_move
    mov eax, ecx
    shr eax, 3
    mov r10d, 1                  ; start rank
    cmp [b=rsp], dword 0
    je .ps
    mov r10d, 6
.ps:
    cmp eax, r10d
    jne .pcap
    add edx, r8d
    cmp [b=rbx, i=rdx, s=1, d=112], byte 0
    jne .pcap
    mov eax, edx
    shl eax, 6
    or eax, ecx
    mov [b=r14, i=r15, s=4], eax
    inc r15d
.pcap:
    mov eax, [b=rsp]
    shl eax, 6
    add eax, ecx
    lea r10, [b=pawn_att]
    mov rsi, [b=r10, i=rax, s=8]
    mov rdi, [b=rsp, d=16]
    and rdi, rsi                 ; normal captures
    mov eax, [b=rbx, d=184]
    cmp eax, 64
    je .pc_loop
    shrx r10, rsi, rax           ; en passant square attacked by this pawn?
    test r10d, 1
    je .pc_loop
    mov r11d, 1
    shlx r11, r11, rax
    or rdi, r11
.pc_loop:
    test rdi, rdi
    je .pawn
    tzcnt rdx, rdi
    blsr rdi, rdi
    call add_pawn_move
    jmp .pc_loop

; ---- knights, bishops, rooks, queens, king ----------------------------------------
.pieces:
    mov r12d, 1
.type:
    mov r13, [b=rbp, i=r12, s=8]
.pc:
    test r13, r13
    je .type_next
    tzcnt rcx, r13
    blsr r13, r13
    cmp r12d, 1
    je .kn
    cmp r12d, 5
    je .kg
    xor esi, esi
    mov rdx, [b=rsp, d=24]
    cmp r12d, 3
    je .rk
    call bishop_att              ; bishop or queen
    mov rsi, rax
    cmp r12d, 2
    je .targets
.rk:
    call rook_att                ; rook or queen
    or rsi, rax
    jmp .targets
.kn:
    lea r8, [b=knight_att]
    mov rsi, [b=r8, i=rcx, s=8]
    jmp .targets
.kg:
    lea r8, [b=king_att]
    mov rsi, [b=r8, i=rcx, s=8]
.targets:
    mov r8, [b=rsp, d=8]
    andn rdi, r8, rsi            ; attacks & ~own
.tl:
    test rdi, rdi
    je .pc
    tzcnt rdx, rdi
    blsr rdi, rdi
    mov eax, edx
    shl eax, 6
    or eax, ecx
    mov [b=r14, i=r15, s=4], eax
    inc r15d
    jmp .tl
.type_next:
    inc r12d
    cmp r12d, 6
    jb .type

; ---- castling ------------------------------------------------------------------------
;      rights imply king and rook are on their squares.  The king may not be in
;      check or cross an attacked square; the landing square is checked by the
;      legality filter.
    mov ecx, [b=rsp]
    add ecx, ecx
    mov eax, [b=rbx, d=180]
    shrx eax, eax, ecx
    and eax, 3
    je .done
    mov r12d, eax                ; bit 0 = O-O, bit 1 = O-O-O
    mov eax, [b=rsp]
    imul ebp, eax, 56            ; back rank base
    mov ecx, ebp
    add ecx, 4
    mov edx, [b=rsp, d=32]
    call attacked
    test eax, eax
    jne .done
    lea rsi, [b=rbx, i=rbp, s=1, d=112]
    test r12d, 1
    je .cq
    movzx eax, byte [b=rsi, d=5]
    movzx edx, byte [b=rsi, d=6]
    or eax, edx
    jne .cq
    mov ecx, ebp
    add ecx, 5
    mov edx, [b=rsp, d=32]
    call attacked
    test eax, eax
    jne .cq
    mov eax, ebp
    add eax, 6
    shl eax, 6
    mov ecx, ebp
    add ecx, 4
    or eax, ecx
    mov [b=r14, i=r15, s=4], eax
    inc r15d
.cq:
    test r12d, 2
    je .done
    movzx eax, byte [b=rsi, d=1]
    movzx edx, byte [b=rsi, d=2]
    or eax, edx
    movzx edx, byte [b=rsi, d=3]
    or eax, edx
    jne .done
    mov ecx, ebp
    add ecx, 3
    mov edx, [b=rsp, d=32]
    call attacked
    test eax, eax
    jne .done
    mov eax, ebp
    add eax, 2
    shl eax, 6
    mov ecx, ebp
    add ecx, 4
    or eax, ecx
    mov [b=r14, i=r15, s=4], eax
    inc r15d
.done:
    mov [b=mcount], r15d
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; ============================================================================
;  make_move(edi = move)  - plays the move on pos and flips the side
;     rcx = from  rdx = to  r8 = promo  r9 = side  r10 = piece index  r12 = type
;     rsi = from bit  rdi = to bit   rbp / r11 / r13 = temporaries
; ============================================================================
make_move:
    push rbx
    push rbp
    push r12
    push r13
    lea rbx, [b=pos]
    mov ecx, edi
    and ecx, 63
    mov edx, edi
    shr edx, 6
    and edx, 63
    mov r8d, edi
    shr r8d, 12
    mov r9d, [b=rbx, d=176]
    movzx r10d, byte [b=rbx, i=rcx, s=1, d=112]
    dec r10d                     ; color*6 + type
    imul r11d, r9d, 6
    mov r12d, r10d
    sub r12d, r11d               ; type
    inc dword [b=rbx, d=188]
    mov eax, 1
    shlx rsi, rax, rcx
    shlx rdi, rax, rdx

    ; capture on the target square
    movzx r13d, byte [b=rbx, i=rdx, s=1, d=112]
    test r13d, r13d
    je .nocap
    dec r13d
    xor [b=rbx, i=r13, s=8], rdi
    mov eax, r9d
    xor eax, 1
    xor [b=rbx, i=rax, s=8, d=96], rdi
    mov [b=rbx, d=188], dword 0
.nocap:
    mov r11, rsi
    or r11, rdi
    xor [b=rbx, i=r10, s=8], r11
    xor [b=rbx, i=r9, s=8, d=96], r11
    inc r10d
    mov [b=rbx, i=rdx, s=1, d=112], r10b
    mov [b=rbx, i=rcx, s=1, d=112], byte 0
    mov ebp, [b=rbx, d=184]      ; old ep square
    mov [b=rbx, d=184], dword 64
    test r12d, r12d
    jne .not_pawn

; ---- pawn ---------------------------------------------------------------------------
    mov [b=rbx, d=188], dword 0
    cmp edx, ebp
    jne .no_ep
    mov r11d, edx                ; the captured pawn stands behind the ep square
    sub r11d, 8
    test r9d, r9d
    je .epw
    add r11d, 16
.epw:
    mov eax, 1
    shlx rax, rax, r11
    mov r13d, r9d
    xor r13d, 1
    imul ebp, r13d, 6
    xor [b=rbx, i=rbp, s=8], rax
    xor [b=rbx, i=r13, s=8, d=96], rax
    mov [b=rbx, i=r11, s=1, d=112], byte 0
.no_ep:
    test r8d, r8d
    je .no_promo
    dec r10d                     ; pawn index = side*6
    xor [b=rbx, i=r10, s=8], rdi
    add r10d, r8d
    or [b=rbx, i=r10, s=8], rdi
    inc r10d
    mov [b=rbx, i=rdx, s=1, d=112], r10b
.no_promo:
    mov eax, edx
    sub eax, ecx
    cmp eax, 16
    je .dbl
    cmp eax, -16
    jne .rights
.dbl:
    mov eax, edx
    add eax, ecx
    shr eax, 1
    mov [b=rbx, d=184], eax
    jmp .rights

; ---- king: castling moves the rook too -------------------------------------------------
.not_pawn:
    cmp r12d, 5
    jne .rights
    mov eax, edx
    sub eax, ecx
    cmp eax, 2
    je .ks
    cmp eax, 0xFFFFFFFE
    jne .rights
    mov r11d, ecx                ; O-O-O: rook a -> d
    sub r11d, 4
    mov r13d, ecx
    dec r13d
    jmp .rook
.ks:
    mov r11d, ecx                ; O-O:   rook h -> f
    add r11d, 3
    mov r13d, ecx
    inc r13d
.rook:
    mov eax, 1
    shlx r8, rax, r11
    shlx rax, rax, r13
    or r8, rax
    imul ebp, r9d, 6
    add ebp, 3
    xor [b=rbx, i=rbp, s=8], r8
    xor [b=rbx, i=r9, s=8, d=96], r8
    inc ebp
    mov eax, ebp
    mov [b=rbx, i=r13, s=1, d=112], al
    mov [b=rbx, i=r11, s=1, d=112], byte 0

.rights:
    lea r11, [b=cm1]
    movzx eax, byte [b=r11, i=rcx, s=1]
    movzx r8d, byte [b=r11, i=rdx, s=1]
    and eax, r8d
    and [b=rbx, d=180], eax
    add [b=rbx, d=192], r9d      ; fullmove++ after black
    xor r9d, 1
    mov [b=rbx, d=176], r9d
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; gen_legal() -> eax = number of legal moves (legal / lcount)
;   copy-make: save pos, play, test own king, restore
gen_legal:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call gen_pseudo
    lea r12, [b=mlist]
    lea r13, [b=legal]
    xor r14d, r14d
    xor r15d, r15d
.l:
    cmp r14d, [b=mcount]
    jae .done
    lea rdi, [b=backup]
    lea rsi, [b=pos]
    mov edx, POS_BYTES()
    call memcpy
    mov edi, [b=r12, i=r14, s=4]
    call make_move
    mov edx, [b=pos, d=176]
    xor edx, 1                   ; the side that just moved
    call in_check
    mov ebx, eax
    lea rdi, [b=pos]
    lea rsi, [b=backup]
    mov edx, POS_BYTES()
    call memcpy
    test ebx, ebx
    jne .next
    mov eax, [b=r12, i=r14, s=4]
    mov [b=r13, i=r15, s=4], eax
    inc r15d
.next:
    inc r14d
    jmp .l
.done:
    mov [b=lcount], r15d
    mov eax, r15d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; find_legal(edi = move) -> eax = move or -1        leaf
find_legal:
    lea r8, [b=legal]
    mov r9d, [b=lcount]
    xor ecx, ecx
.l:
    cmp ecx, r9d
    jae .nf
    cmp [b=r8, i=rcx, s=4], edi
    je .found
    inc ecx
    jmp .l
.found:
    mov eax, edi
    ret
.nf:
    mov eax, -1
    ret

; ============================================================================
;  Input / output
; ============================================================================

; parse_move(rdi = text) -> eax = move or -1        leaf
parse_move:
    movzx eax, byte [b=rdi]
    sub eax, 'a'
    cmp eax, 7
    ja .bad
    movzx ecx, byte [b=rdi, d=1]
    sub ecx, '1'
    cmp ecx, 7
    ja .bad
    movzx edx, byte [b=rdi, d=2]
    sub edx, 'a'
    cmp edx, 7
    ja .bad
    movzx r8d, byte [b=rdi, d=3]
    sub r8d, '1'
    cmp r8d, 7
    ja .bad
    movzx r9d, byte [b=rdi, d=4]
    or r9d, 0x20                 ; lower case; NUL becomes a space
    xor r10d, r10d
    mov r11d, 1
    cmp r9d, 'n'
    cmove r10d, r11d
    mov r11d, 2
    cmp r9d, 'b'
    cmove r10d, r11d
    mov r11d, 3
    cmp r9d, 'r'
    cmove r10d, r11d
    mov r11d, 4
    cmp r9d, 'q'
    cmove r10d, r11d
    cmp r9d, 0x20                ; something after the squares must be a piece letter
    je .ok
    test r10d, r10d
    je .bad
.ok:
    lea rax, [b=rax, i=rcx, s=8]
    lea rdx, [b=rdx, i=r8, s=8]
    shl edx, 6
    or eax, edx
    shl r10d, 12
    or eax, r10d
    ret
.bad:
    mov eax, -1
    ret

; print_board()      r12 = rank  r13 = file
print_board:
    push rbx
    push r12
    push r13
    lea rdi, [b=m_files]
    xor eax, eax
    call printf
    mov r12d, 7
.rank:
    lea rdi, [b=fmt_rank]
    mov esi, r12d
    inc esi
    xor eax, eax
    call printf
    xor r13d, r13d
.file:
    lea rbx, [b=pos]
    lea r8, [b=r13, i=r12, s=8]
    movzx eax, byte [b=rbx, i=r8, s=1, d=112]
    lea r9, [b=glyphs]
    lea rcx, [b=r9, i=rax, s=4]  ; glyph string for this piece
    lea rdx, [b=s_fgw]
    lea r10, [b=s_fgb]
    cmp eax, 7
    cmovae rdx, r10              ; black piece colour
    mov r11d, r12d
    add r11d, r13d
    mov esi, 137                 ; dark square
    mov r10d, 180                ; light square
    test r11d, 1
    cmovne esi, r10d
    lea rdi, [b=fmt_cell]
    xor eax, eax
    call printf
    inc r13d
    cmp r13d, 8
    jb .file
    lea rdi, [b=fmt_rowend]
    mov esi, r12d
    inc esi
    xor eax, eax
    call printf
    dec r12d
    jge .rank
    lea rdi, [b=m_files]
    xor eax, eax
    call printf
    pop r13
    pop r12
    pop rbx
    ret

; print_moves()   lists the legal moves as e2e4 / e7e8q
print_moves:
    push rbx
    push r12
    push r13
    lea r12, [b=legal]
    xor ebx, ebx
.l:
    cmp ebx, [b=lcount]
    jae .d
    mov eax, [b=r12, i=rbx, s=4]
    mov esi, eax
    and esi, 7
    add esi, 'a'
    mov edx, eax
    shr edx, 3
    and edx, 7
    add edx, '1'
    mov ecx, eax
    shr ecx, 6
    and ecx, 7
    add ecx, 'a'
    mov r8d, eax
    shr r8d, 9
    and r8d, 7
    add r8d, '1'
    shr eax, 12
    lea r10, [b=prch]
    movzx r9d, byte [b=r10, i=rax, s=1]
    lea rdi, [b=fmt_mv]
    xor eax, eax
    call printf
    inc ebx
    jmp .l
.d:
    lea rdi, [b=m_nl]
    xor eax, eax
    call printf
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
;  _start   (rsp is 16-aligned here; nothing is pushed, ends with exit)
;     r12 = legal move count   r13 = in check   r14 = input cursor
;     r15 = parsed move        (callee-saved, nobody to save them for)
; ============================================================================
_start:
    call init_tables
    call init_pos
    xor edi, edi
    lea rsi, [b=s_r]
    call fdopen
    mov [b=g_in], rax
    lea rdi, [b=m_banner]
    xor eax, eax
    call printf

.turn:
    call print_board
    call gen_legal
    mov r12d, eax
    mov edx, [b=pos, d=176]
    call in_check
    mov r13d, eax
    test r12d, r12d
    jne .alive
    test r13d, r13d
    je .stale
    lea rsi, [b=s_white]
    lea rcx, [b=s_black]
    cmp [b=pos, d=176], dword 0
    cmove rsi, rcx               ; white is mated -> black wins
    lea rdi, [b=m_mate]
    xor eax, eax
    call printf
    jmp .quit
.stale:
    lea rdi, [b=m_stale]
    xor eax, eax
    call printf
    jmp .quit

.alive:
    cmp [b=pos, d=188], dword 100
    jb .mat
    lea rdi, [b=m_fifty]
    xor eax, eax
    call printf
    jmp .quit

; insufficient material: only kings, or kings + one knight / bishop
.mat:
    mov rax, [b=pos, d=96]
    or rax, [b=pos, d=104]
    mov rdx, [b=pos, d=40]
    or rdx, [b=pos, d=88]
    andn rax, rdx, rax           ; everything except the kings
    test rax, rax
    je .draw_mat
    blsr rdx, rax
    test rdx, rdx
    jne .chk                     ; two or more pieces left
    mov rdx, [b=pos, d=8]
    or rdx, [b=pos, d=16]
    or rdx, [b=pos, d=56]
    or rdx, [b=pos, d=64]
    test rax, rdx
    je .chk
.draw_mat:
    lea rdi, [b=m_material]
    xor eax, eax
    call printf
    jmp .quit

.chk:
    test r13d, r13d
    je .prompt
    lea rdi, [b=m_check]
    xor eax, eax
    call printf

.prompt:
    lea rsi, [b=s_white]
    lea rcx, [b=s_black]
    cmp [b=pos, d=176], dword 0
    cmovne rsi, rcx
    mov edx, [b=pos, d=192]
    lea rdi, [b=m_prompt]
    xor eax, eax
    call printf
    xor edi, edi
    call fflush
    lea rdi, [b=inbuf]
    mov esi, 128
    mov rdx, [b=g_in]
    call fgets
    test rax, rax
    je .quit_nl
    lea rdi, [b=inbuf]
    lea rsi, [b=s_crlf]
    call strcspn
    lea rdi, [b=inbuf]
    mov [b=rdi, i=rax, s=1], byte 0
.sk:
    movzx eax, byte [b=rdi]
    cmp eax, 32
    je .adv
    cmp eax, 9
    jne .cmd
.adv:
    inc rdi
    jmp .sk
.cmd:
    mov r14, rdi
    cmp [b=r14], byte 0
    je .prompt
    mov rdi, r14
    lea rsi, [b=s_quit]
    call strcasecmp
    test eax, eax
    je .quit
    mov rdi, r14
    lea rsi, [b=s_exit]
    call strcasecmp
    test eax, eax
    je .quit
    mov rdi, r14
    lea rsi, [b=s_moves]
    call strcasecmp
    test eax, eax
    jne .help
    call print_moves
    jmp .prompt
.help:
    mov rdi, r14
    lea rsi, [b=s_help]
    call strcasecmp
    test eax, eax
    jne .mv
    lea rdi, [b=m_help]
    xor eax, eax
    call printf
    jmp .prompt
.mv:
    mov rdi, r14
    call parse_move
    cmp eax, -1
    jne .look
    lea rdi, [b=m_badinput]
    xor eax, eax
    call printf
    jmp .prompt
.look:
    mov r15d, eax
    mov edi, eax
    call find_legal
    cmp eax, -1
    jne .play
    cmp r15d, 0x1000             ; no promotion letter given: try queen
    jae .illegal
    mov edi, r15d
    or edi, 0x4000
    call find_legal
    cmp eax, -1
    jne .play
.illegal:
    lea rdi, [b=m_illegal]
    xor eax, eax
    call printf
    jmp .prompt
.play:
    mov edi, eax
    call make_move
    jmp .turn

.quit_nl:
    lea rdi, [b=m_nl]
    xor eax, eax
    call printf
.quit:
    lea rdi, [b=m_bye]
    xor eax, eax
    call printf
    xor edi, edi
    call exit