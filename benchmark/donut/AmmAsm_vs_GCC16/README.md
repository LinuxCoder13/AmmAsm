# AmmAsm vs GCC16 (No APX / AVX512)

| AmmAsm vs GCC -O3 -mapxf | Dynamic Instructions (`TOTAL`) |
| :--- | :--- |
| **AmmAsm** | `485,087,869` |
| **GCC** | `292,599,166` (**-39.68**)|


GCC generated the code that executes 39.68% less dynamic instructions. See `tests/APX_3DDonut` for APX vs Non-APX benchmark