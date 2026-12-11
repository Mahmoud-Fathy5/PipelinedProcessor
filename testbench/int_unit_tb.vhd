library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Testbench for int_unit (hardware-interrupt pending FF, injection gating, INT decode)
entity int_unit_tb is
end int_unit_tb;

architecture tb of int_unit_tb is
    component int_unit is
        port(
            clk           : in  std_logic;
            rst_eff       : in  std_logic;
            hw_int        : in  std_logic;
            f2_inst       : in  std_logic_vector(2 downto 0);
            ifid_inst     : in  std_logic_vector(2 downto 0);
            hwint_exist   : in  std_logic;
            ex2_mem_hwint : in  std_logic;
            f2_invalid    : in  std_logic;
            imm32_valid   : in  std_logic;
            halted        : in  std_logic;
            inject_hwint  : out std_logic;
            is_int        : out std_logic;
            int_index     : out std_logic_vector(1 downto 0)
        );
    end component;

    signal clk           : std_logic := '0';
    signal rst_eff       : std_logic := '1';
    signal hw_int        : std_logic := '0';
    signal f2_inst       : std_logic_vector(2 downto 0) := "000";
    signal ifid_inst     : std_logic_vector(2 downto 0) := "000";
    signal hwint_exist   : std_logic := '0';
    signal ex2_mem_hwint : std_logic := '0';
    signal f2_invalid    : std_logic := '0';
    signal imm32_valid   : std_logic := '0';
    signal halted        : std_logic := '0';
    signal inject_hwint  : std_logic;
    signal is_int        : std_logic;
    signal int_index     : std_logic_vector(1 downto 0);
    signal done          : boolean := false;
    signal fails         : integer := 0;
