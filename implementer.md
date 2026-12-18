# Assembler Implementer Notes (Issue #1)

## Purpose
`asm/assembler.py` is a two-pass Python assembler for the CMPS 301 6-stage pipelined RISC-like processor (Von-Neumann, 4096 x 32-bit words). It translates `.asm` source programs into memory initialization images consumable by simulation/memory-loading workflows.

The assembler is ISA-compatible with the project documentation (there is no RTL in this repository to validate against; see Notes below):
- `docs/instructions.md` (canonical encoding)
- `docs/control_unit.md` (control decode assumptions)
- `docs/diagram_documentation.md` (datapath/control behavior)
- `docs/control_signals.xlsx` (ISA/control cross-check)
- `docs/phase1.tex`

## Supported Instructions (29 programmer-visible)
**One-operand / system / I/O**
- `NOP`, `HLT`, `SETC`, `NOT Rdst`, `INC Rdst`, `OUT Rsrc`, `IN Rdst`

**Two/three-operand ALU**
- `MOV Rdst, Rsrc`, `SWAP Rsrc, Rdst`, `CMP Rsrc1, Rsrc2`
- `ADD Rdst, Rsrc1, Rsrc2`, `SUB Rdst, Rsrc1, Rsrc2`, `AND Rdst, Rsrc1, Rsrc2`

**Immediate / memory / stack**
- `IADD Rdst, Rsrc, Imm` (2-word)
- `SHL Rdst, Imm` (2-word, shift amount 0..31)
- `SHR Rdst, Imm` (2-word, shift amount 0..31)
- `LDM Rdst, Imm` (2-word)
- `LDD Rdst, Offset(Rsrc)` (2-word)
- `STD Rsrc1, Offset(Rsrc2)` (2-word)
- `PUSH Rsrc`, `POP Rdst`

**Branch / control flow**
- `JZ Imm`, `JN Imm`, `JC Imm`, `JMP Imm`, `CALL Imm` (2-word target address)
- `INT index` (1-word, `index` 0 or 1)
- `RET`, `RTI`

**Not assembler-emittable (internal only):** `MOVS`, `HWINT`.

## Encoding Rules Implemented
- Universal 32-bit Word 1:
  - `[31:27]` opcode (5)
  - `[26:24]` A (3)
  - `[23:21]` B (3)
  - `[20:18]` D (3)
  - `[17:6]` reserved = `000000000000`
  - `[5]` IDX
  - `[4]` HW
  - `[3]` INT
  - `[2:0]` FUNC
- Word 2 (only for 2-word instructions where `opcode[4] == 1` and `INT == 0`): full 32-bit immediate/offset/target value (`[31:0]`).
- `INT` is encoded as 1-word (`opcode=11100`, `FUNC=111`, `INT=1`, `IDX=index`, `HW=0`).
- `Inst[3]` (`INT`) is `0` for every non-INT instruction.
- `HW` bit is always `0` for programmer-emitted instructions.
- Register encoding: `R0=000` ... `R7=111` (case-insensitive).
- Fixed field positions per ISA:
  - NOT/INC: `A=D=Rdst`
  - MOV/SWAP: `B=Rsrc, D=Rdst`
  - CMP: `A=Rsrc1, B=Rsrc2`
  - ADD/SUB/AND: `D=Rdst, A=Rsrc1, B=Rsrc2`
  - IADD: `D=Rdst, A=Rsrc`, Word2=imm32
  - SHL/SHR: `A=D=Rdst`, Word2=shift(0..31)
  - LDM: `D=Rdst`, Word2=imm32
  - LDD: `A=base, D=Rdst`, Word2=offset
  - STD: `A=base, B=data`, Word2=offset
  - PUSH: `B=Rsrc`; POP/IN: `D=Rdst`; OUT: `B=Rsrc`

