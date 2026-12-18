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
    signal outcome : std_logic := '0';
    signal sat_next, hyst_next, one_next : std_logic_vector(1 downto 0);
    signal sat_pred, hyst_pred, one_pred : std_logic;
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

    dut : entity work.branch_predictor
        generic map(PC_WIDTH => 12, INDEX_BITS => 3, FSM_MODE => 0, INIT_STATE => "00")
        port map(clk => clk, rst_eff => rst_eff, pc_if => pc_if,
                 pred_taken => pred_taken, pred_target => pred_target,
                 update_en => update_en, update_pc => update_pc,
                 update_taken => update_taken, update_target => update_target);

    stim : process
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        rst_eff <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        rst_eff <= '0';
        pc_if <= x"025";
        assert pred_taken = '0' report "reset must invalidate BTB" severity failure;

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

        update_pc <= x"025"; update_target <= x"123"; update_taken <= '1'; update_en <= '1';
        wait until rising_edge(clk); wait for 1 ns; update_en <= '0';
        assert pred_taken = '0' report "first taken update from strongly-not-taken remains not-taken" severity failure;
        pc_if <= x"02D"; wait for 1 ns;
        assert pred_taken = '0' and pred_target = x"000" report "tag mismatch must miss" severity failure;

        update_pc <= x"025"; update_target <= x"124"; update_en <= '1';
        wait until rising_edge(clk); wait for 1 ns; update_en <= '0';
        pc_if <= x"025"; wait for 1 ns;
        assert pred_taken = '1' and pred_target = x"124" report "BTB hit and simultaneous read/write" severity failure;
        report "[PASS] branch predictor unit" severity note;
        done <= true;
        wait;
    end process stim;
end architecture tb;
