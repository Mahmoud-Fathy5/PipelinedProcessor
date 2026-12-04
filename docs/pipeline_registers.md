# Pipeline Registers Documentation (Living Spec)

> **Source of truth:** [Diagram-updated.drawio.xml](design/Diagram-updated.drawio.xml) · [diagram_documentation.md](diagram_documentation.md) · [control_unit.md](control_unit.md) · [hazard_detection_unit.md](hazard_detection_unit.md)  
> **Status:** **Confirmed** across all stages (`RST_FSM` `AJkUFUV-pGmjdCgnBkmP-222` drives **`RST_eff`** onto all reset/flush controls; in VHDL, external `rst = '0'` maps to active-high `reset = '1'`).

---

## Summary Table

| Register | Between | Enable | Async/Sync Reset (`RST_eff`) | Sync Flush / Bubble |
|---|---|---|---|---|
| `PC` | Fetch (`F1`) | `PC_EN = HLT_PC_EN AND (NOT MemoryOP OR Redirect_Active OR Refetch)` | Sync load `M[0]` via `MUX[wZ-274]` under `RST_eff = 1` (no async clear) | — |
| `PC_F2` + `f2 Flush FF` | `F1` → `F2` | `PC_F2 Enable = NOT ((Stall_ID OR IS_SWP?) AND NOT F2_invalid)` | `PC_F2 <= 0`; `f2 Flush FF <= 1` (`RST_eff` preset) | `f2 Flush FF.D = Redirect_Active OR Refetch` |
| `IF/ID` | `F2` → `Decode` | `IF/ID_EN = HLT_EN AND NOT Stall_ID` | Clears to `0` (`NOP`) on `RST_eff` | `Mux[Z-82]` (`Flush_IF_ID`) before input; `Flush` port on `RST_eff` |
| `ID/EX1` | `Decode` → `EX1` | Always `1` | Clears controls to `0` (`NOP`) on `RST_eff` | `MUX[mi-3]` zeroes `WB`, `M`, `EX2`, `EX1` on `Flush_ID_EX1` |
| `EX1/EX2` | `EX1` → `EX2` | Always `1` | Clears controls to `0` (`NOP`) on `RST_eff` | `MUX[qz-3]` zeroes `WB`, `M`, `EX2` on `Flush_EX1_EX2` |
| `EX2/MEM` | `EX2` → `MEM` | Always `1` | Clears controls to `0` (`NOP`) on `RST_eff` | `MUX[-196]` zeroes `WB`, `M` on `RST_eff` only |
| `MEM/WB` | `MEM` → `WB` | Always `1` | Clears controls to `0` (`NOP`) on `RST_eff` | `MUX[-205]` zeroes `WB` on `RST_eff` only (`MemOP`/`RET` cleared on `RST_eff`) |
| `SP` / `CCR REG` | `MEM` / `EX1`–`EX2` | `StackOp` (`SP`); `Z_EN/N_EN/C_EN` (`CCR`) | `SP <= 4095` (`0xFFF`); `CCR <= "000"` on `RST_eff` | — |

---

## 1. `PC_F2` & `f2 Flush FF` (`F1` → `F2`)

| Field | Diagram Cell | Width | Source | Destination | Reset (`RST`) |
|---|---|---:|---|---|---|
| `PC_F2` | `pxEL5e6bgHbEdCMaS-wZ-352` | 32 (12 used) | `PC` (`JUNC(i-16)`) | `MUX[TA-5]` (re-fetch), `IF/ID.PC` | `0` (`RST_eff`) |
| `F2_Flush` | `gvyOLyOixpWHGuaWryZw-4` | 1 | `Redirect_Active OR Refetch` | `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-9`) | **`1`** (`RST_eff` preset) |

- **Note:** `Mem.ReadData` (`y7s1uTAKwU-upL5AMMcX-8`) acts as the synchronous 32-bit F2 instruction/data output register inside the M10K RAM block (`VHDL_STYLE_GUIDE.md`).

---

## 2. `IF/ID` (`F2` → `Decode`)

| Field | Diagram Cell | Width | Source | Destination |
|---|---|---:|---|---|
| `Instruction[31:0]` | `qv__veDKTfGp8dJQvZ_T-1` | 32 | `Mux[Z-82]` via `JUNC(-370)` | `CU` (`[31:27]`, `[3]`, `[2:0]`), `RegFile` (`A[26:24]`, `B[23:21]`), `ID/EX1` (`D[20:18]`, `A`, `B`, `Func[2:0]`), `INT UNIT` (`[5:3]`), `MOVS` builder (`[23:18]`), `HAZERD DETECTION UNIT` (`A`, `B`) |
| `PC` | `pxEL5e6bgHbEdCMaS-wZ-48` | 32 (12 used) | `PC_F2` (`SDd_2b52jzO62SN0eETA-12`) | `ID/EX1.PC` |
| `HWINT` | `pxEL5e6bgHbEdCMaS-wZ-411` | 1 | `INT UNIT.IS_HWINT?` (`wZ-413`) | `HWINT OR` (`wZ-441`), `ID/EX1.HWINT` *(equals `Instruction[4]` when `INT=1`)* |

