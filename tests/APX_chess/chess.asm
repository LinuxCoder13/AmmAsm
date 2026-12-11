; ===================================================================================
;                         AmmAsm Chess - APX + BMI build
; ===================================================================================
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
;  APX:
;    EGPR r16-r31, NDD three-operand ALU and cmov, CCMP chains,
;    {zu} setcc, PUSH2 / POP2 prologues.
;  BMI instructions use only legacy registers (rax..r15).
;
;  Register convention (same as Aasm.asm):
;    r16-r23  scratch, never live across a call
;    r24-r31  callee-saved, saved with push2 / pop2
;    every function is entered with rsp = 8 mod 16: one plain push (or an odd
;    number of saved registers in total) keeps push2 and libc calls aligned.
;
;  Build:  ./aasm chess.asm -c chess.o
;          gcc -nostartfiles -no-pie chess.o -o chess
;  Run:    ./chess              (APX CPU)
;          sde64 -future -- ./chess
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

m_banner   db 10, "  AmmAsm Chess (APX + BMI build)", 10, "  Type help for commands.", 10, 10, 0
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
;   table[sq] = every (f + df, r + dr) that lands on the board.   leaf
leaper_init:
    mov r20d, ecx
    xor r21d, r21d               ; sq
.sq:
    and r9d, r21d, 7             ; f
    shr r10d, r21d, 3            ; r
    xor eax, eax
    xor r22d, r22d               ; k
.k:
    mov r8d, [b=rsi, i=r22, s=4]
    add r8d, r9d
    mov r11d, [b=rdx, i=r22, s=4]
    add r11d, r10d
    cmp r8d, 7                   ; off board if f > 7 or r > 7 (unsigned)
    ccmpbe {dfv=} r11d, 7
    ja .skip
    lea rcx, [b=r8, i=r11, s=8]
    mov r8d, 1
    shlx r8, r8, rcx
    or rax, r8
.skip:
    inc r22d
    cmp r22d, r20d
    jb .k
    mov [b=rdi, i=r21, s=8], rax
    inc r21d
    cmp r21d, 64
    jb .sq
    ret

; ray_mask(ecx = sq, rsi = df[4], rdi = dr[4]) -> rax
;   relevant occupancy: ray squares whose next square is still on the board.
;   leaf, clobbers r8-r11 r16-r18
ray_mask:
    and r16d, ecx, 7
    shr r17d, ecx, 3
    xor eax, eax
    xor r18d, r18d
.dir:
    mov r8d, r16d
    mov r9d, r17d
.step:
    mov r10d, [b=rsi, i=r18, s=4]
    mov r11d, [b=rdi, i=r18, s=4]
    add r8d, r10d
    add r9d, r11d
    add r10d, r8d                ; square after this one
    add r11d, r9d
    cmp r10d, 7
    ccmpbe {dfv=} r11d, 7
    ja .next
    lea r10, [b=r8, i=r9, s=8]
    mov r11d, 1
    shlx r11, r11, r10
    or rax, r11
    jmp .step
.next:
    inc r18d
    cmp r18d, 4
    jb .dir
    ret

; ray_att(ecx = sq, rdx = occ, rsi = df[4], rdi = dr[4]) -> rax
;   slow ray walk, stops on the first blocker (blocker included).
;   leaf, clobbers r8-r11 r16-r18
ray_att:
    and r16d, ecx, 7
    shr r17d, ecx, 3
    xor eax, eax
    xor r18d, r18d
.dir:
    mov r8d, r16d
    mov r9d, r17d
.step:
    add r8d, [b=rsi, i=r18, s=4]
    add r9d, [b=rdi, i=r18, s=4]
    cmp r8d, 7
    ccmpbe {dfv=} r9d, 7
    ja .next
    lea r10, [b=r8, i=r9, s=8]
    mov r11d, 1
    shlx r11, r11, r10
    or rax, r11
    test r11, rdx
    je .step
.next:
    inc r18d
    cmp r18d, 4
    jb .dir
    ret

; slider_init(rdi = mask table, rsi = offset table, rdx = attack table,
;             rcx = df[4], r8 = dr[4])
;   for every square: mask, then every subset of the mask via pdep,
;   attack set stored at off[sq] + subset index (= pext(subset, mask)).
;     r24 masks  r25 offsets  r26 attacks  r27 df  r28 dr
;     r29 sq     r30 running offset  r31 entries   r12 mask  r13 subset index
slider_init:
    push rbx
    push2 r12, r13
    push2 r24, r25
    push2 r26, r27
    push2 r28, r29
    push2 r30, r31
    mov r24, rdi
    mov r25, rsi
    mov r26, rdx
    mov r27, rcx
    mov r28, r8
    xor r29d, r29d
    xor r30d, r30d
