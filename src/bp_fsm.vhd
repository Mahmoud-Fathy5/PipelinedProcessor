library ieee;
use ieee.std_logic_1164.all;

-- Combinational next-state and prediction logic for configurable BHT entries.
entity bp_fsm is
    generic(
        FSM_MODE  : integer := 0; -- 0=saturating, 1=hysteresis, 2=last outcome
        INIT_STATE: std_logic_vector(1 downto 0) := "01"
    );
    port(
        state_i     : in  std_logic_vector(1 downto 0);
        taken_i     : in  std_logic;
        state_o     : out std_logic_vector(1 downto 0);
        predict_o   : out std_logic
    );
end entity bp_fsm;

architecture rtl of bp_fsm is
begin
    next_state_proc : process(state_i, taken_i)
    begin
        case FSM_MODE is
            when 0 =>
                case state_i is
                    when "00" => if taken_i = '1' then state_o <= "01"; else state_o <= "00"; end if;
                    when "01" => if taken_i = '1' then state_o <= "10"; else state_o <= "00"; end if;
                    when "10" => if taken_i = '1' then state_o <= "11"; else state_o <= "01"; end if;
                    when "11" => if taken_i = '1' then state_o <= "11"; else state_o <= "10"; end if;
                    when others => state_o <= INIT_STATE;
                end case;
            when 1 =>
                case state_i is
                    when "00" => if taken_i = '1' then state_o <= "01"; else state_o <= "00"; end if;
                    when "01" => if taken_i = '1' then state_o <= "11"; else state_o <= "00"; end if;
                    when "10" => if taken_i = '1' then state_o <= "11"; else state_o <= "00"; end if;
                    when "11" => if taken_i = '1' then state_o <= "11"; else state_o <= "10"; end if;
                    when others => state_o <= INIT_STATE;
                end case;
            when 2 =>
                if taken_i = '1' then state_o <= "11"; else state_o <= "00"; end if;
            when others => state_o <= INIT_STATE;
        end case;
    end process next_state_proc;

    predict_o <= state_i(0) when FSM_MODE = 2 else state_i(1);
end architecture rtl;
