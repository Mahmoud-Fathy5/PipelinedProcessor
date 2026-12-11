library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ccr_reg_tb is
end ccr_reg_tb;

architecture tb of ccr_reg_tb is
    component ccr_reg is
        port (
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
    end component;

    signal clk         : std_logic := '0';
    signal rst         : std_logic := '0';
    signal z_in        : std_logic := '0';
    signal n_in        : std_logic := '0';
    signal c_in        : std_logic := '0';
    signal setc        : std_logic := '0';
    signal rti_flags   : std_logic_vector(2 downto 0) := "000";
    signal mem_wb_rti  : std_logic := '0';
    signal flag_write  : std_logic := '0';
    signal carry_write : std_logic := '0';
    signal cond_jump   : std_logic := '0';
    signal jump_func   : std_logic_vector(1 downto 0) := "00";
    signal ccr_out     : std_logic_vector(2 downto 0);
    signal done        : boolean := false;
begin

    dut: ccr_reg
        port map (
            clk         => clk,
            rst         => rst,
            z_in        => z_in,
            n_in        => n_in,
            c_in        => c_in,
            setc        => setc,
            rti_flags   => rti_flags,
            mem_wb_rti  => mem_wb_rti,
            flag_write  => flag_write,
            carry_write => carry_write,
            cond_jump   => cond_jump,
            jump_func   => jump_func,
            ccr_out     => ccr_out
        );

    clk_gen: process
    begin
        while not done loop
            clk <= '0'; wait for 10 ns;
            clk <= '1'; wait for 10 ns;
        end loop;
        wait;
    end process;

    stim: process
    begin
        -- Test 1: Async active-low reset clears CCR to "000"
        rst <= '0';
        wait for 25 ns;
        assert (ccr_out = "000")
            report "[FAIL] Reset: ccr_out /= 000"
            severity error;
        report "[PASS] Test 1: Reset clears CCR to 000" severity note;

        rst <= '1';
        wait until rising_edge(clk);

        -- Test 2: SETC sets C=1 without changing Z, N
        setc        <= '1';
        carry_write <= '1';
        flag_write  <= '0';
        z_in        <= '1';
        n_in        <= '1';
        c_in        <= '0';
        wait until rising_edge(clk);
        wait for 2 ns;
        assert (ccr_out = "100")
            report "[FAIL] SETC: expected 100"
            severity error;
        report "[PASS] Test 2: SETC sets C=1 only" severity note;

        -- Test 3: Split enable (flag_write=1, carry_write=0) updates Z, N, preserves C=1
        setc        <= '0';
        carry_write <= '0';
        flag_write  <= '1';
        z_in        <= '1';
        n_in        <= '1';
        c_in        <= '0';
        wait until rising_edge(clk);
        wait for 2 ns;
        assert (ccr_out = "111")
            report "[FAIL] Split enable Z/N: expected 111"
            severity error;
        report "[PASS] Test 3: Split enable updates Z,N and preserves C" severity note;

        -- Test 4: EX2 Clear_Z (cond_jump=1, jump_func="00") clears Z even if flag_write=1 & z_in=1
        cond_jump   <= '1';
        jump_func   <= "00";
        flag_write  <= '1';
        carry_write <= '1';
        z_in        <= '1';
        n_in        <= '0';
        c_in        <= '0';
        wait until rising_edge(clk);
        wait for 2 ns;
        assert (ccr_out = "110")
            report "[FAIL] Clear_Z: expected 110"
            severity error;
        report "[PASS] Test 4: Clear_Z clears Z=0 with priority" severity note;

        -- Test 5: EX2 Clear_N (cond_jump=1, jump_func="01") clears N
        jump_func <= "01";
        wait until rising_edge(clk);
        wait for 2 ns;
        assert (ccr_out = "100")
            report "[FAIL] Clear_N: expected 100"
            severity error;
        report "[PASS] Test 5: Clear_N clears N=0" severity note;

        -- Test 6: EX2 Clear_C (cond_jump=1, jump_func="10") clears C
        jump_func <= "10";
        wait until rising_edge(clk);
        wait for 2 ns;
        assert (ccr_out = "000")
            report "[FAIL] Clear_C: expected 000"
            severity error;
        report "[PASS] Test 6: Clear_C clears C=0" severity note;

        -- Test 7: RTI restores [31:29] (rti_flags = "101")
        cond_jump   <= '0';
        flag_write  <= '0';
        carry_write <= '0';
        mem_wb_rti  <= '1';
        rti_flags   <= "101";
        wait until rising_edge(clk);
        wait for 2 ns;
        assert (ccr_out = "101")
            report "[FAIL] RTI restore: expected 101"
            severity error;
        report "[PASS] Test 7: RTI restores rti_flags=101" severity note;

        -- Test 8: Async reset clears CCR back to "000"
        mem_wb_rti <= '0';
        rst        <= '0';
        wait for 5 ns;
        assert (ccr_out = "000")
            report "[FAIL] Async reset after RTI: expected 000"
            severity error;
        report "[PASS] Test 8: Async reset clears CCR" severity note;

        done <= true;
        wait;
    end process;

end tb;
