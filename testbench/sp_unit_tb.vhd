library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sp_unit_tb is
end sp_unit_tb;

architecture tb of sp_unit_tb is
    component sp_unit is
        port(
            clk      : in  std_logic;
            rst      : in  std_logic;
            stack_op : in  std_logic;
            func0    : in  std_logic;
            sp_addr  : out std_logic_vector(11 downto 0);
            sp_out   : out std_logic_vector(11 downto 0)
        );
    end component;

    signal clk      : std_logic := '0';
    signal rst      : std_logic := '0';
    signal stack_op : std_logic := '0';
    signal func0    : std_logic := '0';
    signal sp_addr  : std_logic_vector(11 downto 0);
    signal sp_out   : std_logic_vector(11 downto 0);
    signal done     : boolean := false;
    signal fails    : integer := 0;
begin
    dut : sp_unit port map(clk => clk, rst => rst, stack_op => stack_op,
                           func0 => func0, sp_addr => sp_addr, sp_out => sp_out);

    clk_gen : process
    begin
        while not done loop
            clk <= '0'; wait for 10 ns;
            clk <= '1'; wait for 10 ns;
        end loop;
        wait;
    end process clk_gen;

    stim : process
        procedure expect(name : string; exp_sp, exp_addr : integer) is
        begin
            if to_integer(unsigned(sp_out)) = exp_sp and to_integer(unsigned(sp_addr)) = exp_addr then
                report "[PASS] " & name severity note;
            else
                fails <= fails + 1;
                report "[FAIL] " & name & " SP=" & integer'image(to_integer(unsigned(sp_out)))
                       & " addr=" & integer'image(to_integer(unsigned(sp_addr)))
                       & " expected SP=" & integer'image(exp_sp)
                       & " addr=" & integer'image(exp_addr) severity error;
            end if;
        end procedure;

        -- One MEM-stage operation: set inputs before the edge, check after it
        procedure step(so, f0 : std_logic) is
        begin
            stack_op <= so; func0 <= f0;
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;
    begin
        rst <= '0';
        wait for 25 ns;
        -- Reset value 4095, even with stack_op high
        stack_op <= '1'; func0 <= '1';
        wait for 5 ns;
        expect("reset SP = 4095", 4095, 4095);
        rst <= '1';
        stack_op <= '0'; func0 <= '0';
        wait until falling_edge(clk);
        wait for 1 ns;
        expect("hold after reset (no StackOp), pre-inc addr wraps to 0", 4095, 0);

        -- PUSH: post-decrement. Address = SP (old), SP <= SP-1
        func0 <= '1';
        wait for 1 ns;
        expect("PUSH address = SP before edge", 4095, 4095);
        step('1', '1');
        expect("after PUSH #1: SP=4094, addr=SP", 4094, 4094);
        step('1', '1');
        expect("after PUSH #2: SP=4093", 4093, 4093);

        -- No StackOp: SP holds regardless of FUNC[0]
        step('0', '1');
        expect("StackOp=0 holds (func0=1)", 4093, 4093);
        step('0', '0');
        expect("StackOp=0 holds (func0=0)", 4093, 4094);

        -- POP: pre-increment. Address = SP+1, SP <= SP+1
        func0 <= '0';
        wait for 1 ns;
        expect("POP address = SP+1 before edge", 4093, 4094);
        step('1', '0');
        expect("after POP #1: SP=4094, addr=4095", 4094, 4095);
        step('1', '0');
        expect("after POP #2: SP=4095, addr wraps to 0", 4095, 0);

        -- Wrap-around: PUSH down to 0 then below
        for i in 1 to 4095 loop
            step('1', '1');
        end loop;
        expect("after 4095 PUSHes: SP=0", 0, 0);
        step('1', '1');
        expect("PUSH wraps SP 0 -> 4095", 4095, 4095);
        step('1', '0');
        expect("POP wraps SP 4095 -> 0", 0, 1);

        -- Mid-run reset
        rst <= '0';
        wait for 3 ns;
        expect("async reset mid-run (func0=0 -> addr SP+1 wraps)", 4095, 0);
        rst <= '1';
        stack_op <= '0';
        wait until falling_edge(clk);

        report "sp_unit_tb finished with " & integer'image(fails) & " failures" severity note;
        assert fails = 0 report "SP UNIT TESTBENCH FAILED" severity failure;
        report "SP UNIT TESTBENCH PASSED" severity note;
        done <= true;
        wait;
    end process stim;
end tb;
