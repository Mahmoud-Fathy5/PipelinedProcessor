# Adversarial Torture Test 1: SWAP Corner Cases
# Covers:
#   1A: LDD R1, 0(R2) -> SWAP R1, R3 (Load-Use on SWAP's B)
#   1B: LDD R1, 1(R2) -> SWAP R3, R1 (Load-Use on MOVS's B)
#   1C: POP R1        -> SWAP R3, R1 (2-cycle Load-Use on MOVS's B)
#   1D: STD/PUSH in MEM (f2_invalid=1) when SWAP is in IF/ID (NOT IS_SWP? preserves MOVS)
#   1E: SWAP R1, R1 (self-swap)
#   1F: ADD R2, R3, R4 -> SWAP R1, R2 (MOVS forwards from EX2/MEM while masking EX1/EX2)
#   1G: SWAP behind taken JZ and JC (must NOT emit MOVS or mutate registers)

.org 0
    .word start

.org 0x0020
start:
    # Seed data memory at 0x200..0x202
    LDM  R2, 0x00000200
    LDM  R1, 0xCAFE0001
    STD  R1, 0(R2)
    LDM  R1, 0xCAFE0002
    STD  R1, 1(R2)
    LDM  R1, 0xCAFE0003
    PUSH R1                     # push 0xCAFE0003 for Test 1C

    # 1A: LDD R1, 0(R2) -> SWAP R1, R3
    LDM  R1, 0x00000000
    LDM  R3, 0xBEEF0003
    LDD  R1, 0(R2)              # loads 0xCAFE0001
    SWAP R1, R3                 # R1 <= 0xBEEF0003, R3 <= 0xCAFE0001
    OUT  R1                     # OUT 1: 0xBEEF0003
    OUT  R3                     # OUT 2: 0xCAFE0001

    # 1B: LDD R1, 1(R2) -> SWAP R3, R1 (Load-Use on MOVS!)
    LDM  R1, 0x00000000
    LDM  R3, 0xBEEF0004
    LDD  R1, 1(R2)              # loads 0xCAFE0002
    SWAP R3, R1                 # R1 <= 0xBEEF0004, R3 <= 0xCAFE0002
    OUT  R1                     # OUT 3: 0xBEEF0004
    OUT  R3                     # OUT 4: 0xCAFE0002

    # 1C: POP R1 -> SWAP R3, R1 (2-cycle Load-Use on MOVS!)
    LDM  R1, 0x00000000
    LDM  R3, 0xBEEF0005
    POP  R1                     # loads 0xCAFE0003 from stack
    SWAP R3, R1                 # R1 <= 0xBEEF0005, R3 <= 0xCAFE0003
    OUT  R1                     # OUT 5: 0xBEEF0005
    OUT  R3                     # OUT 6: 0xCAFE0003

    # 1D: STD & PUSH causing f2_invalid=1 right when SWAP is in IF/ID
    LDM  R1, 0x11111111
    LDM  R2, 0x22222222
    LDM  R4, 0x33333333
    LDM  R5, 0x00000200
    STD  R4, 2(R5)              # MEM at T+3, MEM/WB (f2_invalid=1) at T+4
    NOP                         # in IF/ID at T+2, F2 has SWAP at T+3 -> SWAP in IF/ID at T+4
    SWAP R1, R2                 # R1 <= 0x22222222, R2 <= 0x11111111
    OUT  R1                     # OUT 7: 0x22222222
    OUT  R2                     # OUT 8: 0x11111111

    PUSH R4
    NOP
    NOP                         # 2 NOPs after 1-word PUSH -> PUSH in MEM/WB (f2_invalid=1) when SWAP in IF/ID
    SWAP R1, R2                 # swap back: R1 <= 0x11111111, R2 <= 0x22222222
    POP  R4                     # restore SP
    OUT  R1                     # OUT 9: 0x11111111
    OUT  R2                     # OUT 10: 0x22222222

    # 1E: Self-swap SWAP R1, R1
    LDM  R1, 0x12345678
    SWAP R1, R1
    OUT  R1                     # OUT 11: 0x12345678

    # 1F: ADD R2, R3, R4 -> SWAP R1, R2 (MOVS forwards from EX2/MEM, masks EX1/EX2)
    LDM  R1, 0xAAAA0001
    LDM  R3, 0x00001000
    LDM  R4, 0x00000234
    ADD  R2, R3, R4             # R2 = 0x00001234
    SWAP R1, R2                 # R1 <= 0x00001234, R2 <= 0xAAAA0001
    OUT  R1                     # OUT 12: 0x00001234
    OUT  R2                     # OUT 13: 0xAAAA0001

    # 1G: SWAP behind taken JZ and JC
    LDM  R6, 0x66666666
    LDM  R7, 0x77777777
    SUB  R0, R6, R6             # Z = 1
    JZ   skip_jz
    SWAP R6, R7                 # wrong path!
    OUT  R6                     # wrong path!
skip_jz:
    SETC                        # C = 1
    JC   skip_jc
    SWAP R6, R7                 # wrong path!
    OUT  R7                     # wrong path!
skip_jc:
    OUT  R6                     # OUT 14: 0x66666666
    OUT  R7                     # OUT 15: 0x77777777
    # 1C-2: POP R1 -> NOP -> SWAP R3, R1 (1-cycle gap Load-Use on MOVS!)
    LDM  R1, 0xCAFE0004
    PUSH R1
    LDM  R1, 0x00000000
    LDM  R3, 0xBEEF0006
    POP  R1
    NOP
    SWAP R3, R1                 # R1 <= 0xBEEF0006, R3 <= 0xCAFE0004
    OUT  R1                     # OUT 16: 0xBEEF0006
    OUT  R3                     # OUT 17: 0xCAFE0004

    # 1H: POP R1 -> taken JZ -> wrong-path SWAP R3, R1 (stall_id=1 on exact cond_jump_taken=1 cycle!)
    LDM  R1, 0xCAFE0005
    PUSH R1
    LDM  R1, 0x00000000
    LDM  R3, 0xBEEF0007
    SUB  R0, R1, R1             # Z = 1
    POP  R1                     # in EX2/MEM when JZ in EX1/EX2 and SWAP in IF/ID!
    JZ   skip_lu_swp
    SWAP R3, R1                 # wrong-path SWAP stalling on R1 at exact branch-taken cycle!
skip_lu_swp:
    OUT  R1                     # OUT 18: 0xCAFE0005 (from POP, not swapped!)
    OUT  R3                     # OUT 19: 0xBEEF0007 (not swapped!)
    HLT
