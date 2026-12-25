# Milestone 1 Test 2: S2 (Half-Cycle RegFile WB-to-ID) & D1 (EX1 Forwarding)
# Covers:
#   - 4-instruction gap (S2) on Port A and Port B
#   - 1-slot (EX1/EX2), 2-slot (EX2/MEM), 3-slot (MEM/WB) forwarding into Port A and Port B
#   - Priority EX1/EX2 > EX2/MEM > MEM/WB
#   - IN -> dependent ALU (0 stalls)
#   - ALU -> OUT (0 stalls, FwdB into OUT.PORT) for 1/2/3-slot gaps
#   - R0 used as normal GPR (forwarding, writeback, CMP RegWrite=0 non-forwarding)

.org 0
    .word start                 # Non-zero boot vector (0x0020)

.org 0x0020
start:
    IN   R2                     # 0x020: in_port=0x0000000A (10)
    IN   R3                     # 0x021: in_port=0x00000003 (3)
    NOP                         # 0x022
    NOP                         # 0x023
    NOP                         # 0x024

    # --- S2: Half-cycle RegFile WB-to-ID (producer I0 + 3 NOPs + consumer I4) ---
    ADD  R1, R2, R3             # 0x025 (I0): R1 = 13 (0x0D)
    NOP                         # 0x026 (I1)
    NOP                         # 0x027 (I2)
    NOP                         # 0x028 (I3)
    ADD  R4, R1, R2             # 0x029 (I4): Port A reads R1 via S2 -> R4 = 23 (0x17)
    ADD  R5, R3, R1             # 0x02A (I5): Port B reads R1 -> R5 = 16 (0x10)
    SUB  R6, R2, R3             # 0x02B (I0): R6 = 7
    NOP                         # 0x02C (I1)
    NOP                         # 0x02D (I2)
    NOP                         # 0x02E (I3)
    ADD  R7, R3, R6             # 0x02F (I4): Port B reads R6 via S2 -> R7 = 10 (0x0A)
    NOP                         # 0x030
    NOP                         # 0x031
    NOP                         # 0x032

    # --- D1: 1-slot gap (EX1/EX2 -> EX1) into Port A and Port B ---
    ADD  R1, R2, R3             # 0x033: R1 = 13 (0x0D)
    ADD  R4, R1, R2             # 0x034: 1-slot Port A -> R4 = 23 (0x17)
    SUB  R5, R4, R3             # 0x035: 1-slot Port A -> R5 = 20 (0x14)
    ADD  R6, R2, R5             # 0x036: 1-slot Port B -> R6 = 30 (0x1E)
    NOP                         # 0x037
    NOP                         # 0x038
    NOP                         # 0x039

    # --- D1: 2-slot gap (EX2/MEM -> EX1) into Port A and Port B ---
    ADD  R1, R2, R2             # 0x03A: R1 = 20 (0x14)
    NOP                         # 0x03B
    ADD  R4, R1, R3             # 0x03C: 2-slot Port A -> R4 = 23 (0x17)
    NOP                         # 0x03D
    SUB  R5, R4, R2             # 0x03E: 2-slot Port A -> R5 = 13 (0x0D)
    NOP                         # 0x03F
    ADD  R6, R2, R5             # 0x040: 2-slot Port B -> R6 = 23 (0x17)
    NOP                         # 0x041
    NOP                         # 0x042
    NOP                         # 0x043

    # --- D1: 3-slot gap (MEM/WB -> EX1) into Port A and Port B ---
    ADD  R1, R3, R3             # 0x044: R1 = 6
    NOP                         # 0x045
    NOP                         # 0x046
    ADD  R4, R1, R2             # 0x047: 3-slot Port A -> R4 = 16 (0x10)
    NOP                         # 0x048
    NOP                         # 0x049
    ADD  R5, R3, R4             # 0x04A: 3-slot Port B -> R5 = 19 (0x13)
    NOP                         # 0x04B
    NOP                         # 0x04C
    NOP                         # 0x04D

    # --- D1: Forwarding Priority EX1/EX2 > EX2/MEM > MEM/WB ---
    IN   R1                     # 0x04E: in_port=0x00000064 (100) -> MEM/WB
    IN   R1                     # 0x04F: in_port=0x000000C8 (200) -> EX2/MEM
    IN   R1                     # 0x050: in_port=0x0000012C (300) -> EX1/EX2
    ADD  R4, R1, R1             # 0x051: must take EX1/EX2 (300) -> R4 = 600 (0x0258)
    IN   R1                     # 0x052: in_port=0x00000001 (1)   -> MEM/WB
    IN   R1                     # 0x053: in_port=0x00000002 (2)   -> EX2/MEM
    NOP                         # 0x054: EX1/EX2 has RegWrite=0
    ADD  R5, R1, R1             # 0x055: must take EX2/MEM (2) -> R5 = 4

    # --- IN -> ALU (0 stalls) & ALU -> OUT (0 stalls, FwdB into OUT.PORT) ---
    IN   R6                     # 0x056: in_port=0x00000032 (50)
    INC  R6                     # 0x057: 0-stall fwd -> R6 = 51 (0x33)
    OUT  R6                     # 0x058: 1-slot FwdB -> out_port = 51 (0x33)
    ADD  R7, R6, R3             # 0x059: 2-slot fwd on R6 -> R7 = 54 (0x36)
    NOP                         # 0x05A
    OUT  R7                     # 0x05B: 2-slot FwdB -> out_port = 54 (0x36)
    ADD  R7, R7, R3             # 0x05C: 3-slot fwd on R7 -> R7 = 57 (0x39)
    NOP                         # 0x05D
    NOP                         # 0x05E
    OUT  R7                     # 0x05F: 3-slot FwdB -> out_port = 57 (0x39)

    # --- R0 as normal GPR + CMP RegWrite=0 non-forwarding ---
    IN   R0                     # 0x060: in_port=0x0000002A (42)
    INC  R0                     # 0x061: 1-slot fwd on R0 -> R0 = 43 (0x2B)
    NOP                         # 0x062
    ADD  R0, R0, R2             # 0x063: 2-slot fwd on R0 -> R0 = 53 (0x35)
    OUT  R0                     # 0x064: 1-slot fwd on R0 -> out_port = 53 (0x35)
    CMP  R2, R3                 # 0x065: d=000 (R0!), RegWrite=0 -> must NOT fwd
    ADD  R4, R0, R0             # 0x066: 3-slot fwd on R0 -> R4 = 106 (0x6A)
    NOP                         # 0x067
    NOP                         # 0x068
    NOP                         # 0x069
    MOV  R1, R0                 # 0x06A: S2 read of R0 -> R1 = 53 (0x35)
    NOP                         # 0x06B
    NOP                         # 0x06C
    NOP                         # 0x06D
    OUT  R0                     # 0x06E: RegFile R0 = 53 (0x35)
    OUT  R1                     # 0x06F: RegFile R1 = 53 (0x35)
    OUT  R2                     # 0x070: RegFile R2 = 10 (0x0A)
    OUT  R3                     # 0x071: RegFile R3 = 3  (0x03)
    OUT  R4                     # 0x072: RegFile R4 = 106 (0x6A)
    OUT  R5                     # 0x073: RegFile R5 = 4  (0x04)
    OUT  R6                     # 0x074: RegFile R6 = 51 (0x33)
    OUT  R7                     # 0x075: RegFile R7 = 57 (0x39)
    HLT                         # 0x076
