#include "encoder.h"

/*
Address format: b=reg, i=reg, s=num, d=num
 Example: b=rbx, i=rcx, s=4, d=0x10
 
 Rules:
   b and i: register names
   s: 1,2,4,8 only
   d: any number
   scale requires index
   rsp can't be index
*/

uint8_t define_segmet_reg(const char* reg){
    switch(*reg){
        case 'c': case 'C': return 0x2E;
        case 's': case 'S': return 0x36;
        case 'd': case 'D': return 0x3E; 
        case 'e': case 'E': return 0x2E;
        case 'f': case 'F': return 0x64;
        case 'g': case 'G': return 0x65;
        default: return UNKNOWN_SEG_REG;
    }
}

AddrExpr parse_addr_expr(const uint8_t* expr, int line) {
    AddrExpr new = { 0 };
    const uint8_t *p = expr;
    uint8_t find_b = 0, find_i = 0, find_s = 0, find_d = 0, find_seg = 0; 
    uint8_t base[64]  = {0};
    uint8_t index[16] = {0};
    uint8_t scale[8]  = {0};
    uint8_t disp[32]  = {0};
    uint8_t seg_reg[16] = {0};

    scale[0] = '1';
    scale[1] = '\0';

    disp[0] = '0';
    disp[1] = '\0';

    while (*p) {
        if(!strncmp(p, "seg", 3)){
            find_seg = 1; p+=3;
            if(!*p || *p != '='){ fprintf(stderr, "AmmAsm:%d: SIB syntax error\n", line); exit(1);}
            p++;
            int i = 0;
            while (*p && *p != ',' && i < sizeof(seg_reg)-1) {
                seg_reg[i++] = *p++;
            }        
            seg_reg[i] = '\0';
            if (*p == ',') p++;
        }

        else if(*p == 'b'){
            find_b = 1; p++;
            if(!*p || *p != '='){ fprintf(stderr, "AmmAsm:%d: SIB syntax error\n", line); exit(1);}
            p++;
            int i = 0;
            while(*p && *p != ',' &&  i < (int)(sizeof(base)) - 1)
                base[i++] = *p++;
            base[i] = '\0';
            if (*p == ',') p++;
        }

        else if(*p == 'i'){
            find_i = 1; p++;
            if(!*p || *p != '='){ fprintf(stderr, "AmmAsm:%d: SIB syntax error\n", line); exit(1);}
            p++;
            int i = 0;
            while(*p && *p != ',' &&  i < (int)(sizeof(index)) - 1)
                index[i++] = *p++;
            index[i] = '\0';
            if (*p == ',') p++;
        }

        else if(*p == 's'){
            find_s = 1; p++;
            if(!*p || *p != '='){ fprintf(stderr, "AmmAsm:%d: SIB syntax error\n", line); exit(1);}
            p++;
            int i = 0;
            while((*p >= '0' && *p <= '9') && i < sizeof(scale)-1) scale[i++] = *p++;
            scale[i] = '\0';
            if (*p == ',') p++;
        }

        else if(*p == 'd'){
            find_d = 1; p++;
            if(!*p || *p != '='){ fprintf(stderr, "AmmAsm:%d: SIB syntax error\n", line); exit(1);}
            p++;
            int i = 0;
            while (*p && *p != ',' && i < sizeof(disp)-1) {
                disp[i++] = *p++;
            }
            disp[i] = '\0';
            if (*p == ',') p++;
        } 
        else {
            fprintf(stderr, "AmmAsm:%d: unknown key '%c'\n", line, *p);
            exit(1);
        }     
    }

    new.have_base  = find_b;
    new.have_index = find_i;
    new.have_disp  = find_d;
    new.have_seg   = find_seg;

    new.scale = (uint8_t)eval_expr(scale);
    new.disp = (int32_t)eval_expr(disp);

    /* *trying to eliminate user */
    if (find_s && !new.have_index) {
        fprintf(stderr, "AmmAsm:%d: scale used without index register\n", line);
        exit(1);
    }

    if (new.have_index && strcmp(index, "rsp") == 0) {
        fprintf(stderr, "AmmAsm:%d: rsp cannot be used as index register\n", line);
        exit(1);
    }

    if (new.scale && !(new.scale == 1 || new.scale == 2 || new.scale == 4 || new.scale == 8)) {
        fprintf(stderr, "AmmAsm:%d: invalid scale factor %d (must be 1,2,4,8)\n", line, new.scale);
        exit(1);
    }

    if (((disp[0] >= 'A' && disp[0] <= 'Z') || (disp[0] >= 'a' && disp[0] <= 'z') || disp[0] == '.' || disp[0] == '_')){
        fprintf(stderr, "AmmAsm:%d: disp can't be label\n", line);
        exit(1);
    }

    if (!new.have_base && !new.have_index && !new.have_disp) {
        fprintf(stderr, "AmmAsm:%d: addressing mode must have at least base, index or displacement\n", line);
        exit(1);
    }

    if (new.have_index && !(is2arrin(regs64, 8, index) || is2arrin(regs64GP, 8, index) || is2arrin(regs64APX, 16, index))) {
        fprintf(stderr, "AmmAsm:%d: invalid index register name '%s'\n", line, index);
        exit(1);
    }
    
    if (new.have_base && !(is2arrin(regs64, 8, base) || is2arrin(regs64GP, 8, base) || is2arrin(regs64APX, 16, base))) {
        strncpy(new.label, base, sizeof new.label);
        new.label[sizeof(new.label) - 1] = '\0';
        new.is_rip_rel = 1;
        new.have_base = 0;
    }

    new.base  = (new.have_base)  ? find_reg64_index(base)  : 0;
    new.index = (new.have_index) ? find_reg64_index(index) : 0b100;
    new.seg_reg = (new.have_seg) ? define_segmet_reg(seg_reg) : 0;
    if(new.seg_reg == UNKNOWN_SEG_REG){fprintf(stderr, "AmmAsm:%d: Unknown segment register\n", line); exit(1);}

    return new;
}


// mov reg, imm
uint8_t encode_mov_reg_imm(uint8_t *mash_code, uint8_t reg_idx, uint64_t imm, uint8_t sz){
    uint8_t legacy_prefix = sz == 16; // 16 bit
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = (sz == 8) ? 0xB0 : 0xB8; 
    uint8_t pos = 0;
    uint8_t is_apx = 0;

    if((reg_idx >> 3) & 1)rex = REX_BASE | REX_B;

     switch(sz){
        case 8: if(reg_idx >= 4 && reg_idx <= 7) rex |= REX_BASE; break; // spl, bpl, sil, dil
        case 16: break;
        case 32: break; // none
        case 64: rex |= REX_BASE | REX_W; break;
    }

    /*
     * APX: r16-r31.
     *
     * The old REX_BASE bit cannot survive here because
     * REX2 reuses that bit position for R4.
     */

    if((reg_idx >> 4) & 1){
        
        if(CHECK_REX_BASE(rex))
             rex = CLEAR_REX_BASE(rex);

        is_apx=1;
        rex |= REX2_B4;
    }

    opcode += (reg_idx & 7);

    if(legacy_prefix) mash_code[pos++] = 0x66;

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }
    else {if(rex)mash_code[pos++] = rex;}

    mash_code[pos++] = opcode;

    switch (sz){
        case 8:  mash_code[pos++] = (uint8_t)imm; break;
        case 16: *(uint16_t*)(mash_code + pos) = (uint16_t)imm; pos+=2; break;
        case 32: *(uint32_t*)(mash_code + pos) = (uint32_t)imm; pos+=4; break;
        case 64: *(uint64_t*)(mash_code + pos) = (uint64_t)imm; pos+=8; break;
    }

    return pos; // mashine code size
}

// mov reg, reg
uint8_t encode_mov_reg_reg(uint8_t *mash_code, uint8_t dest_idx, uint8_t src_idx, uint8_t sz){
    uint8_t legacy_prefix = 0x66; // 16 bit 
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = (sz == 8) ? 0x88 : 0x89;
    uint8_t modrm = 0;
    uint8_t pos = 0;
    uint8_t is_apx = 0;


    
    if((dest_idx >> 3) & 1)rex |=  REX_BASE | REX_B;
    if((src_idx >> 3) & 1)rex |= REX_BASE | REX_R;

    

    switch (sz){
        case 8: if((dest_idx >= 4 && dest_idx <= 7) || (src_idx >= 4 && src_idx <= 7)) rex |= REX_BASE; break;// spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;           
        case 64: rex |= REX_BASE | REX_W; break;            
               
    }

    if((dest_idx >> 4) & 1 || (src_idx >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((dest_idx >> 4) & 1)rex |= REX2_B4;
        if((src_idx >> 4)  & 1)rex |= REX2_R4;
    }


    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }
    else {if(rex)mash_code[pos++] = rex;}
    mash_code[pos++] = opcode;
    // mod = 0b11 means that this operation take place between 2 regs (no memory used)
    mash_code[pos++] = emit_modrm(0b11, src_idx, dest_idx);

    return pos;
}

