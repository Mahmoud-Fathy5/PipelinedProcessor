library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- RST_FSM: 3-state Moore FSM (Wait_M0, Load_PC, RUN) that stretches the external
-- active-low reset into the internal active-high rst_eff. rst_eff stays high for
-- at least 2 rising edges after every reset release (M10K needs 2 edges to load PC <= M[0]).
-- This is the ONLY module with an asynchronous reset (on external rst).
entity rst_fsm is
    port(
        clk     : in  std_logic;  -- system clock (rising edge)
        rst     : in  std_logic;  -- external reset, active-low, ASYNC ('0' = reset)
        rst_eff : out std_logic   -- internal reset, active-high ('1' = reset asserted)
    );
end entity rst_fsm;

architecture rtl of rst_fsm is
    type state_type is (Wait_M0, Load_PC, RUN);
    signal state : state_type;
begin

    -- State register: async force to Wait_M0 on rst='0'; sequence on clock edges otherwise
    rst_state_proc : process(clk, rst)
    begin
        if rst = '0' then
            state <= Wait_M0;
        elsif rising_edge(clk) then
            case state is
                when Wait_M0 =>
                    state <= Load_PC;
                when Load_PC =>
                    state <= RUN;
                when RUN =>
                    state <= RUN;
                when others =>
                    state <= Wait_M0;
            end case;
        end if;
    end process rst_state_proc;

    -- Moore output: high in Wait_M0 and Load_PC, low in RUN
    rst_eff <= '0' when state = RUN else '1';

end architecture rtl;
