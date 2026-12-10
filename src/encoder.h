#pragma once

#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include "enum.h"
#include "struct.h"
#include "stdio.h"
#include "registers.h"
#include "utality.h"


#define REX_BASE  0b01000000
#define REX_W     0b00001000
#define REX_R     0b00000100
#define REX_X     0b00000010
#define REX_B     0b00000001
// THE GREAT OFFENSIVE HAS BEGUN!
#define REX2_M0   0b10000000 // 0x0F
#define REX2_R4   0b01000000
#define REX2_X4   0b00100000
#define REX2_B4   0b00010000
#define REX2_W    0b00001000
#define REX2_R3   0b00000100
#define REX2_X3   0b00000010
#define REX2_B3   0b00000001

// tools
#define CLEAR_REX_BASE(x) ((x) & (~(1 << 6)))
#define CHECK_REX_BASE(x) (((x) >> 6) & 1)

typedef enum  {
    VEX_PP_NONE = 0,
    VEX_PP_66   = 1,
    VEX_PP_F3   = 2,
    VEX_PP_F2   = 3,
} VEX_PP;

typedef enum  {
    VEX_MAP_0F   = 1,
    VEX_MAP_0F38 = 2,
    VEX_MAP_0F3A = 3,
} VEX_MAP;

typedef enum {
    VEX_XMM = 0,
    VEX_YMM = 1
} VEX_VECTOR_SZ;

// yeeeee, here we are
#define VEX_R(rex_r) ((((rex_r) ^ 1) & 1) << 7)
#define VEX_X(rex_x) ((((rex_x) ^ 1) & 1) << 6)
#define VEX_B(rex_b) ((((rex_b) ^ 1) & 1) << 5)

#define VEX_MMMMM(map) (((map) & 0b11111))

#define VEX_W(W) (((W) & 1) << 7)
#define VEX_VVVV(reg) ((((reg) ^ 0xF) & 0xF) << 3)
#define VEX_L(mode) ((mode & 1) << 2)
#define VEX_PP(prefix) (prefix & 0b11)

enum {
    EVEX_MAP_0F    = 1,
    EVEX_MAP_0F38  = 2,
    EVEX_MAP_0F3A  = 3,
    EVEX_MAP_APX   = 4, // APX
    EVEX_MAP_UNNAMED5 = 5, // I did't find its name in intel manual
    EVEX_MAP_UNNAMED6 = 6, // I did't find its name in intel manual
};

enum {
    EVEX_PP_NONE = 0, // no prefix
    EVEX_PP_66   = 1, // 66
    EVEX_PP_F3   = 2, // F3
    EVEX_PP_F2   = 3, // F2
};

enum {
    EVEX_K0 = 0,
    EVEX_K1,
    EVEX_K2,
    EVEX_K3,
    EVEX_K4,
    EVEX_K5,
    EVEX_K6,
    EVEX_K7,
};

enum {
    TUPLE_FULL = 0,   // Full Vector (N = 16/32/64 for XMM/YMM/ZMM)
    TUPLE_HALF = 1,   // Half Vector (N = 8/16/32)
    TUPLE_T1   = 2,   // Tuple1 Scalar (N = 1)
    TUPLE_T1_16= 3    // For VMOVW and other with r/m16 instructions
};

enum {
    EVEX_W0 = 0,
    EVEX_W1 = 1,
};

enum {
    EVEX_Z0 = 0,
    EVEX_Z1 = 1,
};

enum {
    EVEX_B0 = 0,
    EVEX_B1 = 1,
};

enum {
    EVEX_XMM = 0, 
    EVEX_YMM = 1, 
    EVEX_ZMM = 2, 
};

enum  {
    FORM_NONE =  1,
    FORM_RRR =   1<<1,
    FORM_RRM =   1<<2,
    FORM_RM16 =  1<<3, // mainly some vcvt*
    FORM_RR =    1<<4,
    FORM_RM =    1<<5,
    FORM_MRI =   1<<6,
    FORM_RRI =   1<<7,
    FORM_MR =    1<<8, 
    FORM_RRM16 = 1<<9,
    FORM_RRM32 = 1<<10,
    FORM_DIFRR = 1<<11,
    FORM_RMR   = 1<<12,
    FORM_RMI   = 1<<13
};

