library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Decode Stage: field extraction, HWINT detection, valid decode redirect,
-- IF/ID enable gating, and control bundle packing for ID/EX1.
entity decode_stage is
    port(
        if_id_instr      : in  std_logic_vector(31 downto 0); -- IF/ID Instruction[31:0]
        f2_invalid       : in  std_logic;                     -- F2 Invalid
        stall_id         : in  std_logic;                     -- HDU Stall_ID
        hlt_en           : in  std_logic;                     -- HLT FSM IF/ID enable
        cond_jump_taken  : in  std_logic;                     -- EX2 taken conditional branch
        mem_wb_ret       : in  std_logic;                     -- MEM/WB RET/RTI flush
        rf_read_data2    : in  std_logic_vector(31 downto 0); -- RegFile ReadData2
        f2_imm32         : in  std_logic_vector(31 downto 0); -- F2 DEMUX Imm32
        is_swp           : in  std_logic;                     -- CU SWAP cycle-1 indicator
        read_a           : in  std_logic;                     -- CU ReadA
        jump_or_call     : in  std_logic;                     -- CU Jump or Call
        alu_src          : in  std_logic;                     -- CU ALUSrc
        in_op            : in  std_logic;                     -- CU InOp
        out_op           : in  std_logic;                     -- CU OutOp
        movs             : in  std_logic;                     -- CU MOVS
        flag_write       : in  std_logic;                     -- CU FlagWrite
        carry_write      : in  std_logic;                     -- CU CarryWrite
        setc             : in  std_logic;                     -- CU SETC
        cond_jump        : in  std_logic;                     -- CU CondJump
        mem_read         : in  std_logic;                     -- CU MemRead
        mem_write        : in  std_logic;                     -- CU MemWrite
        stack_op         : in  std_logic;                     -- CU StackOp
        ret_rti          : in  std_logic;                     -- CU RET/RTI
        call_op          : in  std_logic;                     -- CU CALL
        int_op           : in  std_logic;                     -- CU INT
        reg_write        : in  std_logic;                     -- CU RegWrite
        mem_to_reg       : in  std_logic;                     -- CU MemToReg
        opcode           : out std_logic_vector(4 downto 0);  -- IF/ID.Inst[31:27]
        a                : out std_logic_vector(2 downto 0);  -- IF/ID.Inst[26:24]
        b                : out std_logic_vector(2 downto 0);  -- IF/ID.Inst[23:21]
        d                : out std_logic_vector(2 downto 0);  -- IF/ID.Inst[20:18]
        hdu_a            : out std_logic_vector(2 downto 0);  -- HDU source-A reg (D during SWAP)
        hdu_read_a       : out std_logic;                     -- HDU ReadA ('1' during SWAP)
        func             : out std_logic_vector(2 downto 0);  -- IF/ID.Inst[2:0] -> CU
        ex1_func         : out std_logic_vector(2 downto 0);  -- Func[2:0] -> ID/EX1 (111 for STD/PUSH)
        int_bit          : out std_logic;                     -- IF/ID.Inst[3]
        id_hwint         : out std_logic;                     -- IF/ID.Inst[4] and IF/ID.Inst[3]
        uncond_jump_call : out std_logic;                     -- valid early JMP/CALL/INT/HWINT
        if_id_en         : out std_logic;                     -- IF/ID enable = HLT_EN and ((not Stall_ID) or cond_jump_taken or mem_wb_ret)
        id_read_data2    : out std_logic_vector(31 downto 0); -- RegFile ReadData2 or ALU Imm32
        id_imm12         : out std_logic_vector(11 downto 0); -- Imm32[11:0] for EX2 EA / branches
        ex1_ctrl         : out std_logic_vector(6 downto 0);  -- packed EX1 bundle (bit 6 = is_alu_imm)
        ex2_ctrl         : out std_logic;                     -- packed EX2 bundle (CondJump)
        m_ctrl           : out std_logic_vector(2 downto 0);  -- binary-encoded M bundle
        wb_ctrl          : out std_logic_vector(1 downto 0)   -- packed WB bundle
    );
end entity decode_stage;

architecture rtl of decode_stage is
    signal is_alu        : std_logic;
    signal is_mem        : std_logic;
    signal is_alu_imm    : std_logic;
    signal is_store_data : std_logic;
begin

    -- Instruction class decode for ReadData2 / Imm32 sharing & STD/PUSH PASS B
    is_alu        <= (not if_id_instr(30)) and if_id_instr(29);
    is_mem        <= if_id_instr(30) and (not if_id_instr(29));
    is_alu_imm    <= alu_src and is_alu;
    is_store_data <= is_mem and mem_write;

    -- Instruction field extraction
    opcode     <= if_id_instr(31 downto 27);
    a          <= if_id_instr(26 downto 24);
    b          <= if_id_instr(23 downto 21);
    d          <= if_id_instr(20 downto 18);
    hdu_a      <= if_id_instr(20 downto 18) when is_swp = '1' else if_id_instr(26 downto 24);
    hdu_read_a <= '1' when is_swp = '1' else read_a;
    func       <= if_id_instr(2 downto 0);
    ex1_func   <= "111" when is_store_data = '1' else if_id_instr(2 downto 0);
    int_bit    <= if_id_instr(3);
    id_hwint   <= if_id_instr(4) and if_id_instr(3);

    -- Early decode redirect & IF/ID enable
    uncond_jump_call <= jump_or_call and (not f2_invalid) and (not stall_id);
    if_id_en         <= hlt_en and ((not stall_id) or cond_jump_taken or mem_wb_ret);

    -- Share id_ex1 ReadData2 with Imm32 for ALU-immediate ops (LDM/IADD/SHL/SHR)
    id_read_data2 <= f2_imm32 when is_alu_imm = '1' else rf_read_data2;
    id_imm12      <= f2_imm32(11 downto 0);

    -- Control bundle packing matching src/pipeline_regs.vhd
    -- M bundle binary encoding: 000=NONE, 001=LDD, 010=STD, 011=POP,
    --                           100=PUSH, 101=RET/RTI, 110=CALL, 111=INT/HWINT
    ex1_ctrl <= is_alu_imm & in_op & out_op & movs & flag_write & carry_write & setc;
    ex2_ctrl <= cond_jump;
    m_ctrl   <= "111" when int_op   = '1' else
                "110" when call_op  = '1' else
                "101" when ret_rti  = '1' else
                "100" when (stack_op = '1' and mem_write = '1') else
                "011" when (stack_op = '1' and mem_read  = '1') else
                "010" when mem_write = '1' else
                "001" when mem_read  = '1' else
                "000";
    wb_ctrl  <= reg_write & mem_to_reg;

end architecture rtl;
