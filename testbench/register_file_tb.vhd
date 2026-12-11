library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity register_file_tb is
end register_file_tb;

architecture tb of register_file_tb is
    component register_file is
        port (
            clk        : in  std_logic;
            rst        : in  std_logic;
            reg_write  : in  std_logic;
            read_addr1 : in  std_logic_vector(2 downto 0);
            read_addr2 : in  std_logic_vector(2 downto 0);
            write_addr : in  std_logic_vector(2 downto 0);
            write_data : in  std_logic_vector(31 downto 0);
            read_data1 : out std_logic_vector(31 downto 0);
            read_data2 : out std_logic_vector(31 downto 0)
        );
    end component;

    signal clk        : std_logic := '0';
    signal rst        : std_logic := '0';
    signal reg_write  : std_logic := '0';
    signal read_addr1 : std_logic_vector(2 downto 0) := (others => '0');
    signal read_addr2 : std_logic_vector(2 downto 0) := (others => '0');
    signal write_addr : std_logic_vector(2 downto 0) := (others => '0');
    signal write_data : std_logic_vector(31 downto 0) := (others => '0');
    signal read_data1 : std_logic_vector(31 downto 0);
    signal read_data2 : std_logic_vector(31 downto 0);
    signal done       : boolean := false;
begin

    dut: register_file
        port map (
            clk        => clk,
            rst        => rst,
            reg_write  => reg_write,
            read_addr1 => read_addr1,
            read_addr2 => read_addr2,
            write_addr => write_addr,
            write_data => write_data,
            read_data1 => read_data1,
            read_data2 => read_data2
        );

    -- 50 MHz clock (20 ns period): starts low, rising_edge at 10, 30, ... falling_edge at 20, 40, ...
    clk_gen: process
    begin
        while not done loop
            clk <= '0'; wait for 10 ns;
            clk <= '1'; wait for 10 ns;
        end loop;
        wait;
    end process;

    stim: process
        variable expected_val : std_logic_vector(31 downto 0);
    begin
        -- Test 1: Reset clears R0-R7
        rst <= '0';
        reg_write <= '0';
        wait for 25 ns;
        for i in 0 to 7 loop
            read_addr1 <= std_logic_vector(to_unsigned(i, 3));
            wait for 1 ns;
            assert (read_data1 = x"00000000")
                report "[FAIL] Reset: R" & integer'image(i) & " not cleared"
                severity error;
        end loop;
        report "[PASS] Test 1: Reset clears R0-R7" severity note;

        rst <= '1';
        wait until rising_edge(clk);

        -- Test 2: Falling-edge write + same-cycle combinational read for all R0-R7
        for i in 0 to 7 loop
            expected_val := std_logic_vector(to_unsigned(16#10000000# + i * 17, 32));
            write_addr <= std_logic_vector(to_unsigned(i, 3));
            write_data <= expected_val;
            reg_write  <= '1';
            read_addr1 <= std_logic_vector(to_unsigned(i, 3));

            -- Wait for falling_edge(clk), then check combinational read in 2nd half of cycle
            wait until falling_edge(clk);
            wait for 2 ns;
            assert (read_data1 = expected_val)
                report "[FAIL] Same-cycle write/read on R" & integer'image(i)
                severity error;
            wait until rising_edge(clk);
        end loop;
        reg_write <= '0';
        report "[PASS] Test 2: Falling-edge write + same-cycle combinational read (R0-R7)" severity note;

        -- Test 3: reg_write = '0' prevents overwrite & dual-port read works
        write_addr <= "011"; -- R3
        write_data <= x"DEADBEEF";
        reg_write  <= '0';
        read_addr1 <= "000"; -- R0
        read_addr2 <= "011"; -- R3
        wait until falling_edge(clk);
        wait for 2 ns;
        assert (read_data1 = x"10000000")
            report "[FAIL] Dual-port read R0 mismatch"
            severity error;
        assert (read_data2 = std_logic_vector(to_unsigned(16#10000000# + 3 * 17, 32)))
            report "[FAIL] reg_write=0 overwrote R3"
            severity error;
        report "[PASS] Test 3: reg_write=0 protection & dual-port combinational read" severity note;

        -- Test 4: Async reset clears previously written registers
        rst <= '0';
        wait for 5 ns;
        read_addr1 <= "111"; -- R7
        read_addr2 <= "000"; -- R0
        wait for 1 ns;
        assert (read_data1 = x"00000000" and read_data2 = x"00000000")
            report "[FAIL] Async reset did not clear R0/R7"
            severity error;
        report "[PASS] Test 4: Async reset clears populated registers" severity note;

        done <= true;
        wait;
    end process;

end tb;