uint8_t encode_two_byte_opcode_reg(uint8_t *mash_code, uint8_t opcode, uint8_t dest, uint8_t src, uint8_t destsz, uint8_t prefix){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t modrm = 0;
    int pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = src;
    uint8_t reg = dest;
      
    if((reg >> 4) & 1 && destsz == 128) return 0;
    if((rm  >> 4) & 1 && destsz == 128) return 0;    

    if (src >= 4 && src <= 7) rex |= REX_BASE;
    if((reg >> 3) & 1) rex |= REX_BASE | REX_R;
    if((rm  >> 3) & 1) rex |= REX_BASE | REX_B;
    
    switch(destsz){
        case 128: break; // none
        case 64: rex |= REX_BASE | REX_W; break;
        case 32: break;
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 8: break; // no return as we have SETcc
    }   

    if ((reg >> 4) & 1 || (rm >> 4) & 1) {
        if (CHECK_REX_BASE(rex))rex = CLEAR_REX_BASE(rex);
        is_apx = 1;

        if ((reg >> 4) & 1) rex |= REX2_R4;
        if ((rm >> 4) & 1) rex |= REX2_B4;
        rex |= REX2_M0;
    }

    modrm = emit_modrm(0b11, reg, rm);

    if(is_apx){
        if(prefix) mash_code[pos++] = prefix;
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }
    else {
        if(prefix) mash_code[pos++] = prefix;
        if(rex) mash_code[pos++] = rex;
        mash_code[pos++] = 0x0F;
    }
    
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    
    return pos;
}


Modrm_SIB gen_modrm_sib_ex(AddrExpr *expr, uint8_t reg, uint8_t is_evex){
    uint8_t modrm = 0;
    uint8_t sib = 0;
    uint8_t need_sib = 0; // for now
    uint8_t disp_sz = 0;
    uint8_t mod;

        // sib
    uint8_t base  = expr->base;
    uint8_t index = expr->index; // if index == 0b100 then no index
    uint8_t scale = 0b00; // base value
    
    uint8_t seg_reg = expr->seg_reg;

    switch(expr->scale){
        case 1: scale = 0b00; break;
        case 2: scale = 0b01; break;
        case 4: scale = 0b10; break;
        case 8: scale = 0b11; break;
    }


    if ((expr->have_base || expr->have_index) && expr->have_disp && expr->disp == 0) expr->have_disp = 0;
    if (!expr->have_disp) {  mod = 0b00; expr->have_disp = 0;}
    else {
        int disp = expr->disp;
        if (is_evex > 1) {
            if ((disp % is_evex) == 0) { // can use short form?
                int cd8 = disp / is_evex;

                if (cd8 >= -128 && cd8 <= 127) {
                    expr->disp = cd8;     
                    mod = 0b01;
                    disp_sz = 1;
                }
                else {
                    mod = 0b10;
                    disp_sz = 4;
                }
            }
            else { 
                mod = 0b10;
                disp_sz = 4;
            }
        }
        else {
            if (disp >= -128 && disp <= 127) { mod = 0b01; disp_sz = 1;} // disp8
            else {mod = 0b10; disp_sz = 4;} // disp32
        }

        expr->have_disp = 1;
    }

        /*  
        Addresing | mod | r/m| SIB?| disp? |
        |---------|-----|----|-----|-------|     
    1. |[reg]    | 00  | reg| n/a | n/a   | v
    2. |[reg+d8] | 01  | reg| n/a | disp8 | v
    3. |[reg+d32]| 10  | reg| n/a | disp32| v
    4. |[rsp]    | 00  | 100| yes | n/a   | v
    5. |[rsp+d8] | 01  | 100| yes | disp8 | v
    6. |[rsp+d32]| 10  | 100| yes | disp32| v
    7. |[rbp]    | 01  | 101| n/a | disp=0| v
    8. |[b+i*s]  | 00  | 100| yes | n/a   | v
    9. |[b+i+d*s]|01/10| 100| yes | d8/d32| v
    10.|[i*s+d32]| 00  | 100|b=101| disp32| v
    11.|[rip+d32]| 00  | 101| n/a | disp32| v
                [DONE] :-)
        */

    // 8, 9
    if (expr->have_base && expr->have_index && !expr->is_rip_rel) {
        if ((base & 0b111) == 0b101 && !expr->have_disp) {
            mod = 0b01;
            expr->disp = 0;
            expr->have_disp = 1;
            disp_sz = 1;
        }
        modrm = emit_modrm(mod, reg, 0b100);
        sib   = emit_sib(scale, index, base);
        need_sib = 1;
    }

    // 4, 5, 6
    else if ((base & 0b111) == 0b100) {
        modrm = emit_modrm(mod, reg, 0b100);
        sib   = emit_sib(0b00, 0b100, base);
        need_sib = 1;
    }

    // 7
    else if ((base & 0b111) == 0b101) {

        if (!expr->have_disp) {
            mod = 0b01;
            expr->disp = 0;
            disp_sz = 1;
            expr->have_disp = 1;
        }

        modrm = emit_modrm(mod, reg, base);
    }

    // 1, 2, 3
    else if(expr->have_base && !expr->have_index){
        modrm = emit_modrm(mod, reg, base);
        need_sib = 0;
    }
        
    // 10.
    else if(!expr->have_base && expr->have_index){
        modrm = emit_modrm(0b00, reg, 0b100);
        sib   = emit_sib(scale, index, 0b101);
        need_sib = 1;
        expr->have_disp = 1;
        disp_sz = 4;
    }

    // 11.
    else if(expr->is_rip_rel && !expr->have_base){
        modrm = emit_modrm(0b00, reg, 0b101);
        need_sib = 0;
    }


    // if(expr->is_rip_rel && !expr->have_base && expr->have_index){
    //     fprintf(stderr, "AmmAsm: RIP-relative addressing cannot use index register\n");
    //     exit(1);
    // }

    return (Modrm_SIB){.modrm = modrm, .sib = sib, .seg = seg_reg, .have_sib = need_sib, .disp_sz = disp_sz, .has_seg = expr->have_seg};
}

Modrm_SIB gen_modrm_sib(AddrExpr *expr, uint8_t reg){
    return gen_modrm_sib_ex(expr, reg, 0);
}

// inst reg, [addr] | inst [addr], reg/imm
uint8_t encode_inst_rm_rm(uint8_t *mash_code, uint8_t reg, AddrExpr *expr, uint8_t sz,  uint8_t opcode, uint8_t imm_sz, uint64_t imm){
    uint8_t legacy_prefix = 0x66; // 16 bit
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    int pos = 0;
    uint8_t is_apx = 0;

    switch(sz){
        case 64: rex |= REX_BASE | REX_W; break;
        case 32: break;
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 8:  if(reg >= 4 && imm_sz == 0) rex |= REX_BASE; break;
    }
    
    if((reg >> 3) & 1)         rex |= REX_R;
    if((expr->base >> 3) & 1)  rex |= REX_B;
    if((expr->index >> 3) & 1) rex |= REX_X;

    if ((reg >> 4) & 1 || (expr->base  >> 4) & 1 || (expr->index >> 4) & 1) {
        if (CHECK_REX_BASE(rex))rex = CLEAR_REX_BASE(rex);
        is_apx = 1;

        if ((reg >> 4) & 1) rex |= REX2_R4;
        if ((expr->base >> 4) & 1) rex |= REX2_B4;
        if ((expr->index >> 4) & 1) rex |= REX2_X4;
    }



    Modrm_SIB out = gen_modrm_sib(expr, reg);
    
    if(out.has_seg) mash_code[pos++] = out.seg;
    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }
    else {
        if(rex != 0) mash_code[pos++] = rex | REX_BASE;  
    }
    mash_code[pos++] = opcode;
    mash_code[pos++] = out.modrm;
    if(out.have_sib) mash_code[pos++] = out.sib;
    
    if(expr->have_disp && !expr->is_rip_rel){
        if(out.disp_sz == 1) mash_code[pos++] = (uint8_t)expr->disp;
        else {*(uint32_t*)(mash_code + pos) = expr->disp; pos+=4; }
    }
    
    if(expr->is_rip_rel){*(uint32_t*)(mash_code + pos) = 0x0; pos+=4; expr->disp_offset = pos-4;} // placeholder
    
    if(imm_sz > 0){
        switch(imm_sz){
            case 1: mash_code[pos++] = imm & 0xFF; break;
            case 2: *(uint16_t*)(mash_code + pos) = imm & 0XFFFF; pos+=2; break;
            case 4: *(uint32_t*)(mash_code + pos) = imm & 0xFFFFFFFF; pos+=4; break;
        }
    }
    return pos;
}


