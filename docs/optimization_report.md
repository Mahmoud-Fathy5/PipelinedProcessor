# Area & Timing Optimization Report — 6-Stage Pipelined Processor

**Target Device:** Altera/Intel Cyclone V `5CSEMA5F31C6` (Quartus Prime 20.1.1 Build 720 SJ Lite Edition)  
**Top-Level Entity:** `processor` ([src/processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd))  
**Baseline Reference:** Commit `d44d017` (pure flip-flop `register_file`, post-H2/M2)  
**Selected Configuration:** **Config T1** (Optimizations `#1–#7` + binary-encoded 3-bit `M` bundle)

---

## 1. Executive Summary & Design Constraints

All optimizations were carried out under strict architectural and grading constraints—with **zero functional or cycle-accurate ISA changes** across all 29 programmer instructions, `MOVS`, `HWINT`, and `RST_FSM`:

- **Pure Flip-Flop Register File (`0` MLABs):** `register_file` uses dedicated fabric flip-flops so Quartus does not infer secondary memory blocks.
- **Strict 6-Stage Pipeline Separation:** `IF1` (`PC` / `PC_F2`), `IF2`, `ID`, `EX1`, `EX2`, `MEM`, and `WB` (specifically keeping `EX1` and `EX2` as distinct pipeline stages).
- **`0` DSP Blocks & `0` Inferred Latches:** Pure logic / LUT-based ALU barrel shifter and combinational control.
- **Main Memory Only (`16` M10K Blocks):** Strictly `131,072` block memory bits (`16` M10Ks) for the 4096×32 unified RAM; spurious pipeline shift-register M10K inference (`altshift_taps`) eliminated.

### Headline Results (`d44d017` Baseline -> Config T1)

| Metric | Pre-Tier-1 (`d44d017`) | Config T1 (Current) | Delta |
| :--- | :---: | :---: | :---: |
| **Logic Utilization (ALMs)** | `591 / 32,070` (`2%`) | **`555 / 32,070`** (`2%`) | **`-36` ALMs (`-6.1%`)** |
| **Total Registers (FFs)** | `750` (`750` fabric + `0` I/O) | **`657`** (`625` fabric + `32` I/O) | **`-93` FFs (`-12.4%`)** |
| **Combinational ALUTs** | `798` (`135` route-throughs) | **`779`** (`96` route-throughs) | **`-19` ALUTs (`-39` route-thrus)** |
| **Router-Duplicated FFs** | `29` | **`0`** | **`-29` FFs** |
| **M10K Blocks / Bits** | `17` (`131,108` bits) | **`16`** (`131,072` bits) | **`-1` M10K (`-36` bits)** |
| **MLABs / DSPs / Latches** | `0` / `0` / `0` | **`0` / `0` / `0`** | Preserved |
| **Slow 1100mV 85C Fmax** | Unconstrained (`1.0 ns` target fail) | **`86.53 MHz`** | Timing clean (`50 MHz` SDC) |
| **50 MHz Worst Slack (Setup / Hold)** | — | **`+4.491 ns` / `+0.368 ns`** | `0.000 ns` TNS |

---

## 2. Prior Optimization History (Committed)

Three earlier optimization commits establish the starting point for Config T1:

1. **`62c6998` — ALU Factoring (`H2`), Quartus Area Settings (`M1`), and MLAB Register File (`H1`):**
   - Factored [src/alu.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/alu.vhd) around a shared 34-bit adder (`sum34`), a 5-stage barrel shifter, unified `logic_pass_b` muxing, and a 4:1 result selector (`res_i`).
   - Added baseline area flags in [quartus/processor.qsf](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.qsf) (`OPTIMIZATION_TECHNIQUE AREA`, `AUTO_RESOURCE_SHARING ON`, `FITTER_EFFORT "STANDARD FIT"`).
2. **`0957704` — Binary-Encoded 3-Bit `M` Control Bundle (`M2`):**
   - Replaced wide discrete `MEM` control signals with a 3-bit encoded bundle (`000=NONE`, `001=LDD`, `010=STD`, `011=POP`, `100=PUSH`, `101=RET/RTI`, `110=CALL`, `111=INT/HWINT`) across [src/decode_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/decode_stage.vhd), [src/memory_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/memory_stage.vhd), [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd), [src/processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd), and testbenches.
3. **`d44d017` — Revert MLAB Register File (`H1`) to Pure Flip-Flops:**
   - Removed MLAB synthesis attributes from [src/register_file.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/register_file.vhd) so all 8×32-bit GPRs map cleanly to pure flip-flops (`0` MLABs). This produced the `591`-ALM, `750`-FF, `17`-M10K pure-FF baseline.

