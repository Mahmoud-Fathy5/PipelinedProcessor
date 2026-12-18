# Dynamic Branch Predictor Verification

## Architecture

`processor` is a six-stage Von Neumann design. Conditional JZ/JN/JC
instructions use opcode `11100` and FUNC `000`/`010`/`100`; their target is
the second word. JMP/CALL use FUNC `110`/`111`, RET/RTI use opcode `01100`
with FUNC `000`/`010`, and software INT uses the control opcode with INT set.
Execute-2 evaluates conditional branch flags and carries the target immediate.
Fetch PC priority remains reset, branch recovery, MEM/WB return, decode
unconditional transfer, refetch, dynamic prediction, then sequential PC.
The predictor does not redirect across an active data-memory access. Sources
compile as VHDL-93; testbenches use VHDL-2008 external names. Simulation used
ModelSim Intel FPGA Edition 18.1 (10.5b).

## Implementation

- `src/bp_fsm.vhd` isolates the saturating, hysteresis, and last-outcome FSMs.
- `src/branch_predictor.vhd` implements a local BHT and tagged direct-mapped
  BTB. The default has 32 entries, the lecture's two-bit hysteresis FSM, and
  weakly not-taken initialization.
- `src/processor.vhd` exposes `ENABLE_DYNAMIC_BP`, `FSM_MODE`,
  `BP_INDEX_BITS`, and `BP_INIT_STATE`. Branch prediction metadata is tracked
  through fetch, IF/ID, ID/EX1, and EX1/EX2. Resolution redirects and flushes
  only on a direction or target mismatch.
- `src/fetch_stage.vhd` applies a valid predicted target after higher-priority
  control transfers and refetch, while preserving the two-word branch fetch.

Set `ENABLE_DYNAMIC_BP => false` for the static baseline. Set `FSM_MODE` to
`0`, `1`, or `2` for the saturating, hysteresis, or last-outcome FSM. The
processor testbench entities expose `ENABLE_DYNAMIC_BP` and can be elaborated
with `-gENABLE_DYNAMIC_BP=false`.

## Regression Results

Baseline was run before edits. Final runs used the same self-checking benches
with dynamic prediction enabled and disabled. All checks passed in both modes.
The repository groups several assembly images into each milestone bench, so
per-image CPU cycle counts are not emitted by the existing regression. Their
simulation end times are testbench durations, not CPU cycle totals.

| Suite | Baseline | Static final | Dynamic final | Per-program cycles |
|---|---:|---:|---:|---|
| Milestone 1 (`m1_tb`) | PASS | PASS | PASS | Not reported by bench |
| Milestone 2 (`m2_tb`) | PASS | PASS | PASS | Not reported by bench |
| Milestone 3 (`m3_tb`) | PASS | PASS | PASS | Not reported by bench |
| Adversarial processor suite | PASS | PASS | PASS | Not reported by bench |
| Predictor unit bench | N/A | PASS | PASS | N/A |

The adversarial suite retains its existing single startup U/X warning, reported
by the bench as one warning and zero functional failures.

## Predictor Stress Benchmark

`asm/bp_stress.asm` and `mem/bp_stress.mem` run a 12-iteration counted loop
whose backward JN is taken repeatedly. The testbench runs the image on static
and dynamic processors, checks matching OUT values (`R1 = 12`), and checks
that dynamic mode uses fewer cycles. Dynamic misprediction recovery holds the
redirected fetch address for a cycle while squashing the last speculative
fetch; this prevents a backward branch from leaving duplicate loop iterations
in flight after its final not-taken outcome.

| Mode | Cycles | Change vs. static |
|---|---:|---:|
| Static | 89 | — |
| Dynamic | 64 | 25 fewer (28.1%) |

`testbench/tb_branch_predictor.vhd` checks reset, BTB miss/hit, tag mismatch,
same-index read/write, all next-state transitions, the FSM2 `01` cold-start
prediction, and independently indexed branches with alternating outcomes.

## Tooling Limits

ModelSim compilation and simulations completed. The Python launcher shims
(`python.exe` and `py.exe`) were inaccessible in this environment, so
`asm/test_assembler.py` could not be executed. The stress memory image is
checked in alongside its assembly source.
