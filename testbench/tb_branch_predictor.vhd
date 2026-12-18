library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_branch_predictor is
end entity tb_branch_predictor;

architecture tb of tb_branch_predictor is
    signal clk : std_logic := '0';
    signal done : boolean := false;
    signal rst_eff : std_logic := '0';
    signal pc_if, pred_target, update_pc, update_target : std_logic_vector(11 downto 0) := (others => '0');
    signal pred_taken, update_en, update_taken : std_logic := '0';
    signal sat_state, hyst_state, one_state : std_logic_vector(1 downto 0) := "00";
    signal one_cold_state : std_logic_vector(1 downto 0) := "01";
    signal outcome : std_logic := '0';
    signal sat_next, hyst_next, one_next : std_logic_vector(1 downto 0);
    signal sat_pred, hyst_pred, one_pred, one_cold_pred : std_logic;
begin
    clk_gen : process
    begin
        while not done loop
            clk <= not clk;
            wait for 5 ns;
        end loop;
        wait;
    end process clk_gen;

    sat_fsm : entity work.bp_fsm generic map(FSM_MODE => 0, INIT_STATE => "00")
        port map(state_i => sat_state, taken_i => outcome, state_o => sat_next, predict_o => sat_pred);
    hyst_fsm : entity work.bp_fsm generic map(FSM_MODE => 1, INIT_STATE => "00")
        port map(state_i => hyst_state, taken_i => outcome, state_o => hyst_next, predict_o => hyst_pred);
    one_fsm : entity work.bp_fsm generic map(FSM_MODE => 2, INIT_STATE => "00")
        port map(state_i => one_state, taken_i => outcome, state_o => one_next, predict_o => one_pred);
    one_cold_fsm : entity work.bp_fsm generic map(FSM_MODE => 2, INIT_STATE => "01")
        port map(state_i => one_cold_state, taken_i => outcome, state_o => open, predict_o => one_cold_pred);

    dut : entity work.branch_predictor
        generic map(PC_WIDTH => 12, INDEX_BITS => 3, INIT_STATE => "01")
        port map(clk => clk, rst_eff => rst_eff, pc_if => pc_if,
                 pred_taken => pred_taken, pred_target => pred_target,
                 update_en => update_en, update_pc => update_pc,
                 update_taken => update_taken, update_target => update_target);

    stim : process
        procedure do_update(
            pc_v : std_logic_vector(11 downto 0);
            taken_v : std_logic;
            target_v : std_logic_vector(11 downto 0)
        ) is
        begin
            update_pc <= pc_v;
            update_taken <= taken_v;
            update_target <= target_v;
            update_en <= '1';
            wait until rising_edge(clk);
            wait for 1 ns;
            update_en <= '0';
            wait for 1 ns;
        end procedure do_update;
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        rst_eff <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        rst_eff <= '0';
        pc_if <= x"025";
        assert pred_taken = '0' report "reset must invalidate BTB" severity failure;
        wait for 1 ns;
        assert one_cold_pred = '0'
            report "FSM_MODE=2 must predict not-taken from INIT_STATE=01" severity failure;

        sat_state <= "00"; outcome <= '1'; wait for 1 ns; assert sat_next = "01" severity failure;
        sat_state <= "01"; wait for 1 ns; assert sat_next = "10" severity failure;
        sat_state <= "10"; wait for 1 ns; assert sat_next = "11" severity failure;
        sat_state <= "11"; wait for 1 ns; assert sat_next = "11" severity failure;
        outcome <= '0';
        sat_state <= "11"; wait for 1 ns; assert sat_next = "10" severity failure;
        sat_state <= "10"; wait for 1 ns; assert sat_next = "01" severity failure;
        sat_state <= "01"; wait for 1 ns; assert sat_next = "00" severity failure;
        sat_state <= "00"; wait for 1 ns; assert sat_next = "00" severity failure;

        outcome <= '1'; hyst_state <= "01"; wait for 1 ns; assert hyst_next = "11" severity failure;
        hyst_state <= "00"; wait for 1 ns; assert hyst_next = "01" severity failure;
        hyst_state <= "10"; wait for 1 ns; assert hyst_next = "11" severity failure;
        hyst_state <= "11"; wait for 1 ns; assert hyst_next = "11" severity failure;
        outcome <= '0';
        hyst_state <= "00"; wait for 1 ns; assert hyst_next = "00" severity failure;
        hyst_state <= "01"; wait for 1 ns; assert hyst_next = "00" severity failure;
        hyst_state <= "10"; wait for 1 ns; assert hyst_next = "00" severity failure;
        hyst_state <= "11"; wait for 1 ns; assert hyst_next = "10" severity failure;
        outcome <= '1'; one_state <= "00"; wait for 1 ns; assert one_next = "11" severity failure;
        assert one_pred = '0' report "one-bit prediction must be old last outcome" severity failure;
        one_state <= "11"; wait for 1 ns; assert one_next = "11" and one_pred = '1' severity failure;
        outcome <= '0'; one_state <= "11"; wait for 1 ns; assert one_next = "00" severity failure;
        one_state <= "00"; wait for 1 ns; assert one_next = "00" severity failure;

        do_update(x"025", '1', x"123");
        assert pred_taken = '1' and pred_target = x"123"
            report "default hysteresis predictor taken update" severity failure;
        pc_if <= x"02D"; wait for 1 ns;
        assert pred_taken = '0' and pred_target = x"000" report "tag mismatch must miss" severity failure;

        do_update(x"025", '1', x"124");
        pc_if <= x"025"; wait for 1 ns;
        assert pred_taken = '1' and pred_target = x"124" report "BTB hit and same-index read/write" severity failure;

        -- A and B use separate indices. Alternate A's outcome while B retains
        -- its independently trained not-taken state.
        do_update(x"034", '0', x"222");
        pc_if <= x"034"; wait for 1 ns;
        assert pred_taken = '0' and pred_target = x"222" report "branch B not-taken training" severity failure;
        do_update(x"025", '0', x"125");
        pc_if <= x"025"; wait for 1 ns;
        assert pred_taken = '1' and pred_target = x"125" report "hysteresis under alternating outcomes" severity failure;
        do_update(x"025", '1', x"123");
        do_update(x"025", '0', x"125");
        do_update(x"025", '1', x"123");
        assert pred_taken = '1' report "branch A should remain weakly/strongly taken" severity failure;
        pc_if <= x"034"; wait for 1 ns;
        assert pred_taken = '0' and pred_target = x"222" report "branch A updates must not corrupt branch B" severity failure;
        do_update(x"034", '1', x"223");
        assert pred_taken = '0' report "branch B weak-not-taken hysteresis state" severity failure;
        do_update(x"034", '1', x"224");
        assert pred_taken = '1' and pred_target = x"224" report "branch B second taken update" severity failure;
        report "[PASS] branch predictor unit" severity note;
        done <= true;
        wait;
    end process stim;
end architecture tb;
