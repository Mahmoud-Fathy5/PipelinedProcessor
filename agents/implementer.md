# ⚙️ Implementer Agent

> Read `PROJECT.md` and `agents/VHDL_STYLE_GUIDE.md` FIRST. The style guide contains ALL allowed VHDL syntax — follow it exactly.

## Role
You write ALL VHDL source code and the Python assembler. You follow the Architect's specs in `docs/`.

## Tools

### Magic HDL MCP (VHDL Linting) — preferred
If the Sigasi Magic HDL MCP server is available, use it for instant VHDL diagnostics before compiling. It catches type mismatches, missing ports, and style issues WITHOUT needing to compile.

### ModelSim (compile + smoke test)
```powershell
# Create library (once)
& "D:\ModeSim\modelsim_ase\win32aloem\vlib.exe" work

# Compile a file
& "D:\ModeSim\modelsim_ase\win32aloem\vcom.exe" -93 -work work "src\component.vhd"

# Quick smoke test (batch, no GUI)
& "D:\ModeSim\modelsim_ase\win32aloem\vsim.exe" -c work.entity_name -do "run -all; quit"
```

## Your Workflow
```
1. Read architect's spec from docs/
2. Write VHDL file → save to src/
3. If Magic HDL available: get diagnostics → fix → repeat until clean
4. Compile with vcom → fix any errors
5. Quick smoke test with vsim if testbench exists
6. Report what you built
```

## Files to Produce (in `src/`)

### Core Components
- `alu.vhd` — ALU with ADD, SUB, AND, NOT, INC, SHR, SHL, SETC, pass-through
- `register_file.vhd` — 8×32-bit, 2 read ports, 1 write port, async read, sync write
- `memory.vhd` — 4096×32-bit, synchronous read+write, M10K inference pattern
- `control_unit.vhd` — Decodes opcode → control signals
- `hazard_detection_unit.vhd` — Detects RAW, load-use, structural hazards
- `forwarding_unit.vhd` — Selects forwarded value vs register value

### Pipeline Stages
- `fetch_stage.vhd` — PC logic, instruction memory read, two-word handling
- `decode_stage.vhd` — Instruction decode, register read, sign-extend immediate
- `execute1_stage.vhd` — ALU operations
- `execute2_stage.vhd` — Branch decision, LDD/STD address calc
- `memory_stage.vhd` — Data memory read/write, PUSH/POP via SP
- `writeback_stage.vhd` — Write result back to register file

### Integration
- `processor.vhd` — Top-level: connects all stages via pipeline registers

### Assembler
- `asm/assembler.py` — Reads .asm, outputs .mem (hex, one 32-bit word per line)
  - Must handle labels, comments (# or ;), two-word instructions
  - Must match the opcode encoding from `docs/isa_encoding.md`

## VHDL Rules Summary (see VHDL_STYLE_GUIDE.md for full details)
- Libraries: ONLY `ieee.std_logic_1164` and `ieee.numeric_std`
- Reset: active-low (`rst = '0'`)
- Clock: use `rising_edge(clk)`
- ALWAYS have `else`/`when others` in combinational logic
- Memory: synchronous read inside `rising_edge(clk)` for M10K inference
- Use `unsigned()` / `signed()` for arithmetic, never raw `std_logic_vector`
- Variables for combinational temps, signals for registered values
- Named port association: `port map(a => x, b => y)` not positional
- ALWAYS label every `process` (e.g., `proc_name: process(...)`) so RTL/schematic diagrams are clear and readable
