# Milestone 3 Test 3: INT 0/1, Async HWINT, RTI & C5 Corner Cases
# Covers:
#   - Vector table at .org 0: M[0]=start, M[1]=hwint_isr, M[2]=int0_isr, M[3]=int1_isr
#   - INT 0 -> M[2], pushes {CCR[2:0], 17'b0, PC+1}; does NOT clear CCR on entry; RTI restores PC & CCR
#   - INT 1 -> M[3] during MemoryOP collision (S1 + Retry_INT); RTI restores PC & CCR
#   - Async HWINT (intr -> M[1], pushes {CCR[2:0], 17'b0, PC}):
#       1) Normal HWINT during ALU sequence
#       2) C5 HWINT during 2-word LDM (Word 2 in F2 -> Imm32 blocks until clean boundary)
#       3) C5 HWINT during MemoryOP collision (F2_invalid=1 -> waits cleanly)
#       4) C5 HWINT right behind taken EX2 JC (flushed before MEM, auto-retries at target)
#       5) C5 HWINT during RET drain (squashed at Mux[Z-82], auto-retries after RET)
#       6) C5 HWINT while HLT is halted (must NOT wake CPU until reset)

.org 0
    .word start                 # M[0]: Reset vector
    .word hwint_isr             # M[1]: HWINT vector
    .word int0_isr              # M[2]: INT 0 vector
    .word int1_isr              # M[3]: INT 1 vector

.org 0x0020
start:
    LDM  R1, 0x00000010         # R1 = 0x10
    LDM  R2, 0x00000020         # R2 = 0x20
    LDM  R3, 0x80000001
    LDM  R4, 0x00000300         # scratch RAM base
    LDM  R7, 0x00000000         # HWINT counter

    # ------------------------------------------------------------------
    # 1. INT 0: CCR = 110 (C=1, N=1, Z=0), entry preserves CCR, ISR clobbers, RTI restores
    # ------------------------------------------------------------------
    IADD R0, R3, -1             # R0 = 0x80000000, CCR = 110
    INT  0                      # pushes {110, 0, PC+1}, jumps to M[2] = int0_isr
    JN   int0_n_ok              # proves N=1 restored by RTI! Clears N -> CCR = 100
    JMP  fail_trap
int0_n_ok:
    JC   int0_c_ok              # proves C=1 restored by RTI! Clears C -> CCR = 000
    JMP  fail_trap
int0_c_ok:

    # ------------------------------------------------------------------
    # 2. INT 1 with MemoryOP collision (STD in MEM when INT 1 is in F2 -> Retry_INT)
    #    CCR = 101 (C=1, N=0, Z=1), ISR clobbers, RTI restores
    # ------------------------------------------------------------------
    SUB  R0, R1, R1             # R0 = 0, CCR = 101
    STD  R1, 0(R4)              # 2-word STD (MEM stage 3 cycles after Decode)
    NOP
    NOP
    INT  1                      # lands in F2 while STD is in MEM -> Retry_INT!
    JZ   int1_z_ok              # proves Z=1 restored by RTI! Clears Z -> CCR = 100
    JMP  fail_trap
int1_z_ok:
    JC   int1_c_ok              # proves C=1 restored by RTI! Clears C -> CCR = 000
    JMP  fail_trap
int1_c_ok:

    # ------------------------------------------------------------------
    # 3. Normal HWINT during ALU sequence (TB asserts intr while in hw_alu_seq)
    # ------------------------------------------------------------------
    LDM  R6, 0xFFFFFFFF
hw_alu_seq:
    INC  R1                     # R1 = 0x12
    ADD  R0, R3, R6             # 0x80000001 + 0xFFFFFFFF = 0x80000000 -> CCR = 110 (C=1, N=1, Z=0)
    MOV  R0, R0                 # preserves CCR = 110 (HWINT interrupts here -> hwint_isr wipes CCR!)
    MOV  R0, R0                 # if RTI failed to restore CCR=110, JN/JC below will fail!
    JN   hw_alu_n_ok            # proves N=1 survived HWINT/RTI
    JMP  fail_trap
hw_alu_n_ok:
    JC   hw_alu_c_ok            # proves C=1 survived HWINT/RTI -> CCR = 000
    JMP  fail_trap
hw_alu_c_ok:

    # ------------------------------------------------------------------
    # 4. C5: HWINT arriving during 2-word LDM (Word 2 in F2 -> Imm32 blocks)
    # ------------------------------------------------------------------
    SETC                        # CCR = 100
hw_2word_test:
    LDM  R5, 0xABCD1234         # TB sets pending_q=1 on Word-2 cycle!
    MOV  R5, R5                 # HWINT injects here, preserves CCR=100!
    JC   hw_2w_c_ok             # proves C=1 survived HWINT/RTI -> CCR = 000
    JMP  fail_trap
