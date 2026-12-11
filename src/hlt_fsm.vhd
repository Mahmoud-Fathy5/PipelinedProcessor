library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- HLT_FSM: freezes the front end (PC, IF/ID) on a valid HLT until reset.
-- Mealy-style: halt takes effect in the same cycle HLT is seen. Only rst_eff exits halt.
entity hlt_fsm is
    port(
        clk              : in  std_logic;  -- system clock (rising edge)
        rst_eff          : in  std_logic;  -- internal reset, active-high, synchronous
        is_hlt           : in  std_logic;  -- IF/ID currently holds HLT (IsSYS AND F0)
        conditional_jump : in  std_logic;  -- taken JZ/JN/JC in EX2 (HLT is wrong-path)
        mem_wb_ret       : in  std_logic;  -- RET/RTI in WB (HLT is wrong-path)
        hlt_en           : out std_logic;  -- IF/ID enable contribution ('0' = freeze IF/ID)
        hlt_pc_en        : out std_logic;  -- PC enable contribution ('0' = freeze PC)
        halted           : out std_logic   -- '1' while halting (blocks HWINT, flushes ID/EX1)
    );
end entity hlt_fsm;

architecture rtl of hlt_fsm is
    signal halted_q     : std_logic;  -- registered halt state
    signal halt_trigger : std_logic;  -- valid (non-speculative) HLT seen this cycle
    signal halt_active  : std_logic;  -- halted now (registered or just triggered), masked by reset
begin

    halt_trigger <= is_hlt and (not conditional_jump) and (not mem_wb_ret);
    halt_active  <= (halted_q or halt_trigger) and (not rst_eff);

    hlt_en    <= not halt_active;
    hlt_pc_en <= not halt_active;
    halted    <= halt_active;

    -- Halt flag: sync clear on rst_eff (priority), set on trigger, never clears otherwise
    halted_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                halted_q <= '0';
            elsif halt_trigger = '1' then
                halted_q <= '1';
            end if;
        end if;
    end process halted_proc;

end architecture rtl;
