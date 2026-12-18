# Dynamic Branch Predictor — Architecture, FSMs, & Jump Flow Guide

**Branch:** `bonus` (integrated from PR #18 `feat/dynamic-branch-predictor`, commit `5260119`, with 4 review fixes applied)  
**Core Files:** [bp_fsm.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/bp_fsm.vhd) · [branch_predictor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/branch_predictor.vhd) · [fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd) · [processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd)  
**Verification:** [tb_branch_predictor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/tb_branch_predictor.vhd) · [tb_bp_stress.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/tb_bp_stress.vhd) · [bp_stress.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/asm/bp_stress.asm)

---

## 1. Overview & Configuration Generics

The processor supports compile-time configurable **local dynamic branch prediction** (direct-mapped BTB + BHT) for conditional branches (`JZ`, `JN`, `JC`). Setting `ENABLE_DYNAMIC_BP => false` reverts cleanly to the static predict-not-taken baseline.

### Generics Exposed on [processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd#L8-L14)

| Generic | Default | Description |
| :--- | :---: | :--- |
| `ENABLE_DYNAMIC_BP` | `true` | `true` = dynamic BTB/BHT active; `false` = static not-taken baseline |
| `FSM_MODE` | `1` | Keeps the 2-bit hysteresis predictor active (`FSM_MODE = 1`, lecture FSM) |
| `BP_INDEX_BITS` | `5` | How many low bits of `PC` select the table row (`PC[4:0]` → `2^5 = 32` direct-mapped entries; the remaining upper `7` bits `PC[11:5]` are stored as the tag to avoid aliasing between different branches) |
| `BP_INIT_STATE` | `"01"` | Reset state per entry (`"01"` = Weakly Not Taken) |

### Per-Entry Table Layout (`32` Entries Default, `12`-Bit PC)

| Field | Width | Source / Meaning |
| :--- | :---: | :--- |
| `index` | `5` bits (`pc[4:0]`) | Selects 1 of `32` entries (not stored; implicit by row) |
| `valid_q` | `1` bit | `'0'` on `rst_eff`, set to `'1'` on first `EX2` branch update |
| `tags_q` | `7` bits (`pc[11:5]`) | Distinguishes aliasing addresses sharing the same 5-bit index |
| `targets_q` | `12` bits | Resolved branch target (`cond_target = ex1_ex2_imm`) |
| `states_q` | `2` bits | FSM state (`predict_o = state_i(1)`: `'1'` = Taken, `'0'` = Not Taken) |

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

### State Transition Table (`FSM_MODE = 1`)

| Current State | Meaning | Prediction (`MSB`) | On Taken (`1`) | On Not Taken (`0`) |
| :---: | :--- | :---: | :---: | :---: |
| `"00"` | Strongly Not Taken (`SNT`) | `0` (NT) | `"01"` (`WNT`) | `"00"` (`SNT`) |
| `"01"` *(init)* | Weakly Not Taken (`WNT`) | `0` (NT) | **`"11"` (`ST`)** | `"00"` (`SNT`) |
| `"10"` | Weakly Taken (`WT`) | `1` (T) | `"11"` (`ST`) | **`"00"` (`SNT`)** |
| `"11"` | Strongly Taken (`ST`) | `1` (T) | `"11"` (`ST`) | `"10"` (`WT`) |

---

## 3. BTB + BHT Lookup & Update Architecture ([branch_predictor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/branch_predictor.vhd))

- **Read path (combinational in `F1`):** Uses `pc_if = pc_f1` to index `valid_q`, `tags_q`, `targets_q`, and `states_q`. Outputs `pred_taken` and `pred_target` only on a valid tag hit.
- **Write path (synchronous in `EX2` on `rising_edge(clk)`):** Enabled by `bp_update_en` when a real conditional branch resolves in `EX2`. Writes `next_states(write_idx)`, sets `valid_q <= '1'`, and stores `update_pc` tag and `update_target`.

```mermaid
flowchart LR
    subgraph F1_Lookup["F1 Combinational Lookup"]
        PCF1["pc_if (pc_f1 12b)"] --> IDX_R["Index = pc_if[4:0]"]
        PCF1 --> TAG_R["Tag = pc_if[11:5]"]
        IDX_R --> BTB["BTB/BHT Table (32 Entries): valid_q, tags_q, targets_q, states_q"]
        BTB --> CMP{"valid = 1 AND tag match?"}
        TAG_R --> CMP
        CMP -- "Hit" --> POUT["pred_taken = state[1], pred_target = targets_q"]
        CMP -- "Miss" --> MISS["pred_taken = 0, pred_target = 0x000"]
    end

    subgraph EX2_Update["EX2 Synchronous Update"]
        UPC["update_pc (ex1_ex2_pc)"] --> IDX_W["write_idx = update_pc[4:0]"]
        UPC --> TAG_W["Tag = update_pc[11:5]"]
        UTK["update_taken (cond_jump_taken)"] --> FSM["32x bp_fsm (FSM_MODE)"]
        BTB --> FSM
        FSM --> NS["next_states[write_idx]"]
        UEN["update_en (bp_update_en)"] --> BTB
        IDX_W --> BTB
        TAG_W --> BTB
        NS --> BTB
        UTGT["update_target (cond_target)"] --> BTB
    end
```

---

## 4. How Every Jump & Branch Instruction Works Now

### 4.1 Control-Flow Instruction Summary

| Instruction(s) | Opcode / `FUNC` | Words | Where Resolved | Uses Dynamic BP? | Pipeline / Recovery Behavior |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **`JZ`, `JN`, `JC`** | `11100` / `000,010,100` | `2` | **`EX2`** *(predicted in `F1`/`F2`)* | **Yes** | Correct pred: **no flush** (tested CCR flag still cleared on Taken). Mispredict / target mismatch: flushes `F2..EX1/EX2`, holds `pc_q` 1 cycle (`recover_wait`). |
| **`JMP`** | `11100` / `110` | `2` | **`ID`** (early redirect) | No | Redirects `PC <= Mem.ReadData[11:0]` as soon as Word 2 arrives in `F2`; squashes `F2` only. |
| **`CALL`** | `11100` / `111` (`INT=0`) | `2` | **`ID`** (redirect) + **`EX2`/`MEM`** (push `PC+2`) | No | Redirects early in `ID`; `EX2` shared adder computes `PC + 2` for `MEM` stack push. |
| **`INT 0` / `INT 1`** | `11100` / `111` (`INT=1, HW=0`) | `1` | **`F2`/`ID`** (vector `M[2/3]`) + **`EX2`/`MEM`** (push `PC+1` + CCR) | No | `INT UNIT` steers `F1` to `M[2/3]`; target arrives in `F2` like Word 2. |
| **`HWINT`** *(internal)* | `11100` / `111` (`INT=1, HW=1`) | `1` | **`F2`/`ID`** (vector `M[1]`) + **`EX2`/`MEM`** (push `PC` + CCR) | No | Injected in `F2` on safe boundary; auto-retries if squashed before `EX2/MEM`. |
| **`RET` / `RTI`** | `01100` / `000,010` | `1` | **`MEM/WB`** (pipeline drain) | No | Drains younger instructions; redirects `PC <= Mem.ReadData[11:0]` (and `RTI` restores `CCR[2:0]`). |

### 4.2 Unified `fetch_stage` `pc_next` Priority Chain

```mermaid
flowchart TD
    START["Select pc_next (rising_edge clk, gated by pc_en)"] --> P1{"rst_eff = 1?"}
    P1 -- "Yes" --> MREAD["mem_read_data[11:0] (M[0] boot vector)"]
    P1 -- "No" --> P2{"cond_jump (branch_mispredict) = 1?"}
    P2 -- "Yes" --> CTGT["branch_recover_pc (cond_target or ex1_ex2_pc + 2)"]
    P2 -- "No" --> P3{"mem_wb_ret = 1?"}
    P3 -- "Yes" --> MREAD2["mem_read_data[11:0] (RET/RTI return PC)"]
    P3 -- "No" --> P4{"uncond_jump_call = 1?"}
    P4 -- "Yes" --> MREAD3["mem_read_data[11:0] (JMP/CALL/INT target)"]
    P4 -- "No" --> P5{"recover_wait (branch_recovery_pending) = 1?"}
    P5 -- "Yes" --> HOLD["pc_q (hold target 1 cycle while squashing)"]
    P5 -- "No" --> P6{"refetch = 1?"}
    P6 -- "Yes" --> RF["pc_f2 (replay stalled / SWAP word)"]
    P6 -- "No" --> P7{"bp_redirect_fire = 1?"}
    P7 -- "Yes" --> BP["bp_pred_target (from BTB)"]
    P7 -- "No" --> SEQ["pc_q + 1 (sequential fetch)"]
```

> **Note:** In [fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd#L65-L79), `P1`, `P3`, and `P4` collapse onto one shared `sel_mem_pc` mux leg (`rst_eff or ((not cond_jump) and (mem_wb_ret or uncond_jump_call))`). `bp_redirect_fire` is strictly gated so dynamic prediction **never** overrides a higher-priority redirect, `recover_wait`, `refetch`, `imm32_valid` (Word 2), `inject_hwint`, `is_swp`, `f2_invalid`, `f2_flush`, `ex2_mem_memory_op`, or `HLT`.

### 4.3 Conditional Branch Timing: All 4 Outcomes

#### Case 1 — Correct Not-Taken (`pred = 0`, `actual = 0`)
- `F1` predicts Not Taken (`0`) → `F2` fetches Word 2 → `PC` continues sequentially to `branch_pc + 2`.
- `EX2` sees `cond_jump_taken = 0 == bp_ex1ex2_taken_q = 0` → **`branch_mispredict = 0`**, no flush, **0 penalty**.

#### Case 2 — Correct Taken (`pred = 1`, `actual = 1`, `target match`)
- On Cycle `t`, `branch_pc` is in `F1`; `branch_predictor` hits with `pred_taken = 1, pred_target = T`.
- `bp_f2_taken_q = 1` latches into `F2` on Cycle `t+1` (when `branch_pc` is on `Mem.ReadData` entering `IF/ID`, and `F1` is fetching Word 2 at `branch_pc + 1`).
- On Cycle `t+1`, `bp_redirect_fire` fires → **`PC` jumps to `T` right after Word 2** (`bp_taken_applied = 1` recorded into `bp_ifid_taken_q`).
- When the branch reaches `EX2`, `cond_jump_taken = 1` and `cond_target = T` match the metadata → **`branch_mispredict = 0`** (no flush!), while `cond_jump_taken` still feeds `ex1_inst` (`ccr_reg`) so the **tested CCR flag is cleared** and `OUT.PORT` stays safe.

```mermaid
sequenceDiagram
    participant F1 as "F1 (PC)"
    participant F2 as "F2 (Mem.ReadData)"
    participant ID as "IF/ID (Decode)"
    participant EX2 as "EX2 (Resolve)"
    Note over F1: "Cycle t: pc=B, BTB Hit (pred=1, target=T)"
    F1->>F2: "Cycle t+1: B arrives; bp_f2_taken_q=1"
    Note over F1: "Cycle t+1: F1 fetches Word 2 (B+1), sets pc_next = T"
    F2->>ID: "Cycle t+2: B enters ID; bp_ifid_taken_q=bp_taken_applied=1"
    Note over F1: "Cycle t+2: F1 fetches target T (Word 2 in F2)"
    Note over EX2: "Cycle t+4: B resolves Taken to T == prediction"
    EX2-->>F1: "branch_mispredict = 0 (NO FLUSH, 0 extra penalty!)"
    EX2-->>EX2: "cond_jump_taken = 1 clears tested CCR flag"
```

#### Case 3 — Mispredicted Not-Taken → Taken (`pred = 0`, `actual = 1`)
- `EX2` raises `branch_mispredict = 1` with `branch_recover_pc = cond_target`.
- `branch_recovery_control = 1` flushes `F2` (`f2_flush_d`), `IF/ID`, `ID/EX1`, and `EX1/EX2`, and `F1` loads `cond_target`.
- Next cycle: `branch_recovery_pending = 1` asserts `recover_wait` (holds `pc_q = cond_target` for 1 cycle while the final squashed fetch drains) and keeps `branch_recovery_control = 1` so no wrong-path instruction slips in.

#### Case 4 — Mispredicted Taken → Not-Taken (or Target Mismatch)
- Typically happens on the **final exit iteration of a loop** (e.g., `JN loop` in [bp_stress.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/asm/bp_stress.asm)).
- `EX2` detects `cond_jump_taken /= bp_ex1ex2_taken_q` (or `cond_target /= bp_ex1ex2_target_q`), raises `branch_mispredict = 1`, and sets `branch_recover_pc = ex1_ex2_pc + 2` (exact fall-through past the 2-word branch).
- `branch_recovery_control` flushes the speculatively fetched extra loop iteration across `F2..EX1/EX2`, and `recover_wait` holds `ex1_ex2_pc + 2` for 1 cycle to guarantee the loop does not execute a duplicate iteration.

---

## 5. Prediction Metadata Pipeline & Hazard Guards

```mermaid
flowchart LR
    LK["F1: bp_lookup (taken, target)"] -- "pc_f2_en (clr: f2_flush_d or mem_op)" --> F2["bp_f2_q"]
    F2 -- "bp_taken_applied (from fetch_stage)" --> IFID["bp_ifid_q (if_id_en, clr: flush_if_id)"]
    IFID --> IDEX["bp_idex_q (clr: flush_id_ex1)"]
    IDEX --> EX12["bp_ex1ex2_q (clr: flush_ex1_ex2)"]
    EX12 --> CMP{"EX2 Compare vs cond_jump_taken & cond_target"}
    CMP -- "Mismatch" --> MIS["branch_mispredict -> branch_recovery_control"]
    CMP -- "Match" --> OK["No flush"]
```

### Critical Safety Rules
- **Two Separate Signals (`cond_jump_taken` vs. `branch_recovery_control`):**
  - `cond_jump_taken` drives `ex1_inst` (`ccr_reg` tested-flag clear and `out_port` guard) on **every** taken conditional branch—even when correctly predicted!
  - `branch_recovery_control` (`branch_mispredict or branch_recovery_pending`) drives `fetch_stage`, `decode_stage`, `hlt_fsm`, and `hazard_detection_unit` flushes—so correctly predicted taken branches **never** squash the pipeline.
- **Exact Redirect Confirmation (`bp_taken_applied`):** `bp_ifid_taken_q` only records `'1'` when `fetch_stage` actually steered `pc_next` to `bp_pred_target`. If a higher-priority event, `MemoryOP`, `HLT`, `SWAP`, `HWINT`, or `imm32_valid` blocked the prediction, `EX2` treats the branch as predicted Not Taken.
- **Safe Predictor Training (`bp_update_en`):** Updates on every committing conditional branch in `EX2` (`ex1_ex2_ex2 = '1'`, not in reset, and not being drained by an older `RET`/`RTI` in `EX2/MEM` or `MEM/WB`).

---

## 6. `bonus` Branch Review Audit (4 Bugs Found & Fixed)

During code review and simulation of merge `5260119` on `bonus`, 4 bugs were found and fixed in [fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd) and [processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd):

1. **Duplicate `pc_next` driver in [fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd) (CRITICAL — Merge Conflict Artifact):** Merge `1b3a83d` left both the branch-predictor `pc_next <= ...` and the collapsed Tier-1 `pc_next <= ...` active simultaneously, causing `U`/`X` contention on `pc_next` and failing `tb_bp_stress`, `m3_tb` (`1,217` errors), and `adversarial_processor_tb` (`6` failures). **Fix:** Unified into one single priority mux combining `sel_mem_pc`, `recover_wait`, `refetch`, and `bp_redirect_fire`.
2. **False-positive `bp_ifid_taken_q` when prediction was blocked:** `bp_ifid_taken_q` latched `bp_f2_taken_q` directly even when `EX2/MEM.MemoryOP`, `HLT`, `SWAP`, `HWINT`, `imm32_valid`, or a higher-priority redirect prevented `fetch_stage` from taking `bp_pred_target`. **Fix:** Added `bp_taken_applied` output from `fetch_stage` and latched it into `bp_ifid_taken_q`.
3. **Over-gated `bp_update_en` in [processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd):** Younger-stage signals (`hlt_halted`, `inject_hwint`, `is_int`, `uncond_jump_call`) blocked older `EX2` branches from training the BTB/BHT. **Fix:** Removed those 4 younger-stage gates, keeping only `ex1_ex2_ex2 and rst_eff_n and (not ex2_mem_ret_rti) and (not mem_wb_ret_rti)`.
4. **Off-by-one `bp_f2_taken_q` invalidation:** `bp_meta_proc` cleared `bp_f2_taken_q` using the *previous* cycle's `f2_invalid` instead of the *next* F2 cycle's invalidation (`f2_flush_d = '1' or ex2_mem_memory_op = '1'`). **Fix:** Switched the clear condition to `f2_flush_d = '1' or ex2_mem_memory_op = '1'`.

---

## 7. Verification Results (Post-Fix)

### Benchmark Results (`FSM_MODE = 1`, `BP_INDEX_BITS = 5`, `BP_INIT_STATE = "01"`)

| Benchmark | Static Cycles | Dynamic Cycles | Cycles Saved | Flushes / Mispredicts | Verified |
| :--- | :---: | :---: | :---: | :---: | :--- |
| [TestCases/TestCases/BranchPrediction.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/TestCases/TestCases/BranchPrediction.asm) *(Loop 1: `JZ` NT×10, T×1; Loop 2: `JZ` T×7, NT×1)* | **`194`** | **`182`** | **`-12` cycles (`-6.2%`)** | **`8` → `3`** (`-5` flushes; `7` BP redirects) | `19/19` `OUT` match (`0x4..0x800, 0x6..0x301`) |
| [asm/bp_stress.asm](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/asm/bp_stress.asm) *(12-iteration loop, `JN` T×11, NT×1)* | **`89`** | **`64`** | **`-25` cycles (`-28.1%`)** | — | `R1 = 12` (`0xC`) |

### Full ModelSim Regression (`21 / 21` Dynamic + `4 / 4` Static Passed, `0` Errors)
- **Compile:** `vcom -93 -work work src/fetch_stage.vhd src/processor.vhd` — `Errors: 0, Warnings: 0`.
- **Dynamic Mode (`21` entities):** All 12 unit TBs, all 3 adversarial RTL TBs (`adv_hlt_tb`, `adv_int_tb`, `adv_rst_tb`), `tb_branch_predictor`, `tb_bp_stress` (`static=89 dynamic=64`), `m1_tb`, `m2_tb`, `m3_tb`, and `adversarial_processor_tb` (`0 functional failures, U/X warnings=1`) — **all `PASS`, `Errors: 0`**.
- **Static Mode (`-gENABLE_DYNAMIC_BP=false`, `4` full-processor entities):** `m1_tb`, `m2_tb`, `m3_tb`, and `adversarial_processor_tb` (`0 functional failures, U/X warnings=1`) — **all `PASS`, `Errors: 0`**.
