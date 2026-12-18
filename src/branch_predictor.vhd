library ieee;
use ieee.std_logic_1164.all;

-- Single global 2-bit branch prediction FSM (no table, no indexing, no BTB).
-- Decode reads pred_taken directly from state_q(1); EX2 updates state_q on update_en.
-- Reset is synchronous active high (rst_eff).
entity branch_predictor is
    generic(
        INIT_STATE : std_logic_vector(1 downto 0) := "01"
    );
    port(
        clk          : in  std_logic;
        rst_eff      : in  std_logic;
        pred_taken   : out std_logic;
        update_en    : in  std_logic;
        update_taken : in  std_logic
    );
end entity branch_predictor;

architecture rtl of branch_predictor is
    signal state_q    : std_logic_vector(1 downto 0) := INIT_STATE;
    signal next_state : std_logic_vector(1 downto 0);
begin
    fsm_inst : entity work.bp_fsm
        generic map(
            INIT_STATE => INIT_STATE
        )
        port map(
            state_i   => state_q,
            taken_i   => update_taken,
            state_o   => next_state,
            predict_o => pred_taken
        );

    update_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                state_q <= INIT_STATE;
            elsif update_en = '1' then
                state_q <= next_state;
            end if;
        end if;
    end process update_proc;
end architecture rtl;
