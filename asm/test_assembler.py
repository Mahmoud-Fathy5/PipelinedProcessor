#!/usr/bin/env python3
"""Independent bit-exact unit tests for the two-pass assembler (`asm/assembler.py`).

All expected 32-bit instruction words in this test suite are computed directly
from the ISA bit specification in `docs/instructions/instructions.md`
(without importing or reusing encoder helpers from `asm/assembler.py`).
"""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import assembler  # noqa: E402


def expected_word1_from_bits(
    opcode_bits: str,
    a_bits: str,
    b_bits: str,
    d_bits: str,
    idx_bit: str,
    hw_bit: str,
    int_bit: str,
    func_bits: str,
) -> int:
    """Independently assemble a 32-bit bitstring from explicit ISA fields."""
    bitstring = (
        opcode_bits
        + a_bits
        + b_bits
        + d_bits
        + ("0" * 12)  # RESERVED[17:6]
        + idx_bit
        + hw_bit
        + int_bit
        + func_bits
    )
    assert len(bitstring) == 32
    return int(bitstring, 2)


class TestAll29InstructionsBitExact(unittest.TestCase):
    """Verify bit-exact encoding of all 29 programmer instructions."""

    def test_all_29_instructions_exact_words_and_inst3(self) -> None:
        cases = [
            # (asm, expected_words, expected_inst3_word1)
            ("NOP",              [0x00000000], 0),
            ("HLT",              [0x00000001], 0),
            ("SETC",             [0x00000002], 0),
            ("NOT R2",           [expected_word1_from_bits("00100", "010", "000", "010", "0", "0", "0", "101")], 0),
            ("INC R5",           [expected_word1_from_bits("00100", "101", "000", "101", "0", "0", "0", "010")], 0),
            ("OUT R3",           [expected_word1_from_bits("00001", "000", "011", "000", "0", "0", "0", "000")], 0),
            ("IN R4",            [expected_word1_from_bits("00001", "000", "000", "100", "0", "0", "0", "111")], 0),
            ("MOV R1, R2",       [expected_word1_from_bits("00100", "000", "010", "001", "0", "0", "0", "111")], 0),
            ("SWAP R6, R7",      [expected_word1_from_bits("00110", "000", "110", "111", "0", "0", "0", "111")], 0),
            ("CMP R1, R7",       [expected_word1_from_bits("00101", "001", "111", "000", "0", "0", "0", "001")], 0),
            ("ADD R3, R1, R2",   [0x214C0000], 0),  # Explicit example from docs/instructions/instructions.md
            ("SUB R4, R5, R6",   [expected_word1_from_bits("00100", "101", "110", "100", "0", "0", "0", "001")], 0),
            ("AND R7, R0, R3",   [expected_word1_from_bits("00100", "000", "011", "111", "0", "0", "0", "100")], 0),
            ("IADD R3, R1, 42",  [expected_word1_from_bits("10100", "001", "000", "011", "0", "0", "0", "000"), 42], 0),
            ("SHL R2, 5",        [expected_word1_from_bits("10100", "010", "000", "010", "0", "0", "0", "011"), 5], 0),
            ("SHR R6, 31",       [expected_word1_from_bits("10100", "110", "000", "110", "0", "0", "0", "110"), 31], 0),
            ("LDM R1, 0x1234",   [expected_word1_from_bits("10100", "000", "000", "001", "0", "0", "0", "111"), 0x1234], 0),
            ("LDD R2, 5(R1)",    [0xC1080000, 0x00000005], 0),  # Explicit example from docs/instructions/instructions.md
            ("STD R4, 8(R5)",    [0xC5800001, 0x00000008], 0),  # Explicit example from docs/instructions/instructions.md
            ("PUSH R7",          [expected_word1_from_bits("01000", "000", "111", "000", "0", "0", "0", "001")], 0),
            ("POP R0",           [expected_word1_from_bits("01000", "000", "000", "000", "0", "0", "0", "000")], 0),
            ("JZ 0x020",         [expected_word1_from_bits("11100", "000", "000", "000", "0", "0", "0", "000"), 0x020], 0),
            ("JN 0x040",         [expected_word1_from_bits("11100", "000", "000", "000", "0", "0", "0", "010"), 0x040], 0),
            ("JC 0x060",         [expected_word1_from_bits("11100", "000", "000", "000", "0", "0", "0", "100"), 0x060], 0),
            ("JMP 0x100",        [0xE0000006, 0x00000100], 0),  # Explicit example from docs/instructions/instructions.md
            ("CALL 0x100",       [0xE0000007, 0x00000100], 0),  # Explicit example from docs/instructions/instructions.md
            ("INT 0",            [0xE000000F], 1),              # Explicit example from docs/instructions/instructions.md
            ("INT 1",            [0xE000002F], 1),              # Explicit example from docs/instructions/instructions.md
            ("RET",              [expected_word1_from_bits("01100", "000", "000", "000", "0", "0", "0", "000")], 0),
            ("RTI",              [expected_word1_from_bits("01100", "000", "000", "000", "0", "0", "0", "010")], 0),
        ]

        # Verify all 29 mnemonics are exercised
        seen_mnemonics = {asm_line.split()[0] for asm_line, _, _ in cases}
        self.assertEqual(len(seen_mnemonics), 29)
        self.assertEqual(seen_mnemonics, set(assembler.ISA_SPECS.keys()))

        for asm_line, expected_words, expected_inst3 in cases:
            with self.subTest(asm=asm_line):
                mem, _ = assembler.assemble_source(asm_line)
                actual_words = [mem[i] for i in range(len(expected_words))]
                self.assertEqual(actual_words, expected_words)
                self.assertEqual((actual_words[0] >> 3) & 1, expected_inst3)
                # HW bit[4] must always be 0 for programmer instructions
                self.assertEqual((actual_words[0] >> 4) & 1, 0)
                # Reserved[17:6] must always be 0
                self.assertEqual((actual_words[0] >> 6) & 0xFFF, 0)

    def test_all_registers_r0_through_r7_and_case_insensitivity(self) -> None:
        for idx in range(8):
            reg_bits = f"{idx:03b}"
            # Test A, B, D slots via add, out, in, not
            mem, _ = assembler.assemble_source(f"add r{idx}, R{idx}, r{idx}")
            self.assertEqual(
                mem[0],
                expected_word1_from_bits("00100", reg_bits, reg_bits, reg_bits, "0", "0", "0", "000"),
            )
            mem_not, _ = assembler.assemble_source(f"not R{idx}")
            self.assertEqual(
                mem_not[0],
                expected_word1_from_bits("00100", reg_bits, "000", reg_bits, "0", "0", "0", "101"),
            )
            mem_push, _ = assembler.assemble_source(f"push r{idx}")
            self.assertEqual(
                mem_push[0],
                expected_word1_from_bits("01000", "000", reg_bits, "000", "0", "0", "0", "001"),
            )
            mem_pop, _ = assembler.assemble_source(f"pop R{idx}")
            self.assertEqual(
                mem_pop[0],
                expected_word1_from_bits("01000", "000", "000", reg_bits, "0", "0", "0", "000"),
            )

    def test_mov_dst_first_operand_order(self) -> None:
        mem_1_2, _ = assembler.assemble_source("MOV R1, R2")
        mem_2_1, _ = assembler.assemble_source("MOV R2, R1")
        expected_1_2 = expected_word1_from_bits("00100", "000", "010", "001", "0", "0", "0", "111")
        expected_2_1 = expected_word1_from_bits("00100", "000", "001", "010", "0", "0", "0", "111")
        self.assertEqual(mem_1_2[0], expected_1_2)
        self.assertEqual(mem_2_1[0], expected_2_1)
        self.assertNotEqual(mem_1_2[0], mem_2_1[0])


