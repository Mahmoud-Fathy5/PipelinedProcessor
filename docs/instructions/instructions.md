# Instruction Set Architecture (Re-encoded for a Simple Control Unit and Pipeline)

The processor has **29 programmer-visible instructions**, plus two internal ones: **MOVS** (second half of SWAP) and **HWINT** (the hardware-interrupt instruction injected by the fetch stage). Instructions that travel the same datapath **share one opcode** and are told apart by the 3-bit **FUNC** field in bits `[2:0]`. Three extra control bits next to FUNC (`INT`, `HW`, `IDX`) turn CALL into an interrupt. The bits are chosen so that most control signals are **single bits of the instruction** or a one-gate function of them, with no big decoder.

## 0. Encoding Principles

| # | Principle | Benefit |
| --- | --- | --- |
| 1 | `opcode[4]` = **immediate / target word consumed from F2 (`Imm32 = op4`)**. For two-word instructions, Word 2 follows at `M[PC+1]`; for 1-word `INT`/`HWINT`, `INT UNIT` redirects `F1` to `M[vector]` so it arrives in `F2` like Word 2 | `Imm32` and `W8_IMM32` require zero extra gating (`op4` directly), and interrupts reuse the `CALL` F2 Immediate DEMUX + ID redirect path |
| 2 | `opcode[3:2]` = **class**: `00` System/IO, `01` ALU, `10` Memory, `11` Control-flow | The class selects the pipeline path an instruction uses (EX1 ALU, EX2 address/branch, MEM, WB) |
| 3 | `opcode[1:0]` = variant inside a class (e.g. normal / CMP / SWAP / MOVS) | Variants differ by one bit (`CMP` = no write, `SWAP` = swap flag) |
| 4 | **FUNC is the ALU operation itself** | No ALU-control decoder and no `ALUOp[1:0]` signal |
| 5 | **FUNC[0] = 1 means "write to memory/stack"** in every memory-touching group (PUSH, STD, CALL, INT) and FUNC[0] = 0 means read (POP, LDD, RET, RTI) | `MemRead` and `MemWrite` come from one bit |
| 6 | Branch condition select = `FUNC[2:1]` | The EX2 flag mux (`JZ`, `JN`, `JC`) is driven directly by `FUNC[2:1]`, so no `JMPType` decode |
| 7 | **Register fields are at the same bit positions in every instruction** (A `[26:24]`, B `[23:21]`, D `[20:18]`) | No `RegDst` mux, so forwarding and hazard comparators always look at the same bits |
| 8 | **Every instruction word has an `INT` bit (bit 3)**; it is 1 only for software INT and the hardware interrupt | `INT` triggers `INT UNIT` vector lookup in F2 and selects flag-push + `PC`/`PC+1` in MEM |
| 9 | **An interrupt is a CALL**: same opcode (`11100`) and same FUNC (`111`), with `INT = 1`; `HW` says hardware/software and `IDX` is the vector index | Interrupts reuse the `CALL` F2 Immediate DEMUX immediate target, ID `Jump or Call` redirect, and MEM stack-push path |
| 10 | `NOP` = all-zero word | Uninitialized memory and pipeline bubbles are NOPs |

## 1. Instruction Set

| Category | Instructions | Opcode(s) |
| --- | --- | --- |
| **One Operand** | NOP, HLT, SETC, NOT, INC, OUT, IN | `00000` (NOP/HLT/SETC), `00001` (OUT/IN), `00100` (NOT/INC) |
| **Two Operands** | MOV, SWAP, CMP (+ internal MOVS) | `00100` (MOV), `00110` (SWAP), `00101` (CMP), `00111` (MOVS) |
| **Three Operands** | ADD, SUB, AND | `00100` |
| **Register + Immediate / Offset** | IADD, SHL, SHR, LDM, LDD, STD | `10100` (IADD/SHL/SHR/LDM), `11000` (LDD/STD) |
| **Memory Operations** | PUSH, POP | `01000` |
| **Branch and Change of Control Operations** | JZ, JN, JC, JMP, CALL, INT (+ internal HWINT), RET, RTI | `11100` (JZ/JN/JC/JMP/CALL/INT/HWINT), `01100` (RET/RTI) |

### 1.1 Opcode Map (11 opcodes used, 21 reserved)

