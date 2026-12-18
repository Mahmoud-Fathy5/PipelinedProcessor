# Area & Timing Optimization Report — 6-Stage Pipelined Processor

**Target Device:** Altera/Intel Cyclone V `5CSEMA5F31C6` (Quartus Prime 20.1.1 Build 720 SJ Lite Edition)  
**Top-Level Entity:** `processor` ([src/processor.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/src/processor.vhd))  
**Current Build (`HEAD` = `30668d6`):** **Pure-FF `register_file` · `0` MLABs · `0` DSPs · `16` M10Ks · `EX1`/`EX2` Separate**  
**Baseline Reference:** Phase 2 integration commit `083d4e3` (`640` ALMs, `805` FFs, `16` M10Ks)

---

## 1. Executive Summary (`083d4e3` Baseline → `30668d6` Final Build)

| Metric | Phase 2 Baseline (`083d4e3`) | Final Build (`30668d6`) | Net Delta |
| :--- | :---: | :---: | :---: |
| **Logic Utilization (ALMs)** | `640 / 32,070` (`2%`) | **`555 / 32,070` (`2%`)** | **`-85` ALMs (`-13.3%`)** |
| **Total Registers (FFs)** | `805` (`765` + `40` dup) | **`657`** (`625` fabric + `32` I/O) | **`-148` FFs (`-18.4%`)** |
| **Combinational ALUTs** | `818` | **`779`** (`96` route-throughs) | **`-39` ALUTs (`-4.8%`)** |
| **Router-Duplicated FFs** | `40` | **`0`** | **`-40` FFs** |
| **M10K RAM Blocks / Bits** | `16` (`131,072` bits) | **`16`** (`131,072` bits) | **Main RAM only** |
| **MLAB Bits / Memory ALMs** | `0` / `0` | **`0` / `0`** | Pure-FF RegFile |
| **DSP Blocks / Latches** | `0` / `0` | **`0` / `0`** | Pure-logic ALU |
| **Slow 1100mV 85C Fmax** | *Unconstrained (`1.0 ns` fail)* | **`86.53 MHz`** | **Passes `50 MHz` SDC** |
| **50 MHz Slack (Setup / Hold)** | — | **`+4.491 ns` / `+0.368 ns`** | **`0.000 ns` TNS** |

---

## 2. Every Optimization Decision After Phase 1 (`1-` to `16-`)

> **Starting Point — Baseline (`083d4e3`):** Phase 2 integrated 6-stage pipeline with pure-FF `register_file`, unfactored ALU, and no SDC/area flags.  
> **Numbers:** `640` ALMs (`2%`), `805` FFs (`765` + `40` dup), `818` ALUTs, `16` M10Ks (`131,072` bits), `0` MLABs, `0` DSPs.

