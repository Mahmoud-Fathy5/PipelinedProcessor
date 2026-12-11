library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

-- ADVERSARIAL (Judge) testbenches for hlt_fsm, int_unit and rst_fsm.
-- Random cycle-accurate reference-model co-simulation + clock-edge-coincident reset releases.
-- Entities: adv_hlt_tb, adv_int_tb, adv_rst_tb (each prints ALL TESTS PASSED or FAIL lines).

------------------------------------------------------------------------------
entity adv_hlt_tb is end adv_hlt_tb;
architecture tb of adv_hlt_tb is
    signal clk : std_logic := '0';
    signal rst_eff, is_hlt, cj, ret : std_logic := '0';
    signal hlt_en, hlt_pc_en, halted : std_logic;
    signal done : boolean := false;
begin
    dut : entity work.hlt_fsm port map(clk, rst_eff, is_hlt, cj, ret, hlt_en, hlt_pc_en, halted);
    clk <= not clk after 10 ns when not done else clk;
    stim : process
        variable s1, s2 : positive := 7;
        variable r : real;
        variable q, trig, act : std_logic := '0';
        variable fails : integer := 0;
        variable known : boolean := false;
        procedure rnd(variable b : out std_logic; p : real) is
        begin
            uniform(s1, s2, r);
            if r < p then b := '1'; else b := '0'; end if;
        end procedure;
        variable a, b2, c, d : std_logic;
    begin
        rst_eff <= '1'; wait until rising_edge(clk); wait for 1 ns;
        q := '0';
        for i in 1 to 40000 loop
            rnd(a, 0.04); rnd(b2, 0.5); rnd(c, 0.15); rnd(d, 0.15);
            if i < 3 then a := '1'; end if;
            rst_eff <= a; is_hlt <= b2; cj <= c; ret <= d;
            wait for 2 ns;
            trig := b2 and (not c) and (not d);
            act  := (q or trig) and (not a);
            if hlt_en /= (not act) or hlt_pc_en /= (not act) or halted /= act then
                fails := fails + 1;
                report "[FAIL] hlt mismatch iter " & integer'image(i) severity error;
            end if;
            wait until rising_edge(clk);
            if a = '1' then q := '0'; elsif trig = '1' then q := '1'; end if;
            wait for 1 ns;
        end loop;
        if fails = 0 then report "ALL TESTS PASSED (adv_hlt)" severity note; end if;
        done <= true; wait;
    end process;
end tb;

------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
entity adv_int_tb is end adv_int_tb;
architecture tb of adv_int_tb is
    signal clk : std_logic := '0';
    signal rst_eff, hw_int, hwint_exist, ex2_mem_hwint, f2_invalid, imm32_valid, halted : std_logic := '0';
    signal f2_inst, ifid_inst : std_logic_vector(2 downto 0) := "000";
    signal inject_hwint, is_int : std_logic;
    signal int_index : std_logic_vector(1 downto 0);
    signal done : boolean := false;
begin
    dut : entity work.int_unit port map(clk, rst_eff, hw_int, f2_inst, ifid_inst, hwint_exist,
          ex2_mem_hwint, f2_invalid, imm32_valid, halted, inject_hwint, is_int, int_index);
    clk <= not clk after 10 ns when not done else clk;
    stim : process
        variable s1, s2 : positive := 11;
        variable r : real;
        variable pend : std_logic := '0';
        variable fails : integer := 0;
        variable v : std_logic_vector(10 downto 0);
        variable retry, sidx, shw, e_inj, e_is : std_logic;
        variable e_idx : std_logic_vector(1 downto 0);
        variable x : integer;
    begin
        rst_eff <= '1'; wait until rising_edge(clk); wait for 1 ns; pend := '0';
        for i in 1 to 40000 loop
            for k in 0 to 10 loop
                uniform(s1, s2, r);
                if r < 0.4 then v(k) := '1'; else v(k) := '0'; end if;
            end loop;
            uniform(s1, s2, r); if r < 0.9 then v(0) := '0'; end if;   -- rst rare
            uniform(s1, s2, r); if r < 0.9 then v(1) := '0'; end if;   -- hw_int rare
            if i < 3 then v(0) := '1'; end if;
            rst_eff <= v(0); hw_int <= v(1); hwint_exist <= v(2); ex2_mem_hwint <= v(3);
            f2_invalid <= v(4); imm32_valid <= v(5); halted <= v(6);
            f2_inst <= v(9 downto 7); ifid_inst <= (v(10) & v(6) & v(5));
            wait for 2 ns;
            e_inj := pend and (not v(2)) and (not v(4)) and (not v(5)) and (not v(6));
            retry := v(5) and v(4);   -- ifid_inst(0) = v(5)
            e_is := v(7) or retry;
            if retry = '1' then sidx := v(10); shw := v(6); else sidx := v(9); shw := v(8); end if;
            e_idx := (not shw) & (shw or sidx);
            if inject_hwint /= e_inj or is_int /= e_is or int_index /= e_idx then
                fails := fails + 1;
                report "[FAIL] int mismatch iter " & integer'image(i) severity error;
            end if;
            wait until rising_edge(clk);
            if v(0) = '1' then pend := '0';
            elsif v(1) = '1' then pend := '1';
            elsif v(3) = '1' then pend := '0'; end if;
            wait for 1 ns;
        end loop;
        if fails = 0 then report "ALL TESTS PASSED (adv_int)" severity note; end if;
        done <= true; wait;
    end process;
