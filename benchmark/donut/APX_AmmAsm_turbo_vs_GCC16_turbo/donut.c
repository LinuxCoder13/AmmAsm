#include <stdint.h>
#include <immintrin.h>

#ifndef FRAMES
#define FRAMES 100
#endif

static const uint32_t sintab[256] = {
    1024, 1049, 1074, 1099, 1124, 1149, 1174, 1199, 1224, 1248, 1273, 1297, 1321, 1345, 1369, 1393,
    1416, 1439, 1462, 1484, 1507, 1529, 1550, 1572, 1593, 1614, 1634, 1654, 1674, 1693, 1712, 1730,
    1748, 1766, 1783, 1799, 1816, 1831, 1846, 1861, 1875, 1889, 1902, 1915, 1927, 1939, 1950, 1960,
    1970, 1979, 1988, 1996, 2004, 2011, 2017, 2023, 2028, 2033, 2037, 2040, 2043, 2045, 2047, 2048,
    2048, 2048, 2047, 2045, 2043, 2040, 2037, 2033, 2028, 2023, 2017, 2011, 2004, 1996, 1988, 1979,
    1970, 1960, 1950, 1939, 1927, 1915, 1902, 1889, 1875, 1861, 1846, 1831, 1816, 1799, 1783, 1766,
    1748, 1730, 1712, 1693, 1674, 1654, 1634, 1614, 1593, 1572, 1550, 1529, 1507, 1484, 1462, 1439,
    1416, 1393, 1369, 1345, 1321, 1297, 1273, 1248, 1224, 1199, 1174, 1149, 1124, 1099, 1074, 1049,
    1024,  999,  974,  949,  924,  899,  874,  849,  824,  800,  775,  751,  727,  703,  679,  655,
     632,  609,  586,  564,  541,  519,  498,  476,  455,  434,  414,  394,  374,  355,  336,  318,
     300,  282,  265,  249,  232,  217,  202,  187,  173,  159,  146,  133,  121,  109,   98,   88,
      78,   69,   60,   52,   44,   37,   31,   25,   20,   15,   11,    8,    5,    3,    1,    0,
       0,    0,    1,    3,    5,    8,   11,   15,   20,   25,   31,   37,   44,   52,   60,   69,
      78,   88,   98,  109,  121,  133,  146,  159,  173,  187,  202,  217,  232,  249,  265,  282,
     300,  318,  336,  355,  374,  394,  414,  434,  455,  476,  498,  519,  541,  564,  586,  609,
     632,  655,  679,  703,  727,  751,  775,  800,  824,  849,  874,  899,  924,  949,  974,  999
};

static const char shade[12] = ".,-~:;=!*#$@";
static const char s_init[18] = "\x1b[?1049h\x1b[?25l\x1b[2J";
static const char s_exit[18] = "\x1b[0m\x1b[?25h\x1b[?1049l";

static inline void sys_write(const void *buf, uint64_t len) {
    register uint64_t rax __asm__("rax") = 1;
    register uint64_t rdi __asm__("rdi") = 1;
    register const void *rsi __asm__("rsi") = buf;
    register uint64_t rdx __asm__("rdx") = len;
    __asm__ volatile("syscall" : "+r"(rax) : "r"(rdi), "r"(rsi), "r"(rdx) : "rcx", "r11", "memory");
}

__attribute__((noreturn)) static inline void sys_exit(void) {
    register uint64_t rax __asm__("rax") = 60;
    register uint64_t rdi __asm__("rdi") = 0;
    __asm__ volatile("syscall" : : "r"(rax), "r"(rdi));
    __builtin_unreachable();
}

typedef __m512i v16;
#define ADD(a, b)  _mm512_add_epi32(a, b)
#define SUB(a, b)  _mm512_sub_epi32(a, b)
#define MUL(a, b)  _mm512_mullo_epi32(a, b)
#define SRA(a, n)  _mm512_srai_epi32(a, n)
#define SET(x)     _mm512_set1_epi32(x)

static inline void rot(v16 *x, v16 *y, v16 *z, v16 sA, v16 cA, v16 sB, v16 cB) {
    v16 y1 = SRA(SUB(MUL(*y, cA), MUL(*z, sA)), 10);
    v16 z1 = SRA(ADD(MUL(*y, sA), MUL(*z, cA)), 10);
    v16 x2 = SRA(SUB(MUL(*x, cB), MUL(y1, sB)), 10);
    v16 y2 = SRA(ADD(MUL(*x, sB), MUL(y1, cB)), 10);
    *x = x2; *y = y2; *z = z1;
}

static inline int32_t isin(int64_t i) { return (int32_t)sintab[i & 255] - 1024; }

