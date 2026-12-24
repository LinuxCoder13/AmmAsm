#!/bin/bash

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TESTS="$ROOT/tests"
AASM="$ROOT/aasm"

cd "$TESTS" || exit 1


# age_confirm
printf "%-45s" 'Building | Running "age_confirm"...'

if "$AASM" age_confirm/age_confirm.asm -o age >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if ./age <<< 19 >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi

rm -f age


# APX_fibonacci
printf "%-45s" 'Building | Running "APX_fibonacci"...'

if "$AASM" APX_fibonacci/apx_atoi.asm -c a.o >/dev/null 2>&1 &&
   "$AASM" APX_fibonacci/apx_itoa.asm -c b.o >/dev/null 2>&1 &&
   "$AASM" APX_fibonacci/apx_flush.asm -c c.o >/dev/null 2>&1 &&
   "$AASM" APX_fibonacci/apx_fib64.asm -c d.o >/dev/null 2>&1 &&
   ld a.o b.o c.o d.o -o fib >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if [ ! -x "$HOME/intel/sde/sde64" ]; then
    echo "[SKIP] SDE64 not found"
elif "$HOME/intel/sde/sde64" -future -- ./fib <<< 90 >/dev/null 2>&1; then
    echo "[OK]"
else
    status=$?
    echo "[FAIL]"
    exit "$status"
fi

rm -f a.o b.o c.o d.o fib


# astrcmp
printf "%-45s" 'Building | Running "astrcmp"...'

if "$AASM" astrcmp/strcmp.asm -c strcmp.o >/dev/null 2>&1 &&
   gcc astrcmp/test.c strcmp.o -o strcmp_test >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if ./strcmp_test >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi

rm -f strcmp.o strcmp_test


# BrainFuck
printf "%-45s" 'Building | Running "brainfuck"...'

if "$AASM" brainfuck/bf.asm -c bf.o >/dev/null 2>&1 &&
   ld bf.o -o bf >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if ./bf brainfuck/hello.bf >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi

rm -f bf.o bf


# Clock
printf "%-45s" 'Building | Running "clock"...'

if "$AASM" clock/clock.asm -c clock1.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles clock1.o -lc -o clock1 >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

timeout 1s ./clock1 >/dev/null 2>&1
if [ $? -eq 124 ]; then
    echo "[OK]"
else    
    echo "[FAIL]"
fi


rm -f clock1.o clock1


# Fibonacci
printf "%-45s" 'Building | Running "fibonacci"...'

if "$AASM" fibonacci/atoi.asm -c a.o >/dev/null 2>&1 &&
   "$AASM" fibonacci/itoa.asm -c b.o >/dev/null 2>&1 &&
   "$AASM" fibonacci/flush.asm -c c.o >/dev/null 2>&1 &&
   "$AASM" fibonacci/fib64.asm -c d.o >/dev/null 2>&1 &&
   ld a.o b.o c.o d.o -o fib >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if ./fib <<< 90 >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi

rm -f a.o b.o c.o d.o fib


# hello_world
printf "%-45s" 'Building | Running "hello_world"...'

if "$AASM" hello_world/hw.asm -c hw.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles hw.o -lc -o hw >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if ./hw >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi

rm -f hw.o hw

# star piramid

printf "%-45s" 'Building | Running "starpiramid"...'

if "$AASM" starpiramid/starpiramid.asm -o star >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if ./star >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi

rm -f star

# mandelbrot

printf "%-45s" 'Building | Running "mandelbroat"...'

if "$AASM" mandelbrot/mandelbrot.asm -c a.o >/dev/null 2>&1 &&
   ld a.o -o mandelbroat >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if ./mandelbroat >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi


rm -f mandelbroat a.o 

# AmmAsm 1.0

printf "%-45s" 'Building | Running "AmmAsm1.0"...'

if "$AASM" AmmAsm1.0/Aasm.asm -c a.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles a.o -lc -o aasm_asm ; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

printf '%s\n' 'mov [b=rbp, i=rcx, s=8, d=10], rsp' > test.asm

if ./aasm_asm test.asm >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi

rm -rf test.asm aasm_asm a.o a.bin

# APX_AmmAsm 1.0

printf "%-45s" 'Building | Running "APX_AmmAsm1.0"...'

if "$AASM" APX_AmmAsm1.0/Aasm.asm -c a.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles a.o -lc -o aasm_asm ; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

printf '%s\n' 'mov [b=rbp, i=rcx, s=8, d=10], rsp' > test.asm

if [ ! -x "$HOME/intel/sde/sde64" ]; then
    echo "[SKIP] SDE64 not found"
elif "$HOME/intel/sde/sde64" -future -- ./aasm_asm test.asm >/dev/null 2>&1; then
    echo "[OK]"
