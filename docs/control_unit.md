# Control Unit (`CU`) Documentation (Living Spec)

> **Diagram Block:** `CU` (`LMWrpkwF24qis-vl7IBs-1`) in Decode Stage  
> **Source of truth:** [instructions.md](instructions.md#L239-L285) + [Diagram.drawio.xml](design/Diagram.drawio.xml) · **Excel table:** [control_signals.xlsx](control_signals.xlsx)  
> **Status:** **Confirmed** across all pipeline stages (Fetch, Decode, EX1, EX2, MEM, and WB).

---

## 1. Inputs

Notation: `op4..op0 = Inst[31:27]`, `F2..F0 = Inst[2:0]`, `IDX/HW/INT = Inst[5]/Inst[4]/Inst[3]` from `IF/ID`.

| Input Signal | Source | Width | Status | Purpose |
|---|---|---:|---|---|
| `OPCODE[31:27]` (`op[4:0]`) | `IF/ID` (`5_8NvNJiryVtiFYG17Nx-1`) | 5 | Wired | Instruction class and variant decode |
| `F2_invalid` | `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-9`) | 1 | Wired (`yZw-10`) | `MEM/WB.MemOP OR F2_Flush` — qualifies Word 2 arrival & ID `Jump or Call` |
| `MemoryOP` | `EX2/MEM` (`Nj3jxXCfnzVE2U5aY2mi-1`) | 1 | **Removed (Verified)** | Leftover wire from prior `PC EN` scheme already removed in `Diagram.drawio.xml`; `PC EN` now uses `AND[w-91]`/`OR[A-11]` |
| `FUNC[2:0]` (`Inst[2:0]`) | `IF/ID` (`AJkUFUV-pGmjdCgnBkmP-31` via `JUNC(v-16)`) | 3 | **Wired** | Required for `IS_HLT?`, `SETC`, `OutOp`, `InOp`, `FlagWrite`, `CarryWrite`, `MemRead`, `MemWrite`, `StackOp`, `Jump or Call`, `CALL`, `RET`/`RTI`, `ReadsA`/`ReadsB` |
| `INT` (`Inst[3]`) | `IF/ID` (`gvyOLyOixpWHGuaWryZw-153` via `SDd_2b52jzO62SN0eETA-20`) | 1 | **Wired** | Carried in `M` (`Interrupt`/`PushFlags`); distinguishes `INT`/`HWINT` vs `CALL` for `PC+1`/`PC` vs `PC+2` (`MUX[wZ-61]`) |
| `HW` (`Inst[4]`) / `IDX` (`Inst[5]`) | `IF/ID` | 1+1 | **Confirmed** | Handled by `INT UNIT` for vector address (`1/2/3`), while Decode `HWINT` (`Inst[4] AND Inst[3]`) → `ID/EX1.HWINT → EX2/MEM.HWINT` selects `PC` vs `PC+1` in MEM |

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
| `Jump or Call` (`JUMP or CALL`) | `AND[w-48]` (`AJkUFUV-pGmjdCgnBkmP-229`) | `IsCTL AND op4 AND (F2 AND F1)` (`JMP`, `CALL`, `INT`, `HWINT`) | Early unconditional redirect directly out of `CU` (old separate `JMP`/`CALL` OR gate removed; gated by `NOT F2_invalid AND NOT Stall_ID` in `AND[w-48]` via `AJkUFUV-pGmjdCgnBkmP-88`) |
| `Read A` | `HAZERD DETECTION UNIT` (`AJkUFUV-pGmjdCgnBkmP-51`) | `(IsALU AND NOT (F2 AND F1 AND F0)) OR (IsMEM AND op4)` | Qualifies Load-Use `A` match (`ADD/SUB/CMP/INC/SHL/AND/NOT/SHR`, `LDD`/`STD` base) |
| `Read B` | `HAZERD DETECTION UNIT` (`AJkUFUV-pGmjdCgnBkmP-51`) | `(IsALU AND NOT op4 AND ((NOT F1 AND NOT (F2 AND F0)) OR (F1 AND F0))) OR (IsMEM AND F0) OR OutOp` | Qualifies Load-Use `B` match (`ADD/SUB/CMP/AND/MOV/SWAP/MOVS`, `PUSH/STD`, `OUT`) |

---

