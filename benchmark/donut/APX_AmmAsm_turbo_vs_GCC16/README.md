# AmmAsm AVX-512 + APX vs GCC16 + SIMD + APX

| AmmAsm vs GCC -O3 -mapxf | Dynamic Instructions (`TOTAL`) |
| :--- | :--- |
| **AmmAsm** | `38,370,744` (**-84.27%**) |
| **GCC** | `243,891,373` |


AmmAsm will access to AVX-512 instructions - generated the code that executes 84.27% less dynamic instructions. See `tests/APX_3DDonut` for APX vs Non-APX benchmark