static void render(int64_t A, int64_t B, uint32_t *cells, char *out) {
    for (int i = 0; i < 1920; i += 16) _mm512_storeu_si512(cells + i, _mm512_setzero_si512());

    const v16 sA = SET(isin(A >> 2)), cA = SET(isin((A >> 2) + 64));
    const v16 sB = SET(isin(B >> 2)), cB = SET(isin((B >> 2) + 64));
    /* таблица из 12 символов целиком лежит в одном zmm, lookup = vpermd */
    const v16 lut = _mm512_setr_epi32('.', ',', '-', '~', ':', ';', '=', '!',
                                      '*', '#', '$', '@', 0, 0, 0, 0);

    for (uint32_t th = 0; th < 256; th += 2) {
        int32_t s = isin(th), c = isin(th + 64);
        const v16 sT = SET(s), cT = SET(c), rad = SET(c + 2048);
        const v16 col = SET((s > 250 ? 213 : 179) << 8);

        for (uint32_t ph = 0; ph < 256; ph += 16) {   /* 16 точек за раз */
            v16 sP = SUB(_mm512_loadu_si512(sintab + ph), SET(1024));
            v16 cP = SUB(_mm512_loadu_si512(sintab + ((ph + 64) & 255)), SET(1024));

            v16 px = SRA(MUL(rad, cP), 10), py = SRA(MUL(rad, sP), 10), pz = sT;
            rot(&px, &py, &pz, sA, cA, sB, cB);
            pz = ADD(pz, SET(5120));

            v16 nx = SRA(MUL(cT, cP), 10), ny = SRA(MUL(cT, sP), 10), nz = sT;
            rot(&nx, &ny, &nz, sA, cA, sB, cB);
            v16 lum = _mm512_max_epi32(SUB(ny, nz), _mm512_setzero_si512());
            v16 ch = _mm512_permutexvar_epi32(SRA(lum, 7), lut);

            /* целочисленного деления в AVX-512 нет; в этом диапазоне
               float-деление + усечение даёт точно тот же результат */
            __m512 fz = _mm512_cvtepi32_ps(pz);
            v16 qx = _mm512_cvttps_epi32(_mm512_div_ps(_mm512_cvtepi32_ps(MUL(px, SET(34))), fz));
            v16 qy = _mm512_cvttps_epi32(_mm512_div_ps(_mm512_cvtepi32_ps(MUL(py, SET(15))), fz));
            v16 iz = _mm512_cvttps_epi32(_mm512_div_ps(_mm512_set1_ps(4194304.0f), fz));

            v16 sx = ADD(qx, SET(40)), sy = SUB(SET(12), qy);
            v16 cell = _mm512_ternarylogic_epi32(ch, col, _mm512_slli_epi32(iz, 16), 0xFE);
            v16 idx = ADD(MUL(sy, SET(80)), sx);

            __mmask16 m = _mm512_cmplt_epu32_mask(sx, SET(80));
            m = _mm512_mask_cmplt_epu32_mask(m, sy, SET(24));

            /* z-buffer: gather, сравнить, scatter. Если несколько точек попали
               в одну клетку, повторяем, пока там не окажется максимум */
            for (;;) {
                v16 old = _mm512_mask_i32gather_epi32(_mm512_setzero_si512(), m, idx, cells, 4);
                m = _mm512_mask_cmpgt_epu32_mask(m, cell, old);
                if (!m) break;
                _mm512_mask_i32scatter_epi32(cells, m, idx, cell, 4);
            }
        }
    }

    char *p = out;
    *p++ = 27; *p++ = '['; *p++ = 'H';
    uint32_t cur_col = 0;
    for (int row = 0; row < 24; row++) {
        for (int k = 0; k < 80; k += 16) {
            v16 v = _mm512_loadu_si512(cells + row * 80 + k);
            __mmask16 full = _mm512_test_epi32_mask(v, v);
            v16 cc = _mm512_and_si512(_mm512_srli_epi32(v, 8), SET(255));
            __mmask16 diff = _mm512_mask_cmpneq_epu32_mask(full, cc, SET(cur_col));
            v16 txt = _mm512_mask_blend_epi32(full, SET(' '), v);
            if (!diff) {                 /* цвет не меняется: 16 символов одним store */
                _mm_storeu_si128((__m128i *)p, _mm512_cvtepi32_epi8(txt));
                p += 16;
                continue;
            }
            /* куски между сменами цвета пишем masked store'ами */
            __m128i bytes = _mm512_cvtepi32_epi8(txt);
            unsigned pos = 0;
            while (diff) {
                unsigned j = __builtin_ctz(diff);
                __mmask16 seg = (__mmask16)((1u << j) - (1u << pos));
                _mm_mask_storeu_epi8(p - pos, seg, bytes);
                p += j - pos;
                pos = j;
                cur_col = (cells[row * 80 + k + j] >> 8) & 255;
                __builtin_memcpy(p, cur_col == 213 ? "\x1b[38;5;213m" : "\x1b[38;5;179m", 11);
                p += 11;
                diff = _mm512_mask_cmpneq_epu32_mask(full & (__mmask16)(~0u << j), cc, SET(cur_col));
            }
            _mm_mask_storeu_epi8(p - pos, (__mmask16)(0xFFFFu << pos), bytes);
            p += 16 - pos;
        }
        if (row != 23) *p++ = '\n';
    }
    sys_write(out, (uint64_t)(p - out));
}

__attribute__((force_align_arg_pointer)) void _start(void) {
    uint32_t cells[1920];
    char out[49152];
    int64_t A = 0, B = 0;

    sys_write(s_init, 18);
    for (int f = 0; f < FRAMES; f++) {
        render(A, B, cells, out);
        A += 3;
        B += 1;
    }
    sys_write(s_exit, 18);
    sys_exit();
}