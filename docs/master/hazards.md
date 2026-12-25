# Pipeline Hazards & Solutions Reference

> **Source of truth:** [hazard_detection_unit.md](../units/hazard_detection_unit.md) · [forwarding_unit.md](../units/forwarding_unit.md) · [int_unit.md](../units/int_unit.md) · [hlt_fsm.md](../units/hlt_fsm.md) · [architecture.md](architecture.md) · [Diagram.drawio.xml](design/Diagram.drawio.xml)  
> Documents every **Structural**, **Data**, **Control**, and **Reset/System** hazard in the 6-stage Von-Neumann processor, how each hardware block resolves it, and the exact resolution flow.

---

## 1. Master Hazard Summary Table

| ID | Category | Hazard | Hardware Solution | Stall / Flush Penalty |
|---|---|---|---|---|
| **S1** | Structural | Von-Neumann `Mem` collision (`Fetch` vs `EX2/MEM.MemoryOP`) | Memory Address Source MUX grants `Mem` to `MEM`; `F2_invalid` flushes the IF/ID Flush MUX (`~IS_SWP?`); `PC_EN` freezes `PC`; `W8_IMM32` / `Retry_INT` recovers `F2` | 1 cycle (0 if masked behind redirect) |
| **S2** | Structural | `RegFile` same-cycle write + read (4-instruction WB-to-ID gap) | `RegFile` writes on `falling_edge(clk)` (1st half) and reads combinationally (2nd half) into `rising_edge` `ID/EX1` | **0 cycles** |
| **S3** | Structural | Single write port on 2-register `SWAP Rsrc, Rdst` | Cycle 1 issues `MOV Rdst, Rsrc`; SWAP/MOVS Injection MUX injects internal `MOVS Rsrc, Rdst` into `IF/ID`; `PC_F2` re-fetches `PC+1` | 1 cycle (2 issue cycles total) |
| **D1** | Data | EX1 ALU / `IN` → dependent instruction RAW hazard (1–3 slots apart) | Forwarding Unit (`EX1/EX2 > EX2/MEM > MEM/WB`) via Port A / Port B Forwarding MUXes; `IN` executes in EX1 (`PASS B`) | **0 cycles** |
| **D2** | Data | Premature forwarding from in-flight `LDD` / `POP` | `EX1/EX2.MemToReg` and `EX2/MEM.MemToReg` suppress `EX1/EX2` and `EX2/MEM` forwarding until `MEM/WB` | Guard (`0` false values) |
| **D3** | Data | 3-stage `LDD`/`POP` Load-Use stall + false `R0` (`000`) stalls | 3-stage check (`ID/EX1`, `EX1/EX2`, `EX2/MEM` `MemToReg & D=A/B`) qualified by `CU.ReadA`/`ReadB`; freezes `IF/ID`, bubbles `ID/EX1`, re-fetches `PC_F2` | 1–3 cycles (until `MEM/WB`) |
| **D4** | Data | `SWAP`/`MOVS` false self-forwarding from partner `MOV` | `ID/EX1.MOVS` masks **only** `EX1_EX2_Fwd_En` so `MOVS` reads old `Rdst` while still forwarding from `EX2/MEM`/`MEM/WB` | **0 extra stalls** |
| **D5** | Data | `CCR` flag hazards (`ALU`/`SETC` → `JZ/JN/JC` / `INT` / `RTI`) | Direct `CCR REG` → EX2 Branch Condition MUX read (`~ConditionalJump` clears tested flag in EX2 via split `Z/N/C` enables); `RTI` restores `[31:29]` | **0 cycles** |
| **C1** | Control | Two-word immediate / `M[vector]` mis-execution & false `ISINT?` | F2 Immediate DEMUX peels Word 2 to `imm32` and injects `NOP` into `IF/ID`; `W8_IMM32 = op4 & F2_invalid` handles delayed Word 2/`M[vector]` | 1 Word 2 fetch cycle (+1 if `MemoryOP` collides) |
| **C2** | Control | Unconditional redirect (`JMP`, `CALL`, `INT 0/1`, `HWINT`) | Early Decode resolution (F2 Immediate DEMUX + `Jump or Call AND ~F2_invalid AND ~Stall_ID`); sets `F2_Flush = 1` (1 wrong-path word squashed) | 1 flushed `F2` cycle (`ID/EX1` clean) |
| **C3** | Control | Conditional branch (`JZ`, `JN`, `JC` — Predict NOT Taken) | Resolved in `EX2` (Branch Condition MUX & `CondJump`); overrides ID jumps (Branch/Jump Target MUX); flushes `IF/ID`, `ID/EX1`, `EX1/EX2`, clears tested flag & speculative `HLT` | 0 (not taken) / 3 flushes (taken) |
| **C4** | Control | Subroutine / interrupt return (`RET`, `RTI`) | HDU-only `RET/RTI_in_pipe` (`CU \| ID/EX1 \| EX1/EX2 \| EX2/MEM`) flushes the IF/ID Flush MUX (`IF/ID`) until `MEM/WB.RET` loads `M[SP+1]`; any `HWINT` injected mid-return is zeroed before `IF/ID` so `PENDING FF` stays `1` | Full drain (4–5 cycles) |
| **C5** | Control | Async `HWINT` arrival during Word 2 / `F2_invalid` / `RET` / `HLT` / taken branch | `HWINT PENDING FF` holds interrupt until clean F2 cycle (`~HWINT_EXIST & ~F2_invalid & ~Imm32 & ~HALTED`), clears via `EX2/MEM.HWINT` (`REST`), and auto-retries if flushed at the IF/ID Flush MUX or before MEM | Clean auto-retry if flushed before MEM |
| **R1** | Reset | Async/short external `reset` pulse vs 1-cycle synchronous M10K `M[0]` read | `RST_FSM` (`Wait_M0 → Load_PC → RUN`) holds `RST_eff = 1` for 2 rising edges (`Mem` reads `M[0]` → `PC` latches `M[0]`), then `F2_Flush = 1` skips `M[0]` | Deterministic 2-edge boot |

