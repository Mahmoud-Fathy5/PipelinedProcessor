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
    signal ccr          : std_logic_vector(2 downto 0) := "000";
    signal carry_mux_in : std_logic;
    signal mux_flags    : std_logic_vector(2 downto 0);
    signal clear_z      : std_logic;
    signal clear_n      : std_logic;
    signal clear_c      : std_logic;
    signal z_en         : std_logic;
    signal n_en         : std_logic;
    signal c_en         : std_logic;
begin

    -- Carry input combines ALU carry and SETC
    carry_mux_in <= c_in or setc;

    -- Select between MEM/WB.RTI restored flags (Mem.ReadData[31:29]) and EX1/SETC flags
    mux_flags <= rti_flags when mem_wb_rti = '1' else (carry_mux_in & n_in & z_in);

    -- Priority clearing of tested flag on taken ConditionalJump (FUNC[2:1])
    clear_z <= '1' when (cond_jump = '1' and jump_func = "00") else '0';
    clear_n <= '1' when (cond_jump = '1' and jump_func = "01") else '0';
    clear_c <= '1' when (cond_jump = '1' and jump_func = "10") else '0';

    -- Split write enables for Z, N, C
    z_en <= (flag_write and not cond_jump) or mem_wb_rti or clear_z;
    n_en <= (flag_write and not cond_jump) or mem_wb_rti or clear_n;
    c_en <= (carry_write and not cond_jump) or mem_wb_rti or clear_c;

    -- Register CCR[2:0] = {C, N, Z} on rising_edge(clk) with async active-low reset
    ccr_reg_proc : process(clk, rst)
    begin
        if rst = '0' then
            ccr <= "000";
        elsif rising_edge(clk) then
            if z_en = '1' then
                if clear_z = '1' then
                    ccr(0) <= '0';
                else
                    ccr(0) <= mux_flags(0);
                end if;
            end if;

            if n_en = '1' then
                if clear_n = '1' then
                    ccr(1) <= '0';
                else
                    ccr(1) <= mux_flags(1);
                end if;
            end if;

            if c_en = '1' then
                if clear_c = '1' then
                    ccr(2) <= '0';
                else
                    ccr(2) <= mux_flags(2);
                end if;
            end if;
        end if;
    end process ccr_reg_proc;

    ccr_out <= ccr;

end architecture rtl;
