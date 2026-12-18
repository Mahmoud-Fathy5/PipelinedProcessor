library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ccr_reg is
    port(
        clk         : in  std_logic;
        rst         : in  std_logic;
        z_in        : in  std_logic;
        n_in        : in  std_logic;
        c_in        : in  std_logic;
        setc        : in  std_logic;
        rti_flags   : in  std_logic_vector(2 downto 0);
        mem_wb_rti  : in  std_logic;
        flag_write  : in  std_logic;
        carry_write : in  std_logic;
        cond_jump   : in  std_logic;
        jump_func   : in  std_logic_vector(1 downto 0);
        ccr_out     : out std_logic_vector(2 downto 0)
    );
end entity ccr_reg;

architecture rtl of ccr_reg is
    signal ccr      : std_logic_vector(2 downto 0) := "000";
    signal next_ccr : std_logic_vector(2 downto 0);
    signal clear_z  : std_logic;
    signal clear_n  : std_logic;
    signal clear_c  : std_logic;
begin

    -- Priority clearing of tested flag on taken ConditionalJump (FUNC[2:1])
    clear_z <= '1' when (cond_jump = '1' and jump_func = "00") else '0';
    clear_n <= '1' when (cond_jump = '1' and jump_func = "01") else '0';
    clear_c <= '1' when (cond_jump = '1' and jump_func = "10") else '0';

    -- Next-state priority per bit: Clear_x > MEM/WB.RTI > EX1/SETC (if not cond_jump) > hold
    next_ccr(0) <= '0'          when clear_z = '1' else
                   rti_flags(0) when mem_wb_rti = '1' else
                   z_in         when (flag_write = '1' and cond_jump = '0') else
                   ccr(0);

    next_ccr(1) <= '0'          when clear_n = '1' else
                   rti_flags(1) when mem_wb_rti = '1' else
                   n_in         when (flag_write = '1' and cond_jump = '0') else
                   ccr(1);

    next_ccr(2) <= '0'          when clear_c = '1' else
                   rti_flags(2) when mem_wb_rti = '1' else
                   (c_in or setc) when (carry_write = '1' and cond_jump = '0') else
                   ccr(2);

    -- Register CCR[2:0] = {C, N, Z} on rising_edge(clk) with async active-low reset
    ccr_reg_proc : process(clk, rst)
    begin
        if rst = '0' then
            ccr <= "000";
        elsif rising_edge(clk) then
            ccr <= next_ccr;
        end if;
    end process ccr_reg_proc;

    ccr_out <= ccr;

end architecture rtl;