1. **1- Tried `H1`: Dual-MLAB `register_file` + 8-bit async-reset `reg_written` mask** (`62c6998` pt 1)
   - *Delta vs. Baseline:* **`-146` ALMs** (`640 -> 494`), **`-246` FFs** (`805 -> 559`), `-187` ALUTs (`818 -> 631`), `+512` MLAB bits, `88.67 MHz` Fmax.
   - *Decision:* **REVERTED later (#7 & #16)** to avoid showing a secondary RAM type (MLAB) in synthesis.

2. **2- Applied `H2`: Factored ALU** (`src/alu.vhd`, `62c6998` pt 2)
   - Unified `ADD`/`SUB`/`INC` into one 34-bit adder (`sum34`) with folded `cin`, replaced inferred shifts with an explicit 5-stage 33-bit reversible barrel shifter (`sh_s0..sh_s5`), added `logic_pass_b`, and folded `SHR` reversal into the 4:1 `res_i` mux.
   - *Delta vs. #1:* **`-2` ALMs** (`494 -> 492`), **`-4` dup FFs** (`559 -> 555`), `+15` ALUTs (`631 -> 646`).
   - *Decision:* **KEPT**.

3. **3- Applied `M1`: Initial Quartus area flags** (`quartus/processor.qsf`, `62c6998`)
   - Added `OPTIMIZATION_TECHNIQUE AREA`, `AUTO_RESOURCE_SHARING ON`, `FITTER_EFFORT "STANDARD FIT"`, `NUM_PARALLEL_PROCESSORS 4`.
   - *Delta vs. #2:* **`-38` ALMs** (`492 -> 454`), **`-22` FFs** (`555 -> 533`), `-35` ALUTs (`646 -> 611`), **`+1` M10K** (`16 -> 17`, `131,108` bits via `altshift_taps`).
   - *Decision:* **KEPT** *(the 17th M10K was eliminated later in #10)*.

4. **4- Applied `M2`: Binary-encoded 7-bit `M` control bundle into 3-bit `m_code`** (`0957704`)
   - Encoded `M` as `000=NONE`, `001=LDD`, `010=STD`, `011=POP`, `100=PUSH`, `101=RET/RTI`, `110=CALL`, `111=INT/HWINT` across `decode_stage`, `memory_stage`, `pipeline_regs`, and `processor`.
   - *Delta vs. #3:* `+9` ALMs (`454 -> 463`), **`-15` FFs** (`533 -> 518`), `+4` ALUTs (`611 -> 615`), `88.67 MHz`.
   - *Decision:* **KEPT** *(later proved to beat 6-bit direct `M` by `-1` ALM / `-9` FFs under Tier 1 in #11b)*.

5. **5- Evaluated merging `EX1` and `EX2` stages**
   - *Delta:* Not implemented.
   - *Decision:* **REJECTED** (violates the mandatory 6-stage pipeline architecture; `EX1` and `EX2` stay separate).

6. **6- Tested MLAB reset & attribute variants on `register_file.vhd`**
   - **6a — Power-up zero init (`:= (others => (others => '0'))`) on `regs`/`regs_b`:**  
     *Delta vs. #4:* `0` ALMs (`463`), `0` FFs (`518`), generates power-up `.mif` cleanly (mid-run reset still masked by `reg_written`). *Later reverted with MLAB.*
   - **6b — Removed `ramstyle` attribute (let Quartus choose RAM type):**  
     *Delta vs. #4:* `-44` ALMs (`463 -> 419`), `-15` FFs (`518 -> 503`), `-512` MLAB bits, **`+2` M10Ks** (`17 -> 19` `altsyncram`, `131,620` bits), `91.81 MHz`.  
     *Decision:* **REJECTED** (added 2 extra M10K blocks for the register file).

7. **7- Reverted `H1` MLAB → Pure Flip-Flop `register_file`** (`d44d017`)
   - Removed `regs_b`, `reg_written`, and `ramstyle`; restored pure `8×32` FF array (`256` FFs, async active-low reset).
   - *Delta vs. #4:* `+128` ALMs (`463 -> 591`), `+232` FFs (`518 -> 750`), `-512` MLAB bits (`0` MLABs).  
   - *Net vs. Baseline (`083d4e3`):* **`-49` ALMs** (`640 -> 591`), **`-55` FFs** (`805 -> 750`).
   - *Decision:* Established the **`591`-ALM pure-FF checkpoint** for Tier 1.

8. **8- Applied Tier 1 `#1–#2`: 50 MHz SDC + Aggressive Area QSF + `FAST_OUTPUT_REGISTER`** (`0db487d`)
   - Added [processor.sdc](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.sdc) (`20.000 ns` clock + uncertainty), `OPTIMIZATION_MODE "AGGRESSIVE AREA"`, `ALLOW_REGISTER_DUPLICATION OFF`, `ROUTER_REGISTER_DUPLICATION OFF`, `REMOVE_REDUNDANT_LOGIC_CELLS ON`, `MUX_RESTRUCTURE ON`, and `FAST_OUTPUT_REGISTER ON -to out_port[*]`.
   - *Effect:* Eliminated all **`29` router-duplicated FFs** (caused by Quartus's unconstrained `1.0 ns` target) and packed all **`32` `out_port` FFs** into Cyclone V I/O pad registers (`execute1_stage` fabric FFs `35 -> 3`).
   - *Decision:* **KEPT**.

9. **9- Applied Tier 1 `#3` & `#4`: Shared `calc_value` (`STD`/`PUSH`) + Shared `id_ex1.read_data2` (`Imm32`)** (`0db487d`)
   - `#3`: Forced `ex1_func = "111"` (`PASS B`) for `STD`/`PUSH` so store data travels in `calc_value`, deleting `32`-bit `read_data2` from `ex1_ex2_reg` and `ex2_mem_reg` (**`-64` FFs**).
   - `#4`: Muxed `f2_imm32` onto `id_read_data2` in Decode for `LDM`/`IADD`/`SHL`/`SHR`, suppressed Port B forwarding in `EX1`, and narrowed `id_ex1_reg.imm` from `32 -> 12` bits (**`-20` FFs**).
   - *Decision:* **KEPT**.

10. **10- Applied Tier 1 `#5`, `#6`, `#7`: Shared `EX2` 12-bit Adder + Unified `next_ccr` + Flattened `fetch_stage`** (`0db487d`)
    - `#5`: Moved `CALL`/`INT`/`HWINT` saved-PC (`PC + {2|1|0}`) into `EX2`'s existing EA adder (`calc_addr`), removing the `memory_stage` adder and `ex2_mem_pc` (**`-12` FFs**), and shortening the `PC` shift chain `3 -> 2` stages—**eliminating the 17th `altshift_taps` M10K** (`17 -> 16` M10Ks, `131,108 -> 131,072` bits). Testbench monitors mirror `ex2_mem_pc` from `ex1_ex2_pc` in simulation only.
    - `#6`: Unified `ccr_reg`'s 3 split enables into per-bit `next_ccr` priority logic.
    - `#7`: Merged `rst_eff`, `mem_wb_ret`, and `uncond_jump_call` onto one `sel_mem_pc` leg and flattened `fetch_stage`'s `F2` instruction mux.
    - *Combined Tier 1 (`#1–#7`, **Config T1**) Delta vs. `d44d017` (`591` ALMs):* **`-36` ALMs** (`591 -> 555`), **`-93` FFs** (`750 -> 657`), **`-19` ALUTs** (`798 -> 779`), **`-29` dup FFs** (`0`), **`-1` M10K** (`17 -> 16`), **`86.53 MHz`** Fmax.
    - *Decision:* **KEPT**.

11. **11- Benchmarked Two Ablation Experiments on Config T1**
    - **11a — Experiment 1 (Rollback `#4`: separate 32-bit `id_ex1_imm32`):**  
      *Delta vs. Config T1:* `+12` ALMs (`555 -> 567`), `+20` FFs (`657 -> 677`), `-4.38 MHz` (`86.53 -> 82.15 MHz`).  
      *Decision:* **REJECTED** (proved `#4` is a genuine `-12` ALM / `-20` FF win).
    - **11b — Experiment 2 (`#8`: Direct 6-bit `M` bundle vs. 3-bit `m_code`):**  
      *Delta vs. Config T1:* `+1` ALM (`555 -> 556`, exact `555.5`), `+9` FFs (`657 -> 666`), `-5` ALUTs (`779 -> 774`), `-1.91 MHz` (`86.53 -> 84.62 MHz`).  
      *Decision:* **REJECTED** (proved `M2` 3-bit `m_code` wins under Tier 1).

12. **12- Tried Tier 2 `#9`: Unified `32×32` Cyclone V DSP Barrel Shifter** (`src/alu.vhd`, `d75b6e7`)
    - Replaced the 5-stage LUT shifter with `unsigned(a) * sh_mask` (`SHL`: `eff_s = s`, `prod[31:0]`, `C = prod[32]`; `SHR`: `eff_s = 31 - s`, `prod[62:31]`).
    - *Delta vs. Config T1:* **`-36` ALMs** (`555 -> 519`), `0` FFs (`657`), `-20` ALUTs (`779 -> 759`), **`+3` DSPs** (`0 -> 3`), `-23.93 MHz` (`86.53 -> 62.6 MHz`).
    - *Decision:* **REVERTED later (#15 & #16)** to keep `0` DSP blocks.

13. **13- Re-tried `H1` MLAB `register_file` on Top of Tier 1 + `#9` DSP** (`2fb05d1` / `7cc67c0`)
    - *Delta vs. #12:* **`-109` ALMs** (`519 -> 410`, `40` mem ALMs), **`-242` fabric FFs** (`657 -> 415`), **`-178` ALUTs** (`759 -> 581`), `+512` MLAB bits, `61.8 MHz`.
    - *Decision:* **REVERTED later (#16)** to keep `0` MLABs.

14. **14- Evaluated Tier 2 `#10`: DSP 33-bit Adder (`sum34`)**
    - *Est. Delta:* `-10 to -17` ALMs, `+1–2` DSPs, lower Fmax, requires non-idiomatic `keep` multiply-by-1 trick or vendor primitive.
    - *Decision:* **SKIPPED**.

15. **15- Tested Removing Only `#9` DSP (Keeping Tier 1 + MLAB `register_file`)**
    - *Delta vs. #13:* `+46` ALMs (`410 -> 456`), `0` FFs (`415`), `+22` ALUTs (`581 -> 603`), **`-3` DSPs** (`3 -> 0`).
    - *Decision:* **SUPERSEDED by #16**.

16. **16- Final Build (`30668d6`): Removed Both MLAB (`register_file.vhd`) and DSP (`alu.vhd`)** *(+ minor comment/wrap formatting in `fetch_stage.vhd`)*
    - Restored pure-FF `register_file` (`0` MLABs) and 5-stage LUT barrel shifter (`0` DSPs), keeping `H2`, `M1`, `M2`, and Tier 1 `#1–#7`.
    - *Delta vs. #15 (MLAB, `0` DSP):* `+99` ALMs (`456 -> 555`), `+242` FFs (`415 -> 657`), `-512` MLAB bits (`0`).
    - *Net Delta vs. Phase 2 Baseline (`083d4e3`):* **`-85` ALMs (`640 -> 555`), `-148` FFs (`805 -> 657`), `-39` ALUTs (`818 -> 779`), `-40` dup FFs (`0`), `16` M10Ks (`131,072` bits), `0` MLABs, `0` DSPs, `86.53 MHz` Fmax**.
    - *Decision:* **ACTIVE FINAL BUILD**.

### Quick Comparison Table

| # | State / Commit | ALMs (`%`) | Total FFs (`Fabric + I/O`) | ALUTs | M10Ks (`Bits`) | MLAB Bits | DSPs | Slow 85C Fmax | Status |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| 0 | Baseline (`083d4e3`) | `640` (`2%`) | `805` (`765+40` dup) | `818` | `16` (`131,072`) | `0` | `0` | — | Starting point |
| 1 | `+ H1` MLAB (`62c6998` pt 1) | `494` (`2%`) | `559` (`523+36` dup) | `631` | `16` (`131,072`) | `512` | `0` | `88.67 MHz` | Reverted (#7/#16) |
| 2 | `+ H2` ALU (`62c6998` pt 2) | `492` (`2%`) | `555` (`523+32` dup) | `646` | `16` (`131,072`) | `512` | `0` | — | Kept |
| 3 | `+ M1` Area QSF (`62c6998`) | `454` (`1%`) | `533` | `611` | `17` (`131,108`) | `512` | `0` | — | Kept |
| 4 | `+ M2` 3-bit `m_code` (`0957704`) | `463` (`1%`) | `518` (`479+39` dup) | `615` | `17` (`131,108`) | `512` | `0` | `88.67 MHz` | Kept |
| 6b | Drop `ramstyle` (M10K regfile) | `419` (`1%`) | `503` | — | `19` (`131,620`) | `0` | `0` | `91.81 MHz` | Rejected |
| 7 | Revert `H1` Pure-FF (`d44d017`) | `591` (`2%`) | `750` (`721+29` dup) | `798` | `17` (`131,108`) | `0` | `0` | — | Checkpoint |
| 10 | **Config T1 (`0db487d`)** | **`555` (`2%`)** | **`657` (`625+32` I/O)** | **`779`** | **`16` (`131,072`)** | **`0`** | **`0`** | **`86.53 MHz`** | Kept |
| 11a | Expt 1: Rollback `#4` | `567` (`2%`) | `677` (`645+32` I/O) | `782` | `16` (`131,072`) | `0` | `0` | `82.15 MHz` | Rejected |
| 11b | Expt 2: `#8` 6-bit `M` bundle | `556` (`2%`) | `666` (`634+32` I/O) | `774` | `16` (`131,072`) | `0` | `0` | `84.62 MHz` | Rejected |
| 12 | T1 + `#9` DSP Shifter (`d75b6e7`) | `519` (`2%`) | `657` (`625+32` I/O) | `759` | `16` (`131,072`) | `0` | `3` | `62.6 MHz` | Reverted |
| 13 | T1 + `#9` DSP + MLAB (`7cc67c0`) | `410` (`1%`) | `415` (`383+32` I/O) | `581` | `16` (`131,072`) | `512` | `3` | `61.8 MHz` | Reverted |
| 15 | T1 + MLAB, `0` DSP | `456` (`1%`) | `415` (`383+32` I/O) | `603` | `16` (`131,072`) | `512` | `0` | — | Superseded |
| **16** | **Final Build (`30668d6`)** | **`555` (`2%`)** | **`657` (`625+32` I/O)** | **`779`** | **`16` (`131,072`)** | **`0`** | **`0`** | **`86.53 MHz`** | **Active** |

### Deferred Future Pure-Logic Ideas (`0` DSP, `0` MLAB)
If additional ALM cuts are wanted later while keeping `0` DSPs and `0` MLABs:
- **`#11` (Est. `-25 to -45` ALMs):** Fold `AND`/`NOT`/`PASS B` into Cyclone V Arithmetic-Mode `sum34` LUT pre-inputs (`alu` 6:1 result mux `->` 3:1).
- **`#13` (Est. `-10 to -18` ALMs, `-24` FFs):** Share mutually exclusive `PC` and `imm[11:0]` through `id_ex1_reg` and `ex1_ex2_reg`.
- **`#14` (Est. `-3 to -10` ALMs):** Enable `ADV_NETLIST_OPT_SYNTH_WYSIWYG_REMAP ON` in [processor.qsf](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/processor.qsf).

---

## 3. Register Count Reconciliation: Phase 1 (`489` FFs) vs. Final (`657` FFs) & MLAB (`415` FFs)

Phase 1's **`489` FFs** ([pipeline_registers.md](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/docs/pipeline_registers.md#L245-L255), [phase1.tex](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/docs/phase1.tex#L1072)) counted **only** inter-stage pipeline registers (`458`) + standalone registers (`31`), **excluding** `register_file` (`256`), `memory`, and `out_port` (`32`). Quartus reports **every** flip-flop on the chip:

- **With pure-FF `register_file` (Active `30668d6`):** `489 - 120 + 256 + 32 = 657` (`625` fabric + `32` I/O)
- **With MLAB `register_file` (#13 / #15):** `489 - 120 + 14 + 32 = 415` (`383` fabric + `32` I/O; `8×32` GPR storage sits in `512` MLAB bits instead of `256` FFs)

| Register Group | Phase 1 Spec | Active Fit (`30668d6`) | Delta | Cause |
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
| `register_file` (Pure-FF `8×32`) | *(excluded)* | **`256`** | `+256` | *(Would be `14` FFs + `512` MLAB bits with `H1`)* |
| **Grand Total** | **`489`** *(subset)* | **`657`** (`625 + 32`) | **`+168`** | `489 - 120 + 32 + 256 = 657` |

---

## 4. Per-Entity Resource Breakdown (Fresh Quartus Fit — `30668d6`)

Extracted from [quartus/output_files/processor.fit.rpt](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/output_files/processor.fit.rpt#L1599-L1628) (`Fri Dec 18 22:13:34 2026`):

| Compilation Hierarchy Node | ALMs Needed | Comb. ALUTs | Fabric FFs | I/O FFs | M10Ks (`Bits`) | DSPs |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **`processor` (Top Total)** | **`555.0`** (`0.6` self) | **`779`** (`1` self) | **`625`** (`0` self) | **`32`** | **`16`** (`131,072`) | **`0`** |
| `execute1_stage:ex1_inst` | `209.3` (`63.5` self) | `324` (`106` self) | `3` (`0` self) | `0` | `0` | `0` |
| &nbsp;&nbsp;↳ `alu:alu_inst` | `133.1` | `200` | `0` | `0` | `0` | `0` |
| &nbsp;&nbsp;↳ `ccr_reg:ccr_inst` | `12.7` | `18` | `3` | `0` | `0` | `0` |
| `register_file:reg_file_inst` | `111.6` | `104` | `256` | `0` | `0` | `0` |
| `decode_stage:decode_inst` | `58.1` | `106` | `0` | `0` | `0` | `0` |
| `fetch_stage:fetch_inst` | `35.0` | `66` | `12` | `0` | `0` | `0` |
| `id_ex1_reg:id_ex1_inst` | `30.5` | `4` | `114` | `0` | `0` | `0` |
| `ex1_ex2_reg:ex1_ex2_inst` | `19.7` | `7` | `81` | `0` | `0` | `0` |
| `memory_stage:mem_stage_inst` | `17.3` (`7.9` self) | `59` (`35` self) | `12` (`0` self) | `0` | `0` | `0` |
| &nbsp;&nbsp;↳ `sp_unit:sp_inst` | `8.8` | `24` | `12` | `0` | `0` | `0` |
| `ex2_mem_reg:ex2_mem_inst` | `15.9` | `0` | `58` | `0` | `0` | `0` |
| `if_id_reg:if_id_inst` | `11.8` | `8` | `32` | `0` | `0` | `0` |
| `mem_wb_reg:mem_wb_inst` | `11.5` | `0` | `40` | `0` | `0` | `0` |
| `hazard_detection_unit:hdu_inst` | `8.7` | `20` | `0` | `0` | `0` | `0` |
| `writeback_stage:wb_inst` | `8.5` | `32` | `0` | `0` | `0` | `0` |
| `execute2_stage:ex2_inst` | `4.3` | `16` | `0` | `0` | `0` | `0` |
| `pc_f2_reg:pc_f2_inst` | `3.3` | `1` | `13` | `0` | `0` | `0` |
| `forwarding_unit:fwd_inst` | `3.2` | `12` | `0` | `0` | `0` | `0` |
| `control_unit:cu_inst` | `2.9` | `12` | `0` | `0` | `0` | `0` |
| `int_unit:int_inst` | `1.3` | `4` | `1` | `0` | `0` | `0` |
| `hlt_fsm:hlt_inst` | `1.0` | `2` | `1` | `0` | `0` | `0` |
| `rst_fsm:rst_fsm_inst` | `0.2` | `1` | `2` | `0` | `0` | `0` |
| `memory:mem_inst` (`altsyncram`) | `0.0` | `0` | `0` | `0` | `16` (`131,072`) | `0` |

---

## 5. Multi-Corner Timing Summary (Fresh STA — `30668d6`, `50 MHz` / `20.000 ns`)

Extracted from [quartus/output_files/processor.sta.rpt](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/output_files/processor.sta.rpt) and [quartus/output_files/processor.sta.summary](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/quartus/output_files/processor.sta.summary):

| Corner Model | Fmax (`clk`) | Setup Slack | Hold Slack | TNS |
| :--- | :---: | :---: | :---: | :---: |
| **Slow 1100mV 85C** | **`86.53 MHz`** | `+4.491 ns` | `+0.368 ns` | `0.000 ns` |
| **Slow 1100mV 0C** | — | `+4.475 ns` | `+0.333 ns` | `0.000 ns` |
| **Fast 1100mV 85C** | — | `+6.861 ns` | `+0.183 ns` | `0.000 ns` |
| **Fast 1100mV 0C** | — | `+7.077 ns` | `+0.172 ns` | `0.000 ns` |

---

## 6. Verification Summary (`30668d6`)

- **Quartus Prime (`quartus_map` → `quartus_fit` → `quartus_sta`):** `0` errors, `5` warnings, `0` inferred latches, **`555` ALMs (`2%`)**, **`657` registers** (`625` fabric + `32` I/O, `0` routing-opt duplicated FFs), **`779` comb ALUTs** (`96` route-throughs), **`16` M10Ks (`131,072` bits)**, **`0` MLABs**, **`0` DSPs**, **`86.53 MHz` Fmax**.
- **ModelSim (`19 / 19` testbench entities across `17` files, `0` compile or functional errors):**
  - **12 Unit TBs:** `alu_tb` (`ALU TESTBENCH PASSED`), `ccr_reg_tb`, `control_unit_tb`, `forwarding_unit_tb`, `hazard_detection_unit_tb`, `hlt_fsm_tb`, `int_unit_tb`, `memory_tb`, `pipeline_regs_tb`, `register_file_tb`, `rst_fsm_tb`, `sp_unit_tb` — `Errors: 0`.
  - **3 Adversarial RTL TBs ([adversarial_rtl_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/adversarial_rtl_tb.vhd)):** `adv_hlt_tb`, `adv_int_tb`, `adv_rst_tb` — `Errors: 0`.
  - **4 Full-Processor TBs:** [m1_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m1_tb.vhd), [m2_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m2_tb.vhd), [m3_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/m3_tb.vhd) (`ALL TESTS PASSED`, `Errors: 0`), and [adversarial_processor_tb.vhd](file:///d:/CMP/2/computer_arch/project/PipelinedProcessor/testbench/adversarial_processor_tb.vhd) (`0 functional failures, U/X warnings=1`).