- **Enable:** `IF/ID_EN = HLT_EN AND NOT Stall_ID` (`AND[gvyOLyOixpWHGuaWryZw-143]`).

---

## 3. `ID/EX1` (`Decode` → `EX1`)

### Data & Metadata Fields

| Field | Diagram Cell | Width | Source | Destination |
|---|---|---:|---|---|
| `ReadData1` | `z4J_QuQJXCrvvxr64mZC-4` | 32 | `RegFile.ReadData1` (`tlKoy0qyreUzejnlKcIb-4`) | Forwarding `MUX[-240]` |
| `ReadData2` | `z4J_QuQJXCrvvxr64mZC-4` | 32 | `RegFile.ReadData2` (`tlKoy0qyreUzejnlKcIb-6`) | Forwarding `MUX[-245]` |
| `imm32` | `VNrsAMxOl6jllkxuxzvn-1` | 32 | `DEMUX[b-35]` (`JUNC(l0-4)`, `KcIb-1`) | `ALUSrc` `MUX[Z-36]`, `EX1/EX2.imm32` |
| `PC` | `z4J_QuQJXCrvvxr64mZC-4` | 32 (12 used) | `IF/ID.PC` (`wZ-50`) | `EX1/EX2.PC` |
| `A` | `z4J_QuQJXCrvvxr64mZC-4` | 3 | `IF/ID.Inst[26:24]` (`Yym-24`) | `FORWARDING UNIT.A` (`Yym-31`) |
| `B` | `z4J_QuQJXCrvvxr64mZC-4` | 3 | `IF/ID.Inst[23:21]` (`Yym-27`) | `FORWARDING UNIT.B` (`Yym-33`) |
| `WriteAddress` (`D`) | `z4J_QuQJXCrvvxr64mZC-4` | 3 | `IF/ID.Inst[20:18]` (`OOd-14`) | `HAZERD DETECTION UNIT`, `EX1/EX2.WriteAddress` |
| `Func[2:0]` | `z4J_QuQJXCrvvxr64mZC-4` | 3 | `IF/ID.Inst[2:0]` (`EDb-77`) | `ALU` (`EDb-75`), `EX1/EX2.Func[2:0]` |
| `HWINT` | `pxEL5e6bgHbEdCMaS-wZ-416` | 1 | `IF/ID.HWINT` (`wZ-414`) | `HWINT OR` (`wZ-449`), `EX1/EX2.HWINT` |

### Control Groups (Flushed to `0` by `MUX[mi-3]` on `Flush_ID_EX1`)

| Group | Diagram Cell | Signals | Status |
|---|---|---|---|
| `EX1` | `lMy2ZUsteP7GXWfD9EDb-49` | `ALUSrc` (1), `InOP` (1), `OutOp` (1), `MOVS` (1), `FlagWrite` (1), `CarryWrite` (1), `SETC` (1) | **Confirmed** |
| `EX2` | `lMy2ZUsteP7GXWfD9EDb-48` | `CondJump` (1) | **Confirmed** |
| `M` | `lMy2ZUsteP7GXWfD9EDb-47` | `MemRead` (1), `MemWrite` (1), `MemoryOP` (1), `StackOp` (1), `RET/RTI` (1), `CALL` (1), `INT` (1) (7 bits) | **Confirmed** |
| `WB` | `lMy2ZUsteP7GXWfD9EDb-46` | `RegWrite` (1), `MemToReg` (1) | **Confirmed** |

---

## 4. `EX1/EX2` (`EX1` → `EX2`)

### Data & Metadata Fields