---

## 3. Applied Tier 1 Optimizations (`#1–#7`, Config T1)

### `#1` — 50 MHz SDC Timing Constraint & Aggressive Area QSF
- **Files:** [quartus/processor.sdc](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.sdc), [quartus/processor.qsf](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.qsf)
- **Change:** Created `processor.sdc` (`create_clock -name clk -period 20.000 [get_ports {clk}]` and `derive_clock_uncertainty`) and enabled `OPTIMIZATION_MODE "AGGRESSIVE AREA"`, `ALLOW_REGISTER_DUPLICATION OFF`, `ROUTER_REGISTER_DUPLICATION OFF`, `REMOVE_REDUNDANT_LOGIC_CELLS ON`, and `MUX_RESTRUCTURE ON`.
- **Effect:** Eliminated `29` routing-optimization duplicate registers that Quartus previously inserted when optimizing against an unconstrained `1.0 ns` (1 GHz) default clock target.

### `#2` — Fast Output Register Packing for `out_port`
- **File:** [quartus/processor.qsf](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.qsf)
- **Change:** Added `set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to out_port[*]`.
- **Effect:** Packed the 32-bit registered `OUT.PORT` flip-flops into Cyclone V I/O cell registers (`32` I/O registers; `execute1_stage` fabric FFs dropped from `35` to `3`).

### `#3` — Reuse `calc_value` for `STD`/`PUSH` Store Data
- **Files:** [src/decode_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/decode_stage.vhd), [src/execute1_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute1_stage.vhd), [src/memory_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/memory_stage.vhd), [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd), [src/processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd)
- **Change:** `STD` and `PUSH` do not write back an ALU result, so `decode_stage` sets `ex1_func <= "111"` (`is_store_data`) so `alu` passes Port B (`FwdB`) straight through `calc_value` into `ex1_ex2_reg` and `ex2_mem_reg`, where `memory_stage` reads `store_data` from `ex2_mem_calc_value`. Also simplified `out_port_q` in `execute1_stage` to capture `alu_b`.
- **Effect:** Removed the entire 32-bit `read_data2` pipeline register from both `ex1_ex2_reg` and `ex2_mem_reg` (`-64` declared pipeline FFs).

### `#4` — Share `id_ex1_read_data2` with 32-Bit `Imm32` + Narrow 12-Bit `id_imm12`
- **Files:** [src/decode_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/decode_stage.vhd), [src/execute1_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute1_stage.vhd), [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd), [src/processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd)
- **Change:** In `decode_stage`, `is_alu_imm` (`alu_src` on ALU-class opcode) muxes `f2_imm32` onto `id_read_data2` before `id_ex1_reg`, while only the 12-bit slice `id_imm12 <= f2_imm32(11 downto 0)` (needed for `LDD`/`STD` offsets and branches in `EX2`) crosses `id_ex1_reg`. In `execute1_stage`, `alu_src = '1'` suppresses Port B forwarding (`fwd_b_eff <= "00"`), reducing the EX1 Port B input selector from a 3-way priority mux to `in_port` vs `fwd_b_val`.
- **Effect:** Reduced `id_ex1_reg` declared width from `134` to `114` FFs (`132 -> 114` fitted FFs). Empirical ablation (Experiment 1 below) proved `#4` saves **`12` ALMs**, **`20` total FFs**, and gains **`+4.38 MHz` Fmax** overall because it shrinks `register_file`, `id_ex1_reg`, `ex1_ex2_reg`, `fetch_stage`, and `memory_stage` far more than the small mux added in `decode_stage` and `execute1_stage`.

### `#5` — Share `EX2` 12-Bit Adder for `CALL`/`INT`/`HWINT` Return PC
- **Files:** [src/execute2_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute2_stage.vhd), [src/memory_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/memory_stage.vhd), [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd), [src/processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd), [do_files/wave.do](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/do_files/wave.do), [testbench/m2_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m2_tb.vhd), [testbench/m3_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m3_tb.vhd), [testbench/adversarial_processor_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/adversarial_processor_tb.vhd), [testbench/pipeline_regs_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/pipeline_regs_tb.vhd)
- **Change:** `execute2_stage` decodes `ex1_ex2_m` (`110=CALL -> +2`, `111=INT -> +1` / `HWINT -> +0`) and reuses its existing 12-bit effective-address adder (`calc_addr`) to compute the saved return PC during `EX2`, removing the separate 12-bit `PC + {2|1|0}` adder and `ex2_mem_hwint` port from `memory_stage`, and dropping `pc` from `ex2_mem_reg` (declared width `102 -> 58` FFs together with `#3`; fitted FFs `93 -> 58`).
- **Effect:** Saved `12` FFs plus the `memory_stage` 12-bit adder (`memory_stage` dropped `26.3 -> 17.3` ALMs), and shortened the `PC` pipeline shift chain from 3 stages to 2—stopping Quartus from inferring a 17th M10K (`altshift_taps`, reducing M10K blocks `17 -> 16` and bits `131,108 -> 131,072`). Simulation monitors in `m2_tb.vhd`, `m3_tb.vhd`, and `adversarial_processor_tb.vhd` reconstruct `MEM`-stage PC locally by registering `ex1_ex2_pc` by 1 cycle for assertion checks.

