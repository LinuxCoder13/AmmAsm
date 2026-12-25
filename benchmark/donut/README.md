# 3D-Donut Benchmark: AmmAsm vs GCC 16 (`-O3`)

Dynamic instruction count (`TOTAL`) measured over **100 rendered frames** using **Intel SDE** (`sde64 -future -mix`). See `tests/APX_3DDonut` for the standalone scalar APX vs Non-APX benchmark (`321,191,009` vs `485,087,869`, **-33.79%**).

---

### Summary Table

| Configuration | `AmmAsm` (Hand-Written) | `GCC 16 -O3` (Compiled) | Comparison |
| :--- | :--- | :--- | :--- |
| **1. Baseline x86-64** (No APX, No AVX-512) | `485,087,869` | `292,599,166` | GCC executes **39.68%** fewer instructions |
| **2. APX** (`-mapxf`, No AVX-512) | `321,191,009` | `243,891,373` | GCC executes **24%** fewer instructions |
| **3. Auto-Vectorized GCC vs `AmmAsm` (APX + AVX-512)** | **`38,370,744`** | `243,891,373` | **`AmmAsm` executes 84.27% fewer instructions** |
| **4. Explicit AVX-512 (`_mm512_*`) + APX** | `38,370,744` | **`18,420,065`** | GCC executes **51.99%** fewer instructions |

---

### Key Takeaways & Analysis

1. **Baseline (No APX / No AVX-512):** GCC 16 generated code with **39.68%** fewer dynamic instructions (`292,599,166` vs `485,087,869`), mainly due to function inlining (`rot`), loop-invariant code motion, and early bounds checking before lighting calculations.
2. **Intel APX (`-mapxf`):** Enabling APX narrowed the gap to **24%** (`243,891,373` vs `321,191,009`), as EGPRs (`r16–r31`), `NDD`, `CCMP`, and `CFCMOV` eliminated memory spills in the hand-written assembly (`-33.79%` reduction over the non-APX assembly baseline).
3. **Hand-Written `AVX-512 + APX` vs GCC Auto-Vectorizer:** With direct access to `ZMM` registers and masking in `AmmAsm`, the instruction count dropped to **`38,370,744`** — executing **84.28%** fewer instructions than GCC 16's auto-vectorized output (`244,071,399`).
4. **Explicit `_mm512_*` Intrinsics in GCC 16:** When explicit AVX-512 intrinsics were added to the C source, GCC 16 reduced the count to **`18,420,065`** (**-51.99%** vs `AmmAsm`). Without explicit `_mm512_*` hints, GCC refuses to emit instructions like `vpscatterdd`, `vpbroadcastd`, and `kortestw` (which `AmmAsm` does not support yet).


> Ultimately, hand-written assembly can be faster than a high-level language compiler’s auto-vectorization. No amount of compiler flags will help if the resulting code ends up being bloated. The only real solution is using manual intrinsics (__m512*) within the high-level language code. Buuuuut... for that, you still need to learn assembly and SIMD.