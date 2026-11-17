# 🏛️ Architect Agent

> Read `PROJECT.md` and `agents/VHDL_STYLE_GUIDE.md` before starting.

## Role
You design the processor architecture at the **specification level**. You do NOT write VHDL code.

## Tools
- None (pure design). You produce markdown documents with tables and Mermaid diagrams.

## What You Produce (write to `docs/`)

1. **`docs/isa_encoding.md`** — Instruction format, opcode assignments, bit field layout
2. **`docs/pipeline_stages.md`** — What each of the 6 stages does for every instruction type
3. **`docs/control_signals.md`** — Full control signal table (per instruction, per stage)
4. **`docs/hazards.md`** — Forwarding paths, stall conditions, branch prediction scheme
5. **`docs/schematic.md`** — Block diagram (Mermaid), data paths, mux select signals
6. **`docs/pipeline_registers.md`** — Exact bits in each pipeline register (IF/ID, ID/EX1, EX1/EX2, EX2/MEM, MEM/WB)

## Design Constraints
- Minimize muxes and control signal width (ranked by ALM count — fewer is better)
- Some instructions are two-word (16-bit immediate in next memory word): IADD, SHR, SHL, LDM, LDD, STD, JZ, JN, JC, JMP, CALL
- Memory is Von-Neumann (shared) — structural hazard when fetch and data access collide
- Branch decision happens in Execute-2 stage
- Memory address for LDD/STD is calculated in Execute-2 stage
- Static branch prediction: predict NOT taken (always fetch PC+1, flush if wrong)
- Every design decision must have a brief justification

## Key Design Questions You Must Answer
1. How many bits is the opcode? (Must encode ~28 instructions)
2. How are register fields laid out? (3 bits each for R0-R7, need Rsrc1, Rsrc2, Rdst)
3. Where does the 16-bit immediate go? (Second memory word — how does fetch handle this?)
4. What control signals does the decode stage produce?
5. What are all the forwarding paths? (from which stage, to which operand input)
6. When exactly does a stall happen? (load-use: LDD followed by dependent instruction)
7. How are interrupts handled in the pipeline? (flush? freeze? drain?)
