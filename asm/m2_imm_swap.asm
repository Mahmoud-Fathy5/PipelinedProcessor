# Milestone 2 Test 1: Two-Word Immediates (LDM, IADD, SHL, SHR) & SWAP (S3, D4, C1)
# Covers:
#   - Non-zero boot vector at .org 0 -> start (0x010)
#   - LDM (32-bit positive, negative/high-bit, bit[3]=1 Word-2, flags unchanged)
#   - IADD (positive & negative 32-bit immediates, Z/N/C flags)
#   - SHL (shift by 0 -> C=0; shift 1..31 -> C=last bit shifted out, Z/N updated)
#   - SHR (logical shift 0..31, Z/N updated, C unchanged!)
#   - SWAP (S3 split MOV + MOVS, D4 MOVS EX1/EX2 mask while forwarding EX2/MEM & MEM/WB,
#           downstream forwarding from MOV + MOVS, SWAP followed by 2-word LDM/IADD)

.org 0
    .word start                 # Non-zero boot vector (0x0010)

.org 0x0010
start:
    # ------------------------------------------------------------------
    # 1. LDM: 32-bit immediates, negative/high-bit, flags unchanged
    # ------------------------------------------------------------------
    SETC                        # 0x010: C=1 -> CCR=100
    LDM  R1, 0x12345678         # 0x011..0x012: R1=0x12345678, CCR preserved (100)
    LDM  R2, 0x80000001         # 0x013..0x014: R2=0x80000001, CCR preserved (100)
    LDM  R3, -42                # 0x015..0x016: R3=0xFFFFFFD6, CCR preserved (100)
    LDM  R4, 0x00000000         # 0x017..0x018: R4=0x00000000, CCR preserved (100)
    LDM  R5, 0x00000008         # 0x019..0x01A: Word 2 bit[3]=1 (no INT!), CCR preserved (100)
    SUB  R6, R4, R4             # 0x01B: 0-0=0 -> CCR=101 (Z=1, N=0, C=1)
    LDM  R7, 0xFFFFFFFF         # 0x01C..0x01D: R7=0xFFFFFFFF, CCR preserved (101)

    # ------------------------------------------------------------------
    # 2. IADD: positive & negative 32-bit immediates, Z/N/C flags
    # ------------------------------------------------------------------
    IADD R0, R1, 0x10000000     # 0x01E..0x01F: R0=0x22345678, Z=0 N=0 C=0 -> CCR=000
    IADD R0, R2, -1             # 0x020..0x021: 0x80000001 + (-1) = 0x80000000, Z=0 N=1 C=1 -> CCR=110
    IADD R0, R7, 1              # 0x022..0x023: 0xFFFFFFFF + 1 = 0x00000000, Z=1 N=0 C=1 -> CCR=101
    IADD R0, R4, -100           # 0x024..0x025: 0 + (-100) = 0xFFFFFF9C, Z=0 N=1 C=0 -> CCR=010
    LDM  R6, 0x7FFFFFFF         # 0x026..0x027: R6=0x7FFFFFFF, CCR preserved (010)
    IADD R0, R6, 1              # 0x028..0x029: 0x7FFFFFFF + 1 = 0x80000000, Z=0 N=1 C=0 -> CCR=010
    IADD R0, R6, 0x80000001     # 0x02A..0x02B: 0x7FFFFFFF + 0x80000001 = 0, Z=1 N=0 C=1 -> CCR=101

    # ------------------------------------------------------------------
    # 3. SHL: shift 0 -> C=0; shift 1..31 -> C=last bit shifted out, Z/N updated
    # ------------------------------------------------------------------
    LDM  R1, 0x00000005         # 0x02C..0x02D: R1=5, CCR preserved (101, C=1!)
    SHL  R1, 0                  # 0x02E..0x02F: shift 0 -> R1=5, Z=0 N=0 C=0 -> CCR=000
    LDM  R1, 0x80000001         # 0x030..0x031
    SHL  R1, 1                  # 0x032..0x033: R1=0x00000002, Z=0 N=0 C=1 -> CCR=100
    LDM  R1, 0x40000000         # 0x034..0x035
    SHL  R1, 1                  # 0x036..0x037: R1=0x80000000, Z=0 N=1 C=0 -> CCR=010
    SHL  R1, 1                  # 0x038..0x039: R1=0x00000000, Z=1 N=0 C=1 -> CCR=101
    LDM  R1, 0x00000001         # 0x03A..0x03B
    SHL  R1, 31                 # 0x03C..0x03D: R1=0x80000000, Z=0 N=1 C=0 -> CCR=010
    LDM  R1, 0x00000002         # 0x03E..0x03F
    SHL  R1, 31                 # 0x040..0x041: R1=0x00000000, Z=1 N=0 C=1 -> CCR=101
    LDM  R1, 0x000000F0         # 0x042..0x043
    SHL  R1, 4                  # 0x044..0x045: R1=0x00000F00, Z=0 N=0 C=0 -> CCR=000

    # ------------------------------------------------------------------
    # 4. SHR: logical shift 0..31, Z/N updated, C unchanged!
    # ------------------------------------------------------------------
    SETC                        # 0x046: C=1 -> CCR=100
    LDM  R1, 0x80000000         # 0x047..0x048
    SHR  R1, 0                  # 0x049..0x04A: R1=0x80000000, Z=0 N=1, C=1 preserved -> CCR=110
    SHR  R1, 1                  # 0x04B..0x04C: R1=0x40000000, Z=0 N=0, C=1 preserved -> CCR=100
    LDM  R1, 0x00000001         # 0x04D..0x04E
    SHR  R1, 1                  # 0x04F..0x050: R1=0x00000000, Z=1 N=0, C=1 preserved -> CCR=101
    LDM  R1, 0x80000001         # 0x051..0x052
    SHL  R1, 0                  # 0x053..0x054: clears C=0, Z=0 N=1 -> CCR=010
    SHR  R1, 1                  # 0x055..0x056: LSB=1 shifted out, R1=0x40000000, Z=0 N=0, C=0 preserved -> CCR=000
    LDM  R1, 0x80000000         # 0x057..0x058
    SHR  R1, 31                 # 0x059..0x05A: R1=0x00000001, Z=0 N=0, C=0 preserved -> CCR=000

    # ------------------------------------------------------------------
    # 5. SWAP (S3 + D4 + C1)
    # ------------------------------------------------------------------
    # 5a. Basic SWAP R1, R2 (and flags preserved)
    SETC                        # 0x05B: C=1 -> CCR=100
    LDM  R1, 0x11112222         # 0x05C..0x05D
    LDM  R2, 0x33334444         # 0x05E..0x05F
    NOP                         # 0x060
    NOP                         # 0x061
    NOP                         # 0x062
    SWAP R1, R2                 # 0x063: R1<=0x33334444, R2<=0x11112222, CCR preserved (100)
    NOP                         # 0x064
    NOP                         # 0x065
    NOP                         # 0x066
    OUT  R1                     # 0x067: 0x33334444
    OUT  R2                     # 0x068: 0x11112222

    # 5b. ADD R2, R3, R4 -> SWAP R1, R2 (D4: MOVS fwds R2 from EX2/MEM, ignores MOV in EX1/EX2)
    LDM  R1, 0xAAAAAAAA         # 0x069..0x06A
    LDM  R2, 0xBBBBBBBB         # 0x06B..0x06C
    LDM  R3, 0x00000100         # 0x06D..0x06E
    LDM  R4, 0x00000055         # 0x06F..0x070
    NOP                         # 0x071
    NOP                         # 0x072
    ADD  R2, R3, R4             # 0x073: R2 = 0x00000155, CCR=000
    SWAP R1, R2                 # 0x074: MOV writes R2<=0xAAAAAAAA; MOVS fwds EX2/MEM -> R1<=0x00000155
    NOP                         # 0x075
    NOP                         # 0x076
    NOP                         # 0x077
    OUT  R1                     # 0x078: 0x00000155
    OUT  R2                     # 0x079: 0xAAAAAAAA

    # 5c. ADD R2, R3, R3 -> NOP -> SWAP R1, R2 (D4: MOVS fwds R2 from MEM/WB)
    LDM  R1, 0x0000CAFE         # 0x07A..0x07B
    LDM  R2, 0xDEAD0000         # 0x07C..0x07D
    ADD  R2, R3, R3             # 0x07E: R2 = 0x00000200
    NOP                         # 0x07F
    SWAP R1, R2                 # 0x080: MOVS fwds R2 from MEM/WB -> R1<=0x00000200, R2<=0x0000CAFE
    NOP                         # 0x081
    NOP                         # 0x082
    OUT  R1                     # 0x083: 0x00000200
    OUT  R2                     # 0x084: 0x0000CAFE

    # 5d. SWAP R1, R2 immediately followed by ADD R5, R1, R2 (downstream forwarding)
    LDM  R1, 0x00000010         # 0x085..0x086
    LDM  R2, 0x00000020         # 0x087..0x088
    SWAP R1, R2                 # 0x089: R1<=0x20, R2<=0x10
    ADD  R5, R1, R2             # 0x08A: R5 = 0x20 + 0x10 = 0x30
    OUT  R5                     # 0x08B: 0x00000030
    OUT  R1                     # 0x08C: 0x00000020
    OUT  R2                     # 0x08D: 0x00000010

    # 5e. SWAP immediately followed by 2-word instructions (LDM and IADD) -> C1 PC_F2 re-fetch + DEMUX
    LDM  R6, 0x00000001         # 0x08E..0x08F
    LDM  R7, 0x00000002         # 0x090..0x091
    SWAP R6, R7                 # 0x092: R6<=2, R7<=1
    LDM  R0, 0x76543210         # 0x093..0x094: 2-word LDM immediately after SWAP
    OUT  R0                     # 0x095: 0x76543210
    SWAP R6, R7                 # 0x096: R6<=1, R7<=2
    IADD R5, R6, 0x00000009     # 0x097..0x098: 2-word IADD immediately after SWAP -> R5 = 1+9 = 10
    OUT  R5                     # 0x099: 0x0000000A
    OUT  R6                     # 0x09A: 0x00000001
    OUT  R7                     # 0x09B: 0x00000002
    NOP                         # 0x09C
    NOP                         # 0x09D
    NOP                         # 0x09E
    OUT  R0                     # 0x09F: Final RegFile R0 = 0x76543210
    OUT  R1                     # 0x0A0: Final RegFile R1 = 0x00000020
    OUT  R2                     # 0x0A1: Final RegFile R2 = 0x00000010
    OUT  R3                     # 0x0A2: Final RegFile R3 = 0x00000100
    OUT  R4                     # 0x0A3: Final RegFile R4 = 0x00000055
    OUT  R5                     # 0x0A4: Final RegFile R5 = 0x0000000A
    OUT  R6                     # 0x0A5: Final RegFile R6 = 0x00000001
    OUT  R7                     # 0x0A6: Final RegFile R7 = 0x00000002
    HLT                         # 0x0A7
