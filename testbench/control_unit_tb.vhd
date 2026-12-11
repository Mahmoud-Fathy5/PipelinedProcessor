library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity control_unit_tb is
end control_unit_tb;

architecture tb of control_unit_tb is
    component control_unit is
        port(
            opcode       : in  std_logic_vector(4 downto 0);
            func         : in  std_logic_vector(2 downto 0);
            int_bit      : in  std_logic;
            f2_invalid   : in  std_logic;
            imm32_valid  : out std_logic;
            w8_imm32     : out std_logic;
            is_swp       : out std_logic;
            jump_or_call : out std_logic;
            is_hlt       : out std_logic;
            read_a       : out std_logic;
            read_b       : out std_logic;
            alu_src      : out std_logic;
            in_op        : out std_logic;
            out_op       : out std_logic;
            movs         : out std_logic;
            flag_write   : out std_logic;
            carry_write  : out std_logic;
            setc         : out std_logic;
            cond_jump    : out std_logic;
            mem_read     : out std_logic;
            mem_write    : out std_logic;
            memory_op    : out std_logic;
            stack_op     : out std_logic;
            ret_rti      : out std_logic;
            call_op      : out std_logic;
            int_op       : out std_logic;
            reg_write    : out std_logic;
            mem_to_reg   : out std_logic
        );
    end component;

    signal opcode       : std_logic_vector(4 downto 0) := (others => '0');
    signal func         : std_logic_vector(2 downto 0) := (others => '0');
    signal int_bit      : std_logic := '0';
    signal f2_invalid   : std_logic := '0';

    signal imm32_valid  : std_logic;
    signal w8_imm32     : std_logic;
    signal is_swp       : std_logic;
    signal jump_or_call : std_logic;
    signal is_hlt       : std_logic;
    signal read_a       : std_logic;
    signal read_b       : std_logic;
    signal alu_src      : std_logic;
    signal in_op        : std_logic;
    signal out_op       : std_logic;
    signal movs         : std_logic;
    signal flag_write   : std_logic;
    signal carry_write  : std_logic;
    signal setc         : std_logic;
    signal cond_jump    : std_logic;
    signal mem_read     : std_logic;
    signal mem_write    : std_logic;
    signal memory_op    : std_logic;
    signal stack_op     : std_logic;
    signal ret_rti      : std_logic;
    signal call_op      : std_logic;
    signal int_op       : std_logic;
    signal reg_write    : std_logic;
    signal mem_to_reg   : std_logic;

    -- Counters tracked as variables inside stim for exact immediate updates
