# Diagram & Architecture Documentation (Living Spec)

> **Source of truth:** [instructions.md](instructions.md) + architecture review of [Diagram.drawio.xml](design/Diagram.drawio.xml) (consolidated canonical schematic).  
> **Status:** **Confirmed** across all 7 sections (ISA, Fetch, Decode, EX1, EX2, MEM, WB & `RST_FSM` Global Reset).

---

## 1. Global ISA & Control Conventions (Confirmed)

The schematic follows the re-encoded ISA in [instructions.md](instructions.md):

- **Universal Word 1 Layout (32-bit):**
  `OPCODE[31:27] | A[26:24] | B[23:21] | D[20:18] | RESERVED[17:6] | IDX[5] | HW[4] | INT[3] | FUNC[2:0]`
- **Fixed Register Slots (No `RegDst` MUX):**
  - `A[26:24]` → `RegFile.ReadReg1` (ALU operand A / `LDD`/`STD` base)
  - `B[23:21]` → `RegFile.ReadReg2` (ALU operand B / `STD`/`PUSH` data / `OUT` source)
  - `D[20:18]` → `WriteAddress` carried directly down `ID/EX1 → EX1/EX2 → EX2/MEM → MEM/WB`
  - **Applied Diagram State (`Diagram.drawio.xml` verified):** `RegDst` MUX (`gTSNnUv6IsN6cBO1ZOOd-16`) removed; IF/ID field slices use `A[26:24]` (`AJkUFUV-pGmjdCgnBkmP-3/-4`) and `B[23:21]` (`AJkUFUV-pGmjdCgnBkmP-9/-10`), and EX1 `OUT Port` (`pxEL5e6bgHbEdCMaS-wZ-169`) is fed via `nI4cduTPO7Efhi1oWmhq-6` (Port B).
- **Direct `FUNC` Control (No `ALUOP[1:0]` / `ALU Control` / `JMPType`):**
  - `FUNC[2:0]` drives the EX1 ALU directly.
  - `FUNC[2:1]` drives the EX2 branch condition MUX directly (`JMPType` removed).
- **Stack Control (`StackOp` + `FUNC[0]` instead of `StackOpType[1:0]`):**
  - `StackOp = (IsMEM & ~op4) OR (IsCTL & (~op4 OR F0))` enables SP update and selects `SP` over the EX2 calculated address.
  - `FUNC[0]` selects direction directly: `0` = stack read (`SP + 1` for `POP`, `RET`, `RTI`), `1` = stack write (`SP - 1` for `PUSH`, `CALL`, `INT`, `HWINT`).

---

## 2. Fetch Stage — F1/F2 Timing, Stall Recovery, Flush & `INT UNIT` (Confirmed)

> Detailed module docs: [control_unit.md](control_unit.md) · [hazard_detection_unit.md](hazard_detection_unit.md) · [forwarding_unit.md](forwarding_unit.md) · [int_unit.md](int_unit.md) · [hlt_fsm.md](hlt_fsm.md) · [pipeline_registers.md](pipeline_registers.md) · [instruction_flows.md](instruction_flows.md) · [hazards.md](hazards.md)