Opcode bits: `[4]` = two-word, `[3:2]` = class, `[1:0]` = variant.

| Opcode | Group name | Class `[3:2]` | Words | FUNC → Instruction |
| --- | --- | :---: | :---: | --- |
| `00000` | SYS | 00 | 1 | `000` NOP, `001` HLT, `010` SETC |
| `00001` | IO | 00 | 1 | `000` OUT, `111` IN |
| `00100` | ALU | 01 | 1 | `000` ADD, `001` SUB, `010` INC, `100` AND, `101` NOT, `111` MOV |
| `00101` | CMP | 01 | 1 | `001` CMP (SUB without writeback) |
| `00110` | SWAP | 01 | 1 | `111` SWAP (expanded into MOV + MOVS) |
| `00111` | MOVS | 01 | 1 | `111` MOVS (MOV with forwarding from the previous instruction disabled) |
| `01000` | STACK | 10 | 1 | `000` POP, `001` PUSH |
| `01100` | CTRL | 11 | 1 | `000` RET, `010` RTI |
| `10100` | ALUI | 01 | 2 | `000` IADD, `011` SHL, `110` SHR, `111` LDM |
| `11000` | MEMD | 10 | 2 | `000` LDD, `001` STD |
| `11100` | BR | 11 | 2 (1 when `INT` = 1) | `000` JZ, `010` JN, `100` JC, `110` JMP, `111` CALL; with `INT` = 1 (`FUNC` = `111`): INT / HWINT |

Pairs that differ only in `opcode[4]` (same class, same FUNC meaning): ALU / ALUI, STACK / MEMD, CTRL / BR.

### 1.2 Complete Instruction Encoding Table

Every instruction uses the same first-word layout (see section 2.1):
`OPCODE[5] | A[3] | B[3] | D[3] | RESERVED[12] | IDX[1] | HW[1] | INT[1] | FUNC[3]`.
`-` = unused field (encode `000`). `INT`, `HW`, `IDX` are `0` for every instruction except the three interrupt rows.

| Instruction | Words | Opcode | A `[26:24]` | B `[23:21]` | D `[20:18]` | FUNC |
| --- | :---: | :---: | --- | --- | --- | :---: |
| **One Operand** | | | | | | |
| NOP | 1 | `00000` | - | - | - | `000` |
| HLT | 1 | `00000` | - | - | - | `001` |
| SETC | 1 | `00000` | - | - | - | `010` |
| NOT Rdst | 1 | `00100` | Rdst | - | Rdst | `101` |
| INC Rdst | 1 | `00100` | Rdst | - | Rdst | `010` |
| OUT Rsrc | 1 | `00001` | - | Rsrc | - | `000` |
| IN Rdst | 1 | `00001` | - | - | Rdst | `111` |
| **Two Operands** | | | | | | |
| MOV Rdst, Rsrc | 1 | `00100` | - | Rsrc | Rdst | `111` |
| SWAP Rsrc, Rdst | 1 | `00110` | - | Rsrc | Rdst | `111` |
| MOVS Rdst, Rsrc (internal) | 1 | `00111` | - | Rsrc | Rdst | `111` |
| CMP Rsrc1, Rsrc2 | 1 | `00101` | Rsrc1 | Rsrc2 | - | `001` |
| **Three Operands** | | | | | | |
| ADD Rdst, Rsrc1, Rsrc2 | 1 | `00100` | Rsrc1 | Rsrc2 | Rdst | `000` |
| SUB Rdst, Rsrc1, Rsrc2 | 1 | `00100` | Rsrc1 | Rsrc2 | Rdst | `001` |
| AND Rdst, Rsrc1, Rsrc2 | 1 | `00100` | Rsrc1 | Rsrc2 | Rdst | `100` |
| **Register + Immediate / Offset** | | | | | | |
| IADD Rdst, Rsrc, Imm | 2 | `10100` | Rsrc | - | Rdst | `000` |
| SHL Rdst, Imm | 2 | `10100` | Rdst | - | Rdst | `011` |
| SHR Rdst, Imm | 2 | `10100` | Rdst | - | Rdst | `110` |
| LDM Rdst, Imm | 2 | `10100` | - | - | Rdst | `111` |
| LDD Rdst, Offset(Rsrc) | 2 | `11000` | Rsrc (base) | - | Rdst | `000` |
| STD Rsrc1, Offset(Rsrc2) | 2 | `11000` | Rsrc2 (base) | Rsrc1 (data) | - | `001` |
| **Memory Operations** | | | | | | |
| PUSH Rsrc | 1 | `01000` | - | Rsrc | - | `001` |
| POP Rdst | 1 | `01000` | - | - | Rdst | `000` |
| **Branch and Change of Control** | | | | | | |
| JZ Imm | 2 | `11100` | - | - | - | `000` |
| JN Imm | 2 | `11100` | - | - | - | `010` |
| JC Imm | 2 | `11100` | - | - | - | `100` |
| JMP Imm | 2 | `11100` | - | - | - | `110` |
| CALL Imm | 2 | `11100` | - | - | - | `111` |
| INT index | 1 | `11100` | - | - | - | `111` (`INT`=1, `HW`=0, `IDX`=index) |
| HWINT (internal, hardware interrupt) | 1 | `11100` | - | - | - | `111` (`INT`=1, `HW`=1, `IDX`=0) |
| RET | 1 | `01100` | - | - | - | `000` |
| RTI | 1 | `01100` | - | - | - | `010` |

