# APX 3D-Donut - AmmAsm



| APX vs Non-APX | Dynamic Instructions (`TOTAL`) |
| :--- | :--- |
| **APX dynamic instructions** | `321,191,009` (**-33.79%**) |
| **Non-APX dynamic instructions** | `485,087,869` |

> Note: By measuring this bench mark - I removed `syscall poll` from both versions in order to measure 100 frames for each one, because SDE slows down rendering about ~20ms. Since 3Ddonut's has deterministic logic - scale factor (-33.79%) will be same for 1000 frames, 10000 frames, etc.

Check out `../benchmark/donut` to see donut on `AVX-512` >:)
 