# Architecture Documentation (Living Spec)

> **Source of truth:** [instructions.md](../instructions/instructions.md) + architecture review of [Diagram.drawio.xml](design/Diagram.drawio.xml) (canonical schematic).  
> **Status:** **Confirmed** across all 7 sections (ISA, Fetch, Decode, EX1, EX2, MEM, WB & `RST_FSM` Global Reset).

---

## 1. Global ISA & Control Conventions (Confirmed)

The schematic follows the re-encoded ISA in [instructions.md](../instructions/instructions.md):

- **Universal Word 1 Layout (32-bit):**
  `OPCODE[31:27] | A[26:24] | B[23:21] | D[20:18] | RESERVED[17:6] | IDX[5] | HW[4] | INT[3] | FUNC[2:0]`
- **Fixed Register Slots (No `RegDst` MUX):**
  - `A[26:24]` → `RegFile.ReadReg1` (ALU operand A / `LDD`/`STD` base)
  - `B[23:21]` → `RegFile.ReadReg2` (ALU operand B / `STD`/`PUSH` data / `OUT` source)
  - `D[20:18]` → `WriteAddress` carried directly down `ID/EX1 → EX1/EX2 → EX2/MEM → MEM/WB`
  - EX1 `OUT Port` is fed directly via Port B (`ReadData2(Forwarded)`).
- **Direct `FUNC` Control (No `ALUOP[1:0]` / `ALU Control` / `JMPType`):**
  - `FUNC[2:0]` drives the EX1 ALU directly.
  - `FUNC[2:1]` drives the EX2 Branch Condition MUX directly (`JMPType` removed).
- **Stack Control (`StackOp` + `FUNC[0]` instead of `StackOpType[1:0]`):**
  - `StackOp = (IsMEM & ~op4) OR (IsCTL & (~op4 OR F0))` enables SP update and selects `SP` over the EX2 calculated address.
  - `FUNC[0]` selects direction directly: `0` = stack read (`SP + 1` for `POP`, `RET`, `RTI`), `1` = stack write (`SP - 1` for `PUSH`, `CALL`, `INT`, `HWINT`).

---

## 2. Fetch Stage — F1/F2 Timing, Stall Recovery, Flush & `INT UNIT` (Confirmed)

> Detailed module docs: [control_unit.md](../units/control_unit.md) · [hazard_detection_unit.md](../units/hazard_detection_unit.md) · [forwarding_unit.md](../units/forwarding_unit.md) · [int_unit.md](../units/int_unit.md) · [hlt_fsm.md](../units/hlt_fsm.md) · [pipeline_registers.md](../registers/pipeline_registers.md) · [instruction_flows.md](../instructions/instruction_flows.md) · [hazards.md](hazards.md)

### 2.1 Two-Stage Fetch (`F1` before `Mem`, `F2` after synchronous `Mem`)
Because `Mem` is a synchronous M10K RAM, data appears one cycle after `Mem.Address` is driven:
- **F1:** `PC` drives `Mem.Address` (via the Vector Address, Memory Address Source, and Reset Address MUXes), while `PC_F2` latches that address for F2 when `PC_F2 Enable = 1`.
- **F2:** `Mem.ReadData` outputs the fetched word one cycle later alongside `PC_F2`, passing through the F2 Immediate DEMUX (`Imm32`) → HWINT Injection MUX (`Inject HWINT`) → SWAP/MOVS Injection MUX (`SWP → MOVS`) → IF/ID Flush MUX (`Flush → NOP`) into `IF/ID`.

