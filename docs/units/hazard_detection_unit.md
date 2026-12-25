# Hazard Detection Unit Documentation (Living Spec)

> **Unit:** Hazard Detection Unit  
> **Source of truth:** [Diagram.drawio.xml](../master/design/Diagram.drawio.xml) + [architecture.md](../master/architecture.md)  
> **Status:** **Confirmed** across all stages (all `RST` terms denote **`RST_eff`** from `RST_FSM`).

---

## 1. Inputs

| Input Signal | Source | Status | Role |
|---|---|---|---|
| `F2_invalid` | `F2 Invalid` OR | **Confirmed** | `MEM/WB.MemOP OR F2_Flush`; indicates current `Mem.ReadData` in `F2` is NOT a valid instruction |
| `W8_IMM32` | Control Unit (`CU`) | **Confirmed** | `op4 AND F2_invalid`; 2-word / `INT` / `HWINT` instruction in `IF/ID` waiting for Word 2 or `M[vector]` |
| `IS_SWP?` | Control Unit (`CU`) | **Confirmed** | `SWAP` in `IF/ID` needing 1-cycle `PC_F2` re-fetch while `MOVS` enters `IF/ID` |
| `ConditionalJump` | EX2 Branch Resolution | **Confirmed** | Taken conditional branch (`JZ`/`JN`/`JC`) resolved in EX2 |
| `JUMP/CALL` | Jump/Branch Redirect OR | **Confirmed** | `ConditionalJump OR UnConditionalJump/Call` (used inside `Redirect_Active`) |
| `RST` (`RST_eff`) | `RST_FSM` (`RST_eff` trunk) | **Confirmed** | Effective master reset `RST_eff` (`Wait_M0`/`Load_PC` = `1`, `RUN` = `0`) |
| `HLT_halted` | `HLT FSM` | **Confirmed** | Asserted when `HLT` enters Decode un-flushed (`IS_HLT? & ~ConditionalJump & ~MEM/WB.RET`); forces `NOP` into `ID/EX1` while older instructions drain |
| `MEM/WB.RET` | `MEM/WB` | **Confirmed** | `RET`/`RTI` in WB (`Redirect_Active` loads `PC` from `Mem.ReadData` and flushes `F2`) |
| `RET/RTI_in_pipe` | `CU`, `ID/EX1`, `EX1/EX2`, `EX2/MEM` | **Confirmed (HDU-Only)** | `CU.RET_RTI OR ID/EX1.RET/RTI OR EX1/EX2.RET/RTI OR EX2/MEM.RET/RTI`; feeds **only** the Hazard Detection Unit to squash post-`RET`/`RTI` fetches at the IF/ID Flush MUX |
| `MEM/WB.MemoryOP` | `MEM/WB.MemOP` | **Confirmed** | Feeds the `F2 Invalid` OR |
| `IF/ID.A`, `IF/ID.B` | `IF/ID` | **Confirmed** | 3-bit source register fields for Load-Use comparison |
| `Read A`, `Read B` | Control Unit (`CU`) | **Confirmed** | Qualifiers from `CU` so unused `000` fields never false-stall on `R0` loads |
| `ID/EX1.MemToReg`, `ID/EX1.D` | `ID/EX1` | **Confirmed** | Load-Use check for `LDD`/`POP` in EX1 |
| `EX1/EX2.MemToReg`, `EX1/EX2.D` | `EX1/EX2` | **Confirmed** | Load-Use check for `LDD`/`POP` in EX2 (address calc stage) |
| `EX2/MEM.MemToReg`, `EX2/MEM.D` | `EX2/MEM` | **Confirmed** | Load-Use check for `LDD`/`POP` in MEM (synchronous `Mem` read appears at `MEM/WB`) |

---

## 2. Internal Signals & Exact Boolean Equations (Fetch & Load-Use Confirmed)

