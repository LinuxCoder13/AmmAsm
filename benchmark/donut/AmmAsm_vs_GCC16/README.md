# AmmAsm vs GCC16 (No APX / AVX512)

| AmmAsm vs GCC -O3 -mapxf | Dynamic Instructions (`TOTAL`) |
| :--- | :--- |
| **AmmAsm** | `485,087,869` |
| **GCC** | `295,981,789` (**-38.98%**)|


GCC generated the code that executes 38.98% less dynamic instructions. See `tests/APX_3DDonut` for APX vs Non-APX benchmark