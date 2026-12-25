#!/usr/bin/env python3
"""Two-pass Python assembler for the CMPS 301 6-stage pipelined processor.

Translates `.asm` assembly programs into 32-bit memory images in `.mem`,
`.hex` (Intel HEX), or `.mif` (Altera/Quartus Memory Initialization File)
format.

ISA & encoding specification source of truth:
    - docs/instructions/instructions.md
    - docs/units/control_unit.md
    - docs/master/architecture.md
    - docs/units/control_signals.xlsx

Universal Word 1 layout (32 bits):
    [31:27] OPCODE   (5 bits)
    [26:24] A        (3 bits)
    [23:21] B        (3 bits)
    [20:18] D        (3 bits)
    [17:6]  RESERVED (12 bits, always 0)
    [5]     IDX      (1 bit, software interrupt vector index)
    [4]     HW       (1 bit, 0 for all programmer instructions)
    [3]     INT      (1 bit, 1 only for INT; 0 for all other instructions)
    [2:0]   FUNC     (3 bits)

Word 2 (for 2-word instructions where opcode[4] == 1 and INT == 0):
    [31:0]  32-bit immediate, offset, or target address

Labels are case-sensitive: ``Loop`` and ``loop`` are different symbols and a
reference must match the definition's case exactly. ``.org`` accepts numeric
operands only, must appear on its own line (no label on the same line), and
memory offsets (LDD/STD) accept -2048..4095. A label may be defined
one-past-end at 4096 after filling ``M[4095]``; nothing may be emitted there
and branch targets remain 0..4095.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from enum import Enum, auto
import os
import re
import sys
from typing import Dict, List, Optional, Sequence, Tuple


MEMORY_DEPTH = 4096
MAX_ADDR = MEMORY_DEPTH - 1  # 4095 (12-bit address space)

INT32_MIN = -(1 << 31)
UINT32_MAX = (1 << 32) - 1
OFFSET12_MIN = -(1 << 11)  # -2048
OFFSET12_MAX = (1 << 12) - 1  # 4095
SHIFT_MIN = 0
SHIFT_MAX = 31

REGISTER_MAP: Dict[str, int] = {f"R{i}": i for i in range(8)}

_LABEL_DEF_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\s*:(.*)$")
_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_MEM_OPERAND_RE = re.compile(r"^([^\s()]+)\s*\(\s*([A-Za-z0-9_]+)\s*\)$")
# Integer literals: an optional single sign followed by ASCII decimal digits,
# 0x-hex digits, or 0b-binary digits. This rejects signs after the 0x/0b
# prefix (``0x-5``), underscores (``0x1_0``), whitespace inside the token,
# and non-ASCII digits, all of which Python's ``int()`` would otherwise accept.
_INT_LITERAL_RE = re.compile(
    r"^[+-]?(?:0[xX][0-9A-Fa-f]+|0[bB][01]+|[0-9]+)$"
)
_HEX_LITERAL_RE = re.compile(
    r"^[+-]?(?:0[xX][0-9A-Fa-f]+|0[bB][01]+|[0-9A-Fa-f]+)$"
)
_ASCII_DIGITS = "0123456789"


class AssemblerError(Exception):
    """Error raised during lexing, parsing, Pass 1, or Pass 2."""

    def __init__(self, line_num: int, message: str, source_line: str = "") -> None:
        self.line_num = line_num
        self.message = message
        self.source_line = source_line
        loc = f"Line {line_num}: " if line_num > 0 else ""
        detail = f" | `{source_line.strip()}`" if source_line.strip() else ""
        super().__init__(f"{loc}{message}{detail}")


class SyntaxForm(Enum):
    """Operand syntax and encoding form for the 29 programmer instructions."""

    NONE = auto()             # NOP, HLT, SETC, RET, RTI
    R_D_ONLY = auto()         # IN, POP (D = Rdst)
    R_B_ONLY = auto()         # OUT, PUSH (B = Rsrc)
    R_AD_SAME = auto()        # NOT, INC (A = D = Rdst)
    R_B_D = auto()            # SWAP (B = Rsrc, D = Rdst)
    R_D_B = auto()            # MOV (D = Rdst, B = Rsrc)
    R_A_B = auto()            # CMP (A = Rsrc1, B = Rsrc2)
    R_D_A_B = auto()          # ADD, SUB, AND (D = Rdst, A = Rsrc1, B = Rsrc2)
    R_D_A_IMM32 = auto()      # IADD (D = Rdst, A = Rsrc, Word2 = imm32)
    R_AD_SHIFT = auto()       # SHL, SHR (A = D = Rdst, Word2 = shift 0..31)
    R_D_IMM32 = auto()        # LDM (D = Rdst, Word2 = imm32)
    MEM_LOAD = auto()         # LDD Rdst, Offset(Rsrc) (A = Rsrc, D = Rdst, Word2 = offset)
    MEM_STORE = auto()        # STD Rsrc1, Offset(Rsrc2) (A = Rsrc2, B = Rsrc1, Word2 = offset)
    TARGET_IMM12 = auto()     # JZ, JN, JC, JMP, CALL (Word2 = addr 0..4095)
    INT_INDEX = auto()        # INT index (1-word, INT=1, IDX=0|1)


@dataclass(frozen=True)
class InstructionSpec:
    """Static ISA specification for one programmer instruction."""

    mnemonic: str
    opcode: int
    func: int
    words: int
    form: SyntaxForm
    is_int: int = 0


ISA_SPECS: Dict[str, InstructionSpec] = {
    # One-operand / zero-operand SYS & IO
    "NOP":  InstructionSpec("NOP",  0b00000, 0b000, 1, SyntaxForm.NONE),
    "HLT":  InstructionSpec("HLT",  0b00000, 0b001, 1, SyntaxForm.NONE),
    "SETC": InstructionSpec("SETC", 0b00000, 0b010, 1, SyntaxForm.NONE),
    "NOT":  InstructionSpec("NOT",  0b00100, 0b101, 1, SyntaxForm.R_AD_SAME),
    "INC":  InstructionSpec("INC",  0b00100, 0b010, 1, SyntaxForm.R_AD_SAME),
    "OUT":  InstructionSpec("OUT",  0b00001, 0b000, 1, SyntaxForm.R_B_ONLY),
    "IN":   InstructionSpec("IN",   0b00001, 0b111, 1, SyntaxForm.R_D_ONLY),

    # Two-operand & three-operand ALU
    "MOV":  InstructionSpec("MOV",  0b00100, 0b111, 1, SyntaxForm.R_D_B),
    "SWAP": InstructionSpec("SWAP", 0b00110, 0b111, 1, SyntaxForm.R_B_D),
    "CMP":  InstructionSpec("CMP",  0b00101, 0b001, 1, SyntaxForm.R_A_B),
    "ADD":  InstructionSpec("ADD",  0b00100, 0b000, 1, SyntaxForm.R_D_A_B),
    "SUB":  InstructionSpec("SUB",  0b00100, 0b001, 1, SyntaxForm.R_D_A_B),
    "AND":  InstructionSpec("AND",  0b00100, 0b100, 1, SyntaxForm.R_D_A_B),

    # Two-word ALU immediate
    "IADD": InstructionSpec("IADD", 0b10100, 0b000, 2, SyntaxForm.R_D_A_IMM32),
    "SHL":  InstructionSpec("SHL",  0b10100, 0b011, 2, SyntaxForm.R_AD_SHIFT),
    "SHR":  InstructionSpec("SHR",  0b10100, 0b110, 2, SyntaxForm.R_AD_SHIFT),
    "LDM":  InstructionSpec("LDM",  0b10100, 0b111, 2, SyntaxForm.R_D_IMM32),

    # Memory operations
    "LDD":  InstructionSpec("LDD",  0b11000, 0b000, 2, SyntaxForm.MEM_LOAD),
    "STD":  InstructionSpec("STD",  0b11000, 0b001, 2, SyntaxForm.MEM_STORE),
    "PUSH": InstructionSpec("PUSH", 0b01000, 0b001, 1, SyntaxForm.R_B_ONLY),
    "POP":  InstructionSpec("POP",  0b01000, 0b000, 1, SyntaxForm.R_D_ONLY),

    # Branch & control flow
    "JZ":   InstructionSpec("JZ",   0b11100, 0b000, 2, SyntaxForm.TARGET_IMM12),
    "JN":   InstructionSpec("JN",   0b11100, 0b010, 2, SyntaxForm.TARGET_IMM12),
    "JC":   InstructionSpec("JC",   0b11100, 0b100, 2, SyntaxForm.TARGET_IMM12),
    "JMP":  InstructionSpec("JMP",  0b11100, 0b110, 2, SyntaxForm.TARGET_IMM12),
    "CALL": InstructionSpec("CALL", 0b11100, 0b111, 2, SyntaxForm.TARGET_IMM12),
    "INT":  InstructionSpec("INT",  0b11100, 0b111, 1, SyntaxForm.INT_INDEX, is_int=1),
    "RET":  InstructionSpec("RET",  0b01100, 0b000, 1, SyntaxForm.NONE),
    "RTI":  InstructionSpec("RTI",  0b01100, 0b010, 1, SyntaxForm.NONE),
}


@dataclass(frozen=True)
class ParsedItem:
    """Intermediate representation of a parsed source statement."""

    line_num: int
    raw_line: str
    address: int
    kind: str  # "INSTRUCTION" | "WORD"
    mnemonic: str
    operands: Tuple[str, ...]
    word_count: int


def strip_comment(line: str) -> str:
    """Remove `#` or `;` comments from a source line."""
    for idx, ch in enumerate(line):
        if ch in ("#", ";"):
            return line[:idx]
    return line


def parse_int_literal(
    token: str, line_num: int, raw_line: str, default_hex: bool = False
) -> int:
    """Parse an ASCII decimal (or hex when default_hex=True), 0x-hex, or 0b-binary signed integer literal.

    Assembly operands are stripped by the lexer before this helper is called;
    the token itself must contain no surrounding or internal whitespace.
    """
    if not token.strip():
        raise AssemblerError(line_num, "Empty numeric literal", raw_line)
    pattern = _HEX_LITERAL_RE if default_hex else _INT_LITERAL_RE
    if not pattern.match(token):
        raise AssemblerError(
            line_num, f"Invalid integer literal '{token}'", raw_line
        )

    sign = 1
    body = token
    if body[0] in ("+", "-"):
        if body[0] == "-":
            sign = -1
        body = body[1:]

    try:
        lower = body.lower()
        if lower.startswith("0x"):
            value = int(lower[2:], 16)
        elif lower.startswith("0b"):
            value = int(lower[2:], 2)
        else:
            value = int(body, 16 if default_hex else 10)
    except ValueError as exc:
        # E.g. a decimal literal beyond Python's int<->str digit limit.
        raise AssemblerError(
            line_num, f"Invalid integer literal '{token}'", raw_line
        ) from exc

    return sign * value


def is_numeric_token(token: str, default_hex: bool = False) -> bool:
    """Return True if token looks like an integer literal rather than a symbol.

    Only ASCII digits count (or ASCII hex digits when default_hex=True);
    non-ASCII digits (which ``str.isdigit`` and ``int()`` accept) are routed
    to label validation and rejected there.
    """
    text = token.strip()
    if not text:
        return False
    if default_hex:
        return bool(_HEX_LITERAL_RE.match(text))
    if text[0] in ("+", "-"):
        return len(text) > 1 and text[1] in _ASCII_DIGITS
    return text[0] in _ASCII_DIGITS


def parse_register(token: str, line_num: int, raw_line: str) -> int:
    """Parse a general-purpose register R0..R7 (case-insensitive)."""
    key = token.strip().upper()
    if key not in REGISTER_MAP:
        raise AssemblerError(
            line_num,
            f"Invalid register '{token}'; expected R0..R7",
            raw_line,
        )
    return REGISTER_MAP[key]


def resolve_value_or_symbol(
    token: str,
    symbols: Dict[str, int],
    line_num: int,
    raw_line: str,
    allow_symbol: bool = True,
    default_hex: bool = False,
) -> int:
    """Resolve an integer literal or (when allowed) a symbolic label."""
    text = token.strip()
    if default_hex:
        if allow_symbol and text in symbols:
            return symbols[text]
        if text.upper() in REGISTER_MAP:
            raise AssemblerError(
                line_num,
                f"Expected immediate or label, got register '{token}'",
                raw_line,
            )
        if is_numeric_token(text, default_hex=True):
            return parse_int_literal(text, line_num, raw_line, default_hex=True)
    elif is_numeric_token(text):
        return parse_int_literal(text, line_num, raw_line)

    if not allow_symbol:
        raise AssemblerError(
            line_num,
            f"Expected numeric literal, got '{token}'",
            raw_line,
        )

    if text.upper() in REGISTER_MAP:
        raise AssemblerError(
            line_num,
            f"Expected immediate or label, got register '{token}'",
            raw_line,
        )

    if not _IDENT_RE.match(text):
        raise AssemblerError(
            line_num,
            f"Invalid immediate or label '{token}'",
            raw_line,
        )

    if text not in symbols:
        raise AssemblerError(line_num, f"Undefined label '{text}'", raw_line)
    return symbols[text]


def validate_range(
    value: int,
    min_val: int,
    max_val: int,
    label: str,
    line_num: int,
    raw_line: str,
) -> int:
    """Ensure value lies within [min_val, max_val] with no silent truncation."""
    if value < min_val or value > max_val:
        # Avoid formatting absurd literals (e.g. 5000 hex digits) as decimal,
        # which can exceed Python's int-to-str digit limit and mask the
        # AssemblerError with a bare ValueError.
        if abs(value).bit_length() <= 1024:
            display = str(value)
        else:
            display = f"<{abs(value).bit_length()}-bit integer>"
        raise AssemblerError(
            line_num,
            f"{label} value {display} out of range [{min_val}, {max_val}]",
            raw_line,
        )
    return value


def split_operands(rest: str, line_num: int, raw_line: str) -> Tuple[str, ...]:
    """Split comma-separated operands and reject empty/dangling commas."""
    text = rest.strip()
    if not text:
        return ()
    parts = [part.strip() for part in text.split(",")]
    if any(part == "" for part in parts):
        raise AssemblerError(
            line_num, f"Malformed operand list '{rest.strip()}'", raw_line
        )
    return tuple(parts)


def parse_memory_operand(
    token: str, line_num: int, raw_line: str
) -> Tuple[str, int]:
    """Parse `Offset(Rreg)` into `(offset_token, base_reg_num)`."""
    match = _MEM_OPERAND_RE.match(token.strip())
    if not match:
        raise AssemblerError(
            line_num,
            f"Invalid memory operand '{token}'; expected Offset(Rreg)",
            raw_line,
        )
    offset_tok, reg_tok = match.group(1), match.group(2)
    base_reg = parse_register(reg_tok, line_num, raw_line)
    return offset_tok, base_reg


def encode_word1(
    opcode: int,
    func: int,
    reg_a: int = 0,
    reg_b: int = 0,
    reg_d: int = 0,
    idx: int = 0,
    hw: int = 0,
    is_int: int = 0,
) -> int:
    """Pack a 32-bit Word 1 instruction according to the universal layout."""
    for name, val, width in (
        ("opcode", opcode, 5),
        ("A", reg_a, 3),
        ("B", reg_b, 3),
        ("D", reg_d, 3),
        ("IDX", idx, 1),
        ("HW", hw, 1),
        ("INT", is_int, 1),
        ("FUNC", func, 3),
    ):
        if val < 0 or val >= (1 << width):
            raise ValueError(f"Field {name}={val} exceeds {width}-bit width")

    word = (
        ((opcode & 0x1F) << 27)
        | ((reg_a & 0x7) << 24)
        | ((reg_b & 0x7) << 21)
        | ((reg_d & 0x7) << 18)
        | ((idx & 0x1) << 5)
        | ((hw & 0x1) << 4)
        | ((is_int & 0x1) << 3)
        | (func & 0x7)
    )
    return word


def encode_word2(value: int) -> int:
    """Convert a validated 32-bit signed/unsigned integer to 32-bit unsigned."""
    return value & 0xFFFFFFFF


def first_pass(
    lines: Sequence[str], default_hex: bool = False
) -> Tuple[List[ParsedItem], Dict[str, int]]:
    """Pass 1: Parse lines, process `.org`, track addresses, build symbol table."""
    items: List[ParsedItem] = []
    symbols: Dict[str, int] = {}
    occupied: set[int] = set()
    pc = 0

    for line_num, raw_line in enumerate(lines, start=1):
        clean = strip_comment(raw_line).strip()
        # Tolerate a UTF-8 BOM when lines come from ``assemble_lines`` /
        # ``assemble_source`` directly (files are read with utf-8-sig).
        if clean.startswith("\ufeff"):
            clean = clean[1:].strip()
        if not clean:
            continue

        labels_on_line: List[str] = []
        # Support zero or more `label:` prefixes on a line.
        # Labels are case-sensitive: symbols are stored/looked up exactly
        # as written, so `Loop` and `loop` are distinct symbols.
        while True:
            label_match = _LABEL_DEF_RE.match(clean)
            if not label_match:
                break
            label_name = label_match.group(1)
            upper_label = label_name.upper()
            if upper_label in REGISTER_MAP or upper_label in ISA_SPECS:
                raise AssemblerError(
                    line_num,
                    f"Label '{label_name}' conflicts with reserved keyword",
                    raw_line,
                )
            if label_name in symbols:
                raise AssemblerError(
                    line_num,
                    f"Duplicate label '{label_name}' (first defined at address 0x{symbols[label_name]:03X})",
                    raw_line,
                )
            # A label may sit one-past-end (4096) after filling M[4095].
            # Emitting a word or branching there is still rejected by the
            # emission / target-range checks in Pass 1 / Pass 2.
            if pc > MEMORY_DEPTH:
                raise AssemblerError(
                    line_num,
                    f"Label '{label_name}' address {pc} exceeds 4K memory [0, {MEMORY_DEPTH}]",
                    raw_line,
                )
            symbols[label_name] = pc
            labels_on_line.append(label_name)
            clean = label_match.group(2).strip()
            if not clean:
                break

        if not clean:
            continue

        # Split leading mnemonic / directive / bare numeric word from operands.
        parts = clean.split(None, 1)
        head = parts[0]
        rest = parts[1] if len(parts) > 1 else ""
        head_upper = head.upper()

        if head_upper == ".ORG":
            if labels_on_line:
                raise AssemblerError(
                    line_num,
                    f"Label '{labels_on_line[0]}' must not be declared on the same line as '.org'; "
                    "put '.org' on its own line and the label on the following line",
                    raw_line,
                )
            if not rest.strip():
                raise AssemblerError(
                    line_num, "'.org' directive requires an address operand", raw_line
                )
            ops = split_operands(rest, line_num, raw_line)
            if len(ops) != 1:
                raise AssemblerError(
                    line_num, "'.org' directive takes exactly one address operand", raw_line
                )
            target_addr = parse_int_literal(
                ops[0], line_num, raw_line, default_hex=default_hex
            )
            validate_range(target_addr, 0, MAX_ADDR, ".org address", line_num, raw_line)
            pc = target_addr
            continue

        if head_upper == ".WORD":
            ops = split_operands(rest, line_num, raw_line)
            if len(ops) != 1:
                raise AssemblerError(
                    line_num, "'.word' directive takes exactly one operand", raw_line
                )
            word_count = 1
            if pc in occupied:
                raise AssemblerError(
                    line_num,
                    f"Memory address 0x{pc:03X} ({pc}) already occupied",
                    raw_line,
                )
            if pc > MAX_ADDR:
                raise AssemblerError(
                    line_num,
                    f"Address {pc} exceeds memory depth {MEMORY_DEPTH}",
                    raw_line,
                )
            occupied.add(pc)
            items.append(
                ParsedItem(
                    line_num=line_num,
                    raw_line=raw_line,
                    address=pc,
                    kind="WORD",
                    mnemonic=".WORD",
                    operands=ops,
                    word_count=word_count,
                )
            )
            pc += word_count
            continue

        if head_upper.startswith("."):
            raise AssemblerError(
                line_num, f"Unsupported directive '{head}'", raw_line
            )

        if head_upper not in ISA_SPECS:
            # Bare numeric word (commonly used after .org 0..3 for vectors/data).
            # Checked AFTER ISA_SPECS so mnemonics like ADD are not parsed as hex.
            if is_numeric_token(head, default_hex=default_hex):
                if rest.strip():
                    raise AssemblerError(
                        line_num,
                        f"Unexpected tokens after data word '{head}'",
                        raw_line,
                    )
                if pc in occupied:
                    raise AssemblerError(
                        line_num,
                        f"Memory address 0x{pc:03X} ({pc}) already occupied",
                        raw_line,
                    )
                if pc > MAX_ADDR:
                    raise AssemblerError(
                        line_num,
                        f"Address {pc} exceeds memory depth {MEMORY_DEPTH}",
                        raw_line,
                    )
                occupied.add(pc)
                items.append(
                    ParsedItem(
                        line_num=line_num,
                        raw_line=raw_line,
                        address=pc,
                        kind="WORD",
                        mnemonic=".WORD",
                        operands=(head,),
                        word_count=1,
                    )
                )
                pc += 1
                continue
            raise AssemblerError(
                line_num, f"Invalid or unsupported opcode '{head}'", raw_line
            )

        spec = ISA_SPECS[head_upper]
        ops = split_operands(rest, line_num, raw_line)

        if pc + spec.words - 1 > MAX_ADDR:
            raise AssemblerError(
                line_num,
                f"Instruction '{head_upper}' at address {pc} exceeds 4K memory [0, {MAX_ADDR}]",
                raw_line,
            )
        for offset in range(spec.words):
            addr = pc + offset
            if addr in occupied:
                raise AssemblerError(
                    line_num,
                    f"Memory address 0x{addr:03X} ({addr}) already occupied",
                    raw_line,
                )
            occupied.add(addr)

        items.append(
            ParsedItem(
                line_num=line_num,
                raw_line=raw_line,
                address=pc,
                kind="INSTRUCTION",
                mnemonic=head_upper,
                operands=ops,
                word_count=spec.words,
            )
        )
        pc += spec.words

    return items, symbols


def _expect_operand_count(
    item: ParsedItem, expected: int
) -> None:
    if len(item.operands) != expected:
        raise AssemblerError(
            item.line_num,
            f"Instruction '{item.mnemonic}' expects {expected} operand(s), got {len(item.operands)}",
            item.raw_line,
        )


def encode_instruction(
    item: ParsedItem, symbols: Dict[str, int], default_hex: bool = False
) -> List[int]:
    """Encode a single parsed instruction into 1 or 2 32-bit words."""
    spec = ISA_SPECS[item.mnemonic]
    form = spec.form
    ln = item.line_num
    raw = item.raw_line

    if form == SyntaxForm.NONE:
        _expect_operand_count(item, 0)
        return [encode_word1(spec.opcode, spec.func)]

    if form == SyntaxForm.R_D_ONLY:
        _expect_operand_count(item, 1)
        reg_d = parse_register(item.operands[0], ln, raw)
        return [encode_word1(spec.opcode, spec.func, reg_d=reg_d)]

    if form == SyntaxForm.R_B_ONLY:
        _expect_operand_count(item, 1)
        reg_b = parse_register(item.operands[0], ln, raw)
        return [encode_word1(spec.opcode, spec.func, reg_b=reg_b)]

    if form == SyntaxForm.R_AD_SAME:
        _expect_operand_count(item, 1)
        reg = parse_register(item.operands[0], ln, raw)
        return [encode_word1(spec.opcode, spec.func, reg_a=reg, reg_d=reg)]

    if form == SyntaxForm.R_D_B:
        # MOV Rdst, Rsrc (matches docs/master/Architecture_Project_F26.md & docs/instructions/instructions.md):
        # first operand is D/dest, second is B/source.
        _expect_operand_count(item, 2)
        reg_d = parse_register(item.operands[0], ln, raw)
        reg_b = parse_register(item.operands[1], ln, raw)
        return [encode_word1(spec.opcode, spec.func, reg_b=reg_b, reg_d=reg_d)]

    if form == SyntaxForm.R_B_D:
        # SWAP Rsrc, Rdst per docs/instructions/instructions.md §1.2:
        # first operand is B/source, second is D/dest.
        _expect_operand_count(item, 2)
        reg_b = parse_register(item.operands[0], ln, raw)
        reg_d = parse_register(item.operands[1], ln, raw)
        return [encode_word1(spec.opcode, spec.func, reg_b=reg_b, reg_d=reg_d)]

    if form == SyntaxForm.R_A_B:
        _expect_operand_count(item, 2)
        reg_a = parse_register(item.operands[0], ln, raw)
        reg_b = parse_register(item.operands[1], ln, raw)
        return [encode_word1(spec.opcode, spec.func, reg_a=reg_a, reg_b=reg_b)]

    if form == SyntaxForm.R_D_A_B:
        _expect_operand_count(item, 3)
        reg_d = parse_register(item.operands[0], ln, raw)
        reg_a = parse_register(item.operands[1], ln, raw)
        reg_b = parse_register(item.operands[2], ln, raw)
        return [
            encode_word1(
                spec.opcode, spec.func, reg_a=reg_a, reg_b=reg_b, reg_d=reg_d
            )
        ]

    if form == SyntaxForm.R_D_A_IMM32:
        _expect_operand_count(item, 3)
        reg_d = parse_register(item.operands[0], ln, raw)
        reg_a = parse_register(item.operands[1], ln, raw)
        imm = resolve_value_or_symbol(
            item.operands[2], symbols, ln, raw, default_hex=default_hex
        )
        validate_range(imm, INT32_MIN, UINT32_MAX, "Immediate", ln, raw)
        return [
            encode_word1(spec.opcode, spec.func, reg_a=reg_a, reg_d=reg_d),
            encode_word2(imm),
        ]

    if form == SyntaxForm.R_AD_SHIFT:
        _expect_operand_count(item, 2)
        reg = parse_register(item.operands[0], ln, raw)
        shift_amt = resolve_value_or_symbol(
            item.operands[1], symbols, ln, raw, allow_symbol=False, default_hex=default_hex
        )
        validate_range(shift_amt, SHIFT_MIN, SHIFT_MAX, "Shift amount", ln, raw)
        return [
            encode_word1(spec.opcode, spec.func, reg_a=reg, reg_d=reg),
            encode_word2(shift_amt),
        ]

    if form == SyntaxForm.R_D_IMM32:
        _expect_operand_count(item, 2)
        reg_d = parse_register(item.operands[0], ln, raw)
        imm = resolve_value_or_symbol(
            item.operands[1], symbols, ln, raw, default_hex=default_hex
        )
        validate_range(imm, INT32_MIN, UINT32_MAX, "Immediate", ln, raw)
        return [
            encode_word1(spec.opcode, spec.func, reg_d=reg_d),
            encode_word2(imm),
        ]

    if form == SyntaxForm.MEM_LOAD:
        _expect_operand_count(item, 2)
        reg_d = parse_register(item.operands[0], ln, raw)
        off_tok, reg_base = parse_memory_operand(item.operands[1], ln, raw)
        offset = resolve_value_or_symbol(
            off_tok, symbols, ln, raw, default_hex=default_hex
        )
        validate_range(offset, OFFSET12_MIN, OFFSET12_MAX, "Memory offset", ln, raw)
        return [
            encode_word1(spec.opcode, spec.func, reg_a=reg_base, reg_d=reg_d),
            encode_word2(offset),
        ]

    if form == SyntaxForm.MEM_STORE:
        _expect_operand_count(item, 2)
        reg_data = parse_register(item.operands[0], ln, raw)
        off_tok, reg_base = parse_memory_operand(item.operands[1], ln, raw)
        offset = resolve_value_or_symbol(
            off_tok, symbols, ln, raw, default_hex=default_hex
        )
        validate_range(offset, OFFSET12_MIN, OFFSET12_MAX, "Memory offset", ln, raw)
        return [
            encode_word1(spec.opcode, spec.func, reg_a=reg_base, reg_b=reg_data),
            encode_word2(offset),
        ]

    if form == SyntaxForm.TARGET_IMM12:
        _expect_operand_count(item, 1)
        target = resolve_value_or_symbol(
            item.operands[0], symbols, ln, raw, default_hex=default_hex
        )
        validate_range(target, 0, MAX_ADDR, "Branch/jump target", ln, raw)
        return [
            encode_word1(spec.opcode, spec.func),
            encode_word2(target),
        ]

    if form == SyntaxForm.INT_INDEX:
        _expect_operand_count(item, 1)
        index = resolve_value_or_symbol(
            item.operands[0], symbols, ln, raw, allow_symbol=False, default_hex=default_hex
        )
        validate_range(index, 0, 1, "Interrupt index", ln, raw)
        return [
            encode_word1(spec.opcode, spec.func, idx=index, hw=0, is_int=1),
        ]

    raise AssertionError(f"Unhandled syntax form: {form}")


def second_pass(
    items: Sequence[ParsedItem], symbols: Dict[str, int], default_hex: bool = False
) -> Dict[int, int]:
    """Pass 2: Resolve symbolic labels and encode every item into 32-bit words."""
    memory: Dict[int, int] = {}

    for item in items:
        if item.kind == "WORD":
            val = resolve_value_or_symbol(
                item.operands[0],
                symbols,
                item.line_num,
                item.raw_line,
                default_hex=default_hex,
            )
            validate_range(
                val, INT32_MIN, UINT32_MAX, "32-bit word", item.line_num, item.raw_line
            )
            memory[item.address] = encode_word2(val)
            continue

        words = encode_instruction(item, symbols, default_hex=default_hex)
        for offset, word in enumerate(words):
            memory[item.address + offset] = word

    return memory


def assemble_lines(
    lines: Sequence[str], default_hex: bool = False
) -> Tuple[Dict[int, int], Dict[str, int]]:
    """Run two-pass assembly on source lines, returning `(memory_map, symbols)`."""
    items, symbols = first_pass(lines, default_hex=default_hex)
    memory = second_pass(items, symbols, default_hex=default_hex)
    return memory, symbols


def assemble_source(
    source: str, default_hex: bool = False
) -> Tuple[Dict[int, int], Dict[str, int]]:
    """Assemble full source text into `(memory_map, symbols)`."""
    # Split only on \\n / \\r\\n / \\r.  ``str.splitlines`` would also split on
    # \\v, \\f, \\x85, \\u2028/\\u2029 etc., silently turning text after such a
    # character inside a comment into a new source line.
    normalized = source.replace("\r\n", "\n").replace("\r", "\n")
    return assemble_lines(normalized.split("\n"), default_hex=default_hex)


def build_dense_image(
    memory: Dict[int, int], depth: Optional[int] = None
) -> List[int]:
    """Materialize a dense 0-based memory word list (gaps filled with 0x00000000).

    When ``depth`` is given it must be in ``[1, MEMORY_DEPTH]`` and must be
    at least the highest emitted address + 1.  A smaller depth is rejected
    with ``ValueError`` rather than silently truncating emitted words.
    """
    for addr in memory:
        if addr < 0 or addr > MAX_ADDR:
            raise ValueError(
                f"Memory address {addr} out of range [0, {MAX_ADDR}]"
            )
    if depth is not None:
        if depth < 1 or depth > MEMORY_DEPTH:
            raise ValueError(
                f"Requested depth {depth} out of range [1, {MEMORY_DEPTH}]"
            )
        required = (max(memory.keys()) + 1) if memory else 0
        if depth < required:
            raise ValueError(
                f"Requested depth {depth} is smaller than the emitted program "
                f"({required} words, highest address 0x{required - 1:03X}); "
                "refusing to silently truncate emitted instructions/data"
            )
        max_len = depth
    elif not memory:
        return []
    else:
        max_len = max(memory.keys()) + 1

    return [memory.get(addr, 0) & 0xFFFFFFFF for addr in range(max_len)]


def format_mem(memory: Dict[int, int], depth: Optional[int] = None) -> str:
    """Format memory image as `.mem` (one 8-hex-digit 32-bit word per line)."""
    words = build_dense_image(memory, depth=depth)
    if not words:
        return ""
    return "\n".join(f"{word:08X}" for word in words) + "\n"


def format_hex(memory: Dict[int, int], depth: Optional[int] = None) -> str:
    """Format memory image as 32-bit word Intel HEX (`.hex`).

    Record addresses are *byte* addresses (word address * 4, since each
    word is 4 bytes); internal memory addresses remain word addresses.
    Each data record carries one word as eight hex digits, most-significant
    byte first (e.g. word ``0x12345678`` is written ``12345678`` with no byte
    swapping), followed by the two's-complement checksum. A loader for this
    project's word-addressed memory reads the record's hex digits in order
    to reconstruct the word at byte address / 4.
    """
    words = build_dense_image(memory, depth=depth)
    lines: List[str] = []
    for addr, word in enumerate(words):
        byte_addr = addr * 4
        b0 = (word >> 24) & 0xFF
        b1 = (word >> 16) & 0xFF
        b2 = (word >> 8) & 0xFF
        b3 = word & 0xFF
        rec_bytes = [
            0x04,
            (byte_addr >> 8) & 0xFF,
            byte_addr & 0xFF,
            0x00,
            b0,
            b1,
            b2,
            b3,
        ]
        checksum = (-sum(rec_bytes)) & 0xFF
        lines.append(f":04{byte_addr:04X}00{word:08X}{checksum:02X}")
    lines.append(":00000001FF")
    return "\n".join(lines) + "\n"


def format_mif(memory: Dict[int, int], depth: int = MEMORY_DEPTH) -> str:
    """Format memory image as Altera/Quartus `.mif` (32-bit wide)."""
    if depth <= 0 or depth > MEMORY_DEPTH:
        raise ValueError(f"MIF depth {depth} out of range [1, {MEMORY_DEPTH}]")

    words = build_dense_image(memory, depth=depth)
    header = [
        f"DEPTH = {depth};",
        "WIDTH = 32;",
        "ADDRESS_RADIX = HEX;",
        "DATA_RADIX = HEX;",
        "CONTENT BEGIN",
    ]
    body: List[str] = []
    addr = 0
    while addr < depth:
        val = words[addr]
        run_end = addr
        while run_end + 1 < depth and words[run_end + 1] == val:
            run_end += 1
        if run_end == addr:
            body.append(f"    {addr:03X} : {val:08X};")
        else:
            body.append(f"    [{addr:03X}..{run_end:03X}] : {val:08X};")
        addr = run_end + 1

    footer = ["END;"]
    return "\n".join(header + body + footer) + "\n"


def infer_output_format(output_path: str, explicit_format: Optional[str]) -> str:
    """Determine output format (`mem`, `hex`, or `mif`)."""
    if explicit_format is not None:
        fmt = explicit_format.lower().lstrip(".")
    else:
        ext = os.path.splitext(output_path)[1].lower().lstrip(".")
        fmt = ext if ext else "mem"

    if fmt not in ("mem", "hex", "mif"):
        raise ValueError(
            f"Unsupported output format '{fmt}'; expected mem, hex, or mif"
        )
    return fmt


def render_output(
    memory: Dict[int, int], fmt: str, depth: Optional[int] = None
) -> str:
    """Render assembled memory map into the selected format string."""
    if fmt == "mem":
        return format_mem(memory, depth=depth)
    if fmt == "hex":
        return format_hex(memory, depth=depth)
    if fmt == "mif":
        return format_mif(memory, depth=MEMORY_DEPTH if depth is None else depth)
    raise ValueError(f"Unsupported output format '{fmt}'")


def assemble_file(
    input_path: str,
    output_path: str,
    output_format: Optional[str] = None,
    depth: Optional[int] = None,
    default_hex: bool = False,
) -> Tuple[Dict[int, int], Dict[str, int]]:
    """Read `.asm` from `input_path` and write assembled output to `output_path`."""
    with open(input_path, "r", encoding="utf-8-sig") as fh:
        source = fh.read()

    fmt = infer_output_format(output_path, output_format)
    memory, symbols = assemble_source(source, default_hex=default_hex)
    rendered = render_output(memory, fmt, depth=depth)

    out_dir = os.path.dirname(os.path.abspath(output_path))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(output_path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(rendered)

    return memory, symbols


def _format_choice(value: str) -> str:
    """Normalize a ``--format`` value like output extensions are normalized."""
    return value.lower().lstrip(".")


def build_arg_parser() -> argparse.ArgumentParser:
    """Create the CLI argument parser."""
    parser = argparse.ArgumentParser(
        description="Two-pass Python assembler for the 6-stage pipelined processor."
    )
    parser.add_argument("input", nargs="?", help="Path to input .asm file")
    parser.add_argument("output", nargs="?", help="Path to output .mem/.hex/.mif file")
    parser.add_argument(
        "-f",
        "--format",
        type=_format_choice,
        choices=("mem", "hex", "mif"),
        default=None,
        help="Output format override (defaults to output file extension, or mem)",
    )
    parser.add_argument(
        "--depth",
        type=int,
        default=None,
        help="Optional explicit memory depth in [1, 4096]; must cover the emitted program (default: max_addr+1 for mem/hex, 4096 for mif)",
    )
    parser.add_argument(
        "--print-symbols",
        action="store_true",
        help="Print resolved symbol table to stdout",
    )
    parser.add_argument(
        "--hex",
        action="store_true",
        help="Interpret unprefixed integer literals as hexadecimal (for official asm/testcases/*.asm)",
    )
    return parser


def main(argv: Optional[Sequence[str]] = None) -> int:
    """CLI entry point."""
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    if not args.input or not args.output:
        parser.print_usage(sys.stderr)
        print("Error: both input and output paths are required.", file=sys.stderr)
        return 2

    try:
        memory, symbols = assemble_file(
            args.input,
            args.output,
            output_format=args.format,
            depth=args.depth,
            default_hex=args.hex,
        )
    except (AssemblerError, OSError, ValueError) as exc:
        print(f"Assembly failed: {exc}", file=sys.stderr)
        return 1

    if args.print_symbols:
        for name, addr in sorted(symbols.items(), key=lambda kv: kv[1]):
            print(f"{name} = 0x{addr:03X} ({addr})")

    return 0


if __name__ == "__main__":
    sys.exit(main())