end tb;

------------------------------------------------------------------------------
-- rst_fsm: releases coincident with the clock edge, bouncing reset, U/X at power-up,
-- glitch counting on rst_eff, and a behavioural M10K/PC model that must capture M[0].
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
entity adv_rst_tb is end adv_rst_tb;
architecture tb of adv_rst_tb is
    signal clk : std_logic := '0';
    signal rst : std_logic := 'U';
    signal rst_eff : std_logic;
    signal done : boolean := false;
    signal dataout, pc : std_logic_vector(31 downto 0) := (others => '0');
    signal fails : integer := 0;
    signal events_run : integer := 0;
    signal in_run_window : boolean := false;
begin
    dut : entity work.rst_fsm port map(clk, rst, rst_eff);
    clk <= not clk after 10 ns when not done else clk;

    -- M10K emulation: address 0 whenever rst_eff='1' else 1; PC loads dataout while rst_eff='1'
    mem : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then dataout <= X"CAFE0000"; pc <= dataout;
            else dataout <= X"00000001"; pc <= std_logic_vector(unsigned(pc) + 1); end if;
        end if;
    end process;

    glitch : process(rst_eff)
    begin
        if in_run_window then events_run <= events_run + 1; end if;
    end process;

    stim : process
        procedure chk_pc(name : string; need_cycles : integer) is
        begin
            -- rst_eff must fall, and PC must equal M[0] at the first RUN cycle
            for i in 1 to 6 loop
                wait until rising_edge(clk); wait for 1 ns;
                if rst_eff = '0' then
                    -- first RUN cycle: pc latched M[0] at the preceding edge (Load_PC)
                    if pc /= X"CAFE0000" then
                        fails <= fails + 1;
                        report "[FAIL] " & name & ": PC /= M[0] at RUN start" severity error;
                    end if;
                    if i > need_cycles then
                        fails <= fails + 1;
                        report "[FAIL] " & name & ": rst_eff stayed high too long (" & integer'image(i) & ")" severity error;
                    end if;
                    if i < 2 then
                        fails <= fails + 1;
                        report "[FAIL] " & name & ": rst_eff low after only " & integer'image(i) & " edge(s)" severity error;
                    end if;
                    return;
                end if;
            end loop;
            fails <= fails + 1;
            report "[FAIL] " & name & ": rst_eff never fell" severity error;
        end procedure;
    begin
        -- power-up with rst = 'U' for 3 cycles: FSM must not stay X forever once rst=0
        wait for 35 ns;
        rst <= '0'; wait for 1 ns;
        if rst_eff /= '1' then fails <= fails + 1; report "[FAIL] rst_eff /= 1 after first assert" severity error; end if;
        wait for 30 ns;
        -- release exactly on a rising edge (same delta as the edge: scheduled at the edge time)
        wait until rising_edge(clk);
        rst <= '1';                      -- 0-delay after edge: edge sees rst='0' (async hold)
        chk_pc("release 1 delta after edge", 3);
        for i in 1 to 4 loop wait until rising_edge(clk); end loop;

        -- release 1 delta BEFORE the edge: wait until falling edge then 10ns-0.. use fall + 10 ns - 0 delta
        rst <= '0'; wait for 3 ns;
        wait until falling_edge(clk); wait for 10 ns - 1 ps;   -- 1 ps before rising edge
        rst <= '1';
        chk_pc("release 1 ps before edge", 3);
        for i in 1 to 4 loop wait until rising_edge(clk); end loop;

        -- bouncing reset: 5 ns low / 2 ns high / 4 ns low / release; final release defines tail
        wait for 2 ns;
        rst <= '0'; wait for 5 ns; rst <= '1'; wait for 2 ns; rst <= '0'; wait for 4 ns; rst <= '1';
        chk_pc("bounce", 4);

        -- RUN stability: no glitches on rst_eff while running
        for i in 1 to 4 loop wait until rising_edge(clk); end loop;
        in_run_window <= true;
        for i in 1 to 200 loop wait until rising_edge(clk); end loop;
        in_run_window <= false; wait for 1 ns;
        if events_run /= 0 then fails <= fails + 1; report "[FAIL] rst_eff toggled in RUN" severity error; end if;

        -- reset assert exactly at the edge while in RUN: rst_eff must be 1 right after (async)
        wait until rising_edge(clk);
        rst <= '0'; wait for 0 ns; wait for 1 ps;
        if rst_eff /= '1' then fails <= fails + 1; report "[FAIL] async assert at edge" severity error; end if;
        rst <= '1';
        chk_pc("assert+release at edge", 3);

        -- rst goes 'X' then back to 1: FSM must recover to RUN (when others / X handling)
        for i in 1 to 4 loop wait until rising_edge(clk); end loop;
        rst <= 'X'; wait for 25 ns; rst <= '1';
        for i in 1 to 4 loop wait until rising_edge(clk); end loop; wait for 1 ns;
        if rst_eff /= '0' and rst_eff /= '1' then
            fails <= fails + 1; report "[FAIL] rst_eff is X after rst glitched to X and back" severity warning;
        end if;
        if fails = 0 then report "ALL TESTS PASSED (adv_rst)" severity note; end if;
        done <= true; wait;
    end process;
end tb;
