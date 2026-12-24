/* No libc, No CTR */

#include <stdint.h>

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

static inline void rot(int64_t *x, int64_t *y, int64_t *z, int64_t sA, int64_t cA, int64_t sB, int64_t cB) {
    int64_t y1 = (*y * cA - *z * sA) >> 10;
    int64_t z1 = (*y * sA + *z * cA) >> 10;
    int64_t x2 = (*x * cB - y1 * sB) >> 10;
    int64_t y2 = (*x * sB + y1 * cB) >> 10;
    *x = x2; *y = y2; *z = z1;
}

static void render(int64_t A, int64_t B, uint64_t *cells, char *out) {
    for (int i = 0; i < 1920; i++) cells[i] = 0;

    int64_t sA = (int64_t)sintab[(A >> 2) & 255] - 1024;
    int64_t cA = (int64_t)sintab[((A >> 2) + 64) & 255] - 1024;
    int64_t sB = (int64_t)sintab[(B >> 2) & 255] - 1024;
    int64_t cB = (int64_t)sintab[((B >> 2) + 64) & 255] - 1024;

    for (uint32_t th = 0; th < 256; th += 2) {
        int64_t sT = (int64_t)sintab[th] - 1024;
        int64_t cT = (int64_t)sintab[(th + 64) & 255] - 1024;
        int64_t rad = cT + 2048;

        for (uint32_t ph = 0; ph < 256; ph++) {
            int64_t sP = (int64_t)sintab[ph] - 1024;
            int64_t cP = (int64_t)sintab[(ph + 64) & 255] - 1024;

            int64_t px = (rad * cP) >> 10, py = (rad * sP) >> 10, pz = sT;
            rot(&px, &py, &pz, sA, cA, sB, cB);
            pz += 5120;

            int64_t nx = (cT * cP) >> 10, ny = (cT * sP) >> 10, nz = sT;
            rot(&nx, &ny, &nz, sA, cA, sB, cB);
            int64_t lum = ny - nz;
            if (lum < 0) lum = 0;

            uint64_t ch = (uint8_t)shade[lum >> 7];
            uint64_t col = (sT > 250) ? 213 : 179;
            uint64_t cell = ch | (col << 8);

            uint64_t sx = (uint64_t)((px * 34) / pz + 40);
            uint64_t sy = (uint64_t)(12 - (py * 15) / pz);
            uint64_t iz = (uint64_t)(4194304 / pz);
            cell |= (iz << 16);

            if (sx < 80 && sy < 24) {
                uint64_t idx = sy * 80 + sx;
                if (cell > cells[idx]) cells[idx] = cell;
            }
        }
    }

    char *p = out;
    *p++ = 27; *p++ = '['; *p++ = 'H';
    uint32_t cur_col = 0;
    for (int i = 0; i < 1920; i++) {
        uint64_t v = cells[i];
        if (!v) {
            *p++ = ' ';
        } else {
            uint32_t col = (v >> 8) & 255;
            if (col != cur_col) {
                cur_col = col;
                *p++ = 27; *p++ = '['; *p++ = '3'; *p++ = '8'; *p++ = ';'; *p++ = '5'; *p++ = ';';
                if (col == 213) { *p++ = '2'; *p++ = '1'; *p++ = '3'; }
                else            { *p++ = '1'; *p++ = '7'; *p++ = '9'; }
                *p++ = 'm';
            }
            *p++ = (char)(v & 255);
        }
        if ((i + 1) % 80 == 0 && i + 1 < 1920) *p++ = '\n';
    }
    sys_write(out, (uint64_t)(p - out));
}

// made because GCC generates push2 instruction where RSP is not aligned
__attribute__((force_align_arg_pointer)) void _start(void) {
    uint64_t cells[1920];
    char out[49152];
    int64_t A = 0, B = 0;

    sys_write(s_init, 18);
    for (int f = 0; f < 100; f++) {
        render(A, B, cells, out);
        A += 3;
        B += 1;
    }
    sys_write(s_exit, 18);
    sys_exit();
}
