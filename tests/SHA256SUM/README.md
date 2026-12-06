# SHA256 - AmmAsm

assemble:
```sh
./aasm tests/SHA256SUM/sha256sum.asm -c a.o
ld a.o -o sha256
```

run:
```sh
./sha256 some_file.bin
```