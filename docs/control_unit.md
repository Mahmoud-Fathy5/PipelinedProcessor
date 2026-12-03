# Control Unit (`CU`) Documentation (Living Spec)

> **Diagram Block:** `CU` (`LMWrpkwF24qis-vl7IBs-1`) in Decode Stage  
> **Source of truth:** [instructions.md](instructions.md#L239-L285) + [Diagram-updated.drawio.xml](design/Diagram-updated.drawio.xml)  
> **Status:** Fetch-facing signals **confirmed**; Decode/EX1/EX2/MEM/WB control outputs marked `[Pending Review]` until their respective stages are reviewed.

---

## 1. Inputs

Notation: `op4..op0 = Inst[31:27]`, `F2..F0 = Inst[2:0]`, `IDX/HW/INT = Inst[5]/Inst[4]/Inst[3]` from `IF/ID`.

| Input Signal | Source | Width | Status | Purpose |
|---|---|---:|---|---|
| `OPCODE[31:27]` (`op[4:0]`) | `IF/ID` (`5_8NvNJiryVtiFYG17Nx-1`) | 5 | Wired | Instruction class and variant decode |
| `F2_invalid` | `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-9`) | 1 | Wired (`yZw-10`) | `MEM/WB.MemOP OR F2_Flush` — qualifies Word 2 arrival & ID `Jump or Call` |
| `MemoryOP` | `EX2/MEM` (`Y2mi-1` via `JUNC(-228)`) | 1 | Wired (check use) | `[Pending Decode Review]` Previously wired for `PC EN`; now handled by `AND[w-91]`/`OR[A-11]` |
| `FUNC[2:0]` (`Inst[2:0]`) | `IF/ID` | 3 | **Needs wiring in diagram** | Needed for `HLT`, `SETC`, `OutOp`, `InOp`, `FlagWrite`, `CarryWrite`, `MemRead`, `MemWrite`, `StackOp`, `CALL`, `RTI` |
| `INT` (`Inst[3]`) | `IF/ID` (`gvyOLyOixpWHGuaWryZw-153` via `SDd_2b52jzO62SN0eETA-20`) | 1 | **Wired** | Distinguishes `INT`/`HWINT` vs `CALL` for `PushFlags` (`Interrupt`), `PC+1`/`PC` vs `PC+2` (`CALL`) |
| `HW` (`Inst[4]`) / `IDX` (`Inst[5]`) | `IF/ID` | 1+1 | `[Pending Interrupt Review]` | `HW` (`Inst[4]`) distinguishes `HWINT` (`PC`) vs `SWINT` (`PC+1`) in MEM if not carried separately via `IF/ID.HWINT` |

---

## 2. Internal Class Decode (`instructions.md` §4)

| Class Signal | Boolean Equation | Matching Opcodes |
|---|---|---|
| `IsSYS` | `op[4:0] = "00000"` | `NOP`, `HLT`, `SETC` |
| `IsIO` | `op[4:0] = "00001"` | `OUT`, `IN` |
| `IsALU` | `NOT op3 AND op2` | `ALU`, `CMP`, `SWAP`, `MOVS`, `ALUI` (`x01xx`) |
| `IsMEM` | `op3 AND NOT op2` | `STACK`, `MEMD` (`x10xx`) |
| `IsCTL` | `op3 AND op2` | `CTRL`, `BR` (`x11xx`) |

---

## 3. Outputs — Fetch & Front-End Interface (Confirmed)

| Output Signal | Target | Equation | Purpose |
|---|---|---|---|
| `Imm32_base` (internal) | — | `op4` | True for all 2-word instructions AND `INT`/`HWINT` (which read `M[vector]` via `INT UNIT` in F2 like a 2-word `CALL`) |
| `Imm32 And not F2invalid` | `DEMUX[b-35]` (`EDb-96`, `EDb-94`) & `INT UNIT` (`qfSZg633nGm4mspZ3mM2-26`) | `op4 AND NOT F2_invalid` | Routes valid Word 2 (or `M[vector]` for `INT`/`HWINT`) from `Mem.ReadData` to `imm32` / `UnConditional Immediate`, forces `0` (`NOP`) into `IF/ID`, and blocks `Inject HWINT` |
| `W8_IMM32` | `HAZERD DETECTION UNIT` (`Zw-149`) | `op4 AND F2_invalid` | Triggers `Stall_ID` for 1 cycle when Word 2 or `M[vector]` was delayed by `F2_invalid` (e.g., `EX2/MEM.MemoryOP`) |
| `IS_SWP?` | `HAZERD DETECTION UNIT` (`Zw-138`) | `IsALU AND op1 AND NOT op0` (`op[4:0] = "00110"`) | Requests `PC_F2` re-fetch + `F2_flush` on `SWAP` |
| `SWP` | `MUX[-103]` (`fv-200`) | `IS_SWP?` | Injects `MOVS` into `IF/ID` on the cycle after `MOV` issues `[Pending Decode Review for field swap]` |
| `Jump or Call` | `AND[w-48]` (`Lfv-32`, `Lfv-33`) | `IsCTL AND op4 AND (F2 AND F1)` (`JMP`, `CALL`, `INT`, `HWINT`) | Early unconditional redirect in ID (gated by `NOT F2_invalid` in `AND[w-48]`) |

