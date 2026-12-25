library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Combinational Control Unit (Decode stage).
-- Decodes IF/ID.Inst[31:27] (opcode), IF/ID.Inst[2:0] (func), IF/ID.Inst[3] (int_bit),
-- and f2_invalid into fetch/hazard/pipeline control signals per docs/units/control_unit.md.
entity control_unit is
    port(
        opcode       : in  std_logic_vector(4 downto 0); -- IF/ID.Inst[31:27] (op4..op0)
        func         : in  std_logic_vector(2 downto 0); -- IF/ID.Inst[2:0] (F2..F0)
        int_bit      : in  std_logic;                    -- IF/ID.Inst[3] (INT)
        f2_invalid   : in  std_logic;                    -- MEM/WB.MemOP OR F2_Flush
        imm32_valid  : out std_logic;                    -- op4 AND NOT f2_invalid
        w8_imm32     : out std_logic;                    -- op4 AND f2_invalid
        is_swp       : out std_logic;                    -- IsALU AND op1 AND NOT op0
        jump_or_call : out std_logic;                    -- IsCTL AND op4 AND F2 AND F1
        is_hlt       : out std_logic;                    -- IsSYS AND F0
        read_a       : out std_logic;                    -- (IsALU AND NOT (F2 AND F1 AND F0)) OR (IsMEM AND op4)
        read_b       : out std_logic;                    -- (IsALU AND NOT op4 AND ((NOT F1 AND NOT (F2 AND F0)) OR (F1 AND F0))) OR (IsMEM AND F0) OR OutOp
        alu_src      : out std_logic;                    -- op4
        in_op        : out std_logic;                    -- IsIO AND F0
        out_op       : out std_logic;                    -- IsIO AND NOT F0
        movs         : out std_logic;                    -- IsALU AND op1 AND op0
        flag_write   : out std_logic;                    -- IsALU AND NOT (F2 AND F1 AND F0)
        carry_write  : out std_logic;                    -- (IsALU AND NOT F2) OR SETC
        setc         : out std_logic;                    -- IsSYS AND F1
        cond_jump    : out std_logic;                    -- IsCTL AND op4 AND NOT (F2 AND F1)
        mem_read     : out std_logic;                    -- (IsMEM AND NOT F0) OR (IsCTL AND NOT op4 AND NOT F0)
        mem_write    : out std_logic;                    -- (IsMEM OR IsCTL) AND F0
        memory_op    : out std_logic;                    -- MemRead OR MemWrite
        stack_op     : out std_logic;                    -- (IsMEM AND NOT op4) OR (IsCTL AND (NOT op4 OR F0))
        ret_rti      : out std_logic;                    -- IsCTL AND NOT op4 AND NOT F0
        call_op      : out std_logic;                    -- IsCTL AND op4 AND F0 AND NOT int_bit
        int_op       : out std_logic;                    -- int_bit
        reg_write    : out std_logic;                    -- (IsALU AND NOT CMP) OR InOp OR (IsMEM AND NOT F0)
        mem_to_reg   : out std_logic                     -- IsMEM AND NOT F0
    );
end control_unit;

architecture rtl of control_unit is
    -- Internal instruction class decode signals (docs/units/control_unit.md section 2)
    signal is_sys : std_logic;
    signal is_io  : std_logic;
    signal is_alu : std_logic;
    signal is_mem : std_logic;
    signal is_ctl : std_logic;

    -- Internal helper signals (avoid reading out ports in VHDL-93)
    signal is_cmp       : std_logic;
    signal in_op_i      : std_logic;
    signal out_op_i     : std_logic;
    signal setc_i       : std_logic;
    signal mem_read_i   : std_logic;
    signal mem_write_i  : std_logic;
    signal mem_to_reg_i : std_logic;
    signal func_all_1   : std_logic;
begin

    -- Class decode
    is_sys <= '1' when opcode = "00000" else '0';
    is_io  <= '1' when opcode = "00001" else '0';
    is_alu <= (not opcode(3)) and opcode(2);
    is_mem <= opcode(3) and (not opcode(2));
    is_ctl <= opcode(3) and opcode(2);

    -- Shared internal terms
    func_all_1   <= func(2) and func(1) and func(0);
    is_cmp       <= is_alu and (not opcode(1)) and opcode(0);
    in_op_i      <= is_io and func(0);
    out_op_i     <= is_io and (not func(0));
    setc_i       <= is_sys and func(1);
    mem_read_i   <= (is_mem and (not func(0))) or (is_ctl and (not opcode(4)) and (not func(0)));
    mem_write_i  <= (is_mem or is_ctl) and func(0);
    mem_to_reg_i <= is_mem and (not func(0));

    -- Fetch & hazard control outputs
    imm32_valid  <= opcode(4) and (not f2_invalid);
    w8_imm32     <= opcode(4) and f2_invalid;
    is_swp       <= is_alu and opcode(1) and (not opcode(0));
    jump_or_call <= is_ctl and opcode(4) and func(2) and func(1);
    is_hlt       <= is_sys and func(0);
    read_a       <= (is_alu and (not func_all_1)) or (is_mem and opcode(4));
    read_b       <= (is_alu and (not opcode(4)) and (((not func(1)) and (not (func(2) and func(0)))) or (func(1) and func(0))))
                    or (is_mem and func(0))
                    or out_op_i;

    -- Pipeline control outputs
    alu_src      <= opcode(4);
    in_op        <= in_op_i;
    out_op       <= out_op_i;
    movs         <= is_alu and opcode(1) and opcode(0);
    flag_write   <= is_alu and (not func_all_1);
    carry_write  <= (is_alu and (not func(2))) or setc_i;
    setc         <= setc_i;
    cond_jump    <= is_ctl and opcode(4) and (not (func(2) and func(1)));
    mem_read     <= mem_read_i;
    mem_write    <= mem_write_i;
    memory_op    <= mem_read_i or mem_write_i;
    stack_op     <= (is_mem and (not opcode(4))) or (is_ctl and ((not opcode(4)) or func(0)));
    ret_rti      <= is_ctl and (not opcode(4)) and (not func(0));
    call_op      <= is_ctl and opcode(4) and func(0) and (not int_bit);
    int_op       <= int_bit;
    reg_write    <= (is_alu and (not is_cmp)) or in_op_i or mem_to_reg_i;
    mem_to_reg   <= mem_to_reg_i;

end rtl;
