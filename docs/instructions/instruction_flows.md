# Instruction Execution Flows (High-Level & Per-Instruction Diagrams)

> **Source of truth:** [instructions.md](instructions.md) · [architecture.md](../master/architecture.md) · [Diagram.drawio.xml](../master/design/Diagram.drawio.xml)  
> Covers all **29 programmer-visible instructions** plus **2 internal instructions** (`MOVS`, `HWINT`) and **`RST_FSM` boot**, mapped across the 6 pipeline stages (`Fetch [F1+F2] → Decode → EX1 → EX2 → MEM → WB`).

---

## 1. Master Pipeline Architecture Overview

```mermaid
flowchart LR
    RSTFSM["RST_FSM (Wait_M0, Load_PC, RUN)"]
    PC["PC Register (F1)"]
    MEM["Synchronous M10K Mem (4096x32, 1-cycle sync read)"]
    F2D["F2 Control (Immediate DEMUX, HWINT Injection MUX, SWAP/MOVS Injection MUX, IF/ID Flush MUX)"]
    IFID["IF/ID"]
    ID["Decode (CU, RegFile falling_edge write, ID Redirect)"]
    IDEX1["ID/EX1"]
    EX1["EX1 (Fwd MUXes, ALUSrc, IN/OUT Port, ALU, CCR REG)"]
    EX1EX2["EX1/EX2"]
    EX2["EX2 (Branch Condition MUX, ADDER, Clear Flags, RTI)"]
    EX2MEM["EX2/MEM"]
    MEMSTG["MEM (SP Unit init 4095, StoreData MUX)"]
    MEMWB["MEM/WB (EN = 1 lockstep)"]
    WB["WB (MemToReg MUX, Return PC MUX, RegFile Write)"]

    RSTFSM -->|RST_eff| PC
    RSTFSM -->|Addr 0 during reset| MEM
    PC -->|F1 Addr| MEM
    MEM -->|F2 ReadData| F2D
    F2D --> IFID
    IFID --> ID
    ID --> IDEX1
    IDEX1 --> EX1
    EX1 --> EX1EX2
    EX1EX2 --> EX2
    EX2 --> EX2MEM
    EX2MEM --> MEMSTG
    MEMSTG --> MEMWB
    MEMWB --> WB
    MEMSTG -->|StoreData MemWrite| MEM
    MEM -->|LoadData MemRead| WB
    WB -->|WriteData and WriteReg| ID
    WB -->|RET or RTI Target PC| PC
    EX2 -->|ConditionalJump| PC
    ID -->|JMP, CALL, INT, HWINT| PC
```

### Instruction Flow Class Summary

| Group | Instructions | Active Stages Beyond Fetch/Decode |
|---|---|---|
| **A. Register ALU & `CMP`** | `ADD`, `SUB`, `AND`, `INC`, `NOT`, `MOV`, `CMP` | `EX1` (ALU + `CCR`) → `EX1/EX2` → `EX2/MEM` → `WB` (`CMP` has `RegWrite=0`) |
| **B. 2-Word Immediate ALU** | `IADD`, `SHL`, `SHR`, `LDM` | `F2` (F2 Immediate DEMUX extracts Word 2) → `EX1` (`ALUSrc=1`, ALU + `CCR`) → `WB` |
| **C. `SWAP` Split Flow** | `SWAP` → `MOV` + `MOVS` | Cycle 1: `MOV` in `ID` while the SWAP/MOVS Injection MUX loads `MOVS`; Cycle 2: `MOVS` (`MOV` with `EX1/EX2` forwarding off) |
| **D. System & I/O** | `NOP`, `SETC`, `HLT`, `IN`, `OUT` | `NOP` idle · `SETC` (`C<=1` in `EX1`) · `IN` (`IN.PORT` in `EX1` → `WB`) · `OUT` (`Port B` in `EX1`) · `HLT` freezes `PC` & `IF/ID` |
| **E. Memory & Stack** | `LDD`, `STD`, `PUSH`, `POP` | `LDD`/`STD`: `EX2 ADDER` (`A + Offset`) → `MEM`; `PUSH`/`POP`: `MEM SP Unit` → `MEM` (`LDD`/`POP` write `WB` via WB MemToReg MUX) |
| **F1. Early Unconditional Jump/Call** | `JMP`, `CALL`, `INT 0/1`, `HWINT` | Target resolves in **`ID`** (`JMP` finishes in `ID` for datapath; `CALL`/`INT`/`HWINT` push `PC+2` / `{CCR,PC+1}` / `{CCR,PC}` in **`MEM`**) |
| **F2. Late Conditional Branch** | `JZ`, `JN`, `JC` | Predict NOT taken in `F1/ID` → resolve in **`EX2`** (Branch Condition MUX, flush younger stages, clear tested flag if taken) |
| **F3. Stack Return** | `RET`, `RTI` | `RET/RTI_in_pipe` flushes the IF/ID Flush MUX (`IF/ID`) → **`MEM`** pops `M[SP+1]` → **`WB`** loads `PC` (and restores `CCR[2:0]` on `RTI`) |

