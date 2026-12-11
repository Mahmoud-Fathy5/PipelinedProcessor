library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Testbench for rst_fsm (Wait_M0 / Load_PC / RUN reset sequencer)
entity rst_fsm_tb is
end rst_fsm_tb;

architecture tb of rst_fsm_tb is
    component rst_fsm is
        port(
            clk     : in  std_logic;
            rst     : in  std_logic;
            rst_eff : out std_logic
        );
    end component;

    signal clk     : std_logic := '0';
    signal rst     : std_logic := '0';
    signal rst_eff : std_logic;
    signal done    : boolean := false;
    signal fails   : integer := 0;
    signal xfails  : integer := 0;
    signal started : boolean := false;

    -- Memory / PC emulation (synchronous M10K-style dataout register)
    type mem_t is array (0 to 3) of std_logic_vector(31 downto 0);
    constant MEM  : mem_t := (X"CAFE0001", X"11111111", X"22222222", X"33333333");
    signal dataout : std_logic_vector(31 downto 0) := X"DEADBEEF";
    signal pc      : std_logic_vector(31 downto 0) := X"00000000";
begin
    dut : rst_fsm port map(clk => clk, rst => rst, rst_eff => rst_eff);

    clk_gen : process
    begin
        while not done loop
            clk <= '0'; wait for 10 ns;
            clk <= '1'; wait for 10 ns;
        end loop;
        wait;
    end process clk_gen;

    -- rst_eff must never be U/X once the design has been reset
    xcheck : process(rst_eff)
    begin
        if started and is_x(rst_eff) then
            xfails <= xfails + 1;
            report "[FAIL] rst_eff is U/X after reset" severity error;
        end if;
    end process xcheck;

    -- Memory model: address 0 while rst_eff='1', else address 1 (any other)
    mem_pc : process(clk)
        variable addr : integer;
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then addr := 0; else addr := 1; end if;
            dataout <= MEM(addr);
            if rst_eff = '1' then
                pc <= dataout;
            else
                pc <= std_logic_vector(unsigned(pc) + 1);
            end if;
        end if;
    end process mem_pc;

    stim : process
        procedure expect(name : string; exp : std_logic) is
        begin
            if rst_eff = exp then
                report "[PASS] " & name severity note;
            else
                fails <= fails + 1;
                report "[FAIL] " & name & " rst_eff=" & std_logic'image(rst_eff)
                       & " expected " & std_logic'image(exp) severity error;
            end if;
        end procedure;

        procedure expect_pc(name : string) is
        begin
            if pc = MEM(0) then
                report "[PASS] " & name severity note;
            else
                fails <= fails + 1;
                report "[FAIL] " & name & " PC /= M[0]" severity error;
            end if;
        end procedure;

        -- rising edge, then 1 ns
        procedure tick is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

        -- Hold rst='1' released; check Load_PC / RUN tail after release.
        -- Call right after release (state Wait_M0, no edge since release).
        procedure tail(name : string) is
        begin
            expect(name & ": still 1 between release and edge1", '1');
            tick;
            expect(name & ": edge1 -> Load_PC, rst_eff=1", '1');
            tick;
            expect(name & ": edge2 -> RUN, rst_eff=0", '0');
        end procedure;

        -- Run a few cycles in RUN checking rst_eff stays 0
        procedure run_cycles(name : string; n : integer) is
        begin
            for i in 1 to n loop
                tick;
                if rst_eff /= '0' then
                    fails <= fails + 1;
                    report "[FAIL] " & name & ": rst_eff not 0 in RUN, cycle "
                           & integer'image(i) severity error;
                end if;
            end loop;
            report "[PASS] " & name & ": rst_eff=0 stable for "
                   & integer'image(n) & " cycles" severity note;
        end procedure;
    begin
        -- ---- Power-up: rst low from time 0 ----
        rst <= '0';
        wait for 1 ns;
        expect("power-up reset: rst_eff=1 immediately (async)", '1');
        tick; tick; tick;
        expect("rst held low for 3 edges: rst_eff=1", '1');
        started <= true;
        -- release just after an edge
        rst <= '1';
        wait for 0 ns;
        tail("initial release");
        run_cycles("RUN after initial release", 20);

        -- ---- Sub-cycle pulse (3 ns, no clock edge inside it) ----
        -- we are at edge+1 ns; clk edges at +19, +39...
        wait for 4 ns;                 -- edge+5 ns
        rst <= '0';
        wait for 1 ns;
        expect("sub-cycle pulse: rst_eff=1 immediately (no edge yet)", '1');
        wait for 2 ns;                 -- 3 ns pulse width total
        rst <= '1';
        wait for 1 ns;
        tail("sub-cycle pulse");
        expect_pc("sub-cycle pulse: PC == M[0] when RUN begins");
        run_cycles("RUN after sub-cycle pulse", 10);

        -- ---- Sub-cycle pulse placed right before an edge (edge at +19) ----
        wait for 10 ns;                -- edge+11
        rst <= '0';
        wait for 4 ns;                 -- edge+15
        rst <= '1';                    -- 4 ns pulse, ends 4 ns before edge
        wait for 1 ns;
        expect("late sub-cycle pulse: rst_eff=1 after release", '1');
        wait until rising_edge(clk); wait for 1 ns;
        expect("late sub-cycle pulse: edge1 -> Load_PC", '1');
        tick;
        expect("late sub-cycle pulse: edge2 -> RUN", '0');
        expect_pc("late sub-cycle pulse: PC == M[0]");
        run_cycles("RUN after late sub-cycle pulse", 5);

        -- ---- 1-cycle pulse (low across exactly one rising edge) ----
        rst <= '0';
        wait for 1 ns;
        expect("1-cycle pulse: rst_eff=1 immediately", '1');
        tick;
        expect("1-cycle pulse: still 1 after edge during reset", '1');
        rst <= '1';
        wait for 0 ns;
        tail("1-cycle pulse");
        expect_pc("1-cycle pulse: PC == M[0] when RUN begins");
        run_cycles("RUN after 1-cycle pulse", 10);

        -- ---- Multi-cycle pulse (7 cycles) ----
        rst <= '0';
        wait for 1 ns;
        for i in 1 to 7 loop
            expect("multi-cycle pulse: rst_eff=1 during reset (cycle "
                   & integer'image(i) & ")", '1');
            tick;
        end loop;
        rst <= '1';
        wait for 0 ns;
        tail("multi-cycle pulse");
        expect_pc("multi-cycle pulse: PC == M[0] when RUN begins");
        run_cycles("RUN after multi-cycle pulse", 25);

        -- ---- Re-assert during Load_PC (sub-cycle pulse) ----
        rst <= '0'; wait for 1 ns;
        tick;
        rst <= '1'; wait for 0 ns;           -- Wait_M0, no edge yet
        tick;
        expect("re-assert in Load_PC: in Load_PC rst_eff=1", '1');
        wait for 3 ns;
        rst <= '0'; wait for 1 ns;
        expect("re-assert in Load_PC: rst_eff=1 during pulse", '1');
        wait for 1 ns;
        rst <= '1'; wait for 0 ns;           -- back to Wait_M0
        wait for 1 ns;
        expect("re-assert in Load_PC: still 1 after release", '1');
        tick;
        expect("re-assert in Load_PC: restart tail edge1 -> Load_PC (1)", '1');
        tick;
        expect("re-assert in Load_PC: restart tail edge2 -> RUN (0)", '0');
        expect_pc("re-assert in Load_PC: PC == M[0]");
        run_cycles("RUN after re-assert in Load_PC", 5);

        -- ---- Re-assert during Load_PC, held across an edge ----
        rst <= '0'; wait for 1 ns;
        tick;
        rst <= '1'; wait for 0 ns;
        tick;                                -- Load_PC
        expect("re-assert in Load_PC (held): in Load_PC", '1');
        rst <= '0'; wait for 1 ns;
        tick;                                -- edge while low
        expect("re-assert in Load_PC (held): 1 during reset", '1');
        rst <= '1'; wait for 0 ns;
        tail("re-assert in Load_PC (held)");
        run_cycles("RUN after held re-assert", 5);

        -- ---- Re-assert in RUN ----
        run_cycles("pre-RUN re-assert", 6);
        rst <= '0'; wait for 1 ns;
        expect("re-assert in RUN: rst_eff=1 immediately", '1');
        wait for 3 ns;
        rst <= '1'; wait for 0 ns;
        tail("re-assert in RUN (sub-cycle)");
        expect_pc("re-assert in RUN: PC == M[0]");
        run_cycles("RUN after re-assert in RUN", 30);

        -- Re-assert in RUN, multi-cycle
        rst <= '0'; wait for 1 ns;
        expect("re-assert in RUN (multi): rst_eff=1", '1');
        tick; tick; tick;
        rst <= '1'; wait for 0 ns;
        tail("re-assert in RUN (multi)");
        expect_pc("re-assert in RUN (multi): PC == M[0]");
        run_cycles("final RUN", 20);

        wait for 1 ns;
        if fails + xfails = 0 then
            report "ALL TESTS PASSED" severity note;
        else
            report integer'image(fails + xfails) & " TEST(S) FAILED" severity error;
        end if;
        done <= true;
        wait;
    end process stim;
end tb;