enum {
    FORM_SCALAR = 1,
};

enum {
    SAE = 1,
    ER  = 2,
    NO_DECORATOR
};

// P0
#define EVEX_R(rex_r) ((((rex_r) ^ 1) & 1) << 7)
#define EVEX_X(rex_x) ((((rex_x) ^ 1) & 1) << 6)
#define EVEX_B(rex_b) ((((rex_b) ^ 1) & 1) << 5)
#define EVEX_ER(rex_er)((((rex_er) ^ 1) & 1) << 4)
/* APX */
#define EVEX_B4(b4) (((b4) & 1) << 3)
#define EVEX_MMM(map) (((map) & 0b111))
 
// P1
#define EVEX_W(W) ((W & 1) << 7)
#define EVEX_VVVV(reg) ((((reg) ^ 0xF) & 0xF) << 3)
#define EVEX_INITP1_ONE ((1 & 1) << 2) // for AVX-512
#define EVEX_X4(x4) ((((x4) ^ 1) & 1) << 2) // for APX
#define EVEX_PP(prefix) ((prefix) & 0b11)

// P2
#define EVEX_Z(Z) (((Z) & 1) << 7)
#define EVEX_LL(ll) (((ll) & 0b11) << 5)
#define EVEX_BRODCAST(BR) (((BR) & 1) << 4)
#define EVEX_EV(EV) (((EV) & 1) << 3)
#define EVEX_A(AAA) (((AAA) & 0b111) << 0) // K0 - K7

#define UNKNOWN_SEG_REG 1

#define emit_modrm(mod, reg, rm) (((mod & 7) << 6) | ((reg & 7) << 3) | (rm & 7))
#define emit_sib(scale, idx, base) (((scale & 3) << 6) | ((idx & 7) << 3) | (base & 7))

/* == address-expression parser == */
AddrExpr parse_addr_expr(const uint8_t *expr, int line);
uint8_t define_segmet_reg(const char* reg);
 
