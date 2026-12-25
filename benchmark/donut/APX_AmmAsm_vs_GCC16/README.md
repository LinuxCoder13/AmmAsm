# AmmAsm vs GCC16

| AmmAsm vs GCC -O3 -mapxf | Dynamic Instructions (`TOTAL`) |
| :--- | :--- |
| **AmmAsm** | `321,191,009` |
| **GCC** | `243,891,373` (**-24%**)|


GCC 16 generated the code that executes 24% less dynamic instructions. See `tests/APX_3DDonut` for APX vs Non-APX benchmark