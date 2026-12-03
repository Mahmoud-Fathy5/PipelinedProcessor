# Diagram & Architecture Documentation (Living Spec)

> **Source of truth:** [instructions.md](instructions.md) + design decisions confirmed during architecture review of [Diagram.drawio.xml](design/Diagram.drawio.xml).  
> Sections marked `[Pending Review]` will be filled in as remaining diagram blocks are walked through.

---

## 1. Global ISA & Control Conventions (Confirmed)

The schematic follows the re-encoded ISA in [instructions.md](instructions.md):

- **Universal Word 1 Layout (32-bit):**
  `OPCODE[31:27] | A[26:24] | B[23:21] | D[20:18] | RESERVED[17:6] | IDX[5] | HW[4] | INT[3] | FUNC[2:0]`
- **Fixed Register Slots (No `RegDst` MUX):**
  - `A[26:24]` → `RegFile.ReadReg1` (ALU operand A / `LDD`/`STD` base)
  - `B[23:21]` → `RegFile.ReadReg2` (ALU operand B / `STD`/`PUSH` data / `OUT` source)
  - `D[20:18]` → `WriteAddress` carried directly down `ID/EX1 → EX1/EX2 → EX2/MEM → MEM/WB`
  - **Planned Diagram Edit:** Remove `RegDst` MUX (`gTSNnUv6IsN6cBO1ZOOd-16`), update IF/ID field slices to `A[26:24]`, `B[23:21]`, `D[20:18]`, and rewire EX1 `OUT Port` to `ReadData2(Forwarded)` (Port B).
- **Direct `FUNC` Control (No `ALUOP[1:0]` / `ALU Control` / `JMPType`):**
  - `FUNC[2:0]` drives the EX1 ALU directly.
  - `FUNC[2:1]` drives the EX2 branch condition MUX directly (`JMPType` removed).
- **Stack Control (`StackOp` + `FUNC[0]` instead of `StackOpType[1:0]`):**
  - `StackOp = (IsMEM & ~op4) OR (IsCTL & (~op4 OR F0))` enables SP update and selects `SP` over the EX2 calculated address.
  - `FUNC[0]` selects direction directly: `0` = stack read (`SP + 1` for `POP`, `RET`, `RTI`), `1` = stack write (`SP - 1` for `PUSH`, `CALL`, `INT`, `HWINT`).

---

## 2. Fetch Stage — F1/F2 Timing, Stall Recovery, Flush & `INT UNIT` (Confirmed)

> Detailed module docs: [control_unit.md](control_unit.md) · [hazard_detection_unit.md](hazard_detection_unit.md) · [forwarding_unit.md](forwarding_unit.md) · [int_unit.md](int_unit.md) · [hlt_fsm.md](hlt_fsm.md) · [pipeline_registers.md](pipeline_registers.md)