---

## 2. Group A — 1-Word Register ALU & `CMP` Flow

Covers: `ADD`, `SUB`, `AND` (`Rsrc1, Rsrc2 → Rdst`), `INC`, `NOT` (`Rdst [A=D] → Rdst`), `MOV` (`B=Rsrc → D=Rdst`), and `CMP` (`A, B → flags only`).

```mermaid
flowchart LR
    F1["F1 (Mem.Addr = PC, PC ← PC + 1)"] --> F2["F2 (Mem.ReadData → IF/ID)"]
    F2 --> ID["ID (Read RegFile A/B, CU sets FlagWrite/CarryWrite/RegWrite)"]
    ID --> EX1["EX1 (Fwd MUXes, ALU FUNC(2-0), Update CCR Z/N/C)"]
    EX1 --> EX2["EX2 (Pass CalculatedValue and WriteAddr)"]
    EX2 --> MEM["MEM (MemoryOP = 0, forwards ALU result)"]
    MEM --> WB["WB (RegFile write on falling_edge if RegWrite = 1, skip CMP)"]
```

| Instruction | Opcode | `FUNC` | Read Ports | `FlagWrite` `{Z,N}` | `CarryWrite` `{C}` | `RegWrite` |
|---|---|---|---|---:|---:|---:|
| `ADD` | `00100` | `000` | `A, B` | `1` | `1` | `1` |
| `SUB` | `00100` | `001` | `A, B` | `1` | `1` | `1` |
| `INC` | `00100` | `010` | `A` (`= Rdst`) | `1` | `1` | `1` |
| `AND` | `00100` | `100` | `A, B` | `1` | `0` | `1` |
| `NOT` | `00100` | `101` | `A` (`= Rdst`) | `1` | `0` | `1` |
| `MOV` | `00100` | `111` | `B` (`PASS B`) | `0` | `0` | `1` |
| `CMP` | `00101` | `001` | `A, B` | `1` | `1` | `0` |

---

## 3. Group B — 2-Word Immediate ALU Flow (`IADD`, `SHL`, `SHR`, `LDM`)

Covers: `IADD` (`FUNC=000`), `SHL` (`FUNC=011`), `SHR` (`FUNC=110`), and `LDM` (`FUNC=111`), all with `opcode = 10100` (`op4 = 1`).

```mermaid
sequenceDiagram
    participant F1 as F1 PC
    participant MEM as M10K Mem and F2
    participant DEMUX as F2 Immediate DEMUX and IF/ID Flush MUX
    participant ID as Decode IF_ID and CU
    participant EX1 as EX1 ALU and CCR
    participant WB as WB RegFile

    F1->>MEM: Cycle 1 - Fetch Word 1 at PC (PC ← PC+1)
    MEM->>ID: Cycle 2 - Word 1 enters IF_ID, F1 fetches Word 2 (Imm) at PC+1
    Note over ID,DEMUX: If F2_invalid is 1, W8_IMM32 stalls IF_ID and refetches PC_F2
    MEM->>DEMUX: Cycle 3 - Word 2 arrives in F2 (Mem.ReadData)
    DEMUX->>EX1: Imm32 and NOT F2_invalid routes Word 2 to ID_EX1.imm32
    DEMUX->>ID: DEMUX stuffs NOP (0x00000000) into IF_ID (kills extra fetch)
    EX1->>WB: Cycles 4 to 6 - ALUSrc selects imm32, ALU updates result and flags, WB writes Rdst
```

- `SHL` (`FUNC = 011`, `FUNC[2] = 0`) updates `{Z, N, C}`; `SHR` (`FUNC = 110`, `FUNC[2] = 1`) updates `{Z, N}` only; `LDM` (`FUNC = 111`, `PASS B`) updates no flags.

---

## 4. Group C — `SWAP` Instruction Flow (`MOV` + Internal `MOVS`)