---

## 2. Global Hazard Interaction & Priority Flow

```mermaid
flowchart TD
    EVT["Incoming Events in Same Cycle"] --> P1{"1. RST_eff active?"}
    P1 -->|Yes| R1["Mem.Addr=0, SP ← 4095, CCR ← 0, PC ← M(0) on Load_PC, Flush all, F2_Flush ← 1"]
    P1 -->|No| P2{"2. EX2 ConditionalJump taken?"}
    P2 -->|Yes| R2["PC ← EX1/EX2.imm32 (overrides ID jumps), Flush F2/IF_ID/ID_EX1/EX1_EX2, clear flag and HLT"]
    P2 -->|No| P3{"3. MEM/WB.RET active?"}
    P3 -->|Yes| R3["PC(11-0) ← M(SP+1)(11-0), F2_Flush ← 1, IF/ID flushed by HDU RET/RTI_in_pipe"]
    P3 -->|No| P4{"4. Valid Decode Redirect?"}
    P4 -->|Yes| R4["PC ← DEMUX Target or M(vector), F2_Flush ← 1 (1 wrong-path word squashed)"]
    P4 -->|No| P5{"5. HLT FSM halt_active?"}
    P5 -->|Yes| R5["Freeze PC and IF/ID (HLT_PC_EN=0, HLT_EN=0), Flush_ID_EX1=1, block Inject HWINT"]
    P5 -->|No| P6{"6. MemoryOP, Stall_ID, or IS_SWP?"}
    P6 -->|Yes| R6["MemoryOP pauses F1 (F2_invalid=1), Stall_ID or SWP with NOT F2_invalid refetches PC_F2"]
    P6 -->|No| R7["Normal Fetch - PC ← PC + 1"]
```

