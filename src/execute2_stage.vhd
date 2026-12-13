library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Execute-2 Stage: conditional branch resolution (MUX[v-40]), 12-bit effective
-- address ADDER (LDD/STD), and RTI derivation for EX2/MEM.WB.
entity execute2_stage is
    port(
        ex1_ex2_read_data1 : in  std_logic_vector(11 downto 0); -- forwarded ReadData1[11:0]
        ex1_ex2_imm        : in  std_logic_vector(11 downto 0); -- immediate/offset[11:0]
        ex1_ex2_func       : in  std_logic_vector(2 downto 0);  -- EX1/EX2 Func[2:0]
        ex1_ex2_cond_jump  : in  std_logic;                     -- EX1/EX2.EX2.CondJump
        ex1_ex2_ret_rti    : in  std_logic;                     -- EX1/EX2.M.RET_RTI
        ex1_ex2_wb         : in  std_logic_vector(1 downto 0);  -- RegWrite, MemToReg
        ccr                : in  std_logic_vector(2 downto 0);  -- direct CCR[2:0] = {C, N, Z}
        cond_jump_taken    : out std_logic;                     -- resolved ConditionalJump
        cond_target        : out std_logic_vector(11 downto 0); -- branch target address
        calc_addr          : out std_logic_vector(11 downto 0); -- 12-bit effective memory address
        wb_out             : out std_logic_vector(2 downto 0)   -- RegWrite, MemToReg, RTI
    );
end entity execute2_stage;

architecture rtl of execute2_stage is
    signal branch_flag : std_logic;
    signal rti_bit     : std_logic;
begin

    -- Branch condition flag MUX on FUNC[2:1]: 00=Z, 01=N, 10=C, 11=0
    with ex1_ex2_func(2 downto 1) select
        branch_flag <= ccr(0) when "00",
                       ccr(1) when "01",
                       ccr(2) when "10",
                       '0'    when others;

    cond_jump_taken <= ex1_ex2_cond_jump and branch_flag;
    cond_target     <= ex1_ex2_imm;

    -- 12-bit effective address ADDER
    calc_addr <= std_logic_vector(unsigned(ex1_ex2_read_data1) + unsigned(ex1_ex2_imm));

    -- Derive RTI and pack EX2/MEM.WB (RegWrite, MemToReg, RTI)
    rti_bit <= ex1_ex2_ret_rti and ex1_ex2_func(1);
    wb_out  <= ex1_ex2_wb & rti_bit;

end architecture rtl;
