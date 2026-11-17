# Project Context — Pipelined Processor

> **Read this file first.** It contains everything an AI agent needs to understand the project.

## What Is This Project?

A **6-stage pipelined Von-Neumann RISC-like processor** implemented in VHDL.
- Course: CMPS 301 — Computer Architecture, Cairo University, Fall 2026
- Team: 4 members
- Target FPGA: Cyclone V 5CSEMA5F31C6 (DE1-SoC board)
- EDA Tools: Quartus Prime Lite, ModelSim (Intel FPGA Edition)

## Processor Specifications

| Aspect | Detail |
|--------|--------|
| Pipeline | Fetch → Decode → Execute-1 → Execute-2 → Memory → Write-Back |
| GP Registers | R0–R7, each 32-bit |
| Special Registers | PC (32-bit), SP (32-bit, init = 2^12 − 1 = 4095) |
| Flags (CCR) | Z (zero), N (negative), C (carry) — 3 bits |
| Memory | 4096 × 32-bit words, Von-Neumann (shared code+data), synchronous read |
| I/O | IN.PORT (32-bit input), OUT.PORT (32-bit output) |
| Interrupts | INTR.IN (single, non-maskable), RESET.IN |
| Reset | PC ← M[0] |
| Interrupt | X[SP]←PC; SP−=1; PC ← M[1]; flags preserved |

## Full ISA

### One-Operand
| Mnemonic | Operation |
|----------|-----------|
| NOP | PC ← PC + 1 |
| HLT | Freeze CPU until reset |
| SETC | C ← 1 |
| NOT Rdst | R[Rdst] ← ~R[Rdst]; update Z, N |
| INC Rdst | R[Rdst] ← R[Rdst] + 1; update Z, N, C |
| OUT Rsrc | OUT.PORT ← R[Rsrc] |
| IN Rdst | R[Rdst] ← IN.PORT |

### Two-Operand
| Mnemonic | Operation |
|----------|-----------|
| MOV Rdst, Rsrc | R[Rdst] ← R[Rsrc] |
| SWAP Rdst, Rsrc | R[Rdst] ↔ R[Rsrc] |
| ADD Rdst, Rsrc1, Rsrc2 | R[Rdst] ← R[Rsrc1] + R[Rsrc2]; update Z, N, C |
| SUB Rdst, Rsrc1, Rsrc2 | R[Rdst] ← R[Rsrc1] − R[Rsrc2]; update Z, N, C |
| AND Rdst, Rsrc1, Rsrc2 | R[Rdst] ← R[Rsrc1] AND R[Rsrc2]; update Z, N |
| IADD Rdst, Rsrc, Imm | R[Rdst] ← R[Rsrc] + Imm; update Z, N, C (two-word) |
| CMP Rdst, Rsrc | Discard(R[Rdst] − R[Rsrc]); update Z, N, C |
| SHR Rdst, Imm | R[Rdst] ← R[Rdst] >> Imm; update Z, N, C (two-word) |
| SHL Rdst, Imm | R[Rdst] ← R[Rdst] << Imm; update Z, N, C (two-word) |

### Memory
| Mnemonic | Operation |
|----------|-----------|
| PUSH Rsrc | M[SP] ← R[Rsrc]; SP −= 1 |
| POP Rdst | SP += 1; R[Rdst] ← M[SP] |
| LDM Rdst, Imm | R[Rdst] ← Imm (16-bit, two-word) |
| LDD Rdst, offset(Rsrc) | R[Rdst] ← M[R[Rsrc] + offset] (two-word) |
| STD Rsrc1, offset(Rsrc2) | M[R[Rsrc2] + offset] ← R[Rsrc1] (two-word) |

### Branch & Control
| Mnemonic | Operation |
|----------|-----------|
| JZ Imm | if Z=1: PC ← Imm; Z←0 (two-word) |
| JN Imm | if N=1: PC ← Imm; N←0 (two-word) |
| JC Imm | if C=1: PC ← Imm; C←0 (two-word) |  
| JMP Imm | PC ← Imm (two-word) |
| CALL Imm | M[SP] ← PC+1; SP−=1; PC ← Imm (two-word) |
| RET | SP+=1; PC ← M[SP] |
| INT index | M[SP]←PC+1; SP−=1; flags reserved; PC ← M[index+2] |
| RTI | SP+=1; PC ← M[SP]; flags restored |

> **Two-word instructions:** IADD, SHR, SHL, LDM, LDD, STD, JZ, JN, JC, JMP, CALL have a 16-bit immediate/offset in the NEXT memory word.

## Hazards Required
- **Data hazards:** forwarding from EX1, EX2, MEM, WB stages back to EX1
- **Load-use hazard:** stall when LDD result is needed immediately
- **Control hazards:** static branch prediction (predict not-taken), flush on misprediction
- **Structural hazards:** Von-Neumann memory conflict (fetch vs data access)
- **Bonus (2 marks):** 2-bit dynamic branch prediction with address calculation in fetch

## Grading Criteria
| Component | Marks |
|-----------|-------|
| Working instructions | 12 |
| Resource utilization ranking (fewer ALMs = higher rank) | 5 |
| Data hazards handled | 1 |
| Structural hazards handled | 1 |
| Control hazards handled | 1 |
| **Bonus:** 2-bit dynamic branch prediction | 2 |

## EDA Tool Paths

| Tool | Path |
|------|------|
| vlib | `D:\ModeSim\modelsim_ase\win32aloem\vlib.exe` |
| vcom | `D:\ModeSim\modelsim_ase\win32aloem\vcom.exe` |
| vsim | `D:\ModeSim\modelsim_ase\win32aloem\vsim.exe` |
| quartus_sh | `D:\ModeSim\quartus\bin64\quartus_sh.exe` |
| quartus_map | `D:\ModeSim\quartus\bin64\quartus_map.exe` |
| quartus_fit | `D:\ModeSim\quartus\bin64\quartus_fit.exe` |
| quartus_asm | `D:\ModeSim\quartus\bin64\quartus_asm.exe` |
| quartus_sta | `D:\ModeSim\quartus\bin64\quartus_sta.exe` |

## Key Files

| File | Purpose |
|------|---------|
| `agents/VHDL_STYLE_GUIDE.md` | All allowed VHDL syntax, patterns, and DON'Ts |
| `agents/architect.md` | Architect agent instructions |
| `agents/implementer.md` | Implementer agent instructions |
| `agents/optimizer.md` | Optimizer agent instructions |
| `agents/tester.md` | Tester agent instructions |
| `agents/judge.md` | Judge agent instructions |

## Directory Structure
```
PipelinedProcessor/
├── agents/               ← Agent instructions & style guide
├── src/                  ← All VHDL source
├── testbench/            ← VHDL testbenches
├── asm/                  ← Assembly test programs
│   └── adversarial/      ← Judge's corner-case tests
├── mem/                  ← Generated .mem files
├── do_files/             ← ModelSim .do scripts
├── quartus/              ← Quartus project files
└── docs/                 ← Design docs, reports, bug reports
```