/* mainly copy paste*/
// inst reg, <SIZE> r/m
// 0F B6/B7/BE/BF.......
uint8_t encode_inst_reg_rm2( uint8_t *machine_code, uint8_t opcode2, uint8_t reg, AddrExpr *expr, uint8_t dst_sz, uint8_t prefix)
{
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    int pos = 0;
    uint8_t is_apx = 0;

    if((reg >> 4) & 1 && dst_sz == 128) return 0; // XMM16-XMM31 requires EVEX, so you should vector type of instruction

    switch (dst_sz) {
        case 64: rex |= REX_BASE | REX_W; break;
        case 32: break;
        case 16: machine_code[pos++] = 0x66; break;
        case 8:  break;
    }

    if((reg >> 3) & 1)         rex |= REX_BASE | REX_R;
    if((expr->base >> 3) & 1)  rex |= REX_BASE | REX_B;
    if((expr->index >> 3) & 1) rex |= REX_BASE | REX_X;

    if ((reg >> 4) & 1 || (expr->base  >> 4) & 1 || (expr->index >> 4) & 1) {
        if (CHECK_REX_BASE(rex))rex = CLEAR_REX_BASE(rex);
        is_apx = 1;

        if ((reg >> 4) & 1) rex |= REX2_R4;
        if ((expr->base >> 4) & 1) rex |= REX2_B4;
        if ((expr->index >> 4) & 1) rex |= REX2_X4;
        rex |= REX2_M0;
    }

    Modrm_SIB out = gen_modrm_sib(expr, reg);
    if(out.has_seg) machine_code[pos++] = out.seg;
    if(is_apx){
        if(prefix) machine_code[pos++] = prefix;
        machine_code[pos++] = rex2;
        machine_code[pos++] = rex;
    }
    else {
        if(prefix) machine_code[pos++] = prefix;
        if(rex) machine_code[pos++] = rex;
        machine_code[pos++] = 0x0F;
    }

    machine_code[pos++] = opcode2;
    machine_code[pos++] = out.modrm;

    if (out.have_sib) machine_code[pos++] = out.sib;
    if (expr->have_disp && !expr->is_rip_rel) {
        if (out.disp_sz == 1)
            machine_code[pos++] = (uint8_t)expr->disp;
        else {
            *(uint32_t *)(machine_code + pos) = expr->disp;
            pos += 4;
        }
    }

    if (expr->is_rip_rel) {
        expr->disp_offset = pos;
        *(uint32_t *)(machine_code + pos) = 0;
        pos += 4;
    }

    return pos;
}

uint8_t encode_group1_imm( uint8_t *machine_code, uint8_t reg, uint32_t imm, uint8_t sz, uint8_t group_digit, uint8_t is_expr)
{
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode;
    int pos = 0;
    uint8_t is_apx = 0;

    if ((reg >> 3) & 1)  rex |= REX_BASE | REX_B;

    switch (sz) {
        case 8: if (reg >= 4 && reg <= 7) rex |= REX_BASE; break;
        case 16:machine_code[pos++] = 0x66;break;
        case 32:break;
        case 64:rex |= REX_BASE | REX_W;break;
    }

    if ((reg >> 4) & 1) {
        if (CHECK_REX_BASE(rex))rex = CLEAR_REX_BASE(rex);
        is_apx = 1;
        if ((reg >> 4) & 1) rex |= REX2_B4;
    }

    if (sz == 8) opcode = 0x80;
    else if (!is_expr && (int32_t)imm >= -128 && (int32_t)imm <= 127) {
        opcode = 0x83;
    }
    else opcode = 0x81;
    

    if(is_apx){
        machine_code[pos++] = rex2;
        machine_code[pos++] = rex;
    }

    else{
        if (rex) machine_code[pos++] = rex;     
    } 

    machine_code[pos++] = opcode;
    machine_code[pos++] = emit_modrm( 0b11, group_digit, reg);


    if (opcode == 0x83)  machine_code[pos++] = (uint8_t)imm;
    else if (sz == 8) machine_code[pos++] = (uint8_t)imm;
    else if (sz == 16) {
        *(uint16_t *)(machine_code + pos) = (uint16_t)imm;
        pos += 2;
    }
    else {
        *(uint32_t *)(machine_code + pos) = imm;
        pos += 4;
    }

    return pos;
}

uint8_t encode_APX_group1_imm(uint8_t* mash_code, uint8_t group, uint8_t dest, uint8_t src1, uint8_t sz, uint8_t is_ndd, uint8_t nf, uint32_t imm, uint8_t imm_is_expr){
    uint8_t opcode;
    uint8_t pos = 0;

    if (sz == 8) opcode = 0x80;
    else if (!imm_is_expr && (int32_t)imm >= -128 && (int32_t)imm <= 127) opcode = 0x83;
    else opcode = 0x81;

    if(sz == 8 &&  !((int8_t)imm >= INT8_MIN && (int8_t)imm <= INT8_MAX))     return 0; 
    if(sz == 16 && !((int16_t)imm >= INT16_MIN && (int16_t) imm <= INT16_MAX)) return 0;
                
    pos = encode_NDD_APX_reg_reg_reg(mash_code, opcode, 
        group,
        is_ndd ? dest : src1,
        is_ndd ? src1 : dest,
        EVEX_MAP_APX,
        0,
        sz == 16 ? EVEX_PP_66 : EVEX_PP_NONE , sz == 64, nf , EVEX_Z0, is_ndd);

            
    if (opcode == 0x83)  mash_code[pos++] = (uint8_t)imm;
    else if (sz == 8) mash_code[pos++] = (uint8_t)imm;
    else if (sz == 16) {*(uint16_t *)(mash_code + pos) = (uint16_t)imm; pos += 2;}
    else {*(uint32_t *)(mash_code + pos) = imm; pos += 4;}
    return pos;
}

uint8_t encode_APX_group1_reg_mem_imm(uint8_t* mash_code,uint8_t group, uint8_t dest, AddrExpr mem, uint8_t sz, uint8_t is_ndd, uint8_t nf, uint32_t imm, uint8_t imm_is_expr){
    uint8_t opcode;
    uint8_t pos = 0;

    if (sz == 8) opcode = 0x80;
    else if (!imm_is_expr && (int32_t)imm >= -128 && (int32_t)imm <= 127) opcode = 0x83;
    else opcode = 0x81;

    if(sz == 8 &&  !((int8_t)imm >= INT8_MIN && (int8_t)imm <= INT8_MAX))     return 0; 
    if(sz == 16 && !((int16_t)imm >= INT16_MIN && (int16_t) imm <= INT16_MAX)) return 0;
                
    pos = encode_NDD_APX_reg_reg_rm(mash_code, opcode, 
        group,
        dest,
        &mem,
        EVEX_MAP_APX,
        0,
        sz == 16 ? EVEX_PP_66 : EVEX_PP_NONE , sz == 64, nf , EVEX_Z0, is_ndd);

            
    if (opcode == 0x83)  mash_code[pos++] = (uint8_t)imm;
    else if (sz == 8) mash_code[pos++] = (uint8_t)imm;
    else if (sz == 16) {*(uint16_t *)(mash_code + pos) = (uint16_t)imm; pos += 2;}
    else {*(uint32_t *)(mash_code + pos) = imm; pos += 4;}
    return pos;
}