### 2.1 Two-Stage Fetch (`F1` before `Mem`, `F2` after synchronous `Mem`)
Because `Mem` is a synchronous M10K RAM ([VHDL_STYLE_GUIDE.md](../agents/VHDL_STYLE_GUIDE.md#L165-L173)), data appears one cycle after `Mem.Address` is driven:
- **F1:** `PC` (`3by8KGTbHKEjSflQuKPw-1`) drives `Mem.Address` (via `MUX[-359]` / `MUX[Db-3]` / `MUX[-259]`), while `PC_F2` (`pxEL5e6bgHbEdCMaS-wZ-352`) latches that address for F2 when `PC_F2 Enable = 1`.
- **F2:** `Mem.ReadData` outputs the fetched word one cycle later alongside `PC_F2`, passing through `DEMUX[b-35]` (`Imm32`) → `MUX[-399]` (`Inject HWINT`) → `MUX[-103]` (`SWP → MOVS`) → `Mux[Z-82]` (`Flush → NOP`) into `IF/ID`.

### 2.2 `F2_invalid`, Re-Fetch on Stall (`PC_F2`), and `F2_flush` (Confirmed)
- **No second DEMUX:** Keep only `DEMUX[b-35]` (`Imm32`) and `Mux[Z-82]` (`Flush`) before `IF/ID`.
- **1-bit `f2 Flush FF` (`gvyOLyOixpWHGuaWryZw-4`) & `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-9`):**
  - `f2 Flush FF` sits next to `PC_F2`, presets to **`1`** on `RST` (squashing `M[0]` after reset), and captures `D = Redirect_Active OR ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)`.
  - `F2_invalid = MEM/WB.MemOP OR F2_Flush`.
  - `F2_invalid` drives `Mux[Z-82]` (`IF/ID` flush only — never `ID/EX1` or `EX1/EX2`), gates `DEMUX[b-35]` (`Imm32 And not F2invalid = op4 AND NOT F2_invalid`), and gates ID `Jump or Call` (`AND[w-48]` with `not F2 Invalid`).
- **2-word instruction / interrupt colliding with `F2_invalid` (`W8_IMM32`):**
  - Because `INT`/`HWINT` share `Imm32 = op4` (see §2.3), when any `op4 = 1` instruction (`IADD`, `SHL`, `SHR`, `LDM`, `LDD`, `STD`, `JZ`, `JN`, `JC`, `JMP`, `CALL`, `INT`, `HWINT`) is in `IF/ID` while `F2_invalid = 1` (e.g., `EX2/MEM.MemoryOP` stole `Mem` when Word 2 or `M[vector]` should have been fetched), `CU` asserts **`W8_IMM32 = op4 AND F2_invalid`** to `HAZERD DETECTION UNIT` (`Stall_ID`), holding `IF/ID` (`Not Stall_ID`) and stalling `PC` for 1 cycle until Word 2 / `M[vector]` arrives in `F2`.
- **Re-fetch on stall / `SWP` (`PC_F2`):**
  - During `Stall_ID` or `IS_SWP?`, `ID/EX1` stays enabled (receiving a `NOP` bubble on `Stall_ID`, or `MOV` on `SWP`).
  - A 2:1 `MUX` (`SDd_2b52jzO62SN0eETA-5`) between `+1` and the Jump `MUX` selects `PC_F2` on `Not PC_F2 Enable = (Stall_ID OR IS_SWP?) AND NOT F2_invalid`, while `PC_F2.EN = PC_F2 Enable = NOT ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)` holds `PC_F2` across multi-cycle stalls.
- **Register Enables & Redirect Priority:**
  - `Redirect_Active = RST OR MEM/WB.RET OR ConditionalJump OR UnConditionalJump/Call`.
  - `PC_EN = HLT_PC_EN AND (NOT EX2/MEM.MemoryOP OR Redirect_Active OR ((Stall_ID OR IS_SWP?) AND NOT F2_invalid))` (`AND[w-91]` + `OR[A-11]`, with `RST` resetting `HLT_PC_EN = 1`).
  - `IF/ID_EN = HLT_EN AND Not Stall_ID` (`AND[-143]`).
  - **Branch flush vs `Redirect_Active`:** `OR[v-35]` (`ConditionalJump OR UnConditionalJump/Call`) feeds `HAZERD DETECTION UNIT` purely for `Redirect_Active` (`F2_flush` and `PC_EN` override), whereas **`ConditionalJump` alone** (`Zw-133`) triggers the combinational `IF/ID` + `ID/EX1` + `EX1/EX2` flush.

### 2.3 `INT UNIT` (`pxEL5e6bgHbEdCMaS-wZ-316`) — "INT-as-CALL" & Instruction Path Guard (Confirmed)
- **Design Principle:** `INT 0`, `INT 1`, and `HWINT` (`opcode = 11100`, `FUNC = 111`, `INT = 1`) reuse the `CALL` datapath (`Imm32 = op4`, `DEMUX[b-35]` → `UnConditional Immediate` → `Jump or Call` in Decode), except their "Word 2 target" comes dynamically from vector memory `M[1/2/3]` via `INT UNIT` instead of `M[PC+1]`.
- **Inputs:**
  - `Instruction[5:3]` (`F2_Inst[5:3]`: `{IDX, HW, INT}`) tapped from `JUNC(-370)` (after `Mux[Z-82]`, before `IF/ID`).
  - `IF/ID Instruction[5:3]` (`qfSZg633nGm4mspZ3mM2-16`) for retrying vector lookup on `MemoryOP` collisions.
  - `Pending Flag` from `HWINT PENDING FF` (latched from external `HW INT`).
  - `HWINT EXIST` from `HWINT OR` (`IF/ID | ID/EX1 | EX1/EX2 | EX2/MEM`).
  - `EX2/MEM HWINT` (`wZ-427`) to confirm hardware-interrupt commit in MEM.
  - `F2 Invalid` (`qfSZg633nGm4mspZ3mM2-19`) and `Imm32 And not F2invalid` (`qfSZg633nGm4mspZ3mM2-26`).
- **Outputs & Logic:**
  - **`Inject HWINT`** (`qfSZg633nGm4mspZ3mM2-3` → `MUX[-399]`): `Pending Flag AND NOT HWINT EXIST AND NOT F2_invalid AND NOT Imm32` injects constant `HWINT` (`0xE000001F`) only on a clean F2 instruction boundary (never overwriting Word 2 or firing on invalid F2).
  - **`REST`** (`wZ-424` → `HWINT PENDING FF`): driven by **`EX2/MEM.HWINT`**, so `HWINT PENDING FF` stays set until `HWINT` commits in MEM — if a branch flush squashes `HWINT` earlier, it automatically re-injects.
  - **`ISINT?`** (`wZ-363` → `MUX[-359]`): `F2_Inst[3] OR (IF/ID.Inst[3] AND F2_invalid)`.
  - **`INT INDEX`** (`wZ-364` → `MUX[-359]`): selects `{~HW, HW OR IDX}` (`1` = `HWINT`, `2` = `INT 0`, `3` = `INT 1`) from `IF/ID.Inst[5:4]` when `IF/ID.Inst[3] AND F2_invalid` is retrying, else from `F2_Inst[5:4]`. When `EX2/MEM.MemoryOP` steals `Mem` during `F2`, `W8_IMM32` stalls `IF/ID` and `INT UNIT` retries `M[vector]` until `Mem` is free.
  - `IS_HWINT?` (`wZ-413`) → wired into `IF/ID.HWINT` *(optional cleanup: read `IF/ID.Instruction[4]` in Decode instead)*.

### False-Trigger Guard on `Instruction[5:3]`
Because `Mem` is Von-Neumann, `Mem.ReadData` also carries non-instruction words whose bit `3` can be `1`:
1. **Two-word immediate/offset (`Imm32 And not F2invalid = 1`):** `DEMUX[b-35]` routes Word 2 to the immediate path and **forces `0` (`NOP`)** onto the instruction path.
2. **Invalid F2 (`F2_invalid = MEM/WB.MemOP OR F2_Flush`) or branch flush:** `Mux[Z-82]` **flushes the `IF/ID` input to `NOP` (`0`)**.

Therefore, `JUNC(-370)` only ever sees a valid Word 1 (where the assembler guarantees `Inst[3] = 0` for all non-interrupt instructions), an injected `HWINT`, or `0x00000000` — preventing `Mem.ReadData` data/immediates from false-triggering `ISINT?`.

---

## 3. Decode Stage (`IF/ID`, `RegFile`, `CU`, `SignExtend`, `SWAP/MOVS`, `HLT FSM`, `Hazard Detection Unit`) (Confirmed)

### 3.1 `SWAP` → `MOV` + `MOVS` Expansion (`MUX[-103]`, Confirmed)
- **Datapath Wiring (`Diagram-updated.drawio.xml` verified):**
  - `IF/ID.Inst[23:18]` (`B, D`) is tapped off the `IF/ID` instruction bus (`AJkUFUV-pGmjdCgnBkmP-25` → `AJkUFUV-pGmjdCgnBkmP-27`) and merged at `AJkUFUV-pGmjdCgnBkmP-19` with the constant `MOVS` opcode/func stub (`AJkUFUV-pGmjdCgnBkmP-23` → `lMy2ZUsteP7GXWfD9EDb-106` → `MUX[-103]`).
  - Constructed 32-bit `MOVS` word: `"00111" & "000" & IF/ID.D[20:18] & IF/ID.B[23:21] & "000000000000000" & "111"` (exchanging `B` and `D`).
- **Execution & Hazard Rules:**
  - Cycle 1: `SWAP` in `IF/ID` issues into `ID/EX1` as `MOV` (`FUNC = 111`, reads `B`), while `CU.SWP` (`fv-200`) switches `MUX[-103]` to load `MOVS` into `IF/ID` for cycle 2.
  - Under `Stall_ID = 1`, `IF/ID.EN = HLT_EN AND NOT Stall_ID = 0` holds `SWAP` safely in `IF/ID` while `MUX[mi-3]` bubbles `ID/EX1`. Load-Use checks `A`/`B` normally (`SWAP` checks `B` on cycle 1; `MOVS` checks the swapped `B` on cycle 2).
  - Under `F2_invalid = 1` (e.g., `MEM/WB.MemOP`), `Flush_IF_ID` in `HAZERD DETECTION UNIT` is qualified with `NOT IS_SWP?`:
    `Flush_IF_ID = (F2_invalid AND NOT IS_SWP?) OR ConditionalJump OR RST`
    so `F2_invalid` never erases `MOVS` entering `IF/ID` while `F1` fetches `M[A+1]`.

### 3.2 32-bit Immediate Pass-Through (No Hardware `SignExtend`, Confirmed)
- **Word 2 as 32-bit `imm32`:** `DEMUX[b-35]` passes the full 32-bit `Mem.ReadData[31:0]` directly to `JUNC(l0-4)` → `ID/EX1.imm32` and `UnConditional Immediate` (`MUX[l0-2]`), with **no hardware `SignExtend`** block in the datapath.
- **Consumer coverage:** No other instruction field needs sign-extension (`RESERVED[17:6] = 0` in Word 1); `IADD`/`LDM` use 32-bit `imm32`, `SHL`/`SHR` use the low shift bits, and `LDD`/`STD`/branches use the low 12 bits for 4K memory/PC.
- **Planned Diagram Cleanup:** Remove the unused `SignExtend` template block (`8bd40a1UAJUTp_gV1gCq-1`) at `(-1580, 820)` (along with other disconnected left-side template blocks).

### 3.3 `CU` Input Wiring & `HLT FSM` (`pxEL5e6bgHbEdCMaS-wZ-290`) (Confirmed)
- **`CU` Inputs (`Diagram-updated.drawio.xml` verified):** `FUNC[2:0]` is wired from `JUNC(v-16)` (`AJkUFUV-pGmjdCgnBkmP-31`) into `CU`. *(Note: remove unused leftover `MemoryOP` wire `Y2mi-1` during cleanup.)*
- **`HLT FSM` Behavior (`Diagram-updated.drawio.xml` verified):**
  - Receives `IS_HLT?`, `RST`, `ConditionalJump` (`-36`), and `RET/RTI` (`-40`), entering `HALTED` only on **`IS_HLT? AND NOT ConditionalJump AND NOT MEM/WB.RET`** so a speculative/flushed `HLT` never freezes the CPU.
  - Immediately drops `HLT_EN = 0` (`IF/ID.EN`) and `HLT_PC_EN = 0` (`PC_EN`), outputs `HALTED` (`-42`) to `INT UNIT` (gates off `Inject HWINT`) and (`-47`) to `HAZERD DETECTION UNIT` (`Flush_ID_EX1` injects `NOP`), letting older instructions in `ID/EX1..MEM/WB` drain cleanly to WB.
  - Clears only on `RST`.

### 3.4 Load-Use Hazard (`LDD` / `POP`) (Confirmed)
- **3-Stage Pre-WB Detection (`Diagram-updated.drawio.xml` verified):** Because `LDD`/`POP` computes its address in EX2 and reads synchronous M10K `Mem` in MEM (`Mem.ReadData` only becomes available for forwarding at `MEM/WB` via `MUX[b-14]`), `HAZERD DETECTION UNIT` checks `MemToReg` and `D[20:18]` across **all three pre-WB stages** (`ID/EX1`, `EX1/EX2`, `EX2/MEM`) against `IF/ID.A[26:24]` and `IF/ID.B[23:21]`.
- **`ReadsA` / `ReadsB` Qualification:** `CU` drives `Read A, Read B` (`AJkUFUV-pGmjdCgnBkmP-51`) into `HAZERD DETECTION UNIT` so unused `000` register fields never false-stall on `R0` loads:
  - `ReadsA = (IsALU AND NOT (F2 AND F1 AND F0)) OR (IsMEM AND op4)`
  - `ReadsB = (IsALU AND NOT op4 AND ((NOT F1 AND NOT (F2 AND F0)) OR (F1 AND F0))) OR (IsMEM AND F0) OR OutOp`
- **`Jump or Call` Gate:** `Not Stall_ID` (`AJkUFUV-pGmjdCgnBkmP-88`) also feeds `AND[gvyOLyOixpWHGuaWryZw-48]` (`Jump or Call AND not F2 Invalid AND Not Stall_ID`).

### 3.5 `RET` / `RTI` In-Flight Squash & `EX2/MEM` / `MEM/WB` Flush Cleanup (Confirmed)
- **`RET/RTI OR` (`AJkUFUV-pGmjdCgnBkmP-90`):** Combines `CU RET/RTI` (`-92`), `ID/EX1 RET/RTI` (`-93`), `EX1/EX2 RET/RTI` (`-94`), and `EX2/MEM RET/RTI` (`-95`) into **`RET/RTI_in_pipe`** (`-96`), wired to `HAZERD DETECTION UNIT` (`-104`) and `INT UNIT` (`-106`), while `MEM/WB.RET/RTI` (`wZ-152`) stays separate for `Redirect_Active`.
- **Pipeline Isolation:** `Flush_IF_ID` (`Mux[Z-82]`) asserts on `RET/RTI_in_pipe OR MEM/WB.RET`, converting all sequential instructions fetched behind `RET`/`RTI` into `NOP`s before `IF/ID` and `JUNC(-370)`. `INT UNIT` also gates `Inject HWINT` with `AND NOT RET/RTI_in_pipe`.
- **Clean `EX2/MEM` & `MEM/WB` Flushes:** Because no post-`RET` instruction can enter EX1, **`Flush_EX2_MEM` (`MUX[-196]`) = `RST`** and **`Flush_MEM_WB` (`MUX[-205]`) = `RST`**.

---

## 4. Execute-1 Stage (`ID/EX1`, `Forwarding Unit` & MUXes, `ALU`, `ALUSrc`, `OUT Port`, `CCR REG`) (Confirmed)

### 4.1 `FORWARDING UNIT` (`lMy2ZUsteP7GXWfD9EDb-101`) & EX1 `IN Port` (`PASS B`, Confirmed)
- **EX1 `IN Port` (`Diagram-updated.drawio.xml` verified):** `IN` (`opcode = 00001`, re-encoded to `FUNC = 111` `PASS B`) reads `IN Port` (`AJkUFUV-pGmjdCgnBkmP-108`) in EX1 via `MUX[AJkUFUV-pGmjdCgnBkmP-109]` (`InOP` from `ID/EX1.EX1`, placed after `ALUSrc` `MUX[Z-36]` so `InOP` overrides `imm32` into ALU Input B `AJkUFUV-pGmjdCgnBkmP-113`). Its value flows into `EX1/EX2.CalculatedValue` and forwards with **0 stalls** (MEM-stage `MUX[-172]` removed; `EX2/MEM_body` connects directly to `JUNC(-263)`).
- **`FORWARDING UNIT` Rules:**
  - Wired inputs `EX1/EX2.MemToReg` (`AJkUFUV-pGmjdCgnBkmP-116`) and `EX2/MEM.MemToReg` (`-118`) suppress forwarding from in-flight loads before `MEM/WB` (`MUX[b-14]`).
  - Priority: **`EX1/EX2 > EX2/MEM > MEM/WB`**.
  - `ID/EX1.MOVS` (`fv-309`) masks **only** `EX1/EX2` forwarding (`EX1_EX2_Fwd_En = EX1/EX2.RegWrite AND NOT EX1/EX2.MemToReg AND NOT ID/EX1.MOVS`), preserving `EX2/MEM` and `MEM/WB` forwarding. *(Full details in [forwarding_unit.md](forwarding_unit.md).)*

### 4.2 `CCR REG` (`pxEL5e6bgHbEdCMaS-wZ-473`), `SETC`, Direct EX2 Read & Branch Clearing (Confirmed)
- **Direct EX2 Read (`Diagram-updated.drawio.xml` verified):** `CCR REG` (`CCR[2:0] = {C, N, Z}`) drives `JUNC(-106)` directly via `Bp7aH2Xenu6jLRE5qLfv-93` (bypassing `EX1/EX2`; `Bp7aH2Xenu6jLRE5qLfv-107` removed), feeding EX2 `MUX[v-40]` and `EX2/MEM.CCR` (`Bp7aH2Xenu6jLRE5qLfv-98`).
- **`MUX[-477]` Inputs (`wZ-479`, `AJkUFUV-142`, `wZ-486`):** Selects between normal/SETC flags (`Z, N flags` and `Carry (ALU Or SETC)`) and `Mem.ReadData[31:29]` (fixing `[32:30]`), controlled by **`MEM/WB RTI`** (`wZ-489` from `JUNC(-147)`).
- **All EX1 / CCR Boolean Equations:**
  - `ALUSrc     = op4` (`ID/EX1.EX1` → `MUX[Z-36]`)
  - `OutOp      = IsIO AND NOT F0` (`ID/EX1.EX1` → `OUT Port`)
  - `InOp       = IsIO AND F0` (`ID/EX1.EX1` → `MUX[AJkUFUV-pGmjdCgnBkmP-109]`)
  - `MOVS       = IsALU AND op1 AND op0` (`ID/EX1.EX1` → `FORWARDING UNIT`)
  - `FlagWrite  = IsALU AND NOT (F2 AND F1 AND F0)` (`ID/EX1.EX1` → `CCR REG`)
  - `CarryWrite = (IsALU AND NOT F2) OR SETC` (`ID/EX1.EX1` → `CCR REG`)
  - `SETC       = IsSYS AND F1` (`ID/EX1.EX1` → `Carry_in`)
  - `Carry_in   = ALU_C OR SETC` (bit `[2]` into `MUX[-477]`)
  - `Clear_Z    = ConditionalJump AND NOT FUNC[2] AND NOT FUNC[1]` (`FUNC[2:1] = "00"` → `CCR[0] <= 0`)
  - `Clear_N    = ConditionalJump AND NOT FUNC[2] AND FUNC[1]` (`FUNC[2:1] = "01"` → `CCR[1] <= 0`)
  - `Clear_C    = ConditionalJump AND FUNC[2] AND NOT FUNC[1]` (`FUNC[2:1] = "10"` → `CCR[2] <= 0`)
  - `Z_EN       = (FlagWrite AND NOT ConditionalJump) OR MEM/WB.RTI OR Clear_Z`
  - `N_EN       = (FlagWrite AND NOT ConditionalJump) OR MEM/WB.RTI OR Clear_N`
  - `C_EN       = (CarryWrite AND NOT ConditionalJump) OR MEM/WB.RTI OR Clear_C`
  - `CCR_next[i] = '0'` when `Clear[i] = 1` else `MUX[-477][i]` (`RST = 1` clears `CCR[2:0] <= "000"`).
- **Remaining Minor Diagram Cleanups (EX1/EX2 boundary):**
  - Remove duplicate `'Carry (ALU Or SETC)'` wire (`AJkUFUV-pGmjdCgnBkmP-153`).
  - Connect `FlagWrite`, `CarryWrite`, and `SETC` out of `ID/EX1.EX1` (`lMy2ZUsteP7GXWfD9EDb-49`) instead of leaving `AJkUFUV-135`/`-136` open; snap `EDb-75` (`Func[2:0]`) onto `ALU`.
  - Connect `AJkUFUV-131` (`EX1/EX2 RTI`) into `EX2/MEM.WB` and fix `AJkUFUV-117` label typo `'EX/1EX2 MemToReg'`.

---

## 5. Execute-2 Stage (`EX1/EX2`, Address `ADDER`, Branch Resolution MUX) (Confirmed)

- **Conditional Branch Resolution (`Diagram-updated.drawio.xml` verified):**
  - `MUX[Bp7aH2Xenu6jLRE5qLfv-40]` selects from `{00: CCR[0] (Z), 01: CCR[1] (N), 10: CCR[2] (C), 11: '0'}` using `EX1/EX2.FUNC[2:1]` (`Bp7aH2Xenu6jLRE5qLfv-89`), matching `JZ=00`, `JN=01`, `JC=10`.
  - `AND` (`AJkUFUV-pGmjdCgnBkmP-166`) gates the MUX output with `EX1/EX2.CondJump` (`AJkUFUV-pGmjdCgnBkmP-173` from `lMy2ZUsteP7GXWfD9EDb-52`):
    `ConditionalJump = EX1/EX2.CondJump AND MUX[v-40]_out`
    preventing non-branch instructions with `FUNC[2:1] = "00"` from triggering when `Z = 1`.
  - `ConditionalJump` (`JUNC(v-43)`) drives `OR[v-35]`, `MUX[l0-2]` (`Conditional Immediate`), `HAZERD DETECTION UNIT`, `HLT FSM`, and `CCR REG` flag clearing (`Clear_Z/N/C`).
- **Effective Address Calculation (`ADDER` `4NL-17fKrg2pSqvsIYHU-38`):** Computes `EX1/EX2.ReadData1(Forwarded) + EX1/EX2.Immediate-Offset` (`imm32`) for `LDD`/`STD` into `EX2/MEM.CalculatedAddress`. *(Note: `ADDER` coordinates in XML are visually connected via draw.io geometry.)*
- **`RTI` Derivation:** `EX1/EX2.RTI = EX1/EX2.RET/RTI AND FUNC[1]` (`AJkUFUV-pGmjdCgnBkmP-122`) → `EX2/MEM.WB`.

---

## 6. Memory Stage (`EX2/MEM`, `SP Unit`, `StoreData` & CCR Packing, `MEM/WB`) `[In Progress]`

- **Pending Items:** `SP` pre-increment (`SP + 1`) address on `POP`/`RET`/`RTI` & `SP` reset (`4095`) + removing stale `CU → MUX[nq-5]` wire (`EDb-98`), `StoreData` `MUX[Z-61]` + `PC`/`PC+1`/`PC+2` + `CCR[31:29]` packing (`r` / `PC Store` control from `EX2/MEM.M`).

---

## 7. Remaining Diagram Sections `[Pending Review]`

- **Write-Back Stage & Global Reset/Flush:** `[Pending Review]`