.sq:
    mov ecx, r29d
    mov rsi, r27
    mov rdi, r28
    call ray_mask
    mov r12, rax
    mov [b=r24, i=r29, s=8], r12
    mov [b=r25, i=r29, s=8], r30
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
    mov r31, rbx
    xor r13d, r13d
.sub:
    pdep rdx, r13, r12           ; subset number -> occupancy
    mov ecx, r29d
    mov rsi, r27
    mov rdi, r28
    call ray_att
    add rbx, r30, r13
    mov [b=r26, i=rbx, s=8], rax
    inc r13
    cmp r13, r31
    jb .sub
    add r30, r31
    inc r29d
    cmp r29d, 64
    jb .sq
    pop2 r31, r30
    pop2 r29, r28
    pop2 r27, r26
    pop2 r25, r24
    pop2 r13, r12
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
    cmovae r9d, r9d, r10d        ; color = index >= 6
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
;   keeps rbx rsi rdi rcx r12-r15 r24-r31, clobbers rax rdx r8-r11 r16-r22
attacked:
    lea r16, [b=pos]
    imul r17d, edx, 48
    add r17, r16                 ; r17 = &bb[by*6]
    xor r18d, edx, 1             ; a pawn of the other color on sq hits these
    shl r18d, 6
    add r18d, ecx
    lea r19, [b=pawn_att]
    mov rax, [b=r19, i=r18, s=8]
    and rax, [b=r17]
    jne .yes
    lea r19, [b=knight_att]
    mov rax, [b=r19, i=rcx, s=8]
    and rax, [b=r17, d=8]
    jne .yes
    lea r19, [b=king_att]
    mov rax, [b=r19, i=rcx, s=8]
    and rax, [b=r17, d=40]
    jne .yes
    mov rdx, [b=r16, d=96]
    or rdx, [b=r16, d=104]       ; all pieces
    mov r20, [b=r17, d=32]       ; queens
    mov r21, [b=r17, d=16]
    or r21, r20                  ; bishops | queens
    mov r22, [b=r17, d=24]
    or r22, r20                  ; rooks | queens
    call bishop_att
    test rax, r21
    jne .yes
    call rook_att
    test rax, r22
    {zu} setne al
    ret
.yes:
    mov eax, 1
    ret

; in_check(edx = color) -> eax = 1 / 0
in_check:
    lea r16, [b=pos]
    imul r17d, edx, 48
    mov r8, [b=r16, i=r17, s=1, d=40]
    tzcnt rcx, r8                ; king square
    xor edx, 1
    jmp attacked

; ============================================================================
;  Move generation
; ============================================================================

; add_pawn_move(ecx = from, edx = to)   r14 = list  r15 = count  r24 = side
;   on the last rank emits four promotions (Q R B N).
;   clobbers rax r10 r11 r16
add_pawn_move:
    shl eax, edx, 6
    or eax, ecx
    shr r10d, edx, 3
    mov r11d, 7
    xor r16d, r16d
    test r24d, r24d
    cmovne r11d, r11d, r16d      ; promotion rank: 7 white, 0 black
    cmp r10d, r11d
    je .promo
    mov [b=r14, i=r15, s=4], eax
    inc r15d
    ret
.promo:
    mov r10d, 4
.pl:
    shl r11d, r10d, 12
    or r11d, eax
    mov [b=r14, i=r15, s=4], r11d
    inc r15d
    dec r10d
    jne .pl
    ret

; gen_pseudo() -> mlist / mcount  (pseudo-legal moves for the side to move)
;     rbx = &pos   r12 = own pieces   r25 = all   r26 = enemy pieces
;     r24 = side   r27 = &bb[side*6]  r28 = piece type
;     r13 = piece set   r14 = list   r15 = count
gen_pseudo:
    push rbx
    push2 r12, r13
    push2 r14, r15
    push2 r24, r25
    push2 r26, r27
    push2 r28, r29
    lea r14, [b=mlist]
    xor r15d, r15d
    lea rbx, [b=pos]
    mov r24d, [b=rbx, d=176]
    xor r16d, r24d, 1
    mov r12, [b=rbx, i=r24, s=8, d=96]
    mov r26, [b=rbx, i=r16, s=8, d=96]
    or r25, r12, r26
    imul r27d, r24d, 48
    add r27, rbx

; ---- pawns -------------------------------------------------------------------
    mov r13, [b=r27]