### 1.3 CALL / Interrupt Group (opcode `11100`, FUNC `111`)

CALL, software INT and the hardware interrupt are the same instruction with different control bits. All of them take their jump target through the ID F2 Immediate DEMUX → `Jump or Call` path and push a return address on the stack in MEM. For 1-word `INT`/`HWINT`, `INT UNIT` redirects `F1` to `M[vector]` so the vector target arrives in `F2` (`Mem.ReadData`) on the exact cycle `INT`/`HWINT` is in `IF/ID` (replacing Word 2).

| Instruction | `IDX` `[5]` | `HW` `[4]` | `INT` `[3]` | FUNC | Words in Mem | Target of PC (via F2 Immediate DEMUX) | What is pushed | Word 1 |
| --- | :---: | :---: | :---: | :---: | :---: | --- | --- | --- |
| CALL Imm | 0 | 0 | 0 | `111` | 2 | Imm (word 2 at `PC+1`) | `PC + 2` | `0xE0000007` |
| INT 0 | 0 | 0 | 1 | `111` | 1 | `M[2]` (via `INT UNIT`) | `PC + 1` + flags | `0xE000000F` |
| INT 1 | 1 | 0 | 1 | `111` | 1 | `M[3]` (via `INT UNIT`) | `PC + 1` + flags | `0xE000002F` |
| HWINT | 0 | 1 | 1 | `111` | 1 | `M[1]` (via `INT UNIT`) | `PC` + flags | `0xE000001F` |

- `INT` (bit 3) = call-or-interrupt: 0 = CALL, 1 = interrupt.
- `HW` (bit 4) = software-or-hardware: 0 = software INT, 1 = hardware interrupt (injected by the fetch stage when `INTR.IN` is asserted; it is never written in a program).
- `IDX` (bit 5) = software vector index. It is a bit that no other instruction uses, and it is ignored when `HW` = 1.
- Vector address = `{~HW, HW OR IDX}`: hardware → `01` (address 1), INT 0 → `10` (address 2), INT 1 → `11` (address 3).

## 2. Instruction Format

### 2.1 Universal Layout

All instructions share one layout, and each instruction simply leaves some fields unused. This replaces the separate F1-F8 formats.

**Word 1 (always present, 32 bits)**

| Bits | `[31:27]` | `[26:24]` | `[23:21]` | `[20:18]` | `[17:6]` | `[5]` | `[4]` | `[3]` | `[2:0]` |
| --- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Field | OPCODE | A | B | D | RESERVED (0) | IDX | HW | INT | FUNC |

`INT`, `HW` and `IDX` sit directly above FUNC and are 0 in every instruction except INT and HWINT.

**Word 2 in memory (only if `opcode[4] = 1` and `INT = 0`; for `INT = 1`, `INT UNIT` supplies `M[vector]` into `F2`)**

| Bits | `[31:0]` |
| --- | :---: |
| Field | IMM32 / OFFSET / TARGET |

