#pragma once
#include "enum.h"
#include <stdint.h>

typedef struct {
    // must have
    uint8_t base;
    uint8_t index;
    uint8_t scale;
    int32_t disp;

    uint8_t have_base;
    uint8_t have_index;
    uint8_t have_disp;
    uint8_t have_seg;

    uint8_t is_rip_rel;
    uint8_t label[64];
    uint8_t disp_offset; // from start of machine_code

    /* NOTE: any segmet reg in 64 bit mode, except FS/GS, will be ignored */
    uint8_t seg_reg;
} AddrExpr;

typedef struct {
    TokenType type;
    uint8_t* value;
} ExprToken;

typedef struct {
    uint8_t count;
    ExprToken *tokens;
    int tok_len, tok_cap; 
} Expr;

typedef struct {
    uint64_t addr;
    uint8_t has_externed;
} resolve_expr_cont;

typedef struct {
    OperandType type;
    uint8_t mask_reg; // AVX-512 (k0-k7)
    uint8_t z_reg;    // AVX-512 {z}
    uint8_t brotcast; // AVX-512 {b}
    uint8_t sae;      // AVX-512 {sae}
    uint8_t nf;       // APX {nf}
    uint8_t zu;       // APX {zu}
    uint8_t dfv;      // APX {dfv=of,sf,zf,cf}

    union {
        uint8_t reg[8];
        Expr expr; // imm, label, $, char, ect.
        AddrExpr addr;
        uint64_t imm;
        uint8_t c;
    };

    // 1, 2, 4, 8. 0 - not defined
    uint8_t imm_sz;

} Operand;

typedef enum {
    U64_INT,
    U64_EXPR
} U64EntryType;

typedef struct {
    U64EntryType type;
    union {
        uint64_t imm;
        Expr expr;
    };
} U64Entry;

typedef struct AST {
    ASTType type;
    char cmd[16];  // mostly useing for ins
    uint16_t line;

    union {     
        struct { Operand  operands[4]; int oper_count; uint64_t pc;} ins; // biggest?
        struct { uint8_t  *data; int data_len; int data_cap; } u8; // 256
        struct { uint16_t *data; int data_len; int data_cap; } u16; // 128
        struct { uint32_t *data; int data_len; int data_cap; } u32; // 64
        struct { U64Entry *entries; int entries_len; int entries_cap; uint64_t pc; } u64; // 32
        struct { uint64_t size; uint8_t desimal;} align;
        struct { uint64_t res; /* count of bytes */} bss_res;
        struct { uint8_t secname[64]; uint64_t adress; uint64_t vadress;} section;
        struct { uint8_t name[128]; uint64_t adress; uint64_t vadress; int is_global; } label; 
        struct { uint8_t **labels; int labels_len; int labels_cap;} global;
        struct { uint8_t **labels; int labels_len; int labels_cap;} externs;
    };

    // we finally did it!!!!
    uint8_t *machine_code;
    uint64_t machine_code_len;
    uint64_t machine_code_cap;
        
} AST;

typedef struct {
    char* value;      
    int   line;       // for errors
    int type;       
} Token;

typedef struct {   
    const char* filename;  
    char        buf[1024]; 
    Token*      toks;
    char labelscope[64]; 
} Lexer;

typedef struct Modrm_SIB{
    uint8_t modrm, sib, seg;
    uint8_t have_sib;
    uint8_t disp_sz;
    uint8_t has_seg;
}Modrm_SIB;

typedef struct VEX{
    uint8_t is_2byte;
    uint8_t dest, src1, src2;
    uint8_t r, x, b;
    uint8_t w;
    uint8_t mmmmm;
    uint8_t L;
    uint8_t PP;

    uint8_t vex1;
    uint8_t vex2;
} VEX;

typedef struct {
    const char *name;
    uint8_t opcode;
    uint8_t vex_pp;
    uint8_t vex_map;
    uint8_t evex_pp;
    uint8_t evex_map;
    uint8_t operands;
    uint8_t W;
    uint8_t tuple;
    uint8_t only_evex;
    uint8_t vex_only;
    uint16_t form;
    uint8_t vector_form;
    uint8_t sae;
} AvxInsn;

typedef struct {
    const char *name;
    uint8_t opcode;
} CmovccInsn;

typedef struct {
    const char *name;
    uint8_t opcode;
} SetccInsn;

typedef struct {
    const char *name;
    uint8_t scc;
    uint8_t reg_reg;
    uint8_t reg_mem;
} CCMPccInsn;

typedef struct {
    const char *name;
    uint8_t scc;
    uint8_t reg_reg;
    uint8_t reg_mem;
} CTESTccInsn;

typedef struct {
    const char *name;
    uint8_t opcode;
} SseInsn;


typedef struct {
    const char *name;

    uint8_t op_reg_reg;
    uint8_t op_reg8_reg8;

    uint8_t op_reg_mem;
    uint8_t op_reg8_mem;

    uint8_t op_mem_reg;
    uint8_t op_mem_reg8;

    uint8_t group;
} Group1Insn;

typedef struct {
    const char *name;
    uint8_t group;
} Group2Insn;

typedef struct {
    const char *name;
    uint8_t group;
} Group3Insn;


enum op { RMV, RVM, VM, RMI }; // some shit instructions such as 
                // BEXTR, BZHI, SHLX, SHRX, SARX are swaping vex.vvvv with modrm.rm
                // these instructions will use RMV insted of RVM
typedef struct {
    const char *name;
    uint8_t opcode;
    uint8_t pp;
    uint8_t map;
    int form;
    uint8_t operands;

    enum op en;
    uint8_t regop; // modrm.reg for opcode 
} BMI;