class TestImmediatesOffsetsAndBoundaries(unittest.TestCase):
    """Test min/max immediate bounds, signed values, shifts, offsets, targets."""

    def test_ldm_and_iadd_32bit_boundaries(self) -> None:
        src = "\n".join([
            "LDM R0, 0",
            "LDM R1, -1",
            "LDM R2, -2147483648",
            "LDM R3, 2147483647",
            "LDM R4, 0xFFFFFFFF",
            "IADD R5, R4, -32768",
            "IADD R6, R4, 0x7FFFFFFF",
        ])
        mem, _ = assembler.assemble_source(src)
        self.assertEqual(mem[1], 0x00000000)
        self.assertEqual(mem[3], 0xFFFFFFFF)
        self.assertEqual(mem[5], 0x80000000)
        self.assertEqual(mem[7], 0x7FFFFFFF)
        self.assertEqual(mem[9], 0xFFFFFFFF)
        self.assertEqual(mem[11], 0xFFFF8000)
        self.assertEqual(mem[13], 0x7FFFFFFF)

    def test_shift_boundaries(self) -> None:
        mem, _ = assembler.assemble_source("SHL R1, 0\nSHR R2, 31")
        self.assertEqual(mem[1], 0)
        self.assertEqual(mem[3], 31)

    def test_ldd_std_offset_boundaries(self) -> None:
        src = "\n".join([
            "LDD R1, 0(R2)",
            "LDD R1, -2048(R2)",
            "STD R3, 4095(R4)",
            "STD R3, -1(R4)",
        ])
        mem, _ = assembler.assemble_source(src)
        self.assertEqual(mem[1], 0x00000000)
        self.assertEqual(mem[3], 0xFFFFF800)
        self.assertEqual(mem[5], 0x00000FFF)
        self.assertEqual(mem[7], 0xFFFFFFFF)

    def test_branch_target_boundaries(self) -> None:
        src = "JMP 0\nCALL 4095\nJZ 0xFFF\nJN 0b1010\nJC 1"
        mem, _ = assembler.assemble_source(src)
        self.assertEqual(mem[1], 0)
        self.assertEqual(mem[3], 4095)
        self.assertEqual(mem[5], 0xFFF)
        self.assertEqual(mem[7], 0b1010)
        self.assertEqual(mem[9], 1)


class TestLabelsOrgVectorsAndComments(unittest.TestCase):
    """Test two-pass symbol resolution, .org, vectors M[0..3], and comments."""

    def test_forward_backward_labels_and_two_word_address_tracking(self) -> None:
        src = """
            # Start at 0x10
            .ORG 0x10
        start:
            LDM R1, 5       ; addr 0x10..0x11 (2 words)
            ADD R2, R1, R1  # addr 0x12 (1 word)
            JZ done         ; addr 0x13..0x14 (2 words) -> forward ref
            INT 0           # addr 0x15 (1 word!)
            JMP start       ; addr 0x16..0x17 (2 words) -> backward ref
        done:
            HLT             ; addr 0x18 (1 word)
        """
        mem, symbols = assembler.assemble_source(src)
        self.assertEqual(symbols["start"], 0x10)
        self.assertEqual(symbols["done"], 0x18)

        # JZ done at 0x13 -> word2 at 0x14 = 0x18
        self.assertEqual(mem[0x13], 0xE0000000)
        self.assertEqual(mem[0x14], 0x00000018)
        # INT 0 is 1 word at 0x15
        self.assertEqual(mem[0x15], 0xE000000F)
        # JMP start at 0x16 -> word2 at 0x17 = 0x10
        self.assertEqual(mem[0x16], 0xE0000006)
        self.assertEqual(mem[0x17], 0x00000010)
        # HLT at 0x18
        self.assertEqual(mem[0x18], 0x00000001)

    def test_reset_and_all_interrupt_vectors_m0_to_m3(self) -> None:
        src = """
            .ORG 0
            .WORD main          # M[0]: Reset target
            .ORG 1
            .WORD hw_isr        ; M[1]: Hardware interrupt vector
            .ORG 2
            0x0100              # M[2]: INT 0 vector (raw literal)
            .ORG 3
            .WORD sw1_isr       ; M[3]: INT 1 vector

            .ORG 0x020
        main:
            NOP
            INT 0
            INT 1
            HLT

            .ORG 0x080
        hw_isr:
            RTI

            .ORG 0x100
            INC R1
            RTI

            .ORG 0x180
        sw1_isr:
            SETC
            RTI
        """
        mem, symbols = assembler.assemble_source(src)
        self.assertEqual(mem[0], 0x020)
        self.assertEqual(mem[1], 0x080)
        self.assertEqual(mem[2], 0x100)
        self.assertEqual(mem[3], 0x180)
        self.assertEqual(symbols["main"], 0x020)
        self.assertEqual(symbols["hw_isr"], 0x080)
        self.assertEqual(symbols["sw1_isr"], 0x180)
        # Gap M[4..0x1F] defaults to 0 (NOP) in dense image
        dense = assembler.build_dense_image(mem)
        for addr in range(4, 0x20):
            self.assertEqual(dense[addr], 0)

    def test_empty_lines_whitespace_and_label_same_line(self) -> None:
        src = """

            ; leading comment
            # another comment

            entry:   ADD R3, R1, R2   # inline comment
                     RET
        """
        mem, symbols = assembler.assemble_source(src)
        self.assertEqual(symbols["entry"], 0)
        self.assertEqual(mem[0], 0x214C0000)
        self.assertEqual(mem[1], 0x60000000)