Word 2 is carried directly from `Mem.ReadData[31:0]` through the F2 Immediate DEMUX as a full 32-bit `imm32` (no hardware `SignExtend` block; branch/CALL targets and `LDD`/`STD` addresses use the low 12 bits for 4K-word memory).

### 2.2 Register-Field Roles

The roles are tied to datapath ports rather than to each instruction:

| Field | Role | Hardware it feeds |
| --- | --- | --- |
| A `[26:24]` | First operand / address base | Register-file read port 1 → ALU input A, or EX2 address adder (LDD/STD base) |
| B `[23:21]` | Second operand / store or output data | Register-file read port 2 → ALU input B, `StoreData` (STD, PUSH), `OUT.PORT` |
| D `[20:18]` | Destination | Write address carried down the pipeline to WB, always taken directly from `Inst[20:18]` |

Rules for the assembler:

- Single-register read-modify-write instructions (**NOT, INC, SHL, SHR**) put `Rdst` in **both A and D**.
- For instructions with an immediate (IADD, LDM, SHL, SHR, LDD, STD), ALU input B (or the address adder's second input) is the immediate (`ALUSrc = opcode[4]`).
- Unused fields are encoded `000`, and `INT`/`HW`/`IDX` are `0` except in INT.

| Instruction | A `[26:24]` | B `[23:21]` | D `[20:18]` |
| --- | --- | --- | --- |
| ADD / SUB / AND | Rsrc1 | Rsrc2 | Rdst |
| NOT / INC | Rdst | - | Rdst |
| MOV / SWAP / MOVS | - | Rsrc | Rdst |
| CMP | Rsrc1 | Rsrc2 | - |
| IADD | Rsrc | - (Imm) | Rdst |
| SHL / SHR | Rdst | - (Imm) | Rdst |
| LDM | - | - (Imm) | Rdst |
| LDD | Base Rsrc | - (Offset) | Rdst |
| STD | Base Rsrc2 | Data Rsrc1 | - |
| PUSH | - | Rsrc | - |
| POP | - | - | Rdst |
| OUT | - | Rsrc | - |
| IN | - | - | Rdst |

### 2.3 Register Encoding

| Register | Binary Encoding |
| --- | :---: |
| R0 | `000` |
| R1 | `001` |
| R2 | `010` |
| R3 | `011` |
| R4 | `100` |
| R5 | `101` |
| R6 | `110` |
| R7 | `111` |

## 3. FUNC Encodings

### 3.1 ALU FUNC (used by opcodes ALU, CMP, SWAP, MOVS, ALUI)

The FUNC field is sent to the ALU as its operation select.

| FUNC | ALU operation | Z, N updated | C updated | Used by |
| :---: | --- | :---: | :---: | --- |
| `000` | A + B | yes | yes | ADD, IADD |
| `001` | A − B | yes | yes | SUB, CMP |
| `010` | A + 1 | yes | yes | INC |
| `011` | A << B | yes | yes | SHL |
| `100` | A AND B | yes | no | AND |
| `101` | NOT A | yes | no | NOT |
| `110` | A >> B | yes | no | SHR |
| `111` | pass B | no | no | MOV, SWAP, MOVS, LDM, IN |

- **Flag edge cases (`src/alu.vhd`):** `Z` = result is all zeros, `N` = `result[31]`. For `SUB`/`CMP`, `C` is the raw adder carry-out of `A + ~B + 1` (`C = 1` means **no borrow**, i.e. `A >= B` unsigned; `A - B` with `A < B` gives `C = 0`). `INC` of `0xFFFFFFFF` gives `Z = 1, C = 1`. `SHL` takes the amount from `B[4:0]`; `C` is the last bit shifted out, and a shift by `0` gives `C = 0` and the value unchanged. `SHR` is logical, and the ALU drives `C = 0` whenever `FUNC[2] = 1` (the control unit never writes it). `PASS B` reports `Z`/`N` of `B` but the control unit does not write them. **Confirm the `SUB`/`CMP` carry polarity with the TA.**
- **C update enable = `~FUNC[2]`**, and **Z/N update enable = `FUNC != 111`**. The flag-write logic is therefore 2 gates and needs no per-instruction table.
- `PASS B` makes MOV, MOVS, LDM and IN the same ALU operation (B is a register for MOV/MOVS, the immediate for LDM, or `IN.PORT` for IN), and none of them touches the flags.
- CMP has FUNC = SUB; the opcode (`00101`) only turns off register write-back.
- `SHL`/`SHR` FUNC values in the ALU opcode (`00100`) and `SUB`/`INC`/`AND`/`NOT` FUNC values in ALUI (`10100`) are legal for the hardware but are never emitted.

### 3.2 ALU-class variants (`opcode[1:0]` with `opcode[3:2]` = `01`)

| `opcode[1:0]` | Opcode (one-word) | Meaning |
| :---: | :---: | --- |
| `00` | `00100` | Normal ALU operation, writes Rdst |
| `01` | `00101` | CMP: flags only, no register write |
| `10` | `00110` | SWAP: expanded by the control unit into MOV + MOVS |
| `11` | `00111` | MOVS: like MOV, but ALU-to-ALU forwarding from the immediately preceding instruction is disabled |

### 3.3 Memory-group FUNC (STACK, MEMD)

| FUNC | STACK (`01000`) | MEMD (`11000`) |
| :---: | --- | --- |
| `000` | POP (read) | LDD (read) |
| `001` | PUSH (write) | STD (write) |

### 3.4 Control-flow FUNC (BR, CTRL)

| FUNC | BR (`11100`) | CTRL (`01100`, one-word) |
| :---: | --- | --- |
| `000` | JZ (select Z) | RET |
| `010` | JN (select N) | RTI |
| `100` | JC (select C) | - |
| `110` | JMP (select constant 1) | - |
| `111` | CALL, or interrupt when `INT` = 1 (select constant 1, push) | - |

- BR: `FUNC[2:1]` is the flag-mux select (`00` Z, `01` N, `10` C, `11` always); `FUNC[0]` = push the return address (CALL and interrupts).
- CTRL: `FUNC[0] = 0` (pop PC); `FUNC[1] = 1` → RTI (also restore flags).

### 3.5 SYS and IO FUNC

| FUNC | SYS (`00000`) | IO (`00001`) |
| :---: | --- | --- |
| `000` | NOP | OUT |
| `001` | HLT | - |
| `010` | SETC | - |
| `111` | - | IN |

## 4. Control Unit Derivation

Notation: `op4..op0` = `Inst[31:27]`, `F2..F0` = `Inst[2:0]`, `INT/HW/IDX` = `Inst[3]/Inst[4]/Inst[5]`.

**Class decode**

| Signal | Equation |
| --- | --- |
| IsSYS | `op[4:0] = 00000` |
| IsIO | `op[4:0] = 00001` |
| IsALU | `~op3 & op2` (opcodes `x01xx`: ALU, CMP, SWAP, MOVS, ALUI) |
| IsMEM | `op3 & ~op2` (opcodes `x10xx`: STACK, MEMD) |
| IsCTL | `op3 & op2` (opcodes `x11xx`: CTRL, BR) |

**Control signals**

| Signal | Equation | Note |
| --- | --- | --- |
| `Imm32` (consume F2 word as immediate/target) | `op4` | True for all 2-word instructions AND `INT`/`HWINT` (which read `M[vector]` into F2); gated by `NOT F2_invalid` for the F2 Immediate DEMUX, and `AND F2_invalid` drives `W8_IMM32` |
| `ALUSrc` | `op4` | Direct bit |
| ALU operation | `FUNC` | Direct bits |
| `HLT` | `IsSYS & F0` | |
| `SETC` | `IsSYS & F1` | Sets C |
| `OutOp` | `IsIO & ~F0` | |
| `InOp` | `IsIO & F0` | Selects `IN.PORT` onto ALU input B in EX1 (`PASS B`, `FUNC = 111`) |
| `CMP` | `IsALU & ~op1 & op0` | |
| `SWP` | `IsALU & op1 & ~op0` | Splits into MOV + MOVS |
| `MOVS` | `IsALU & op1 & op0` | Also the "disable ALU-to-ALU forwarding" signal |
| `RegWrite` | `(IsALU & ~CMP) OR InOp OR (IsMEM & ~F0)` | |
| `FlagWrite` | `IsALU & ~(F2 & F1 & F0)` | Z and N write enable |
| `CarryWrite` | `(IsALU & ~F2) OR SETC` | C write enable (SETC forces C = 1) |
| `MemRead` | `(IsMEM & ~F0) OR (IsCTL & ~op4 & ~F0)` | POP, LDD, RET, RTI |
| `MemWrite` | `(IsMEM OR IsCTL) & F0` | PUSH, STD, CALL, INT, HWINT |
| `MemOp` | `MemRead OR MemWrite` | Single structural-hazard signal (fetch vs memory) |
| `MemToReg` | `IsMEM & ~F0` | POP, LDD (also the load-use hazard flag) |
| `StackOp` | `(IsMEM & ~op4) OR (IsCTL & (~op4 OR F0))` | PUSH, POP, RET, RTI, CALL, INT, HWINT |
| `Jump or Call` | `IsCTL & op4 & (F2 & F1)` | `JMP`, `CALL`, `INT`, `HWINT`; resolved in **Decode (ID)** (gated by `NOT F2_invalid`) |
| `CondJump` (`Branch` in EX2) | `IsCTL & op4 & ~(F2 & F1)` | `JZ`, `JN`, `JC`; resolved in **EX2** via `mux4(Z, N, C, 0)[F2:F1]` |
| `CALL` | `IsCTL & op4 & F0 & ~INT` | Selects `PC+2` stack push |
| `Interrupt` | `INT` | Direct bit, no decode (`PushFlags` and vector lookup) |
| `HWINT` / `SWINT` | `INT & HW` / `INT & ~HW` | `HWINT` pushes `PC`; `SWINT` pushes `PC+1` |
| `PushFlags` | `INT` | Flags are saved on interrupts only |
| `TargetFromVector` | `INT` | `INT UNIT` fetches `M[vector]` into `F2` (`Mem.ReadData`) for the F2 Immediate DEMUX |
| `VectorAddr[1:0]` | `{~HW, HW OR IDX}` | 1 = hardware, 2/3 = INT 0/1 |
| `RET/RTI` (load PC from stack) | `IsCTL & ~op4 & ~F0` | Derived in EX2: `RTI = EX1/EX2.RET/RTI & F1` (restores CCR in `MEM/WB`) |
| `ReadA` / `ReadB` | `CU` → Hazard Detection Unit | `ReadA = (IsALU & ~(F2 & F1 & F0)) OR (IsMEM & op4)`; `ReadB = (IsALU & ~op4 & ((~F1 & ~(F2 & F0)) OR (F1 & F0))) OR (IsMEM & F0) OR OutOp` | Qualifies 3-stage Load-Use hazard (`ID/EX1`, `EX1/EX2`, `EX2/MEM`) so unused `000` fields never false-stall on `R0` loads |

## 5. Why This Makes the Pipeline Easier

- **Fetch / IF-ID (2-stage F1/F2):** `op4` tells the front end (`Imm32 And not F2invalid`) to route Word 2 (or `M[vector]` for `INT`/`HWINT`) from `F2` via the F2 Immediate DEMUX, and `W8_IMM32 = op4 AND F2_invalid` stalls `IF/ID` for 1 cycle if `EX2/MEM.MemoryOP` delayed the fetch.
- **Forwarding unit:** it always compares `ID/EX.A`, `ID/EX.B` against `EX/MEM.D`, `MEM/WB.D` (with priority `EX1/EX2 > EX2/MEM > MEM/WB`, and `EX1/EX2` / `EX2/MEM` suppressed when `MemToReg = 1`). There are no per-instruction field muxes, and the write address is just three bits carried down the pipe. `MOVS` masks only `EX1/EX2` forwarding from its MOV partner (preserving `EX2/MEM` and `MEM/WB` forwarding). `IN` runs in EX1 via `PASS B` (`FUNC = 111`), so `IN` forwards from `EX1/EX2` with 0 stalls.
- **ALU / EX1:** `FUNC` goes into the ALU as-is, and flag enables come from `FUNC[2]` and `FUNC == 111` (`FlagWrite = IsALU & ~(F2 & F1 & F0)`, `CarryWrite = (IsALU & ~F2) OR SETC`, `SETC = IsSYS & F1`), gated by `NOT ConditionalJump` when EX2 clears a branch flag. `CCR REG` feeds the EX2 Branch Condition MUX and `EX2/MEM.CCR` directly (not latched inside `EX1/EX2`), and `MEM/WB.RTI` restores `CCR[2:0]` from `Mem.ReadData[31:29]`. *(In VHDL `src/`, EX1 shares one 33-bit adder/subtractor + one barrel shifter and collapses `ALUSrc`/`InOp` into one 3-way Port B priority MUX `IN.PORT > imm32 > FwdB`.)*
- **Decode & EX2 (12-bit address & shared MEM arithmetic):** Unconditional `JMP`, `CALL`, `INT`, and `HWINT` resolve early in **Decode (ID)** using `Jump or Call` and the F2 Immediate DEMUX immediate/vector output (`F2[11:0]` → `PC[11:0]`), while conditional `JZ`, `JN`, `JC` resolve in **EX2** using `FUNC[2:1]` directly into `mux4(Z, N, C, 0)` (higher priority than ID jumps) and clear the tested `Z`/`N`/`C` bit in `CCR REG` when taken. `ID/EX1.imm32` stays 32-bit for EX1 ALU ops, then `[11:0]` of `ReadData1(Forwarded)` & `imm32` are sliced into `EX1/EX2` for the 12-bit EX2 `ADDER` (`LDD`/`STD` base + offset, store data always on port B) and branch target; `SP` add/sub and `StoreData` (`PC+{2|1|0}` before 2:1 StoreData MUX driven by `CALL OR INT`, zero-extending `(31 downto 12 => '0') & PC`, never sign-extending) use shared 12-bit adders (`-200` FFs total; schematic unchanged as logical view).
- **Interrupts & `INT UNIT`:** `INT UNIT` inspects `F2_Inst[5:3]` (plus `IF/ID.Inst[5:3]` when `F2_invalid = 1` for `MemoryOP` retry) and redirects `F1` to `M[1/2/3]` so `M[vector]` arrives in `F2` right as `INT`/`HWINT` enters Decode, reusing the F2 Immediate DEMUX + `Jump or Call`. `Inject HWINT` fires only on clean F2 cycles (`Pending Flag & ~HWINT EXIST & ~F2_invalid & ~Imm32`), and `HWINT PENDING FF` is cleared (`REST`) only when `EX2/MEM.HWINT` commits in MEM so flushed interrupts auto-re-inject.
- **Structural hazard:** `MemOp` covers every instruction that uses the memory (PUSH, POP, LDD, STD, CALL, INT, HWINT, RET, RTI), so fetch yields to memory with one signal.
- **Load-use hazard:** `MemToReg` (= `LDD`/`POP`) across all three pre-WB stages (`ID/EX1`, `EX1/EX2`, `EX2/MEM`) stalls `IF/ID` (`Stall_ID`) when matched against `IF/ID.A`/`IF/ID.B` qualified by `ReadA`/`ReadB`, because `LDD`/`POP` calculates its address in EX2 and reads synchronous M10K `Mem` in MEM (data is available for forwarding only at `MEM/WB`).
- **RET / RTI drain:** while `RET` or `RTI` travels `IF/ID → ID/EX1 → EX1/EX2 → EX2/MEM`, HDU-only `RET/RTI_in_pipe` (`CU | ID/EX1 | EX1/EX2 | EX2/MEM` `RET/RTI`) flushes the IF/ID Flush MUX to `NOP` (clearing `IF/ID.Instruction[4:3]` so any pending `HWINT` waits safely until after return without needing an extra `INT UNIT` gate) until `MEM/WB.RET` loads `M[SP+1]` into `PC` and sets `F2_flush`.
- **Flush / bubble:** a bubble is all-zero control, the same as NOP, so flush = clearing the control bits of the pipeline register (`EX2/MEM` and `MEM/WB` only flush on `RST`, and `MEM/WB.Enable = '1'` permanently so synchronous M10K `Mem.ReadData` stays in lockstep without a redundant 32-bit `MEM/WB` data register — intentionally asymmetric with 2-stage Fetch `F1+F2→IF/ID`, where `IF/ID` must freeze/isolate `EX2/MEM.MemoryOP`).
- **WB / RegFile half-cycle timing & RTI PC slice:** `RegFile` writes on `falling_edge(clk)` and reads combinationally into `ID/EX1` ("write in 1st half, read in 2nd half"), resolving the 4-instruction WB-to-ID read-after-write hazard without bypass MUXes; on `RTI`/`RET`/Reset, 12-bit `PC[11:0]` loads `Mem.ReadData[11:0]` directly (automatically ignoring `CCR` in `[31:29]` while `MEM/WB.RTI` restores `CCR[2:0]` from `Mem.ReadData[31:29]`; zero-extend only if widening to 32 bits).
- **Global Reset (`RST_FSM` `Wait_M0 → Load_PC → RUN`):** Because synchronous M10K `Mem` takes 1 clock edge from `Mem.Address = 0` to `Mem.ReadData = M[0]`, `RST_FSM` extends any external `reset` pulse (`rst = '0'` in VHDL) across 2 clock edges (`Wait_M0` holds `Mem.Address = 0` so `Mem` reads `M[0]`, then `Load_PC` keeps `RST_eff = 1` so synchronous-load `PC` latches `M[0]` via the Reset PC Load MUX while `F2_Flush = 1` discards `M[0]` before execution starts at `M[M[0]]`).
- **SWAP:** `SWAP Rsrc, Rdst` executes as `MOV Rdst, Rsrc` on cycle 1 while the SWAP/MOVS Injection MUX injects `MOVS Rsrc, Rdst` (opcode `00111`, B and D fields exchanged from `IF/ID`) into `IF/ID` for cycle 2. MOVS reads the old value of Rdst without ALU-to-ALU forwarding from the MOV, and the front end re-fetches `PC_F2` unless `F2_invalid = 1` (where `Flush_IF_ID` is gated with `NOT IS_SWP?` so `MOVS` enters `IF/ID` seamlessly).

## 6. Encoding Examples

| Instruction | Word 1 | Word 2 |
| --- | --- | --- |
| `NOP` | `0x00000000` | - |
| `ADD R3, R1, R2` | `0x214C0000` (`00100 001 010 011 ...000`) | - |
| `MOVS R1, R2` (Rdst = R1, Rsrc = R2) | `0x38440007` | - |
| `LDD R2, 5(R1)` | `0xC1080000` | `0x00000005` |
| `STD R4, 8(R5)` | `0xC5800001` | `0x00000008` |
| `JMP 0x100` | `0xE0000006` | `0x00000100` |
| `CALL 0x100` | `0xE0000007` | `0x00000100` |
| `INT 0` | `0xE000000F` | - |
| `INT 1` | `0xE000002F` | - |
| `HWINT` (hardware injected) | `0xE000001F` | - |

## 7. Reserved Opcodes

All opcodes not listed in section 1.1 are **reserved** and must not be emitted by the assembler: `00010`, `00011`, `01001`-`01011`, `01101`-`01111`, `10000`-`10011`, `10101`-`10111`, `11001`-`11011`, `11101`-`11111`.

## 8. Notes and Points to Confirm

- **Hazard qualification:** implemented in `CU` + Hazard Detection Unit via `ReadA` / `ReadB` gating across `ID/EX1`, `EX1/EX2`, and `EX2/MEM`, so unused `000` fields never cause false Load-Use stalls after `LDD`/`POP` into `R0`.
- **SHR carry:** the spec lists C only for SHL (the register list says shifts may change C). The table above follows the instruction list (SHR changes Z/N only), so confirm with the TA. If SHR must update C, swap the FUNC codes so that `FUNC[2]` still equals "no carry".
- **Immediate / LDM width:** The project spec defines 16-bit immediates (`Imm<15:0>`), whereas the current schematic passes Word 2 directly as a full 32-bit `imm32` with no hardware `SignExtend` block. *(If 16-bit sign-extension is added in VHDL later, insert one `SignExtend` on the F2 Immediate DEMUX → `imm32`.)*
- **Saved flags:** the spec preserves flags for interrupts, and CALL does not push them. This design pushes flags only when `INT` = 1 and restores them with RTI.
- **Changes from the previous table:** MOVS now has its own opcode (`00111`); `INT`, `HW` and `IDX` bits were added above FUNC in every instruction word; INT moved from the CTRL opcode into the CALL opcode as a one-word variant, and HWINT was added as the hardware-injected interrupt instruction; INT's index moved from `FUNC[2]` to `IDX` (bit 5).
