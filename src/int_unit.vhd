library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- INT_UNIT: HWINT PENDING FF + HWINT injection + INT/HWINT vector lookup (INT-as-CALL).
-- Instruction[5:3] bit order everywhere: (2)=IDX, (1)=HW, (0)=INT.
entity int_unit is
    port(
        clk           : in  std_logic;                     -- system clock (rising edge)
        rst_eff       : in  std_logic;                     -- internal reset, active-high, synchronous
        hw_int        : in  std_logic;                     -- external HW INT request (pulse >= 1 clk)
        f2_inst       : in  std_logic_vector(2 downto 0);  -- F2_Inst[5:3] of word entering IF/ID
        ifid_inst     : in  std_logic_vector(2 downto 0);  -- IF/ID Instruction[5:3] (collision retry)
        hwint_exist   : in  std_logic;                     -- an injected HWINT is already in the pipe
        ex2_mem_hwint : in  std_logic;                     -- EX2/MEM.HWINT: HWINT commits in MEM
        f2_invalid    : in  std_logic;                     -- Mem.ReadData is not a valid instruction
        imm32_valid   : in  std_logic;                     -- Imm32 AND NOT F2invalid (F2 holds Word 2)
        halted        : in  std_logic;                     -- HLT FSM halted (blocks injection)
        inject_hwint  : out std_logic;                     -- replace F2 word with constant HWINT
        is_int        : out std_logic;                     -- F1 Mem.Address selects vector (ISINT?)
        int_index     : out std_logic_vector(1 downto 0)   -- vector address: 01=HWINT, 10=INT0, 11=INT1
    );
end entity int_unit;

architecture rtl of int_unit is
    signal pending_q : std_logic;  -- HWINT PENDING FF
    signal retry_int : std_logic;  -- collision retry of INT held in IF/ID
    signal sel_idx   : std_logic;
    signal sel_hw    : std_logic;
begin

    -- HWINT PENDING FF: reset > set (new request wins) > clear on HWINT commit
    pending_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                pending_q <= '0';
            elsif hw_int = '1' then
                pending_q <= '1';
            elsif ex2_mem_hwint = '1' then
                pending_q <= '0';
            end if;
        end if;
    end process pending_proc;

    inject_hwint <= pending_q and (not hwint_exist) and (not f2_invalid)
                    and (not imm32_valid) and (not halted);

    retry_int <= ifid_inst(0) and f2_invalid;
    is_int    <= f2_inst(0) or retry_int;

    sel_idx <= ifid_inst(2) when retry_int = '1' else f2_inst(2);
    sel_hw  <= ifid_inst(1) when retry_int = '1' else f2_inst(1);

    int_index <= (not sel_hw) & (sel_hw or sel_idx);

end architecture rtl;