class TestErrorDetectionAndValidation(unittest.TestCase):
    """Test error reporting with line numbers and no silent truncation."""

    def _assert_error(self, src: str, expected_substr: str, expected_line: int) -> None:
        with self.assertRaises(assembler.AssemblerError) as ctx:
            assembler.assemble_source(src)
        self.assertEqual(ctx.exception.line_num, expected_line)
        self.assertIn(expected_substr.lower(), str(ctx.exception).lower())

    def test_invalid_opcode_and_internal_instructions_rejected(self) -> None:
        self._assert_error("NOP\nFOOBAR R1", "Invalid or unsupported opcode", 2)
        self._assert_error("MOVS R1, R2", "Invalid or unsupported opcode", 1)
        self._assert_error("HWINT", "Invalid or unsupported opcode", 1)

    def test_invalid_operands_and_registers(self) -> None:
        self._assert_error("ADD R8, R1, R2", "Invalid register", 1)
        self._assert_error("ADD R1, R2", "expects 3 operand", 1)
        self._assert_error("NOP R1", "expects 0 operand", 1)
        self._assert_error("LDD R1, 5(R9)", "Invalid register", 1)
        self._assert_error("LDD R1, (R2)", "Invalid memory operand", 1)
        self._assert_error("JMP R1", "got register", 1)
        self._assert_error("ADD R1, R2,", "Malformed operand", 1)

    def test_undefined_and_duplicate_labels(self) -> None:
        self._assert_error("JMP nowhere", "Undefined label", 1)
        self._assert_error("dup:\nNOP\ndup:\nHLT", "Duplicate label", 3)
        self._assert_error("R1:\nNOP", "conflicts with reserved keyword", 1)

    def test_out_of_range_values_no_truncation(self) -> None:
        self._assert_error("LDM R1, 0x100000000", "out of range", 1)
        self._assert_error("LDM R1, -2147483649", "out of range", 1)
        self._assert_error("SHL R1, 32", "out of range", 1)
        self._assert_error("SHR R1, -1", "out of range", 1)
        self._assert_error("LDD R1, 4096(R0)", "out of range", 1)
        self._assert_error("STD R1, -2049(R0)", "out of range", 1)
        self._assert_error("JMP 4096", "out of range", 1)
        self._assert_error("CALL -1", "out of range", 1)
        self._assert_error("INT 2", "out of range", 1)
        self._assert_error("INT -1", "out of range", 1)
        self._assert_error(".ORG 4096", "out of range", 1)
        self._assert_error(".ORG -1", "out of range", 1)

    def test_memory_overlap_rejected(self) -> None:
        src = ".ORG 0\nNOP\n.ORG 0\nHLT"
        self._assert_error(src, "already occupied", 4)


