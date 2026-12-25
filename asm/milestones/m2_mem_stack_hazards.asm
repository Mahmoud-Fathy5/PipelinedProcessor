# Milestone 2 Test 2: Memory (LDD/STD), Stack (PUSH/POP), Load-Use (D2/D3),
# ReadA/ReadB R0 Guard (D3), and Von-Neumann MemoryOP Collisions (S1, W8_IMM32, SWAP+F2_invalid)

.org 0
    .word start                 # Non-zero boot vector (0x0020)

.org 0x0020
start:
    # ------------------------------------------------------------------
    # 1. LDD & STD with positive and negative 12-bit offsets, flags unchanged
    # ------------------------------------------------------------------
    SETC                        # C=1 -> CCR=100 (must stay 100 across STD/LDD/PUSH/POP)
    LDM  R2, 0x00000200         # base = 0x200
    LDM  R1, 0xCAFEBABE
    STD  R1, 4(R2)              # M[0x204] <= 0xCAFEBABE
    LDM  R3, 0x12345678
    STD  R3, -2(R2)             # M[0x1FE] <= 0x12345678 (negative 12-bit offset 0xFFE)
    LDM  R4, 0x00000100         # base = 0x100
    LDM  R5, 0xBEEF0001
    STD  R5, 2047(R4)           # M[0x100 + 0x7FF = 0x8FF] <= 0xBEEF0001
    LDM  R4, 0x00000A00         # base = 0xA00
    LDM  R5, 0xDEAD0002
    STD  R5, -2048(R4)          # M[0xA00 + 0x800 = 0x200 mod 4096] <= 0xDEAD0002
    NOP
    NOP
    NOP
    LDD  R6, 4(R2)              # R6 <= M[0x204] = 0xCAFEBABE
    LDD  R7, -2(R2)             # R7 <= M[0x1FE] = 0x12345678
    LDM  R4, 0x00000100
    LDD  R1, 2047(R4)           # R1 <= M[0x8FF] = 0xBEEF0001
    LDM  R4, 0x00000A00
    LDD  R3, -2048(R4)          # R3 <= M[0x200] = 0xDEAD0002
    # Store-to-load immediately to same address (M[0x208]):
    LDM  R5, 0x5A5A3C3C
    STD  R5, 8(R2)              # M[0x208] <= 0x5A5A3C3C
    LDD  R0, 8(R2)              # R0 <= 0x5A5A3C3C
    NOP
    NOP
    NOP
    OUT  R6                     # 0xCAFEBABE
    OUT  R7                     # 0x12345678
    OUT  R1                     # 0xBEEF0001
    OUT  R3                     # 0xDEAD0002
    OUT  R0                     # 0x5A5A3C3C

    # ------------------------------------------------------------------
    # 2. PUSH & POP: SP starts at 4095 (0xFFF), post-dec / pre-inc,
    #    nested PUSH/POP, PUSH forwarding (1/2/3-slot FwdB), flags unchanged
    # ------------------------------------------------------------------
    LDM  R1, 0x11111111
    LDM  R2, 0x22222222
    LDM  R3, 0x33333333
    NOP
    NOP
    NOP
    PUSH R1                     # M[0xFFF] <= 0x11111111, SP <= 0xFFE, CCR still 100
    PUSH R2                     # M[0xFFE] <= 0x22222222, SP <= 0xFFD
    PUSH R3                     # M[0xFFD] <= 0x33333333, SP <= 0xFFC
    POP  R4                     # SP <= 0xFFD, R4 <= 0x33333333
    POP  R5                     # SP <= 0xFFE, R5 <= 0x22222222
    POP  R6                     # SP <= 0xFFF, R6 <= 0x11111111
    NOP
    NOP
    NOP
    OUT  R4                     # 0x33333333
    OUT  R5                     # 0x22222222
    OUT  R6                     # 0x11111111

    # PUSH FwdB (1-slot, 2-slot, 3-slot gaps from ALU)
    ADD  R1, R2, R3             # 0x22222222 + 0x33333333 = 0x55555555 (CCR=000)
    PUSH R1                     # 1-slot FwdB ("01"): M[0xFFF] <= 0x55555555, SP <= 0xFFE
    NOP
    NOP
    NOP
    NOP
    IADD R1, R2, 1              # 2-word IADD (1 DEMUX NOP) -> next PUSH is 2-slot FwdB ("10")!
    PUSH R1                     # 2-slot FwdB ("10"): M[0xFFE] <= 0x22222223, SP <= 0xFFD
    NOP
    NOP
    NOP
    NOP
    ADD  R1, R2, R2             # 0x44444444
    NOP
    NOP
    PUSH R1                     # 3-slot FwdB ("11"): M[0xFFD] <= 0x44444444, SP <= 0xFFC
    POP  R6                     # SP <= 0xFFD, R6 = 0x44444444
    POP  R5                     # SP <= 0xFFE, R5 = 0x22222223
    POP  R4                     # SP <= 0xFFF, R4 = 0x55555555
    NOP
    NOP
    NOP
    OUT  R6                     # 0x44444444
    OUT  R5                     # 0x22222223
    OUT  R4                     # 0x55555555

    # ------------------------------------------------------------------
    # 3. 3-stage Load-Use Stall (D2/D3) - LDD & POP
    # ------------------------------------------------------------------
    # Prepare data in M[0x210..0x213]: 16, 32, 48, 64
    LDM  R2, 0x00000210
    LDM  R3, 0x00000005
    LDM  R7, 0x00000010
    STD  R7, 0(R2)              # M[0x210] = 16
    LDM  R7, 0x00000020
    STD  R7, 1(R2)              # M[0x211] = 32
    LDM  R7, 0x00000030
    STD  R7, 2(R2)              # M[0x212] = 48
    LDM  R7, 0x00000040
    STD  R7, 3(R2)              # M[0x213] = 64
    LDM  R7, 0x00000000
    NOP
    NOP
    NOP

    # 3a. LDD immediate consumer (2 stall cycles due to Word-2 DEMUX NOP bubble): Port A & Port B
    LDD  R1, 0(R2)              # R1 = 16
    ADD  R4, R1, R3             # Port A dependent: stalls 2 cycles -> R4 = 21 (0x15)
    LDD  R1, 1(R2)              # R1 = 32
    ADD  R5, R3, R1             # Port B dependent: stalls 2 cycles -> R5 = 37 (0x25)

    # 3b. LDD with 1 independent op between LDD and consumer (1 stall cycle)
    LDD  R1, 2(R2)              # R1 = 48
    INC  R7                     # independent op (R7=1)
    ADD  R4, R1, R3             # stalls 1 cycle -> R4 = 53 (0x35)

    # 3c. LDD with 2 independent ops between LDD and consumer (0 stall cycles, S2)
    LDD  R1, 3(R2)              # R1 = 64
    INC  R7                     # independent op (R7=2)
    INC  R7                     # independent op (R7=3)
    ADD  R5, R3, R1             # 0 stall cycles -> R5 = 69 (0x45)
    OUT  R4                     # 53 (0x35)
    OUT  R5                     # 69 (0x45)

    # 3d. POP (1-word) followed immediately by dependent consumer (full 3 stall cycles!)
    LDM  R1, 0x00000216         # address for STD base test
    PUSH R1                     # stack: [0x216]
    LDM  R1, 0x000000C8         # 200
    PUSH R1                     # stack: [0x216, 200]
    LDM  R1, 0x0000012C         # 300
    PUSH R1                     # stack: [0x216, 200, 300]
    LDM  R1, 0x00000064         # 100
    PUSH R1                     # stack: [0x216, 200, 300, 100]
    LDM  R1, 0x00000014         # 20
    PUSH R1                     # stack: [0x216, 200, 300, 100, 20]
    LDM  R1, 0x0000000A         # 10
    PUSH R1                     # stack: [0x216, 200, 300, 100, 20, 10]
    NOP
    NOP
    NOP

    POP  R1                     # R1 = 10
    ADD  R4, R1, R3             # Port A: 3 stall cycles -> R4 = 15 (0x0F)
    POP  R1                     # R1 = 20
    ADD  R5, R3, R1             # Port B: 3 stall cycles -> R5 = 25 (0x19)
    POP  R1                     # R1 = 100
    NOP
    ADD  R4, R1, R3             # 1 op gap after POP: 2 stall cycles -> R4 = 105 (0x69)
    POP  R1                     # R1 = 300
    NOP
    NOP
    ADD  R5, R3, R1             # 2 op gap after POP: 1 stall cycle -> R5 = 305 (0x131)
    POP  R1                     # R1 = 200
    STD  R1, 5(R2)              # STD data (Port B): 3 stall cycles -> M[0x215] <= 200
    POP  R1                     # R1 = 0x216
    STD  R3, 0(R1)              # STD base (Port A): 3 stall cycles -> M[0x216] <= 5
    NOP
    NOP
    NOP
    OUT  R4                     # 105 (0x69)
    OUT  R5                     # 305 (0x131)

    # ------------------------------------------------------------------
    # 4. ReadA / ReadB R0 False-Stall Guard (D3)
    # ------------------------------------------------------------------
    LDM  R7, 0x00000220
    LDM  R6, 0x00000077
    STD  R6, 0(R7)              # M[0x220] = 0x77
    LDM  R6, 0x00000088
    PUSH R6                     # stack top = 0x88
    NOP
    NOP
    NOP

    # POP R0 followed by ReadA=0, ReadB=0 instructions (MUST NOT STALL!)
    POP  R0                     # R0 <= 0x88
    LDM  R1, 0x00001234         # A=0, B=0, ReadA=0, ReadB=0 -> 0 stalls!
    IN   R2                     # A=0, B=0, ReadA=0, ReadB=0 -> 0 stalls!
    NOP                         # A=0, B=0, ReadA=0, ReadB=0 -> 0 stalls!
    NOP
    NOP

    # POP R0 -> POP R3 (0 stalls!) -> ADD R4, R0, R1 (1 stall!)
    LDM  R6, 0x00000099
    PUSH R6                     # stack top = 0x99 (for POP R3)
    LDM  R6, 0x000000AA
    PUSH R6                     # stack top = 0xAA (for POP R0)
    NOP
    NOP
    NOP
    POP  R0                     # R0 <= 0xAA
    NOP                         # POP R0 in ID/EX1
    POP  R3                     # POP R0 in EX1/EX2, POP R3 has A=0,B=0 -> 0 stalls! (R3 <= 0x99)
    ADD  R4, R0, R1             # POP R0 in EX2/MEM, ReadA=1 -> stalls 1 cycle -> R4 = 0xAA + 0x1234 = 0x12DE

    # LDD R0 followed by LDM / IN / POP / NOP (0 stalls!), then real R0 consumer (DOES stall!)
    LDD  R0, 0(R7)              # R0 <= 0x77
    LDM  R1, 0x00001000         # 0 stalls!
    NOP
    NOP
    LDD  R0, 0(R7)              # R0 <= 0x77
    IN   R2                     # 0 stalls!
    NOP
    NOP
    LDD  R0, 0(R7)              # R0 <= 0x77
    NOP                         # 0 stalls!
    NOP
    LDM  R6, 0x00000055
    PUSH R6
    NOP
    NOP
    NOP
    LDD  R0, 0(R7)              # R0 <= 0x77
    POP  R3                     # 0 stalls! (R3 <= 0x55)
    NOP
    NOP
    LDD  R0, 0(R7)              # R0 <= 0x77
    ADD  R4, R0, R1             # Genuine R0 read -> stalls 2 cycles -> R4 = 0x77 + 0x1000 = 0x1077
    OUT  R4                     # 0x00001077

    # ------------------------------------------------------------------
    # 5. Von-Neumann MemoryOP Collisions (S1, F2_invalid, W8_IMM32, SWAP)
    # ------------------------------------------------------------------
    # 5a. PUSH (EX2/MEM.MemoryOP=1) + 3 NOPs -> LDM (hits f2_invalid=1 -> W8_IMM32=1 for 1 cycle)
    LDM  R1, 0x00000001
    NOP
    NOP
    NOP
    PUSH R1                     # SP: FFF -> FFE
    NOP
    NOP
    NOP
    LDM  R1, 0x00000008         # W8_IMM32=1 for 1 cycle; Word 2 has bit[3]=1 (must not trigger INT!)
    OUT  R1                     # 0x00000008

    # 5b. STD (2-word, EX2/MEM.MemoryOP=1) + 2 NOPs -> IADD (W8_IMM32=1 for 1 cycle)
    LDM  R7, 0x00000220
    NOP
    NOP
    NOP
    STD  R1, 1(R7)              # M[0x221] <= 8
    NOP
    NOP
    IADD R2, R1, 0x00000100     # W8_IMM32=1 for 1 cycle -> R2 = 0x108
    OUT  R2                     # 0x00000108

    # 5c. LDD (2-word, EX2/MEM.MemoryOP=1) + 2 NOPs -> LDM (W8_IMM32=1 for 1 cycle)
    LDD  R5, 1(R7)              # R5 <= 8
    NOP
    NOP
    LDM  R3, 0xABCD0008         # W8_IMM32=1 for 1 cycle -> R3 = 0xABCD0008
    OUT  R3                     # 0xABCD0008

    # 5d. POP (1-word, EX2/MEM.MemoryOP=1) + 3 NOPs -> LDD (W8_IMM32=1 for 1 cycle)
    POP  R6                     # R6 <= 1, SP: FFE -> FFF
    NOP
    NOP
    NOP
    LDD  R4, 0(R7)              # W8_IMM32=1 for 1 cycle -> R4 <= 0x77
    OUT  R4                     # 0x00000077

    # 5e. SWAP colliding with EX2/MEM.MemoryOP=1 (f2_invalid=1, NOT IS_SWP preserves MOVS)
    LDM  R1, 0x11223344
    LDM  R2, 0x55667788
    NOP
    NOP
    NOP
    PUSH R1                     # SP: FFF -> FFE
    NOP
    NOP
    NOP
    SWAP R1, R2                 # f2_invalid=1 in IF/ID! NOT IS_SWP preserves MOVS -> R1=0x55667788, R2=0x11223344
    IADD R5, R1, 1              # immediately after SWAP: R5 = 0x55667789
    OUT  R5                     # 0x55667789
    OUT  R1                     # 0x55667788
    OUT  R2                     # 0x11223344

    # 5f. STD + 2 NOPs + SWAP R1, R2 + LDM
    STD  R1, 2(R7)              # M[0x222] <= 0x55667788
    NOP
    NOP
    SWAP R1, R2                 # f2_invalid=1 in IF/ID! -> R1=0x11223344, R2=0x55667788
    LDM  R6, 0x55556666         # 2-word LDM immediately after SWAP
    POP  R0                     # restore SP = 0xFFF
    OUT  R1                     # 0x11223344
    OUT  R2                     # 0x55667788
    OUT  R6                     # 0x55556666
    NOP
    NOP
    NOP
    OUT  R0                     # Final RegFile R0 = 0x11223344 (popped from 0x13C PUSH R1)
    OUT  R1                     # Final RegFile R1 = 0x11223344
    OUT  R2                     # Final RegFile R2 = 0x55667788
    OUT  R3                     # Final RegFile R3 = 0xABCD0008
    OUT  R4                     # Final RegFile R4 = 0x00000077
    OUT  R5                     # Final RegFile R5 = 0x55667789
    OUT  R6                     # Final RegFile R6 = 0x55556666
    OUT  R7                     # Final RegFile R7 = 0x00000220
    HLT
