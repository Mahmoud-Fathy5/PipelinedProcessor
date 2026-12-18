library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Fetch Stage (F1 + F2 around synchronous M10K Mem).
-- F1 drives PC, Mem.Address/MemRead/MemWrite (with critical rst_eff reset guard).
-- F2 handles DEMUX[b-35] (Imm32), MUX (HWINT injection), MUX (SWP->MOVS),
-- and Mux (IF/ID flush -> NOP).
entity fetch_stage is
    port(
        clk               : in  std_logic;                      -- system clock (rising edge)
        rst_eff           : in  std_logic;                      -- internal active-high reset from RST_FSM
        hlt_pc_en         : in  std_logic;                      -- HLT FSM PC enable ('0' = freeze PC)
        ex2_mem_memory_op : in  std_logic;                      -- EX2/MEM.M.MemoryOP
        ex2_mem_mem_read  : in  std_logic;                      -- EX2/MEM.M.MemRead
        ex2_mem_mem_write : in  std_logic;                      -- EX2/MEM.M.MemWrite
        mem_stage_addr    : in  std_logic_vector(11 downto 0);  -- MEM stage target address (SP or CalcAddr)
        redirect_active   : in  std_logic;                      -- RST or MEM/WB.RET or CondJump or UncondJump/Call
        refetch           : in  std_logic;                      -- (Stall_ID or IS_SWP) and not F2_invalid
        cond_jump         : in  std_logic;                      -- EX2 taken conditional branch
        cond_target       : in  std_logic_vector(11 downto 0);  -- EX1/EX2.imm[11:0]
        mem_wb_ret        : in  std_logic;                      -- MEM/WB.RET_RTI
        ret_target        : in  std_logic_vector(11 downto 0);  -- Mem.ReadData[11:0]
        uncond_jump_call  : in  std_logic;                      -- Decode valid JMP/CALL/INT/HWINT
        bp_enable         : in  std_logic;
        bp_pred_taken     : in  std_logic;
        bp_pred_target    : in  std_logic_vector(11 downto 0);
        recover_wait      : in  std_logic;
        pc_f2             : in  std_logic_vector(11 downto 0);  -- latched PC for F2
        f2_flush          : in  std_logic;                      -- f2 Flush FF output
        mem_wb_mem_op     : in  std_logic;                      -- MEM/WB.MemOP
        mem_read_data     : in  std_logic_vector(31 downto 0);  -- synchronous Mem.ReadData
        imm32_valid       : in  std_logic;                      -- CU op4 and not F2_invalid
        inject_hwint      : in  std_logic;                      -- INT UNIT HWINT injection enable
        is_swp            : in  std_logic;                      -- CU SWAP cycle-1 indicator
        if_id_instr       : in  std_logic_vector(31 downto 0);  -- IF/ID instruction (for SWAP B/D)
        flush_if_id       : in  std_logic;                      -- HDU Flush_IF_ID (Mux[Z-82])
        is_int            : in  std_logic;                      -- INT UNIT ISINT? vector select
        int_index         : in  std_logic_vector(1 downto 0);   -- INT UNIT vector address (01/10/11)
        pc_out            : out std_logic_vector(11 downto 0);  -- current PC (F1)
        mem_addr_out      : out std_logic_vector(11 downto 0);  -- muxed Mem.Address
        mem_read_out      : out std_logic;                      -- muxed Mem.MemRead
        mem_write_out     : out std_logic;                      -- muxed Mem.MemWrite
        f2_invalid_out    : out std_logic;                      -- MEM/WB.MemOP or F2_Flush
        bp_taken_applied  : out std_logic;                      -- '1' when dynamic BP redirect actually drove pc_next
        f2_imm32_out      : out std_logic_vector(31 downto 0);  -- DEMUX[b-35] 32-bit immediate output
        f2_inst_out       : out std_logic_vector(31 downto 0)   -- Mux[Z-82] instruction output to IF/ID & INT_UNIT
    );
end entity fetch_stage;

architecture rtl of fetch_stage is
    constant HWINT_CONST : std_logic_vector(31 downto 0) := x"E000001F";

    signal pc_q       : std_logic_vector(11 downto 0);
    signal pc_next    : std_logic_vector(11 downto 0);
    signal pc_en            : std_logic;
    signal sel_mem_pc       : std_logic;
    signal bp_redirect_fire : std_logic;
    signal f2_invalid       : std_logic;
    signal movs_word  : std_logic_vector(31 downto 0);
begin

    -- Collapsed PC next priority MUX:
    --   RST_eff > CondJump/Mispredict > MEM/WB.RET > UncondJump/Call > RecoverWait > Refetch > Dynamic BP > PC+1
    -- Note: ret_target equals mem_read_data(11 downto 0)
    sel_mem_pc       <= rst_eff or ((not cond_jump) and (mem_wb_ret or uncond_jump_call));
    bp_redirect_fire <= bp_enable and bp_pred_taken and
                        (not f2_invalid) and (not f2_flush) and
                        (not ex2_mem_memory_op) and
                        (not sel_mem_pc) and (not cond_jump) and
                        (not recover_wait) and (not refetch) and
                        (not imm32_valid) and (not inject_hwint) and (not is_swp) and
                        hlt_pc_en;
    bp_taken_applied <= bp_redirect_fire;

    pc_next <= mem_read_data(11 downto 0) when sel_mem_pc = '1' else
               cond_target                when cond_jump = '1' else
               pc_q                       when recover_wait = '1' else
               pc_f2                      when refetch = '1' else
               bp_pred_target             when bp_redirect_fire = '1' else
               std_logic_vector(unsigned(pc_q) + 1);

    -- PC enable
    pc_en <= hlt_pc_en and ((not ex2_mem_memory_op) or redirect_active or refetch);

    -- 12-bit PC register: synchronous load only (no async clear)
    pc_proc : process(clk)
    begin
        if rising_edge(clk) then
            if pc_en = '1' then
                pc_q <= pc_next;
            end if;
        end if;
    end process pc_proc;

    pc_out <= pc_q;

    -- F1 Memory port MUXes with critical rst_eff guard (forces M[0] read during reset)
    mem_addr_out <= (others => '0') when rst_eff = '1' else
                    mem_stage_addr when ex2_mem_memory_op = '1' else
                    ("0000000000" & int_index) when is_int = '1' else
                    pc_q;

    mem_read_out <= '1' when rst_eff = '1' else
                    ex2_mem_mem_read when ex2_mem_memory_op = '1' else
                    '1';

    mem_write_out <= '0' when rst_eff = '1' else
                     ex2_mem_mem_write when ex2_mem_memory_op = '1' else
                     '0';

    -- F2 invalidation indicator
    f2_invalid     <= mem_wb_mem_op or f2_flush;
    f2_invalid_out <= f2_invalid;

    -- Flattened F2 instruction MUX (preserves flush_if_id > is_swp > inject_hwint > imm32_valid > mem_read_data)
    f2_imm32_out <= mem_read_data;
    movs_word    <= "00111" & "000" & if_id_instr(20 downto 18) & if_id_instr(23 downto 21) & "000000000000000" & "111";

    f2_inst_out <= movs_word when (flush_if_id = '0' and is_swp = '1') else
                   HWINT_CONST when (flush_if_id = '0' and is_swp = '0' and inject_hwint = '1') else
                   (others => '0') when (flush_if_id = '1' or imm32_valid = '1') else
                   mem_read_data;

end architecture rtl;