---

## 3. Structural Hazards (`S1` – `S3`)

### S1. Von-Neumann Single Memory Collision (`Fetch` vs `EX2/MEM.MemoryOP`)
- **Problem:** Program instructions (`F1`) and data/stack accesses (`LDD`, `STD`, `PUSH`, `POP`, `CALL`, `INT`, `HWINT`, `RET`, `RTI` in `MEM`) share one single-ported M10K `Mem`. During any `EX2/MEM.MemoryOP = 1` cycle:
  1. `MEM` owns `Mem`, so the sequential fetch from `PC` cannot happen cleanly.
  2. Next cycle (`MEM/WB.MemOP = 1`), `Mem.ReadData` holds **data**, not an instruction (`F2_invalid = 1`).
  3. If an instruction in `IF/ID` needed Word 2 (`op4 = 1`) or `INT UNIT` needed `M[vector]`, that word was delayed.
- **How We Solved It (Memory Address Source MUX, `F2 Invalid` OR, `W8_IMM32`, `Retry_INT`):**

```mermaid
flowchart LR
    MEMOP["EX2/MEM.M.MemoryOP = 1"] --> MUX["Memory Address Source, MemWrite & MemRead MUXes assign Mem to MEM"]
    MEMOP --> PCEN["PC_EN = 0 unless Redirect or Refetch (freezes PC)"]
    MEMOP --> MEMWB["Next cycle MEM/WB.MemOP = 1 → F2_invalid = 1"]
    MEMWB --> FCHECK{"IF/ID state?"}
    FCHECK -->|1-word non-SWAP| KILL["IF/ID Flush MUX flushes F2 data word to NOP"]
    FCHECK -->|IS_SWP active| KEEP["NOT IS_SWP? preserves MOVS into IF/ID while F1 fetches M(A+1)"]
    FCHECK -->|op4 or INT active| STALL["CU W8_IMM32 = 1 → Stall_ID = 1, INT UNIT retries M(vector)"]
```

### S2. WB-to-ID Same-Cycle `RegFile` Access (4-Instruction Gap)
- **Problem:** The Forwarding Unit forwards `EX1/EX2`, `EX2/MEM`, and `MEM/WB` only into **`EX1`**. When producer `I0` is in `MEM/WB` (`WB`) and consumer `I4` (4 instructions behind `I0`) is in `IF/ID` (`ID`), `I0` retires on the same clock edge that `I4` latches `ID/EX1`. One cycle later, `I0` has left `MEM/WB`, so `I4` would latch the old register value if `RegFile` wrote on `rising_edge(clk)` without bypass.
- **How We Solved It:** Split-half clocking in `RegFile`:

```mermaid
sequenceDiagram
    participant WB as WB Stage RegFile Write
    participant RF as RegFile Storage
    participant ID as Decode Stage ID_EX1 Read

    Note over WB,ID: Cycle T 1st Half (falling_edge clk) - I0 writes Rd = WriteData
    WB->>RF: falling_edge(clk) and RegWrite=1 → regs(D) ← WB MemToReg MUX
    Note over RF,ID: Cycle T 2nd Half (before rising_edge) - Combinational Read
    RF->>ID: I4 reads updated regs(A and B) combinationally
    Note over ID: Rising Clock Edge T to T+1 - ID_EX1 latches fresh operand
```

### S3. Multi-Register `SWAP Rsrc, Rdst` on Single-Write-Port `RegFile`
- **Problem:** `SWAP` must update two registers (`Rdst <= Rsrc` and `Rsrc <= Rdst`), whereas `RegFile` and `MEM/WB` support one destination register `D` per cycle.
- **How We Solved It:** `SWAP` executes half 1 (`MOV Rsrc → Rdst`) on Cycle 1 while `CU.SWP = 1` switches the SWAP/MOVS Injection MUX (with `B` and `D` exchanged from `IF/ID`) to load internal `MOVS` (`00111 | 000 | D | B | 0...0 | 111`) into `IF/ID` for Cycle 2, and the Hazard Detection Unit re-fetches `PC_F2` (`IS_SWP? & ~F2_invalid`) with `F2_Flush = 1`.

