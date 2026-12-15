library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Memory Stage: instantiates sp_unit, selects Mem.Address (SP vs CalcAddr),
-- and computes StoreData via shared 12-bit PC + {2|1|0} adder + CCR packing.
entity memory_stage is
    port(
        clk                : in  std_logic;                      -- system clock
        rst_eff_n          : in  std_logic;                      -- active-low reset for sp_unit
        ex2_mem_calc_addr  : in  std_logic_vector(11 downto 0);  -- EX2 CalculatedAddress
        ex2_mem_read_data2 : in  std_logic_vector(31 downto 0);  -- EX2/MEM ReadData2(Forwarded)
        ex2_mem_pc         : in  std_logic_vector(11 downto 0);  -- EX2/MEM PC[11:0]
        ex2_mem_ccr        : in  std_logic_vector(2 downto 0);   -- EX2/MEM CCR[2:0] = {C, N, Z}
        ex2_mem_func0      : in  std_logic;                      -- EX2/MEM FUNC[0]
        ex2_mem_hwint      : in  std_logic;                      -- EX2/MEM HWINT
        ex2_mem_m          : in  std_logic_vector(2 downto 0);   -- EX2/MEM encoded M bundle
        mem_addr           : out std_logic_vector(11 downto 0);  -- stage memory address -> F1 MUX
        store_data         : out std_logic_vector(31 downto 0);  -- Mem.WriteData
        sp_val             : out std_logic_vector(11 downto 0);  -- current SP value (observability)
        mem_read           : out std_logic;                      -- EX2/MEM.M.MemRead
        mem_write          : out std_logic;                      -- EX2/MEM.M.MemWrite
        memory_op          : out std_logic;                      -- EX2/MEM.M.MemoryOP
        ret_rti            : out std_logic                       -- EX2/MEM.M.RET_RTI
    );
end entity memory_stage;

architecture rtl of memory_stage is
    component sp_unit is
        port(
            clk      : in  std_logic;
            rst      : in  std_logic;
            stack_op : in  std_logic;
            func0    : in  std_logic;
            sp_addr  : out std_logic_vector(11 downto 0);
            sp_out   : out std_logic_vector(11 downto 0)
        );
    end component sp_unit;

    constant ZERO_PAD_17 : std_logic_vector(16 downto 0) := (others => '0');

    signal mem_read_i  : std_logic;
    signal memory_op_i : std_logic;
    signal stack_op    : std_logic;
    signal call_op     : std_logic;
    signal int_op      : std_logic;
    signal call_or_int : std_logic;
    signal sp_addr     : std_logic_vector(11 downto 0);
    signal pc_inc      : unsigned(11 downto 0);
    signal saved_pc    : std_logic_vector(11 downto 0);
    signal saved_flags : std_logic_vector(2 downto 0);
    signal pc_word     : std_logic_vector(31 downto 0);
begin

    -- Decode 3-bit M bundle:
    --   000=NONE, 001=LDD, 010=STD, 011=POP, 100=PUSH, 101=RET/RTI, 110=CALL, 111=INT/HWINT
    mem_read_i  <= ex2_mem_m(0) and (not (ex2_mem_m(2) and ex2_mem_m(1)));
    memory_op_i <= ex2_mem_m(2) or ex2_mem_m(1) or ex2_mem_m(0);
    stack_op    <= ex2_mem_m(2) or (ex2_mem_m(1) and ex2_mem_m(0));
    call_or_int <= ex2_mem_m(2) and ex2_mem_m(1);

    mem_read  <= mem_read_i;
    mem_write <= memory_op_i and (not mem_read_i);
    memory_op <= memory_op_i;
    ret_rti   <= '1' when ex2_mem_m = "101" else '0';
    call_op   <= '1' when ex2_mem_m = "110" else '0';
    int_op    <= '1' when ex2_mem_m = "111" else '0';

    -- Stack Pointer unit instance (active-low rst_eff_n)
    sp_inst : sp_unit
        port map(
            clk      => clk,
            rst      => rst_eff_n,
            stack_op => stack_op,
            func0    => ex2_mem_func0,
            sp_addr  => sp_addr,
            sp_out   => sp_val
        );

    -- Memory address MUX (StackOp selects SP address over EX2 calculated address)
    mem_addr <= sp_addr when stack_op = '1' else ex2_mem_calc_addr;

    -- Shared 12-bit StoreData PC + {2|1|0} adder + CCR/zero-extension packing
    pc_inc <= to_unsigned(2, 12) when call_op = '1' else
              to_unsigned(1, 12) when (int_op = '1' and ex2_mem_hwint = '0') else
              to_unsigned(0, 12);

    saved_pc    <= std_logic_vector(unsigned(ex2_mem_pc) + pc_inc);
    saved_flags <= ex2_mem_ccr when int_op = '1' else "000";
    pc_word     <= saved_flags & ZERO_PAD_17 & saved_pc;

    store_data <= pc_word when call_or_int = '1' else ex2_mem_read_data2;

end architecture rtl;
