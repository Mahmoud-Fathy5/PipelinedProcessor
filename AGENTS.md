# Agent System — Quick Reference

> **For any AI tool (OpenCode, Claude Code, Cursor, etc.):**
> Point the AI at `PROJECT.md` for full context, then at the relevant `agents/*.md` file for the role you want it to play.

## How to Use

### In OpenCode / any AI coding CLI:

```
# "Be the architect"
Read PipelinedProcessor/PROJECT.md and PipelinedProcessor/agents/architect.md, then design the ISA encoding.

# "Be the implementer"
Read PipelinedProcessor/PROJECT.md, PipelinedProcessor/agents/VHDL_STYLE_GUIDE.md, and PipelinedProcessor/agents/implementer.md, then build the ALU.

# "Be the optimizer"
Read PipelinedProcessor/PROJECT.md and PipelinedProcessor/agents/optimizer.md, then review src/ for area optimization.

# "Be the tester"
Read PipelinedProcessor/PROJECT.md and PipelinedProcessor/agents/tester.md, then write tests for all one-operand instructions.

# "Be the judge"
Read PipelinedProcessor/PROJECT.md and PipelinedProcessor/agents/judge.md, then attack the branch prediction logic.
```

## Agent Files

| File | Role | Needs VHDL Guide? |
|------|------|:--:|
| `agents/architect.md` | 🏛️ Designs ISA, pipeline, control signals | No |
| `agents/implementer.md` | ⚙️ Writes all VHDL + assembler | **Yes** |
| `agents/optimizer.md` | 🔬 Reviews for area, runs Quartus | **Yes** |
| `agents/tester.md` | 🧪 Writes tests, runs ModelSim | **Yes** |
| `agents/judge.md` | ⚖️ Adversarial — tries to break design | **Yes** |
| `agents/VHDL_STYLE_GUIDE.md` | 📖 All allowed VHDL syntax & patterns | — |
| `PROJECT.md` | 📋 Full project context (ISA, specs, tools) | — |

## Directory Structure
```
PipelinedProcessor/
├── PROJECT.md                ← Read first (full context)
├── AGENTS.md                 ← This file
├── agents/                   ← Agent instructions
│   ├── VHDL_STYLE_GUIDE.md   ← Allowed syntax reference
│   ├── architect.md
│   ├── implementer.md
│   ├── optimizer.md
│   ├── tester.md
│   └── judge.md
├── src/                      ← VHDL source (Implementer)
├── testbench/                ← Testbenches (Tester)
├── asm/                      ← Assembly tests (Tester)
│   └── adversarial/          ← Corner-case tests (Judge)
├── mem/                      ← Generated .mem files
├── do_files/                 ← ModelSim .do scripts
├── quartus/                  ← Quartus project files
└── docs/                     ← Specs, reports, bugs
```

## Recommended Workflow Order
1. 🏛️ **Architect** → produces `docs/isa_encoding.md`, `docs/pipeline_stages.md`, etc.
2. ⚙️ **Implementer** → reads architect's docs, builds VHDL in `src/`
3. 🧪 **Tester** → writes tests, runs simulations, reports in `docs/test_report.md`
4. ⚖️ **Judge** → attacks with corner cases, files bugs in `docs/bug_report.md`
5. 🔬 **Optimizer** → runs Quartus, reports ALMs in `docs/optimization_report.md`
6. Repeat 2–5 until Judge gives PASS verdict
