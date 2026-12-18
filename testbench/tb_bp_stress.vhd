library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_bp_stress is
end entity tb_bp_stress;

architecture tb of tb_bp_stress is
    component processor is
        generic(
            INIT_FILE : string := "";
            ENABLE_DYNAMIC_BP : boolean := true;
            FSM_MODE : integer := 1;
            BP_INDEX_BITS : positive := 5;
            BP_INIT_STATE : std_logic_vector(1 downto 0) := "01"
        );
        port(clk : in std_logic; rst : in std_logic; intr : in std_logic;
             in_port : in std_logic_vector(31 downto 0); out_port : out std_logic_vector(31 downto 0));
    end component;
    constant CLK_PERIOD : time := 20 ns;
    signal clk : std_logic := '0';
    signal rst : std_logic := '0';
    signal done : boolean := false;
    signal out_static, out_dynamic : std_logic_vector(31 downto 0);
begin
    clk_gen : process
    begin
        while not done loop
            clk <= not clk;
            wait for CLK_PERIOD / 2;
        end loop;
        wait;
    end process clk_gen;

    static_cpu : processor generic map(INIT_FILE => "mem/bp_stress.mem", ENABLE_DYNAMIC_BP => false)
        port map(clk => clk, rst => rst, intr => '0', in_port => (others => '0'), out_port => out_static);
    dynamic_cpu : processor generic map(INIT_FILE => "mem/bp_stress.mem", ENABLE_DYNAMIC_BP => true)
        port map(clk => clk, rst => rst, intr => '0', in_port => (others => '0'), out_port => out_dynamic);

    monitor_blk : block
        alias static_halted : std_logic is << signal .tb_bp_stress.static_cpu.hlt_halted : std_logic >>;
        alias dynamic_halted : std_logic is << signal .tb_bp_stress.dynamic_cpu.hlt_halted : std_logic >>;
    begin
        stim : process
            variable static_cycles : integer := 0;
            variable dynamic_cycles : integer := 0;
            variable elapsed : integer := 0;
        begin
            wait for 50 ns;
            rst <= '1';
            while (static_halted = '0' or dynamic_halted = '0') and elapsed < 250 loop
                wait until rising_edge(clk);
                wait for 1 ns;
                elapsed := elapsed + 1;
                if static_halted = '0' then static_cycles := static_cycles + 1; end if;
                if dynamic_halted = '0' then dynamic_cycles := dynamic_cycles + 1; end if;
            end loop;
            assert static_halted = '1' and dynamic_halted = '1'
                report "stress program failed to halt" severity failure;
            for drain in 1 to 5 loop
                wait until rising_edge(clk);
            end loop;
            assert out_static = x"0000000C" and out_dynamic = x"0000000C"
                report "stress program produced incorrect output" severity failure;
            assert dynamic_cycles < static_cycles
                report "dynamic predictor did not reduce counted-loop cycles" severity failure;
            report "[PASS] predictor stress cycles static=" & integer'image(static_cycles) &
                   " dynamic=" & integer'image(dynamic_cycles) severity note;
            done <= true;
            wait;
        end process stim;
    end block monitor_blk;
end architecture tb;
