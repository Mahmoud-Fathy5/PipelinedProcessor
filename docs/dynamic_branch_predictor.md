# Dynamic Branch Predictor — Predict-in-Decode (Single 2-Bit FSM)

**Branch:** `bonus`  
**Core Files:** [bp_fsm.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/bp_fsm.vhd) · [branch_predictor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/branch_predictor.vhd) · [fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd) · [processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd)  
**Verification:** [tb_branch_predictor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/tb_branch_predictor.vhd) · [tb_bp_stress.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/tb_bp_stress.vhd) · [m3_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m3_tb.vhd) · [bp_stress.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/asm/bp_stress.asm) · [BranchPrediction.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/TestCases/TestCases/BranchPrediction.asm)

---

## 1. Overview & Configuration Generics

The processor uses a **single global 2-bit Hysteresis FSM** with **no table, no indexing, no tags, and no BTB**:
- When a conditional branch (`JZ`, `JN`, `JC`) reaches **Decode (`IF/ID`)**, it reads `pred_taken = state_q(1)`. If `'1'`, it jumps immediately using Word 2 (`Mem.ReadData[11:0]`) via the same redirect path as unconditional `JMP`/`CALL`. If `'0'`, it falls through normally.
- When that branch reaches **`EX2`**, it compares the actual outcome (`cond_jump_taken`) against its prediction (`bp_ex1ex2_taken_q`), recovers if they differ, and updates `state_q` through `bp_fsm`.

Setting `ENABLE_DYNAMIC_BP => false` reverts cleanly to the static predict-not-taken baseline.

### Generics Exposed on [processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd#L8-L14)

| Generic | Default | Description |
| :--- | :---: | :--- |
| `ENABLE_DYNAMIC_BP` | `true` | `true` = single 2-bit dynamic FSM active; `false` = static predict-not-taken baseline |
| `BP_INIT_STATE` | `"01"` | Reset state of `state_q` (`"01"` = Weakly Not Taken) |

### Total Added State (`4` Flip-Flops Total)

| Register | Width | Purpose |
| :--- | :---: | :--- |
| `state_q` | `2` bits | Single global 2-bit hysteresis FSM state (`pred_taken = state_q(1)`) |
| `bp_idex_taken_q` | `1` bit | Carries prediction (`bp_id_redirect`) across `ID/EX1` |
| `bp_ex1ex2_taken_q` | `1` bit | Carries prediction across `EX1/EX2` for `EX2` comparison |

---

## 2. Predictor FSM State Diagram — 2-Bit Hysteresis ([bp_fsm.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/bp_fsm.vhd))

The predictor uses the **MSB of the 2-bit state** (`predict_o <= state_i(1)`):
- States `"00"` and `"01"` → **Predict Not Taken (`0`)**
- States `"10"` and `"11"` → **Predict Taken (`1`)**

Asymmetric transitions provide strong loop stability: a single misprediction from a strong state steps to weak, while **any** weak state jumps directly to the opposite strong state on the outcome confirming that direction (`01 + Taken → 11`, `10 + Not Taken → 00`).

```mermaid
stateDiagram-v2
    direction LR
    [*] --> WNT : "rst_eff (INIT_STATE = 01)"
    SNT : "00 - Strongly Not Taken (Pred 0)"
    WNT : "01 - Weakly Not Taken (Pred 0)"
    WT  : "10 - Weakly Taken (Pred 1)"
    ST  : "11 - Strongly Taken (Pred 1)"

    SNT --> SNT : "Not Taken (0)"
    SNT --> WNT : "Taken (1)"
    WNT --> SNT : "Not Taken (0)"
    WNT --> ST  : "Taken (1)"
    WT  --> SNT : "Not Taken (0)"
    WT  --> ST  : "Taken (1)"
    ST  --> WT  : "Not Taken (0)"
    ST  --> ST  : "Taken (1)"
```

### State Transition Table

