library ieee;
use ieee.std_logic_1164.all;

entity tb_branch_predictor is
end entity tb_branch_predictor;

architecture tb of tb_branch_predictor is
    signal clk          : std_logic := '0';
    signal done         : boolean := false;
    signal rst_eff      : std_logic := '0';
    signal pred_taken   : std_logic := '0';
    signal update_en    : std_logic := '0';
    signal update_taken : std_logic := '0';
    signal hyst_state   : std_logic_vector(1 downto 0) := "00";
    signal outcome      : std_logic := '0';
    signal hyst_next    : std_logic_vector(1 downto 0);
    signal hyst_pred    : std_logic;
begin
    clk_gen : process
    begin
        while not done loop
            clk <= not clk;
            wait for 5 ns;
        end loop;
        wait;
    end process clk_gen;

    hyst_fsm : entity work.bp_fsm
        generic map(INIT_STATE => "01")
        port map(
            state_i   => hyst_state,
            taken_i   => outcome,
            state_o   => hyst_next,
            predict_o => hyst_pred
        );

    dut : entity work.branch_predictor
        generic map(INIT_STATE => "01")
        port map(
            clk          => clk,
            rst_eff      => rst_eff,
            pred_taken   => pred_taken,
            update_en    => update_en,
            update_taken => update_taken
        );

    stim : process
        procedure do_update(taken_v : std_logic) is
        begin
            update_taken <= taken_v;
            update_en    <= '1';
            wait until rising_edge(clk);
            wait for 1 ns;
            update_en    <= '0';
            wait for 1 ns;
        end procedure do_update;
    begin
        -- Reset check
        wait until rising_edge(clk);
        wait for 1 ns;
        rst_eff <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        rst_eff <= '0';
        wait for 1 ns;
        assert pred_taken = '0'
            report "reset must initialize FSM to INIT_STATE=01 (not taken)" severity failure;

        -- All 8 transitions and predict_o outputs for the 2-bit hysteresis FSM
        outcome <= '1';
        hyst_state <= "00"; wait for 1 ns; assert hyst_next = "01" and hyst_pred = '0' severity failure;
        hyst_state <= "01"; wait for 1 ns; assert hyst_next = "11" and hyst_pred = '0' severity failure;
        hyst_state <= "10"; wait for 1 ns; assert hyst_next = "11" and hyst_pred = '1' severity failure;
        hyst_state <= "11"; wait for 1 ns; assert hyst_next = "11" and hyst_pred = '1' severity failure;
        outcome <= '0';
        hyst_state <= "00"; wait for 1 ns; assert hyst_next = "00" and hyst_pred = '0' severity failure;
        hyst_state <= "01"; wait for 1 ns; assert hyst_next = "00" and hyst_pred = '0' severity failure;
        hyst_state <= "10"; wait for 1 ns; assert hyst_next = "00" and hyst_pred = '1' severity failure;
        hyst_state <= "11"; wait for 1 ns; assert hyst_next = "10" and hyst_pred = '1' severity failure;

        -- Align past the 20 ns clock edge before driving update_en
        wait for 1 ns;

        -- 01 + T -> 11 (predict taken)
        do_update('1');
        assert pred_taken = '1' report "01 + T must jump to 11 (predict taken)" severity failure;

        -- Hold state when update_en = '0'
        update_taken <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;
        assert pred_taken = '1' report "update_en=0 must hold FSM state" severity failure;

        -- Hysteresis under alternating outcomes: 11 + NT -> 10 (still taken), 10 + T -> 11
        do_update('0');
        assert pred_taken = '1' report "11 + NT must step to 10 (still predict taken)" severity failure;
        do_update('1');
        assert pred_taken = '1' report "10 + T must return to 11 (predict taken)" severity failure;

        -- Two consecutive NT: 11 + NT -> 10 (taken), 10 + NT -> 00 (not taken)
        do_update('0');
        assert pred_taken = '1' report "11 + NT must remain weakly taken (10)" severity failure;
        do_update('0');
        assert pred_taken = '0' report "10 + NT must jump to strongly not taken (00)" severity failure;

        -- Recovery from 00: 00 + T -> 01 (still NT), 01 + T -> 11 (taken)
        do_update('1');
        assert pred_taken = '0' report "00 + T must step to 01 (still predict not taken)" severity failure;
        do_update('1');
        assert pred_taken = '1' report "01 + T must jump to 11 (predict taken)" severity failure;

        report "[PASS] branch predictor unit" severity note;
        done <= true;
        wait;
    end process stim;
end architecture tb;
