# Area & Timing Optimization Report — 6-Stage Pipelined Processor

**Target Device:** Altera/Intel Cyclone V `5CSEMA5F31C6` (Quartus Prime 20.1.1 Build 720 SJ Lite Edition)  
**Top-Level Entity:** `processor` ([src/processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd))  
**Active Configuration:** **H1 (MLAB `register_file`) + H2 (ALU Factoring) + M1/Tier 1 `#1–#7` + M2 (3-bit `m_code`)**, **`0` DSPs (`#9` Reverted)**  
**Original Phase 2 Baseline:** Commit `083d4e3` (`640` ALMs, `805` FFs) · **Pure-FF Checkpoint:** `d44d017` (`591` ALMs, `750` FFs)

---

## 1. Executive Summary (Current Active Build)

All optimization work across this session preserved **100% functional equivalence** across all 29 programmer instructions, `MOVS`, `HWINT`, and `RST_FSM`, while keeping `EX1` and `EX2` strictly separate, `0` inferred latches, `0` DSP blocks, and strictly `16` M10K blocks (`131,072` bits = main RAM only).

| Metric | Phase 2 Baseline (`083d4e3`) | Pure-FF Mid-Point (`d44d017`) | **Active Build (Tier 1 + MLAB, `0` DSP)** | Delta vs. Baseline (`083d4e3`) |
| :--- | :---: | :---: | :---: | :---: |
| **Logic Utilization (ALMs)** | `640 / 32,070` (`2%`) | `591 / 32,070` (`2%`) | **`456 / 32,070` (`1%`)** | **`-184` ALMs (`-28.8%`)** |
| **Total Registers (FFs)** | `805` (`765` + `40` dup) | `750` (`721` + `29` dup) | **`415`** (`383` fabric + `32` I/O) | **`-390` FFs (`-48.4%`)** |
| **Combinational ALUTs** | `818` | `798` (`135` route-thrus) | **`603`** (`84` route-thrus) | **`-215` ALUTs (`-26.3%`)** |
| **Router-Duplicated FFs** | `40` | `29` | **`0`** | **`-40` FFs** |
| **M10K RAM Blocks / Bits** | `16` (`131,072` bits) | `17` (`131,108` bits) | **`16`** (`131,072` bits) | Main RAM only |
| **MLAB Bits / Memory ALMs** | `0` / `0` | `0` / `0` | **`512` bits (`40.0` ALMs)** | Dual 8×32 `altdpram` |
| **DSP Blocks / Latches** | `0` / `0` | `0` / `0` | **`0` / `0`** | Preserved (`#9` reverted) |

---

## 2. Register Count Reconciliation: Why `415` Now vs. `489` in Phase 1