### `#6` — Unified Per-Bit `next_ccr` Next-State Logic
- **File:** [src/ccr_reg.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/ccr_reg.vhd)
- **Change:** Replaced three split write-enable equations (`z_en`, `n_en`, `c_en`) and nested `if`/`else` assignments with unified per-bit `next_ccr(2 downto 0)` priority expressions preserving exact priority (`clear_x > mem_wb_rti > EX1/SETC (when cond_jump = '0') > hold`).

### `#7` — Flattened `fetch_stage` Next-PC & F2 Instruction Mux
- **File:** [src/fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd)
- **Change:** Merged the `mem_read_data(11 downto 0)` next-PC sources (`rst_eff or ((not cond_jump) and (mem_wb_ret or uncond_jump_call))`) into a single `sel_mem_pc` mux leg and flattened the multi-level `F2` instruction mux (`flush_if_id > is_swp > inject_hwint > imm32_valid > mem_read_data`) into one priority expression.

---

## 4. Benchmark Comparison & Rejected Experiments

Before finalizing **Config T1**, two pure-logic variants were implemented, simulated in ModelSim, and fitted in Quartus under the same 50 MHz SDC and QSF constraints:

| Configuration | ALMs (`%`) | Total FFs (`Fabric + I/O`) | Comb. ALUTs (`Route-thrus`) | M10Ks (`Bits`) | MLABs / DSPs | Slow 85C Fmax | 50 MHz Setup / Hold Slack | Verdict |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **Pre-Tier-1** (`d44d017`) | `591` (`2%`) | `750` (`750 + 0`) | `798` (`135`) | `17` (`131,108`) | `0` / `0` | *Unconstrained (`1.0 ns` fail)* | — | Baseline |
| **Config T1** (`#1–#7` incl. `#4` + 3-bit M2 `m_code`) | **`555`** (`2%`) | **`657`** (`625 + 32`) | `779` (`96`) | **`16`** (`131,072`) | `0` / `0` | **`86.53 MHz`** | `+4.491 ns` / `+0.368 ns` | **KEPT (Winner)** |
| **Experiment 1** (Rollback `#4`: separate 32-bit `id_ex1_imm32`) | `567` (`2%`) | `677` (`645 + 32`) | `782` (`88`) | `16` (`131,072`) | `0` / `0` | `82.15 MHz` | `+4.836 ns` / `+0.374 ns` | Rejected (`+12` ALMs) |
| **Experiment 2** (`#4` + `#8` direct 6-bit `M` bundle) | `556` (`2%`, `555.5`) | `666` (`634 + 32`) | **`774`** (`92`) | `16` (`131,072`) | `0` / `0` | `84.62 MHz` | `+4.946 ns` / `+0.375 ns` | Rejected (`+1` ALM, `+9` FFs) |

### Why Experiments 1 & 2 Were Rejected
- **Experiment 1 (Rolling back `#4` -> `567` ALMs, `677` FFs, `82.15 MHz`):** Giving `id_ex1_imm32` its own 32-bit pipeline register lowered `decode_stage` (`58.1 -> 3.7` ALMs) and `execute1_stage` (`209.3 -> 190.6` ALMs), but caused `register_file` to jump by `+62.9` ALMs (`111.6 -> 174.5` ALMs) and increased `id_ex1_reg` (`+8.8` ALMs), `memory_stage` (`+3.9` ALMs), `fetch_stage` (`+3.7` ALMs), and `ex1_ex2_reg` (`+2.8` ALMs), costing `+12` ALMs and `+20` FFs net while cutting Fmax by `4.38 MHz`.
- **Experiment 2 (`#8` direct 6-bit `M` control bundle -> `556` ALMs, `666` FFs, `84.62 MHz`):** Carrying all 6 decoded `M` signals directly instead of the 3-bit M2 binary code shaved `5` combinational ALUTs (`779 -> 774`), but added `9` pipeline FFs (`657 -> 666` across `id_ex1_reg` and `ex1_ex2_reg`), raising net ALM count to `555.5` (`556`) and reducing Fmax (`86.53 -> 84.62 MHz`).
- **Rule-Rejected Ideas (Not Kept):** MLAB `register_file` (`H1`, reverted in `d44d017` to keep secondary RAM blocks at `0`), merging `EX1`/`EX2` (prohibited by the 6-stage architecture requirement), and DSP-based barrel shifting (`0` DSPs policy).