.pawn:
    test r13, r13
    je .pieces
    tzcnt rcx, r13               ; from
    blsr r13, r13
    mov r8d, 8
    mov r9d, -8
    test r24d, r24d
    cmovne r8d, r8d, r9d         ; push direction
    add edx, ecx, r8d
    cmp [b=rbx, i=rdx, s=1, d=112], byte 0
    jne .pcap
    call add_pawn_move
    shr eax, ecx, 3
    mov r10d, 1
    mov r11d, 6
    test r24d, r24d
    cmovne r10d, r10d, r11d      ; start rank
    cmp eax, r10d
    jne .pcap
    add edx, r8d
    cmp [b=rbx, i=rdx, s=1, d=112], byte 0
    jne .pcap
    shl eax, edx, 6
    or eax, ecx
    mov [b=r14, i=r15, s=4], eax
    inc r15d
.pcap:
    shl eax, r24d, 6
    add eax, ecx
    lea r10, [b=pawn_att]
    mov rsi, [b=r10, i=rax, s=8]
    and rdi, rsi, r26            ; normal captures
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
    mov r28d, 1
.type:
    mov r13, [b=r27, i=r28, s=8]
.pc:
    test r13, r13
    je .type_next
    tzcnt rcx, r13
    blsr r13, r13
    cmp r28d, 1
    je .kn
    cmp r28d, 5
    je .kg
    xor esi, esi
    mov rdx, r25
    cmp r28d, 3
    je .rk
    call bishop_att              ; bishop or queen
    mov rsi, rax
    cmp r28d, 2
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
    andn rdi, r12, rsi           ; attacks & ~own
.tl:
    test rdi, rdi
    je .pc
    tzcnt rdx, rdi
    blsr rdi, rdi
    shl eax, edx, 6
    or eax, ecx
    mov [b=r14, i=r15, s=4], eax
    inc r15d
    jmp .tl
.type_next:
    inc r28d
    cmp r28d, 6
    jb .type

; ---- castling ------------------------------------------------------------------------
;      rights imply king and rook are on their squares.  The king may not be in
;      check or cross an attacked square; the landing square is checked by the
;      legality filter.
    add ecx, r24d, r24d
    mov eax, [b=rbx, d=180]
    shrx eax, eax, ecx
    and eax, 3
    je .done
    mov r13d, eax                ; bit 0 = O-O, bit 1 = O-O-O
    imul r28d, r24d, 56          ; back rank base
    xor r29d, r24d, 1            ; enemy
    add ecx, r28d, 4
    mov edx, r29d
    call attacked
    test eax, eax
    jne .done
    lea rsi, [b=rbx, i=r28, s=1, d=112]
    test r13d, 1
    je .cq
    movzx eax, byte [b=rsi, d=5]
    movzx edx, byte [b=rsi, d=6]
    test eax, eax
    ccmpe {dfv=} edx, 0
    jne .cq
    add ecx, r28d, 5
    mov edx, r29d
    call attacked
    test eax, eax
    jne .cq
    add eax, r28d, 6
    shl eax, 6
    add ecx, r28d, 4
    or eax, ecx
    mov [b=r14, i=r15, s=4], eax
    inc r15d
.cq:
    test r13d, 2
    je .done
    movzx eax, byte [b=rsi, d=1]
    movzx edx, byte [b=rsi, d=2]
    movzx r8d, byte [b=rsi, d=3]
    test eax, eax
    ccmpe {dfv=} edx, 0
    ccmpe {dfv=} r8d, 0
    jne .done
    add ecx, r28d, 3
    mov edx, r29d
    call attacked
    test eax, eax
    jne .done
    add eax, r28d, 2
    shl eax, 6
    add ecx, r28d, 4
    or eax, ecx
    mov [b=r14, i=r15, s=4], eax
    inc r15d
.done:
    mov [b=mcount], r15d
    pop2 r29, r28
    pop2 r27, r26
    pop2 r25, r24
    pop2 r15, r14
    pop2 r13, r12
    pop rbx
    ret

; ============================================================================
;  make_move(edi = move)  - plays the move on pos and flips the side
;     rcx = from  rdx = to  r8 = promo  r9 = side  r10 = piece index  r12 = type
;     rsi = from bit  rdi = to bit
; ============================================================================
make_move:
    push rbx
    push2 r12, r13
    lea rbx, [b=pos]
    and ecx, edi, 63
    shr edx, edi, 6
    and edx, 63
    shr r8d, edi, 12
    mov r9d, [b=rbx, d=176]
    movzx r10d, byte [b=rbx, i=rcx, s=1, d=112]
    dec r10d                     ; color*6 + type
    imul r11d, r9d, 6
    sub r12d, r10d, r11d         ; type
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
    xor r16d, r9d, 1
    xor [b=rbx, i=r16, s=8, d=96], rdi
    mov [b=rbx, d=188], dword 0