---

## 4. Data Hazards (`D1` – `D5`)

### D1 & D2 & D4. EX1 Forwarding Topology (`EX1/EX2`, `EX2/MEM`, `MEM/WB`, `LDD`/`POP` Guard, `MOVS` Mask)

```mermaid
flowchart LR
    EX12["EX1/EX2.CalculatedValue (ALU and EX1 IN Port)"] --> M240["Port A and Port B Forwarding MUXes"]
    EX2M["EX2/MEM.CalculatedValue"] --> M240
    MEMWB["MEM/WB WriteData (WB MemToReg MUX)"] --> M240
    IDEX["ID/EX1.ReadData1/2"] --> M240

    FU["Forwarding Unit (Priority EX1/EX2 over EX2/MEM over MEM/WB, Load Guard ~MemToReg, MOVS masks EX1/EX2 only)"] --> M240
    M240 --> ALUB["EX1 ALU, ALUSrc, OUT Port, EX2 ADDER, and MEM StoreData"]
```

- **Why D1 handles `IN` with 0 stalls:** `IN` (`FUNC = 111`, `PASS B`) reads `IN.PORT` inside EX1 via the `InOp` MUX, placing the input value straight into `EX1/EX2.CalculatedValue`.
- **Why D2 suppresses `EX1/EX2` & `EX2/MEM` on loads:** Synchronous M10K `Mem` means `LDD`/`POP` data does not exist until `MEM/WB` (WB MemToReg MUX), so `MemToReg = 1` blocks earlier forwarding paths while D3 stalls the consumer.
- **Why D4 masks only `EX1/EX2` on `MOVS`:** `MOVS` (`SWAP` second half) must read the **old** value of `Rdst` before its first-half `MOV` partner in `EX1/EX2` overwrites `Rdst`, while still receiving valid updates from older instructions in `EX2/MEM` or `MEM/WB`.

### D3. 3-Stage Load-Use Stall (`LDD` / `POP`) & `ReadA`/`ReadB` False-Stall Guard
- **Problem:** Because `LDD` calculates its effective address in EX2 and reads synchronous `Mem` in MEM, its loaded data is only ready to forward when `LDD`/`POP` reaches `MEM/WB` (WB MemToReg MUX). Any consumer in `IF/ID` while the load is in **`ID/EX1`**, **`EX1/EX2`**, or **`EX2/MEM`** must stall. Moreover, instructions that encode `000` in unused `A`/`B` slots (like `LDM`, `IN`, `NOP`, `POP`) would false-stall behind `LDD R0, ...` if `A`/`B` were checked unconditionally.
- **How We Solved It (`CU` `ReadA`/`ReadB` + 3-Stage Hazard Detection Unit):**

```mermaid
sequenceDiagram
    participant F1 as F1 and PC_F2
    participant ID as Decode IF_ID Consumer
    participant HDU as Hazard Detection Unit
    participant EX as Pre-WB Pipeline
    participant WB as MEM_WB MemToReg MUX

    Note over ID,EX: LDD R1, 0(R2) enters ID_EX1 while ADD R3, R1, R4 enters IF_ID
    EX->>HDU: ID_EX1.MemToReg=1, ID_EX1.D=R1 (later EX1_EX2 and EX2_MEM)
    ID->>HDU: CU.ReadA=1, IF_ID.A=R1 → LoadUse_Stall=1 → Stall_ID=1
    HDU->>ID: Hold IF_ID (EN=0), Flush_ID_EX1=1 (NOP bubble into EX1)
    HDU->>F1: Hold PC_F2, PC Re-fetch MUX loads PC ← PC_F2, F2_Flush ← 1
    Note over WB,EX: 3 stall cycles later - LDD enters MEM_WB (Mem.ReadData ready)
    Note over HDU: LoadUse_Stall drops to 0 → ADD advances to ID_EX1
    WB->>EX: Forwarding Unit forwards MEM_WB.WriteData (WB MemToReg MUX) → ADD in EX1
```