class TestOutputFormatsAndCLI(unittest.TestCase):
    """Test .mem, .hex (Intel HEX), .mif output formats and CLI interface."""

    SAMPLE_ASM = """
        .ORG 0
        0x0010
        .ORG 0x10
    start:
        ADD R3, R1, R2
        LDD R2, 5(R1)
        JMP start
    """

    def test_format_mem(self) -> None:
        mem, _ = assembler.assemble_source(self.SAMPLE_ASM)
        text = assembler.format_mem(mem)
        lines = text.strip().splitlines()
        self.assertEqual(len(lines), 0x15)
        self.assertEqual(lines[0], "00000010")
        for addr in range(1, 0x10):
            self.assertEqual(lines[addr], "00000000")
        self.assertEqual(lines[0x10], "214C0000")
        self.assertEqual(lines[0x11], "C1080000")
        self.assertEqual(lines[0x12], "00000005")
        self.assertEqual(lines[0x13], "E0000006")
        self.assertEqual(lines[0x14], "00000010")
        for line in lines:
            self.assertRegex(line, r"^[0-9A-F]{8}$")

    def test_format_hex_intel_hex_checksums(self) -> None:
        mem, _ = assembler.assemble_source(self.SAMPLE_ASM)
        text = assembler.format_hex(mem)
        lines = text.strip().splitlines()
        self.assertEqual(len(lines), 0x15 + 1)
        self.assertEqual(lines[-1], ":00000001FF")
        # Verify checksum of every record
        for rec in lines[:-1]:
            self.assertTrue(rec.startswith(":04"))
            raw_bytes = bytes.fromhex(rec[1:])
            self.assertEqual(sum(raw_bytes) & 0xFF, 0)
        # Check word address 0x10 (byte address 0x40) word = 214C0000
        self.assertTrue(lines[0x10].startswith(":04004000214C0000"))

    def test_format_hex_byte_addresses_consecutive_words(self) -> None:
        mem, _ = assembler.assemble_source("NOP\nHLT\nSETC\n")
        lines = assembler.format_hex(mem).strip().splitlines()
        self.assertEqual(
            [rec[3:7] for rec in lines[:-1]], ["0000", "0004", "0008"]
        )
        for rec in lines[:-1]:
            self.assertEqual(sum(bytes.fromhex(rec[1:])) & 0xFF, 0)

    def test_format_mif(self) -> None:
        mem, _ = assembler.assemble_source(self.SAMPLE_ASM)
        text = assembler.format_mif(mem)
        self.assertIn("DEPTH = 4096;", text)
        self.assertIn("WIDTH = 32;", text)
        self.assertIn("ADDRESS_RADIX = HEX;", text)
        self.assertIn("DATA_RADIX = HEX;", text)
        self.assertIn("000 : 00000010;", text)
        self.assertIn("[001..00F] : 00000000;", text)
        self.assertIn("010 : 214C0000;", text)
        self.assertIn("[015..FFF] : 00000000;", text)
        self.assertIn("END;", text)

    def test_cli_invocation_all_formats(self) -> None:
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        asm_script = os.path.join(repo_root, "asm", "assembler.py")
        with tempfile.TemporaryDirectory() as tmpdir:
            in_asm = os.path.join(tmpdir, "prog.asm")
            with open(in_asm, "w", encoding="utf-8") as fh:
                fh.write(self.SAMPLE_ASM)

            for ext in ("mem", "hex", "mif"):
                out_file = os.path.join(tmpdir, f"prog.{ext}")
                proc = subprocess.run(
                    [sys.executable, asm_script, in_asm, out_file],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(proc.returncode, 0, msg=proc.stderr)
                self.assertTrue(os.path.isfile(out_file))


class TestAuditFixesLabelsOrgAndCase(unittest.TestCase):
    """Audit fix A/C: same-line label+.org rejection; case-sensitive labels."""

    def _assert_error(self, src: str, expected_substr: str, expected_line: int) -> None:
        with self.assertRaises(assembler.AssemblerError) as ctx:
            assembler.assemble_source(src)
        self.assertEqual(ctx.exception.line_num, expected_line)
        self.assertIn(expected_substr.lower(), str(ctx.exception).lower())

    def test_label_on_same_line_as_org_rejected(self) -> None:
        self._assert_error(
            "start: .ORG 0x10\nNOP\n", "same line as '.org'", 1
        )
        self._assert_error(
            "start: .org 0x10\nNOP\n", "same line as '.org'", 1
        )
        # Multiple labels on the .org line are also rejected.
        self._assert_error(
            "a: b: .ORG 0x10\nNOP\n", "same line as '.org'", 1
        )

    def test_org_then_label_on_next_line_accepted(self) -> None:
        mem, symbols = assembler.assemble_source(
            ".ORG 0x10\nstart:\nNOP\n"
        )
        self.assertEqual(symbols["start"], 0x10)
        self.assertEqual(mem[0x10], 0x00000000)

        # Label + instruction on one line (after a separate .org line) is fine.
        mem2, symbols2 = assembler.assemble_source(
            ".ORG 0x10\nstart: NOP\nJMP start\n"
        )
        self.assertEqual(symbols2["start"], 0x10)
        self.assertEqual(mem2[0x10], 0x00000000)  # NOP
        self.assertEqual(mem2[0x11], 0xE0000006)  # JMP word1
        self.assertEqual(mem2[0x12], 0x00000010)  # JMP word2 -> start

    def test_labels_before_and_after_org(self) -> None:
        mem, symbols = assembler.assemble_source(
            "before:\nNOP\n.ORG 0x10\nafter:\nHLT\n"
        )
        self.assertEqual(symbols["before"], 0)
        self.assertEqual(symbols["after"], 0x10)
        self.assertEqual(mem[0], 0x00000000)  # NOP
        self.assertEqual(mem[0x10], 0x00000001)  # HLT

    def test_labels_are_case_sensitive(self) -> None:
        # Loop and loop coexist as distinct symbols.
        mem, symbols = assembler.assemble_source(
            "Loop:\nNOP\nloop:\nHLT\nJMP Loop\nJMP loop\n"
        )
        self.assertEqual(symbols["Loop"], 0)
        self.assertEqual(symbols["loop"], 1)
        self.assertEqual(mem[3], 0)  # JMP Loop word2
        self.assertEqual(mem[5], 1)  # JMP loop word2

        # A reference must not resolve to a differently-cased label.
        self._assert_error(
            "loop:\nNOP\nJMP Loop\n", "Undefined label 'Loop'", 3
        )
        # Exact-case duplicates are still rejected.
        self._assert_error(
            "Loop:\nNOP\nLoop:\nHLT\n", "Duplicate label", 3
        )


class TestAuditFixDepthValidation(unittest.TestCase):
    """Audit fix B: --depth must never silently truncate the program."""

    # Program occupies only address 0x10 -> required depth 17.
    MEM17_SRC = ".ORG 0x10\nNOP\n"

    def _mem17(self):
        mem, _ = assembler.assemble_source(self.MEM17_SRC)
        self.assertEqual(set(mem), {0x10})
        return mem

    def test_depth_zero_and_negative_rejected(self) -> None:
        mem = self._mem17()
        for bad in (0, -1):
            with self.subTest(depth=bad):
                with self.assertRaises(ValueError):
                    assembler.build_dense_image(mem, depth=bad)
                with self.assertRaises(ValueError):
                    assembler.format_mem(mem, depth=bad)

    def test_depth_smaller_than_program_rejected(self) -> None:
        mem = self._mem17()
        for too_small in (1, 16):
            with self.subTest(depth=too_small):
                with self.assertRaises(ValueError) as ctx:
                    assembler.build_dense_image(mem, depth=too_small)
                self.assertIn("smaller", str(ctx.exception).lower())
                with self.assertRaises(ValueError):
                    assembler.format_mem(mem, depth=too_small)
                with self.assertRaises(ValueError):
                    assembler.format_mif(mem, depth=too_small)

    def test_depth_exactly_large_enough_and_valid_depths(self) -> None:
        mem = self._mem17()
        words = assembler.build_dense_image(mem, depth=17)
        self.assertEqual(len(words), 17)
        self.assertEqual(words[0x10], 0)
        self.assertEqual(len(assembler.build_dense_image(mem, depth=4096)), 4096)
        self.assertEqual(
            len(assembler.format_mem(mem, depth=17).strip().splitlines()), 17
        )
        # depth=1 is valid when the program itself needs only one word.
        mem1, _ = assembler.assemble_source("NOP\n")
        self.assertEqual(assembler.build_dense_image(mem1, depth=1), [0])

    def test_depth_above_capacity_rejected(self) -> None:
        mem = self._mem17()
        with self.assertRaises(ValueError):
            assembler.build_dense_image(mem, depth=4097)
        with self.assertRaises(ValueError):
            assembler.format_mem(mem, depth=4097)
        with self.assertRaises(ValueError):
            assembler.format_mif(mem, depth=4097)

    def test_cli_depth(self) -> None:
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        asm_script = os.path.join(repo_root, "asm", "assembler.py")
        with tempfile.TemporaryDirectory() as tmpdir:
            in_asm = os.path.join(tmpdir, "prog.asm")
            with open(in_asm, "w", encoding="utf-8") as fh:
                fh.write(self.MEM17_SRC)
            # Too small via CLI: must fail (exit 1), not truncate.
            bad = subprocess.run(
                [sys.executable, asm_script, in_asm,
                 os.path.join(tmpdir, "bad.mem"), "--depth", "16"],
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(bad.returncode, 1)
            self.assertIn("depth", bad.stderr.lower())
            # depth 0 via CLI must also fail.
            zero = subprocess.run(
                [sys.executable, asm_script, in_asm,
                 os.path.join(tmpdir, "zero.mem"), "--depth", "0"],
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(zero.returncode, 1)
            # Exactly large enough via CLI succeeds with 17 words.
            good_out = os.path.join(tmpdir, "good.mem")
            good = subprocess.run(
                [sys.executable, asm_script, in_asm, good_out, "--depth", "17"],
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(good.returncode, 0, msg=good.stderr)
            with open(good_out, "r", encoding="utf-8") as fh:
                self.assertEqual(len(fh.read().strip().splitlines()), 17)


class TestAuditWordDirectiveAndSymbolicTargets(unittest.TestCase):
    """Additional audit tests: .word edges and CALL/JN/JC symbolic targets."""

    def _assert_error(self, src: str, expected_substr: str, expected_line: int) -> None:
        with self.assertRaises(assembler.AssemblerError) as ctx:
            assembler.assemble_source(src)
        self.assertEqual(ctx.exception.line_num, expected_line)
        self.assertIn(expected_substr.lower(), str(ctx.exception).lower())

    def test_word_minus_one_and_max_uint32(self) -> None:
        mem, _ = assembler.assemble_source(".WORD -1\n.WORD 0xFFFFFFFF\n")
        self.assertEqual(mem[0], 0xFFFFFFFF)
        self.assertEqual(mem[1], 0xFFFFFFFF)

    def test_word_overflow_rejected(self) -> None:
        self._assert_error(".WORD 0x100000000\n", "out of range", 1)
        self._assert_error(".WORD -2147483649\n", "out of range", 1)

    def test_word_forward_and_backward_label_refs(self) -> None:
        # Forward: .word at 0 refers to target at 2.
        mem, symbols = assembler.assemble_source(
            ".WORD target\nNOP\ntarget:\nHLT\n"
        )
        self.assertEqual(symbols["target"], 2)
        self.assertEqual(mem[0], 2)
        self.assertEqual(mem[2], 0x00000001)  # HLT
        # Backward: .word refers to earlier label at 0.
        mem2, _ = assembler.assemble_source("target:\nNOP\n.WORD target\n")
        self.assertEqual(mem2[1], 0)

    def test_word_missing_and_extra_operands(self) -> None:
        self._assert_error(".WORD\n", "exactly one operand", 1)
        self._assert_error(".WORD 1, 2\n", "exactly one operand", 1)
        self._assert_error(".WORD 1,\n", "Malformed operand", 1)

    def test_symbolic_call_jn_jc_targets(self) -> None:
        # Layout: CALL@0..1, JN@2..3, JC@4..5, subr=6 (RET).
        # Word1 opcodes/FUNC from ISA: CALL=0xE0000007, JN=0xE0000002,
        # JC=0xE0000004; each Word2 is the absolute target address 6.
        # (Label is `subr`, not `sub`: `sub` conflicts with the SUB mnemonic.)
        mem, symbols = assembler.assemble_source(
            "CALL subr\nJN subr\nJC subr\nsubr:\nRET\n"
        )
        self.assertEqual(symbols["subr"], 6)
        self.assertEqual(mem[0], 0xE0000007)
        self.assertEqual(mem[1], 6)
        self.assertEqual(mem[2], 0xE0000002)
        self.assertEqual(mem[3], 6)
        self.assertEqual(mem[4], 0xE0000004)
        self.assertEqual(mem[5], 6)
        self.assertEqual(mem[6], 0x60000000)  # RET


class TestAuditMalformedOperandsAndShifts(unittest.TestCase):
    """Additional audit tests: malformed memory operands, invalid shifts."""

    def _assert_error(self, src: str, expected_substr: str, expected_line: int) -> None:
        with self.assertRaises(assembler.AssemblerError) as ctx:
            assembler.assemble_source(src)
        self.assertEqual(ctx.exception.line_num, expected_line)
        self.assertIn(expected_substr.lower(), str(ctx.exception).lower())

    def test_additional_malformed_memory_operands(self) -> None:
        for src, substr in (
            ("LDD R1, 5R2", "Invalid memory operand"),
            ("LDD R1, 5(R2", "Invalid memory operand"),
            ("LDD R1, 5()", "Invalid memory operand"),
            ("LDD R1, 5(R2)9", "Invalid memory operand"),
            ("STD R1, 5(R2)R3", "Invalid memory operand"),
            ("LDD R1, 5(R22)", "Invalid register"),
        ):
            with self.subTest(src=src):
                self._assert_error(src + "\n", substr, 1)

    def test_invalid_shift_operands(self) -> None:
        self._assert_error("SHL R1, R2\n", "Expected numeric literal", 1)
        # Even a defined label is not a numeric shift amount.
        self._assert_error(
            "here:\nSHL R1, here\n", "Expected numeric literal", 2
        )
        self._assert_error("SHL R1, 1.5\n", "Invalid integer literal", 1)
        self._assert_error("SHR R1, 0x20\n", "out of range", 1)
        # Hex shift amounts within range are accepted (0x1F == 31).
        mem, _ = assembler.assemble_source("SHL R1, 0x1F\n")
        self.assertEqual(mem[1], 31)

    def test_backward_org_overlap(self) -> None:
        # Second NOP lands on 0x11 which is already occupied.
        self._assert_error(
            ".ORG 0x10\nNOP\nNOP\n.ORG 0x11\nHLT\n",
            "already occupied", 5,
        )
        # Backwards .org into the Word2 slot of a two-word instruction.
        self._assert_error(
            ".ORG 0\nLDM R1, 1\n.ORG 1\nNOP\n",
            "already occupied", 4,
        )


class TestAuditCLIFormatsBomAndEmpty(unittest.TestCase):
    """Additional audit tests: BOM, CLI --format/--print-symbols/default, empty."""

    def _run_cli(self, args):
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        asm_script = os.path.join(repo_root, "asm", "assembler.py")
        return subprocess.run(
            [sys.executable, asm_script] + args,
            capture_output=True, text=True, check=False,
        )

    def test_utf8_bom_input_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            in_asm = os.path.join(tmpdir, "bom.asm")
            out_mem = os.path.join(tmpdir, "bom.mem")
            with open(in_asm, "wb") as fh:
                fh.write(b"\xef\xbb\xbfNOP\nHLT\n")
            # Via library API (utf-8-sig reader).
            mem, _ = assembler.assemble_file(in_asm, out_mem)
            self.assertEqual(mem[0], 0x00000000)  # NOP
            self.assertEqual(mem[1], 0x00000001)  # HLT
            # Via CLI.
            proc = self._run_cli([in_asm, os.path.join(tmpdir, "bom2.mem")])
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)

    def test_empty_input_behavior(self) -> None:
        mem, symbols = assembler.assemble_source("")
        self.assertEqual(mem, {})
        self.assertEqual(symbols, {})
        self.assertEqual(assembler.format_mem(mem), "")
        self.assertEqual(assembler.format_hex(mem), ":00000001FF\n")
        self.assertEqual(assembler.build_dense_image(mem), [])
        self.assertEqual(assembler.build_dense_image(mem, depth=4), [0, 0, 0, 0])
        # Whitespace/comments-only source is also empty.
        mem2, _ = assembler.assemble_source("\n  ; nothing\n# nothing\n")
        self.assertEqual(mem2, {})
        with tempfile.TemporaryDirectory() as tmpdir:
            in_asm = os.path.join(tmpdir, "empty.asm")
            with open(in_asm, "w", encoding="utf-8") as fh:
                fh.write("")
            out_mem = os.path.join(tmpdir, "empty.mem")
            proc = self._run_cli([in_asm, out_mem])
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            with open(out_mem, "r", encoding="utf-8") as fh:
                self.assertEqual(fh.read(), "")

    def test_cli_format_override_and_default_format(self) -> None:
        src = "NOP\nHLT\n"
        with tempfile.TemporaryDirectory() as tmpdir:
            in_asm = os.path.join(tmpdir, "prog.asm")
            with open(in_asm, "w", encoding="utf-8") as fh:
                fh.write(src)
            # --format overrides a misleading extension.
            dat_hex = os.path.join(tmpdir, "prog.dat")
            proc = self._run_cli([in_asm, dat_hex, "--format", "hex"])
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            with open(dat_hex, "r", encoding="utf-8") as fh:
                hex_text = fh.read()
            self.assertTrue(hex_text.startswith(":04"))
            self.assertTrue(hex_text.strip().endswith(":00000001FF"))
            # --format mem on a .hex-named file produces .mem content.
            named_hex = os.path.join(tmpdir, "prog2.hex")
            proc2 = self._run_cli([in_asm, named_hex, "--format", "mem"])
            self.assertEqual(proc2.returncode, 0, msg=proc2.stderr)
            with open(named_hex, "r", encoding="utf-8") as fh:
                self.assertEqual(
                    fh.read().strip().splitlines(),
                    ["00000000", "00000001"],
                )
            # Default (no --format): extension decides; no extension -> mem.
            no_ext = os.path.join(tmpdir, "prog_noext")
            proc3 = self._run_cli([in_asm, no_ext])
            self.assertEqual(proc3.returncode, 0, msg=proc3.stderr)
            with open(no_ext, "r", encoding="utf-8") as fh:
                self.assertEqual(
                    fh.read().strip().splitlines(),
                    ["00000000", "00000001"],
                )
            # Unsupported extension without --format is an error.
            txt_out = os.path.join(tmpdir, "prog.txt")
            proc4 = self._run_cli([in_asm, txt_out])
            self.assertEqual(proc4.returncode, 1)
            self.assertIn("Unsupported output format", proc4.stderr)

    def test_cli_print_symbols(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            in_asm = os.path.join(tmpdir, "sym.asm")
            out_mem = os.path.join(tmpdir, "sym.mem")
            with open(in_asm, "w", encoding="utf-8") as fh:
                fh.write(".ORG 0x10\nstart:\nNOP\nJMP start\n")
            proc = self._run_cli([in_asm, out_mem, "--print-symbols"])
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            self.assertIn("start = 0x010 (16)", proc.stdout)


class TestStrictIntegerLiterals(unittest.TestCase):
    """Review A: ASCII integer literals only; no sign-after-prefix/underscores."""

    def _assert_error(self, src: str, expected_substr: str, expected_line: int) -> None:
        with self.assertRaises(assembler.AssemblerError) as ctx:
            assembler.assemble_source(src)
        self.assertEqual(ctx.exception.line_num, expected_line)
        self.assertIn(expected_substr.lower(), str(ctx.exception).lower())

    def test_valid_signed_decimal_hex_binary_literals(self) -> None:
        cases = {
            "42": 42, "+42": 42, "-42": -42, "007": 7,
            "0x10": 16, "0X10": 16, "-0x10": -16, "+0x10": 16,
            "0b101": 5, "0B101": 5, "-0b101": -5, "-0": 0,
        }
        for tok, expected in cases.items():
            with self.subTest(token=tok):
                self.assertEqual(assembler.parse_int_literal(tok, 1, tok), expected)
                mem, _ = assembler.assemble_source(f"LDM R1, {tok}\n")
                self.assertEqual(mem[1], expected & 0xFFFFFFFF)

    def test_sign_after_prefix_and_underscores_rejected(self) -> None:
        for tok in ("0x-5", "0x+5", "0b-1", "0b1_0", "0x1_0", "1_0", "0x_1"):
            with self.subTest(token=tok):
                self._assert_error(
                    f"LDM R1, {tok}\n", "Invalid integer literal", 1
                )
                with self.assertRaises(assembler.AssemblerError):
                    assembler.parse_int_literal(tok, 1, tok)

    def test_non_ascii_digits_rejected(self) -> None:
        # Arabic-Indic, fullwidth, and Devanagari digits: Python int()/isdigit()
        # accept these, but the documented syntax is ASCII only.
        for tok in ("١٢٣", "１２３", "१२३", "0x١٠"):
            with self.subTest(token=tok):
                with self.assertRaises(assembler.AssemblerError):
                    assembler.assemble_source(f"LDM R1, {tok}\n")
                with self.assertRaises(assembler.AssemblerError):
                    assembler.parse_int_literal(tok, 1, tok)
        with self.assertRaises(assembler.AssemblerError):
            assembler.assemble_source("SHL R1, ١\n")

    def test_whitespace_padded_literal_rejected_by_parser(self) -> None:
        # Operand whitespace in source is stripped by the lexer, but a
        # padded/internal-whitespace token passed to the parser is malformed.
        for tok in (" 42", "42 ", "4 2", "- 1"):
            with self.subTest(token=tok):
                with self.assertRaises(assembler.AssemblerError):
                    assembler.parse_int_literal(tok, 1, tok)

    def test_other_malformed_literals_rejected(self) -> None:
        for tok in ("0x", "0b", "-", "+", "++1", "--1", "1.5", "0o17", "12a"):
            with self.subTest(token=tok):
                with self.assertRaises(assembler.AssemblerError):
                    assembler.parse_int_literal(tok, 1, tok)

    def test_absurdly_long_literal_is_assembler_error_not_value_error(self) -> None:
        # Formatting a 5000-digit hex value in a range error must not escape
        # as a bare ValueError from Python's int-to-str digit limit.
        for src in ("LDM R1, 0x" + "f" * 5000 + "\n", "LDM R1, 0b" + "1" * 5000 + "\n"):
            with self.assertRaises(assembler.AssemblerError):
                assembler.assemble_source(src)


class TestLabelAtEndOfMemory(unittest.TestCase):
    """Review G: a one-past-end label at 4096 is a value, not an address."""

    def _assert_error(self, src: str, expected_substr: str, expected_line: int) -> None:
        with self.assertRaises(assembler.AssemblerError) as ctx:
            assembler.assemble_source(src)
        self.assertEqual(ctx.exception.line_num, expected_line)
        self.assertIn(expected_substr.lower(), str(ctx.exception).lower())

    def test_label_after_final_word_accepted(self) -> None:
        mem, symbols = assembler.assemble_source(".ORG 4095\nNOP\nend:\n")
        self.assertEqual(symbols["end"], 4096)
        self.assertEqual(mem, {4095: 0})
        # Same after a two-word instruction filling the last two words.
        mem2, symbols2 = assembler.assemble_source(".ORG 4094\nLDM R1, 1\nend:\n")
        self.assertEqual(symbols2["end"], 4096)
        self.assertEqual(mem2[4095], 1)

    def test_end_label_usable_as_word_and_immediate_value(self) -> None:
        mem, _ = assembler.assemble_source(".WORD end\n.ORG 4095\nNOP\nend:\n")
        self.assertEqual(mem[0], 4096)
        mem2, _ = assembler.assemble_source(
            "LDM R1, end\n.ORG 4094\nNOP\nNOP\nend:\n"
        )
        self.assertEqual(mem2[1], 4096)

    def test_branch_to_end_label_rejected(self) -> None:
        # 4096 is not a 12-bit PC target, even though the symbol exists.
        self._assert_error(
            "JMP end\n.ORG 4095\nNOP\nend:\n", "out of range", 1
        )

    def test_emission_at_end_rejected(self) -> None:
        self._assert_error(
            ".ORG 4095\nNOP\nend:\nNOP\n", "exceeds 4k memory", 4
        )
        self._assert_error(
            ".ORG 4095\nNOP\nend:\n.WORD 1\n", "exceeds memory depth", 4
        )
        # .org itself remains limited to valid addresses 0..4095.
        self._assert_error(".ORG 4096\nend:\n", "out of range", 1)


class TestRobustnessFixes(unittest.TestCase):
    """Additional audit fixes: BOM, comment line-splitting, dense-image keys."""

    def test_bom_in_source_string(self) -> None:
        mem, _ = assembler.assemble_source("\ufeffNOP\nHLT\n")
        self.assertEqual(mem, {0: 0, 1: 1})
        mem2, _ = assembler.assemble_lines(["\ufeffNOP"])
        self.assertEqual(mem2, {0: 0})

    def test_unicode_line_separator_in_comment_does_not_split_line(self) -> None:
        # str.splitlines() splits on \u2028/\x0b; the assembler must not
        # silently assemble comment text after such a character as code.
        mem, _ = assembler.assemble_source("NOP # c\u2028HLT\nSETC\n")
        self.assertEqual(mem, {0: 0, 1: 2})  # NOP, SETC -- no HLT
        mem2, _ = assembler.assemble_source("NOP # c\x0bHLT\nSETC\n")
        self.assertEqual(mem2, {0: 0, 1: 2})

    def test_dense_image_rejects_out_of_range_keys(self) -> None:
        for bad in ({4096: 1}, {-1: 1}):
            with self.subTest(memory=bad):
                with self.assertRaises(ValueError):
                    assembler.build_dense_image(bad)
                with self.assertRaises(ValueError):
                    assembler.format_hex(bad)

    def test_hex_record_word_byte_order_exact(self) -> None:
        # Convention: byte address = word_addr * 4; data bytes are the word
        # hex digits most-significant byte first, no byte swapping.
        mem, _ = assembler.assemble_source(".WORD 0x12345678\n")
        lines = assembler.format_hex(mem).strip().splitlines()
        self.assertEqual(lines[0], ":0400000012345678E8")
        self.assertEqual(lines[-1], ":00000001FF")

    def test_cli_format_case_and_leading_dot(self) -> None:
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        asm_script = os.path.join(repo_root, "asm", "assembler.py")

        def run_cli(args):
            return subprocess.run(
                [sys.executable, asm_script] + args,
                capture_output=True, text=True, check=False,
            )

        with tempfile.TemporaryDirectory() as tmpdir:
            in_asm = os.path.join(tmpdir, "prog.asm")
            with open(in_asm, "w", encoding="utf-8") as fh:
                fh.write("NOP\nHLT\n")
            for fmt in ("HEX", "Hex", ".hex"):
                with self.subTest(fmt=fmt):
                    out_file = os.path.join(tmpdir, "prog.dat")
                    proc = run_cli([in_asm, out_file, "-f", fmt])
                    self.assertEqual(proc.returncode, 0, msg=proc.stderr)
                    with open(out_file, "r", encoding="utf-8") as fh:
                        self.assertTrue(fh.read().startswith(":04"))
            # An unknown format is still rejected by argparse.
            proc = run_cli([in_asm, os.path.join(tmpdir, "x.dat"), "-f", "xyz"])
            self.assertEqual(proc.returncode, 2)


class TestHexDefaultMode(unittest.TestCase):
    """Test --hex / default_hex=True mode for official asm/testcases/*.asm."""

    def test_hex_org_vectors_immediates_shifts_and_offsets(self) -> None:
        src = "\n".join([
            ".ORG 0",
            "200",
            ".ORG 1",
            "0C00",
            ".ORG 2",
            "800",
            ".ORG 3",
            "0A00",
            ".ORG 200",
            "LDM R3, FFFC",
            "LDM R4, F322",
            "LDM R1, 07F5",
            "SHL R2, 0F",
            "STD R2, 50(R0)",
            "ADD R4, R1, R4",
        ])
        mem, _ = assembler.assemble_source(src, default_hex=True)
        self.assertEqual(mem[0], 0x200)
        self.assertEqual(mem[1], 0x0C00)
        self.assertEqual(mem[2], 0x800)
        self.assertEqual(mem[3], 0x0A00)
        self.assertEqual(mem[0x201], 0x0000FFFC)
        self.assertEqual(mem[0x203], 0x0000F322)
        self.assertEqual(mem[0x205], 0x000007F5)
        self.assertEqual(mem[0x207], 0x0F)
        self.assertEqual(mem[0x209], 0x50)
        # ADD must be parsed as an instruction, not bare hex word 0xADD
        self.assertEqual(
            mem[0x20A],
            expected_word1_from_bits("00100", "001", "100", "100", "0", "0", "0", "000"),
        )

    def test_defined_hex_looking_label_takes_precedence(self) -> None:
        src = "\n".join([
            ".ORG 200",
            "dead:",
            "NOP",
            "JMP dead",
        ])
        mem, symbols = assembler.assemble_source(src, default_hex=True)
        self.assertEqual(symbols["dead"], 0x200)
        self.assertEqual(mem[0x202], 0x200)

    def test_cli_hex_official_testcases(self) -> None:
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        asm_script = os.path.join(repo_root, "asm", "assembler.py")
        tc_dir = os.path.join(repo_root, "asm", "testcases")
        with tempfile.TemporaryDirectory() as tmpdir:
            for name in ("OneOperand", "TwoOperand", "Branch", "BranchPrediction"):
                in_asm = os.path.join(tc_dir, f"{name}.asm")
                out_mem = os.path.join(tmpdir, f"{name}.mem")
                proc = subprocess.run(
                    [sys.executable, asm_script, "--hex", in_asm, out_mem],
                    capture_output=True,
                    text=True,
                    check=False,
                )
                self.assertEqual(proc.returncode, 0, msg=f"{name}: {proc.stderr}")
                self.assertTrue(os.path.isfile(out_mem))


if __name__ == "__main__":
    unittest.main()