/* == instruction encoders == */ 
extern uint8_t encode_mov_reg_imm(uint8_t *mash_code, uint8_t reg_idx, uint64_t imm, uint8_t sz);
extern uint8_t encode_mov_reg_reg(uint8_t *mash_code, uint8_t dest_idx, uint8_t src_idx, uint8_t sz);
extern uint8_t encode_inst_rm_rm(uint8_t *mash_code, uint8_t reg_idx, AddrExpr *expr, uint8_t sz, uint8_t opcode, uint8_t imm_sz, uint64_t imm);
extern uint8_t encode_group1_imm( uint8_t *machine_code, uint8_t reg, uint32_t imm, uint8_t sz, uint8_t group_digit, uint8_t is_expr);
extern uint8_t encode_APX_group1_imm(uint8_t* mash_code, uint8_t group, uint8_t dest, uint8_t src1, uint8_t sz, uint8_t is_ndd, uint8_t nf, uint32_t imm, uint8_t imm_is_expr);
extern uint8_t encode_APX_group1_reg_mem_imm(uint8_t* mash_code,uint8_t group, uint8_t dest, AddrExpr mem, uint8_t sz, uint8_t is_ndd, uint8_t nf, uint32_t imm, uint8_t imm_is_expr);
extern uint8_t encode_group1_reg_reg(uint8_t *mash_code, uint8_t dest, uint8_t src, uint8_t sz, uint8_t opcode);
extern uint8_t encode_imul_reg(uint8_t *mash_code, uint8_t reg, uint8_t sz);
extern uint8_t encode_imul_reg_reg(uint8_t *mash_code, uint8_t src, uint8_t dest, uint8_t sz);
extern uint8_t encode_imul_reg_reg_imm(uint8_t *mash_code, uint8_t dest, uint8_t src, uint64_t imm, uint8_t sz, int is_expr);
extern uint8_t encode_push_reg(uint8_t *mash_code, uint8_t reg, uint8_t sz, uint8_t performance_hint);
extern uint8_t encode_push2_pop2_P_b64_v64(uint8_t *mash_code, uint8_t opcode, uint8_t b64, uint8_t v64, uint8_t group_digit, uint8_t W);
extern uint8_t encode_pop_reg(uint8_t *mash_code, uint8_t reg, uint8_t sz, uint8_t performance_hint);
extern uint8_t encode_div_or_idiv_reg(uint8_t* mash_code, uint8_t reg ,uint8_t src, uint8_t sz);
extern uint8_t encode_group2_reg_imm(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t imm, uint8_t sz);
extern uint8_t encode_group2_reg_cl(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t sz);
extern uint8_t encode_group3_reg(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t sz);
extern uint8_t encode_test_reg_reg(uint8_t *mash_code, uint8_t dest_idx, uint8_t src_idx, uint8_t sz);
extern uint8_t encode_test_reg_imm(uint8_t *mash_code, uint8_t reg_idx, uint64_t imm, uint8_t sz);
extern uint8_t encode_xchg_reg_reg(uint8_t *mash_code, uint8_t dest_idx, uint8_t src_idx, uint8_t sz);
extern uint8_t encode_group4_reg(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t sz);
extern uint8_t encode_group5_reg(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t sz);
extern uint8_t encode_group12_xmm_imm(uint8_t* mash_code, uint8_t dest, uint8_t imm, uint8_t digit_group);
extern uint8_t encode_group13_xmm_imm(uint8_t* mash_code, uint8_t dest, uint8_t imm, uint8_t digit_group);
extern uint8_t encode_group14_xmm_imm(uint8_t* mash_code, uint8_t dest, uint8_t imm, uint8_t digit_group);
extern uint8_t encode_two_byte_opcode_reg(uint8_t *mash_code, uint8_t opcode, uint8_t dest, uint8_t src, uint8_t destsz, uint8_t prefix);
extern uint8_t encode_inst_reg_rm2(uint8_t *machine_code, uint8_t opcode2, uint8_t reg, AddrExpr *expr, uint8_t dst_sz, uint8_t prefix);
extern uint8_t encode_xmm_or_r64__xmm_or_r64(uint8_t* mash_code, uint8_t dest, uint8_t src, uint8_t is_dest_isGPR);
extern uint8_t encode_vmovq_vmovd_vmovw_xmm_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src, uint8_t W, uint8_t mmm);
extern uint8_t encode_avx_reg_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, uint8_t src2, uint8_t L, uint8_t pp, uint8_t mmmmm, uint8_t W, uint8_t need_C4);
extern uint8_t encode_avx_reg_reg_mem(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, AddrExpr *expr, uint8_t L, uint8_t pp, uint8_t mmmmm, uint8_t W, uint8_t need_C4);
extern uint8_t encode_avx512_reg_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, uint8_t src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t b);
extern uint8_t encode_avx512_reg_reg_rm(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, AddrExpr *src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t TypleType, uint8_t B);
extern uint8_t encode_NDD_APX_reg_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, uint8_t src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t b);
extern uint8_t encode_NDD_APX_reg_reg_imm(uint8_t* mash_code, uint8_t opcode, uint8_t group_digit, uint8_t dest, uint8_t src1, uint8_t imm, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t b);
extern uint8_t encode_NDD_APX_reg_reg_rm(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t b);

extern uint8_t encode_CCMPcc_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, uint8_t src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t b);
extern uint8_t encode_CCMPcc_reg_imm(uint8_t* mash_code, uint8_t group, uint8_t dest, uint8_t dfv, uint8_t sz, uint8_t scc, uint32_t imm, uint8_t imm_is_expr);
extern uint8_t encode_CCMPcc_reg_rm(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t dfv, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b);
extern uint8_t encode_CCMPcc_mem_imm(uint8_t* mash_code, uint8_t group, uint8_t dfv, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b, uint64_t imm, uint8_t is_expr, uint8_t sz);

extern uint8_t encode_CTESTcc_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t dfv, uint8_t src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b);
extern uint8_t encode_CTESTcc_reg_imm( uint8_t* mash_code, uint8_t group, uint8_t dest, uint8_t dfv, uint8_t sz,  uint8_t scc, uint32_t imm, uint8_t imm_is_expr);
extern uint8_t encode_CTESTcc_reg_rm(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t dfv, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b);
extern uint8_t encode_CTESTcc_mem_imm(uint8_t* mash_code, uint8_t group, uint8_t dfv, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b, uint64_t imm, uint8_t is_expr, uint8_t sz);