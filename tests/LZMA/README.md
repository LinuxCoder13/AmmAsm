APX LZMA - AmmAsm

build:
```sh
./aasm tests/LZMA/lzma.asm -c a.o
gcc -no-pie -nostartfiles a.o -lc -o lzma
```
run:
```sh
./sde64 -future -- ./lzma "works on my machine under intel sde emulator so it is officially ready for production. do not touch anything it might explode."
```