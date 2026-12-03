# `HLT FSM` Documentation

> **Diagram Block:** `HLT FSM` (`pxEL5e6bgHbEdCMaS-wZ-290`) in Decode Stage  
> **Source of truth:** [Diagram-updated.drawio.xml](design/Diagram-updated.drawio.xml) · [Architecture_Project_F26.md](Architecture_Project_F26.md#L61) · [instructions.md](instructions.md#L37)

---

## 1. Purpose

The `HLT` instruction (`opcode = 00000`, `FUNC = 001`) freezes the processor front end (`PC` and `IF/ID`) until `RST` is asserted, while allowing all older instructions already ahead of `HLT` in `ID/EX1 → EX1/EX2 → EX2/MEM → MEM/WB` to drain cleanly to completion.

---

## 2. Interfaces (`Diagram-updated.drawio.xml`)

### Inputs

| Port / Signal | Source | Edge / Cell ID | Meaning |
|---|---|---|---|
| `IS_HLT?` | `CU` (`LMWrpkwF24qis-vl7IBs-1`) | `pxEL5e6bgHbEdCMaS-wZ-293` | `IsSYS AND F0` (`IF/ID` currently holds `HLT`) |
| `ConditionalJump` | EX2 Branch Resolution (`JUNC(v-43)`) | `AJkUFUV-pGmjdCgnBkmP-33` → `-35` → `-36` | Taken `JZ` / `JN` / `JC` in EX2 (flushes `IF/ID` and `ID/EX1`) |
| `RET/RTI` | `MEM/WB.RET` (`pxEL5e6bgHbEdCMaS-wZ-151`) | `AJkUFUV-pGmjdCgnBkmP-37` → `-39` → `-40` | `RET` / `RTI` restoring `PC` in WB (flushes younger pipeline stages) |
| `RST` | Master Reset (`JUNC(-121)`) | `pxEL5e6bgHbEdCMaS-wZ-310` | Clears halt state and resumes normal execution from `M[0]` |

### Outputs

| Port / Signal | Target | Edge / Cell ID | Effect |
|---|---|---|---|
| `EN` (`HLT_EN`) | `AND[-143]` → `IF/ID.EN` | `pxEL5e6bgHbEdCMaS-wZ-295` | `IF/ID_EN = HLT_EN AND NOT Stall_ID`; `0` freezes `IF/ID` |
| `HLT PC EN` (`HLT_PC_EN`) | `AND[w-91]` → `PC EN` | `pxEL5e6bgHbEdCMaS-wZ-297` | `PC_EN = HLT_PC_EN AND (NOT MemoryOP OR Redirect_Active OR Refetch)`; `0` freezes `PC` |
| `HALTED` | `INT UNIT` & `HAZERD DETECTION UNIT` | `AJkUFUV-pGmjdCgnBkmP-44` → `-46` → `-42`, `-47` | Blocks `Inject HWINT` in `INT UNIT` and drives `Flush_ID_EX1` (`MUX[mi-3]`) so `ID/EX1` receives `NOP` while older stages drain |

---

## 3. State Machine & Combinational Outputs

### State Diagram

```mermaid
stateDiagram-v2
    [*] --> RUNNING : "RST (active)"
    RUNNING --> RUNNING : "NOT halt_trigger"
    RUNNING --> HALTED : "IS_HLT? AND NOT ConditionalJump AND NOT MEM/WB.RET"
    HALTED --> HALTED : "NOT RST (ignores HWINT)"
    HALTED --> RUNNING : "RST (active)"
```

### Datapath & Control Connections

```mermaid
flowchart LR
    CU["CU: IS_HLT?"] --> HLT["HLT FSM (pxEL5e6bgHbEdCMaS-wZ-290)"]
    CJ["EX2: ConditionalJump"] --> HLT
    RET["MEM/WB: RET/RTI"] --> HLT
    RST["RST"] --> HLT

    HLT -->|"EN (HLT_EN)"| AND_IFID["AND[-143] -> IF/ID.EN"]
    HLT -->|"HLT PC EN"| AND_PC["AND[w-91] -> PC EN"]
    HLT -->|"HALTED"| INTU["INT UNIT (blocks Inject HWINT)"]
    HLT -->|"HALTED"| HDU["HAZERD DETECTION UNIT (Flush_ID_EX1 -> NOP)"]
```

---

## 4. Exact Equations & Behavior

Let:
```text
halt_trigger = IS_HLT? AND NOT ConditionalJump AND NOT MEM/WB.RET
halt_active  = (state = HALTED) OR halt_trigger
```

| Signal | Value when `halt_active = 0` (`RUNNING`) | Value when `halt_active = 1` (`HALTED` or valid `HLT` in `IF/ID`) |
|---|---:|---:|
| `EN` (`HLT_EN`) | `1` | `0` |
| `HLT PC EN` (`HLT_PC_EN`) | `1` | `0` |
| `HALTED` | `0` | `1` |

### Why Each Guard Exists
1. **Speculative flush protection (`NOT ConditionalJump AND NOT MEM/WB.RET`):** If `HLT` was speculatively fetched after an unresolved branch/return that redirects on the same cycle `HLT` reaches `IF/ID`, `halt_trigger` stays `0`, so the wrong-path `HLT` is flushed and cannot lock the CPU. In addition, `RET/RTI_in_pipe` (`RET/RTI OR` → `Mux[Z-82]`) blocks any post-`RET` `HLT` before it can even enter `IF/ID`.
2. **Immediate (Mealy) freeze on `halt_trigger`:** Dropping `HLT_EN = 0`, `HLT_PC_EN = 0`, and asserting `HALTED = 1` in the same cycle `HLT` is decoded keeps `HLT` in `IF/ID`, freezes `PC` immediately, injects `NOP` into `ID/EX1` (`Flush_ID_EX1`), and blocks `Inject HWINT` in `INT UNIT` without letting an extra instruction slip into Decode.
3. **Clean pipeline drain:** `ID/EX1`, `EX1/EX2`, `EX2/MEM`, and `MEM/WB` remain enabled (`EN = 1`), so any older instruction already in EX1, EX2, or MEM completes normally through WB while `NOP`s follow behind.
4. **Reset-only exit:** Per [Architecture_Project_F26.md](Architecture_Project_F26.md#L61), `HLT` ignores hardware interrupts (`HALTED` blocks `Inject HWINT`, and `IF/ID`/`PC` stay frozen) and only returns to `RUNNING` on `RST`.