---

## 4. Outputs — Pipeline Control Signals (`[Pending Stage Review]`)

| Output Signal | Stage Used | Equation (`instructions.md` §4) | Status / Notes |
|---|---|---|---|
| `IS_HLT?` | Decode (`HLT FSM`) | `IsSYS AND F0` | `[Pending Decode Review]` Freeze `PC`/`IF/ID` until reset |
| `MOVS` | EX1 (`Forwarding Unit`) | `IsALU AND op1 AND op0` (`"00111"`) | `[Pending Decode/EX1 Review]` Disables ALU-to-ALU forwarding from prior `MOV` |
| `ALUSrc` | EX1 (`MUX[Z-36]`) | `op4` | `[Pending EX1 Review]` Selects `imm32` over `ReadData2(Forwarded)` |
| `OutOp` | EX1 (`OUT Port`) | `IsIO AND NOT F0` | `[Pending EX1 Review]` Enables `OUT.PORT <= ReadData2(Forwarded)` |
| `InOp` | MEM (`MUX[-172]`) | `IsIO AND F0` | `[Pending MEM Review]` Selects `IN Port` into `MEM/WB` |
| `FlagWrite` | EX1 (`CCR REG`) | `IsALU AND NOT (F2 AND F1 AND F0)` | `[Pending EX1 Review]` Z/N write enable |
| `CarryWrite` | EX1 (`CCR REG`) | `(IsALU AND NOT F2) OR (IsSYS AND F1)` | `[Pending EX1 Review]` C write enable (`SETC` forces `C=1`) |
| `Branch` / `CondJump` | EX2 (`MUX[v-40]`) | `IsCTL AND op4 AND NOT (F2 AND F1) AND NOT INT` | `[Pending EX2 Review]` Conditional `JZ`/`JN`/`JC` in EX2 (`JMP`/`CALL` resolve in ID) |
| `MemRead` | MEM (`MUX[-126]`) | `(IsMEM AND NOT F0) OR (IsCTL AND NOT op4 AND NOT F0)` | `[Pending MEM Review]` `POP`, `LDD`, `RET`, `RTI` |
| `MemWrite` | MEM (`MUX[-122]`) | `(IsMEM OR IsCTL) AND F0` | `[Pending MEM Review]` `PUSH`, `STD`, `CALL`, `INT`, `HWINT` |
| `MemoryOP` | MEM (`MUX[Db-3]`) | `MemRead OR MemWrite` | `[Pending MEM Review]` Structural hazard signal |
| `StackOp` | MEM (`SP`, `MUX[nq-5]`) | `(IsMEM AND NOT op4) OR (IsCTL AND (NOT op4 OR F0))` | `[Pending MEM Review]` Enables SP update & selects SP address (`FUNC[0]` selects `+1`/`-1`) |
| `CALL` | MEM (`+2` `wZ-386`) | `IsCTL AND op4 AND F0 AND NOT INT` | `[Pending MEM Review]` Selects `PC+2` push value |
| `Interrupt` / `PushFlags` | MEM | `INT` | `[Pending Interrupt/MEM Review]` Pushes `PC(+1)` + `CCR` |
| `RET` / `RTI` | MEM/WB (`PC` & `CCR`) | `RET_RTI = IsCTL AND NOT op4 AND NOT F0`; `RTI = IsCTL AND NOT op4 AND F1` | `[Pending WB Review]` Restores `PC` (and `CCR` for `RTI`) |
| `MemToReg` | WB (`MUX[b-14]`) | `IsMEM AND NOT F0` | `[Pending WB/Decode Review]` Also Load-Use hazard flag |
| `RegWrite` | WB (`RegFile`) | `(IsALU AND NOT (IsALU AND NOT op1 AND op0)) OR InOp OR (IsMEM AND NOT F0)` | `[Pending WB Review]` Excludes `CMP` |
