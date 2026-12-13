# Adversarial Torture Test 3: Interrupt Havoc
# Covers:
#   1) HWINT during Word 2 of LDM
#   2) HWINT during STD / LDD (MemoryOP collision -> f2_invalid=1)
#   3) HWINT behind taken JZ (flushed before MEM -> auto-retries)
#   4) HWINT during RET and RTI drain (squashed at Mux[Z-82] -> auto-retries)
#   5) HWINT during SWAP (MOV / MOVS boundary -> must NOT corrupt SWAP!)
#   6) Back-to-back HWINT (intr='1' asserted on exact EX2/MEM.HWINT commit cycle)
#   7) Nested CALL -> INT 0 -> CALL -> RET -> RTI -> RET (stack + flag preservation)
#   8) HWINT while HLT is halted (must NOT wake CPU)

.org 0
    .word start                 # M[0]
    .word hwint_isr             # M[1]
    .word int0_isr              # M[2]
    .word trap_fail             # M[3]

.org 0x0020
start:
    LDM  R1, 0x00000001
    LDM  R2, 0x00000002
    LDM  R4, 0x00000400         # scratch RAM
    LDM  R7, 0x00000000         # HWINT counter

    # 1. HWINT during Word 2 of LDM (TB arms at 0x02A)
    SETC                        # C = 1
w2_marker:
    LDM  R3, 0x11223344
    OUT  R3                     # OUT 1: 0x11223344
    JC   w2_c_ok
    JMP  trap_fail
w2_c_ok:

    # 2. HWINT during STD MemoryOP (TB arms when STD reaches EX2/MEM)
    SETC                        # C = 1
memop_marker:
    STD  R3, 0(R4)
    NOP
    NOP
    NOP
    JC   memop_c_ok
    JMP  trap_fail
memop_c_ok:

    # 3. HWINT during taken JZ (TB arms on Word 2 of JZ -> HWINT injected behind JZ, flushed & retried)
    SUB  R0, R1, R1             # Z = 1
jz_marker:
    JZ   jz_target
    NOP
    NOP
    JMP  trap_fail
jz_target:
    INC  R1                     # R1 = 2
    OUT  R1                     # OUT 2: 2

    # 4. HWINT during RET drain & RTI drain (TB arms on RET and RTI in IF/ID)
    CALL sub_ret_hwint
    INT  0                      # tests HWINT during RTI drain too! (TB arms on RTI in IF/ID)
    OUT  R7                     # OUT 3: HWINT count so far (should be 5: 1+1+1+1+1)

    # 5. HWINT during SWAP (TB arms right when SWAP is in IF/ID!)
    LDM  R5, 0x5555AAAA
    LDM  R6, 0x6666BBBB
swap_marker:
    SWAP R5, R6                 # R5 <= 0x6666BBBB, R6 <= 0x5555AAAA
    OUT  R5                     # OUT 4: 0x6666BBBB
    OUT  R6                     # OUT 5: 0x5555AAAA

    # 6. Back-to-back HWINT (TB pulses intr on exact EX2/MEM.HWINT='1' commit cycle of HWINT #7!)
    LDM  R7, 0x00000000         # reset HWINT counter for clean count
b2b_marker:
    NOP
    NOP
    NOP
    NOP
    NOP
    NOP
    OUT  R7                     # OUT 6: 2 (back-to-back HWINT fired twice!)

    # 7. Nested CALL -> INT 0 -> CALL -> RET -> RTI -> RET
    SETC                        # C = 1
    CALL outer_sub
    JC   nested_c_ok            # C=1 preserved across nested CALL -> INT 0 -> CALL -> RET -> RTI -> RET!
    JMP  trap_fail
nested_c_ok:
    OUT  R3                     # OUT 7: 0x0000ABCD

    # 8. HLT + HWINT (TB pulses intr after HLT freezes; must NOT wake)
hlt_marker:
    HLT

sub_ret_hwint:
    NOP
    RET

outer_sub:
    INT  0
    RET

inner_sub:
    LDM  R3, 0x0000ABCD
    RET

int0_isr:
    PUSH R5
    LDM  R5, 0x00000000
    ADD  R5, R5, R5             # clobbers Z=1, C=0, N=0 (RTI must restore!)
    CALL inner_sub
    POP  R5
    RTI

hwint_isr:
    INC  R7                     # R7++ (clobbers flags; RTI must restore!)
    RTI

trap_fail:
    LDM  R7, 0xBADBAD01
    OUT  R7
    HLT