| Field | Diagram Cell | Width | Source | Destination |
|---|---|---:|---|---|
| `CalculatedValue` | `4NL-17fKrg2pSqvsIYHU-2` | 32 | `ALU` (`-wZ-13`) | `FORWARDING UNIT` (`MUX[-240]`/`-245` via `JUNC(-259)`), `EX2/MEM.CalculatedValue` |
| `ReadData1(Forwarded)` | `4NL-17fKrg2pSqvsIYHU-2` | 32 | `MUX[-240]` (`EDb-85`) | EX2 `ADDER` base (`EDb-86`) |
| `ReadData2(Forwarded)` | `4NL-17fKrg2pSqvsIYHU-2` | 32 | `MUX[-245]` (`2mi-25`) | `EX2/MEM.ReadData2(Forwarded)` (`StoreData`) |
| `Immediate-Offset` (`imm32`) | `4NL-17fKrg2pSqvsIYHU-2` | 32 | `ID/EX1.imm32` (`Xl0-16`) | EX2 `ADDER` (`Lfv-84`), `MUX[l0-2]` (`Conditional Immediate`) |
| `PC` | `4NL-17fKrg2pSqvsIYHU-2` | 32 (12 used) | `ID/EX1.PC` (`-wZ-53`) | `EX2/MEM.PC` |
| `WriteAddress` (`D`) | `4NL-17fKrg2pSqvsIYHU-2` | 3 | `ID/EX1.WriteAddress` (`OOd-22`) | `FORWARDING UNIT`, `HAZERD DETECTION UNIT`, `EX2/MEM.WriteAddress` |
| `Func[2:0]` | `4NL-17fKrg2pSqvsIYHU-2` | 3 | `ID/EX1.Func[2:0]` (`Yym-10`) | `FUNC[2:1]` → EX2 `MUX[v-40]` & `CCR REG` clear; `FUNC[1]` → `AND[AJkUFUV-pGmjdCgnBkmP-122]` (`EX1/EX2 RTI`); `FUNC[0]` → `EX2/MEM.FUNC[0]` (`Yym-22`) |
| `HWINT` | `pxEL5e6bgHbEdCMaS-wZ-419` | 1 | `ID/EX1.HWINT` (`wZ-418`) | `HWINT OR` (`wZ-455`), `EX2/MEM.HWINT` |

*(Note: `CCR` is **not** latched inside `EX1/EX2`; `CCR REG` (`pxEL5e6bgHbEdCMaS-wZ-473`) drives `JUNC(-106)` directly via `Bp7aH2Xenu6jLRE5qLfv-93`, feeding EX2 `MUX[v-40]` and `EX2/MEM.CCR`.)*

### Control Groups (Flushed to `0` by `MUX[qz-3]` on `Flush_EX1_EX2`)

| Group | Diagram Cell | Signals | Status |
|---|---|---|---|
| `EX2` | `lMy2ZUsteP7GXWfD9EDb-52` | `CondJump` (1) | **Confirmed:** Feeds `AJkUFUV-pGmjdCgnBkmP-166` (`AND` with `MUX[v-40]`) |
| `M` | `lMy2ZUsteP7GXWfD9EDb-51` | `MemRead` (1), `MemWrite` (1), `MemoryOP` (1), `StackOp` (1), `RET/RTI` (1), `CALL` (1), `INT` (1) (7 bits) | **Confirmed:** `RET/RTI` feeds `AJkUFUV-pGmjdCgnBkmP-122` (`AND FUNC[1]`) |
| `WB` | `lMy2ZUsteP7GXWfD9EDb-50` | `RegWrite` (1), `MemToReg` (1) | Feeds `FORWARDING UNIT` & `HAZERD DETECTION UNIT`; **`EX1/EX2.RTI`** (`AJkUFUV-pGmjdCgnBkmP-131`) joins `WB` bus into `MUX[-196]` |

---

## 5. `EX2/MEM` (`EX2` → `MEM`)

### Data & Metadata Fields

| Field | Diagram Cell | Width | Source | Destination |
|---|---|---:|---|---|
| `CalculatedValue` | `4NL-17fKrg2pSqvsIYHU-5` | 32 | `EX1/EX2.CalculatedValue` (`ZOOd-4`) | `FORWARDING UNIT` (`JUNC(-263)`), `MEM/WB.CalculatedValue` |
| `CalculatedAddress` | `4NL-17fKrg2pSqvsIYHU-5` | 32 (12 used) | EX2 `ADDER` (`ZOOd-5`) | `MUX[nq-5]` (`_z2ynw5i84YSIfWhdnnq-3`) |
| `ReadData2(Forwarded)` | `4NL-17fKrg2pSqvsIYHU-5` | 32 | `EX1/EX2.ReadData2(Forwarded)` (`2mi-27`) | `StoreData` `MUX[Z-61]` (`-wZ-68`) |
| `PC` | `4NL-17fKrg2pSqvsIYHU-5` | 32 (12 used) | `EX1/EX2.PC` (`-wZ-56`) | `+1` (`-wZ-70`), `+2` (`-wZ-381`), `JUNC(-499)` (`HWINT` PC, `[31:12]=0`) |
| `CCR` | `4NL-17fKrg2pSqvsIYHU-5` | 3 | Direct `CCR REG` via `JUNC(-111)` (`Bp7aH2Xenu6jLRE5qLfv-98`) | `JUNC(-499)` (`CCR TO PC[31:29]` `{C, N, Z}`) |
| `WriteAddress` (`D`) | `4NL-17fKrg2pSqvsIYHU-5` | 3 | `EX1/EX2.WriteAddress` (`OOd-27`) | `FORWARDING UNIT`, `HAZERD DETECTION UNIT`, `MEM/WB.WriteAddress` |
| `FUNC[0]` | `4NL-17fKrg2pSqvsIYHU-5` | 1 | `EX1/EX2.FUNC[0]` (`Yym-22`) | `SP` (`4Yym-4`) & `SP unit` (`FW9-15`, `AJkUFUV-180`: `SP+1` vs `SP-1` update & `SP+1` vs `SP` address; `RST <= 4095`) |
| `HWINT` | `pxEL5e6bgHbEdCMaS-wZ-422` | 1 | `EX1/EX2.HWINT` (`wZ-421`) | `HWINT OR` (`wZ-470`), `INT UNIT` (`wZ-427` → `REST`), `MUX[wZ-61]` (`wZ-122`) |

