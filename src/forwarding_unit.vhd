library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Combinational Forwarding Unit (Execute-1 stage).
-- Resolves RAW data hazards by selecting between ID/EX1 register values and
-- newer results in EX1/EX2, EX2/MEM, or MEM/WB with priority EX1/EX2 > EX2/MEM > MEM/WB.
-- MemToReg suppresses EX1/EX2 and EX2/MEM forwarding (loads wait for MEM/WB).
-- id_ex1_movs masks ONLY EX1/EX2 forwarding (SWAP second half reads old Rdst).
-- R0 ("000") is a normal GPR and forwards whenever reg_write = '1'.
entity forwarding_unit is
    port(
        id_ex1_a           : in  std_logic_vector(2 downto 0);
        id_ex1_b           : in  std_logic_vector(2 downto 0);
        id_ex1_movs        : in  std_logic;
        ex1_ex2_d          : in  std_logic_vector(2 downto 0);
        ex1_ex2_reg_write  : in  std_logic;
        ex1_ex2_mem_to_reg : in  std_logic;
        ex2_mem_d          : in  std_logic_vector(2 downto 0);
        ex2_mem_reg_write  : in  std_logic;
        ex2_mem_mem_to_reg : in  std_logic;
        mem_wb_d           : in  std_logic_vector(2 downto 0);
        mem_wb_reg_write   : in  std_logic;
        fwd_a              : out std_logic_vector(1 downto 0); -- 00=ID/EX1, 01=EX1/EX2, 10=EX2/MEM, 11=MEM/WB
        fwd_b              : out std_logic_vector(1 downto 0)  -- 00=ID/EX1, 01=EX1/EX2, 10=EX2/MEM, 11=MEM/WB
    );
end forwarding_unit;

architecture rtl of forwarding_unit is
    signal ex1_ex2_fwd_en : std_logic;
    signal ex2_mem_fwd_en : std_logic;
    signal mem_wb_fwd_en  : std_logic;
begin

    ex1_ex2_fwd_en <= ex1_ex2_reg_write and (not ex1_ex2_mem_to_reg) and (not id_ex1_movs);
    ex2_mem_fwd_en <= ex2_mem_reg_write and (not ex2_mem_mem_to_reg);
    mem_wb_fwd_en  <= mem_wb_reg_write;

    fwd_a <= "01" when (ex1_ex2_fwd_en = '1' and ex1_ex2_d = id_ex1_a) else
             "10" when (ex2_mem_fwd_en = '1' and ex2_mem_d = id_ex1_a) else
             "11" when (mem_wb_fwd_en  = '1' and mem_wb_d  = id_ex1_a) else
             "00";

    fwd_b <= "01" when (ex1_ex2_fwd_en = '1' and ex1_ex2_d = id_ex1_b) else
             "10" when (ex2_mem_fwd_en = '1' and ex2_mem_d = id_ex1_b) else
             "11" when (mem_wb_fwd_en  = '1' and mem_wb_d  = id_ex1_b) else
             "00";

end rtl;