### 2.2 `F2_invalid`, Re-Fetch on Stall (`PC_F2`), and `F2_flush` (Confirmed)
- **Single DEMUX:** Only the F2 Immediate DEMUX (`Imm32`) and IF/ID Flush MUX sit before `IF/ID`.
- **1-bit `f2 Flush FF` & `F2 Invalid` OR:**
  - `f2 Flush FF` sits next to `PC_F2`, presets to **`1`** on `RST` (squashing `M[0]` after reset), and captures `D = Redirect_Active OR ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)`.
  - `F2_invalid = MEM/WB.MemOP OR F2_Flush`.
  - **`F2_invalid` gates the IF/ID Flush MUX (`IF/ID` flush only — never `ID/EX1` or `EX1/EX2`), the F2 Immediate DEMUX (`Imm32 And not F2invalid = op4 AND NOT F2_invalid`), and the Decode Jump/Call Gate (`not F2 Invalid` gating `CU`'s direct `JUMP or CALL` signal).**
- **2-word instruction / interrupt colliding with `F2_invalid` (`W8_IMM32`):**
  - Because `INT`/`HWINT` share `Imm32 = op4` (see §2.3), when any `op4 = 1` instruction (`IADD`, `SHL`, `SHR`, `LDM`, `LDD`, `STD`, `JZ`, `JN`, `JC`, `JMP`, `CALL`, `INT`, `HWINT`) is in `IF/ID` while `F2_invalid = 1` (e.g., `EX2/MEM.MemoryOP` stole `Mem` when Word 2 or `M[vector]` should have been fetched), `CU` asserts **`W8_IMM32 = op4 AND F2_invalid`** to the Hazard Detection Unit (`Stall_ID`), holding `IF/ID` (`Not Stall_ID`) and stalling `PC` for 1 cycle until Word 2 / `M[vector]` arrives in `F2`.
- **Re-fetch on stall / `SWP` (`PC_F2`):**
  - During `Stall_ID` or `IS_SWP?`, `ID/EX1` stays enabled (receiving a `NOP` bubble on `Stall_ID`, or `MOV` on `SWP`).
  - The 2:1 PC Re-fetch MUX between `+1` and the Jump MUX selects `PC_F2` on `Not PC_F2 Enable = (Stall_ID OR IS_SWP?) AND NOT F2_invalid`, while `PC_F2.EN = PC_F2 Enable = NOT ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)` holds `PC_F2` across multi-cycle stalls.
- **Register Enables & Redirect Priority:**
  - `Redirect_Active = RST OR MEM/WB.RET OR ConditionalJump OR UnConditionalJump/Call`.
  - `PC_EN = HLT_PC_EN AND (NOT EX2/MEM.MemoryOP OR Redirect_Active OR ((Stall_ID OR IS_SWP?) AND NOT F2_invalid))` (PC Enable Gate, with `RST` resetting `HLT_PC_EN = 1`).
  - `IF/ID_EN = HLT_EN AND Not Stall_ID` (IF/ID Enable Gate).
  - **Branch flush vs `Redirect_Active`:** The Jump/Branch Redirect OR (`ConditionalJump OR UnConditionalJump/Call`) feeds the Hazard Detection Unit purely for `Redirect_Active` (`F2_flush` and `PC_EN` override), whereas **`ConditionalJump` alone** triggers the combinational `IF/ID` + `ID/EX1` + `EX1/EX2` flush.

### 2.3 `INT UNIT` — "INT-as-CALL" & Instruction Path Guard (Confirmed)
- **Design Principle:** `INT 0`, `INT 1`, and `HWINT` (`opcode = 11100`, `FUNC = 111`, `INT = 1`) reuse the `CALL` datapath (`Imm32 = op4`, F2 Immediate DEMUX → `UnConditional Immediate` → `Jump or Call` in Decode), except their "Word 2 target" comes dynamically from vector memory `M[1/2/3]` via `INT UNIT` instead of `M[PC+1]`.
- **Inputs:**
  - `Instruction[5:3]` (`F2_Inst[5:3]`: `{IDX, HW, INT}`) tapped after the IF/ID Flush MUX, before `IF/ID`.
  - `IF/ID Instruction[5:3]` for retrying vector lookup on `MemoryOP` collisions.
  - `Pending Flag` from `HWINT PENDING FF` (latched from external `HW INT`).
  - `HWINT EXIST` from `HWINT OR` (`IF/ID | ID/EX1 | EX1/EX2 | EX2/MEM`).
  - `EX2/MEM HWINT` to confirm hardware-interrupt commit in MEM.
  - `F2 Invalid` and `Imm32 And not F2invalid`.
- **Outputs & Logic:**
  - **`Inject HWINT` (→ HWINT Injection MUX):** `Pending Flag AND NOT HWINT EXIST AND NOT F2_invalid AND NOT Imm32` injects constant `HWINT` (`0xE000001F`) only on a clean F2 instruction boundary (never overwriting Word 2 or firing on invalid F2).
  - **`REST` (→ `HWINT PENDING FF`):** driven by **`EX2/MEM.HWINT`**, so `HWINT PENDING FF` stays set until `HWINT` commits in MEM — if a branch flush squashes `HWINT` earlier, it automatically re-injects.
  - **`ISINT?` (→ Vector Address MUX):** `F2_Inst[3] OR (IF/ID.Inst[3] AND F2_invalid)`.
  - **`INT INDEX` (→ Vector Address MUX):** selects `{~HW, HW OR IDX}` (`1` = `HWINT`, `2` = `INT 0`, `3` = `INT 1`) from `IF/ID.Inst[5:4]` when `IF/ID.Inst[3] AND F2_invalid` is retrying, else from `F2_Inst[5:4]`. When `EX2/MEM.MemoryOP` steals `Mem` during `F2`, `W8_IMM32` stalls `IF/ID` and `INT UNIT` retries `M[vector]` until `Mem` is free.
  - `HWINT` is derived in Decode as `IF/ID.Instruction[4] AND IF/ID.Instruction[3]` after the IF/ID Flush MUX and SWAP/MOVS Injection MUX, feeding `ID/EX1.HWINT` and `HWINT OR` so flushed/swapped cycles never carry a ghost `HWINT = 1`.

### False-Trigger Guard on `Instruction[5:3]`
Because `Mem` is Von-Neumann, `Mem.ReadData` also carries non-instruction words whose bit `3` can be `1`:
1. **Two-word immediate/offset (`Imm32 And not F2invalid = 1`):** The F2 Immediate DEMUX routes Word 2 to the immediate path and **forces `0` (`NOP`)** onto the instruction path.
2. **Invalid F2 (`F2_invalid = MEM/WB.MemOP OR F2_Flush`) or branch flush:** The IF/ID Flush MUX **flushes the `IF/ID` input to `NOP` (`0`)**.

Therefore, `F2_Inst[5:3]` only ever sees a valid Word 1 (where the assembler guarantees `Inst[3] = 0` for all non-interrupt instructions), an injected `HWINT`, or `0x00000000` — preventing `Mem.ReadData` data/immediates from false-triggering `ISINT?`.

---

## 3. Decode Stage (`IF/ID`, `RegFile`, `CU`, `SWAP/MOVS`, `HLT FSM`, Hazard Detection Unit) (Confirmed)

### 3.1 `SWAP` → `MOV` + `MOVS` Expansion (SWAP/MOVS Injection MUX, Confirmed)
- **Datapath Wiring:**
  - `IF/ID.Inst[23:18]` (`B, D`) is tapped off the `IF/ID` instruction bus, swapped, and merged with the constant `MOVS` opcode/func stub feeding the SWAP/MOVS Injection MUX.
  - Constructed 32-bit `MOVS` word: `"00111" & "000" & IF/ID.D[20:18] & IF/ID.B[23:21] & "000000000000000" & "111"` (exchanging `B` and `D`).
- **Execution & Hazard Rules:**
  - Cycle 1: `SWAP` in `IF/ID` issues into `ID/EX1` as `MOV` (`FUNC = 111`, reads `B`), while `CU.SWP` switches the SWAP/MOVS Injection MUX to load `MOVS` into `IF/ID` for cycle 2.
  - Under `Stall_ID = 1`, `IF/ID.EN = HLT_EN AND NOT Stall_ID = 0` holds `SWAP` safely in `IF/ID` while the ID/EX1 Flush MUX bubbles `ID/EX1`. Load-Use checks `A`/`B` normally (`SWAP` checks `B` on cycle 1; `MOVS` checks the swapped `B` on cycle 2).
  - Under `F2_invalid = 1` (e.g., `MEM/WB.MemOP`), `Flush_IF_ID` in the Hazard Detection Unit is qualified with `NOT IS_SWP?`:
    `Flush_IF_ID = (F2_invalid AND NOT IS_SWP?) OR ConditionalJump OR RST`
    so `F2_invalid` never erases `MOVS` entering `IF/ID` while `F1` fetches `M[A+1]`.

### 3.2 32-bit Immediate Pass-Through (No Hardware `SignExtend`, Confirmed)
- **Word 2 as 32-bit `imm32`:** The F2 Immediate DEMUX passes the full 32-bit `Mem.ReadData[31:0]` directly to `ID/EX1.imm32` and `UnConditional Immediate` (Branch/Jump Target MUX), with **no hardware `SignExtend`** block in the datapath.
- **Consumer coverage:** No other instruction field needs sign-extension (`RESERVED[17:6] = 0` in Word 1); `IADD`/`LDM` use 32-bit `imm32`, `SHL`/`SHR` use the low shift bits, and `LDD`/`STD`/branches use the low 12 bits for 4K memory/PC.

### 3.3 `CU` Input Wiring & `HLT FSM` (Confirmed)
- **`CU` Inputs:** `OPCODE[31:27]`, `FUNC[2:0]`, `INT` (`Inst[3]`), and `F2_invalid`.
- **`HLT FSM` Behavior:**
  - Receives `IS_HLT?`, `RST`, `ConditionalJump`, and `RET/RTI`, entering `HALTED` only on **`IS_HLT? AND NOT ConditionalJump AND NOT MEM/WB.RET`** so a speculative/flushed `HLT` never freezes the CPU.
  - Immediately drops `HLT_EN = 0` (`IF/ID.EN`) and `HLT_PC_EN = 0` (`PC_EN`), outputs `HALTED` to `INT UNIT` (gates off `Inject HWINT`) and to the Hazard Detection Unit (`Flush_ID_EX1` injects `NOP`), letting older instructions in `ID/EX1..MEM/WB` drain cleanly to WB.
  - Clears only on `RST`.

### 3.4 Load-Use Hazard (`LDD` / `POP`) (Confirmed)
- **3-Stage Pre-WB Detection:** Because `LDD`/`POP` computes its address in EX2 and reads synchronous M10K `Mem` in MEM (`Mem.ReadData` only becomes available for forwarding at `MEM/WB` via the WB MemToReg MUX), the Hazard Detection Unit checks `MemToReg` and `D[20:18]` across **all three pre-WB stages** (`ID/EX1`, `EX1/EX2`, `EX2/MEM`) against `IF/ID.A[26:24]` and `IF/ID.B[23:21]`.
- **`ReadsA` / `ReadsB` Qualification:** `CU` drives `Read A, Read B` into the Hazard Detection Unit so unused `000` register fields never false-stall on `R0` loads:
  - `ReadsA = (IsALU AND NOT (F2 AND F1 AND F0)) OR (IsMEM AND op4)`
  - `ReadsB = (IsALU AND NOT op4 AND ((NOT F1 AND NOT (F2 AND F0)) OR (F1 AND F0))) OR (IsMEM AND F0) OR OutOp`
- **`Jump or Call` Gate:** `Not Stall_ID` also feeds the Decode Jump/Call Gate (`Jump or Call AND not F2 Invalid AND Not Stall_ID`).

### 3.5 `RET` / `RTI` In-Flight Squash (`RET/RTI_in_pipe`, HDU-Only) & `EX2/MEM` / `MEM/WB` Flush Cleanup (Confirmed)
- **HDU-Only Consolidation:** `RET/RTI_in_pipe = CU.RET_RTI OR ID/EX1.RET/RTI OR EX1/EX2.RET/RTI OR EX2/MEM.RET/RTI` feeds **only** the Hazard Detection Unit (while `MEM/WB.RET/RTI` stays separate for `Redirect_Active`). *(No `RET/RTI_in_pipe` gate is needed inside `INT UNIT` because the IF/ID Flush MUX clears `IF/ID.Instruction[4:3]` before Decode reads `HWINT = Instruction[4] AND Instruction[3]`, leaving `HWINT PENDING FF` set to retry cleanly.)*
- **Pipeline Isolation:** `Flush_IF_ID` (IF/ID Flush MUX) asserts on `RET/RTI_in_pipe OR MEM/WB.RET`, converting all sequential instructions (and any injected `HWINT`) fetched behind `RET`/`RTI` into `NOP`s before `IF/ID` and `F2_Inst[5:3]`.
- **Clean `EX2/MEM` & `MEM/WB` Flushes:** Because no post-`RET` instruction can enter EX1, **`Flush_EX2_MEM` (EX2/MEM Flush MUX) = `RST`** and **`Flush_MEM_WB` (MEM/WB Flush MUX) = `RST`**.

---

## 4. Execute-1 Stage (`ID/EX1`, Forwarding Unit & MUXes, `ALU`, `ALUSrc`, `OUT Port`, `CCR REG`) (Confirmed)

### 4.1 Forwarding Unit & EX1 `IN.PORT` (`PASS B`, Confirmed)
- **EX1 `IN.PORT`:** `IN` (`opcode = 00001`, re-encoded to `FUNC = 111` `PASS B`) reads `IN.PORT` in EX1 via the `InOp` MUX (`InOP` from `ID/EX1.EX1`, placed after the ALUSrc MUX so `InOP` overrides `imm32` into ALU Input B). Its value flows into `EX1/EX2.CalculatedValue` and forwards with **0 stalls**.
- **Forwarding Unit Rules:**
  - Inputs `EX1/EX2.MemToReg` and `EX2/MEM.MemToReg` suppress forwarding from in-flight loads before `MEM/WB` (WB MemToReg MUX).
  - Priority: **`EX1/EX2 > EX2/MEM > MEM/WB`**.
  - `ID/EX1.MOVS` masks **only** `EX1/EX2` forwarding (`EX1_EX2_Fwd_En = EX1/EX2.RegWrite AND NOT EX1/EX2.MemToReg AND NOT ID/EX1.MOVS`), preserving `EX2/MEM` and `MEM/WB` forwarding. *(Full details in [forwarding_unit.md](../units/forwarding_unit.md).)*

### 4.2 `CCR REG`, `SETC`, Direct EX2 Read & Branch Clearing (Confirmed)
- **Direct EX2 Read:** `CCR REG` (`CCR[2:0] = {C, N, Z}`) drives the EX2 Branch Condition MUX and `EX2/MEM.CCR` directly (bypassing `EX1/EX2`).
- **CCR Restore MUX:** Selects between normal/SETC flags (`Z, N flags` and `Carry (ALU Or SETC)`) and `Mem.ReadData[31:29]`, controlled by **`MEM/WB.RTI`**.
- **All EX1 / CCR Boolean Equations:**
  - `ALUSrc     = op4` (`ID/EX1.EX1` → ALUSrc MUX)
  - `OutOp      = IsIO AND NOT F0` (`ID/EX1.EX1` → `OUT Port`)
  - `InOp       = IsIO AND F0` (`ID/EX1.EX1` → `InOp` MUX)
  - `MOVS       = IsALU AND op1 AND op0` (`ID/EX1.EX1` → Forwarding Unit)
  - `FlagWrite  = IsALU AND NOT (F2 AND F1 AND F0)` (`ID/EX1.EX1` → `CCR REG`)
  - `CarryWrite = (IsALU AND NOT F2) OR SETC` (`ID/EX1.EX1` → `CCR REG`)
  - `SETC       = IsSYS AND F1` (`ID/EX1.EX1` → `Carry_in`)
  - `Carry_in   = ALU_C OR SETC` (bit `[2]` into the CCR Restore MUX)
  - `Clear_Z    = ConditionalJump AND NOT FUNC[2] AND NOT FUNC[1]` (`FUNC[2:1] = "00"` → `CCR[0] <= 0`)
  - `Clear_N    = ConditionalJump AND NOT FUNC[2] AND FUNC[1]` (`FUNC[2:1] = "01"` → `CCR[1] <= 0`)
  - `Clear_C    = ConditionalJump AND FUNC[2] AND NOT FUNC[1]` (`FUNC[2:1] = "10"` → `CCR[2] <= 0`)
  - `Z_EN       = (FlagWrite AND NOT ConditionalJump) OR MEM/WB.RTI OR Clear_Z`
  - `N_EN       = (FlagWrite AND NOT ConditionalJump) OR MEM/WB.RTI OR Clear_N`
  - `C_EN       = (CarryWrite AND NOT ConditionalJump) OR MEM/WB.RTI OR Clear_C`
  - `CCR_next[i] = '0'` when `Clear[i] = 1` else CCR Restore MUX output `[i]` (`RST = 1` clears `CCR[2:0] <= "000"`).

---

## 5. Execute-2 Stage (`EX1/EX2`, Address `ADDER`, Branch Resolution MUX) (Confirmed)

- **Conditional Branch Resolution:**
  - The EX2 Branch Condition MUX selects from `{00: CCR[0] (Z), 01: CCR[1] (N), 10: CCR[2] (C), 11: '0'}` using `EX1/EX2.FUNC[2:1]`, matching `JZ=00`, `JN=01`, `JC=10`.
  - An AND gate qualifies the MUX output with `EX1/EX2.CondJump`:
    `ConditionalJump = EX1/EX2.CondJump AND BranchCondMux_out`
    preventing non-branch instructions with `FUNC[2:1] = "00"` from triggering when `Z = 1`.
  - `ConditionalJump` drives the Jump/Branch Redirect OR, Branch/Jump Target MUX (`Conditional Immediate`), Hazard Detection Unit, `HLT FSM`, and `CCR REG` flag clearing (`Clear_Z/N/C`).
- **Effective Address Calculation (`ADDER`):** Computes `EX1/EX2.ReadData1(Forwarded) + EX1/EX2.Immediate-Offset` (`imm32`) for `LDD`/`STD` into `EX2/MEM.CalculatedAddress`.
- **`RTI` Derivation:** `EX1/EX2.RTI = EX1/EX2.RET/RTI AND FUNC[1]` → `EX2/MEM.WB`.

---

## 6. Memory Stage (`EX2/MEM`, `SP Unit`, `StoreData` & CCR Packing, `MEM/WB`) (Confirmed)

- **`SP Unit` Pre-Increment / Post-Decrement & Reset:**
  - **`SP` Register:** 12-bit (`[11:0]`, matching `4096 × 32`-bit memory); `RST` initializes `SP <= 4095` (`0xFFF`). On rising clock edge, loads the next-SP MUX selected by `{EX2/MEM.M.StackOp, EX2/MEM.FUNC[0]}`:
    - `StackOp = 0`: hold `SP`
    - `StackOp = 1, FUNC[0] = 0` (`POP`, `RET`, `RTI`): `SP <= SP + 1`
    - `StackOp = 1, FUNC[0] = 1` (`PUSH`, `CALL`, `INT`, `HWINT`): `SP <= SP - 1`
  - **Dual Address Output MUX:** Controlled by `EX2/MEM.FUNC[0]` to separate the memory address from the stored next `SP`:
    - `FUNC[0] = 0` (`POP`, `RET`, `RTI` pre-increment): outputs `SP + 1`
    - `FUNC[0] = 1` (`PUSH`, `CALL`, `INT`, `HWINT` post-decrement): outputs `SP`
  - **MEM Address Select MUX (SP vs EA):** Controlled solely by `EX2/MEM.M.StackOp`, selecting `SP_addr` (when `StackOp = 1`) over `EX2/MEM.CalculatedAddress` (`LDD`/`STD` when `StackOp = 0`).
- **`StoreData` MUX, `M`-Driven Select, & CCR Packing:**
  - `CALL` (`IsCTL AND op4 AND F0 AND NOT INT`) and `INT` (`Inst[3]`) travel inside control group `M` (`CU → ID/EX1.M → EX1/EX2.M → EX2/MEM.M`) alongside `EX2/MEM.HWINT` to drive the StoreData MUX → `Mem.WriteData`:
    - `CALL=0, INT=0` (`STD`, `PUSH`): `EX2/MEM.ReadData2(Forwarded)`
    - `CALL=1, INT=0` (`CALL`): `(31 downto 12 => '0') & (EX2/MEM.PC + 2)`
    - `INT=1, HWINT=0` (`SWINT`): `EX2/MEM.CCR[2:0] & (28 downto 12 => '0') & (EX2/MEM.PC + 1)` (where `[31:29] = {C, N, Z}`)
    - `INT=1, HWINT=1` (`HWINT`): `EX2/MEM.CCR[2:0] & (28 downto 12 => '0') & EX2/MEM.PC`
  - **Return-Slice Rule:** Because `PC` is **12 bits (`[11:0]`)** in VHDL, Reset `M[0]`, `RET`, and `RTI` (Return PC MUX / Reset PC Load MUX) slice **`Mem.ReadData[11:0]` directly** — ignoring `[31:29]` automatically with zero masking logic while `RTI` restores `CCR[2:0]` from `Mem.ReadData[31:29]`. Conversely, `CALL` (`PC+2`) and `INT`/`HWINT` widen unsigned `PC` via **zero-extension** `(31 downto 12 => '0') & pc[11:0]` (never sign-extending `PC`).
- **Memory Control MUXes (`MemWrite`, `MemRead`, `MemoryOP`):**
  - The MemWrite MUX and MemRead MUX, selected by `EX2/MEM.M.MemoryOP`, yield `MemWrite = '0'` and `MemRead = '1'` whenever `MemoryOP = 0` (instruction fetch / reset / idle), and pass `EX2/MEM.M.MemWrite` / `EX2/MEM.M.MemRead` when `MemoryOP = 1` (`MEM` stage owns M10K `Mem` for that cycle, triggering `F2_invalid`).

---

## 7. Write-Back Stage & Global Reset (Confirmed)

### 7.1 Write-Back Stage (`MEM/WB`, WB MemToReg MUX, `RegFile` Half-Cycle Write)

- **Register Write-Back MUX (WB MemToReg MUX):** Selected by `MEM/WB.WB.MemToReg`, chooses `Mem.ReadData` on `POP`/`LDD` (`MemToReg = 1`) or `MEM/WB.CalculatedValue` on ALU/`IN` (`MemToReg = 0`). Its output feeds `RegFile.WriteData` and the EX1 Forwarding MUXes.
- **Synchronous `Mem.ReadData` Lockstep & `MEM/WB.Enable = 1`:** M10K `Mem` updates `ReadData` unconditionally on `rising_edge(clk)` with no stall/flush control. Keeping `MEM/WB.Enable = '1'` permanently aligns `Mem.ReadData` in lockstep with `MEM/WB.WB`, `MEM/WB.WriteAddress`, and `MEM/WB.RET/RTI`, saving a redundant 32-bit data register (~32 FFs) and keeping Load-Use stalls at 3 cycles. By contrast, `Fetch` intentionally keeps 2 stages (`F1 + F2 → IF/ID`) because `IF/ID` must freeze (`Stall_ID`, `W8_IMM32`, `HLT`) and isolate `Decode` from `EX2/MEM.MemoryOP` structural overwrites that M10K `dataout` cannot hold.
- **`RegFile` Half-Cycle Write Timing (`falling_edge(clk)`):** `RegFile` writes `WriteData` to `WriteReg` (`MEM/WB.WriteAddress`) enabled by `MEM/WB.WB.RegWrite` on **`falling_edge(clk)`** ("write in 1st half of WB cycle, read combinationally in 2nd half"), so an instruction `I4` reading `Rd` in Decode 4 instructions after producer `I0` latches the updated value cleanly on the next `rising_edge(clk)` into `ID/EX1` (matching lecture timing with zero extra bypass MUXes).

### 7.2 Global Reset (`RST_FSM` / `RST_eff`)

- **`RST_FSM`:**
  - **Motivation (Synchronous M10K `Mem`):** Cyclone V M10K `Mem` performs synchronous reads (`dataout <= ram(address)` on `rising_edge(clk)`; async reads break M10K inference). Loading `PC <= M[0]` therefore requires two rising clock edges (`Mem` latches `M[0]` on edge 1, `PC` latches `Mem.ReadData` on edge 2), so driving the reset trunk directly from external `reset` would fail on a 1-cycle or sub-cycle reset pulse.
  - **FSM Interface:** Receives external `reset` and outputs **`RST_eff`** onto the reset trunk. Costs 2 FFs (3-state Moore FSM) while leaving all downstream reset/flush wires unchanged:
    - **`Wait_M0` (`RST_eff = 1`):** Entered asynchronously on `reset = 1`, holds while `reset = 1`. Holds `Mem.Address = 0` (Reset Address MUX), `MemWrite = 0` (`EX2/MEM.M = 0`), `SP <= 4095`, `CCR <= "000"`, `HLT FSM = RUN`, `f2 Flush FF <= 1`, and pipeline flushes. First `rising_edge(clk)` with `reset = 0` latches `M[0]` into `Mem.ReadData` and transitions to `Load_PC`.
    - **`Load_PC` (`RST_eff = 1`):** Keeps `Mem.Address = 0`, keeps `f2 Flush FF = 1` and pipeline flushes (blocking `M[0]` from entering `IF/ID`), and keeps the Reset PC Load MUX selecting `Mem.ReadData (= M[0])` into synchronous-load `PC` (`PC_EN = 1`, no async clear). Next `rising_edge(clk)` with `reset = 0` latches `PC <= M[0]` and transitions to `RUN`.
    - **`RUN` (`RST_eff = 0`):** Normal execution; `PC = M[0]` fetches `M[M[0]]`, while `F2_Flush = 1` discards the `Load_PC`-cycle dummy read so execution begins cleanly at `M[M[0]]`.
- **VHDL Active-Low Mapping & Synchronous-Reset Targets:** Schematic `reset` / `RST_eff` are drawn active-high (`1`), whereas VHDL top-level uses active-low `rst = '0'` (`reset := not rst`). In VHDL, `PC` uses synchronous `RST_eff` load (Reset PC Load MUX, no async clear), while `HWINT PENDING FF` and `SP` also reset via `RST_eff` (preserving 100% synchronous M10K `Mem` for sub-cycle, 1-cycle, and multi-cycle resets).
- **VHDL Implementation (`src/rst_fsm.vhd`):** entity `rst_fsm` (`clk`, `rst` in, `rst_eff` out), 3-state Moore FSM (`Wait_M0`, `Load_PC`, `RUN`; 2 FFs; `when others` -> `Wait_M0`). External `rst` is **active-low** (`'0'` = reset); `rst_eff` is **active-high** (`'1'` in `Wait_M0`/`Load_PC`, `'0'` in `RUN`). `rst = '0'` forces `Wait_M0` **asynchronously** (any pulse width, even sub-cycle with no clock edge); after `rst` returns to `'1'`, `rst_eff` stays high for >= 2 rising edges. **Sync-vs-async decision:** `rst_fsm` is the *only* module with an async reset (on `rst`); every other module (`hlt_fsm`, `int_unit`, `pipeline_regs`, `PC`, `SP`, ...) uses `rst_eff` as a **synchronous** active-high clear/preset.

---

## 8. Implementation & Area Optimization Notes (VHDL `src/` vs. Conceptual Schematic)

> [Diagram.drawio.xml](design/Diagram.drawio.xml) stays unchanged as the logical/conceptual schematic. To maximize Cyclone V ALM/FF efficiency (`5CSEMA5F31C6`), VHDL `src/` implements the following hardware optimizations:

1. **12-Bit (`[11:0]`) Address/PC/SP Trims & Zero-Extension (`-200` FFs):**
   - `PC`, `PC_F2`, `SP` (`4095`), `EX2/MEM.CalculatedAddress`, and all Fetch / EX2 / MEM address adders and MUXes are **`12` bits (`11 downto 0`)**, matching `4096 × 32`-bit M10K `Mem`.
   - `EX1/EX2.ReadData1(Forwarded)` and `EX1/EX2.Immediate-Offset` are also trimmed **`32 → 12` bits** (while `ID/EX1.imm32` remains **32 bits** for EX1 ALU ops such as `IADD`, `LDM`, `SHL`, and `SHR`, then `[11:0]` is sliced into `EX1/EX2` for the 12-bit EX2 `ADDER` and `CondJump` target).
   - Inter-stage FFs drop `618 → 458` bits, and total sequential state FFs drop **`689 → 489` bits** (`-200` FFs, excl. `RegFile` & `Mem`; optionally **`443` / `474` bits** if `IF/ID` omits `RESERVED[17:6]` `-12b` and `MEM` derives `MemoryOP = MemRead OR MemWrite` `-3b`).
   - **Unsigned Zero-Extend / Direct Slice:** Widen `PC` (`CALL` `PC+2`) with `(31 downto 12 => '0') & pc[11:0]` (never sign-extend unsigned `PC`); on `INT`/`HWINT`, pack `CCR[2:0] & (28 downto 12 => '0') & pc_saved[11:0]`; on Reset `M[0]`, `RET`, and `RTI`, slice `Mem.ReadData[11:0]` directly while `RTI` restores `CCR[2:0]` from `Mem.ReadData[31:29]`.
2. **Shared EX1 `ALU` Adder/Subtractor & Shifter:** One shared 33-bit adder/subtractor (`A + B_eff + cin`) handles `ADD`/`IADD` (`B, 0`), `SUB`/`CMP` (`~B, 1`), and `INC` (`0, 1`), paired with one shared reversible barrel shifter for `SHL`/`SHR`.
3. **Collapsed EX1 Port B MUX:** The ALUSrc and `InOp` MUXes collapse into a single 3-way priority MUX (`IN.PORT` > `imm32` > `FwdB`).
4. **Shared 12-Bit `SP` & `StoreData` Arithmetic:** One shared 12-bit add/sub computes `SP + (+1 / -1)` inside the `SP unit`, and MEM `+1` / `+2` merge into one shared 12-bit `PC + {2|1|0}` adder feeding a compact 2-to-1 StoreData MUX driven by `CALL OR INT`.
5. **Control-Only Pipeline Flushes:** The ID/EX1, EX1/EX2, EX2/MEM, and MEM/WB Flush MUXes zero only control bits (`17` / `10` / `10` / `5` bits) and never flush 32-bit data fields.
   - **Note (HWINT flush, VHDL deviation):** the 1-bit `HWINT` metadata is also flushed (`ID/EX1` and `EX1/EX2` on `rst_eff`/flush, `EX2/MEM` on `rst_eff`) so a squashed `HWINT` cannot reach `EX2/MEM.HWINT` and clear `HWINT PENDING FF`; flush widths become `18` / `11` / `11` / `5` control-reset bits (FF counts unchanged). See [pipeline_registers.md](../registers/pipeline_registers.md).
   - **Module reset policy:** all pipeline registers, `hlt_fsm`, and `int_unit` reset **synchronously** on active-high `rst_eff`.