hw_2w_c_ok:
    INC  R5                     # R5 = 0xABCD1235

    # ------------------------------------------------------------------
    # 5. C5: HWINT arriving during MemoryOP collision (F2_invalid=1)
    # ------------------------------------------------------------------
    SETC                        # CCR = 100
hw_memop_test:
    PUSH R5                     # M[0xFFF] = 0xABCD1235, SP = 0xFFE (F2_invalid 1 cycle later)
    NOP
    NOP
    NOP                         # HWINT3 injects cleanly here after f2_invalid=1
    NOP
    POP  R6                     # R6 = 0xABCD1235, SP = 0xFFF
    JC   hw_mem_c_ok            # proves C=1 survived
    JMP  fail_trap
hw_mem_c_ok:

    # ------------------------------------------------------------------
    # 6. C5: HWINT arriving right behind taken EX2 conditional branch
    # ------------------------------------------------------------------
    SETC                        # CCR = 100
hw_branch_test:
    JC   hw_br_target           # taken! TB injects HWINT into slot +2 while JC in EX1
    INC  R1                     # wrong-path +2 (replaced by HWINT, then flushed by EX2 JC)
    INC  R1                     # wrong-path +3
hw_br_target:
    INC  R5                     # HWINT auto-retries here! R5 = 0xABCD1236
    NOP

    # ------------------------------------------------------------------
    # 7. C5: HWINT arriving during RET drain (squashed at Mux[Z-82], retries at return PC)
    # ------------------------------------------------------------------
    CALL hw_ret_sub
hw_after_ret:
    INC  R5                     # HWINT auto-retries here! R5 = 0xABCD1237
    NOP

    # ------------------------------------------------------------------
    # 7b. Regression: taken EX2 JC while PUSH causes f2_invalid=1 & wrong-path LDM (op4=1) in IF/ID
    # ------------------------------------------------------------------
    SETC                        # CCR = 100
    PUSH R5
    NOP
    JC   c3_w8_ok
    LDM  R1, 0xBAD00001         # wrong-path op4=1 -> W8_IMM32=1 during JC EX2! Must be flushed!
c3_w8_ok:
    POP  R6                     # clean stack, SP = 0xFFF

    # ------------------------------------------------------------------
    # 8. Final outputs & HLT (TB then pulses intr while halted -> must NOT wake!)
    # ------------------------------------------------------------------
    OUT  R1                     # 0x00000012
    OUT  R2                     # 0x0000002A
    OUT  R5                     # 0xABCD1237
    OUT  R7                     # 0x00000005 (5 HWINTs)
final_hlt:
    HLT

hw_ret_sub:
    NOP
    RET
    NOP
    NOP
    NOP
    NOP

# ------------------------------------------------------------------
# ISRs (M[1] = hwint_isr, M[2] = int0_isr, M[3] = int1_isr)
# ------------------------------------------------------------------
.org 0x0100
hwint_isr:
    PUSH R6                     # save R6
    SETC                        # clobber flags: C=1
    LDM  R6, 0x00000001
    SUB  R6, R6, R6             # Z=1, N=0, C=1
    LDM  R6, 0x00000005
    SHL  R6, 0                  # Z=0, N=0, C=0 -> CCR = 000
    INC  R7                     # increment HWINT count (also updates flags)
    OUT  R7                     # output current HWINT count
    POP  R6                     # restore R6
    RTI                         # restores PC & CCR[2:0]
    HLT                         # wrong-path behind RTI (C4 must flush)
    OUT  R6
    JMP  fail_trap

.org 0x0140
int0_isr:
    NOP                         # entry cycle: CCR must still be 110!
    PUSH R6
    LDM  R6, 0x00000000
    SHL  R6, 0                  # clobbers CCR to 001 (Z=1, N=0, C=0)
    IADD R1, R1, 1              # R1 += 1 -> 0x11, CCR = 000
    POP  R6
    RTI
    HLT                         # wrong-path behind RTI
    OUT  R6
    JMP  fail_trap

.org 0x0180
int1_isr:
    NOP                         # entry cycle: CCR must still be 101!
    PUSH R6
    LDM  R6, -1
    IADD R6, R6, 0              # clobbers CCR to 010 (Z=0, N=1, C=0)
    IADD R2, R2, 10             # R2 += 10 -> 0x2A, CCR = 000
    POP  R6
    RTI
    HLT                         # wrong-path behind RTI
    OUT  R6
    JMP  fail_trap

fail_trap:
    LDM  R7, 0xDEADFA11
    OUT  R7
    HLT