.nocap:
    or r17, rsi, rdi
    xor [b=rbx, i=r10, s=8], r17
    xor [b=rbx, i=r9, s=8, d=96], r17
    inc r10d
    mov [b=rbx, i=rdx, s=1, d=112], r10b
    mov [b=rbx, i=rcx, s=1, d=112], byte 0
    mov r18d, [b=rbx, d=184]     ; old ep square
    mov [b=rbx, d=184], dword 64
    test r12d, r12d
    jne .not_pawn

; ---- pawn ---------------------------------------------------------------------------
    mov [b=rbx, d=188], dword 0
    cmp edx, r18d
    jne .no_ep
    sub r19d, edx, 8             ; the captured pawn stands behind the ep square
    add r20d, edx, 8
    test r9d, r9d
    cmovne r19d, r19d, r20d
    mov r11d, r19d
    mov eax, 1
    shlx rax, rax, r11
    xor r16d, r9d, 1
    imul r21d, r16d, 6
    xor [b=rbx, i=r21, s=8], rax
    xor [b=rbx, i=r16, s=8, d=96], rax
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
    sub eax, edx, ecx
    cmp eax, 16
    ccmpne {dfv=zf} eax, -16
    jne .rights
    add eax, edx, ecx
    shr eax, 1
    mov [b=rbx, d=184], eax
    jmp .rights

; ---- king: castling moves the rook too -------------------------------------------------
.not_pawn:
    cmp r12d, 5
    jne .rights
    sub eax, edx, ecx
    cmp eax, 2
    ccmpne {dfv=zf} eax, 0xFFFFFFFE
    jne .rights
    add r19d, ecx, 3             ; O-O:   rook h -> f
    add r20d, ecx, 1
    sub r21d, ecx, 4             ; O-O-O: rook a -> d
    sub r22d, ecx, 1
    cmp eax, 2
    cmovne r19d, r19d, r21d
    cmovne r20d, r20d, r22d
    mov eax, 1
    mov r11d, r19d
    shlx r8, rax, r11
    mov r11d, r20d
    shlx r11, rax, r11
    or r8, r11
    imul r21d, r9d, 6
    add r21d, 3
    xor [b=rbx, i=r21, s=8], r8
    xor [b=rbx, i=r9, s=8, d=96], r8
    inc r21d
    mov [b=rbx, i=r20, s=1, d=112], r21b
    mov [b=rbx, i=r19, s=1, d=112], byte 0

.rights:
    lea r16, [b=cm1]
    movzx eax, byte [b=r16, i=rcx, s=1]
    movzx r17d, byte [b=r16, i=rdx, s=1]
    and eax, r17d
    and [b=rbx, d=180], eax
    add [b=rbx, d=192], r9d      ; fullmove++ after black
    xor r9d, 1
    mov [b=rbx, d=176], r9d
    pop2 r13, r12
    pop rbx
    ret

; gen_legal() -> eax = number of legal moves (legal / lcount)
;   copy-make: save pos, play, test own king, restore
gen_legal:
    push rbx
    push2 r12, r13
    push2 r14, r15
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
    pop2 r15, r14
    pop2 r13, r12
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
    movzx ecx, byte [b=rdi, d=1]
    sub ecx, '1'
    movzx edx, byte [b=rdi, d=2]
    sub edx, 'a'
    movzx r8d, byte [b=rdi, d=3]
    sub r8d, '1'
    cmp eax, 7
    ccmpbe {dfv=} ecx, 7
    ccmpbe {dfv=} edx, 7
    ccmpbe {dfv=} r8d, 7
    ja .bad
    movzx r9d, byte [b=rdi, d=4]
    or r9d, 0x20                 ; lower case; NUL becomes a space
    xor r10d, r10d
    mov r11d, 1
    mov r16d, 2
    mov r17d, 3
    mov r18d, 4
    cmp r9d, 'n'
    cmove r10d, r10d, r11d
    cmp r9d, 'b'
    cmove r10d, r10d, r16d
    cmp r9d, 'r'
    cmove r10d, r10d, r17d
    cmp r9d, 'q'
    cmove r10d, r10d, r18d
    cmp r9d, 0x20                ; something after the squares must be a piece letter
    ccmpne {dfv=} r10d, 0
    je .bad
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
    push2 r12, r13
    lea rdi, [b=m_files]
    xor eax, eax
    call printf
    mov r12d, 7
