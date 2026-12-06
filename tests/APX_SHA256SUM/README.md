# SHA256SUM - AmmAsm APX
By comparison, sha256 APX version - runs 22% less instruction than legacy version (from 64,552,376 to 50,238,960), if you don't believe me - check out screenshot of benchmark in current folder... :)

Use APX. Be a good boy. Intel didn't spend all that money and engineering effort preserving backward compatibility with legacy IA-32e just to create another ordinary SIMD extension.

assemble:
```sh
./aasm tests/APX_SHA256SUM/sha256sum.asm -c a.o
ld a.o -o sha256
```

run:
```sh
./sde64 -future -- ./sha256 some_file.bin
```