## 4. Outputs — Pipeline Control Signals (Confirmed)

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
| `MemRead` | MEM (`MUX[-126]`) | `(IsMEM AND NOT F0) OR (IsCTL AND NOT op4 AND NOT F0)` | **Confirmed:** `POP`, `LDD`, `RET`, `RTI` (via `EX2/MEM.M` when `MemoryOP = 1`) |
| `MemWrite` | MEM (`MUX[-122]`) | `(IsMEM OR IsCTL) AND F0` | **Confirmed:** `PUSH`, `STD`, `CALL`, `INT`, `HWINT` (via `EX2/MEM.M` when `MemoryOP = 1`) |
| `MemoryOP` | MEM (`MUX[Db-3]`, `MUX[-122]`, `MUX[-126]`, `F2_invalid`) | `MemRead OR MemWrite` | **Confirmed:** Structural hazard & fetch/data MUX select (`EX2/MEM.M` → `MEM/WB.MemOP`) |
| `StackOp` | MEM (`SP` `FW9-14`, `MUX[nq-5]`) | `(IsMEM AND NOT op4) OR (IsCTL AND (NOT op4 OR F0))` | **Confirmed:** Selects `SP_addr` on `MUX[nq-5]` & enables `SP` update via `MUX[FW9-14]` (`FUNC[0]=0`: pre-inc `SP_addr=SP+1, SP_next=SP+1`; `FUNC[0]=1`: post-dec `SP_addr=SP, SP_next=SP-1`; `RST: SP<=4095`) |
| `CALL` | MEM (`MUX[wZ-61]`) | `IsCTL AND op4 AND F0 AND NOT INT` | **Confirmed:** Carried in `M` (`AJkUFUV-pGmjdCgnBkmP-204` → `wZ-122`); selects `PC+2` on `StoreData` `MUX[wZ-61]` |
| `Interrupt` / `PushFlags` | MEM (`MUX[wZ-61]`) | `INT` | **Confirmed:** Carried in `M` (`AJkUFUV-pGmjdCgnBkmP-204` → `wZ-122`); with `EX2/MEM.HWINT`, selects `{CCR[2:0], PC+1}` (`SWINT`) or `{CCR[2:0], PC}` (`HWINT`) with `[31:29] = {C, N, Z}` |
| `RET` / `RTI` | `HAZERD DETECTION UNIT` (`RET/RTI_in_pipe`), MEM/WB (`PC` & `CCR`) | `RET_RTI = IsCTL AND NOT op4 AND NOT F0` *(no separate `RTI` CU output)* | **Confirmed:** `RET_RTI` feeds `HAZERD DETECTION UNIT` (`RET/RTI_in_pipe` only; external `RET/RTI OR` & `INT UNIT` wire removed) & `MEM/WB.RET/RTI`; `RTI = EX1/EX2.RET/RTI AND FUNC[1]` (`AJkUFUV-122`) → `EX2/MEM.WB` → `MEM/WB.WB` (`RTI` restores `CCR[2:0]` from `Mem.ReadData[31:29]` while 12-bit `PC` slices `Mem.ReadData[11:0]` directly) |
| `MemToReg` | WB (`MUX[b-14]`) | `IsMEM AND NOT F0` | **Confirmed:** Selects `Mem.ReadData` (`EDb-9`) over `MEM/WB.CalculatedValue` (`EDb-16`) on `POP`/`LDD` (`0` = ALU/`IN` result; also Load-Use flag) |
| `RegWrite` | WB (`RegFile`, `FORWARDING`) | `(IsALU AND NOT (IsALU AND NOT op1 AND op0)) OR InOp OR (IsMEM AND NOT F0)` | **Confirmed:** Writes `RegFile` on `falling_edge(clk)` for ALU (except `CMP`), `IN`, `POP`, `LDD`; `MEM/WB.RegWrite` (`Bp7a-306`) also feeds `FORWARDING UNIT` |

> **VHDL Implementation Note (`src/`):** While [Diagram.drawio.xml](design/Diagram.drawio.xml) stays unchanged as the logical schematic, VHDL collapses `ALUSrc` (`MUX[Z-36]`) + `InOp` (`MUX[AJkUFUV-109]`) into one 3-way EX1 Port B priority MUX (`IN.PORT` > `imm32` > `FwdB`), shares one 12-bit `PC + {2|1|0}` adder before a 2-to-1 `StoreData` `MUX[wZ-61]` driven by `CALL OR INT` (zero-extending unsigned `PC`), and trims `EX1/EX2` address/target paths to `[11:0]` (`-200` FFs total).
