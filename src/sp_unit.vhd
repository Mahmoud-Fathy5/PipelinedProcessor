library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Stack pointer unit (MEM stage). 12-bit SP, reset value 4095 (0xFFF).
-- FUNC[0] = 0 (POP, RET, RTI)            : pre-increment  -> address = SP + 1, SP <= SP + 1
-- FUNC[0] = 1 (PUSH, CALL, INT, HWINT)   : post-decrement -> address = SP,     SP <= SP - 1
-- A single shared 12-bit adder computes SP + (+1 / -1).
entity sp_unit is
    port(
        clk      : in  std_logic;                      -- clock
        rst      : in  std_logic;                      -- active-low reset (RST_eff), SP <= 4095
        stack_op : in  std_logic;                      -- EX2/MEM.M.StackOp : update SP
        func0    : in  std_logic;                      -- EX2/MEM.FUNC[0]   : 0 = read (+1), 1 = write (-1)
        sp_addr  : out std_logic_vector(11 downto 0);  -- stack memory address (SP+1 or SP)
        sp_out   : out std_logic_vector(11 downto 0)   -- current SP register value
    );
end sp_unit;

architecture rtl of sp_unit is
    signal sp      : unsigned(11 downto 0);
    signal delta   : unsigned(11 downto 0);  -- +1 (0x001) or -1 (0xFFF)
    signal sp_next : unsigned(11 downto 0);  -- SP + delta (shared adder)
begin

    delta(11 downto 1) <= (others => func0);
    delta(0)           <= '1';
    sp_next <= sp + delta;

    -- Pre-increment uses the adder output, post-decrement uses SP itself
    sp_addr <= std_logic_vector(sp_next) when func0 = '0' else std_logic_vector(sp);
    sp_out  <= std_logic_vector(sp);

    sp_reg_proc : process(clk, rst)
    begin
        if rst = '0' then
            sp <= (others => '1');          -- 4095
        elsif rising_edge(clk) then
            if stack_op = '1' then
                sp <= sp_next;
            end if;
        end if;
    end process sp_reg_proc;

end rtl;