`SWAP Rsrc, Rdst` (`00110`, `B = Rsrc`, `D = Rdst`) avoids a second RegFile write port by expanding into two back-to-back micro-operations without branching.

```mermaid
sequenceDiagram
    participant F2 as F2 SWAP/MOVS MUX and IF/ID Flush MUX
    participant IFID as IF_ID
    participant EX1 as EX1 Fwd and ALU
    participant WB as WB RegFile

    Note over IFID,F2: Cycle 1 - SWAP Rsrc, Rdst in IF_ID (F1/F2 has next instruction I_next)
    IFID->>EX1: Issue half 1 as MOV (PASS B is Rsrc, WriteAddr is Rdst)
    F2->>IFID: CU.SWP is 1 → SWAP/MOVS Injection MUX injects MOVS (opcode 00111, B is Rdst, D is Rsrc)
    Note over F2: Flush_IF_ID masks F2_invalid with NOT IS_SWP, F1 refetches PC_F2 and sets F2_Flush
    Note over EX1,IFID: Cycle 2 - MOV in EX1_EX2 while MOVS in ID_EX1
    EX1->>EX1: ID_EX1.MOVS = 1 disables EX1_EX2 forwarding only so MOVS reads OLD Rdst
    WB->>WB: Cycles 5 to 6 - Rdst receives old Rsrc, then Rsrc receives old Rdst
```

---

## 5. Group D — System & I/O Instructions (`NOP`, `SETC`, `IN`, `OUT`, `HLT`)

```mermaid
flowchart LR
    NOP["NOP (00000 FUNC=000) - All control 0, bubble travels to WB"]
    SETC["SETC (00000 FUNC=010) - EX1 CarryWrite=1 SETC=1 forces CCR(2) ← 1"]
    IN["IN Rdst (00001 FUNC=111) - EX1 InOp=1 selects IN.PORT (PASS B) with 0-stall EX1 forwarding"]
    OUT["OUT Rsrc (00001 FUNC=000) - ID reads B, EX1 forwards B and OutOp=1 drives OUT.PORT"]
```

### `HLT` (`00000`, `FUNC = 001`) Freeze & Drain Flow

```mermaid
flowchart LR
    HLTDEC["IF/ID holds HLT (IS_HLT = 1)"] --> GUARD{"NOT ConditionalJump and NOT MEM_WB_RET?"}
    GUARD -->|No wrong path| FLUSH["Flushed as NOP, CPU stays RUNNING"]
    GUARD -->|Yes valid HLT| FREEZE["HLT FSM → HALTED (HLT_EN=0, HLT_PC_EN=0, HALTED=1)"]
    FREEZE --> SIDE["HALTED flushes ID/EX1 (NOP) and blocks INT UNIT Inject HWINT"]
    FREEZE --> DRAIN["Older EX1/EX2/MEM instructions drain to WB (EN=1)"]
    DRAIN --> RSTWAIT["Wait until RST_eff = 1 from RST_FSM"]
```

---

## 6. Group E — Memory Access & Stack Flows (`LDD`, `STD`, `PUSH`, `POP`)

```mermaid
flowchart LR
    subgraph MEMD_FLOW["LDD and STD (2-Word Base plus Offset)"]
        L1["F1/F2 - Word 1 → IF/ID, Word 2 Offset → ID/EX1.imm32"]
        L1 --> L2["EX1 - FwdA (Base Rsrc) and FwdB (STD Data Rsrc1)"]
        L2 --> L3["EX2 - ADDER computes Base(FwdA) + Offset"]
        L3 --> L4["MEM - StackOp=0, MemoryOP=1 (LDD reads Mem, STD writes FwdB)"]
        L4 --> L5["WB - LDD MemToReg=1 → WB MemToReg MUX → RegFile(D) (STD RegWrite=0)"]
    end

    subgraph STACK_FLOW["PUSH and POP (1-Word Stack Pointer Ops)"]
        S1["ID - POP writes D, PUSH reads B"]
        S1 --> S2["EX1/EX2 - Forward PUSH data via EX1 (FwdB) → EX2/MEM"]
        S2 --> S3["MEM - StackOp=1, MemoryOP=1 (POP Addr=SP+1 next SP+1, PUSH Addr=SP next SP-1)"]
        S3 --> S4["WB - POP MemToReg=1 → WB MemToReg MUX → RegFile(D) (PUSH RegWrite=0)"]
    end
```