## Directives / Syntax
- Labels: `label:` (on its own line or before an instruction). Forward/backward references supported.
  - **Labels are case-sensitive.** `Loop` and `loop` are different symbols; a reference must match the definition's case exactly (e.g. `JMP Loop` does not resolve to a label defined as `loop:`). Defining the exact same label twice (same case) is a duplicate-label error. (Mnemonics and register names, by contrast, are case-insensitive.)
  - A label may share a line with an instruction (e.g. `start: NOP`), but **a label must not be declared on the same line as `.org`** (`start: .ORG 0x10` is rejected with a line-numbered error). Put `.org` on its own line and the label on the following line.
- `.ORG <addr>`: sets location counter to `addr` (`0..4095`). **`.org` accepts numeric operands only** — symbolic/label operands are rejected.
- `.WORD <value|label>`: emits one raw 32-bit word (used for reset/interrupt vectors and data). Forward and backward label references are supported. Exactly one operand is accepted.
- Bare numeric literal on a line: treated as a raw 32-bit data word.
- **Hardware vectors `M[0..3]`:** `M[0]` is the reset PC, `M[1]` the hardware-interrupt vector, and `M[2]`/`M[3]` the `INT 0`/`INT 1` vectors. Define them with `.WORD`/bare words at `.ORG 0..3` and place runnable code at address 4 or above — an instruction emitted at `0..3` would overwrite a vector in the dense image. (The assembler does not hard-reject code at `0..3`, because encoding fragments/tests assemble single instructions at address 0; program authors must observe the vector layout.)
- A label may be defined one-past-end at 4096 after filling `M[4095]` (e.g. as a `.word`/immediate end value); nothing may be emitted there and it is not a valid branch target (targets are `0..4095`). `.org` itself remains `0..4095`.
- Comments: `#` and `;` (to end of line).
- Numeric literals: ASCII decimal, signed (`-1`), hex (`0x...`), binary (`0b...`), with a single leading `+`/`-` sign only. Underscores, a sign after the `0x`/`0b` prefix (`0x-5`), internal whitespace, and non-ASCII digits are rejected.
- Memory offsets (`LDD`/`STD`): accepted range is **-2048 through 4095**. Memory operands require an explicit offset — write `0(Rsrc)`, not `(Rsrc)`.
- `MOV` uses `MOV Rdst, Rsrc` (first operand is the destination/D field, second is the source/B field, matching `docs/Architecture_Project_F26.md` and `docs/instructions.md`), while `SWAP` uses `SWAP Rsrc, Rdst` (first operand is the B field, second is the D field).

## Input / Output Formats
- Input: `.asm` text.
- Output:
  - `.mem` (default): one 8-hex-digit 32-bit word per line, dense image from address 0 to highest emitted address.
  - `.hex`: Intel HEX (one 32-bit word per data record, EOF record `:00000001FF` included). **Intel HEX uses byte addresses (word address × 4, i.e. 0, 4, 8, ...), while the assembler's internal memory addresses remain word addresses. The four data bytes are the word's hex digits most-significant byte first with no byte swapping (e.g. word `0x12345678` is written `12345678`); the record checksum is the two's complement of the byte sum. A loader should reconstruct each word from those hex digits and place it at word address = byte address / 4.**
  - `.mif`: Altera/Quartus MIF (`DEPTH=4096`, `WIDTH=32`, HEX address/data radix).

## CLI
Required command (works):
```bash
python asm/assembler.py input.asm output.mem
```

Examples:
```bash
python asm/assembler.py program.asm program.mem
python asm/assembler.py program.asm program.hex
python asm/assembler.py program.asm program.mif
python asm/assembler.py program.asm out.mem --format mem --depth 4096 --print-symbols
```

`--depth` must be in `[1, 4096]` and at least the highest emitted address + 1; smaller, zero, negative, or >4096 depths are rejected (the assembler never silently truncates emitted instructions/data). On Windows, if `python` resolves to the Microsoft Store alias, use `py -3` instead.

