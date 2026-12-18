library ieee;
use ieee.std_logic_1164.all;

-- Combinational next-state and prediction logic for the 2-bit hysteresis FSM.
entity bp_fsm is
    generic(
        INIT_STATE : std_logic_vector(1 downto 0) := "01"
    );
    port(
        state_i   : in  std_logic_vector(1 downto 0);
        taken_i   : in  std_logic;
        state_o   : out std_logic_vector(1 downto 0);
        predict_o : out std_logic
    );
end entity bp_fsm;

architecture rtl of bp_fsm is
begin
    next_state_proc : process(state_i, taken_i)
    begin
        case state_i is
            when "00" => if taken_i = '1' then state_o <= "01"; else state_o <= "00"; end if;
            when "01" => if taken_i = '1' then state_o <= "11"; else state_o <= "00"; end if;
            when "10" => if taken_i = '1' then state_o <= "11"; else state_o <= "00"; end if;
            when "11" => if taken_i = '1' then state_o <= "11"; else state_o <= "10"; end if;
            when others => state_o <= INIT_STATE;
        end case;
    end process next_state_proc;

    predict_o <= state_i(1);
end architecture rtl;