begin
    dut : int_unit port map(clk => clk, rst_eff => rst_eff, hw_int => hw_int,
                            f2_inst => f2_inst, ifid_inst => ifid_inst,
                            hwint_exist => hwint_exist, ex2_mem_hwint => ex2_mem_hwint,
                            f2_invalid => f2_invalid, imm32_valid => imm32_valid,
                            halted => halted, inject_hwint => inject_hwint,
                            is_int => is_int, int_index => int_index);

    clk_gen : process
    begin
        while not done loop
            clk <= '0'; wait for 10 ns;
            clk <= '1'; wait for 10 ns;
        end loop;
        wait;
    end process clk_gen;

    stim : process
        procedure tick is
        begin
            wait until rising_edge(clk);
            wait for 1 ns;
        end procedure;

        procedure expect_inj(name : string; exp : std_logic) is
        begin
            if inject_hwint = exp then
                report "[PASS] " & name severity note;
            else
                fails <= fails + 1;
                report "[FAIL] " & name & " inject_hwint=" & std_logic'image(inject_hwint)
                       & " expected " & std_logic'image(exp) severity error;
            end if;
        end procedure;

        procedure expect_int(name : string; e_is : std_logic; e_idx : std_logic_vector(1 downto 0)) is
        begin
            if is_int = e_is and int_index = e_idx then
                report "[PASS] " & name severity note;
            else
                fails <= fails + 1;
                report "[FAIL] " & name & " is_int=" & std_logic'image(is_int)
                       & " int_index=" & std_logic'image(int_index(1)) & std_logic'image(int_index(0))
                       & " expected is_int=" & std_logic'image(e_is)
                       & " idx=" & std_logic'image(e_idx(1)) & std_logic'image(e_idx(0))
                       severity error;
            end if;
        end procedure;

        -- reference model for decode
        procedure ref_dec(f2, ifid : std_logic_vector(2 downto 0); inv : std_logic;
                          variable r_is : out std_logic; variable r_idx : out std_logic_vector(1 downto 0)) is
            variable retry, sidx, shw : std_logic;
        begin
            retry := ifid(0) and inv;
            r_is := f2(0) or retry;
            if retry = '1' then
                sidx := ifid(2); shw := ifid(1);
            else
                sidx := f2(2); shw := f2(1);
            end if;
            r_idx(1) := not shw;
            r_idx(0) := shw or sidx;
        end procedure;

        variable r_is  : std_logic;
        variable r_idx : std_logic_vector(1 downto 0);
        variable cnt   : integer;
        variable gate  : std_logic_vector(3 downto 0);
        variable e     : std_logic;
    begin
        -- ===== Reset / pending FF =====
        rst_eff <= '1';
        tick; tick;
        expect_inj("after reset: no pending -> inject=0", '0');
        rst_eff <= '0';
        tick; tick;
        expect_inj("no pending: inject stays 0", '0');

        -- 1-clk hw_int pulse
        hw_int <= '1';
        tick;
        hw_int <= '0';
        wait for 1 ns;
        expect_inj("hw_int pulse sets pending -> inject=1", '1');
        tick; tick; tick;
        expect_inj("pending held across cycles", '1');

        -- cleared by ex2_mem_hwint
        ex2_mem_hwint <= '1';
        wait for 1 ns;
        expect_inj("ex2_mem_hwint high: pending still 1 until edge", '1');
        tick;
        ex2_mem_hwint <= '0';
        wait for 1 ns;
        expect_inj("ex2_mem_hwint clears pending", '0');
        tick; tick;
        expect_inj("stays cleared", '0');

        -- ex2_mem_hwint without pending: no effect
        ex2_mem_hwint <= '1'; tick; ex2_mem_hwint <= '0';
        wait for 1 ns;
        expect_inj("ex2_mem_hwint with no pending: stays 0", '0');

        -- cleared by rst_eff
        hw_int <= '1'; tick; hw_int <= '0';
        wait for 1 ns;
        expect_inj("pending set again", '1');
        rst_eff <= '1';
        tick;
        rst_eff <= '0';
        wait for 1 ns;
        expect_inj("rst_eff clears pending", '0');
        tick;
        expect_inj("rst_eff cleared: stays 0", '0');

        -- set wins over clear when coincident
        hw_int <= '1'; ex2_mem_hwint <= '1'; tick;
        hw_int <= '0'; ex2_mem_hwint <= '0';
        wait for 1 ns;
        expect_inj("hw_int & ex2_mem_hwint coincide: set wins", '1');
        -- same with pending already set
        hw_int <= '1'; ex2_mem_hwint <= '1'; tick;
        hw_int <= '0'; ex2_mem_hwint <= '0';
        wait for 1 ns;
        expect_inj("coincide while pending: stays 1", '1');
        ex2_mem_hwint <= '1'; tick; ex2_mem_hwint <= '0';
        wait for 1 ns;
        expect_inj("clear for next tests", '0');

        -- rst_eff beats set
        rst_eff <= '1'; hw_int <= '1'; tick;
        rst_eff <= '0'; hw_int <= '0';
        wait for 1 ns;
        expect_inj("rst_eff beats hw_int set", '0');
        -- rst_eff beats set and clear together
        rst_eff <= '1'; hw_int <= '1'; ex2_mem_hwint <= '1'; tick;
        rst_eff <= '0'; hw_int <= '0'; ex2_mem_hwint <= '0';
        wait for 1 ns;
        expect_inj("rst_eff beats set+clear", '0');

        -- ===== Injection gating =====
        -- individual gates
        hw_int <= '1'; tick; hw_int <= '0';
        wait for 1 ns;
        expect_inj("gating: pending=1, all gates 0 -> inject=1", '1');

        hwint_exist <= '1'; wait for 1 ns;
        expect_inj("hwint_exist blocks injection", '0');
        tick; tick;
        hwint_exist <= '0'; wait for 1 ns;
        expect_inj("hwint_exist cleared: injection resumes (pending retained)", '1');

        f2_invalid <= '1'; wait for 1 ns;
        expect_inj("f2_invalid blocks injection", '0');
        tick; tick;
        f2_invalid <= '0'; wait for 1 ns;
        expect_inj("f2_invalid cleared: injection resumes", '1');

        imm32_valid <= '1'; wait for 1 ns;
        expect_inj("imm32_valid blocks injection", '0');
        tick; tick;
        imm32_valid <= '0'; wait for 1 ns;
        expect_inj("imm32_valid cleared: injection resumes", '1');

        halted <= '1'; wait for 1 ns;
        expect_inj("halted blocks injection", '0');
        tick; tick;
        halted <= '0'; wait for 1 ns;
        expect_inj("halted cleared: injection resumes", '1');

        -- full truth table of gates with pending=1 (pending is held by no clear)
        for g in 0 to 15 loop
            gate := std_logic_vector(to_unsigned(g, 4));
            hwint_exist <= gate(0); f2_invalid <= gate(1);
            imm32_valid <= gate(2); halted <= gate(3);
            wait for 1 ns;
            if g = 0 then e := '1'; else e := '0'; end if;
            expect_inj("gate truth table (pending=1) gates=" & integer'image(g), e);
        end loop;
        hwint_exist <= '0'; f2_invalid <= '0'; imm32_valid <= '0'; halted <= '0';
        wait for 1 ns;
        expect_inj("gates released: still pending", '1');

        -- clear then truth table with pending=0
        ex2_mem_hwint <= '1'; tick; ex2_mem_hwint <= '0';
        for g in 0 to 15 loop
            gate := std_logic_vector(to_unsigned(g, 4));
            hwint_exist <= gate(0); f2_invalid <= gate(1);
            imm32_valid <= gate(2); halted <= gate(3);
            wait for 1 ns;
            expect_inj("gate truth table (pending=0) gates=" & integer'image(g), '0');
        end loop;
        hwint_exist <= '0'; f2_invalid <= '0'; imm32_valid <= '0'; halted <= '0';

        -- pending set while gated: retained and injected after gate clears
        halted <= '1';
        hw_int <= '1'; tick; hw_int <= '0';
        wait for 1 ns;
        expect_inj("pending set while halted: blocked", '0');
        tick; tick; tick;
        halted <= '0'; wait for 1 ns;
        expect_inj("auto-retry after halted clears", '1');
        ex2_mem_hwint <= '1'; tick; ex2_mem_hwint <= '0';
        wait for 1 ns;
        expect_inj("consumed", '0');

        -- ===== is_int / int_index directed =====
        f2_inst <= "011"; ifid_inst <= "000"; f2_invalid <= '0'; wait for 1 ns;
        expect_int("f2 HWINT 011 -> idx 01", '1', "01");
        f2_inst <= "001"; wait for 1 ns;
        expect_int("f2 INT0 001 -> idx 10", '1', "10");
        f2_inst <= "101"; wait for 1 ns;
        expect_int("f2 INT1 101 -> idx 11", '1', "11");
        f2_inst <= "000"; wait for 1 ns;
        expect_int("f2 non-INT 000 -> is_int 0", '0', "10");  -- idx = reference decode
        f2_inst <= "110"; wait for 1 ns;
        expect_int("f2 non-INT 110 -> is_int 0", '0', "01");

        -- MemoryOP retry: ifid_inst(0)='1', f2_invalid='1', f2_inst differs
        f2_invalid <= '1';
        f2_inst <= "100"; ifid_inst <= "011"; wait for 1 ns;
        expect_int("retry: ifid HWINT beats f2 (non-INT)", '1', "01");
        f2_inst <= "111"; ifid_inst <= "001"; wait for 1 ns;
        expect_int("retry: ifid INT0 beats f2 INT1/HW", '1', "10");
        f2_inst <= "010"; ifid_inst <= "101"; wait for 1 ns;
        expect_int("retry: ifid INT1 beats f2", '1', "11");
        f2_inst <= "001"; ifid_inst <= "011"; wait for 1 ns;
        expect_int("retry: ifid HWINT beats f2 INT0", '1', "01");
        -- f2_invalid=0: f2 wins
        f2_invalid <= '0';
        f2_inst <= "000"; ifid_inst <= "011"; wait for 1 ns;
        expect_int("f2_invalid=0: ifid ignored (f2 non-INT)", '0', "10");
        f2_inst <= "101"; ifid_inst <= "011"; wait for 1 ns;
        expect_int("f2_invalid=0: f2 INT1 wins over ifid HWINT", '1', "11");
        -- invalid, ifid not an INT: f2 only
        f2_invalid <= '1';
        f2_inst <= "011"; ifid_inst <= "110"; wait for 1 ns;
        expect_int("invalid, ifid(0)=0: f2 decides (HWINT)", '1', "01");
        f2_inst <= "110"; ifid_inst <= "110"; wait for 1 ns;
        expect_int("invalid, ifid(0)=0, f2(0)=0: is_int 0", '0', "01");

        -- ===== exhaustive sweep 8 x 8 x 2 =====
        cnt := 0;
        for i in 0 to 7 loop
            for j in 0 to 7 loop
                for k in 0 to 1 loop
                    f2_inst   <= std_logic_vector(to_unsigned(i, 3));
                    ifid_inst <= std_logic_vector(to_unsigned(j, 3));
                    if k = 1 then f2_invalid <= '1'; else f2_invalid <= '0'; end if;
                    wait for 1 ns;
                    ref_dec(std_logic_vector(to_unsigned(i, 3)),
                            std_logic_vector(to_unsigned(j, 3)),
                            f2_invalid, r_is, r_idx);
                    if is_x(is_int) or is_x(int_index) or is_int /= r_is or int_index /= r_idx then
                        fails <= fails + 1;
                        cnt := cnt + 1;
                        report "[FAIL] sweep f2=" & integer'image(i) & " ifid=" & integer'image(j)
                               & " inv=" & integer'image(k) severity error;
                    end if;
                end loop;
            end loop;
        end loop;
        if cnt = 0 then
            report "[PASS] exhaustive 128-combination decode sweep" severity note;
        end if;

        -- no X on outputs after reset
        if is_x(inject_hwint) or is_x(is_int) or is_x(int_index) then
            fails <= fails + 1;
            report "[FAIL] X on outputs after reset" severity error;
        else
            report "[PASS] outputs not X after reset" severity note;
        end if;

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
