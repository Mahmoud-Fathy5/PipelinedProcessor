# Milestone 3 Test 1: Branches (JZ, JN, JC, JMP), D5 Tested-Flag Clear Only,
# ALU->Branch 0-Stall Flag Visibility, C2 Early Decode JMP, & C3 EX2 Override
# Covers:
#   - Non-zero reset vector .org 0 -> start (0x020)
#   - JZ, JN, JC NOT taken (0-cycle penalty) & CCR preservation when not taken
#   - JZ, JN, JC TAKEN (3-cycle flush)
#   - D5 tested-flag clear only (JZ clears Z preserving N/C; JN clears N preserving Z/C;
#     JC clears C preserving Z/N)
#   - ALU/SETC -> JZ/JN/JC 0-stall flag visibility (ADD/SUB/AND/IADD/SETC immediately before branch)
#   - C2 early Decode JMP (forward & backward loop)
#   - C3 EX2 ConditionalJump overriding wrong-path JMP, CALL, HLT, OUT, ADD, SETC, STD

.org 0
    .word start

.org 0x0020
start:
    # ------------------------------------------------------------------
    # 1. Not-taken branches (0-cycle penalty) & CCR preservation
    # ------------------------------------------------------------------
    LDM  R1, 0x00000005         # R1 = 5
    LDM  R2, 0x00000003         # R2 = 3
    ADD  R3, R1, R2             # R3 = 8, CCR = 000 (C=0, N=0, Z=0)
    JZ   fail_halt              # NOT taken (Z=0)
    JN   fail_halt              # NOT taken (N=0)
    JC   fail_halt              # NOT taken (C=0)
    INC  R3                     # R3 = 9 (immediate sequential execution, CCR = 000)
    OUT  R3                     # OUT = 0x00000009

    SETC                        # CCR = 100 (C=1, N=0, Z=0)
    JZ   fail_halt              # NOT taken, C=1 preserved -> CCR = 100
    JN   fail_halt              # NOT taken, C=1 preserved -> CCR = 100
    SUB  R0, R1, R1             # R0 = 0, CCR = 101 (C=1, N=0, Z=1)
    JN   fail_halt              # NOT taken, CCR stays 101
    LDM  R4, -1                 # R4 = 0xFFFFFFFF, CCR stays 101
    IADD R0, R4, 0              # R0 = 0xFFFFFFFF, CCR = 010 (C=0, N=1, Z=0)
    JZ   fail_halt              # NOT taken, CCR stays 010
    JC   fail_halt              # NOT taken, CCR stays 010
    OUT  R4                     # OUT = 0xFFFFFFFF

    # ------------------------------------------------------------------
    # 2. Taken branches: 0-stall flag visibility, D5 clear-only, C3 overrides
    # ------------------------------------------------------------------
    # 2a. SUB -> immediate JZ (Z=1, C=1 -> JZ clears Z only, preserves C=1)
    #     Wrong-path JMP & OUT right behind JZ must be overridden by C3
    SUB  R5, R1, R1             # R5 = 0, CCR = 101 (C=1, N=0, Z=1)
    JZ   jz_ok_1                # 0-stall flag visibility! Taken -> CCR = 100
    JMP  fail_halt              # wrong-path JMP (C3 overrides ID jump!)
    OUT  R4                     # wrong-path OUT (must not execute)
jz_ok_1:
    JC   jc_after_jz            # proves C=1 preserved across JZ! Clears C -> CCR = 000
    CALL fail_sub               # wrong-path CALL (C3 overrides ID call & no stack push!)
    HLT                         # wrong-path HLT (must not halt)
jc_after_jz:

    # 2b. IADD -> immediate JN (N=1, C=1 -> JN clears N only, preserves C=1)
    #     Wrong-path HLT, OUT, ADD right behind JN must be squashed
    LDM  R6, 0x80000001
    IADD R0, R6, -1             # R0 = 0x80000000, CCR = 110 (C=1, N=1, Z=0)
    JN   jn_ok_1                # 0-stall flag visibility! Taken -> CCR = 100
    HLT                         # wrong-path HLT
    OUT  R4                     # wrong-path OUT
    ADD  R5, R1, R2             # wrong-path ADD (R5 must stay 0)
