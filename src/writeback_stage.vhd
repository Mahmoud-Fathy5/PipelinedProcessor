library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Write-Back Stage: unpacks MEM/WB.WB (RegWrite, MemToReg, RTI),
-- selects RegFile WriteData (Mem.ReadData vs CalculatedValue),
-- and extracts RTI flags [31:29] and RET/RTI return PC [11:0].
entity writeback_stage is
    port(
        mem_wb_wb         : in  std_logic_vector(2 downto 0);  -- RegWrite, MemToReg, RTI
        mem_wb_calc_value : in  std_logic_vector(31 downto 0); -- MEM/WB CalculatedValue
        mem_read_data     : in  std_logic_vector(31 downto 0); -- synchronous Mem.ReadData
        reg_write         : out std_logic;                     -- RegFile WriteEnable
        rti               : out std_logic;                     -- MEM/WB.WB.RTI -> CCR_REG
        wb_write_data     : out std_logic_vector(31 downto 0); -- MUX[b-14] -> RegFile & EX1 fwd
        rti_flags         : out std_logic_vector(2 downto 0);  -- Mem.ReadData[31:29] -> CCR_REG
        ret_target_pc     : out std_logic_vector(11 downto 0)  -- Mem.ReadData[11:0] -> Fetch PC
    );
end entity writeback_stage;

architecture rtl of writeback_stage is
    signal mem_to_reg : std_logic;
begin

    reg_write  <= mem_wb_wb(2);
    mem_to_reg <= mem_wb_wb(1);
    rti        <= mem_wb_wb(0);

    wb_write_data <= mem_read_data when mem_to_reg = '1' else mem_wb_calc_value;
    rti_flags     <= mem_read_data(31 downto 29);
    ret_target_pc <= mem_read_data(11 downto 0);

end architecture rtl;
