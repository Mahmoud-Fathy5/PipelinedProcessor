# Milestone 1 Test 1: Boot (PC <- M[0]), Group A (NOT, INC, MOV, ADD, SUB, AND, CMP),
# Group D (NOP, SETC, IN, OUT, HLT), Flag Updates & Preservation, HLT Drain & Freeze.

.org 0
    .word start                 # Non-zero boot vector (0x0010) to prove PC <= M[0]

.org 0x0010
start:
    NOP                         # 0x010: CCR = 000
    OUT  R0                     # 0x011: verify R0 cleared on reset (= 0)
    OUT  R1                     # 0x012: verify R1 cleared on reset (= 0)
    OUT  R2                     # 0x013: verify R2 cleared on reset (= 0)
    OUT  R3                     # 0x014: verify R3 cleared on reset (= 0)
    OUT  R4                     # 0x015: verify R4 cleared on reset (= 0)
    OUT  R5                     # 0x016: verify R5 cleared on reset (= 0)
    OUT  R6                     # 0x017: verify R6 cleared on reset (= 0)
    OUT  R7                     # 0x018: verify R7 cleared on reset (= 0)
    SETC                        # 0x019: C <= 1 -> CCR = 100 (Z=0, N=0, C=1)
    IN   R1                     # 0x01A: in_port=0x00000005 -> R1=5, CCR preserved (100)
    IN   R2                     # 0x01B: in_port=0x00000003 -> R2=3, CCR preserved (100)
    MOV  R1, R3                 # 0x01C: R3=5, CCR preserved (100)
    ADD  R4, R1, R2             # 0x01D: R4=8, Z=0 N=0 C=0 -> CCR = 000
    SUB  R5, R1, R2             # 0x01E: R5=2, Z=0 N=0 C=1 (no borrow) -> CCR = 100
    SUB  R6, R2, R1             # 0x01F: R6=0xFFFFFFFE (-2), Z=0 N=1 C=0 (borrow) -> CCR = 010
    SUB  R7, R1, R3             # 0x020: R7=0, Z=1 N=0 C=1 (no borrow) -> CCR = 101
    AND  R0, R1, R2             # 0x021: R0=1, Z=0 N=0, C preserved (1) -> CCR = 101
    IN   R1                     # 0x022: in_port=0x80000000 -> R1=0x80000000, CCR preserved (101)
    IN   R2                     # 0x023: in_port=0x80000001 -> R2=0x80000001, CCR preserved (101)
    ADD  R3, R1, R2             # 0x024: R3=0x00000001, Z=0 N=0 C=1 -> CCR = 100
    AND  R4, R1, R2             # 0x025: R4=0x80000000, Z=0 N=1, C preserved (1) -> CCR = 110
    ADD  R2, R4, R3             # 0x026: R2=0x80000001, Z=0 N=1 C=0 -> CCR = 010
    NOT  R5                     # 0x027: R5=~2=0xFFFFFFFD, Z=0 N=1, C preserved (0) -> CCR = 010
    IN   R5                     # 0x028: in_port=0xFFFFFFFF -> R5=0xFFFFFFFF, CCR preserved (010)
    SETC                        # 0x029: C <= 1 -> CCR = 110 (Z=0, N=1, C=1)
    NOT  R5                     # 0x02A: R5=~0xFFFFFFFF=0, Z=1 N=0, C preserved (1) -> CCR = 101
    IN   R5                     # 0x02B: in_port=0x7FFFFFFF -> R5=0x7FFFFFFF, CCR preserved (101)
    INC  R5                     # 0x02C: R5=0x80000000, Z=0 N=1 C=0 -> CCR = 010
    IN   R5                     # 0x02D: in_port=0xFFFFFFFF -> R5=0xFFFFFFFF, CCR preserved (010)
    INC  R5                     # 0x02E: R5=0x00000000, Z=1 N=0 C=1 -> CCR = 101
    IN   R6                     # 0x02F: in_port=0x0000000A (10) -> R6=10, CCR preserved (101)
    IN   R7                     # 0x030: in_port=0x0000000A (10) -> R7=10, CCR preserved (101)
    CMP  R6, R7                 # 0x031: 10 - 10 = 0 (R6/R7 unchanged), CCR = 101
    IN   R7                     # 0x032: in_port=0x00000014 (20) -> R7=20, CCR preserved (101)
    CMP  R6, R7                 # 0x033: 10 - 20 = -10, Z=0 N=1 C=0 -> CCR = 010
    AND  R2, R6, R7             # 0x034: R2 = 10 & 20 = 0, Z=1 N=0, C preserved (0) -> CCR = 001
    NOT  R2                     # 0x035: R2 = 0xFFFFFFFF, Z=0 N=1, C preserved (0) -> CCR = 010
    CMP  R7, R6                 # 0x036: 20 - 10 = +10, Z=0 N=0 C=1 -> CCR = 100
    MOV  R4, R0                 # 0x037: R0=0x80000000, CCR preserved (100)
    NOP                         # 0x038
    NOP                         # 0x039
    NOP                         # 0x03A
    OUT  R0                     # 0x03B: out_port <= 0x80000000 (from RegFile)
    OUT  R1                     # 0x03C: out_port <= 0x80000000
    OUT  R2                     # 0x03D: out_port <= 0xFFFFFFFF
    OUT  R3                     # 0x03E: out_port <= 0x00000001
    OUT  R4                     # 0x03F: out_port <= 0x80000000
    OUT  R5                     # 0x040: out_port <= 0x00000000
    OUT  R6                     # 0x041: out_port <= 0x0000000A
    OUT  R7                     # 0x042: out_port <= 0x00000014
    ADD  R1, R6, R7             # 0x043: R1 <= 10 + 20 = 30 (0x1E), CCR = 000
    OUT  R1                     # 0x044: out_port <= 0x0000001E (drains before HLT)
    HLT                         # 0x045: freeze PC & IF/ID; 0x043 and 0x044 must drain
    IN   R1                     # 0x046: MUST NOT EXECUTE
    OUT  R0                     # 0x047: MUST NOT EXECUTE