.rank:
    lea rdi, [b=fmt_rank]
    add esi, r12d, 1
    xor eax, eax
    call printf
    xor r13d, r13d
.file:
    lea rbx, [b=pos]
    lea r16, [b=r13, i=r12, s=8]
    movzx eax, byte [b=rbx, i=r16, s=1, d=112]
    lea r17, [b=glyphs]
    lea rcx, [b=r17, i=rax, s=4]  ; glyph string for this piece
    lea rdx, [b=s_fgw]
    lea r18, [b=s_fgb]
    cmp eax, 7
    cmovae rdx, rdx, r18         ; black piece colour
    add r19d, r12d, r13d
    mov esi, 137                 ; dark square
    mov r20d, 180                ; light square
    test r19d, 1
    cmovne esi, esi, r20d
    lea rdi, [b=fmt_cell]
    xor eax, eax
    call printf
    inc r13d
    cmp r13d, 8
    jb .file
    lea rdi, [b=fmt_rowend]
    add esi, r12d, 1
    xor eax, eax
    call printf
    dec r12d
    jge .rank
    lea rdi, [b=m_files]
    xor eax, eax
    call printf
    pop2 r13, r12
    pop rbx
    ret

; print_moves()   lists the legal moves as e2e4 / e7e8q
print_moves:
    push rbx
    push2 r12, r13
    lea r12, [b=legal]
    xor ebx, ebx
.l:
    cmp ebx, [b=lcount]
    jae .d
    mov eax, [b=r12, i=rbx, s=4]
    and r8d, eax, 7
    shr r9d, eax, 3
    and r9d, 7
    shr r10d, eax, 6
    and r10d, 7
    shr r11d, eax, 9
    and r11d, 7
    shr eax, 12
    add esi, r8d, 'a'
    add edx, r9d, '1'
    add ecx, r10d, 'a'
    add r8d, r11d, '1'
    lea r16, [b=prch]
    movzx r9d, byte [b=r16, i=rax, s=1]
    lea rdi, [b=fmt_mv]
    xor eax, eax
    call printf
    inc ebx
    jmp .l
.d:
    lea rdi, [b=m_nl]
    xor eax, eax
    call printf
    pop2 r13, r12
    pop rbx
    ret

; ============================================================================
;  _start   (rsp is 16-aligned here; nothing is pushed, ends with exit)
;     r24 = legal move count   r25 = in check   r26 = side / input cursor
;     r27 = parsed move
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
    mov r24d, eax
    mov edx, [b=pos, d=176]
    call in_check
    mov r25d, eax
    test r24d, r24d
    jne .alive
    test r25d, r25d
    je .stale
    lea rsi, [b=s_white]
    lea r16, [b=s_black]
    mov r26d, [b=pos, d=176]
    test r26d, r26d
    cmove rsi, rsi, r16          ; white is mated -> black wins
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
    test r25d, r25d
    je .prompt
    lea rdi, [b=m_check]
    xor eax, eax
    call printf

.prompt:
    lea rsi, [b=s_white]
    lea r16, [b=s_black]
    mov eax, [b=pos, d=176]
    test eax, eax
    cmovne rsi, rsi, r16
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
    ccmpne {dfv=zf} eax, 9
    jne .cmd
    inc rdi
    jmp .sk
.cmd:
    mov r26, rdi
    cmp [b=r26], byte 0
    je .prompt
    mov rdi, r26
    lea rsi, [b=s_quit]
    call strcasecmp
    test eax, eax
    je .quit
    mov rdi, r26
    lea rsi, [b=s_exit]
    call strcasecmp
    test eax, eax
    je .quit
    mov rdi, r26
    lea rsi, [b=s_moves]
    call strcasecmp
    test eax, eax
    jne .help
    call print_moves
    jmp .prompt
.help:
    mov rdi, r26
    lea rsi, [b=s_help]
    call strcasecmp
    test eax, eax
    jne .mv
    lea rdi, [b=m_help]
    xor eax, eax
    call printf
    jmp .prompt
.mv:
    mov rdi, r26
    call parse_move
    cmp eax, -1
    jne .look
    lea rdi, [b=m_badinput]
    xor eax, eax
    call printf
    jmp .prompt
.look:
    mov r27d, eax
    mov edi, eax
    call find_legal
    cmp eax, -1
    jne .play
    cmp r27d, 0x1000             ; no promotion letter given: try queen
    jae .illegal
    or edi, r27d, 0x4000
    call find_legal
    cmp eax, 0xFFFFFFFF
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