# Adversarial Torture Test 2: Von-Neumann Exploits & Speculative Havoc
# Covers:
#   2A: Self-modifying code (STD writes ADD & LDM+Imm into memory, JMP executes them)
#   2B: LDD/STD colliding with 2-word LDM/IADD/JMP/CALL/LDD and INT 0/INT 1 (W8_IMM32 + Retry_INT)
#   2C: Taken JZ/JN/JC immediately followed by HLT, OUT, STD, PUSH, CALL, INT 0, JMP, RET, SETC,
#       Load-Use stall (POP -> JZ -> ADD) on exact branch-taken cycle, and C3 > C2 JMP override.

.org 0
    .word start                 # M[0]
    .word trap_fail             # M[1]
    .word int0_isr              # M[2]
    .word int1_isr              # M[3]

.org 0x0020
start:
    # ------------------------------------------------------------------
    # 2A: Self-modifying code
    #   Encode ADD R5, R2, R3:
    #     opcode=00100 (0x20000000), A=2 (0x02000000), B=3 (0x00600000), D=5 (0x00140000), func=0
    #     = 0x22740000
    #   Also encode LDM R6, 0x12345678 = 0xA0180007 followed by 0x12345678
    # ------------------------------------------------------------------
    LDM  R2, 0x00000015
    LDM  R3, 0x0000002B         # 0x15 + 0x2B = 0x40
    LDM  R4, smc_target
    LDM  R1, 0x22740000         # ADD R5, R2, R3
    STD  R1, 0(R4)              # write ADD directly before JMP (Von-Neumann SMC!)
    JMP  smc_target
    NOP
smc_target:
    NOP                         # overwritten at runtime with ADD R5, R2, R3!
    OUT  R5                     # OUT 1: 0x00000040

    # Self-modify 2-word instruction LDM R6, 0x12345678
    LDM  R4, smc_target2
    LDM  R1, 0xA0180007         # LDM R6, imm32
    LDM  R7, 0x12345678
    STD  R1, 0(R4)
    STD  R7, 1(R4)              # write Word 2 directly before JMP!
    JMP  smc_target2
    NOP
smc_target2:
    NOP                         # overwritten with LDM R6, ...
    NOP                         # overwritten with 0x12345678
    OUT  R6                     # OUT 2: 0x12345678

    # ------------------------------------------------------------------
    # 2B: LDD/STD colliding with 2-word LDM, IADD, JMP, CALL, LDD, INT 0, INT 1
    # ------------------------------------------------------------------
    LDM  R4, 0x00000300         # scratch base
    LDM  R1, 0xCAFEBABE
    STD  R1, 0(R4)              # M[0x300] = 0xCAFEBABE

    # Collision 1: STD -> LDM (2 NOPs after 2-word STD so LDM is in IF/ID when STD is in MEM/WB)
    STD  R1, 1(R4)
    NOP
    NOP
    LDM  R5, 0x00001001         # W8_IMM32 on Word 2!
    OUT  R5                     # OUT 3: 0x00001001

    # Collision 2: LDD -> IADD
    LDD  R6, 0(R4)
    NOP
    NOP
    IADD R5, R5, 0x0000000F     # W8_IMM32 on Word 2! -> 0x1010
    OUT  R5                     # OUT 4: 0x00001010

    # Collision 3: STD -> JMP
    STD  R5, 2(R4)
    NOP
    NOP
    JMP  jmp_col_ok             # W8_IMM32 on Word 2 target!
    JMP  trap_fail
