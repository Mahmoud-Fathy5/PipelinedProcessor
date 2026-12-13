# Milestone 3 Test 2: CALL / RET & C4 Pipeline Drain
# Covers:
#   - Non-zero reset vector .org 0 -> start (0x020)
#   - CALL pushes zero-extended PC+2 ([31:12]=0) onto stack, SP -= 1
#   - RET drains via HDU RET/RTI_in_pipe (C4), SP += 1, PC <= M[SP][11:0]
#   - CALL into 1-word callee (ADD) & 2-word callee (LDM -> S1 + W8_IMM32)
#   - Nested CALL -> CALL -> RET -> RET with register arguments & PUSH/POP
#   - Wrong-path instructions (HLT, OUT, ADD, JMP) immediately after RET squashed by C4
#   - CCR preserved across CALL and RET

.org 0
    .word start

.org 0x0020
start:
    SETC                        # CCR = 100 (must stay 100 across CALL/RET)
    LDM  R1, 0x0000000A         # arg1 = 10
    LDM  R2, 0x00000014         # arg2 = 20
    LDM  R4, 0xAAAAAAAA         # sentinel in R4 (saved/restored by outer_fn)
    LDM  R5, 0xBBBBBBBB         # sentinel in R5 (saved/restored by inner_fn)
    LDM  R7, 0xDEAD9999         # trap sentinel for wrong-path OUT

    # 1. Simple CALL to 1-word callee (leaf_add)
    CALL leaf_add               # returns R0 = R1 + R2 = 30 (modifies CCR to 000!)
    OUT  R0                     # OUT = 0x0000001E (30)

    # 2. CALL to 2-word callee (first instr is LDM -> exercises S1/W8_IMM32)
    SETC                        # CCR = 100
    CALL two_word_callee        # returns R3 = 0x12345678, CCR stays 100!
    OUT  R3                     # OUT = 0x12345678

    # 3. Nested CALL -> CALL -> RET -> RET with PUSH/POP & stack args
    LDM  R6, 0x00000007         # stack arg = 7
    PUSH R6                     # M[0xFFF] = 7, SP = 0xFFE
    CALL outer_fn               # R0 = (R1 + R2) + (R1 + R2 + stack_arg + 100) = 30 + 137 = 167 (0xA7)
    POP  R6                     # clean up stack arg (R6 = 7, SP = 0xFFF)

    OUT  R0                     # OUT = 0x000000A7 (167)
    OUT  R4                     # OUT = 0xAAAAAAAA (preserved by outer_fn)
    OUT  R5                     # OUT = 0xBBBBBBBB (preserved by inner_fn)
    OUT  R6                     # OUT = 0x00000007
    HLT

# 1-word first instruction callee
leaf_add:
    ADD  R0, R1, R2             # R0 = 30, CCR = 000
    RET
    HLT                         # wrong-path behind RET (C4 must flush)
    OUT  R7                     # wrong-path behind RET
    ADD  R4, R4, R4             # wrong-path behind RET
    JMP  bad_trap               # wrong-path behind RET

# 1-word NOP then 2-word LDM (exercises S1 + W8_IMM32 on CALL entry!)
two_word_callee:
    NOP
    LDM  R3, 0x12345678         # 2-word instruction, CCR preserved (100)
    RET
    HLT                         # wrong-path behind RET
    OUT  R7
    JMP  bad_trap

# Outer subroutine: saves R4, computes R4=R1+R2, passes (R4, R6) to inner_fn, adds R4, restores R4
outer_fn:
    PUSH R4                     # save caller R4
    ADD  R4, R1, R2             # R4 = 30
    MOV  R4, R1                 # arg1 (R1) <= R4 = 30
    MOV  R6, R2                 # arg2 (R2) <= R6 = 7
    CALL inner_fn               # returns R0 = 137
    ADD  R0, R0, R4             # R0 = 137 + 30 = 167
    POP  R4                     # restore caller R4 (0xAAAAAAAA)
    RET
    HLT                         # wrong-path behind outer RET
    OUT  R7
    ADD  R5, R5, R5
    JMP  bad_trap

# Inner subroutine: saves R5, uses R5 = 100, computes R0 = R1 + R2 + R5, restores R5
inner_fn:
    PUSH R5                     # save caller R5
    LDM  R5, 0x00000064         # R5 = 100
    ADD  R0, R1, R2             # R0 = 30 + 7 = 37
    ADD  R0, R0, R5             # R0 = 137
    POP  R5                     # restore caller R5 (0xBBBBBBBB)
    RET
    HLT                         # wrong-path behind inner RET
    OUT  R7
    ADD  R4, R4, R4
    JMP  bad_trap

bad_trap:
    LDM  R7, 0xDEADFA11
    OUT  R7
    HLT
