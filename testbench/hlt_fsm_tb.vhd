library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Testbench for hlt_fsm (halt latch with combinational same-cycle freeze)
entity hlt_fsm_tb is
end hlt_fsm_tb;

architecture tb of hlt_fsm_tb is
    component hlt_fsm is
        port(
            clk              : in  std_logic;
            rst_eff          : in  std_logic;
            is_hlt           : in  std_logic;
            conditional_jump : in  std_logic;
            mem_wb_ret       : in  std_logic;
            hlt_en           : out std_logic;
            hlt_pc_en        : out std_logic;
            halted           : out std_logic
        );
    end component;

    signal clk              : std_logic := '0';
    signal rst_eff          : std_logic := '1';
    signal is_hlt           : std_logic := '0';
    signal conditional_jump : std_logic := '0';
    signal mem_wb_ret       : std_logic := '0';
    signal hlt_en           : std_logic;
    signal hlt_pc_en        : std_logic;
    signal halted           : std_logic;
    signal done             : boolean := false;
    signal fails            : integer := 0;
begin
    dut : hlt_fsm port map(clk => clk, rst_eff => rst_eff, is_hlt => is_hlt,
                           conditional_jump => conditional_jump, mem_wb_ret => mem_wb_ret,
                           hlt_en => hlt_en, hlt_pc_en => hlt_pc_en, halted => halted);

    clk_gen : process
    begin
        while not done loop
            clk <= '0'; wait for 10 ns;
            clk <= '1'; wait for 10 ns;
        end loop;
        wait;
    end process clk_gen;

    stim : process
        -- Drive inputs (call just after an edge), wait 1 ns for comb outputs
        procedure drive(r, h, cj, rt : std_logic) is
        begin
            rst_eff <= r; is_hlt <= h; conditional_jump <= cj; mem_wb_ret <= rt;
            wait for 1 ns;
        end procedure;

        procedure tick is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

        -- exp_halted '1' => hlt_en=0, hlt_pc_en=0, halted=1 ; '0' => 1,1,0
        procedure expect(name : string; exp_halted : std_logic) is
            variable e : std_logic;
        begin
            e := not exp_halted;
            if hlt_en = e and hlt_pc_en = e and halted = exp_halted then
                report "[PASS] " & name severity note;
            else
                fails <= fails + 1;
                report "[FAIL] " & name & " hlt_en=" & std_logic'image(hlt_en)
                       & " hlt_pc_en=" & std_logic'image(hlt_pc_en)
                       & " halted=" & std_logic'image(halted)
                       & " expected halted=" & std_logic'image(exp_halted) severity error;
            end if;
        end procedure;
    begin
        -- Reset
        drive('1', '0', '0', '0');
        expect("reset: outputs run", '0');
        tick; tick;
        drive('0', '0', '0', '0');
        expect("RUNNING after reset", '0');
        tick; tick;
        expect("RUNNING stays", '0');

        -- Plain HLT: same-cycle combinational freeze
        drive('0', '1', '0', '0');
        expect("is_hlt alone: same-cycle freeze (comb)", '1');
        tick;
        expect("is_hlt still high after edge: frozen", '1');
        drive('0', '0', '0', '0');
        expect("is_hlt dropped: remains frozen (latched)", '1');
        tick; tick; tick;
        expect("frozen for several cycles", '1');
        drive('0', '0', '1', '0');
        expect("halted persists with conditional_jump=1", '1');
        tick;
        drive('0', '0', '0', '1');
        expect("halted persists with mem_wb_ret=1", '1');
        tick;
        drive('0', '0', '1', '1');
        expect("halted persists with both", '1');
        tick; tick;
        drive('0', '1', '1', '1');
        expect("halted persists with is_hlt+cj+ret", '1');
        tick;
        drive('0', '0', '0', '0');
        expect("still halted", '1');

        -- Release only through rst_eff: combinational mask
        drive('1', '0', '0', '0');
        expect("rst_eff=1 masks halt immediately (comb)", '0');
        tick;
        expect("rst_eff still 1 after edge: run", '0');
        drive('0', '0', '0', '0');
        expect("rst_eff dropped: stays released (state cleared)", '0');
        tick; tick;
        expect("stays released", '0');

        -- is_hlt while rst_eff=1 does not latch
        drive('1', '1', '0', '0');
        expect("is_hlt during rst_eff: run", '0');
        tick;
        drive('0', '0', '0', '0');
        expect("is_hlt during rst_eff not latched", '0');
        tick;
        expect("is_hlt during rst_eff not latched (next cycle)", '0');

        -- Speculative HLT with conditional_jump
        drive('0', '1', '1', '0');
        expect("HLT with conditional_jump=1: no halt (comb)", '0');
        tick;
        drive('0', '0', '0', '0');
        expect("HLT with cj=1: not latched after edge", '0');
        tick;
        expect("HLT with cj=1: still running", '0');

        -- Speculative HLT during RET in MEM/WB
        drive('0', '1', '0', '1');
        expect("HLT with mem_wb_ret=1: no halt (comb)", '0');
        tick;
        drive('0', '0', '0', '0');
        expect("HLT with ret=1: not latched after edge", '0');
        tick;

        -- Both
        drive('0', '1', '1', '1');
        expect("HLT with cj=1 and ret=1: no halt (comb)", '0');
        tick;
        drive('0', '0', '0', '0');
        expect("HLT with cj+ret: not latched", '0');
        tick;

        -- HLT the cycle after a flush halts normally
        drive('0', '1', '1', '0');       -- wrong-path HLT during flush
        expect("flush cycle HLT ignored", '0');
        tick;
        drive('0', '1', '0', '0');       -- genuine HLT next cycle
        expect("HLT cycle after flush halts", '1');
        tick;
        drive('0', '0', '0', '0');
        expect("halted after post-flush HLT", '1');
        tick; tick;
        expect("halted persists", '1');

        -- Release again, then check HLT in other order (ret then plain)
        drive('1', '0', '0', '0');
        tick;
        drive('0', '0', '0', '0');
        expect("released again", '0');
        drive('0', '1', '0', '1');
        expect("HLT+ret ignored", '0');
        tick;
        drive('0', '1', '0', '0');
        expect("HLT next cycle halts", '1');
        tick;
        drive('0', '0', '0', '0');
        expect("latched", '1');

        -- Short rst_eff pulse (one cycle) releases
        drive('1', '0', '0', '0');
        expect("single-cycle rst_eff: comb release", '0');
        tick;
        drive('0', '0', '0', '0');
        expect("single-cycle rst_eff: stays released", '0');
        tick; tick;
        expect("running", '0');

        wait for 1 ns;
        if fails = 0 then
            report "ALL TESTS PASSED" severity note;
        else
            report integer'image(fails) & " TEST(S) FAILED" severity error;
        end if;
        done <= true;
        wait;
    end process stim;
end tb;