| Signal | Equation | Meaning |
|---|---|---|
| `LoadUse_Match_A` | `ReadA AND ((ID/EX1.MemToReg AND ID/EX1.D = IF/ID.A) OR (EX1/EX2.MemToReg AND EX1/EX2.D = IF/ID.A) OR (EX2/MEM.MemToReg AND EX2/MEM.D = IF/ID.A))` | True when `IF/ID` reads `A` from an in-flight `LDD`/`POP` whose `Mem.ReadData` has not reached `MEM/WB` |
| `LoadUse_Match_B` | `ReadB AND ((ID/EX1.MemToReg AND ID/EX1.D = IF/ID.B) OR (EX1/EX2.MemToReg AND EX1/EX2.D = IF/ID.B) OR (EX2/MEM.MemToReg AND EX2/MEM.D = IF/ID.B))` | True when `IF/ID` reads `B` from an in-flight `LDD`/`POP` whose `Mem.ReadData` has not reached `MEM/WB` |
| `LoadUse_Stall` | `LoadUse_Match_A OR LoadUse_Match_B` | Holds `IF/ID` until `LDD`/`POP` reaches `MEM/WB` (WB MemToReg MUX forwarding) |
| `Stall_ID` | `W8_IMM32 OR LoadUse_Stall` | Holds `IF/ID`, gates `Jump or Call` (`Not Stall_ID`), and injects `NOP` into `ID/EX1` |
| `Redirect_Active` | `RST OR MEM/WB.RET OR ConditionalJump OR UnConditionalJump/Call` | Any event loading a non-sequential target into `PC` |
| `Refetch` | `(Stall_ID OR IS_SWP?) AND NOT F2_invalid` | `F2` held a valid instruction that `IF/ID` could not take, so `PC` must reload `PC_F2` |
| `RET/RTI_in_pipe` | `CU.RET_RTI OR ID/EX1.RET/RTI OR EX1/EX2.RET/RTI OR EX2/MEM.RET/RTI` | Consolidated OR inside the Hazard Detection Unit; feeds **only** `Flush_IF_ID` |

---

## 3. Outputs & Priority Rules

| Output Signal | Target | Equation | Notes |
|---|---|---|---|
| `Not Stall_ID` | IF/ID Enable Gate → `IF/ID.EN` | `NOT Stall_ID` | Combined as `IF/ID_EN = HLT_EN AND NOT Stall_ID`. Note: `IS_SWP?` must NOT stall `IF/ID` so `MOVS` can enter `IF/ID` |
| `Not PC_F2 Enable` | PC Re-fetch MUX | `(Stall_ID OR IS_SWP?) AND NOT F2_invalid` | Selects `PC_F2` instead of `PC+1` into Jump/PC MUX chain |
| `PC_F2 Enable` | `PC_F2.EN` | `NOT ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)` | Holds `PC_F2` across multi-cycle stalls |
| `F2_flush_D` | `f2 Flush FF` & PC Enable Gate | `Redirect_Active OR ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)` | Sets `F2_flush` for 1 cycle and overrides `NOT MemoryOP` on `PC_EN` |
| `Flush_IF_ID` | IF/ID Flush MUX | `(F2_invalid AND NOT IS_SWP?) OR ConditionalJump OR RET/RTI_in_pipe OR MEM/WB.RET OR RST` | Flushes `IF/ID` input to `NOP` (and zeroes `IF/ID.Inst[4:3]` before Decode `HWINT` & `F2_Inst[5:3]`); `NOT IS_SWP?` preserves `MOVS`, and `RET/RTI_in_pipe` isolates `INT UNIT` without a separate `INT UNIT` wire |
| `Flush_ID_EX1` | ID/EX1 Flush MUX | `Stall_ID OR ConditionalJump OR HLT_halted OR RST` | Injects `NOP` bubble into `ID/EX1` |
| `Flush_EX1_EX2` | EX1/EX2 Flush MUX | `ConditionalJump OR RST` | Flushes EX1 instruction on taken EX2 branch |
| `Flush_EX2_MEM` | EX2/MEM Flush MUX | `RST` | Only `RST` flushes MEM (`RET/RTI_in_pipe` prevents post-`RET` instructions from ever entering EX1) |
| `Flush_MEM_WB` | MEM/WB Flush MUX | `RST` | Only `RST` flushes WB (older instructions ahead of redirects must complete) |