### 2.1 Two-Stage Fetch (`F1` before `Mem`, `F2` after synchronous `Mem`)
Because `Mem` is a synchronous M10K RAM ([VHDL_STYLE_GUIDE.md](../agents/VHDL_STYLE_GUIDE.md#L165-L173)), data appears one cycle after `Mem.Address` is driven:
- **F1:** `PC` (`3by8KGTbHKEjSflQuKPw-1`) drives `Mem.Address` (via `MUX[-359]` / `MUX[Db-3]` / `MUX[-259]`), while `PC_F2` (`pxEL5e6bgHbEdCMaS-wZ-352`) latches that address for F2 when `PC_F2 Enable = 1`.
- **F2:** `Mem.ReadData` outputs the fetched word one cycle later alongside `PC_F2`, passing through `DEMUX[b-35]` (`Imm32`) → `MUX[-399]` (`Inject HWINT`) → `MUX[-103]` (`SWP → MOVS`) → `Mux[Z-82]` (`Flush → NOP`) into `IF/ID`.

### 2.2 `F2_invalid`, Re-Fetch on Stall (`PC_F2`), and `F2_flush` (Confirmed)
- **No second DEMUX:** Keep only `DEMUX[b-35]` (`Imm32`) and `Mux[Z-82]` (`Flush`) before `IF/ID`.
- **1-bit `f2 Flush FF` (`gvyOLyOixpWHGuaWryZw-4`) & `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-9`):**
  - `f2 Flush FF` sits next to `PC_F2`, presets to **`1`** on `RST` (squashing `M[0]` after reset), and captures `D = Redirect_Active OR ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)`.
  - `F2_invalid = MEM/WB.MemOP OR F2_Flush`.
  - **`F2_invalid` gates `Mux[Z-82]` (`IF/ID` flush only — never `ID/EX1` or `EX1/EX2`), `DEMUX[b-35]` (`Imm32 And not F2invalid = op4 AND NOT F2_invalid`), and `AND[w-48]` (`not F2 Invalid` gating CU's direct `JUMP or CALL` wire `AJkUFUV-pGmjdCgnBkmP-229`, which replaced the old separate `JMP`/`CALL` `OR` gate).**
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
  - `HWINT` is derived in Decode as `IF/ID.Instruction[4] AND IF/ID.Instruction[3]` (`inst[3] And inst[4] = ISHWINT?`, `epvg_YedwsObWBURNfjF-1`) after `Mux[Z-82]` and `MUX[-103]` (`IF/ID.HWINT` FF and `INT UNIT.IS_HWINT?` removed), feeding `ID/EX1.HWINT` and `HWINT OR` so flushed/swapped cycles never carry a ghost `HWINT = 1`.

### False-Trigger Guard on `Instruction[5:3]`
Because `Mem` is Von-Neumann, `Mem.ReadData` also carries non-instruction words whose bit `3` can be `1`:
1. **Two-word immediate/offset (`Imm32 And not F2invalid = 1`):** `DEMUX[b-35]` routes Word 2 to the immediate path and **forces `0` (`NOP`)** onto the instruction path.
2. **Invalid F2 (`F2_invalid = MEM/WB.MemOP OR F2_Flush`) or branch flush:** `Mux[Z-82]` **flushes the `IF/ID` input to `NOP` (`0`)**.

Therefore, `JUNC(-370)` only ever sees a valid Word 1 (where the assembler guarantees `Inst[3] = 0` for all non-interrupt instructions), an injected `HWINT`, or `0x00000000` — preventing `Mem.ReadData` data/immediates from false-triggering `ISINT?`.

---

## 3. Decode Stage (`IF/ID`, `RegFile`, `CU`, `SignExtend`, `SWAP/MOVS`, `HLT FSM`, `Hazard Detection Unit`) (Confirmed)

### 3.1 `SWAP` → `MOV` + `MOVS` Expansion (`MUX[-103]`, Confirmed)
- **Datapath Wiring (`Diagram.drawio.xml` verified):**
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
- **Cleaned Up in `Diagram.drawio.xml`:** The unused left-side `SignExtend` template block (`8bd40a1UAJUTp_gV1gCq-1`) has already been removed.

### 3.3 `CU` Input Wiring & `HLT FSM` (`pxEL5e6bgHbEdCMaS-wZ-290`) (Confirmed)
- **`CU` Inputs (`Diagram.drawio.xml` verified):** `FUNC[2:0]` is wired from `JUNC(v-16)` (`AJkUFUV-pGmjdCgnBkmP-31`) into `CU`. *(Verified cleaned up: unused leftover `MemoryOP` wire `Nj3jxXCfnzVE2U5aY2mi-1` is already removed in `Diagram.drawio.xml`.)*
- **`HLT FSM` Behavior (`Diagram.drawio.xml` verified):**
  - Receives `IS_HLT?`, `RST`, `ConditionalJump` (`-36`), and `RET/RTI` (`-40`), entering `HALTED` only on **`IS_HLT? AND NOT ConditionalJump AND NOT MEM/WB.RET`** so a speculative/flushed `HLT` never freezes the CPU.
  - Immediately drops `HLT_EN = 0` (`IF/ID.EN`) and `HLT_PC_EN = 0` (`PC_EN`), outputs `HALTED` (`-42`) to `INT UNIT` (gates off `Inject HWINT`) and (`-47`) to `HAZERD DETECTION UNIT` (`Flush_ID_EX1` injects `NOP`), letting older instructions in `ID/EX1..MEM/WB` drain cleanly to WB.
  - Clears only on `RST`.

### 3.4 Load-Use Hazard (`LDD` / `POP`) (Confirmed)
- **3-Stage Pre-WB Detection (`Diagram.drawio.xml` verified):** Because `LDD`/`POP` computes its address in EX2 and reads synchronous M10K `Mem` in MEM (`Mem.ReadData` only becomes available for forwarding at `MEM/WB` via `MUX[b-14]`), `HAZERD DETECTION UNIT` checks `MemToReg` and `D[20:18]` across **all three pre-WB stages** (`ID/EX1`, `EX1/EX2`, `EX2/MEM`) against `IF/ID.A[26:24]` and `IF/ID.B[23:21]`.
- **`ReadsA` / `ReadsB` Qualification:** `CU` drives `Read A, Read B` (`AJkUFUV-pGmjdCgnBkmP-51`) into `HAZERD DETECTION UNIT` so unused `000` register fields never false-stall on `R0` loads:
  - `ReadsA = (IsALU AND NOT (F2 AND F1 AND F0)) OR (IsMEM AND op4)`
  - `ReadsB = (IsALU AND NOT op4 AND ((NOT F1 AND NOT (F2 AND F0)) OR (F1 AND F0))) OR (IsMEM AND F0) OR OutOp`
- **`Jump or Call` Gate:** `Not Stall_ID` (`AJkUFUV-pGmjdCgnBkmP-88`) also feeds `AND[gvyOLyOixpWHGuaWryZw-48]` (`Jump or Call AND not F2 Invalid AND Not Stall_ID`).

### 3.5 `RET` / `RTI` In-Flight Squash (`RET/RTI_in_pipe`, HDU-Only) & `EX2/MEM` / `MEM/WB` Flush Cleanup (Confirmed)
- **HDU-Only Consolidation (`AJkUFUV-pGmjdCgnBkmP-104`):** `RET/RTI_in_pipe = CU.RET_RTI OR ID/EX1.RET/RTI OR EX1/EX2.RET/RTI OR EX2/MEM.RET/RTI` feeds **only** `HAZERD DETECTION UNIT` (standalone external `RET/RTI OR` block `-90` was removed in `Diagram.drawio.xml` and `RET/RTI_in_pipe` was removed from `INT UNIT`, while `MEM/WB.RET/RTI` `wZ-152` stays separate for `Redirect_Active`). *(No `RET/RTI_in_pipe` gate is needed inside `INT UNIT` because `Mux[Z-82]` clears `IF/ID.Instruction[4:3]` before Decode reads `HWINT = Instruction[4] AND Instruction[3]`, leaving `HWINT PENDING FF` set to retry cleanly.)*
- **Pipeline Isolation:** `Flush_IF_ID` (`Mux[Z-82]`) asserts on `RET/RTI_in_pipe OR MEM/WB.RET`, converting all sequential instructions (and any injected `HWINT`) fetched behind `RET`/`RTI` into `NOP`s before `IF/ID` and `JUNC(-370)`.
- **Clean `EX2/MEM` & `MEM/WB` Flushes:** Because no post-`RET` instruction can enter EX1, **`Flush_EX2_MEM` (`MUX[-196]`) = `RST`** and **`Flush_MEM_WB` (`MUX[-205]`) = `RST`**.

---

## 4. Execute-1 Stage (`ID/EX1`, `Forwarding Unit` & MUXes, `ALU`, `ALUSrc`, `OUT Port`, `CCR REG`) (Confirmed)

### 4.1 `FORWARDING UNIT` (`lMy2ZUsteP7GXWfD9EDb-101`) & EX1 `IN Port` (`PASS B`, Confirmed)
- **EX1 `IN Port` (`Diagram.drawio.xml` verified):** `IN` (`opcode = 00001`, re-encoded to `FUNC = 111` `PASS B`) reads `IN Port` (`AJkUFUV-pGmjdCgnBkmP-108`) in EX1 via `MUX[AJkUFUV-pGmjdCgnBkmP-109]` (`InOP` from `ID/EX1.EX1`, placed after `ALUSrc` `MUX[Z-36]` so `InOP` overrides `imm32` into ALU Input B `AJkUFUV-pGmjdCgnBkmP-113`). Its value flows into `EX1/EX2.CalculatedValue` and forwards with **0 stalls** (MEM-stage `MUX[-172]` removed; `EX2/MEM_body` connects directly to `JUNC(-263)`).
- **`FORWARDING UNIT` Rules:**
  - Wired inputs `EX1/EX2.MemToReg` (`AJkUFUV-pGmjdCgnBkmP-116`) and `EX2/MEM.MemToReg` (`-118`) suppress forwarding from in-flight loads before `MEM/WB` (`MUX[b-14]`).
  - Priority: **`EX1/EX2 > EX2/MEM > MEM/WB`**.
  - `ID/EX1.MOVS` (`fv-309`) masks **only** `EX1/EX2` forwarding (`EX1_EX2_Fwd_En = EX1/EX2.RegWrite AND NOT EX1/EX2.MemToReg AND NOT ID/EX1.MOVS`), preserving `EX2/MEM` and `MEM/WB` forwarding. *(Full details in [forwarding_unit.md](forwarding_unit.md).)*

### 4.2 `CCR REG` (`pxEL5e6bgHbEdCMaS-wZ-473`), `SETC`, Direct EX2 Read & Branch Clearing (Confirmed)
- **Direct EX2 Read (`Diagram.drawio.xml` verified):** `CCR REG` (`CCR[2:0] = {C, N, Z}`) drives `JUNC(-106)` directly via `Bp7aH2Xenu6jLRE5qLfv-93` (bypassing `EX1/EX2`; `Bp7aH2Xenu6jLRE5qLfv-107` removed), feeding EX2 `MUX[v-40]` and `EX2/MEM.CCR` (`Bp7aH2Xenu6jLRE5qLfv-98`).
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
- **Cosmetic EX1/EX2 Wire Snaps (See §7.2):** Snap `FlagWrite`, `CarryWrite`, and `SETC` (`AJkUFUV-135`/`-136`) onto `ID/EX1.EX1` (`lMy2ZUsteP7GXWfD9EDb-49`), `lMy2ZUsteP7GXWfD9EDb-75` (`Func[2:0]`) onto `ALU`, and `AJkUFUV-131` (`EX1/EX2 RTI`) onto `EX2/MEM.WB` (duplicate `AJkUFUV-153` and `AJkUFUV-117` label typo are already cleaned up in `Diagram.drawio.xml`).

---

## 5. Execute-2 Stage (`EX1/EX2`, Address `ADDER`, Branch Resolution MUX) (Confirmed)

- **Conditional Branch Resolution (`Diagram.drawio.xml` verified):**
  - `MUX[Bp7aH2Xenu6jLRE5qLfv-40]` selects from `{00: CCR[0] (Z), 01: CCR[1] (N), 10: CCR[2] (C), 11: '0'}` using `EX1/EX2.FUNC[2:1]` (`Bp7aH2Xenu6jLRE5qLfv-89`), matching `JZ=00`, `JN=01`, `JC=10`.
  - `AND` (`AJkUFUV-pGmjdCgnBkmP-166`) gates the MUX output with `EX1/EX2.CondJump` (`AJkUFUV-pGmjdCgnBkmP-173` from `lMy2ZUsteP7GXWfD9EDb-52`):
    `ConditionalJump = EX1/EX2.CondJump AND MUX[v-40]_out`
    preventing non-branch instructions with `FUNC[2:1] = "00"` from triggering when `Z = 1`.
  - `ConditionalJump` (`JUNC(v-43)`) drives `OR[v-35]`, `MUX[l0-2]` (`Conditional Immediate`), `HAZERD DETECTION UNIT`, `HLT FSM`, and `CCR REG` flag clearing (`Clear_Z/N/C`).
- **Effective Address Calculation (`ADDER` `4NL-17fKrg2pSqvsIYHU-38`):** Computes `EX1/EX2.ReadData1(Forwarded) + EX1/EX2.Immediate-Offset` (`imm32`) for `LDD`/`STD` into `EX2/MEM.CalculatedAddress`. *(Note: `ADDER` coordinates in XML are visually connected via draw.io geometry.)*
- **`RTI` Derivation:** `EX1/EX2.RTI = EX1/EX2.RET/RTI AND FUNC[1]` (`AJkUFUV-pGmjdCgnBkmP-122`) → `EX2/MEM.WB`.

---

## 6. Memory Stage (`EX2/MEM`, `SP Unit`, `StoreData` & CCR Packing, `MEM/WB`) (Confirmed)

- **`SP Unit` Pre-Increment / Post-Decrement & Reset (`Diagram.drawio.xml` verified):**
  - Expanded subcircuit `AJkUFUV-pGmjdCgnBkmP-199` (top-level `SP` block `_z2ynw5i84YSIfWhdnnq-6`):
    - **`SP` Register (`HYb6P3PD-77peemX1FW9-4`):** 12-bit (`[11:0]`, matching `4096 × 32`-bit memory); `RST` (`AJkUFUV-pGmjdCgnBkmP-181`) initializes `SP <= 4095` (`0xFFF`). On rising clock edge, loads `MUX[HYb6P3PD-77peemX1FW9-14]` selected by `{EX2/MEM.M.StackOp, EX2/MEM.FUNC[0]}` (`lOKtd7Yju2Oe_R-b4Yym-1`, `HYb6P3PD-77peemX1FW9-15`):
      - `StackOp = 0`: hold `SP` (`HYb6P3PD-77peemX1FW9-11`)
      - `StackOp = 1, FUNC[0] = 0` (`POP`, `RET`, `RTI`): `SP <= SP + 1` (`HYb6P3PD-77peemX1FW9-5`)
      - `StackOp = 1, FUNC[0] = 1` (`PUSH`, `CALL`, `INT`, `HWINT`): `SP <= SP - 1` (`HYb6P3PD-77peemX1FW9-7`)
    - **Dual Address Output `MUX[AJkUFUV-pGmjdCgnBkmP-176]`:** Controlled by `EX2/MEM.FUNC[0]` (`AJkUFUV-pGmjdCgnBkmP-180` via `lOKtd7Yju2Oe_R-b4Yym-4`) to separate the memory address from the stored next `SP`:
      - `FUNC[0] = 0` (`POP`, `RET`, `RTI` pre-increment): outputs `SP + 1` (`AJkUFUV-pGmjdCgnBkmP-192`)
      - `FUNC[0] = 1` (`PUSH`, `CALL`, `INT`, `HWINT` post-decrement): outputs `SP` (`AJkUFUV-pGmjdCgnBkmP-187`)
    - **Memory Address `MUX[_z2ynw5i84YSIfWhdnnq-5]`:** Controlled solely by `EX2/MEM.M.StackOp` (`Bp7aH2Xenu6jLRE5qLfv-197`; stale `CU → MUX[nq-5]` wire `lMy2ZUsteP7GXWfD9EDb-98` removed), selecting `SP_addr` (`lMy2ZUsteP7GXWfD9EDb-1` when `StackOp = 1`) over `EX2/MEM.CalculatedAddress` (`LDD`/`STD` when `StackOp = 0`).
- **`StoreData` `MUX[pxEL5e6bgHbEdCMaS-wZ-61]`, `M`-Driven Select, & CCR Packing (`Diagram.drawio.xml` verified):**
  - Removed obsolete `'r'` splitter (`pxEL5e6bgHbEdCMaS-wZ-118`) from `EX2/MEM.WB`; `EX2/MEM.WB` (`AJkUFUV-pGmjdCgnBkmP-77` → `wZ-119`) now feeds `Bp7aH2Xenu6jLRE5qLfv-115` → `MUX[wZ-205]` → `MEM/WB.WB` directly.
  - Carried `CALL` (`IsCTL AND op4 AND F0 AND NOT INT`) and `INT` (`Inst[3]`) inside control group `M` (`CU → ID/EX1.M → EX1/EX2.M → EX2/MEM.M`), tapped via `JUNC(AJkUFUV-pGmjdCgnBkmP-204)` (`pxEL5e6bgHbEdCMaS-wZ-164` → `AJkUFUV-200` `'M'`, and `wZ-138` → `wZ-142` for `MEM/WB`) alongside `EX2/MEM.HWINT` (`wZ-122` labeled `'Call, INT, HWINT'`) to drive `StoreData` `MUX[pxEL5e6bgHbEdCMaS-wZ-61]` → `Mem.WriteData` (`wZ-74`):
    - `CALL=0, INT=0` (`STD`, `PUSH`): `EX2/MEM.ReadData2(Forwarded)` (`wZ-68`)
    - `CALL=1, INT=0` (`CALL`): `(31 downto 12 => '0') & (EX2/MEM.PC + 2)` (`wZ-382`)
    - `INT=1, HWINT=0` (`SWINT`): `EX2/MEM.CCR[2:0] & (28 downto 12 => '0') & (EX2/MEM.PC + 1)` (`wZ-73`, where `[31:29] = {C, N, Z}`)
    - `INT=1, HWINT=1` (`HWINT`): `EX2/MEM.CCR[2:0] & (28 downto 12 => '0') & EX2/MEM.PC` (`wZ-391`)
  - **Label & Return-Slice Rule:** Fixed `pxEL5e6bgHbEdCMaS-wZ-500` from `'CCR TO PC[32:30]'` to **`'CCR TO PC[31:29]'`** (matching WB `wZ-487` `'Mem.ReadData[31:29]'`). Because `PC` is **12 bits (`[11:0]`)** in VHDL, Reset `M[0]`, `RET`, and `RTI` (`MUX[wZ-100]` / `MUX[wZ-274]`) slice **`Mem.ReadData[11:0]` directly** — ignoring `[31:29]` automatically with zero masking logic while `RTI` restores `CCR[2:0]` from `Mem.ReadData[31:29]`. Conversely, `CALL` (`PC+2`) and `INT`/`HWINT` widen unsigned `PC` via **zero-extension** `(31 downto 12 => '0') & pc[11:0]` (never sign-extending `PC`).
- **Memory Control MUXes (`MemWrite`, `MemRead`, `MemoryOP`):**
  - `MUX[Bp7aH2Xenu6jLRE5qLfv-122]` (`MemWrite`) and `MUX[Bp7aH2Xenu6jLRE5qLfv-126]` (`MemRead`), selected by `EX2/MEM.M.MemoryOP`, yield `MemWrite = '0'` and `MemRead = '1'` whenever `MemoryOP = 0` (instruction fetch / reset / idle), and pass `EX2/MEM.M.MemWrite` / `EX2/MEM.M.MemRead` when `MemoryOP = 1` (`MEM` stage owns M10K `Mem` for that cycle, triggering `F2_invalid`).

---

## 7. Write-Back Stage & Global Reset / Final Cleanup

### 7.1 Write-Back Stage (`MEM/WB`, `MUX[b-14]`, `RegFile` Half-Cycle Write) (Confirmed)

- **Register Write-Back MUX (`MUX[lMy2ZUsteP7GXWfD9EDb-14]`):** Selected by `MEM/WB.WB.MemToReg` (`lMy2ZUsteP7GXWfD9EDb-18`), chooses `Mem.ReadData` (`lMy2ZUsteP7GXWfD9EDb-9`) on `POP`/`LDD` (`MemToReg = 1`) or `MEM/WB.CalculatedValue` (`lMy2ZUsteP7GXWfD9EDb-16`) on ALU/`IN` (`MemToReg = 0`). Its output feeds `JUNC(Bp7a-272)` → `RegFile.WriteData` (`gTSNnUv6IsN6cBO1ZOOd-10`) and `EX1` Forwarding MUXes (`Bp7a-278` → `Bp7a-277` → `Bp7a-276`/`-279`).
- **Synchronous `Mem.ReadData` Lockstep & `MEM/WB.Enable = 1` (Phase-1 Architectural Justification):** M10K `Mem` (`y7s1uTAKwU-upL5AMMcX-8`) updates `ReadData` unconditionally on `rising_edge(clk)` with no stall/flush control. Keeping `MEM/WB.Enable = '1'` permanently aligns `Mem.ReadData` in lockstep with `MEM/WB.WB`, `MEM/WB.WriteAddress`, and `MEM/WB.RET/RTI`, saving a redundant 32-bit data register (~32 FFs) and keeping Load-Use stalls at 3 cycles. By contrast, `Fetch` intentionally keeps 2 stages (`F1 + F2 → IF/ID`) because `IF/ID` must freeze (`Stall_ID`, `W8_IMM32`, `HLT`) and isolate `Decode` from `EX2/MEM.MemoryOP` structural overwrites that M10K `dataout` cannot hold.
- **`RegFile` (`vz9jb92U3HGyZV1t29Dn-2`) Half-Cycle Write Timing (`falling_edge(clk)`):** `RegFile` writes `WriteData` to `WriteReg` (`MEM/WB.WriteAddress`, `lMy2ZUsteP7GXWfD9EDb-30`) enabled by `MEM/WB.WB.RegWrite` (`Bp7a-304`) on **`falling_edge(clk)`** ("write in 1st half of WB cycle, read combinationally in 2nd half"), so an instruction `I4` reading `Rd` in Decode 4 instructions after producer `I0` latches the updated value cleanly on the next `rising_edge(clk)` into `ID/EX1` (matching lecture timing with zero extra bypass MUXes).
- **Verified Label Fixes (`Diagram.drawio.xml`):** `'MEM/WN.RegWrite'` fixed to `'MEM/WB.RegWrite'` (`Bp7aH2Xenu6jLRE5qLfv-307`), and `'ReadDate'` fixed to `'ReadData'` (`pxEL5e6bgHbEdCMaS-wZ-278`).

### 7.2 Global Reset (`RST_FSM` / `RST_eff`) & Remaining Diagram Cleanups (Confirmed)

- **`RST_FSM` (`AJkUFUV-pGmjdCgnBkmP-222`, state diagram `AJkUFUV-pGmjdCgnBkmP-228`):**
  - **Motivation (Synchronous M10K `Mem`):** Cyclone V M10K `Mem` (`y7s1uTAKwU-upL5AMMcX-8`) performs synchronous reads (`dataout <= ram(address)` on `rising_edge(clk)` per [VHDL_STYLE_GUIDE.md](../agents/VHDL_STYLE_GUIDE.md#L160-L180); async reads break M10K inference). Loading `PC <= M[0]` therefore requires two rising clock edges (`Mem` latches `M[0]` on edge 1, `PC` latches `Mem.ReadData` on edge 2), so driving the reset trunk directly from external `reset` would fail on a 1-cycle or sub-cycle reset pulse.
  - **FSM Interface (`Diagram.drawio.xml` verified):** Receives external `reset` (`V8omVVzn1fEnV98Cint0-3` via `AJkUFUV-pGmjdCgnBkmP-223`) and outputs **`RST_eff`** (`AJkUFUV-pGmjdCgnBkmP-224` / `-226`) onto reset trunk `JUNC(pxEL5e6bgHbEdCMaS-wZ-215)`. Costs 2 FFs (3-state Moore FSM) while leaving all downstream reset/flush wires unchanged:
    - **`Wait_M0` (`AJkUFUV-pGmjdCgnBkmP-207`, `RST_eff = 1`):** Entered asynchronously on `reset = 1` (`RST=1 (async)` via `-210`/`-211` or `-216`/`-227`, holds `-212`/`-213` while `reset = 1`). Holds `Mem.Address = 0` (`MUX[wZ-259]`), `MemWrite = 0` (`EX2/MEM.M = 0`), `SP <= 4095` (`AJkUFUV-181`), `CCR <= "000"`, `HLT FSM = RUN`, `f2 Flush FF <= 1`, and pipeline flushes. First `rising_edge(clk)` with `reset = 0` (`-214`/`-215`) latches `M[0]` into `Mem.ReadData` and transitions to `Load_PC`.
    - **`Load_PC` (`AJkUFUV-pGmjdCgnBkmP-205`, `RST_eff = 1`):** Keeps `Mem.Address = 0`, keeps `f2 Flush FF = 1` and pipeline flushes (blocking `M[0]` from entering `IF/ID`), and keeps `MUX[wZ-274]` selecting `Mem.ReadData (= M[0])` into synchronous-load `PC` (`3by8KGTbHKEjSflQuKPw-1`, `PC_EN = 1`, no async clear). Next `rising_edge(clk)` with `reset = 0` (`-218`/`-219`) latches `PC <= M[0]` and transitions to `RUN`.
    - **`RUN` (`AJkUFUV-pGmjdCgnBkmP-206`, `RST_eff = 0`):** Normal execution (`-208`/`-209`); `PC = M[0]` fetches `M[M[0]]`, while `F2_Flush = 1` discards the `Load_PC`-cycle dummy read so execution begins cleanly at `M[M[0]]`.
- **VHDL Active-Low Mapping & Synchronous-Reset Targets:** Diagram `reset` / `RST_eff` are drawn active-high (`1`), whereas [VHDL_STYLE_GUIDE.md](../agents/VHDL_STYLE_GUIDE.md) uses active-low `rst = '0'` (`reset := not rst`). In VHDL, `PC` uses synchronous `RST_eff` load (`MUX[wZ-274]`, no async clear), while `HWINT PENDING FF` (`pxEL5e6bgHbEdCMaS-wZ-396`) and `SP` (`AJkUFUV-pGmjdCgnBkmP-181`) also reset via `RST_eff` (preserving 100% synchronous M10K `Mem` for sub-cycle, 1-cycle, and multi-cycle resets).
- **VHDL Implementation (`src/rst_fsm.vhd`):** entity `rst_fsm` (`clk`, `rst` in, `rst_eff` out), 3-state Moore FSM (`Wait_M0`, `Load_PC`, `RUN`; 2 FFs; `when others` -> `Wait_M0`). External `rst` is **active-low** (`'0'` = reset); `rst_eff` is **active-high** (`'1'` in `Wait_M0`/`Load_PC`, `'0'` in `RUN`). `rst = '0'` forces `Wait_M0` **asynchronously** (any pulse width, even sub-cycle with no clock edge); after `rst` returns to `'1'`, `rst_eff` stays high for >= 2 rising edges. **Sync-vs-async decision:** `rst_fsm` is the *only* module with an async reset (on `rst`); every other module (`hlt_fsm`, `int_unit`, `pipeline_regs`, `PC`, `SP`, ...) uses `rst_eff` as a **synchronous** active-high clear/preset. (`ccr_reg.vhd` currently uses async `rst`; it may be re-tied to `rst_eff` at integration.)
- **Remaining Cosmetic-Only Diagram Cleanups (No architectural blockers):**
  - EX1 wires: snap `AJkUFUV-135` (`C_EN`), `AJkUFUV-136` (`ZN_EN`), `AJkUFUV-131` (`EX1/EX2 RTI`), and `lMy2ZUsteP7GXWfD9EDb-75` (`Func[2:0]` → `ALU`) onto their port blocks.
  - **Left-Side Scratch Cleanup Already Applied (`Diagram.drawio.xml`):** Left-side scratch blocks (`8bd40a1UAJUTp_gV1gCq-1` `SignExtend`, old `OXAN70` `RegFile`, `6KknBRiFlhI24FHr4YFh-1/2/16/18`, `smGfdjRWBWJXyOfPrpq0-1`), `IF/ID.HWINT` (`wZ-411`/`-413`), and external `RET/RTI OR` (`AJkUFUV-90`) have already been removed (`RegDst` MUX `gTSNnUv6IsN6cBO1ZOOd-16`, duplicate `AJkUFUV-153`, and unused `CU` `MemoryOP` wire `Nj3jxXCfnzVE2U5aY2mi-1` are also removed). Only residual floating stub `AJkUFUV-106` (`INT UNIT`), `Bp7a-176` / inline note box `gvyOLyOixpWHGuaWryZw-42`, and the EX1 snaps remain on canvas.

---

## 8. Implementation & Area Optimization Notes (VHDL `src/` vs. Conceptual Schematic)

> [Diagram.drawio.xml](design/Diagram.drawio.xml) stays unchanged as the logical/conceptual schematic. To maximize Cyclone V ALM/FF efficiency (`5CSEMA5F31C6`), VHDL `src/` implements the following hardware optimizations:

1. **12-Bit (`[11:0]`) Address/PC/SP Trims & Zero-Extension (`-200` FFs):**
   - `PC`, `PC_F2`, `SP` (`4095`), `EX2/MEM.CalculatedAddress`, and all Fetch / EX2 / MEM address adders and MUXes are **`12` bits (`11 downto 0`)**, matching `4096 × 32`-bit M10K `Mem`.
   - `EX1/EX2.ReadData1(Forwarded)` and `EX1/EX2.Immediate-Offset` are also trimmed **`32 → 12` bits** (while `ID/EX1.imm32` remains **32 bits** for EX1 ALU ops such as `IADD`, `LDM`, `SHL`, and `SHR`, then `[11:0]` is sliced into `EX1/EX2` for the 12-bit EX2 `ADDER` and `CondJump` target).
   - Inter-stage FFs drop `618 → 458` bits, and total sequential state FFs drop **`689 → 489` bits** (`-200` FFs, excl. `RegFile` & `Mem`; optionally **`443` / `474` bits** if `IF/ID` omits `RESERVED[17:6]` `-12b` and `MEM` derives `MemoryOP = MemRead OR MemWrite` `-3b`).
   - **Unsigned Zero-Extend / Direct Slice:** Widen `PC` (`CALL` `PC+2`) with `(31 downto 12 => '0') & pc[11:0]` (never sign-extend unsigned `PC`); on `INT`/`HWINT`, pack `CCR[2:0] & (28 downto 12 => '0') & pc_saved[11:0]`; on Reset `M[0]`, `RET`, and `RTI`, slice `Mem.ReadData[11:0]` directly while `RTI` restores `CCR[2:0]` from `Mem.ReadData[31:29]`.
2. **Shared EX1 `ALU` Adder/Subtractor & Shifter:** One shared 33-bit adder/subtractor (`A + B_eff + cin`) handles `ADD`/`IADD` (`B, 0`), `SUB`/`CMP` (`~B, 1`), and `INC` (`0, 1`), paired with one shared reversible barrel shifter for `SHL`/`SHR`.
3. **Collapsed EX1 Port B MUX:** `MUX[wZ-36]` (`ALUSrc`) and `MUX[AJkUFUV-pGmjdCgnBkmP-109]` (`InOp`) collapse into a single 3-way priority MUX (`IN.PORT` > `imm32` > `FwdB`).
4. **Shared 12-Bit `SP` & `StoreData` Arithmetic:** One shared 12-bit add/sub computes `SP + (+1 / -1)` inside the `SP unit`, and MEM `+1` (`wZ-70`) / `+2` (`wZ-381`) merge into one shared 12-bit `PC + {2|1|0}` adder feeding a compact 2-to-1 `MUX[wZ-61]` driven by `CALL OR INT`.
5. **Control-Only Pipeline Flushes:** `MUX[mi-3]`, `MUX[qz-3]`, `MUX[-196]`, and `MUX[-205]` zero only control bits (`17` / `10` / `10` / `5` bits) and never flush 32-bit data fields.
   - **Note (HWINT flush, VHDL deviation):** the 1-bit `HWINT` metadata is also flushed (`ID/EX1` and `EX1/EX2` on `rst_eff`/flush, `EX2/MEM` on `rst_eff`) so a squashed `HWINT` cannot reach `EX2/MEM.HWINT` and clear `HWINT PENDING FF`; flush widths become `18` / `11` / `11` / `5` control-reset bits (FF counts unchanged). See [pipeline_registers.md](pipeline_registers.md).
   - **Module reset policy:** all pipeline registers, `hlt_fsm`, and `int_unit` reset **synchronously** on active-high `rst_eff`.