### Control Groups (Flushed to `0` by `MUX[-196]` on `RST`)

| Group | Diagram Cell | Signals | Status |
|---|---|---|---|
| `M` | `lMy2ZUsteP7GXWfD9EDb-64` | `MemRead` (1), `MemWrite` (1), `MemoryOP` (1), `StackOp` (1), `RET/RTI` (1), **`CALL` (1), `INT` (1)** (7 bits) | `MemoryOP` drives `PC_EN` (`AND[w-91]`) & Mem MUXes; `CALL`/`INT` tapped at `JUNC(AJkUFUV-204)` → `MUX[wZ-61]` (`wZ-122`); `wZ-138` → `wZ-142` (`MEM/WB`) |
| `WB` | `lMy2ZUsteP7GXWfD9EDb-53` | `RegWrite` (1), `MemToReg` (1), **`RTI` (1)** | `RegWrite` & `MemToReg` feed `FORWARDING UNIT` & `HAZERD DETECTION UNIT`; `RTI` from `EX1/EX2` (`-131`) |

---

## 6. `MEM/WB` (`MEM` → `WB`)

### Data & Metadata Fields

| Field | Diagram Cell | Width | Source | Destination |
|---|---|---:|---|---|
| `CalculatedValue` | `4NL-17fKrg2pSqvsIYHU-8` | 32 | `EX2/MEM.CalculatedValue` (`ZOOd-9`) | `MemoryToReg` `MUX[b-14]` (`EDb-16`) |
| `WriteAddress` (`D`) | `4NL-17fKrg2pSqvsIYHU-8` | 3 | `EX2/MEM.WriteAddress` (`OOd-29`) | `RegFile.WriteReg` (`EDb-30`), `FORWARDING UNIT` (`fv-291`) |

- **Enable & Phase-1 Justification (`Enable = '1'` permanently):** M10K `Mem` (`y7s1uTAKwU-upL5AMMcX-8`) updates `ReadData` synchronously on `rising_edge(clk)` without a register enable or flush control. Keeping `MEM/WB.Enable = '1'` permanently aligns `Mem.ReadData` in lockstep with `MEM/WB.WB` (`RegWrite`, `MemToReg`, `RTI`), `MEM/WB.WriteAddress`, and `MEM/WB.RET/RTI`, saving a 32-bit data register (~32 FFs) and keeping Load-Use stalls at 3 cycles. (By contrast, the front end keeps 2-stage Fetch `F1 + F2 → IF/ID` because `IF/ID` must freeze on `Stall_ID`/`HLT` and isolate Decode from `EX2/MEM.MemoryOP` structural overwrites, which M10K `dataout` cannot hold.)
- **RegFile Lockstep (`falling_edge(clk)`):** `RegFile` (`vz9jb92U3HGyZV1t29Dn-2`) writes `MUX[b-14]` on `falling_edge(clk)` (1st half-cycle) and reads combinationally (2nd half-cycle) before the next `rising_edge(clk)` into `ID/EX1`, resolving the 4-instruction WB-to-ID gap cleanly without forwarding/bypass MUX overhead.

### Control Fields (Flushed to `0` by `MUX[-205]` / `RST`)

| Field | Diagram Cell | Signals | Destination |
|---|---|---|---|
| `WB` | `lMy2ZUsteP7GXWfD9EDb-65` | `RegWrite` (1), `MemToReg` (1), **`RTI` (1)** | `RegWrite` → `RegFile` & `FORWARDING UNIT`; `MemToReg` → `MUX[b-14]`; `RTI` → `MUX[-477]` (`wZ-489`) & `CCR REG` |
| `MemOP` | `pxEL5e6bgHbEdCMaS-wZ-128` | `MemoryOP` (1) | `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-9`) |
| `RET/RTI` | `pxEL5e6bgHbEdCMaS-wZ-129` | `RET_RTI` (1) | `MUX[-100]` (`wZ-130`), `HAZERD DETECTION UNIT` (`wZ-152`), `HLT FSM` (`-40`) |