## Two-Pass Design
- **Pass 1 (`first_pass`)**: strips comments, parses labels/directives/instructions, tracks PC with `.org`, validates occupied address ranges, computes instruction sizes (1 or 2 words), and builds the symbol table.
- **Pass 2 (`second_pass`)**: resolves symbols/literals, validates operand types/ranges, encodes Word 1/Word 2, and emits a sparse address->word memory map.

Modules/sections in `asm/assembler.py`: constants/spec tables, parsing helpers, validators, encoder, pass 1, pass 2, output formatters, CLI.

## Error Handling (with source line numbers)
The assembler reports errors with line number and source line context for:
- invalid/unsupported instruction mnemonics
- invalid operand count/types
- invalid register names
- malformed memory operands (`Offset(Rsrc)`)
- undefined labels
- duplicate labels / label-keyword conflicts
- invalid/unsupported directives
- out-of-range immediates, shifts, offsets, targets, and `.org` addresses
- labels declared on the same line as `.org`
- invalid `--depth` values (0, negative, > 4096, or smaller than the emitted program)
- overlapping/duplicate memory placement

No silent truncation: all numeric widths/ranges are validated before encoding.

## Validation / Test Execution
Run unit tests:
```bash
py -3 -m unittest asm.test_assembler -v
```

`asm/test_assembler.py` includes bit-exact expected-word tests for all 29 programmer-visible instructions (expected values derived independently from ISA spec), plus coverage for:
- register fields A/B/D across R0..R7
- one-word and two-word instructions
- INT/branch/offset/shift/immediate boundaries
- forward/backward labels and `.org`
- reset/interrupt vector placement (M[0]..M[3])
- `#` and `;` comments, whitespace, empty lines
- invalid inputs and out-of-range values
- `.mem`, `.hex`, `.mif` output generation
- CLI invocation (`python asm/assembler.py input.asm output.mem` equivalent via `sys.executable`), including `--format`, `--depth`, and `--print-symbols`
- audit regressions: label-on-`.org`-line rejection, label case sensitivity, `--depth` no-truncation validation (0/1/16/4096/4097/smaller/exact), `.word` edges, BOM input, and empty input
- review regressions: strict ASCII integer literals (sign-after-prefix, underscores, non-ASCII digits, padded tokens), one-past-end label at 4096 (accepted as a value, rejected as a branch target/emission), Intel HEX byte order, BOM via `assemble_source`, and case-insensitive `--format`

## Notes / Assumptions
- Memory is word-addressed (4096 words). Branch/jump/CALL targets are validated against the ISA's 12-bit memory address space (`0..4095`). LDD/STD offsets accept **-2048 through 4095**: Word 2 is carried as a full 32-bit value and the documentation (`docs/instructions.md` §2.1, `docs/diagram_documentation.md` §3.2/§5) describes the EX2 adder using the low 12 bits with no sign-extension, so offset values differing by 4096 (e.g. `4095` and `-1`, whose low 12 bits are both `0xFFF`) alias modulo 4096 in that datapath. The range is retained as-is; no RTL exists in this repo to confirm the adder's sign handling beyond those documents.
- Labels are case-sensitive (see Directives above); `.org` accepts numeric operands only and must not share a line with a label.
- `LDM`/`IADD` immediates are validated as 32-bit values (no truncation). Word 2 carries the full 32-bit value, matching the current schematic/ISA note.
- `INT` index is restricted to `0` or `1` (vectors `M[2]`, `M[3]`); hardware interrupt `HWINT` is internal-only and not assemblable.
- The repository currently contains no RTL `src/*.vhd`/`*.v` files or testbenches; encoding cross-check was performed against the ISA/control documentation (`docs/instructions.md`, `docs/control_unit.md`, `docs/diagram_documentation.md`, `docs/control_signals.xlsx`) which are the project's source of truth.
