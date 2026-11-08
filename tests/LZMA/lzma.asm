section .data
msg_def: db "abababababababab hello hello hello LZMA LZMA LZMA", 0
fmt_hdr: db "input: %lu bytes, output: %lu bytes", 10, 0
fmt_hex: db "%02x ", 0
empty:   db 0

section .bss
outbuf:  resb 65536
outlen:  resq 1

section .text
global _start
extern exit
extern strlen
extern printf
extern puts

; ---------------------------------------------------------------
; _start: [rsp] = argc, [rsp+8] = argv[0], ...
; Стек на входе выровнен на 16; после call main будет стандартный ABI.
; ---------------------------------------------------------------
_start:
	xor	ebp, ebp		; конец цепочки фреймов
	mov	rdi, [b=rsp]		; argc
	lea	rsi, [b=rsp, d=8]	; argv
	and	rsp, -16
	call	main
	mov	edi, eax		; код возврата
	call	exit			; flush stdio + завершение
	hlt

; ---------------------------------------------------------------
; void lzma_encode(rdi=in, rsi=n, rdx=out, rcx=size_t *out_len)
; Лист-функция, red zone [rsp-16..rsp-1] под probs[4].
;   r25=in  r23=n  r9=out  r26=&out_len
;   r20=i   r8=o   esi=range  rdi=low
; ---------------------------------------------------------------
lzma_encode:
	mov	[b=rsp, d=-16], dword 1024
	mov	r25, rdi
	mov	r23, rsi
	mov	r9, rdx
	mov	[b=rsp, d=-12], dword 1024
	mov	r26, rcx
	mov	[b=rsp, d=-8], dword 1024
	mov	[b=rsp, d=-4], dword 1024
	test	rsi, rsi
	je	.empty
	xor	r20d, r20d		; i = 0
	xor	r8d, r8d		; o = 0
	mov	esi, -1			; range = 0xFFFFFFFF
	xor	edi, edi		; low = 0
	lea	r18, [b=rsp, d=-12]	; &probs[1]
	lea	r21, [b=rsp, d=-4]	; &probs[3]
	mov	r24, -6148914691236517205 ; 0xAAAAAAAAAAAAAAAB
	mov	r22d, 1024
	lea	r19, [b=rsp, d=-16]	; &probs[0]
	align 16, 0x90
.byte_loop:
	mov	rax, r20
	movzx	r17d, BYTE [b=r25, i=r20]
	mov	ecx, 7
	mul	r24
	sar	r11d, r17d, 7
	{nf} shr	r16, rdx, 1
	{nf} and	rdx, -2
	add	r16, rdx
	mov	rdx, r18
	sub	r16, r20, r16		; r16 = i % 3
	cmp	r16, 1
	je	.ctx1
	align 16, 0x90
.ctx_other:
	cmp	r16, 2
	cmove	rdx, r21
	shr	r10d, esi, 11
	mov	eax, [b=rdx]
	imul	r10d, eax
	test	r11d, r11d
	jne	.bit1
.bit0:
	sub	esi, r22d, eax
	shr	esi, 5
	add	eax, esi
	mov	esi, r10d
.store:
	mov	[b=rdx], eax
	cmp	esi, 16777215
	ja	.norm_done
	align 16, 0x90
.norm:
	shr	rax, rdi, 24
	add	r8, 1
	sal	esi, 8
	mov	[b=r9, i=r8, d=-1], al
	sal	rdi, 8
	cmp	esi, 16777215
	jbe	.norm
.norm_done:
	test	ecx, ecx
	je	.next_byte
	sub	ecx, 1
	sar	r11d, r17d, cl
	and	r11d, 1
	test	cl, 1
	cmove	rdx, r18, r19
	cmp	r16, 1
	jne	.ctx_other
.ctx1:
	mov	eax, [b=rsp, d=-8]
	shr	r10d, esi, 11
	lea	rdx, [b=rsp, d=-8]
	imul	r10d, eax
	test	r11d, r11d
	je	.bit0
.bit1:
	mov	r11d, r10d
	sub	esi, r10d
	shr	r10d, eax, 5
	add	rdi, r11
	sub	eax, r10d
	jmp	.store
.next_byte:
	add	r20, 1
	cmp	r23, r20
	jne	.byte_loop
	mov	[b=r26], r8
	ret
.empty:
	xor	r8d, r8d
	mov	[b=r26], r8
	ret

; ---------------------------------------------------------------
; int main(int argc, char **argv)   edi=argc, rsi=argv
; 3 push -> перед call rsp выровнен на 16
; ---------------------------------------------------------------
main:
	push	rbx
	push	r12
	push	r13

	mov	r12, msg_def		; по умолчанию
	cmp	edi, 2
	jb	.have_input
	mov	r12, [b=rsi, d=8]	; argv[1]
.have_input:
	mov	rdi, r12
	call	strlen
	mov	rbx, rax		; rbx = длина входа

	mov	rdi, r12
	mov	rsi, rbx
	mov	rdx, outbuf
	mov	rcx, outlen
	call	lzma_encode

	mov	r13, [b=outlen]		; r13 = длина выхода

	mov	rdi, fmt_hdr
	mov	rsi, rbx
	mov	rdx, r13
	xor	eax, eax
	call	printf

	xor	ebx, ebx
.print:
	cmp	rbx, r13
	jae	.done
    add r29, rbx, outbuf
	movzx	esi, BYTE [b=r29]
	mov	rdi, fmt_hex
	xor	eax, eax
	call	printf
	add	rbx, 1
	jmp	.print
.done:
	mov	rdi, empty
	call	puts

	xor	eax, eax
	pop	r13
	pop	r12
	pop	rbx
	ret