uint8_t encode_group1_reg_reg(uint8_t *mash_code, uint8_t dest, uint8_t src, uint8_t sz, uint8_t opcode){
    uint8_t legacy_prefix = 0x66;  // 16 bit
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t modrm = 0;
    uint8_t pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm  = dest;
    uint8_t reg = src;

    if((reg  >> 3) & 1)rex |= REX_BASE | REX_B;
    if((rm >> 3) & 1)rex |= REX_BASE | REX_R;


    switch(sz){
        case 8 : { if((dest >= 4 && dest <= 7) || (src >= 4 && src <= 7)){ rex |= REX_BASE;} break; } // spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;
        case 64: rex |= REX_BASE | REX_W; break;
    }

    if((rm >> 4) & 1 || (reg >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((reg >> 4) & 1)rex |= REX2_B4;
        if((rm >> 4)  & 1)rex |= REX2_R4;
    }


    modrm = emit_modrm(0b11, rm , reg);

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 

    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;

    return pos;
}

uint8_t encode_imul_reg(uint8_t *mash_code, uint8_t reg, uint8_t sz){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = (sz == 8) ? 0xF6 : 0xF7;
    uint8_t modrm = 0;
    uint8_t pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = reg;

    if((reg >> 3) & 1)rex |= REX_BASE | REX_B;

    
    // if sz == 64: result of imul is in RDX:RAX
    // if sz == 32: result of imul is in EDX:EAX
    // if sz == 16: result of imul is in DX:AX
    // if sz == 8 : result of imul is in AH:AL(AX)

    switch(sz){
        case 8: if(reg >= 4 && reg <= 7) rex |= REX_BASE; break;
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;
        case 64: rex |= REX_BASE | REX_W; break;
    }

    if((rm >> 4) & 1 || (reg >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        if((rm >> 4)  & 1)rex |= REX2_B4;
    }

    modrm = emit_modrm(0b11, 0b101, rm);

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;

    return pos;
}

uint8_t encode_imul_reg_reg(uint8_t *mash_code, uint8_t dest, uint8_t src, uint8_t sz){
    // Warn: imul r8, r8 does not exists
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t modrm = 0;
    uint8_t opc = 0x0F; // Two-byte escape opcode
    uint8_t opcode = 0xAF;
    int pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = dest;
    uint8_t reg = src;

    if((rm >> 3) & 1) rex |= REX_BASE | REX_B;
    if((reg  >> 3) & 1)rex |= REX_BASE | REX_R;

    switch(sz){
        case 8:  {fprintf(stderr, "AmmAasm: invalid instruction 'imul r8, r8'\n"); exit(1); } break;
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;
        case 64: rex |= REX_BASE | REX_W;
    }

    if((rm >> 4) & 1 || (reg >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((rm >> 4) & 1)rex |= REX2_B4;
        if((reg >> 4)  & 1)rex |= REX2_R4;
        rex |= REX2_M0;
    }

    modrm = emit_modrm(0b11, reg, rm);

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex; 
        mash_code[pos++] = opc;    
    } 

    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;

    return pos;
    
}

uint8_t encode_imul_reg_reg_imm(uint8_t *mash_code, uint8_t dest, uint8_t src, uint64_t imm, uint8_t sz, int is_expr) {
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t modrm = 0;
    uint8_t opcode;
    int pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = src;
    uint8_t reg = dest; 

    if ((reg >> 3) & 1) rex |= REX_BASE | REX_R;
    if ((rm  >> 3) & 1) rex |= REX_BASE | REX_B;


    switch(sz) {
        case 16:
            mash_code[pos++] = legacy_prefix;
            if (imm == (int16_t)imm && (int16_t)imm >= -128 && (int16_t)imm <= 127 && !is_expr) {
                opcode = 0x6B;
            } 
            else {
                opcode = 0x69;
            }
            break;
        case 32:
            if (imm == (int32_t)imm && (int32_t)imm >= -128 && (int32_t)imm <= 127 && !is_expr) {
                opcode = 0x6B;
            } 
            else {
                opcode = 0x69;
            }
            break;
        case 64:
            rex |= REX_BASE | REX_W;
            if ((int64_t)imm >= -128 && (int64_t)imm <= 127 && !is_expr) {
                opcode = 0x6B;
            } 
            else {
                opcode = 0x69;
            }
            break;

        case 8: return 0;
    }

    if((rm >> 4) & 1 || (reg >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((rm >> 4) & 1)rex |= REX2_B4;
        if((reg >> 4)  & 1)rex |= REX2_R4;
    }

    modrm = emit_modrm(0b11, reg, rm);

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;


    if (opcode == 0x6B) mash_code[pos++] = (uint8_t)imm;
    else if (sz == 16) {
        *(uint16_t*)(mash_code + pos) = (uint16_t)imm;
        pos += 2;
    } 
    else {
        *(uint32_t*)(mash_code + pos) = (uint32_t)imm;
        pos += 4;
    }

    return pos;
}

uint8_t encode_div_or_idiv_reg(uint8_t* mash_code, uint8_t reg ,uint8_t src, uint8_t sz){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = sz == 8 ? 0xF6 : 0xF7;
    uint8_t modrm = 0;
    int pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = src;

    if((rm >> 3) & 1)rex |= REX_BASE | REX_B;
    
    switch(sz){
        case 8 : { if(src >= 4 && src <= 7){ rex |= REX_BASE;} break; } // spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;
        case 64: rex |= REX_BASE | REX_W; break;
    }

    if((rm >> 4) & 1 || (reg >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        if((rm >> 4)  & 1)rex |= REX2_B4;
    }

    modrm = emit_modrm(0b11, reg, rm);

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 

    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;  
    return pos;

}


uint8_t encode_push_reg(uint8_t *mash_code, uint8_t reg, uint8_t sz, uint8_t performance_hint){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = 0x50;
   // uint8_t opcode2[] = {0x0F, 0xA0};
    int pos = 0;
    uint8_t is_apx = 0;

    uint8_t src = reg;

    if((src >> 3) & 1)rex |= REX_BASE | REX_B;

    switch(sz){
        case 8: return 0;
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: fprintf(stderr, "AmmAsm: instruction 'push' not supported 32-bit register in 64-bit mode\n"); return 0;
        case 64: if(performance_hint) rex |= REX_W; break; 
    }

    if((src >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        if((src >> 4)  & 1)rex |= REX2_B4;
    }

    opcode += (src & 7);

    if(is_apx || performance_hint){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 

    mash_code[pos++] = opcode;
    return pos;
}

uint8_t encode_pop_reg(uint8_t *mash_code, uint8_t reg, uint8_t sz, uint8_t performance_hint){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = 0x58;
    int pos = 0;
    uint8_t is_apx = 0;

    uint8_t src = reg;

    if((src >> 3) & 1)rex |= REX_BASE | REX_B;


    switch(sz){
        case 8: fprintf(stderr, "AmmAsm: instruction 'pop' not supported 8-bit register\n"); exit(1);
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: fprintf(stderr, "AmmAsm: instruction 'pop' not supported 32-bit register in 64-bit mode\n"); exit(1);
        case 64: if(performance_hint) rex |= REX_W; break;
    }

    if((src >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        if((src >> 4)  & 1)rex |= REX2_B4;
    }

    opcode += (src & 7);

    if(is_apx || performance_hint){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 

    mash_code[pos++] = opcode;
    return pos;
}

// via EVEX engine
uint8_t encode_push2_pop2_P_b64_v64(uint8_t *mash_code, uint8_t opcode, uint8_t b64, uint8_t v64, uint8_t group_digit, uint8_t W){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t modrm = 0;
    int pos = 0;


    P0 |= EVEX_R((b64 >> 3) & 1);
    P0 |= EVEX_X(0);
    P0 |= EVEX_B((v64 >> 3) & 1);
    P0 |= EVEX_ER((b64 >> 4) & 1);
    P0 |= EVEX_B4((v64 >> 4) & 1);
    P0 |= EVEX_MMM(EVEX_MAP_APX);
    
    P1 |= EVEX_W(W);
    P1 |= EVEX_VVVV(b64);
    P1 |= EVEX_X4(0);
    
    P1 |= EVEX_PP(EVEX_PP_NONE);

    P2 |= EVEX_Z(0);
    P2 |= EVEX_LL(0); 
    P2 |= EVEX_BRODCAST(1);
    P2 |= EVEX_EV(!(b64 >> 4) & 1); 
    P2 |= EVEX_A(EVEX_K0);

    modrm = emit_modrm(0b11, group_digit, v64);

    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    return pos;

}

// test reg, reg
uint8_t encode_test_reg_reg(uint8_t *mash_code, uint8_t dest_idx, uint8_t src_idx, uint8_t sz){
    uint8_t legacy_prefix = 0x66; // 16 bit 
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = (sz == 8) ? 0x84 : 0x85;
    uint8_t pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = dest_idx;
    uint8_t reg = src_idx;
    
    if(( rm >> 3) & 1)rex |= REX_BASE | REX_B;
    if((reg >> 3) & 1)rex |= REX_BASE | REX_R;


    switch (sz){
        case 8: if((rm >= 4 && rm <= 7) || (reg >= 4 && reg <= 7)) rex |= REX_BASE; break;// spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;           
        case 64: rex |= REX_BASE | REX_W; break;            
               
    }

    if((rm >> 4) & 1 || (reg >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((rm >> 4) & 1)rex |= REX2_B4;
        if((reg >> 4)  & 1)rex |= REX2_R4;
    }

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 
    mash_code[pos++] = opcode;
    mash_code[pos++] = emit_modrm(0b11, reg, rm);

    return pos;
}

uint8_t encode_group2_reg_imm(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t imm, uint8_t sz){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t modrm = 0;
    uint8_t pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = dest;
    if((rm >> 3) & 1)rex |= REX_BASE | REX_B;

    switch(sz){
        case 8 : { if((rm >= 4 && rm <= 7)){ rex |= REX_BASE;} break; } // spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;
        case 64: rex |= REX_BASE | REX_W; break;
    }

    modrm = emit_modrm(0b11, group_digit, rm);

    if((rm >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
    
        if((rm >> 4) & 1)rex |= REX2_B4;
    }

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    if(imm != 1) mash_code[pos++] = imm;

    return pos;
}

uint8_t encode_group2_reg_cl(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t sz){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t modrm = 0;
    uint8_t pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = dest;
    if((rm >> 3) & 1)rex |= REX_BASE | REX_B;


    switch(sz){
        case 8 : { if((rm >= 4 && rm <= 7)){ rex |= REX_BASE;} break; } // spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;
        case 64: rex |= REX_BASE | REX_W; break;
    }

    modrm = emit_modrm(0b11, group_digit, rm);

    if((rm >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((rm >> 4) & 1)rex |= REX2_B4;
    }

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;

    return pos;
}


uint8_t encode_group3_reg(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t sz){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t modrm = 0;
    uint8_t pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm = dest;

    if((rm >> 3) & 1) rex |= REX_BASE | REX_B;

    switch(sz){
        case 8 : { if((rm >= 4 && rm <= 7)){ rex |= REX_BASE;} break; } // spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;
        case 64: rex |= REX_BASE | REX_W; break;
    }

    modrm = emit_modrm(0b11, group_digit, rm);

    if((rm >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((rm >> 4) & 1)rex |= REX2_B4;
    }

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 

    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;

    return pos;
}

uint8_t encode_test_reg_imm(uint8_t *mash_code, uint8_t reg_idx, uint64_t imm, uint8_t sz){
    uint8_t legacy_prefix = 0x66; // 16 bit
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = (sz == 8) ? 0xF6 : 0xF7;
    uint8_t modrm = 0;
    uint8_t pos = 0;
    uint8_t is_apx = 0;

    uint8_t rm_ = reg_idx;

    if((rm_ >> 3) & 1) rex |= REX_BASE | REX_B;

    switch(sz){
        case 8: if(rm_ >= 4 && rm_ <= 7) rex |= REX_BASE; break; // spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break; // none
        case 64: rex |= REX_BASE | REX_W; break;
    }
    
    modrm = emit_modrm(0b11, 0b000, rm_);

    if((rm_ >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((rm_ >> 4) & 1)rex |= REX2_B4;
    }

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;

    switch (sz){
        case 8:  mash_code[pos++] = (uint8_t)imm; break;
        case 16: *(uint16_t*)(mash_code + pos) = (uint16_t)imm; pos+=2; break;
        case 32: *(uint32_t*)(mash_code + pos) = (uint32_t)imm; pos+=4; break;
        case 64: *(uint32_t*)(mash_code + pos) = (uint32_t)imm; pos+=4; break;
    }

    return pos; // mashine code size
}

uint8_t encode_xchg_reg_reg(uint8_t *mash_code, uint8_t dest_idx, uint8_t src_idx, uint8_t sz){
    uint8_t legacy_prefix = 0x66;
    uint8_t rex2 = 0xD5;
    uint8_t rex = 0;
    uint8_t opcode = sz == 8 ? 0x86 : 0x87;
    uint8_t modrm = 0;
    int pos = 0;
    uint8_t is_apx = 0;

    uint8_t reg = src_idx;
    uint8_t rm = dest_idx;

    if(( rm >> 3) & 1)rex |= REX_BASE | REX_B;
    if((reg >> 3) & 1)rex |= REX_BASE | REX_R;

    switch (sz){
        case 8: if((rm >= 4 && rm <= 7) || (reg >= 4 && reg <= 7)) rex |= REX_BASE; break;// spl, bpl, sil, dil
        case 16: mash_code[pos++] = legacy_prefix; break;
        case 32: break;           
        case 64: rex |= REX_BASE | REX_W; break;            
    }

    if((rm >> 4) & 1 || (reg >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((rm >> 4) & 1)rex |= REX2_B4;
        if((reg >> 4)  & 1)rex |= REX2_R4;
    }

    // rax, eax, ax
    if ((sz != 8 && rm == 0 || reg == 0) && !(rm == 0 && reg == 0 && sz == 32)) { 
        // skiping `xchg eax, eax` because it encodes same as `nop` but nop does nothing 
        // while xchg eax, eax zeroes high 32 bit of RAX, so encoding it as 87 C0 
        uint8_t rex3 = 0;
        uint8_t other = rm == 0 ? reg : rm;
        opcode = 0x90; 
        opcode += (other & 7);

        if (sz == 64) rex3 |= REX_BASE | REX_W;
        if ((other >> 3) & 1) rex3 |= REX_BASE | REX_B;
        if (is_apx){
            if(CHECK_REX_BASE(rex3)) rex3 = CLEAR_REX_BASE(rex3);
            if((other >> 4)  & 1)rex3 |= REX2_B4;
        }

        if(is_apx){
            mash_code[pos++] = rex2;
            mash_code[pos++] = rex3;
        }

        else{
            if (rex3) mash_code[pos++] = rex3;     
        } 
        mash_code[pos++] = opcode;
        return pos;
    }

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        if (rex) mash_code[pos++] = rex;     
    } 
    
    mash_code[pos++] = opcode;
    mash_code[pos++] = emit_modrm(0b11, reg, rm);
    return pos;
}

uint8_t encode_xmm_or_r64__xmm_or_r64(uint8_t* mash_code, uint8_t dest, uint8_t src, uint8_t is_dest_isGPR){
    /*
        if is_dest_isGPR == 1:
            mov r64, xmm
        else:
            mov xmm, r64
    */

    uint8_t rex2 = 0xD5;
    uint8_t rex = REX_BASE | REX_W;
    uint8_t opcode = is_dest_isGPR ? 0x7E : 0x6E;
    uint8_t modrm = 0;
    int pos = 0;
    uint8_t is_apx = 0;

    uint8_t reg = src;
    uint8_t rm = dest;

    uint8_t gpr = is_dest_isGPR ? rm : reg;
    uint8_t xmm = !is_dest_isGPR ? rm : reg;

    if((gpr  >> 3) & 1)rex |= REX_B;
    if((xmm >> 3) & 1)rex |= REX_R;
    if((gpr >> 4) & 1 || (xmm >> 4) & 1){
        if(CHECK_REX_BASE(rex)) rex = CLEAR_REX_BASE(rex);
        is_apx=1;
        
        if((gpr >> 4) & 1)rex |= REX2_B4;
        if((xmm >> 4)  & 1) return 0; // xmm16-xmm31 requires EVEX
        rex |= REX2_M0; // 0x0F
    }

    modrm = emit_modrm(0b11, xmm, gpr);


    mash_code[pos++] = 0x66;

    if(is_apx){
        mash_code[pos++] = rex2;
        mash_code[pos++] = rex;
    }

    else{
        mash_code[pos++] = rex;
        mash_code[pos++] = 0x0F;        
    }

    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    return pos;
}

uint8_t encode_vmovq_vmovd_vmovw_xmm_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src, uint8_t W, uint8_t mmm){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t modrm = 0;
    int pos = 0;

    P0 |= EVEX_R((dest >> 3) & 1);
    P0 |= EVEX_B((src >> 3) & 1);
    P0 |= EVEX_X((src >> 4) & 1);
    P0 |= EVEX_ER((dest >> 4) & 1);
    P0 |= ((src >> 4) & 1) ? EVEX_B4(1) : 0; // for R16 - R31
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
    P1 |= EVEX_VVVV(0);
    P1 |= EVEX_INITP1_ONE;
    P1 |= EVEX_PP(EVEX_PP_66);

    P2 |= EVEX_Z(0);
    P2 |= EVEX_EV(!(0)); 
    P2 |= EVEX_A(0);

    modrm = emit_modrm(0b11, dest, src);

    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;

    return pos;
}

void emit_vex(VEX *vex){

    uint8_t vex1 = 0;
    uint8_t vex2 = 0;
    
    // pack you intel, pack your name, pack your cpu, pack your milions, pack your bilions, pack your computers, pack your developers!
    if(!vex->is_2byte){ // C5
        vex1 |= VEX_R(vex->dest >= 8);
        vex1 |= VEX_VVVV(vex->src1);
        vex1 |= VEX_L(vex->L); // vector sz (1 == ymm, 0 == xmm)
        vex1 |= VEX_PP(vex->PP);
    }

    else{ // C4
        vex1 |= VEX_R(vex->dest >= 8);
        vex1 |= VEX_X(vex->x >= 8);
        vex1 |= VEX_B(vex->src2 >= 8);
        vex1 |= VEX_MMMMM(vex->mmmmm);

        vex2 |= VEX_W(vex->w);
        vex2 |= VEX_VVVV(vex->src1);
        vex2 |= VEX_L(vex->L); // vector sz (1 == ymm, 0 == xmm)
        vex2 |= VEX_PP(vex->PP);        
    }

    vex->vex1 = vex1;
    if(vex->is_2byte) vex->vex2 = vex2;
}

uint8_t encode_avx_reg_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, uint8_t src2, uint8_t L, uint8_t pp, uint8_t mmmmm, uint8_t W, uint8_t need_C4){
    uint8_t is_2byte = !(mmmmm == VEX_MAP_0F && src2 < 8 && !need_C4);
    uint8_t vex1 = 0; 
    uint8_t vex2 = 0;
    uint8_t modrm = 0;
    int pos = 0; 

    VEX vex = { .is_2byte = is_2byte, .dest = dest, .src1 = src1, .src2 = src2, 
                .r = (dest >= 8), .x = 1, .b = (src2 >= 8), .w = W,
                .mmmmm = mmmmm, .L = L, .PP = pp };

    emit_vex(&vex);

    modrm = emit_modrm(0b11, dest, src2);

    mash_code[pos++] = 0xC5 - is_2byte;
    mash_code[pos++] = vex.vex1;
    if (is_2byte) mash_code[pos++] = vex.vex2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    return pos;
}



uint8_t encode_avx_reg_reg_mem(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, AddrExpr *expr, uint8_t L, uint8_t pp, uint8_t mmmmm, uint8_t W, uint8_t need_C4){
    uint8_t is_2byte = !(mmmmm == VEX_MAP_0F && dest < 8 && expr->base < 8 && expr->index < 8 && !need_C4);
    uint8_t vex1 = 0; 
    uint8_t vex2 = 0;
    uint8_t modrm = 0;
    int pos = 0;

    
    VEX vex = { .is_2byte = is_2byte, .dest = dest, .src1 = src1, .src2 = expr->base, 
                .r = (dest >= 8), .x = expr->index, .b = (expr->base >= 8), .w = W,
                .mmmmm = mmmmm, .L = L, .PP = pp };

    Modrm_SIB out = gen_modrm_sib(expr, dest);
    emit_vex(&vex);

    if(out.has_seg) mash_code[pos++] = out.seg;
    mash_code[pos++] = 0xC5 - is_2byte;
    mash_code[pos++] = vex.vex1;
    if(vex.vex2) mash_code[pos++] = vex.vex2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = out.modrm;
    if(out.have_sib) mash_code[pos++] = out.sib;

    
    if(expr->have_disp && !expr->is_rip_rel){
        if(out.disp_sz == 1) mash_code[pos++] = (uint8_t)expr->disp;
        else {*(uint32_t*)(mash_code + pos) = expr->disp; pos+=4; }
    }
    
    if(expr->is_rip_rel){*(uint32_t*)(mash_code + pos) = 0x0; pos+=4; expr->disp_offset = pos-4;} // placeholder
    
    return pos;
}

// inc/dec reg8
uint8_t encode_group4_reg(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t sz){
    return encode_group3_reg(mash_code, dest, opcode, group_digit, sz);
}

uint8_t encode_group5_reg(uint8_t* mash_code, uint8_t dest, uint8_t opcode, uint8_t group_digit, uint8_t sz){
    return encode_group3_reg(mash_code, dest, opcode, group_digit, sz);
}


uint8_t encode_group12_xmm_imm(uint8_t* mash_code, uint8_t dest, uint8_t imm, uint8_t digit_group){
    uint16_t prefix = 0x0F66; // little endian
    uint8_t rex = 0;
    uint8_t opcode = 0x71;
    uint8_t modrm = 0;
    int pos = 0;

    if(dest >= 8)rex = REX_BASE | REX_B;

    modrm = emit_modrm(0b11, digit_group, dest);

    if(rex) mash_code[pos++] = rex;
    *(uint16_t*)(mash_code + pos) = prefix; pos+=2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    mash_code[pos++] = imm;
    return pos;
}


uint8_t encode_group13_xmm_imm(uint8_t* mash_code, uint8_t dest, uint8_t imm, uint8_t digit_group){
    uint16_t prefix = 0x0F66; // little endian
    uint8_t rex = 0;
    uint8_t opcode = 0x72;
    uint8_t modrm = 0;
    int pos = 0;

    if(dest >= 8)rex = REX_BASE | REX_B;

    modrm = emit_modrm(0b11, digit_group, dest);

    if(rex) mash_code[pos++] = rex;
    *(uint16_t*)(mash_code + pos) = prefix; pos+=2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    mash_code[pos++] = imm;
    return pos;
}

// psrlq, psrldq, psllq, pslldq
uint8_t encode_group14_xmm_imm(uint8_t* mash_code, uint8_t dest, uint8_t imm, uint8_t digit_group){
    uint16_t prefix = 0x0F66; // little endian
    uint8_t rex = 0;
    uint8_t opcode = 0x73;
    uint8_t modrm = 0;
    int pos = 0;

    if(dest >= 8)rex = REX_BASE | REX_B;

    modrm = emit_modrm(0b11, digit_group, dest);

    if(rex) mash_code[pos++] = rex;
    *(uint16_t*)(mash_code + pos) = prefix; pos+=2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    mash_code[pos++] = imm;
    return pos;
}

uint8_t encode_avx512_reg_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, uint8_t src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t b){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t modrm = 0;
    int pos = 0;

    P0 |= EVEX_R((dest >> 3) & 1);
    P0 |= EVEX_B((src2 >> 3) & 1);
    P0 |= EVEX_X((src2 >> 4) & 1);
    P0 |= EVEX_ER((dest >> 4) & 1);
    // ZERO
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
    P1 |= EVEX_VVVV(src1);
    P1 |= EVEX_INITP1_ONE;
    P1 |= EVEX_PP(PP);

    P2 |= EVEX_Z(z);

    /*
        == 5 bit flag(first 3 are reserved) ==
        0  0  0  0  0  0  0  0
                 ^  ^  ^  ^  ^  
                 |  |  |  |  |
                rz ru rd rn sae 
    */

    switch (b){
        case 0:                  P2 |= EVEX_LL(LL); P2 |= EVEX_BRODCAST(0); break;
        case 1: case 1 << 1:     P2 |= EVEX_LL(0b00); P2 |= EVEX_BRODCAST(1); break; // rn-sae == sae
        case 1 << 2:             P2 |= EVEX_LL(0b01); P2 |= EVEX_BRODCAST(1); break; 
        case 1 << 3:             P2 |= EVEX_LL(0b10); P2 |= EVEX_BRODCAST(1); break;
        case 1 << 4:             P2 |= EVEX_LL(0b11); P2 |= EVEX_BRODCAST(1); break;
    }

    P2 |= EVEX_EV(!(src1 >= 16)); 
    P2 |= EVEX_A(aaa);

    modrm = emit_modrm(0b11, dest, src2);

    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;

    
    
    return pos;

}

uint8_t encode_avx512_reg_reg_rm(uint8_t* mash_code, uint8_t opcode, 
    uint8_t dest, uint8_t src1, AddrExpr *src2, 
    uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W,
    uint8_t aaa, uint8_t z, uint8_t TypleType, uint8_t B){

    uint8_t prefix = 0x62;
    uint8_t P0 = 0, P1 = 0, P2 = 0;
    int pos = 0;

    int disp_scale = 1; 
    switch (TypleType) {
        case TUPLE_FULL:
            if (LL == EVEX_XMM)      disp_scale = 16;
            else if (LL == EVEX_YMM) disp_scale = 32;
            else                     disp_scale = 64;  
            break;
        case TUPLE_HALF:
            if (LL == EVEX_XMM)      disp_scale = 8;
            else if (LL == EVEX_YMM) disp_scale = 16;
            else                     disp_scale = 32;
            break;
        case TUPLE_T1:   
            disp_scale = (W == 1) ? 8 : 4;  
            break;
        // For VMOVW because it has r/m16
        case TUPLE_T1_16:   
            disp_scale = 2;  
            break;
        default:
            disp_scale = 1;
            break;
    }

    Modrm_SIB out = gen_modrm_sib_ex(src2, dest, disp_scale);


    // New AVX* + EGPRs in EVEX model. I didn't find in manual so i will write it below

    /*
    
        P0 -- [  R3 |  B3  |  X3  | R' | B4 | MMM ]
        P1 -- [  W  | VVVV |  X4  |  PP ]
        P2 -- [  Z  |  L'L | BCST | 'V | aaa ]
        
            Note: if instruction is 3 operands and 3rd operand is memory access with r16-r31 in either base or index field:
                    B4 is not inversed 
                    X4 is inversed
                if instruction is 2 operand and 2rd operand is memory access with r16-r31 in either base or index field:
                    vvvv = 1111 and v' = 1, else #UD
                    B4 is not inversed 
                    X4 is inversed
            
        WELCOME TO HEEEELL

    */

    P0 |= EVEX_R((dest >> 3) & 1);
    P0 |= EVEX_B((src2->base >> 3) & 1);
    P0 |= EVEX_X((src2->index >> 3) & 1);
    P0 |= EVEX_ER((dest >> 4) & 1);
    P0 |= ((src2->base >> 4) & 1) ? EVEX_B4(1) : 0; 
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
    P1 |= EVEX_VVVV(src1);
    P1 |= ((src2->index >> 4) & 1) ? EVEX_X4(1) : EVEX_INITP1_ONE; 
    P1 |= EVEX_PP(PP);

    P2 |= EVEX_Z(z);
    P2 |= EVEX_LL(LL);
    P2 |= EVEX_BRODCAST(B);
    P2 |= EVEX_EV(!(src1 >= 16)); 
    P2 |= EVEX_A(aaa);

    if(out.has_seg) mash_code[pos++] = out.seg;
    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = out.modrm;
    if (out.have_sib) mash_code[pos++] = out.sib;
    
    if (src2->have_disp && !src2->is_rip_rel) {
        if (out.disp_sz == 1)
            mash_code[pos++] = (uint8_t)src2->disp; 
        else {
            *(uint32_t*)(mash_code + pos) = src2->disp;
            pos += 4;
        }
    }
    
    if (src2->is_rip_rel) {
        *(uint32_t*)(mash_code + pos) = 0x0;
        pos += 4;
        src2->disp_offset = pos - 4;
    }
    
    return pos;
}

uint8_t encode_NDD_APX_reg_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, uint8_t src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t b){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t modrm = 0;
    int pos = 0;


    P0 |= EVEX_R((dest >> 3) & 1);
    P0 |= EVEX_X(0);
    P0 |= EVEX_B((src2 >> 3) & 1);
    P0 |= EVEX_ER((dest >> 4) & 1);
    P0 |= EVEX_B4((src2 >> 4) & 1);
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
    P1 |= EVEX_VVVV(src1);
    P1 |= EVEX_X4(0);
    P1 |= EVEX_PP(PP);

    P2 |= EVEX_Z(z);
    P2 |= EVEX_LL(LL); 
    P2 |= EVEX_BRODCAST(b);
    P2 |= EVEX_EV(!(src1 >= 16)); 
    P2 |= EVEX_A(aaa);

    modrm = emit_modrm(0b11, dest, src2);

    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    return pos;

}

uint8_t encode_NDD_APX_reg_reg_rm(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t src1, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t aaa, uint8_t z, uint8_t b){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t modrm = 0;
    int pos = 0;


    P0 |= EVEX_R((dest >> 3) & 1);
    P0 |= EVEX_X((mem->index >> 3) & 1);
    P0 |= EVEX_B((mem->base >> 3) & 1);
    P0 |= EVEX_ER((dest >> 4) & 1);
    P0 |= EVEX_B4((mem->base >> 4) & 1);
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
    P1 |= EVEX_VVVV(src1);
    P1 |= EVEX_X4((mem->index >> 4) & 1);
    P1 |= EVEX_PP(PP);

    P2 |= EVEX_Z(z);
    P2 |= EVEX_LL(LL);
    /* b=1 means that operation is NDD */ 
    P2 |= EVEX_BRODCAST(b);
    P2 |= EVEX_EV(!(src1 >= 16)); 
    P2 |= EVEX_A(aaa);

    Modrm_SIB out = gen_modrm_sib(mem, dest);

    if(out.has_seg) mash_code[pos++] = out.seg;
    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = out.modrm;
    if(out.have_sib) mash_code[pos++] = out.sib;

    if (mem->have_disp && !mem->is_rip_rel) {
        if (out.disp_sz == 1)
            mash_code[pos++] = (uint8_t)mem->disp; 
        else {
            *(uint32_t*)(mash_code + pos) = mem->disp;
            pos += 4;
        }
    }
    
    if (mem->is_rip_rel) {
        *(uint32_t*)(mash_code + pos) = 0x0;
        pos += 4;
        mem->disp_offset = pos - 4;
    }

    return pos;

}

uint8_t encode_CCMPcc_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t dfv, uint8_t src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t modrm = 0;
    int pos = 0;


    P0 |= EVEX_R((dest >> 3) & 1);
    P0 |= EVEX_X(0);
    P0 |= EVEX_B((src2 >> 3) & 1);
    P0 |= EVEX_ER((dest >> 4) & 1);
    P0 |= EVEX_B4((src2 >> 4) & 1);
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
#define EVEX_DFV(x) (((x) & 0b1111) << 3)
    P1 |= EVEX_DFV(dfv);
    P1 |= EVEX_X4(0);
    P1 |= EVEX_PP(PP);
    
    P2 |= EVEX_Z(z);
    P2 |= EVEX_LL(LL); 
    P2 |= EVEX_BRODCAST(b);
#define EVEX_SCC(x) (((x) & 0b1111))
    P2 |= EVEX_SCC(scc); 


    modrm = emit_modrm(0b11, dest, src2);

    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = modrm;
    return pos;

}

uint8_t encode_CCMPcc_reg_imm(uint8_t* mash_code, uint8_t group, uint8_t dest, uint8_t dfv, uint8_t sz, uint8_t scc, uint32_t imm, uint8_t imm_is_expr){
    uint8_t opcode;
    uint8_t pos = 0;

    if (sz == 8) opcode = 0x80;
    else if (!imm_is_expr && (int32_t)imm >= -128 && (int32_t)imm <= 127) opcode = 0x83;
    else opcode = 0x81;

    if(sz == 8 &&  !((int8_t)imm >= INT8_MIN && (int8_t)imm <= INT8_MAX))     return 0; 
    if(sz == 16 && !((int16_t)imm >= INT16_MIN && (int16_t) imm <= INT16_MAX)) return 0;
                
    pos = encode_CCMPcc_reg_reg(mash_code, opcode, 
        group,
        dfv,
        dest,
        EVEX_MAP_APX,
        0,
        sz == 16 ? EVEX_PP_66 : EVEX_PP_NONE , sz == 64, scc , EVEX_Z0, 0);

            
    if (opcode == 0x83)  mash_code[pos++] = (uint8_t)imm;
    else if (sz == 8) mash_code[pos++] = (uint8_t)imm;
    else if (sz == 16) {*(uint16_t *)(mash_code + pos) = (uint16_t)imm; pos += 2;}
    else {*(uint32_t *)(mash_code + pos) = imm; pos += 4;}
    return pos;
}

uint8_t encode_CTESTcc_reg_imm( uint8_t* mash_code, uint8_t group, uint8_t dest, uint8_t dfv, uint8_t sz, uint8_t scc, uint32_t imm, uint8_t imm_is_expr) {
    uint8_t opcode;
    uint8_t pos = 0;

    if (sz == 8) opcode = 0xF6;
    else opcode = 0xF7;

    if (sz == 8 && !imm_is_expr && !((int32_t)imm >= INT8_MIN && (int32_t)imm <= INT8_MAX)) return 0;
    if (sz == 16 &&!imm_is_expr && !((int32_t)imm >= INT16_MIN && (int32_t)imm <= INT16_MAX)) return 0;

    pos = encode_CTESTcc_reg_reg(
        mash_code,
        opcode,
        group,
        dfv,
        dest,
        EVEX_MAP_APX, 0, sz == 16 ? EVEX_PP_66 : EVEX_PP_NONE, sz == 64, scc, EVEX_Z0, 0);

    if (sz == 8) mash_code[pos++] = (uint8_t)imm;
    else if (sz == 16) {*(uint16_t *)(mash_code + pos) = (uint16_t)imm; pos += 2;} 
    else { *(uint32_t *)(mash_code + pos) = imm; pos += 4;}

    return pos;
}

uint8_t encode_CCMPcc_reg_rm(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t dfv, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t modrm = 0;
    int pos = 0;


    P0 |= EVEX_R((dest >> 3) & 1);
    P0 |= EVEX_X((mem->index >> 3) & 1);
    P0 |= EVEX_B((mem->base >> 3) & 1);
    P0 |= EVEX_ER((dest >> 4) & 1);
    P0 |= EVEX_B4((mem->base >> 4) & 1);
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
#define EVEX_DFV(x) (((x) & 0b1111) << 3)
    P1 |= EVEX_DFV(dfv);
    P1 |= EVEX_X4((mem->index >> 4) & 1);
    P1 |= EVEX_PP(PP);

    P2 |= EVEX_Z(z);
    P2 |= EVEX_LL(LL);
    P2 |= EVEX_BRODCAST(b);
    P2 |= EVEX_SCC(scc); 

    Modrm_SIB out = gen_modrm_sib(mem, dest);

    if(out.has_seg) mash_code[pos++] = out.seg;
    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = out.modrm;
    if(out.have_sib) mash_code[pos++] = out.sib;

    if (mem->have_disp && !mem->is_rip_rel) {
        if (out.disp_sz == 1)
            mash_code[pos++] = (uint8_t)mem->disp; 
        else {
            *(uint32_t*)(mash_code + pos) = mem->disp;
            pos += 4;
        }
    }
    
    if (mem->is_rip_rel) {
        *(uint32_t*)(mash_code + pos) = 0x0;
        pos += 4;
        mem->disp_offset = pos - 4;
    }

    return pos;

}

uint8_t encode_CCMPcc_mem_imm(uint8_t* mash_code, uint8_t group, uint8_t dfv, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b, uint64_t imm, uint8_t is_expr, uint8_t sz){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t opcode = 0;
    uint8_t modrm = 0;

    int pos = 0;

    if (sz == 8) opcode = 0x80;
    else if (!is_expr && (int32_t)imm >= -128 && (int32_t)imm <= 127) opcode = 0x83;
    else opcode = 0x81;

    if(sz == 8 &&  !((int8_t)imm >= INT8_MIN && (int8_t)imm <= INT8_MAX))     return 0; 
    if(sz == 16 && !((int16_t)imm >= INT16_MIN && (int16_t) imm <= INT16_MAX)) return 0;

    P0 |= EVEX_R(0);
    P0 |= EVEX_X((mem->index >> 3) & 1);
    P0 |= EVEX_B((mem->base >> 3) & 1);
    P0 |= EVEX_ER(0);
    P0 |= EVEX_B4((mem->base >> 4) & 1);
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
    P1 |= EVEX_DFV(dfv);
    P1 |= EVEX_X4((mem->index >> 4) & 1);
    P1 |= EVEX_PP(PP);

    P2 |= EVEX_Z(z);
    P2 |= EVEX_LL(LL);
    P2 |= EVEX_BRODCAST(b);
    P2 |= EVEX_SCC(scc); 

    Modrm_SIB out = gen_modrm_sib(mem, group);

    if(out.has_seg) mash_code[pos++] = out.seg;
    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = out.modrm;
    if(out.have_sib) mash_code[pos++] = out.sib;

    if (mem->have_disp && !mem->is_rip_rel) {
        if (out.disp_sz == 1)
            mash_code[pos++] = (uint8_t)mem->disp; 
        else {
            *(uint32_t*)(mash_code + pos) = mem->disp;
            pos += 4;
        }
    }
    
    if (mem->is_rip_rel) {
        *(uint32_t*)(mash_code + pos) = 0x0;
        pos += 4;
        mem->disp_offset = pos - 4;
    }
    
    if (opcode == 0x83)  mash_code[pos++] = (uint8_t)imm;
    else if (sz == 8) mash_code[pos++] = (uint8_t)imm;
    else if (sz == 16) {*(uint16_t *)(mash_code + pos) = (uint16_t)imm; pos += 2;}
    else {*(uint32_t *)(mash_code + pos) = imm; pos += 4;}

    return pos;
}


uint8_t encode_CTESTcc_mem_imm(uint8_t* mash_code, uint8_t group, uint8_t dfv, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b, uint64_t imm, uint8_t is_expr, uint8_t sz){
    uint8_t prefix = 0x62; // AmmAsm is imortal
    uint8_t P0 = 0;
    uint8_t P1 = 0;
    uint8_t P2 = 0;
    uint8_t opcode = 0;
    uint8_t modrm = 0;

    int pos = 0;

    if (sz == 8) opcode = 0xF6;
    else opcode = 0xF7;

    if(sz == 8 &&  !((int8_t)imm >= INT8_MIN && (int8_t)imm <= INT8_MAX))     return 0; 
    if(sz == 16 && !((int16_t)imm >= INT16_MIN && (int16_t) imm <= INT16_MAX)) return 0;

    P0 |= EVEX_R(0);
    P0 |= EVEX_X((mem->index >> 3) & 1);
    P0 |= EVEX_B((mem->base >> 3) & 1);
    P0 |= EVEX_ER(0);
    P0 |= EVEX_B4((mem->base >> 4) & 1);
    P0 |= EVEX_MMM(mmm);
    
    P1 |= EVEX_W(W);
    P1 |= EVEX_DFV(dfv);
    P1 |= EVEX_X4((mem->index >> 4) & 1);
    P1 |= EVEX_PP(PP);

    P2 |= EVEX_Z(z);
    P2 |= EVEX_LL(LL);
    P2 |= EVEX_BRODCAST(b);
    P2 |= EVEX_SCC(scc); 

    Modrm_SIB out = gen_modrm_sib(mem, group);

    if(out.has_seg) mash_code[pos++] = out.seg;
    mash_code[pos++] = prefix;
    mash_code[pos++] = P0;
    mash_code[pos++] = P1;
    mash_code[pos++] = P2;
    mash_code[pos++] = opcode;
    mash_code[pos++] = out.modrm;
    if(out.have_sib) mash_code[pos++] = out.sib;

    if (mem->have_disp && !mem->is_rip_rel) {
        if (out.disp_sz == 1)
            mash_code[pos++] = (uint8_t)mem->disp; 
        else {
            *(uint32_t*)(mash_code + pos) = mem->disp;
            pos += 4;
        }
    }
    
    if (mem->is_rip_rel) {
        *(uint32_t*)(mash_code + pos) = 0x0;
        pos += 4;
        mem->disp_offset = pos - 4;
    }
    
    if (opcode == 0x83)  mash_code[pos++] = (uint8_t)imm;
    else if (sz == 8) mash_code[pos++] = (uint8_t)imm;
    else if (sz == 16) {*(uint16_t *)(mash_code + pos) = (uint16_t)imm; pos += 2;}
    else {*(uint32_t *)(mash_code + pos) = imm; pos += 4;}

    return pos;
}

uint8_t encode_CTESTcc_reg_reg(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t dfv, uint8_t src2, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b){
    return encode_CCMPcc_reg_reg(mash_code,  opcode,  dest,  dfv,  src2,  mmm,  LL,  PP,  W,  scc,  z,  b);
}

uint8_t encode_CTESTcc_reg_rm(uint8_t* mash_code, uint8_t opcode, uint8_t dest, uint8_t dfv, AddrExpr *mem, uint8_t mmm, uint8_t LL, uint8_t PP, uint8_t W, uint8_t scc, uint8_t z, uint8_t b){
    return encode_CCMPcc_reg_rm(mash_code,  opcode,  dest,  dfv, mem,  mmm,  LL,  PP,  W,  scc,  z,  b);
}