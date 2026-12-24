# AmmAsm AVX-512 + APX vs GCC16 + AVX-512 + APX

| AmmAsm vs GCC -O3 -mapxf | Dynamic Instructions (`TOTAL`) |
| :--- | :--- |
| **AmmAsm** | `38,370,744` |
| **GCC** | `18,420,065` (**-51.99%**) |


GCC with certain AVX-512 constructs in the code - generated the code that executes 51.99% less dynamic instructions. See `tests/APX_3DDonut` for APX vs Non-APX benchmark

I thought that hand written assembly code might be faster than -O3 :(, however; without _mm512* - GCC doesn't want to use `vpscatterdd`, `vpbroadcastd`, `kortestw` and other AVX-512 (that AmmAsm doesn't support yet.)instructions btw.