else
    status=$?
    echo "[FAIL]"
    exit "$status"
fi

rm -rf test.asm aasm_asm a.o a.bin


# LZMA_APX 1.0

printf "%-45s" 'Building | Running "LZMA"...'

if "$AASM" LZMA/lzma.asm -c lzma.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles lzma.o -lc -o lzma_apx ; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if [ ! -x "$HOME/intel/sde/sde64" ]; then
    echo "[SKIP] SDE64 not found"
elif "$HOME/intel/sde/sde64" -future -- ./lzma_apx test >/dev/null 2>&1; then
    echo "[OK]"
else
    status=$?
    echo "[FAIL]"
    exit "$status"
fi

rm -rf lzma.o lzma_apx

# SHA256

printf "%-45s" 'Building | Running "SHA-256"...'

if "$AASM" SHA256SUM/sha256sum.asm -c a.o >/dev/null 2>&1 &&
   ld a.o -o sha256 ; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if ./sha256 SHA256SUM/sha256sum.asm >/dev/null 2>&1; then
    echo "[OK]"
else
    echo "[FAIL]"
    exit 1
fi

rm -rf t.bin

# APX_SHA256

printf "%-45s" 'Building | Running "APX_SHA-256"...'

if "$AASM" APX_SHA256SUM/sha256sum.asm -c a.o >/dev/null 2>&1 &&
   ld a.o -o sha256 ; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if [ ! -x "$HOME/intel/sde/sde64" ]; then
    echo "[SKIP] SDE64 not found"
elif "$HOME/intel/sde/sde64" -future -- ./sha256 SHA256SUM/sha256sum.asm >/dev/null 2>&1; then
    echo "[OK]"
else
    status=$?
    echo "[FAIL]"
    exit "$status"
fi
 
rm -rf t.bin a.o sha256

# Chess

printf "%-45s" 'Building | Running "chess"...'

if "$AASM" chess/chess.asm -c chess.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles chess.o -o chess_bin >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if printf "e2e4\ne7e5\nd1f3\na7a6\nf1c4\na6a5\nf3f7\n" | ./chess_bin 2>/dev/null | grep -q "Checkmate! White wins."; then
    echo "[OK]"
else
    echo "[FAIL]"
    rm -f chess.o chess_bin
    exit 1
fi

rm -f chess.o chess_bin

# APX_chess

printf "%-45s" 'Building | Running "APX_chess"...'

if "$AASM" APX_chess/chess.asm -c apx_chess.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles apx_chess.o -o apx_chess_bin >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo -n "[FAIL]"
    exit 1
fi

if [ ! -x "$HOME/intel/sde/sde64" ]; then
    echo "[SKIP] SDE64 not found"
elif printf "e2e4\ne7e5\nd1f3\na7a6\nf1c4\na6a5\nf3f7\n" | "$HOME/intel/sde/sde64" -future -- ./apx_chess_bin 2>/dev/null | grep -q "Checkmate! White wins."; then
    echo "[OK]"
else
    echo "[FAIL]"
    rm -f apx_chess.o apx_chess_bin
    exit 1
fi

rm -f apx_chess.o apx_chess_bin


# 3DDonut
printf "%-45s" 'Building | Running "3DDonut"...'

if "$AASM" 3DDonut/donut.asm -c donut.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles donut.o -lc -o donut >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo "[FAIL]"
    rm -f donut.o donut
    exit 1
fi

timeout 1s ./donut >/dev/null 2>&1
status=$?
if [ "$status" -eq 124 ] || [ "$status" -eq 0 ]; then
    echo "[OK]"
else
    echo "[FAIL]"
    rm -f donut.o donut
    exit 1
fi

rm -f donut.o donut

# APX_3DDonut
printf "%-45s" 'Building | Running "APX_3DDonut"...'

if "$AASM" APX_3DDonut/donut.asm -c apx_donut.o >/dev/null 2>&1 &&
   gcc -no-pie -nostartfiles apx_donut.o -lc -o apx_donut >/dev/null 2>&1; then
    echo -n "[OK] "
else
    echo "[FAIL]"
    rm -f apx_donut.o apx_donut
    exit 1
fi

if [ ! -x "$HOME/intel/sde/sde64" ]; then
    echo "[SKIP] SDE64 not found"
else
    timeout 1s "$HOME/intel/sde/sde64" -future -- ./apx_donut >/dev/null 2>&1
    status=$?
    if [ "$status" -eq 124 ] || [ "$status" -eq 0 ]; then
        echo "[OK]"
    else
        echo "[FAIL]"
        rm -f apx_donut.o apx_donut
        exit "$status"
    fi
fi

rm -f apx_donut.o apx_donut