---

## 5. Per-Entity Resource Breakdown (Config T1)

Extracted from [quartus/output_files/processor.fit.rpt](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/output_files/processor.fit.rpt):

| Compilation Hierarchy Node | ALMs Needed | Comb. ALUTs | Fabric FFs | I/O FFs | M10Ks (`Bits`) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`processor` (Top Total)** | **`555.0`** (`0.6` self) | **`779`** (`1` self) | **`625`** (`0` self) | **`32`** | **`16`** (`131,072`) |
| `execute1_stage:ex1_inst` | `209.3` (`63.5` self) | `324` (`106` self) | `3` (`0` self) | `0` | `0` |
| &nbsp;&nbsp;↳ `alu:alu_inst` | `133.1` | `200` | `0` | `0` | `0` |
| &nbsp;&nbsp;↳ `ccr_reg:ccr_inst` | `12.7` | `18` | `3` | `0` | `0` |
| `register_file:reg_file_inst` | `111.6` | `104` | `256` | `0` | `0` |
| `decode_stage:decode_inst` | `58.1` | `106` | `0` | `0` | `0` |
| `fetch_stage:fetch_inst` | `35.0` | `66` | `12` | `0` | `0` |
| `id_ex1_reg:id_ex1_inst` | `30.5` | `4` | `114` | `0` | `0` |
| `ex1_ex2_reg:ex1_ex2_inst` | `19.7` | `7` | `81` | `0` | `0` |
| `memory_stage:mem_stage_inst` | `17.3` (`7.9` self) | `59` (`35` self) | `12` (`0` self) | `0` | `0` |
| &nbsp;&nbsp;↳ `sp_unit:sp_inst` | `8.8` | `24` | `12` | `0` | `0` |
| `ex2_mem_reg:ex2_mem_inst` | `15.9` | `0` | `58` | `0` | `0` |
| `if_id_reg:if_id_inst` | `11.8` | `8` | `32` | `0` | `0` |
| `mem_wb_reg:mem_wb_inst` | `11.5` | `0` | `40` | `0` | `0` |
| `hazard_detection_unit:hdu_inst` | `8.7` | `20` | `0` | `0` | `0` |
| `writeback_stage:wb_inst` | `8.5` | `32` | `0` | `0` | `0` |
| `execute2_stage:ex2_inst` | `4.3` | `16` | `0` | `0` | `0` |
| `pc_f2_reg:pc_f2_inst` | `3.3` | `1` | `13` | `0` | `0` |
| `forwarding_unit:fwd_inst` | `3.2` | `12` | `0` | `0` | `0` |
| `control_unit:cu_inst` | `2.9` | `12` | `0` | `0` | `0` |
| `int_unit:int_inst` | `1.3` | `4` | `1` | `0` | `0` |
| `hlt_fsm:hlt_inst` | `1.0` | `2` | `1` | `0` | `0` |
| `rst_fsm:rst_fsm_inst` | `0.2` | `1` | `2` | `0` | `0` |
| `memory:mem_inst` (`altsyncram`) | `0.0` | `0` | `0` | `0` | `16` (`131,072`) |

---

## 6. Multi-Corner Timing Summary (Config T1 — `50 MHz` / `20.000 ns`)

Extracted from [quartus/output_files/processor.sta.rpt](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/output_files/processor.sta.rpt) and [quartus/output_files/processor.sta.summary](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/output_files/processor.sta.summary):

| Corner Model | Fmax (`clk`) | Setup Slack | Hold Slack | TNS |
| :--- | :---: | :---: | :---: | :---: |
| **Slow 1100mV 85C** | **`86.53 MHz`** | `+4.491 ns` | `+0.368 ns` | `0.000 ns` |
| **Slow 1100mV 0C** | — | `+4.475 ns` | `+0.333 ns` | `0.000 ns` |
| **Fast 1100mV 85C** | — | `+6.861 ns` | `+0.183 ns` | `0.000 ns` |
| **Fast 1100mV 0C** | — | `+7.077 ns` | `+0.172 ns` | `0.000 ns` |

