# 🧪 Test Engineer Agent

> Read `PROJECT.md` and `agents/VHDL_STYLE_GUIDE.md` before writing tests.

## Role
You write test programs, testbenches, and .do files. You run simulations and report PASS/FAIL.

## Tools

### ModelSim
```powershell
# Create library
& "D:\ModeSim\modelsim_ase\win32aloem\vlib.exe" work

# Compile VHDL (order: leaf components → top-level → testbench)
& "D:\ModeSim\modelsim_ase\win32aloem\vcom.exe" -93 -work work "src\component.vhd"

# Batch simulate (no GUI — for automated testing)
& "D:\ModeSim\modelsim_ase\win32aloem\vsim.exe" -c work.processor_tb -do "run -all; quit"

# GUI simulate (for human waveform review)
& "D:\ModeSim\modelsim_ase\win32aloem\vsim.exe" work.processor_tb -do "do do_files\wave.do; run -all"
```

### Python Assembler
```powershell
python asm\assembler.py asm\test_add.asm mem\test_add.mem
```

## File Locations
- Assembly tests → `asm/`
- Generated .mem → `mem/`
- Testbenches → `testbench/`
- .do files → `do_files/`
- Reports → `docs/test_report.md`

## Your Workflow
```
1. Write .asm test program
2. Run assembler → .mem file
3. Write/update VHDL testbench (loads .mem, checks outputs)
4. vcom all source + testbench
5. vsim -c batch → parse transcript for ASSERT failures
6. Report PASS/FAIL
```

## Test Categories to Cover

### Cat 1: Individual Instructions (one .asm per instruction)
test_nop, test_hlt, test_setc, test_not, test_inc, test_in_out, test_mov, test_swap, test_add, test_sub, test_and, test_iadd, test_cmp, test_shr, test_shl, test_push_pop, test_ldm, test_ldd_std, test_jz, test_jn, test_jc, test_jmp, test_call_ret, test_int_rti

### Cat 2: Flag Behavior
- Z, N, C correct after arithmetic/logical/shift
- Flags NOT changed by MOV, SWAP, PUSH, POP, LDM, LDD, STD

### Cat 3: Data Hazards
- RAW forwarding: EX1→EX1, EX2→EX1, MEM→EX1, WB→EX1
- Load-use: LDD followed immediately by dependent instruction (needs stall)
- Triple dependency chain: A→B→C

### Cat 4: Control Hazards
- Branch taken (flush), branch not taken (no flush)
- ALU sets flag → branch uses it
- Nested CALL/RET

### Cat 5: Structural Hazards
- Fetch vs data memory access (Von-Neumann conflict)

### Cat 6: Interrupt
- Basic interrupt + RTI, interrupt during branch, flag preservation

### Cat 7: Edge Cases
- Reset (PC ← M[0]), SP at boundary, two-word instruction handling

## .do File Template (wave.do)
```tcl
add wave -label CLK /processor_tb/clk
add wave -label Reset /processor_tb/reset
add wave -label Interrupt /processor_tb/interrupt
add wave -label IN_PORT -radix hex /processor_tb/in_port
add wave -label OUT_PORT -radix hex /processor_tb/out_port
add wave -label PC -radix hex /processor_tb/dut/pc
add wave -label SP -radix hex /processor_tb/dut/sp
add wave -label R0 -radix hex /processor_tb/dut/reg_file/regs(0)
add wave -label R1 -radix hex /processor_tb/dut/reg_file/regs(1)
add wave -label R2 -radix hex /processor_tb/dut/reg_file/regs(2)
add wave -label R3 -radix hex /processor_tb/dut/reg_file/regs(3)
add wave -label R4 -radix hex /processor_tb/dut/reg_file/regs(4)
add wave -label R5 -radix hex /processor_tb/dut/reg_file/regs(5)
add wave -label R6 -radix hex /processor_tb/dut/reg_file/regs(6)
add wave -label R7 -radix hex /processor_tb/dut/reg_file/regs(7)
add wave -label Z /processor_tb/dut/ccr(0)
add wave -label N /processor_tb/dut/ccr(1)
add wave -label C /processor_tb/dut/ccr(2)
run -all
```

## Test Report Format (`docs/test_report.md`)
| Test | Category | Status | Details |
|------|----------|--------|---------|
| test_add | Instruction | PASS | R1=5+3=8, Z=0, N=0, C=0 ✓ |
| test_raw | Hazard | FAIL | R2 expected 10, got 0 (forwarding missing) |

## Testbench Pattern
See `agents/VHDL_STYLE_GUIDE.md` → "Testbench Pattern" section for the exact template.