begin

    dut : control_unit
        port map(
            opcode       => opcode,
            func         => func,
            int_bit      => int_bit,
            f2_invalid   => f2_invalid,
            imm32_valid  => imm32_valid,
            w8_imm32     => w8_imm32,
            is_swp       => is_swp,
            jump_or_call => jump_or_call,
            is_hlt       => is_hlt,
            read_a       => read_a,
            read_b       => read_b,
            alu_src      => alu_src,
            in_op        => in_op,
            out_op       => out_op,
            movs         => movs,
            flag_write   => flag_write,
            carry_write  => carry_write,
            setc         => setc,
            cond_jump    => cond_jump,
            mem_read     => mem_read,
            mem_write    => mem_write,
            memory_op    => memory_op,
            stack_op     => stack_op,
            ret_rti      => ret_rti,
            call_op      => call_op,
            int_op       => int_op,
            reg_write    => reg_write,
            mem_to_reg   => mem_to_reg
        );

    stim : process
        variable fail_count : integer := 0;
        variable test_count : integer := 0;

        procedure check_instr(
            name             : string;
            in_opcode        : std_logic_vector(4 downto 0);
            in_func          : std_logic_vector(2 downto 0);
            in_int           : std_logic;
            exp_imm32_base   : std_logic;
            exp_is_swp       : std_logic;
            exp_jump_or_call : std_logic;
            exp_is_hlt       : std_logic;
            exp_read_a       : std_logic;
            exp_read_b       : std_logic;
            exp_alu_src      : std_logic;
            exp_in_op        : std_logic;
            exp_out_op       : std_logic;
            exp_movs         : std_logic;
            exp_flag_write   : std_logic;
            exp_carry_write  : std_logic;
            exp_setc         : std_logic;
            exp_cond_jump    : std_logic;
            exp_mem_read     : std_logic;
            exp_mem_write    : std_logic;
            exp_memory_op    : std_logic;
            exp_stack_op     : std_logic;
            exp_ret_rti      : std_logic;
            exp_call_op      : std_logic;
            exp_int_op       : std_logic;
            exp_reg_write    : std_logic;
            exp_mem_to_reg   : std_logic
        ) is
            variable exp_imm32_valid : std_logic;
            variable exp_w8_imm32    : std_logic;
            variable ok              : boolean;
            variable f2_val          : std_logic;
        begin
            for f2_idx in 0 to 1 loop
                if f2_idx = 0 then
                    f2_val := '0';
                else
                    f2_val := '1';
                end if;

                opcode     <= in_opcode;
                func       <= in_func;
                int_bit    <= in_int;
                f2_invalid <= f2_val;
                wait for 10 ns;

                exp_imm32_valid := exp_imm32_base and (not f2_val);
                exp_w8_imm32    := exp_imm32_base and f2_val;

                ok := (imm32_valid  = exp_imm32_valid)
                  and (w8_imm32     = exp_w8_imm32)
                  and (is_swp       = exp_is_swp)
                  and (jump_or_call = exp_jump_or_call)
                  and (is_hlt       = exp_is_hlt)
                  and (read_a       = exp_read_a)
                  and (read_b       = exp_read_b)
                  and (alu_src      = exp_alu_src)
                  and (in_op        = exp_in_op)
                  and (out_op       = exp_out_op)
                  and (movs         = exp_movs)
                  and (flag_write   = exp_flag_write)
                  and (carry_write  = exp_carry_write)
                  and (setc         = exp_setc)
                  and (cond_jump    = exp_cond_jump)
                  and (mem_read     = exp_mem_read)
                  and (mem_write    = exp_mem_write)
                  and (memory_op    = exp_memory_op)
                  and (stack_op     = exp_stack_op)
                  and (ret_rti      = exp_ret_rti)
                  and (call_op      = exp_call_op)
                  and (int_op       = exp_int_op)
                  and (reg_write    = exp_reg_write)
                  and (mem_to_reg   = exp_mem_to_reg);

                test_count := test_count + 1;
                if ok then
                    report "[PASS] " & name & " (f2_invalid=" & std_logic'image(f2_val) & ")"
                        severity note;
                else
                    fail_count := fail_count + 1;
                    report "[FAIL] " & name & " (f2_invalid=" & std_logic'image(f2_val) & ")"
                        severity error;
                    assert imm32_valid  = exp_imm32_valid  report "  imm32_valid mismatch: got "  & std_logic'image(imm32_valid)  & " exp " & std_logic'image(exp_imm32_valid)  severity error;
                    assert w8_imm32     = exp_w8_imm32     report "  w8_imm32 mismatch: got "     & std_logic'image(w8_imm32)     & " exp " & std_logic'image(exp_w8_imm32)     severity error;
                    assert is_swp       = exp_is_swp       report "  is_swp mismatch: got "       & std_logic'image(is_swp)       & " exp " & std_logic'image(exp_is_swp)       severity error;
                    assert jump_or_call = exp_jump_or_call report "  jump_or_call mismatch: got " & std_logic'image(jump_or_call) & " exp " & std_logic'image(exp_jump_or_call) severity error;
                    assert is_hlt       = exp_is_hlt       report "  is_hlt mismatch: got "       & std_logic'image(is_hlt)       & " exp " & std_logic'image(exp_is_hlt)       severity error;
                    assert read_a       = exp_read_a       report "  read_a mismatch: got "       & std_logic'image(read_a)       & " exp " & std_logic'image(exp_read_a)       severity error;
                    assert read_b       = exp_read_b       report "  read_b mismatch: got "       & std_logic'image(read_b)       & " exp " & std_logic'image(exp_read_b)       severity error;
                    assert alu_src      = exp_alu_src      report "  alu_src mismatch: got "      & std_logic'image(alu_src)      & " exp " & std_logic'image(exp_alu_src)      severity error;
                    assert in_op        = exp_in_op        report "  in_op mismatch: got "        & std_logic'image(in_op)        & " exp " & std_logic'image(exp_in_op)        severity error;
                    assert out_op       = exp_out_op       report "  out_op mismatch: got "       & std_logic'image(out_op)       & " exp " & std_logic'image(exp_out_op)       severity error;
                    assert movs         = exp_movs         report "  movs mismatch: got "         & std_logic'image(movs)         & " exp " & std_logic'image(exp_movs)         severity error;
                    assert flag_write   = exp_flag_write   report "  flag_write mismatch: got "   & std_logic'image(flag_write)   & " exp " & std_logic'image(exp_flag_write)   severity error;
                    assert carry_write  = exp_carry_write  report "  carry_write mismatch: got "  & std_logic'image(carry_write)  & " exp " & std_logic'image(exp_carry_write)  severity error;
                    assert setc         = exp_setc         report "  setc mismatch: got "         & std_logic'image(setc)         & " exp " & std_logic'image(exp_setc)         severity error;
                    assert cond_jump    = exp_cond_jump    report "  cond_jump mismatch: got "    & std_logic'image(cond_jump)    & " exp " & std_logic'image(exp_cond_jump)    severity error;
                    assert mem_read     = exp_mem_read     report "  mem_read mismatch: got "     & std_logic'image(mem_read)     & " exp " & std_logic'image(exp_mem_read)     severity error;
                    assert mem_write    = exp_mem_write    report "  mem_write mismatch: got "    & std_logic'image(mem_write)    & " exp " & std_logic'image(exp_mem_write)    severity error;
                    assert memory_op    = exp_memory_op    report "  memory_op mismatch: got "    & std_logic'image(memory_op)    & " exp " & std_logic'image(exp_memory_op)    severity error;
                    assert stack_op     = exp_stack_op     report "  stack_op mismatch: got "     & std_logic'image(stack_op)     & " exp " & std_logic'image(exp_stack_op)     severity error;
                    assert ret_rti      = exp_ret_rti      report "  ret_rti mismatch: got "      & std_logic'image(ret_rti)      & " exp " & std_logic'image(exp_ret_rti)      severity error;
                    assert call_op      = exp_call_op      report "  call_op mismatch: got "      & std_logic'image(call_op)      & " exp " & std_logic'image(exp_call_op)      severity error;
                    assert int_op       = exp_int_op       report "  int_op mismatch: got "       & std_logic'image(int_op)       & " exp " & std_logic'image(exp_int_op)       severity error;
                    assert reg_write    = exp_reg_write    report "  reg_write mismatch: got "    & std_logic'image(reg_write)    & " exp " & std_logic'image(exp_reg_write)    severity error;
                    assert mem_to_reg   = exp_mem_to_reg   report "  mem_to_reg mismatch: got "   & std_logic'image(mem_to_reg)   & " exp " & std_logic'image(exp_mem_to_reg)   severity error;
                end if;
            end loop;
        end procedure;
    begin
        -- Columns:
        -- name, opcode, func, int,
        -- imm32_base, is_swp, jump_or_call, is_hlt, read_a, read_b, alu_src, in_op, out_op, movs,
        -- flag_write, carry_write, setc, cond_jump, mem_read, mem_write, memory_op, stack_op,
        -- ret_rti, call_op, int_op, reg_write, mem_to_reg

        -- One-Operand (SYS / IO / ALU)
        check_instr("NOP",   "00000", "000", '0', '0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0');
        check_instr("HLT",   "00000", "001", '0', '0','0','0','1','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0');
        check_instr("SETC",  "00000", "010", '0', '0','0','0','0','0','0','0','0','0','0','0','1','1','0','0','0','0','0','0','0','0','0','0');
        check_instr("NOT",   "00100", "101", '0', '0','0','0','0','1','0','0','0','0','0','1','0','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("INC",   "00100", "010", '0', '0','0','0','0','1','0','0','0','0','0','1','1','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("OUT",   "00001", "000", '0', '0','0','0','0','0','1','0','0','1','0','0','0','0','0','0','0','0','0','0','0','0','0','0');
        check_instr("IN",    "00001", "111", '0', '0','0','0','0','0','0','0','1','0','0','0','0','0','0','0','0','0','0','0','0','0','1','0');

        -- Two/Three-Operand ALU + Internal MOVS
        check_instr("MOV",   "00100", "111", '0', '0','0','0','0','0','1','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("SWAP",  "00110", "111", '0', '0','1','0','0','0','1','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("CMP",   "00101", "001", '0', '0','0','0','0','1','1','0','0','0','0','1','1','0','0','0','0','0','0','0','0','0','0','0');
        check_instr("ADD",   "00100", "000", '0', '0','0','0','0','1','1','0','0','0','0','1','1','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("SUB",   "00100", "001", '0', '0','0','0','0','1','1','0','0','0','0','1','1','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("AND",   "00100", "100", '0', '0','0','0','0','1','1','0','0','0','0','1','0','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("MOVS",  "00111", "111", '0', '0','0','0','0','0','1','0','0','0','1','0','0','0','0','0','0','0','0','0','0','0','1','0');

        -- Two-Word ALU Immediate (ALUI)
        check_instr("IADD",  "10100", "000", '0', '1','0','0','0','1','0','1','0','0','0','1','1','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("SHL",   "10100", "011", '0', '1','0','0','0','1','0','1','0','0','0','1','1','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("SHR",   "10100", "110", '0', '1','0','0','0','1','0','1','0','0','0','1','0','0','0','0','0','0','0','0','0','0','1','0');
        check_instr("LDM",   "10100", "111", '0', '1','0','0','0','0','0','1','0','0','0','0','0','0','0','0','0','0','0','0','0','0','1','0');

        -- Memory Operations (MEMD & STACK)
        check_instr("LDD",   "11000", "000", '0', '1','0','0','0','1','0','1','0','0','0','0','0','0','0','1','0','1','0','0','0','0','1','1');
        check_instr("STD",   "11000", "001", '0', '1','0','0','0','1','1','1','0','0','0','0','0','0','0','0','1','1','0','0','0','0','0','0');
        check_instr("PUSH",  "01000", "001", '0', '0','0','0','0','0','1','0','0','0','0','0','0','0','0','0','1','1','1','0','0','0','0','0');
        check_instr("POP",   "01000", "000", '0', '0','0','0','0','0','0','0','0','0','0','0','0','0','0','1','0','1','1','0','0','0','1','1');

        -- Branch & Control Flow (BR & CTRL + Internal HWINT)
        check_instr("JZ",    "11100", "000", '0', '1','0','0','0','0','0','1','0','0','0','0','0','0','1','0','0','0','0','0','0','0','0','0');
        check_instr("JN",    "11100", "010", '0', '1','0','0','0','0','0','1','0','0','0','0','0','0','1','0','0','0','0','0','0','0','0','0');
        check_instr("JC",    "11100", "100", '0', '1','0','0','0','0','0','1','0','0','0','0','0','0','1','0','0','0','0','0','0','0','0','0');
        check_instr("JMP",   "11100", "110", '0', '1','0','1','0','0','0','1','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0','0');
        check_instr("CALL",  "11100", "111", '0', '1','0','1','0','0','0','1','0','0','0','0','0','0','0','0','1','1','1','0','1','0','0','0');
        check_instr("INT",   "11100", "111", '1', '1','0','1','0','0','0','1','0','0','0','0','0','0','0','0','1','1','1','0','0','1','0','0');
        check_instr("RET",   "01100", "000", '0', '0','0','0','0','0','0','0','0','0','0','0','0','0','0','1','0','1','1','1','0','0','0','0');
        check_instr("RTI",   "01100", "010", '0', '0','0','0','0','0','0','0','0','0','0','0','0','0','0','1','0','1','1','1','0','0','0','0');
        check_instr("HWINT", "11100", "111", '1', '1','0','1','0','0','0','1','0','0','0','0','0','0','0','0','1','1','1','0','0','1','0','0');

        report "control_unit_tb finished: " & integer'image(test_count) & " checks, "
               & integer'image(fail_count) & " failures" severity note;
        assert fail_count = 0 report "CONTROL_UNIT TESTBENCH FAILED" severity failure;
        report "CONTROL_UNIT TESTBENCH PASSED" severity note;
        wait;
    end process stim;
end tb;