| Current State | Meaning | Prediction (`MSB`) | On Taken (`1`) | On Not Taken (`0`) |
| :---: | :--- | :---: | :---: | :---: |
| `"00"` | Strongly Not Taken (`SNT`) | `0` (NT) | `"01"` (`WNT`) | `"00"` (`SNT`) |
| `"01"` *(init)* | Weakly Not Taken (`WNT`) | `0` (NT) | **`"11"` (`ST`)** | `"00"` (`SNT`) |
| `"10"` | Weakly Taken (`WT`) | `1` (T) | `"11"` (`ST`) | **`"00"` (`SNT`)** |
| `"11"` | Strongly Taken (`ST`) | `1` (T) | `"11"` (`ST`) | `"10"` (`WT`) |

---

## 3. Single-FSM Architecture ([branch_predictor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/branch_predictor.vhd))

- **Read path (combinational in `ID`):** Outputs `pred_taken = state_q(1)` directly—no address input, no mux, no table lookup.
- **Write path (synchronous in `EX2` on `rising_edge(clk)`):** Feeds `state_q` and `update_taken = cond_jump_taken` into the single `bp_fsm` instance and latches `next_state` back into `state_q` when `update_en = bp_update_en = '1'`.

```mermaid
flowchart LR
    REG["state_q (2 FFs, rst -> 01)"] --> PRED["pred_taken = state_q[1] -> Decode (ID)"]
    REG --> FSM["bp_fsm (2-Bit Hysteresis)"]
    UTK["update_taken (EX2 cond_jump_taken)"] --> FSM
    FSM --> NS["next_state"]
    NS --> REG
    UEN["update_en (EX2 bp_update_en)"] --> REG
```

---

## 4. How Every Jump & Branch Instruction Works Now

### 4.1 Control-Flow Instruction Summary

| Instruction(s) | Opcode / `FUNC` | Words | Where Resolved | Uses Dynamic BP? | Pipeline / Recovery Behavior |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **`JZ`, `JN`, `JC`** | `11100` / `000,010,100` | `2` | **`EX2`** *(predicted in `ID`)* | **Yes** | Predicted Taken (`bp_id_redirect = 1`): reuses `id_redirect` to load `Mem.ReadData[11:0]` (Word 2 target) and squashes `F2` (**1-cycle penalty**). Correct pred: **no EX2 flush** (tested CCR flag still cleared on Taken). Mispredict: flushes `F2..EX1/EX2` (**3-cycle penalty**). |
| **`JMP`** | `11100` / `110` | `2` | **`ID`** (early redirect) | No | Redirects `PC <= Mem.ReadData[11:0]` as soon as Word 2 arrives in `F2`; squashes `F2` only. |
| **`CALL`** | `11100` / `111` (`INT=0`) | `2` | **`ID`** (redirect) + **`EX2`/`MEM`** (push `PC+2`) | No | Redirects early in `ID`; `EX2` shared adder computes `PC + 2` for `MEM` stack push. |
| **`INT 0` / `INT 1`** | `11100` / `111` (`INT=1, HW=0`) | `1` | **`F2`/`ID`** (vector `M[2/3]`) + **`EX2`/`MEM`** (push `PC+1` + CCR) | No | `INT UNIT` steers `F1` to `M[2/3]`; target arrives in `F2` like Word 2. |
| **`HWINT`** *(internal)* | `11100` / `111` (`INT=1, HW=1`) | `1` | **`F2`/`ID`** (vector `M[1]`) + **`EX2`/`MEM`** (push `PC` + CCR) | No | Injected in `F2` on safe boundary; auto-retries if squashed before `EX2/MEM`. |
| **`RET` / `RTI`** | `01100` / `000,010` | `1` | **`MEM/WB`** (pipeline drain) | No | Drains younger instructions; redirects `PC <= Mem.ReadData[11:0]` (and `RTI` restores `CCR[2:0]`). |

### 4.2 Unified `fetch_stage` Collapsed 4:1 `pc_next` Priority Chain