---

## 7. Group F — Control-Flow Instructions & Global Reset (`RST_FSM`)

### 7.1 Early Decode Jumps, Calls & Interrupts (`JMP`, `CALL`, `INT 0/1`, `HWINT`)

```mermaid
sequenceDiagram
    participant F1 as F1 PC
    participant MEM as M10K Mem and INT UNIT
    participant F2 as F2 DEMUX and HWINT Injection MUX
    participant ID as Decode CU and IF_ID
    participant MEMSTG as EX1 to EX2 to MEM

    Note over F1,MEM: Case A - 2-word JMP or CALL (Imm at PC+1)
    F1->>MEM: Fetch Word 1 at PC, then Word 2 Target at PC+1
    Note over F1,MEM: Case B - 1-word INT 0, INT 1, or injected HWINT (INT = 1)
    F2->>MEM: F2 sees INT=1 (or HWINT injected) → INT UNIT sets ISINT=1 and INT INDEX=1/2/3
    MEM->>F2: Cycle N - Target or M(vector) arrives in F2 (Mem.ReadData)
    F2->>ID: DEMUX sends Target to UnConditional Immediate, Jump or Call = 1
    ID->>F1: PC ← Target, F2_Flush ← 1 (kills 1 wrong-path word in F2)
    ID->>MEMSTG: JMP finishes in ID, CALL pushes PC+2, INT pushes CCR+PC+1, HWINT pushes CCR+PC
```

### 7.2 Conditional Branches (`JZ`, `JN`, `JC` — Predict NOT Taken, Resolved in EX2)

```mermaid
sequenceDiagram
    participant F1 as F1 PC
    participant ID as Decode IF_ID
    participant EX1 as ID_EX1
    participant EX2 as EX2 Branch Condition MUX and CCR REG

    Note over F1,EX2: Predict NOT Taken - Word 2 saved to ID_EX1.imm32 while F1 fetches PC+2, PC+3
    EX2->>EX2: Branch Condition MUX selects CCR(FUNC 2-1) gated by EX1_EX2.CondJump
    alt Not Taken - ConditionalJump is 0
        Note over F1,EX2: Sequential path continues with 0 stall or flush penalty
    else Taken - ConditionalJump is 1
        EX2->>F1: Override ID jumps (Branch/Jump Target MUX) → PC ← EX1_EX2.imm32, F2_Flush ← 1
        EX2->>ID: Flush IF_ID, ID_EX1, EX1_EX2 to NOP (and block wrong-path HLT latch)
        EX2->>EX2: Clear tested flag (Clear_Z / Clear_N / Clear_C → CCR bit ← 0)
    end
```

### 7.3 Stack Returns (`RET`, `RTI`)

```mermaid
sequenceDiagram
    participant F2 as F2 and IF/ID Flush MUX
    participant PIPE as ID to EX1 to EX2 to MEM
    participant WB as MEM_WB and PC and CCR

    Note over F2,PIPE: While RET or RTI travels from IF_ID through EX2_MEM
    PIPE->>F2: RET_RTI_in_pipe = 1 → IF/ID Flush MUX flushes fetches to NOP
    PIPE->>PIPE: MEM stage (StackOp=1, FUNC bit 0 is 0) → Addr=SP+1, SP ← SP+1, MemRead=1
    WB->>WB: WB (MEM_WB.RET = 1) → Redirect_Active=1 → PC(11-0) ← M(SP+1)(11-0), F2_Flush ← 1
    WB->>WB: If RTI (MEM_WB.RTI = 1) → CCR Restore MUX restores CCR(2-0) ← Mem.ReadData(31-29)
```

### 7.4 Global Reset Boot (`RST_FSM`: `Wait_M0 → Load_PC → RUN`)

```mermaid
stateDiagram-v2
    [*] --> Wait_M0 : reset is 1 (async)
    Wait_M0 --> Wait_M0 : reset is 1 (RST_eff=1, Addr=0, SP=4095, CCR=0, Flush=1)
    Wait_M0 --> Load_PC : reset is 0 on 1st rising edge (Mem reads M0 to ReadData)
    Load_PC --> Wait_M0 : reset is 1 (async)
    Load_PC --> RUN : reset is 0 on 2nd rising edge (PC loads M0, Flush stays 1)
    RUN --> RUN : reset is 0 (RST_eff=0, F2_Flush skips M0, starts at M of M0)
    RUN --> Wait_M0 : reset is 1 (async)
```
