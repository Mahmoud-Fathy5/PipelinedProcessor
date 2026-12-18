library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Execute-2 Stage: conditional branch resolution (MUX[v-40]), shared 12-bit
-- effective address / saved-PC ADDER (LDD/STD vs CALL/INT/HWINT), and RTI derivation.
entity execute2_stage is
    port(
        ex1_ex2_read_data1 : in  std_logic_vector(11 downto 0); -- forwarded ReadData1[11:0]
        ex1_ex2_imm        : in  std_logic_vector(11 downto 0); -- immediate/offset[11:0]
        ex1_ex2_pc         : in  std_logic_vector(11 downto 0); -- EX1/EX2 PC[11:0]
        ex1_ex2_func       : in  std_logic_vector(2 downto 0);  -- EX1/EX2 Func[2:0]
        ex1_ex2_hwint      : in  std_logic;                     -- EX1/EX2 HWINT
        ex1_ex2_cond_jump  : in  std_logic;                     -- EX1/EX2.EX2.CondJump
        ex1_ex2_m          : in  std_logic_vector(2 downto 0);  -- EX1/EX2 encoded M bundle
        ex1_ex2_wb         : in  std_logic_vector(1 downto 0);  -- RegWrite, MemToReg
        ccr                : in  std_logic_vector(2 downto 0);  -- direct CCR[2:0] = {C, N, Z}
        cond_jump_taken    : out std_logic;                     -- resolved ConditionalJump
        cond_target        : out std_logic_vector(11 downto 0); -- branch target address
        calc_addr          : out std_logic_vector(11 downto 0); -- 12-bit EA or saved PC
        wb_out             : out std_logic_vector(2 downto 0)   -- RegWrite, MemToReg, RTI
    );
end entity execute2_stage;

architecture rtl of execute2_stage is
    signal branch_flag : std_logic;
    signal ret_rti     : std_logic;
    signal rti_bit     : std_logic;
    signal call_or_int : std_logic;
    signal call_op     : std_logic;
    signal int_op      : std_logic;
    signal pc_inc      : unsigned(11 downto 0);
    signal adder_a     : std_logic_vector(11 downto 0);
    signal adder_b     : std_logic_vector(11 downto 0);
begin

    -- Branch condition flag MUX on FUNC[2:1]: 00=Z, 01=N, 10=C, 11=0
    with ex1_ex2_func(2 downto 1) select
        branch_flag <= ccr(0) when "00",
                       ccr(1) when "01",
                       ccr(2) when "10",
                       '0'    when others;

    cond_jump_taken <= ex1_ex2_cond_jump and branch_flag;
    cond_target     <= ex1_ex2_imm;

    -- Decode M bundle for shared 12-bit adder:
    --   110 = CALL (+2), 111 = INT (+1) / HWINT (+0), 101 = RET/RTI, else LDD/STD (Rsrc1 + imm)
    call_or_int <= ex1_ex2_m(2) and ex1_ex2_m(1);
    call_op     <= call_or_int and (not ex1_ex2_m(0));
    int_op      <= call_or_int and ex1_ex2_m(0);
    ret_rti     <= '1' when ex1_ex2_m = "101" else '0';

    pc_inc <= to_unsigned(2, 12) when call_op = '1' else
              to_unsigned(1, 12) when (int_op = '1' and ex1_ex2_hwint = '0') else
              to_unsigned(0, 12);

    adder_a   <= ex1_ex2_pc               when call_or_int = '1' else ex1_ex2_read_data1;
    adder_b   <= std_logic_vector(pc_inc) when call_or_int = '1' else ex1_ex2_imm;
    calc_addr <= std_logic_vector(unsigned(adder_a) + unsigned(adder_b));

    -- Derive RTI and pack EX2/MEM.WB (RegWrite, MemToReg, RTI)
    rti_bit <= ret_rti and ex1_ex2_func(1);
    wb_out  <= ex1_ex2_wb & rti_bit;

end architecture rtl;