```mermaid
flowchart TD
    START["Select pc_next (rising_edge clk, gated by pc_en)"] --> P1{"rst_eff = 1?"}
    P1 -- "Yes" --> MREAD["mem_read_data[11:0] (M[0] boot vector)"]
    P1 -- "No" --> P2{"cond_jump (branch_mispredict) = 1?"}
    P2 -- "Yes" --> CTGT["branch_recover_pc (cond_target or ex1_ex2_pc + 2)"]
    P2 -- "No" --> P3{"mem_wb_ret = 1?"}
    P3 -- "Yes" --> MREAD2["mem_read_data[11:0] (RET/RTI return PC)"]
    P3 -- "No" --> P4{"uncond_jump_call (id_redirect) = 1?"}
    P4 -- "Yes" --> MREAD3["mem_read_data[11:0] (JMP/CALL/INT/BP-taken target)"]
    P4 -- "No" --> P5{"refetch = 1?"}
    P5 -- "Yes" --> RF["pc_f2 (replay stalled / SWAP word)"]
    P5 -- "No" --> SEQ["pc_q + 1 (sequential fetch)"]
```

> **Note:** In [fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd#L62-L67), `P1`, `P3`, and `P4` collapse onto one shared `sel_mem_pc` leg (`rst_eff or ((not cond_jump) and (mem_wb_ret or uncond_jump_call))`). No BTB target port and no `recover_wait` leg are needed.

### 4.3 Conditional Branch Timing: All 4 Outcomes

#### Case 1 — Correct Not-Taken (`pred = 0`, `actual = 0`)
- `ID` reads `state_q(1) = 0` → `bp_id_redirect = 0` → `PC` continues sequentially past Word 2 (`branch_pc + 2`).
- `EX2` sees `cond_jump_taken = 0 == bp_ex1ex2_taken_q = 0` → **`branch_mispredict = 0`**, no flush, **0 penalty**.

#### Case 2 — Correct Taken (`pred = 1`, `actual = 1`)
- When branch `B` enters `ID`, Word 2 (`T`) sits on `Mem.ReadData[11:0]`.
- `ID` reads `state_q(1) = 1` → `bp_id_redirect = 1` → `id_redirect = 1`.
- `fetch_stage` loads `PC <= Mem.ReadData[11:0] = T`, and `hazard_detection_unit` flushes only `F2` (**1-cycle penalty**, vs. 3 cycles without prediction).
- When `B` reaches `EX2`, `cond_jump_taken = 1 == bp_ex1ex2_taken_q = 1` → **`branch_mispredict = 0`** (no `EX2` flush!), while `cond_jump_taken` still feeds `ex1_inst` (`ccr_reg`) so the **tested CCR flag is cleared**.

```mermaid
sequenceDiagram
    participant F1 as "F1 (PC)"
    participant F2 as "F2 (Mem.ReadData)"
    participant ID as "IF/ID (Decode + FSM)"
    participant EX2 as "EX2 (Resolve + Update)"
    Note over F1: "Cycle t: pc = B"
    F1->>F2: "Cycle t+1: B arrives; F1 fetches Word 2 (B+1)"
    F2->>ID: "Cycle t+2: B enters ID; Word 2 (target T) arrives in F2"
    ID-->>F1: "bp_id_redirect = 1 -> id_redirect = 1 -> pc_next = T"
    ID-->>F2: "f2_flush_d = 1 (squashes B+2 only: 1-cycle penalty)"
    Note over F1: "Cycle t+3: F1 fetches target T"
    Note over EX2: "Cycle t+4: B resolves Taken == bp_ex1ex2_taken_q (1)"
    EX2-->>F1: "branch_mispredict = 0 (NO EX2 FLUSH)"
    EX2-->>EX2: "cond_jump_taken = 1 clears tested CCR flag & updates state_q"
```

#### Case 3 — Mispredicted Not-Taken → Taken (`pred = 0`, `actual = 1`)
- `ID` let sequential fetch continue (`bp_id_redirect = 0`, `bp_ex1ex2_taken_q = 0`).
- `EX2` detects `cond_jump_taken = 1 /= 0`, raises `branch_mispredict = 1`, sets `branch_recover_pc = cond_target`, flushes `F2`, `IF/ID`, `ID/EX1`, and `EX1/EX2` (**3-cycle penalty**), and updates `state_q`.

#### Case 4 — Mispredicted Taken → Not-Taken (`pred = 1`, `actual = 0`)
- Typically happens on the **final exit iteration of a loop** (e.g., `JN loop` in [bp_stress.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/asm/bp_stress.asm)).
- `ID` redirected early to the loop target (`bp_ex1ex2_taken_q = 1`).
- `EX2` detects `cond_jump_taken = 0 /= 1`, raises `branch_mispredict = 1`, sets `branch_recover_pc = ex1_ex2_pc + 2` (fall-through past the 2-word branch), flushes `F2..EX1/EX2` (**3-cycle penalty**), and updates `state_q`.

---

## 5. Prediction Metadata Pipeline & Safety Rules

Only **2 single-bit flip-flops** travel down the pipeline (`bp_idex_taken_q`, `bp_ex1ex2_taken_q`):

```mermaid
flowchart LR
    ID["ID: bp_id_redirect"] --> IDEX["bp_idex_taken_q (clr: flush_id_ex1)"]
    IDEX --> EX12["bp_ex1ex2_taken_q (clr: flush_ex1_ex2)"]
    EX12 --> CMP{"EX2: cond_jump_taken != bp_ex1ex2_taken_q?"}
    CMP -- "Mismatch" --> MIS["branch_mispredict = 1"]
    CMP -- "Match" --> OK["branch_mispredict = 0 (no flush)"]
```

### Critical Safety Rules
- **Two Separate Signals (`cond_jump_taken` vs. `branch_mispredict`):**
  - `cond_jump_taken` drives `ex1_inst` (`ccr_reg` tested-flag clear and `out_port` guard) on **every** taken conditional branch—even when correctly predicted!
  - `branch_mispredict` drives `fetch_stage`, `decode_stage`, `hlt_fsm`, and `hazard_detection_unit` flushes—so correctly predicted taken branches **never** squash `EX1/EX2` or `ID/EX1`.
- **Safe Decode Redirect Gating (`bp_id_redirect`):**
  ```vhdl
  bp_id_redirect <= cu_cond_jump and bp_lookup_taken and
                    (not f2_invalid) and (not stall_id) and
                    (not hlt_halted) and (not branch_mispredict) and
                    (not mem_wb_ret_rti) and (not rst_eff);
  ```
- **Preserve `uncond_jump_call` for TB Probes:** `id_redirect <= uncond_jump_call or bp_id_redirect;` drives `fetch_inst` and `hdu_inst` while keeping `uncond_jump_call` itself untouched.
- **Safe FSM Training (`bp_update_en`):** Updates on every committing conditional branch in `EX2`:
  ```vhdl
  bp_update_en <= ex1_ex2_ex2 and rst_eff_n and
                  (not ex2_mem_ret_rti) and (not mem_wb_ret_rti);
  ```

---

## 6. Architecture Evolution & Trade-Off Comparison

| Metric | Fetch-Stage BTB + BHT | Decode 32-Entry BHT | **Decode Single 2-Bit FSM (Current)** |
| :--- | :---: | :---: | :---: |
| Predictor storage | `32 × 22 = 704` FFs | `32 × 2 = 64` FFs | **`2` FFs (`state_q`)** |
| `bp_fsm` instances | `32` | `1` | **`1`** |
| Metadata pipeline FFs | `52` FFs + `recover_wait` | `2` FFs | **`2` FFs** |
| Total predictor FFs | `757` FFs | `66` FFs | **`4` FFs** |
| Extra `fetch_stage` ports | `5` ports | `0` ports | **`0` ports** (collapsed `4:1` mux) |
| Taken-hit penalty | `0` cycles | `1` cycle (`F2` squash) | `1` cycle (`F2` squash) |
| `BranchPrediction.asm` | `182` (`-12`, `-6.2%`) | `185` (`-9`, `-4.6%`) | **`185` (`-9`, `-4.6%`)** |
| `bp_stress.asm` | `64` (`-25`, `-28.1%`) | `72` (`-17`, `-19.1%`) | **`72` (`-17`, `-19.1%`)** |

**Accuracy trade-off:** Because all conditional branches share one 2-bit `state_q`, single-branch loops (like `BranchPrediction.asm` and `bp_stress.asm`) achieve identical cycle counts to the 32-entry BHT, whereas two opposite-behavior branches interleaved inside the **same** loop will overwrite each other's state.

> [!NOTE]
> [Architecture_Project_F26.md](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/docs/Architecture_Project_F26.md#L194) mentions *"2-bit dynamic branch prediction with address calculation in fetch"* for the bonus rubric. This design intentionally prioritizes extreme simplicity (`4` FFs total, zero BTB, zero indexing) at the cost of `1` cycle per taken hit and no per-branch history isolation.

---

## 7. Verification Results

### Benchmark Results (`BP_INIT_STATE = "01"`)

| Benchmark | Static Cycles | Dynamic Cycles | Saved vs. Static | Flushes / Mispredicts | Verified |
| :--- | :---: | :---: | :---: | :---: | :--- |
| [BranchPrediction.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/TestCases/TestCases/BranchPrediction.asm) *(Loop 1: `JZ` NT×10, T×1; Loop 2: `JZ` T×7, NT×1)* | **`194`** | **`185`** | **`-9` cycles (`-4.6%`)** | `8` → `3` (`7` BP redirects) | `19/19` `OUT` match (`0x4..0x800, 0x6..0x301`) |
| [bp_stress.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/asm/bp_stress.asm) *(12-iteration loop, `JN` T×11, NT×1)* | **`89`** | **`72`** | **`-17` cycles (`-19.1%`)** | — | `R1 = 12` (`0xC`) |

### Full ModelSim Regression (`26 / 26` Passed, `0` Errors)
- **Compile:** `vcom -93 src/branch_predictor.vhd src/processor.vhd testbench/tb_branch_predictor.vhd` — `Errors: 0, Warnings: 0`; `vcom -2008 testbench/m3_tb.vhd` — `Errors: 0, Warnings: 0`.
- **Dynamic Mode (`21 / 21` repo entities):** All 13 unit TBs, all 3 `adversarial_rtl_tb` entities (`adv_hlt_tb`, `adv_int_tb`, `adv_rst_tb`), `tb_branch_predictor`, `tb_bp_stress` (`static=89 dynamic=72`), `m1_tb`, `m2_tb`, `m3_tb`, and `adversarial_processor_tb` (`0 functional failures, U/X warnings=1`) — **all `PASS`, `Errors: 0`**.
  - *White-box notes in [m3_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m3_tb.vhd):* In dynamic mode, the single FSM predicts `0x04D` (`dut_br`), `0x07C` (`dut_br`), and `0x066` (`dut_int` Case 4) Taken directly in Decode; `m3_tb` guards those speculative-slot/flush assertions behind `br_branch_mispredict` / `int_bp_ex1ex2_taken` while still enforcing every functional check (including `HWINT4` commit at `0x06A` = `0x4000006A`) and keeping all original checks active in static mode.
- **Static Mode (`-gENABLE_DYNAMIC_BP=false`, `4 / 4` full-processor entities):** `m1_tb`, `m2_tb`, `m3_tb`, and `adversarial_processor_tb` — **all `PASS`, `Errors: 0`**.
- **Scratch TestCase (`1 / 1`):** `tb_branch_prediction_tc` (`BranchPrediction.asm`) — **`PASS`, `Errors: 0`, `19/19` `OUT` verified**.