In Phase 1 ([pipeline_registers.md](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/docs/pipeline_registers.md#L245-L255), [phase1.tex](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/docs/phase1.tex#L1072)), the sequential state total was **`489` FFs** (`458` inter-stage + `31` standalone). That Phase 1 figure explicitly **excluded** the Register File (`8 × 32 = 256` bits), M10K Memory, and the `out_port[31:0]` output register (`32` bits). Quartus `Total registers` counts **all** flip-flops in the synthesized chip.

Starting from Phase 1's **`489`** bits, our optimizations removed/pruned **`120` FFs** (`-> 369`) while Quartus includes **`+46` FFs** for `out_port` (`+32` I/O) and MLAB control/address overhead (`+14` fabric), landing on **`489 - 120 + 46 = 415`**:

### 2.1 Breakdown of the `-120` Removed / Pruned FFs
- **`M2` (`-12` FFs):** Binary-encoded the 7-bit `M` control bundle into 3-bit `m_code` across `ID/EX1` (`-4`), `EX1/EX2` (`-4`), and `EX2/MEM` (`-4`).
- **Tier 1 `#4` (`-20` FFs):** Shared `id_ex1.read_data2` with 32-bit `Imm32` and shrunk `id_ex1.imm` from `32` bits down to `12` bits (`134 -> 114`).
- **Tier 1 `#3` (`-64` FFs):** Passed `STD`/`PUSH` store data via `calc_value`, deleting the 32-bit `read_data2` pipeline register from both `EX1/EX2` (`-32`, `113 -> 81`) and `EX2/MEM` (`-32`).
- **Tier 1 `#5` (`-12` FFs):** Moved `CALL`/`INT`/`HWINT` saved-PC arithmetic into `EX2`'s existing 12-bit adder (`calc_addr`), deleting `12`-bit `pc` from `EX2/MEM` (`102 - 32 - 12 = 58`).
- **Quartus Dead-Bit Pruning (`-12` FFs):** `if_id_reg` declares `44` bits (`32`-bit instruction + `12`-bit `PC`), and Quartus automatically prunes the `12` unread `RESERVED[17:6]` instruction bits (`44 -> 32` fitted FFs; bit `5` `IDX` is kept for `INT 0/1`).

### 2.2 Breakdown of the `+46` FFs Not in Phase 1's `489`
- **`out_port[31:0]` (`+32` I/O FFs):** Registered `OUT.PORT` in [execute1_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute1_stage.vhd#L143-L152) (excluded from Phase 1's `489`), packed directly into Cyclone V I/O cell registers via `#2` (`FAST_OUTPUT_REGISTER ON`).
- **MLAB `register_file` Overhead (`+14` fabric FFs instead of `+256`):** Because the `8×32`-bit GPR array itself lives in **`512` MLAB memory bits (`40.0` memory ALMs)** rather than flip-flops, `register_file` only needs **`8` FFs** for the async-reset `reg_written[7:0]` zero-mask plus **`6` FFs** (`3 + 3`) for the internal `altdpram` `rdaddr_reg[2:0]` registers on `regs` and `regs_b`. *(With pure-FF GPRs instead of MLAB, total FFs = `415 - 14 + 256 = 657`.)*

### 2.3 Bit-for-Bit Entity Verification (`489` Phase 1 -> `415` Current Fit)

| Register Group | Phase 1 Spec | Current Fitted FFs | Delta | Cause |
| :--- | :---: | :---: | :---: | :--- |
| `pc_f2_reg` (`PC_F2` + `F2_Flush`) | `13` | `13` | `0` | Unchanged |
| `if_id_reg` (`Instruction` + `PC`) | `44` | `32` | `-12` | Quartus prunes unused `RESERVED[17:6]` |
| `id_ex1_reg` | `138` | `114` | `-24` | `M2` (`-4`) + `#4` (`-20`) |
| `ex1_ex2_reg` | `117` | `81` | `-36` | `M2` (`-4`) + `#3` (`-32`) |
| `ex2_mem_reg` | `106` | `58` | `-48` | `M2` (`-4`) + `#3` (`-32`) + `#5` (`-12`) |
| `mem_wb_reg` | `40` | `40` | `0` | Unchanged |
| **Inter-Stage Subtotal** | **`458`** | **`338`** | **`-120`** | |
| Standalone (`PC` `12` + `SP` `12` + `CCR` `3` + `INT` `1` + `HLT` `1` + `RST` `2`) | **`31`** | **`31`** | **`0`** | Identical |
| `execute1_stage.out_port_q` | *(excluded)* | **`32`** (`I/O`) | `+32` | Included in Quartus FFs; packed in IOE (`#2`) |
| `register_file` (`reg_written` `8` + `rdaddr_reg` `3+3`) | *(excluded)* | **`14`** | `+14` | 8×32 data in `512` MLAB bits (`40` mem ALMs) |
| **Grand Total** | **`489`** *(subset)* | **`415`** (`383 + 32`) | **`-74` net** | `489 - 120 + 32 + 14 = 415` |

---

## 3. Complete Chronological Optimization History (Every Decision in This Chat)

| Step | Commit / State | Optimization / Experiment | ALMs (`%`) | Total FFs (`Fabric + I/O`) | ALUTs | M10Ks (`Bits`) | MLAB Bits | DSPs | Slow 85C Fmax | Status |
| :---: | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **0** | `083d4e3` | Phase 2 baseline (pure-FF, unfactored ALU) | `640` (`2%`) | `805` (`765 + 40` dup) | `818` | `16` (`131,072`) | `0` | `0` | — | Baseline |
| **1** | `62c6998` pt 1 | `+ H1` (Dual-MLAB `register_file` + `reg_written`) | `494` (`2%`) | `559` (`523 + 36` dup) | `631` | `16` (`131,072`) | `512` | `0` | `88.67 MHz` | Merged in `62c6998` |
| **2** | `62c6998` pt 2 | `+ H2` (ALU `sum34` + 5-stage shifter factoring) | `492` (`2%`) | `555` (`523 + 32` dup) | `646` | `16` (`131,072`) | `512` | `0` | — | Merged in `62c6998` |
| **3** | `62c6998` | `+ M1` (Quartus `AREA` optimization settings) | `454` (`1%`) | `533` | `611` | `17` (`131,108`) | `512` | `0` | — | Committed (`62c6998`) |
| **4** | `0957704` | `+ M2` (Binary 3-bit `m_code` bundle) | `463` (`1%`) | `518` (`479 + 39` dup) | `615` | `17` (`131,108`) | `512` | `0` | `88.67 MHz` | Committed (`0957704`) |
| **5a** | *(trial)* | Power-up zero init on MLAB `regs`/`regs_b` | `463` (`1%`) | `518` | — | `17` (`131,108`) | `512` | `0` | — | Tested (`0` area cost) |
| **5b** | *(trial)* | Drop `ramstyle` attribute (let Quartus pick M10K) | `419` (`1%`) | `503` | — | `19` (`131,620`) | `0` | `0` | `91.81 MHz` | **Rejected** (`+2` M10Ks) |
| **6** | `d44d017` | Revert `H1` -> Pure-FF `register_file` | `591` (`2%`) | `750` (`721 + 29` dup) | `798` | `17` (`131,108`) | `0` | `0` | — | Superseded by step 9 |
| **7** | `0db487d` | **Config T1** (Tier 1 `#1–#7`, Pure-FF, `0` DSP) | `555` (`2%`) | `657` (`625 + 32` I/O) | `779` | `16` (`131,072`) | `0` | `0` | `86.53 MHz` | Committed (`0db487d`) |
| **7a** | *(Expt 1)* | Roll back `#4` (separate 32-bit `id_ex1_imm32`) | `567` (`2%`) | `677` (`645 + 32` I/O) | `782` | `16` (`131,072`) | `0` | `0` | `82.15 MHz` | **Rejected** (`+12` ALMs) |
| **7b** | *(Expt 2)* | `#8` (Direct 6-bit `M` bundle vs 3-bit `m_code`) | `556` (`2%`) | `666` (`634 + 32` I/O) | `774` | `16` (`131,072`) | `0` | `0` | `84.62 MHz` | **Rejected** (`+1` ALM, `+9` FFs) |
| **8** | `d75b6e7` | Tier 2 `#9` (32×32 DSP shifter, Pure-FF) | `519` (`2%`) | `657` (`625 + 32` I/O) | `759` | `16` (`131,072`) | `0` | `3` | `62.6 MHz` | Reverted (DSP removed) |
| **9** | `2fb05d1` / `7cc67c0` | Tier 1 + `#9` DSP + `H1` MLAB RegFile | `410` (`1%`) | `415` (`383 + 32` I/O) | `581` | `16` (`131,072`) | `512` | `3` | `61.8 MHz` | `#9` later reverted |
| **10** | **Working Tree** | **Tier 1 + MLAB RegFile, `#9` DSP Reverted** | **`456` (`1%`)** | **`415` (`383 + 32` I/O)** | **`603`** | **`16` (`131,072`)** | **`512`** | **`0`** | *STA pending* | **Active Build** |

---

## 4. Detailed Summary of Applied Optimizations

### Core Datapath & Memory Optimizations (`H1`, `H2`, `M1`, `M2`)
- **`H1` — Dual-MLAB Register File ([src/register_file.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/register_file.vhd)):**
  - Replaced `8×32` flip-flop storage with two Cyclone V MLAB arrays (`regs`, `regs_b` with `ramstyle = "MLAB, no_rw_check"`, `falling_edge(clk)` write, no reset) plus an 8-bit async active-low reset `reg_written` validity mask (`read_data = 0` after reset until first write).
  - Eliminated `256` GPR storage FFs at a cost of `14` FFs (`8` `reg_written` + `6` `altdpram` `rdaddr_reg`) and `512` MLAB bits (`40.0` memory ALMs), saving `~64–124` net ALMs in `register_file` and shrinking downstream `decode_stage` muxing.
- **`H2` — Factored ALU ([src/alu.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/alu.vhd)):**
  - Unified `ADD`/`SUB`/`INC` into a single 2-operand 34-bit adder (`sum34`) with folded carry-in `cin`, replaced inferred variable shifts with an explicit 5-stage 33-bit reversible barrel shifter (`sh_s0..sh_s5`), factored `AND`/`NOT`/`PASS B` into `logic_pass_b`, and folded `SHR` output reversal into the final 4:1 `res_i` mux.
- **`M1` — Initial QSF Area Directives ([quartus/processor.qsf](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.qsf)):**
  - Enabled `OPTIMIZATION_TECHNIQUE AREA`, `AUTO_RESOURCE_SHARING ON`, `FITTER_EFFORT "STANDARD FIT"`, and `NUM_PARALLEL_PROCESSORS 4`.
- **`M2` — Binary-Encoded 3-Bit `M` Control Bundle ([src/decode_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/decode_stage.vhd), [src/memory_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/memory_stage.vhd), [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd)):**
  - Encoded the 7-bit `M` bundle (`000=NONE`, `001=LDD`, `010=STD`, `011=POP`, `100=PUSH`, `101=RET/RTI`, `110=CALL`, `111=INT/HWINT`), saving `12` pipeline FFs and keeping `"000"` = bubble/NOP.

### Tier 1 Pure-Logic Optimizations (`#1–#7`, Config T1)
- **`#1` — 50 MHz SDC & Aggressive Area QSF ([quartus/processor.sdc](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.sdc), [quartus/processor.qsf](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.qsf)):**
  - Added `create_clock -name clk -period 20.000 [get_ports {clk}]` + `derive_clock_uncertainty`, plus `OPTIMIZATION_MODE "AGGRESSIVE AREA"`, `ALLOW_REGISTER_DUPLICATION OFF`, `ROUTER_REGISTER_DUPLICATION OFF`, `REMOVE_REDUNDANT_LOGIC_CELLS ON`, and `MUX_RESTRUCTURE ON` — eliminating all `29–40` router-duplicated FFs caused by Quartus's unconstrained 1 GHz default target.
- **`#2` — Fast I/O Output Registers for `out_port` ([quartus/processor.qsf](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.qsf)):**
  - `set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to out_port[*]` moves all `32` FFs of `out_port_q` into Cyclone V I/O pad cells (`execute1_stage` fabric FFs `35 -> 3`).
- **`#3` — Share `calc_value` for `STD`/`PUSH` Store Data ([src/decode_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/decode_stage.vhd), [src/execute1_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute1_stage.vhd), [src/memory_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/memory_stage.vhd), [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd)):**
  - Forces `ex1_func = "111"` (`PASS B`) on `STD`/`PUSH` so store data travels through `calc_value`, deleting the 32-bit `read_data2` register from `ex1_ex2_reg` and `ex2_mem_reg` (`-64` FFs).
- **`#4` — Share `id_ex1_read_data2` with `Imm32` + 12-Bit `id_imm12` ([src/decode_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/decode_stage.vhd), [src/execute1_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute1_stage.vhd), [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd)):**
  - Muxes `f2_imm32` onto `id_read_data2` for `LDM`/`IADD`/`SHL`/`SHR`, suppresses Port B forwarding in `EX1`, and narrows `id_ex1_reg.imm` from `32` to `12` bits (`id_ex1_reg` `134 -> 114` FFs). Proved by Experiment 1 to save `-12` ALMs, `-20` FFs, and gain `+4.38 MHz`.
- **`#5` — Share `EX2` 12-Bit Adder for `CALL`/`INT`/`HWINT` Saved PC ([src/execute2_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute2_stage.vhd), [src/memory_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/memory_stage.vhd), [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd), [do_files/wave.do](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/do_files/wave.do), TBs):**
  - Reuses `execute2_stage`'s 12-bit EA adder (`calc_addr`) to compute `PC + {2|1|0}`, deleting the `memory_stage` adder and dropping `ex2_mem_pc` (`-12` FFs). Shortening the `PC` shift chain from 3 stages to 2 also eliminated Quartus's 17th `altshift_taps` M10K (`17 -> 16` M10Ks, `131,108 -> 131,072` bits). Testbench monitors in [m2_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m2_tb.vhd), [m3_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m3_tb.vhd), and [adversarial_processor_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/adversarial_processor_tb.vhd) delay `ex1_ex2_pc` by 1 cycle locally to preserve cycle-accurate assertions without RTL FFs.
- **`#6` — Unified `next_ccr` Next-State Logic ([src/ccr_reg.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/ccr_reg.vhd)):**
  - Replaced 3 split clock enables (`z_en`/`n_en`/`c_en`) with unified per-bit `next_ccr` priority expressions.
- **`#7` — Flattened `fetch_stage` Next-PC & F2 Instruction Mux ([src/fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd)):**
  - Consolidated `rst_eff`, `mem_wb_ret`, and `uncond_jump_call` onto a single `sel_mem_pc` leg and flattened the `F2` priority mux.

---

## 5. Rejected, Reverted, and Deferred Decisions

- **Rejected Architecture Change — Merging `EX1` and `EX2`:** Explicitly vetoed to preserve the mandatory 6-stage pipeline architecture (`EX1` and `EX2` remain separate stages).
- **Rejected Experiment 5b — Removing `ramstyle` on `register_file`:** Saved `44` ALMs (`463 -> 419`) vs `M2`, but caused Quartus to infer `2` extra M10K `altsyncram` blocks (`19` total M10Ks).
- **Rejected Experiment 1 (Rollback `#4`) & Experiment 2 (`#8` Direct 6-Bit `M`):** On the Tier 1 Pure-FF build (`555` ALMs), rolling back `#4` cost `+12` ALMs (`567`) and `-4.38 MHz`, while replacing 3-bit `m_code` with 6-bit direct `M` cost `+1` ALM (`556`), `+9` FFs (`666`), and `-1.91 MHz`.
- **Reverted Tier 2 `#9` — Unified 32×32 DSP Barrel Shifter (`d75b6e7` -> reverted in [src/alu.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/alu.vhd)):** Saved `36` ALMs on pure-FF (`555 -> 519`) and `46` ALMs with MLAB (`456 -> 410`) at the cost of `3 / 87` DSP blocks and `-24.7 MHz` Fmax (`86.53 -> 61.8 MHz`); reverted to keep **`0` DSP blocks**.
- **Skipped Tier 2 `#10` — DSP 33-Bit Adder (`sum34`):** Max `~10–17` ALM ceiling, requires non-idiomatic `keep` multiply-by-1 workaround or non-portable `cyclonev_mac` primitive, and uses extra DSPs.
- **Deferred Pure-Logic Tier 3 Candidates (`0` DSPs, if further ALM cuts are wanted later):**
  - **`#11` (Est. `-25 to -45` ALMs):** Fold `AND`/`NOT`/`PASS B` into Cyclone V Arithmetic-Mode `sum34` LUT pre-inputs (`alu` 6:1 result mux `->` 3:1).
  - **`#13` (Est. `-10 to -18` ALMs, `-24` FFs):** Share mutually exclusive `PC` and `imm[11:0]` through `id_ex1_reg` and `ex1_ex2_reg`.
  - **`#14` (Est. `-3 to -10` ALMs):** Enable `ADV_NETLIST_OPT_SYNTH_WYSIWYG_REMAP ON` in `processor.qsf`.

---

## 6. Per-Entity Resource Breakdown (Current Active `456`-ALM / `415`-FF Build)

Extracted from [quartus/output_files/processor.fit.rpt](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/output_files/processor.fit.rpt#L1605-L1634) (`Fri Dec 18 17:46:14 2026`):

| Compilation Hierarchy Node | ALMs Needed | Mem ALMs | Comb. ALUTs | Fabric FFs | I/O FFs | M10Ks (`Bits`) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`processor` (Top Total)** | **`456.0`** (`0.5` self) | **`40.0`** | **`603`** (`1` self) | **`383`** (`0` self) | **`32`** | **`16`** (`131,072`) |
| `execute1_stage:ex1_inst` | `207.2` (`61.2` self) | `0.0` | `326` (`106` self) | `3` (`0` self) | `0` | `0` |
| &nbsp;&nbsp;↳ `alu:alu_inst` | `130.2` | `0.0` | `200` | `0` | `0` | `0` |
| &nbsp;&nbsp;↳ `ccr_reg:ccr_inst` | `15.8` | `0.0` | `20` | `3` | `0` | `0` |
| `register_file:reg_file_inst` | `48.8` (`7.3` self) | `40.0` | `12` (`12` self) | `14` (`8` self) | `0` | `0` |
| &nbsp;&nbsp;↳ `altdpram:regs_rtl_0` / `regs_b_rtl_0` | `20.8` + `20.8` | `20.0` + `20.0` | `0` + `0` | `3` + `3` | `0` | `0` |
| `id_ex1_reg:id_ex1_inst` | `39.7` | `0.0` | `7` | `114` | `0` | `0` |
| `fetch_stage:fetch_inst` | `37.2` | `0.0` | `65` | `12` | `0` | `0` |
| `ex1_ex2_reg:ex1_ex2_inst` | `22.7` | `0.0` | `7` | `81` | `0` | `0` |
| `ex2_mem_reg:ex2_mem_inst` | `16.6` | `0.0` | `0` | `58` | `0` | `0` |
| `memory_stage:mem_stage_inst` | `16.0` (`7.0` self) | `0.0` | `59` (`35` self) | `12` (`0` self) | `0` | `0` |
| &nbsp;&nbsp;↳ `sp_unit:sp_inst` | `9.0` | `0.0` | `24` | `12` | `0` | `0` |
| `if_id_reg:if_id_inst` | `13.5` | `0.0` | `16` | `32` | `0` | `0` |
| `mem_wb_reg:mem_wb_inst` | `12.2` | `0.0` | `0` | `40` | `0` | `0` |
| `writeback_stage:wb_inst` | `10.0` | `0.0` | `32` | `0` | `0` | `0` |
| `hazard_detection_unit:hdu_inst` | `8.5` | `0.0` | `19` | `0` | `0` | `0` |
| `decode_stage:decode_inst` | `4.7` | `0.0` | `11` | `0` | `0` | `0` |
| `execute2_stage:ex2_inst` | `4.7` | `0.0` | `17` | `0` | `0` | `0` |
| `pc_f2_reg:pc_f2_inst` | `4.2` | `0.0` | `1` | `13` | `0` | `0` |
| `control_unit:cu_inst` | `2.8` | `0.0` | `11` | `0` | `0` | `0` |
| `forwarding_unit:fwd_inst` | `2.7` | `0.0` | `12` | `0` | `0` | `0` |
| `int_unit:int_inst` | `1.6` | `0.0` | `4` | `1` | `0` | `0` |
| `hlt_fsm:hlt_inst` | `1.1` | `0.0` | `2` | `1` | `0` | `0` |
| `rst_fsm:rst_fsm_inst` | `0.3` | `0.0` | `1` | `2` | `0` | `0` |
| `memory:mem_inst` (`altsyncram`) | `0.0` | `0.0` | `0` | `0` | `0` | `16` (`131,072`) |

---

## 7. Timing & Verification Status

### Quartus Status
- **Map & Fitter (`17:44:28` / `17:46:15` — Current `456`-ALM / `415`-FF / `0`-DSP Build):** `0` errors, `456` ALMs (`40` memory ALMs), `415` registers (`383` fabric + `32` I/O, `0` routing-opt duplicated FFs), `512` MLAB bits, `16` M10Ks (`131,072` bits), `0` DSP blocks.
- **Timing Analysis (`processor.sta.rpt`):** `processor.sta.rpt` on disk (`17:21:26`) has not yet been re-run after reverting `#9` DSP at `17:41`. Prior measured STA corners on the non-DSP Config T1 (`86.53 MHz`, `+4.491 ns` setup / `+0.368 ns` hold) and MLAB+DSP (`61.8 MHz`, `+3.820 ns` setup / `+0.277 ns` hold) passed `50 MHz` (`20.000 ns`) with zero TNS across all four PVT corners.

### ModelSim Verification (Post-DSP Removal — Active Working Tree)
All **19 / 19** testbench entities across `17` files compiled (`vcom -93` / `vcom -2008`, `0` compile errors/warnings) and passed:
- **12 Unit TBs:** `alu_tb` (`ALU TESTBENCH PASSED`), `ccr_reg_tb`, `control_unit_tb`, `forwarding_unit_tb`, `hazard_detection_unit_tb`, `hlt_fsm_tb`, `int_unit_tb`, `memory_tb`, `pipeline_regs_tb`, `register_file_tb`, `rst_fsm_tb`, `sp_unit_tb` — `Errors: 0`.
- **3 Adversarial RTL TBs ([adversarial_rtl_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/adversarial_rtl_tb.vhd)):** `adv_hlt_tb`, `adv_int_tb`, `adv_rst_tb` — `Errors: 0`.
- **4 Full-Processor TBs:** [m1_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m1_tb.vhd), [m2_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m2_tb.vhd), [m3_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m3_tb.vhd) (`ALL TESTS PASSED`, `Errors: 0`), and [adversarial_processor_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/adversarial_processor_tb.vhd) (`0 functional failures, U/X warnings=1`).