jn_ok_1:
    JC   jc_after_jn            # proves C=1 preserved across JN! Clears C -> CCR = 000
    SETC                        # wrong-path SETC (CCR must stay 000)
    OUT  R6                     # wrong-path OUT
jc_after_jn:

    # 2c. AND -> immediate JC (N=1, C=1 -> JC clears C only, preserves N=1)
    #     Wrong-path STD right behind JC must not write memory
    LDM  R6, 0xFFFFFFFF
    LDM  R7, 0x80000000
    SETC                        # CCR = 100
    AND  R0, R6, R7             # R0 = 0x80000000, CCR = 110 (C=1 preserved, N=1, Z=0)
    JC   jc_pres_n              # Taken! Clears C=0, preserves N=1 -> CCR = 010
    STD  R6, 0(R5)              # wrong-path STD (must not write M[0])
    HLT                         # wrong-path HLT
jc_pres_n:
    JN   jn_after_jc            # proves N=1 preserved across JC! Clears N -> CCR = 000
    ADD  R1, R1, R1             # wrong-path ADD (R1 must stay 5)
    OUT  R6                     # wrong-path OUT
jn_after_jc:

    # 2d. SUB -> immediate JC (Z=1, C=1 -> JC clears C only, preserves Z=1)
    #     and SETC -> immediate JC (0-stall SETC visibility)
    SUB  R0, R1, R1             # R0 = 0, CCR = 101 (C=1, N=0, Z=1)
    JC   jc_pres_z              # Taken! Clears C=0, preserves Z=1 -> CCR = 001
    OUT  R6                     # wrong-path OUT
    HLT
jc_pres_z:
    JZ   jz_after_jc            # proves Z=1 preserved across JC! Clears Z -> CCR = 000
    SETC                        # wrong-path SETC
    OUT  R6
jz_after_jc:
    SETC                        # CCR = 100
    JC   jc_from_setc           # 0-stall SETC -> JC! Clears C -> CCR = 000
    JMP  fail_halt
jc_from_setc:

    # 2e. ADD (with carry) -> immediate JC
    LDM  R6, 0xFFFFFFFF
    LDM  R7, 0x00000001
    ADD  R0, R6, R7             # R0 = 0, CCR = 101 (C=1, N=0, Z=1)
    JC   jc_from_add            # 0-stall ADD -> JC! Clears C, preserves Z=1 -> CCR = 001
    JMP  fail_halt
jc_from_add:
    JZ   jz_clear_last          # Clears Z -> CCR = 000
    JMP  fail_halt
jz_clear_last:

    # ------------------------------------------------------------------
    # 3. C2 Early Decode JMP (backward loop + forward jump)
    # ------------------------------------------------------------------
    LDM  R3, 0x00000000         # counter = 0
    LDM  R4, 0x00000003         # limit = 3
loop_top:
    INC  R3                     # R3 = 1, 2, 3
    CMP  R3, R4                 # Z=1 when R3 == 3
    JZ   loop_done
    JMP  loop_top               # C2 early Decode JMP
    HLT                         # wrong-path behind JMP (F2_Flush squashes)
loop_done:
    OUT  R3                     # OUT = 0x00000003
    JMP  final_out
    HLT                         # wrong-path behind JMP
    OUT  R6

fail_sub:
    LDM  R7, 0xDEADFA11
    OUT  R7
    RET

fail_halt:
    LDM  R7, 0xDEADFA10
    OUT  R7
    HLT

final_out:
    OUT  R1                     # R1 = 5 (unchanged by wrong-path ADD)
    OUT  R3                     # R3 = 3
    OUT  R5                     # R5 = 0 (unchanged by wrong-path ADD)
    HLT
