# `INT UNIT` Documentation

> **Diagram Blocks:** `INT UNIT` (`pxEL5e6bgHbEdCMaS-wZ-316`), `HWINT PENDING FF` (`pxEL5e6bgHbEdCMaS-wZ-396`), `HWINT OR` (`pxEL5e6bgHbEdCMaS-wZ-432`)  
> **Source of truth:** [Diagram.drawio.xml](design/Diagram.drawio.xml) · [instructions.md](instructions.md#L97-L112) · [diagram_documentation.md](diagram_documentation.md#L50-L75)

---

## 1. Core Idea ("INT-as-CALL")

`INT 0` (`0xE000000F`), `INT 1` (`0xE000002F`), and `HWINT` (`0xE000001F`) share the `CALL` opcode (`11100`) and `FUNC` (`111`), with `INT = Inst[3] = 1`.

Instead of reading a second instruction word from `M[PC + 1]`, `INT UNIT` redirects `F1` (`Mem.Address` via `MUX[-359]`) to vector address `1`, `2`, or `3` while the interrupt word is in `F2`. One clock cycle later—when the interrupt word is in `IF/ID`—`Mem.ReadData` outputs `M[vector]` in the exact F2 slot where `CALL` expects Word 2, allowing `INT`/`HWINT` to reuse `DEMUX[b-35]` → `UnConditional Immediate` → `Jump or Call` in Decode and push the return address + `CCR` in MEM.

---

## 2. Interfaces (`Diagram.drawio.xml`)

### Inputs

| Signal | Source | Edge / Cell ID | Meaning |
|---|---|---|---|
| `Instruction[5:3]` (`F2_Inst[5:3]`) | `JUNC(-370)` (after `Mux[Z-82]`, before `IF/ID`) | `pxEL5e6bgHbEdCMaS-wZ-354` | `{IDX, HW, INT}` bits of the word entering `IF/ID` |
| `IF/ID Instruction[5:3]` | `IF/ID` bus (`SDd_2b52jzO62SN0eETA-20`) | `qfSZg633nGm4mspZ3mM2-16` | `{IDX, HW, INT}` bits of the instruction stalled in `IF/ID` (for `MemoryOP` retry) |
| `Pending Flag` | `HWINT PENDING FF` (set by external `HW INT`) | `pxEL5e6bgHbEdCMaS-wZ-409` | Latched hardware interrupt request waiting for injection |
| `HWINT EXIST` | `HWINT OR` (Decode `Inst[4]&[3]` `epvg_YedwsObWBURNfjF-1` \| `ID/EX1` \| `EX1/EX2` \| `EX2/MEM`) | `dnMsYRYyRQ59XWa9A5S4-5` | `1` while an injected `HWINT` is already active in the pipeline |
| `EX2/MEM HWINT` | `JUNC(-462)` (`EX2/MEM.HWINT`) | `pxEL5e6bgHbEdCMaS-wZ-427` | `1` when `HWINT` reaches the MEM stage and commits its stack push |
| `F2 Invalid` | `F2 Invalid` OR (`gvyOLyOixpWHGuaWryZw-26`) | `qfSZg633nGm4mspZ3mM2-19` | `MEM/WB.MemOP OR F2_Flush`; `1` when `Mem.ReadData` is not a valid instruction/vector |
| `Imm32 And not F2invalid` | `CU` (`qfSZg633nGm4mspZ3mM2-23`) | `qfSZg633nGm4mspZ3mM2-26` | `op4 AND NOT F2_invalid`; `1` when `F2` currently carries Word 2 of an instruction in `IF/ID` |
| `HALTED` | `HLT FSM` (`AJkUFUV-pGmjdCgnBkmP-46`) | `AJkUFUV-pGmjdCgnBkmP-42` | `1` when CPU is halted (blocks `Inject HWINT` until `RST_eff`) |

*(Note: `RET/RTI_in_pipe` was intentionally **removed from `INT UNIT`** — `RET/RTI OR` feeds only `HAZERD DETECTION UNIT`, whose `Flush_IF_ID` at `Mux[Z-82]` already zeroes `IF/ID.Inst[4:3]` before Decode `HWINT`.)*

### Outputs

| Signal | Target | Edge / Cell ID | Logic & Function |
|---|---|---|---|
| `Inject HWINT` | `MUX[-399]` | `qfSZg633nGm4mspZ3mM2-3` | Replaces `DEMUX` output with constant `HWINT` (`0xE000001F`) on a clean F2 boundary |
| `REST` | `HWINT PENDING FF` | `pxEL5e6bgHbEdCMaS-wZ-424` | Clears `HWINT PENDING FF` when `EX2/MEM.HWINT = 1` (or `RST_eff`) |
| `ISINT?` | `MUX[-359]` (F1 `Mem.Address`) | `pxEL5e6bgHbEdCMaS-wZ-363` | Selects vector index instead of `PC` |
| `INT INDEX` | `MUX[-359]` (F1 `Mem.Address`) | `pxEL5e6bgHbEdCMaS-wZ-364` | 2-bit vector address (`01` = 1, `10` = 2, `11` = 3) |

---

## 3. Architecture & Timing Diagrams

### Block & Control Flow

```mermaid
flowchart LR
    HW["External HW INT"] --> FF["HWINT PENDING FF"]
    FF -->|Pending Flag| INTU["INT UNIT (pxEL5e6bgHbEdCMaS-wZ-316)"]
    OR4["HWINT OR (IF-ID to EX2-MEM)"] -->|HWINT EXIST| INTU
    MEMHW["EX2/MEM.HWINT"] --> INTU
    F2I["F2_Inst(5-3) from JUNC -370"] --> INTU
    IDI["IF/ID.Inst(5-3)"] --> INTU
    F2INV["F2 Invalid"] --> INTU
    IMM["Imm32 And not F2invalid"] --> INTU
    HLT["HLT FSM HALTED"] --> INTU

    INTU -->|Inject HWINT| M399["MUX -399 (0xE000001F vs DEMUX)"]
    INTU -->|REST on EX2_MEM HWINT| FF
    INTU -->|ISINT and INT_INDEX| M359["MUX -359 (Vector vs PC in F1)"]
```

### Normal `INT` / `HWINT` Flow vs. `MemoryOP` Collision Retry

```mermaid
sequenceDiagram
    participant F1 as F1 Mem Address
    participant F2 as F2 Mem ReadData
    participant INTU as INT UNIT
    participant ID as Decode IF_ID and CU

    Note over F2,INTU: Case 1 - Normal Cycle (EX2_MEM MemoryOP is 0)
    F2->>INTU: F2_Inst bit 3 is 1 (INT 0, INT 1, or injected HWINT)
    INTU->>F1: ISINT is 1, INT INDEX is 1 or 2 or 3
    Note over F1,ID: Rising Clock Edge - INT enters IF_ID, Mem reads vector
    F2->>ID: Mem.ReadData holds M(vector), F2_invalid is 0
    ID->>F1: DEMUX and Jump or Call set PC ← M(vector), F2_flush ← 1

    Note over F2,INTU: Case 2 - Collision (EX2_MEM MemoryOP is 1 steals Mem)
    F2->>INTU: F2_Inst bit 3 is 1, ISINT is 1 (overridden by MemoryOP)
    Note over F1,ID: Rising Clock Edge - INT enters IF_ID, F2 holds data (F2_invalid is 1)
    ID->>INTU: W8_IMM32 stalls IF_ID, IF_ID.Inst(5-3) keeps INT
    INTU->>F1: Retry ISINT = 1 (IF_ID.Inst bit 3 and F2_invalid), INT INDEX = 1/2/3
    Note over F1,ID: Next Cycle - M(vector) arrives in F2, Jump or Call fires
```

---

## 4. Exact Combinational Equations

1. **Hardware interrupt injection (`Inject HWINT`):**
   ```text
   Inject_HWINT = Pending_Flag AND NOT HWINT_EXIST AND NOT F2_invalid AND NOT Imm32_valid AND NOT HALTED
   ```
   - `NOT F2_invalid`: ensures `Mux[Z-82]` will not squash the injected `HWINT` into a `NOP`, and `PC_F2` holds a real fetched instruction address.
   - `NOT Imm32_valid` (`Imm32 And not F2invalid = 0`): prevents `HWINT` from replacing Word 2 of an instruction currently in `IF/ID`.
   - `NOT HALTED`: keeps `HLT` frozen until `RST`.
   - **No `IF/ID.HWINT` FF / no `RET/RTI_in_pipe` gate needed:** Decode derives `HWINT = IF/ID.Instruction[4] AND IF/ID.Instruction[3]` *after* `DEMUX[b-35]`, `MUX[-103]`, and `Mux[Z-82]`. Therefore any `RET`/`RTI`, `ConditionalJump`, or `SWAP` (`MOVS`) override clears `Instruction[4:3]` before `IF/ID`, leaving `HWINT PENDING FF = 1` to auto-retry cleanly on the next unobstructed cycle.

2. **Vector lookup & collision retry (`ISINT?`, `INT INDEX`):**
   ```text
   Retry_INT = IF/ID.Inst[3] AND F2_invalid
   ISINT?    = F2_Inst[3] OR Retry_INT
   {sel_idx, sel_hw} = Retry_INT ? IF/ID.Inst[5:4] : F2_Inst[5:4]
   INT_INDEX[1:0]    = { NOT sel_hw, sel_hw OR sel_idx }
   ```
   | Interrupt | `IDX` (`[5]`) | `HW` (`[4]`) | `INT` (`[3]`) | `INT INDEX` | Vector Read |
   |---|---:|---:|---:|---:|---|
   | `HWINT` (injected) | `0` | `1` | `1` | `01` (`1`) | `M[1]` |
   | `INT 0` | `0` | `0` | `1` | `10` (`2`) | `M[2]` |
   | `INT 1` | `1` | `0` | `1` | `11` (`3`) | `M[3]` |

3. **Pending flag clear (`REST`) & false-trigger guard:**
   - `REST` is driven by **`EX2/MEM.HWINT`** (`OR RST_eff`, where `RST_eff` comes from `RST_FSM` and maps to active-low `rst = '0'` in VHDL), so `HWINT PENDING FF` (`pxEL5e6bgHbEdCMaS-wZ-396`) resets cleanly on `RST_eff` and otherwise stays `1` until `HWINT` commits in MEM — if an older branch/jump flushes an injected `HWINT`, it automatically re-injects once the pipeline clears.
   - `JUNC(-370)` sits after `DEMUX[b-35]` (forces `0` on Word 2) and `Mux[Z-82]` (forces `0` on `F2_invalid` / branch flush), so non-instruction words from Von-Neumann `Mem.ReadData` with bit `3 = 1` never false-trigger `ISINT?`.

---

## 5. VHDL Implementation (`src/int_unit.vhd`)

Entity `int_unit`, architecture `rtl`. Contains `HWINT PENDING FF` (`pending_q`, 1 FF, **synchronous** reset on `rst_eff`). `Instruction[5:3]` vectors use bit order `(2)=IDX, (1)=HW, (0)=INT`.

| Port | Dir | Width | Maps to |
|---|---|---:|---|
| `clk`, `rst_eff` | in | 1 | clock; `RST_eff` (active-high, sync) |
| `hw_int` | in | 1 | external HW INT request (pulse >= 1 clk) |
| `f2_inst` | in | 3 | `F2_Inst[5:3]` |
| `ifid_inst` | in | 3 | `IF/ID.Instruction[5:3]` |
| `hwint_exist` | in | 1 | `HWINT EXIST` |
| `ex2_mem_hwint` | in | 1 | `EX2/MEM.HWINT` |
| `f2_invalid` | in | 1 | `F2 Invalid` |
| `imm32_valid` | in | 1 | `Imm32 And not F2invalid` |
| `halted` | in | 1 | `HLT FSM.HALTED` |
| `inject_hwint` | out | 1 | `Inject HWINT` |
| `is_int` | out | 1 | `ISINT?` |
| `int_index` | out | 2 | `INT INDEX` (`01`/`10`/`11`) |

- `pending_q`: `rst_eff` -> `0` (top priority); else `hw_int = 1` -> `1` (**set wins over clear**, so a new request arriving the same cycle an older `HWINT` commits is kept); else `ex2_mem_hwint = 1` -> `0`.
- `retry_int = ifid_inst(0) AND f2_invalid`; `is_int = f2_inst(0) OR retry_int`; `(sel_idx, sel_hw)` taken from `ifid_inst(2:1)` when `retry_int`, else `f2_inst(2:1)`; `int_index = (NOT sel_hw) & (sel_hw OR sel_idx)`.
