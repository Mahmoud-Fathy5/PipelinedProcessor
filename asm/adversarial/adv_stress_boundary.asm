# Adversarial Torture Test 4: Stress, Boundary Values, & Reset Target
# Covers:
#   - R0 across ALL ops (LDM, IADD, ADD, SUB, AND, NOT, INC, SHL, SHR, MOV, SWAP, LDD, STD, PUSH, POP, IN, OUT, CMP)
#   - SHL/SHR by 0 and 31 (incl. SETC -> SHL R1, 0 clears C!)
#   - ADD/INC overflow (0xFFFFFFFF + 1 -> 0, Z=1, N=0, C=1)
#   - SUB/CMP underflow (0 - 1 -> 0xFFFFFFFF, Z=0, N=1, C=0)
#   - NOT 0x00000000 -> 0xFFFFFFFF (Z=0, N=1), NOT 0xFFFFFFFF -> 0 (Z=1, N=0)
#   - 10-deep dependent ADD forwarding chain
#   - Rapid PUSH/POP alternation
#   - SP boundary wrap (0xFFF <-> 0x000)
#   - STD targeting M[0] right when TB asserts 1-cycle and sub-cycle (4 ns) rst='0'

.org 0
    .word start                 # M[0] = 0x0020 (must NEVER be overwritten by aborted STD!)

.org 0x0020
start:
    # 1. R0 as normal GPR across ALL ops
    IN   R0                     # IN.PORT = 0x0000000A
    OUT  R0                     # OUT 1: 0x0000000A
    INC  R0                     # R0 = 0xB
    NOT  R0                     # R0 = 0xFFFFFFF4
    OUT  R0                     # OUT 2: 0xFFFFFFF4
    LDM  R0, 0x00000010         # R0 = 0x10
    IADD R0, R0, 0x00000020     # R0 = 0x30
    SHL  R0, 2                  # R0 = 0xC0
    SHR  R0, 4                  # R0 = 0x0C
    LDM  R1, 0x00000004
    ADD  R0, R0, R1             # R0 = 0x10
    SUB  R0, R0, R1             # R0 = 0x0C
    LDM  R2, 0x0000000A
    AND  R0, R0, R2             # R0 = 0x08
    OUT  R0                     # OUT 3: 0x00000008
    PUSH R0
    LDM  R0, 0x00000000
    POP  R0                     # R0 = 0x08
    LDM  R3, 0x00000300
    STD  R0, 0(R3)
    LDM  R0, 0x00000000
    LDD  R0, 0(R3)              # R0 = 0x08
    MOV  R0, R4                 # R4 = 0x08
    LDM  R5, 0x00000099
    SWAP R0, R5                 # R0 = 0x99, R5 = 0x08
    OUT  R0                     # OUT 4: 0x00000099
    OUT  R5                     # OUT 5: 0x00000008
    CMP  R0, R5                 # 0x99 - 0x08 -> Z=0, N=0, C=1
    JC   cmp_ok
    JMP  fail_halt
cmp_ok:

    # 2. SHL/SHR by 0 and 31 + SETC->SHL 0 clears C
    SETC
    LDM  R1, 0x80000001
    SHL  R1, 0                  # R1=0x80000001, C=0!
    JC   fail_halt              # C must be 0!
    OUT  R1                     # OUT 6: 0x80000001
    SHL  R1, 31                 # R1=0x80000000, C=0, N=1
    JN   shl31_n_ok
    JMP  fail_halt
shl31_n_ok:
    OUT  R1                     # OUT 7: 0x80000000
    SHR  R1, 0                  # R1=0x80000000
    OUT  R1                     # OUT 8: 0x80000000
    SHR  R1, 31                 # R1=0x00000001
    OUT  R1                     # OUT 9: 0x00000001

    # 3. ADD/INC overflow & SUB/CMP underflow & NOT boundaries
    LDM  R1, 0xFFFFFFFF
    INC  R1                     # R1=0, Z=1, N=0, C=1
    JZ   inc_z_ok
    JMP  fail_halt
inc_z_ok:
    JC   inc_c_ok
    JMP  fail_halt
inc_c_ok:
    OUT  R1                     # OUT 10: 0x00000000

    LDM  R2, 0x00000001
    SUB  R3, R1, R2             # 0 - 1 = 0xFFFFFFFF, Z=0, N=1, C=0
    JC   fail_halt
    JN   sub_n_ok
    JMP  fail_halt
sub_n_ok:
    OUT  R3                     # OUT 11: 0xFFFFFFFF

    NOT  R1                     # ~0 = 0xFFFFFFFF, Z=0, N=1
    JN   not0_ok
    JMP  fail_halt
not0_ok:
    OUT  R1                     # OUT 12: 0xFFFFFFFF
    NOT  R1                     # ~0xFFFFFFFF = 0, Z=1, N=0
    JZ   notf_ok
    JMP  fail_halt
notf_ok:
    OUT  R1                     # OUT 13: 0x00000000

    # 4. 10-deep dependent ADD forwarding chain (R1 starts at 1, R2=1)
    LDM  R1, 0x00000001
    LDM  R2, 0x00000001
    ADD  R1, R1, R2             # 2
    ADD  R1, R1, R2             # 3
    ADD  R1, R1, R2             # 4
    ADD  R1, R1, R2             # 5
    ADD  R1, R1, R2             # 6
    ADD  R1, R1, R2             # 7
    ADD  R1, R1, R2             # 8
    ADD  R1, R1, R2             # 9
    ADD  R1, R1, R2             # 10
    ADD  R1, R1, R2             # 11
    OUT  R1                     # OUT 14: 0x0000000B (11)

    # 5. Rapid PUSH/POP alternation
    LDM  R1, 0x10101010
    PUSH R1
    POP  R2
    INC  R2
    PUSH R2
    POP  R3
    INC  R3
    PUSH R3
    POP  R4
    OUT  R4                     # OUT 15: 0x10101012

    # 6. SP boundary wrap (0xFFF -> POP -> 0x000 -> PUSH -> 0xFFF)
    # Write sentinel to M[0x000]? No, M[0] holds reset vector 0x0020!
    # So POP at SP=0xFFF reads M[0x000] (= 0x0020) and sets SP=0x000!
    # Wait: don't PUSH over M[0] unless we restore it or test wrap at SP=0x000->0xFFF with NOP/safe!
    # Actually PUSH at SP=0x000 writes M[0]! If we push 0x00000020, M[0] stays 0x0020 AND SP wraps 0x000->0xFFF!
    POP  R6                     # SP=0xFFF -> addr=0x000, SP<=0x000, R6<=M[0]=0x0020
    OUT  R6                     # OUT 16: 0x00000020
    PUSH R6                     # SP=0x000 -> addr=0x000 (writes 0x0020 back to M[0]), SP<=0xFFF!

    # 7. Reset-abort trap: STD R7, 0(R0) with R7=0xBAD00000, R0=0
    #    TB asserts rst='0' (1-cycle and 4ns sub-cycle) right when this STD reaches EX2/MEM!
    LDM  R0, 0x00000000
    LDM  R7, 0xBAD00000
abort_std_target:
    STD  R7, 0(R0)
    NOP
    NOP
    HLT

fail_halt:
    LDM  R7, 0xBADBAD02
    OUT  R7
    HLT
