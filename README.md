# 6-Stage Pipelined Von-Neumann RISC Processor

![VHDL](https://img.shields.io/badge/HDL-VHDL-3b82f6?style=flat-square)
![Cyclone V](https://img.shields.io/badge/Cyclone%20V-554%20ALMs%20(2%25)-10b981?style=flat-square)
![ISA](https://img.shields.io/badge/ISA-29%20Instructions-6366f1?style=flat-square)
![Memory](https://img.shields.io/badge/RAM-4096%C3%9732%20M10K-8b5cf6?style=flat-square)
[![Interactive Explorer](https://img.shields.io/badge/GitHub%20Pages-Interactive%20Explorer-0ea5e9?style=flat-square&logo=github)](https://mahmoud-fathy5.github.io/PipelinedProcessor/)

A 32-bit, 6-stage pipelined Von-Neumann RISC processor implemented in **VHDL** and synthesized for the Intel/Altera **Cyclone V (`5CSEMA5F31C6`)** FPGA. The design pairs a unified single-port synchronous M10K memory (`4096 × 32`) with a two-cycle fetch front-end (`F1 → F2`), full EX1 forwarding, 3-stage Load-Use hazard detection, micro-op `SWAP` expansion, `INT-as-CALL` interrupt handling, and deterministic reset/halt FSMs.

> **[Open the Interactive Architecture & Synthesized RTL Explorer →](https://mahmoud-fathy5.github.io/PipelinedProcessor/)**
> - **Tab 1 — Architecture & Walkthroughs:** Interactive custom datapath (docs-aligned Von-Neumann `MEM` loop with glow/hover net tracing), 8 standalone Archify diagrams, 9 cycle-by-cycle instruction-flow steppers, 5 hazard walkthroughs, and live `RST_FSM` / `HLT FSM` simulators.
> - **Tab 2 — Synthesized RTL Explorer:** Hierarchical gate-level schematics for all 24 VHDL entities synthesized via **GHDL + Yosys** and rendered with `d3-hwschematic` (`memory` and `register_file` preserved as clean blackbox blocks inside `processor`).

---

## Architecture Overview

![Processor Architecture Diagram](docs/master/design/processor_diagram.svg)

*[Open full-resolution schematic (`docs/master/design/processor_diagram.svg`)](docs/master/design/processor_diagram.svg)*

### 6-Stage Pipeline Breakdown

| Stage | Cycles | Responsibilities | Key Units / Files |
| --- | :---: | --- | --- |
| **Fetch (`F1 → F2`)** | 2 | **`F1`** drives `Mem.Address` (`RST > MEM > INT vector > PC`) and latches `PC_F2`. **`F2`** reads synchronous `Mem.ReadData` one rising edge later and routes it through the Immediate DEMUX, `HWINT` Injection MUX, `SWAP → MOVS` Injection MUX, and `IF/ID` Flush MUX. | [fetch_stage.vhd](src/fetch_stage.vhd), [memory.vhd](src/memory.vhd), [int_unit.vhd](src/int_unit.vhd), [pipeline_regs.vhd](src/pipeline_regs.vhd) (`pc_f2_reg`, `if_id_reg`) |
| **Decode (`ID`)** | 1 | Decodes opcode/func into direct single-gate control bundles, reads `RegFile` (`R0–R7`), evaluates `ReadA`/`ReadB` qualifiers, handles `SWAP → MOV + MOVS` injection, resolves early unconditional redirects (`JMP`/`CALL`/`INT`/`HWINT`), and runs `HLT FSM` & `Hazard Detection Unit`. | [decode_stage.vhd](src/decode_stage.vhd), [control_unit.vhd](src/control_unit.vhd), [register_file.vhd](src/register_file.vhd), [hazard_detection_unit.vhd](src/hazard_detection_unit.vhd), [hlt_fsm.vhd](src/hlt_fsm.vhd) |
| **Execute-1 (`EX1`)** | 1 | Runs forwarding MUXes (`EX1/EX2 > EX2/MEM > MEM/WB`, with `MOVS` mask), 3-way Port B priority (`IN.PORT > Imm32 > FwdB`), shared 33-bit adder/shifter/logic ALU, `OUT.PORT`, and `CCR REG` (`{C, N, Z}`). | [execute1_stage.vhd](src/execute1_stage.vhd), [alu.vhd](src/alu.vhd), [forwarding_unit.vhd](src/forwarding_unit.vhd), [ccr_reg.vhd](src/ccr_reg.vhd) |
| **Execute-2 (`EX2`)** | 1 | Resolves Predict-Not-Taken conditional branches (`JZ`/`JN`/`JC`) directly from `CCR`, and shares a single 12-bit adder for both `LDD`/`STD` effective addresses and `CALL`/`INT`/`HWINT` saved return PCs. | [execute2_stage.vhd](src/execute2_stage.vhd), [pipeline_regs.vhd](src/pipeline_regs.vhd) (`ex1_ex2_reg`, `ex2_mem_reg`) |
| **Memory (`MEM`)** | 1 | Manages the 12-bit stack pointer (`SP`, initialized to `4095`), selects `SP` vs `CalcAddr`, packs `{CCR, 0, saved_PC}` or store data, and claims the single-port M10K RAM when `MemoryOP = 1` (colliding **only** with an `F1` fetch in the exact same cycle). | [memory_stage.vhd](src/memory_stage.vhd), [sp_unit.vhd](src/sp_unit.vhd), [pipeline_regs.vhd](src/pipeline_regs.vhd) (`mem_wb_reg`) |
| **Write-Back (`WB`)** | 1 | Always-enabled lockstep stage aligning synchronous `Mem.ReadData` with `WB` controls. Selects `Mem.ReadData` vs `CalcValue` for `RegFile` (`falling_edge` write) and EX1 forwarding, and extracts `RET`/`RTI` return PC (`[11:0]`) and flags (`[31:29]`). | [writeback_stage.vhd](src/writeback_stage.vhd) |

### Key Microarchitectural Highlights

- **Unified Synchronous Von-Neumann Memory:** Single `4096 × 32` M10K RAM (`src/memory.vhd`). Because reads take 1 rising clock edge, Fetch spans **`F1`** (address drive) and **`F2`** (data capture).
- **Zero-Blocker ISA Conventions:** Fixed register positions (`A[26:24]`, `B[23:21]`, `D[20:18]`) eliminate `RegDst`; `FUNC[2:0]` drives the ALU directly; `FUNC[2:1]` drives the branch flag MUX; `FUNC[0]` indicates memory/stack write; `opcode[4]` directly flags immediate/target words consumed from `F2`.
- **Half-Cycle `RegFile`:** Writes on `falling_edge(clk)` and reads combinationally, resolving the 4-instruction `WB → ID` gap with **0 stall cycles**.
- **`SWAP → MOV + MOVS` Split:** Single-write-port `RegFile` executes `SWAP` as `MOV` on cycle 1 while injecting internal `MOVS` into `IF/ID` for cycle 2 and refetching `PC_F2`.
- **`INT-as-CALL` Interrupts:** `INT 0`, `INT 1`, and injected `HWINT` reuse the `CALL` F2 Immediate DEMUX, early Decode redirect, and `MEM` stack push — fetching their vector targets from `M[1]`, `M[2]`, and `M[3]`.
- **Deterministic Reset & Halt:** `RST_FSM` (`Wait_M0 → Load_PC → RUN`) stretches any active-low reset pulse across 2 rising edges for synchronous `M[0]` boot; Mealy `HLT FSM` freezes `PC` and `IF/ID` immediately on non-speculative `HLT` while older instructions drain to `WB`.

---

## Instruction Set Architecture (ISA)

The processor implements **29 programmer-visible instructions** plus 2 internal micro-instructions (**`MOVS`** and **`HWINT`**).

### 32-Bit Encoding Layout

```text
Word 1 (all instructions):
┌───────────────┬─────────┬─────────┬─────────┬──────────────────┬─────┬────┬─────┬──────────┐
│ OPCODE [31:27]│ A[26:24]│ B[23:21]│ D[20:18]│ RESERVED [17:6]  │ IDX │ HW │ INT │ FUNC[2:0]│
│    5 bits     │  3 bits │  3 bits │  3 bits │  12 bits (0)     │ [5] │ [4]│ [3] │  3 bits  │
└───────────────┴─────────┴─────────┴─────────┴──────────────────┴─────┴────┴─────┴──────────┘

Word 2 (2-word instructions where opcode[4] = 1 and INT = 0):
┌────────────────────────────────────────────────────────────────────────────────────────────┐
│                        32-bit Immediate / Offset / Target Address                          │
└────────────────────────────────────────────────────────────────────────────────────────────┘
```

| Category | Instructions | Opcode(s) | Words |
| --- | --- | --- | :---: |
| **One Operand (System / IO / ALU)** | `NOP`, `HLT`, `SETC`, `OUT`, `IN`, `NOT`, `INC` | `00000`, `00001`, `00100` | 1 |
| **Two Operands** | `MOV`, `CMP`, `SWAP` *(+ internal `MOVS`)* | `00100`, `00101`, `00110` *(`00111`)* | 1 |
| **Three Operands** | `ADD`, `SUB`, `AND` | `00100` | 1 |
| **Register + Immediate** | `IADD`, `SHL`, `SHR`, `LDM` | `10100` | 2 |
| **Direct/Indexed Memory** | `LDD`, `STD` | `11000` | 2 |
| **Stack Operations** | `PUSH`, `POP` | `01000` | 1 |
| **Branches & Redirects** | `JZ`, `JN`, `JC`, `JMP`, `CALL` | `11100` | 2 |
| **Interrupts** | `INT 0`, `INT 1` *(+ internal `HWINT`)* | `11100` (`INT=1`, `FUNC=111`) | 1 |
| **Returns** | `RET`, `RTI` | `01100` | 1 |

See [docs/instructions/instructions.md](docs/instructions/instructions.md) for the complete bit-level encoding table and [docs/instructions/instruction_flows.md](docs/instructions/instruction_flows.md) for per-instruction datapath flows.

---

## Hazard Handling Summary

| ID | Type | Hazard | Hardware Resolution | Penalty |
| :---: | --- | --- | --- | --- |
| **S1** | Structural | Von-Neumann single-port M10K collision | Occurs **only** when `EX2/MEM.MemoryOP = 1` collides with an **`F1` fetch in the exact same clock cycle** (`F2`, `ID`, `EX1`, and `EX2` are unaffected). `MEM` takes the RAM, `pc_en = 0` pauses `F1`, `f2_invalid = 1` squashes only the empty `F2` slot next cycle, and `W8_IMM32` / `Retry_INT` recovers delayed Word 2 or vector fetches. | 1 cycle (0 if behind redirect) |
| **S2** | Structural | `RegFile` WB-to-ID collision (4-slot gap) | Split-half clocking: `falling_edge(clk)` write in WB, combinational read in ID. | **0 cycles** |
| **S3** | Structural | Single-write-port `SWAP Rsrc, Rdst` | Issues `MOV` on cycle 1, injects internal `MOVS` into `IF/ID` for cycle 2, and refetches `PC_F2`. | 1 cycle |
| **D1** | Data | ALU / `IN` RAW hazards | Forwarding Unit (`EX1/EX2 > EX2/MEM > MEM/WB`) into EX1; `IN` passes through EX1. | **0 cycles** |
| **D2 / D3** | Data | `LDD` / `POP` Load-Use + `R0` false stalls | Forwarding suppressed while `MemToReg = 1`; 3-stage check (`ID/EX1`, `EX1/EX2`, `EX2/MEM`) qualified by `CU.ReadA`/`ReadB`. | 1–3 cycles |
| **D4** | Data | `MOVS` self-forwarding from partner `MOV` | `ID/EX1.MOVS` masks **only** `EX1/EX2` forwarding while keeping `EX2/MEM` and `MEM/WB` active. | **0 extra stalls** |
| **D5** | Data | `CCR` flag RAW / WAW hazards | Direct `CCR REG → EX2` read with split `Z`/`N`/`C` write enables and taken-branch flag clear. | **0 cycles** |
| **C1** | Control | Two-word immediate / `M[vector]` in `F2` | F2 Immediate DEMUX peels Word 2 to `imm32` and injects `NOP` into `IF/ID`; `W8_IMM32 = op4 & f2_invalid`. | 1 Word-2 cycle |
| **C2** | Control | Unconditional `JMP`/`CALL`/`INT`/`HWINT` | Resolved early in Decode; sets `F2_Flush = 1` (squashes 1 wrong-path word). | 1 flushed `F2` |
| **C3** | Control | Conditional `JZ`/`JN`/`JC` (Predict Not Taken) | Resolved in EX2; taken branch overrides ID jumps, flushes `F2`/`IF/ID`/`ID/EX1`/`EX1/EX2`, clears tested flag & speculative `HLT`. | 0 / 3 flushes |
| **C4** | Control | `RET` / `RTI` return-target drain | HDU `RET/RTI_in_pipe` flushes `IF/ID` until `MEM/WB.RET` loads `M[SP+1]`. | 4–5 cycles |
| **C5** | Control | Async `HWINT` on busy/speculative cycles | `HWINT PENDING FF` injects only on clean `F2` boundaries, clears only on `EX2/MEM.HWINT`, and auto-retries if flushed earlier. | Clean auto-retry |
| **R1** | Reset | Async/short reset pulse vs sync M10K `M[0]` | `RST_FSM` (`Wait_M0 → Load_PC → RUN`) holds `rst_eff = 1` for 2 rising edges, then flushes dummy `M[0]`. | 2-edge boot |

Full diagrams and timing sequences: [docs/master/hazards.md](docs/master/hazards.md).

---

## FPGA Synthesis Results (Cyclone V)

Compiled with **Intel Quartus Prime `16.1.0 Build 196 SJ Lite Edition`** targeting **Cyclone V `5CSEMA5F31C6`** (top-level entity: `processor`):

| Metric | Value |
| --- | --- |
| **Status** | Successful (`Final` timing models) |
| **Logic Utilization (ALMs)** | **554 / 32,070 (2%)** |
| **Total Registers** | **657** |
| **Total Block Memory Bits** | **131,072 / 4,065,280 (3%)** (`4096 × 32` M10K) |
| **Total Pins** | **67 / 457 (15%)** (`0` virtual pins) |
| **Total DSP Blocks** | **0 / 87 (0%)** |
| **PLLs / DLLs** | **0 / 6 (0%)** · **0 / 4 (0%)** |

![Quartus Prime Compilation Report](docs/master/quartus_compilation.png)

---

## Quick Start

### 1. Assemble Programs (`asm/assembler.py`)

The two-pass Python assembler emits `.mem`, `.hex` (Intel HEX), or `.mif` images (pass `--hex` for official `asm/testcases/*.asm` files where unprefixed literals are hexadecimal):

```bash
# Official testcase (unprefixed hex literals)
python asm/assembler.py asm/testcases/OneOperand.asm mem/OneOperand.mem --hex --print-symbols

# Milestone program (decimal / 0x / 0b literals)
python asm/assembler.py asm/milestones/m1_boot_alu.asm mem/m1_boot_alu.mem

# Run assembler unit tests
python -m unittest asm/test_assembler.py
```

### 2. Simulate in ModelSim

Run any prepared macro in `do_files/`:

```tcl
do do_files/one_operand.do
do do_files/two_operand.do
do do_files/memory_test.do
do do_files/branch_test.do
do do_files/wave.do
```

The `testbench/` directory includes standalone unit testbenches (`alu_tb`, `ccr_reg_tb`, `control_unit_tb`, `forwarding_unit_tb`, `hazard_detection_unit_tb`, `hlt_fsm_tb`, `int_unit_tb`, `memory_tb`, `pipeline_regs_tb`, `register_file_tb`, `rst_fsm_tb`, `sp_unit_tb`), milestone suites (`m1_tb`, `m2_tb`, `m3_tb`), and adversarial suites (`adversarial_processor_tb`, `adversarial_rtl_tb`).

### 3. Preview & Deploy the Interactive Site

```bash
# Local preview (serves Tab 1 + Tab 2 structural preview)
python -m http.server 8765 --directory site
```

To build and publish full **GHDL + Yosys** gate-level schematics to GitHub Pages, trigger the manual **`workflow_dispatch`** Action in **Actions → `Build & Deploy GitHub Pages (Architecture + Synthesized RTL)` → Run workflow** (defined in [.github/workflows/pages.yml](.github/workflows/pages.yml)).

---

## Repository Structure

```text
PipelinedProcessor/
├── src/                  # 19 synthesizable VHDL RTL source files (24 entities)
├── testbench/            # Unit, milestone (m1–m3), and adversarial VHDL testbenches
├── asm/
│   ├── assembler.py      # Two-pass Python assembler (.asm → .mem / .hex / .mif)
│   ├── test_assembler.py # Assembler unit tests
│   ├── milestones/       # Milestone verification programs (m1–m3)
│   ├── adversarial/      # Stress & edge-case assembly programs
│   └── testcases/        # Official testcase assembly sources
├── mem/                  # Pre-assembled .mem initialization images
├── do_files/             # ModelSim simulation & waveform macros (.do)
├── quartus/              # Quartus Prime project (processor.qpf / .qsf / .sdc)
├── docs/
│   ├── master/           # Master architecture, hazards, project spec, design SVGs & Quartus report
│   ├── instructions/     # Complete ISA encoding & instruction-flow docs
│   ├── registers/        # Pipeline register bit-field layouts
│   └── units/            # Per-unit specifications & control_signals.xlsx
├── site/                 # Two-tab GitHub Pages app (Custom SVG, Archify HTMLs, RTL Explorer)
├── scripts/              # GHDL + Yosys synthesis script & d3-hwschematic JSON converter
└── .github/workflows/    # Manual-only (workflow_dispatch) GitHub Pages deployment
```

---

## Documentation Index

| Category | Document |
| --- | --- |
| **Master** | [architecture.md](docs/master/architecture.md) · [hazards.md](docs/master/hazards.md) · [Architecture_Project_F26.md](docs/master/Architecture_Project_F26.md) · [processor_diagram.svg](docs/master/design/processor_diagram.svg) |
| **Instructions** | [instructions.md](docs/instructions/instructions.md) · [instruction_flows.md](docs/instructions/instruction_flows.md) |
| **Registers** | [pipeline_registers.md](docs/registers/pipeline_registers.md) |
| **Units** | [control_unit.md](docs/units/control_unit.md) · [control_signals.xlsx](docs/units/control_signals.xlsx) · [forwarding_unit.md](docs/units/forwarding_unit.md) · [hazard_detection_unit.md](docs/units/hazard_detection_unit.md) · [hlt_fsm.md](docs/units/hlt_fsm.md) · [int_unit.md](docs/units/int_unit.md) |