### D5. Condition Flag (`CCR`) RAW / WAW Hazards (`ALU`/`SETC` → `JZ/JN/JC`/`INT`/`RTI`)
- **Problem:** Branch conditions (`JZ/JN/JC`) need fresh flags from immediately preceding `ALU`/`CMP`/`SETC` instructions, taken conditional branches must clear only the tested flag (`Z`, `N`, or `C`), and `SETC` must set `C` without clearing `Z`/`N`.
- **How We Solved It:**
  - `ALU`/`SETC` updates `CCR REG` at the end of **EX1**, and **EX2** (Branch Condition MUX + `EX2/MEM.CCR`) reads `CCR REG` directly (bypassing `EX1/EX2`), giving **0-stall flag visibility**.
  - Split enables (`Z_EN`, `N_EN`, `C_EN`) guarantee `SETC` touches only `C` and `SHR` touches only `{Z, N}`, while `NOT ConditionalJump` gives EX2 branch clearing priority over any younger EX1 instruction during flush (`Clear_Z`/`N`/`C` forces `'0'` into that flag).

---

## 5. Control Hazards (`C1` – `C5`)

### C1. Two-Word Immediates (`Imm32 = op4`) & `INT` Vector Fetch Collision
- **Problem:** A second memory word (`Word 2` or `INT UNIT`'s `M[vector]`) appears in `F2` behind `Word 1` and must not execute as an instruction or false-trigger `INT UNIT.ISINT?` if its bit `3 = 1`; and if `EX2/MEM.MemoryOP = 1` steals `Mem`, `Word 2`/`M[vector]` is delayed (`F2_invalid = 1`).
- **How We Solved It (F2 Immediate DEMUX, `W8_IMM32`, IF/ID Flush MUX Guard):**
  - When `op4 = 1` and `F2_invalid = 0`, the F2 Immediate DEMUX routes `Mem.ReadData[31:0]` onto `imm32` / `UnConditional Immediate` and forces **`0` (`NOP`)** on the `IF/ID` instruction path.
  - When `op4 = 1` and `F2_invalid = 1`, `W8_IMM32` asserts `Stall_ID = 1`, holding Word 1 in `IF/ID`, reloading `PC_F2`, and letting `INT UNIT` (`Retry_INT`) re-read `M[vector]` cleanly one cycle later.
  - Because `INT UNIT.F2_Inst[5:3]` taps after the F2 Immediate DEMUX and the IF/ID Flush MUX, data words or immediate values with bit `3 = 1` never reach `ISINT?`.

### C2 & C3. Branch & Jump Resolution Hierarchy (Decode Early Jumps vs EX2 Conditional Branches)

```mermaid
flowchart LR
    F1["F1 Fetches Sequentially (Predict NOT Taken)"] --> F2["F2 (Mem.ReadData)"]
    F2 --> ID{"Valid Decode Redirect?"}
    ID -->|Yes - Jump or Call| PC_ID["Early Redirect in ID: PC ← DEMUX Target, F2_Flush ← 1"]
    ID -->|No - Conditional| PIPE["JZ/JN/JC continues into ID/EX1 → EX1/EX2"]
    PIPE --> EX2{"EX2 ConditionalJump?"}
    EX2 -->|Not Taken| ZERO["0 cycle penalty"]
    EX2 -->|Taken| OVER["Overrides ID jump: PC ← imm32, Flush F2/IF_ID/ID_EX1/EX1_EX2, clear flag and HLT"]
```

### C4. Subroutine / Interrupt Return (`RET`, `RTI`) Unknown-Target Drain
- **Problem:** `RET`/`RTI` must read `M[SP+1]` in `MEM`, so the return target does not reach `PC` until **`WB` (`MEM/WB.RET`)**. Sequential instructions fetched during those 4 cycles (`HLT`, `JMP`, `MemOP`, or `HWINT`) must not mutate state or trigger structural/interrupt side effects.
- **How We Solved It:** The Hazard Detection Unit ORs `CU`, `ID/EX1`, `EX1/EX2`, and `EX2/MEM` `RET/RTI` bits internally into **`RET/RTI_in_pipe`**, driving the IF/ID Flush MUX (`Flush_IF_ID`) to inject `NOP`s every cycle in flight. Because `Decode` derives `HWINT = IF/ID.Instruction[4] AND IF/ID.Instruction[3]` *after* the IF/ID Flush MUX, any `HWINT` flushed there stays pending in `HWINT PENDING FF` until `PC` returns, and no younger instruction can enter `ID/EX1`, so `EX2/MEM` and `MEM/WB` only ever need `RST_eff` on their flush MUXes.

### C5. Asynchronous External `HWINT`, Speculative Flush Cancellation, & `HLT` Freeze

```mermaid
flowchart LR
    HW["External HW INT Pulse"] --> FF["HWINT PENDING FF (latches async pulse)"]
    FF --> GATE{"INT UNIT safe F2 boundary?"}
    GATE -->|Blocked| WAIT["Hold Pending Flag=1 until clean F2 (HLT waits until RST_eff)"]
    GATE -->|Ready| INJ["HWINT Injection MUX injects HWINT, INT UNIT fetches M(1) → Decode jumps to M(1)"]
    INJ --> FLUSHCHK{"Flushed before MEM?"}
    FLUSHCHK -->|Yes - EX2 branch| RETRY["EX2/MEM.HWINT stays 0 → PENDING FF stays 1 and auto-retries"]
    FLUSHCHK -->|No - Commits in MEM| COMMIT["MEM pushes CCR(31-29)+PC, EX2/MEM.HWINT=1 clears PENDING FF (REST)"]
```

---

## 6. Reset / Boot Hazard (`R1` — `RST_FSM` vs Synchronous M10K `Mem`)

- **Problem:** M10K `Mem` must use a **synchronous read** (`dataout <= ram(address)` on `rising_edge(clk)`), meaning `Mem.ReadData = M[0]` appears **one rising clock edge after** `Mem.Address = 0` is driven. Driving the reset trunk directly from external `reset` breaks whenever `reset` is asserted for 1 clock cycle or less (`PC` latches pre-reset `Mem.ReadData` instead of `M[0]`).
- **How We Solved It (`RST_FSM`):**

```mermaid
sequenceDiagram
    participant EXT as External reset (VHDL NOT rst)
    participant FSM as RST_FSM (Wait_M0, Load_PC, RUN)
    participant MEM as M10K Mem Sync Read
    participant PC as PC Sync Load (Reset PC Load MUX)
    participant F2 as f2 Flush FF and IF_ID

    EXT->>FSM: Async reset = 1 (any pulse duration)
    Note over FSM,F2: Wait_M0 - RST_eff=1, Mem.Addr=0, SP ← 4095, CCR ← 0, f2 Flush ← 1, all flushes=1
    EXT->>FSM: reset drops to 0 before Clock Edge 1
    Note over FSM,MEM: Clock Edge 1 - Mem latches Addr=0 → Mem.ReadData ← M(0), FSM → Load_PC
    Note over FSM,PC: During Load_PC - RST_eff STILL 1 (Reset PC Load MUX feeds M(0) to PC, IF_ID flushed)
    Note over FSM,PC: Clock Edge 2 - PC latches M(0), f2 Flush FF ← 1, FSM → RUN (RST_eff = 0)
    Note over PC,F2: Cycle 3 - PC=M(0) fetches M(M(0)), F2_Flush=1 discards dummy word, runs cleanly
```