---

## 7. Verification & Modified File Inventory

### Verification Status (Restored Config T1)
- **ModelSim Full Suite (`19 / 19` testbench entities across `17` files, `0` functional failures):**
  - `-93` Unit & Adversarial RTL TBs (`15` entities): `alu_tb` (`2039 checks, 0 failures`), `ccr_reg_tb` (`Errors: 0`), `control_unit_tb` (`62 checks, 0 failures`), `forwarding_unit_tb` (`536 checks, 0 failures`), `hazard_detection_unit_tb` (`548 checks, 0 failures`), `hlt_fsm_tb` (`Errors: 0`), `int_unit_tb` (`Errors: 0`), `memory_tb` (`0 failures`), `pipeline_regs_tb` (all `0` fails), `register_file_tb` (`Errors: 0`), `rst_fsm_tb` (`Errors: 0`), `sp_unit_tb` (`0 failures`), `adv_hlt_tb` (`Errors: 0`), `adv_int_tb` (`Errors: 0`), `adv_rst_tb` (`Errors: 0`).
  - `-2008` Full-Processor TBs (`4` entities): `m1_tb` (`ALL TESTS PASSED`, `Errors: 0`), `m2_tb` (`ALL TESTS PASSED`, `Errors: 0`), `m3_tb` (`ALL TESTS PASSED`, `Errors: 0`), `adversarial_processor_tb` (`0 functional failures, U/X warnings=1`).
- **Quartus Prime (`quartus_map` -> `quartus_fit` -> `quartus_sta`):** Confirmed clean build (`0` errors) at `555` ALMs, `657` registers (`625` fabric + `32` I/O), `16` M10Ks (`131,072` bits), `0` MLABs, `0` DSPs, `86.53 MHz` Fmax.

### Modified / New Workspace Files (vs. `d44d017`)

| File | Optimization Role |
| :--- | :--- |
| [quartus/processor.sdc](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.sdc) | **#1:** New `50 MHz` (`20.000 ns`) clock constraint + clock uncertainty |
| [quartus/processor.qsf](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.qsf) | **#1, #2:** Aggressive area options, no FF duplication, `FAST_OUTPUT_REGISTER` on `out_port[*]` |
| [src/decode_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/decode_stage.vhd) | **#3, #4:** Shares `id_read_data2` with `Imm32`, emits `id_imm12` and `ex1_func = "111"` for `STD`/`PUSH` |
| [src/execute1_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute1_stage.vhd) | **#3, #4:** Suppresses Port B forwarding on `alu_src`, simplifies Port B mux and `out_port_q` source |
| [src/execute2_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/execute2_stage.vhd) | **#5:** Shares EX2 12-bit EA adder for `CALL`/`INT`/`HWINT` return PC calculation |
| [src/memory_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/memory_stage.vhd) | **#3, #5:** Removes 12-bit PC adder; packs `store_data` from `ex2_mem_calc_addr` or `ex2_mem_calc_value` |
| [src/ccr_reg.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/ccr_reg.vhd) | **#6:** Unifies CCR bit updates into `next_ccr` priority expressions |
| [src/fetch_stage.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/fetch_stage.vhd) | **#7:** Consolidates next-PC `mem_read_data` selection and flattens `F2` instruction mux |
| [src/pipeline_regs.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/pipeline_regs.vhd) | **#3, #4, #5:** Trims `id_ex1_reg` (`134->114`), `ex1_ex2_reg` (`113->81`), `ex2_mem_reg` (`102->58`) |
| [src/processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd) | **#3, #4, #5:** Top-level wiring updates matching trimmed pipeline registers and stage ports |
| [do_files/wave.do](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/do_files/wave.do) | **#5:** Updates removed `ex2_mem_pc` trace to `ex2_mem_calc_addr` |
| [testbench/pipeline_regs_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/pipeline_regs_tb.vhd) | **#3, #4, #5:** Updates `id_ex1_reg`, `ex1_ex2_reg`, and `ex2_mem_reg` port bindings and checks |
| [testbench/m2_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m2_tb.vhd) | **#5:** Mirrors removed `ex2_mem_pc` in TB monitor via 1-cycle delayed `ex1_ex2_pc` |
| [testbench/m3_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m3_tb.vhd) | **#5:** Mirrors removed `ex2_mem_pc` in TB monitor via 1-cycle delayed `ex1_ex2_pc` |
| [testbench/adversarial_processor_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/adversarial_processor_tb.vhd) | **#5:** Mirrors removed `ex2_mem_pc` in TB monitor via 1-cycle delayed `ex1_ex2_pc` |
