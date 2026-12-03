# Hazard Detection Unit Documentation (Living Spec)

> **Diagram Block:** `HAZERD DETECTION UNIT` (`lMy2ZUsteP7GXWfD9EDb-100`)  
> **Source of truth:** [Diagram-updated.drawio.xml](design/Diagram-updated.drawio.xml) + [diagram_documentation.md](diagram_documentation.md)  
> **Status:** Fetch/F1/F2 stall, re-fetch, and redirect priorities **confirmed**; Load-Use, `RET`/`RTI`, `HLT`, and `INT` flush conditions marked `[Pending Review]`.

---

## 1. Inputs

| Input Signal | Source | Status | Role |
|---|---|---|---|
| `F2_invalid` | `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-9`, `yZw-29`) | **Confirmed** | `MEM/WB.MemOP OR F2_Flush`; indicates current `Mem.ReadData` in `F2` is NOT a valid instruction |
| `W8_IMM32` | `CU` (`Zw-149`) | **Confirmed** | `(op4 & ~INT) AND F2_invalid`; 2-word instruction in `IF/ID` waiting for Word 2 |
| `IS_SWP?` | `CU` (`Zw-138`) | **Confirmed** | `SWAP` in `IF/ID` needing 1-cycle `PC_F2` re-fetch while `MOVS` enters `IF/ID` |
| `ConditionalJump` | EX2 `JUNC(v-43)` (`Zw-133`) | **Confirmed** | Taken conditional branch (`JZ`/`JN`/`JC`) resolved in EX2 |
| `JUMP/CALL` (`OR[v-35]`) | `OR[v-35]` (`Zw-128`, `Zw-131`) | **Confirmed** | `ConditionalJump OR UnConditionalJump/Call` (used inside `Redirect_Active`) |
| `RST` | `JUNC(-121)` (`Zw-124`) | **Confirmed** | Master reset |
| `MEM/WB.RET` | `MEM/WB` (`wZ-152`) | `[Pending Review]` | `RET`/`RTI` ready to load `PC` from `Mem.ReadData` |
| `MEM/WB.MemoryOP` | `MEM/WB.MemOP` (`fv-231`) | **Confirmed** | Moved to `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-9`) |
| `IF/ID` fields (`A`, `B`) & `ID/EX1` Load-Use (`MemToReg`, `D`) | `IF/ID`, `ID/EX1` | **`[Pending Decode Review]`** | Needed for Load-Use hazard detection (`Stall_ID`) — not yet wired in diagram |

---

## 2. Internal Signals & Exact Boolean Equations (Fetch / Front-End Confirmed)

| Signal | Equation | Meaning |
|---|---|---|
| `LoadUse_Stall` | `[Pending Decode Review]` | Will assert when `ID/EX1` is `LDD`/`POP` (`MemToReg = 1`) and `IF/ID` reads `ID/EX1.D` |
| `Stall_ID` | `W8_IMM32 OR LoadUse_Stall` *(+ any pending `RET`/`INT` hold)* | Holds `IF/ID` and injects `NOP` into `ID/EX1` |
| `Redirect_Active` | `RST OR MEM/WB.RET OR ConditionalJump OR UnConditionalJump/Call` | Any event loading a non-sequential target into `PC` (`gvyOLyOixpWHGuaWryZw-42`) |
| `Refetch` | `(Stall_ID OR IS_SWP?) AND NOT F2_invalid` | `F2` held a valid instruction that `IF/ID` could not take, so `PC` must reload `PC_F2` |

---

## 3. Outputs & Priority Rules

| Output Signal | Target | Equation | Notes |
|---|---|---|---|
| `Not Stall_ID` | `AND[-143]` → `IF/ID.EN` (`ETA-14`) | `NOT Stall_ID` | Combined as `IF/ID_EN = HLT_EN AND NOT Stall_ID`. Note: `IS_SWP?` must NOT stall `IF/ID` so `MOVS` can enter `IF/ID` |
| `Not PC_F2 Enable` | `MUX[TA-5]` (`yZw-85`) | `(Stall_ID OR IS_SWP?) AND NOT F2_invalid` | Selects `PC_F2` instead of `PC+1` into Jump/PC MUX chain |
| `PC_F2 Enable` | `PC_F2.EN` (`yZw-31`) | `NOT ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)` | Holds `PC_F2` across multi-cycle stalls |
| `F2_flush_D` | `f2 Flush FF` & `OR[A-11]` (`Zw-116`, `Zw-111`, `Zw-115`) | `Redirect_Active OR ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)` | Sets `F2_flush` for 1 cycle and overrides `NOT MemoryOP` on `PC_EN` |
| `Flush_IF_ID` | `Mux[Z-82]` (`fv-318`) | `F2_invalid OR ConditionalJump OR RST` *(+ `MEM/WB.RET` `[Pending Review]`)* | Flushes `IF/ID` input to `NOP` |
| `Flush_ID_EX1` | `MUX[mi-3]` (`2mi-21`) | `Stall_ID OR ConditionalJump OR RST` *(+ `RET`/`INT` `[Pending Review]`)* | Injects `NOP` bubble into `ID/EX1` |
| `Flush_EX1_EX2` | `MUX[qz-3]` (`bqz-15`) | `ConditionalJump OR RST` *(+ `RET`? `[Pending EX2/MEM Review]`)* | Flushes EX1 instruction on taken EX2 branch |
| `Flush_EX2_MEM` | `MUX[-196]` (`wZ-201`) | `RST` *(verify if only `RST` — `[Pending EX2/MEM Review]`)* | Younger instructions should never flush older instructions in MEM |
| `Flush_MEM_WB` | `MUX[-205]` (`wZ-210`) | `RST` *(verify if only `RST` — `[Pending WB Review]`)* | Younger instructions should never flush older instructions in WB |
