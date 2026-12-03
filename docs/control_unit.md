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
| `MemoryOP` | `EX2/MEM` (`Y2mi-1` via `JUNC(-228)`) | 1 | **Remove (unused)** | Leftover wire from prior `PC EN` scheme; now handled by `AND[w-91]`/`OR[A-11]` |
| `FUNC[2:0]` (`Inst[2:0]`) | `IF/ID` (`AJkUFUV-pGmjdCgnBkmP-31` via `JUNC(v-16)`) | 3 | **Wired** | Required for `IS_HLT?`, `SETC`, `OutOp`, `InOp`, `FlagWrite`, `CarryWrite`, `MemRead`, `MemWrite`, `StackOp`, `Jump or Call`, `CALL`, `RET`/`RTI`, `ReadsA`/`ReadsB` |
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
| `SWP` | `MUX[-103]` (`fv-200`) | `IS_SWP?` | Selects constructed `MOVS` (`00111` \| `000` \| `D` \| `B` \| `0...0` \| `111` via `AJkUFUV-pGmjdCgnBkmP-19`) into `IF/ID` on cycle 2; `MOV` executes on cycle 1 |
| `Jump or Call` | `AND[w-48]` (`Lfv-32`, `Lfv-33`) | `IsCTL AND op4 AND (F2 AND F1)` (`JMP`, `CALL`, `INT`, `HWINT`) | Early unconditional redirect in ID (gated by `NOT F2_invalid AND NOT Stall_ID` in `AND[w-48]` via `AJkUFUV-pGmjdCgnBkmP-88`) |
| `Read A` | `HAZERD DETECTION UNIT` (`AJkUFUV-pGmjdCgnBkmP-51`) | `(IsALU AND NOT (F2 AND F1 AND F0)) OR (IsMEM AND op4)` | Qualifies Load-Use `A` match (`ADD/SUB/CMP/INC/SHL/AND/NOT/SHR`, `LDD`/`STD` base) |
| `Read B` | `HAZERD DETECTION UNIT` (`AJkUFUV-pGmjdCgnBkmP-51`) | `(IsALU AND NOT op4 AND ((NOT F1 AND NOT (F2 AND F0)) OR (F1 AND F0))) OR (IsMEM AND F0) OR OutOp` | Qualifies Load-Use `B` match (`ADD/SUB/CMP/AND/MOV/SWAP/MOVS`, `PUSH/STD`, `OUT`) |

---

## 4. Outputs — Pipeline Control Signals (`[Pending Stage Review]`)

| Output Signal | Stage Used | Equation (`instructions.md` §4) | Status / Notes |
|---|---|---|---|
| `IS_HLT?` | Decode (`HLT FSM`) | `IsSYS AND F0` | **Confirmed:** Latches `HLT FSM` only when `NOT ConditionalJump AND NOT MEM/WB.RET`; immediately drops `HLT_EN`/`HLT_PC_EN`, gates `Inject HWINT`, bubbles `ID/EX1`, and clears only on `RST` |
| `MOVS` | EX1 (`Forwarding Unit`) | `IsALU AND op1 AND op0` (`"00111"`) | **Confirmed:** Masks `EX1/EX2` forwarding only (from its `MOV` partner) |
| `ALUSrc` | EX1 (`MUX[Z-36]`) | `op4` | **Confirmed:** Selects `imm32` over `ReadData2(Forwarded)` |
| `OutOp` | EX1 (`OUT Port`) | `IsIO AND NOT F0` | **Confirmed:** Enables `OUT.PORT <= ReadData2(Forwarded)` |
| `InOp` | EX1 (`MUX[AJkUFUV-pGmjdCgnBkmP-109]`) | `IsIO AND F0` | **Confirmed:** Selects `IN Port` (`AJkUFUV-pGmjdCgnBkmP-108`) into EX1 ALU input B (`FUNC = 111`, `PASS B`); 0 stalls, does not propagate to `EX1/EX2.M`/`EX2/MEM.M` |
| `FlagWrite` | EX1 (`CCR REG`) | `IsALU AND NOT (F2 AND F1 AND F0)` | **Confirmed:** `{Z, N}` write enable (`Z_EN`/`N_EN` gated with `NOT ConditionalJump` in EX1) |
| `CarryWrite` | EX1 (`CCR REG`) | `(IsALU AND NOT F2) OR SETC` | **Confirmed:** `C` write enable (`C_EN` gated with `NOT ConditionalJump` in EX1) |
| `SETC` | EX1 (`Carry_in`) | `IsSYS AND F1` | **Confirmed:** Forces `Carry_in = ALU_C OR SETC = 1` into `MUX[-477]` |
| `CondJump` | EX2 (`AND[AJkUFUV-pGmjdCgnBkmP-166]`) | `IsCTL AND op4 AND NOT (F2 AND F1)` | **Confirmed:** Qualifies `MUX[v-40]` for `JZ`/`JN`/`JC` only (`JMP`/`CALL`/`INT`/`HWINT` resolve in ID) |
| `MemRead` | MEM (`MUX[-126]`) | `(IsMEM AND NOT F0) OR (IsCTL AND NOT op4 AND NOT F0)` | `[Pending MEM Review]` `POP`, `LDD`, `RET`, `RTI` |
| `MemWrite` | MEM (`MUX[-122]`) | `(IsMEM OR IsCTL) AND F0` | `[Pending MEM Review]` `PUSH`, `STD`, `CALL`, `INT`, `HWINT` |
| `MemoryOP` | MEM (`MUX[Db-3]`) | `MemRead OR MemWrite` | `[Pending MEM Review]` Structural hazard signal |
| `StackOp` | MEM (`SP`, `MUX[nq-5]`) | `(IsMEM AND NOT op4) OR (IsCTL AND (NOT op4 OR F0))` | `[Pending MEM Review]` Enables SP update & selects SP address (`FUNC[0]` selects `+1`/`-1`) |
| `CALL` | MEM (`+2` `wZ-386`) | `IsCTL AND op4 AND F0 AND NOT INT` | `[Pending MEM Review]` Selects `PC+2` push value |
| `Interrupt` / `PushFlags` | MEM | `INT` | `[Pending Interrupt/MEM Review]` Pushes `PC(+1)` + `CCR` |
| `RET` / `RTI` | `RET/RTI OR`, MEM/WB (`PC` & `CCR`) | `RET_RTI = IsCTL AND NOT op4 AND NOT F0` *(no separate `RTI` CU output)* | `RET_RTI` feeds `RET/RTI OR` (`-90`); `RTI` is derived later in EX2 as `EX1/EX2.RET/RTI AND FUNC[1]` (`AJkUFUV-pGmjdCgnBkmP-122`) → `EX2/MEM.WB` → `MEM/WB.WB` (`2 FFs`) |
| `MemToReg` | WB (`MUX[b-14]`) | `IsMEM AND NOT F0` | `[Pending WB/Decode Review]` Also Load-Use hazard flag |
| `RegWrite` | WB (`RegFile`) | `(IsALU AND NOT (IsALU AND NOT op1 AND op0)) OR InOp OR (IsMEM AND NOT F0)` | `[Pending WB Review]` Excludes `CMP` |