jmp_col_ok:
    OUT  R6                     # OUT 5: 0xCAFEBABE

    # Collision 4: STD -> CALL
    STD  R5, 3(R4)
    NOP
    NOP
    CALL sub_col                # W8_IMM32 on CALL target!
    OUT  R5                     # OUT 7 (after OUT 6 inside sub_col): 0x00001011

    # Collision 5: STD -> LDD
    STD  R1, 4(R4)
    NOP
    NOP
    LDD  R7, 4(R4)              # W8_IMM32 on LDD offset!
    OUT  R7                     # OUT 8: 0xCAFEBABE

    # Collision 6: STD -> INT 0 (W8_IMM32 + Retry_INT -> M[2])
    LDM  R2, 0x00000055
    STD  R2, 5(R4)
    NOP
    NOP
    INT  0                      # Retry_INT -> M[2]
    OUT  R2                     # OUT 10 (after OUT 9 inside int0_isr): 0x00000055

    # Collision 7: LDD -> INT 1 (W8_IMM32 + Retry_INT -> M[3])
    LDD  R2, 5(R4)
    NOP
    NOP
    INT  1                      # Retry_INT -> M[3]
    OUT  R2                     # OUT 12 (after OUT 11 inside int1_isr): 0x00000055

    # ------------------------------------------------------------------
    # 2C: Speculative havoc behind taken JZ / JN / JC
    # ------------------------------------------------------------------
    LDM  R4, 0x00000310         # canary RAM address (M[0x310] = 0xDEADBEEF)
    LDM  R1, 0xDEADBEEF
    STD  R1, 0(R4)
    LDM  R2, 0xBAD00BAD

    # Taken JZ before HLT
    SUB  R0, R1, R1             # Z=1
    JZ   ok_hlt
    HLT
ok_hlt:
    # Taken JZ before OUT
    SUB  R0, R1, R1             # Z=1
    JZ   ok_out
    OUT  R2
ok_out:
    # Taken JZ before STD (targeting canary & M[0]!)
    SUB  R0, R1, R1             # Z=1
    JZ   ok_std
    STD  R2, 0(R4)
ok_std:
    SUB  R0, R1, R1
    JZ   ok_std_m0
    STD  R2, 0(R0)              # R0=0 -> would corrupt M[0] if not squashed!
ok_std_m0:
    # Taken JN before PUSH
    LDM  R3, 0x80000000
    MOV  R0, R0
    ADD  R0, R3, R0             # R0=0 -> wait: R3 + 0 = 0x80000000 (N=1)
    JN   ok_push
    PUSH R2
ok_push:
    # Taken JC before CALL
    SETC
    JC   ok_call
    CALL trap_fail
ok_call:
    # Taken JC before INT 0
    SETC
    JC   ok_int0
    INT  0
ok_int0:
    # Taken JZ before JMP (C3 > C2 override)
    SUB  R0, R1, R1
    JZ   ok_jmp
    JMP  trap_fail
ok_jmp:
    # Taken JZ before RET
    SUB  R0, R1, R1
    JZ   ok_ret
    RET
ok_ret:
    # Taken JZ before SETC (must NOT set C! Use ADD 0+0 so C=0, Z=1 beforehand)
    LDM  R0, 0x00000000
    ADD  R0, R0, R0             # Z=1, N=0, C=0
    JZ   ok_setc
    SETC
ok_setc:
    JC   trap_fail              # C must still be 0!

    # Load-use stall on exact branch-taken cycle: POP R1 -> JZ -> ADD R3, R1, R4
    LDM  R5, 0x00007777
    PUSH R5
    LDM  R4, 0x00000001
    LDM  R3, 0x00000000
    SUB  R0, R1, R1             # Z=1
    POP  R1                     # POP in EX2/MEM when JZ in EX1/EX2 and ADD in IF/ID!
    JZ   ok_lu_br
    ADD  R3, R1, R4             # wrong-path Load-Use stall on exact taken-branch cycle!
ok_lu_br:
    OUT  R3                     # OUT 13: 0x00000000 (ADD was squashed!)
    OUT  R1                     # OUT 14: 0x00007777 (POP committed!)

    # Verify canary untouched
    LDM  R4, 0x00000310
    LDD  R7, 0(R4)
    OUT  R7                     # OUT 15: 0xDEADBEEF
    HLT

sub_col:
    INC  R5                     # R5 = 0x1011
    OUT  R5                     # OUT 6: 0x00001011
    RET

int0_isr:
    LDM  R7, 0x0000AAA0
    OUT  R7                     # OUT 9: 0x0000AAA0
    RTI

int1_isr:
    LDM  R7, 0x0000BBB1
    OUT  R7                     # OUT 11: 0x0000BBB1
    RTI

trap_fail:
    LDM  R7, 0xBADBAD00
    OUT  R7
    HLT
