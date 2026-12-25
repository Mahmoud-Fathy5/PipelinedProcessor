library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Combinational Hazard Detection Unit.
-- Handles 3-stage Load-Use detection (ID/EX1, EX1/EX2, EX2/MEM), Word-2/vector wait
-- (w8_imm32), SWAP re-fetch, RET/RTI in-pipe squash, control redirects, HLT bubble,
-- and active-low reset (rst = '0') pipeline flushes per docs/units/hazard_detection_unit.md.
entity hazard_detection_unit is
    port(
        rst                : in  std_logic; -- active-low reset (RST_eff, active when '0')
        f2_invalid         : in  std_logic;
        w8_imm32           : in  std_logic;
        is_swp             : in  std_logic;
        cond_jump          : in  std_logic;
        uncond_jump_call   : in  std_logic;
        hlt_halted         : in  std_logic;
        mem_wb_ret         : in  std_logic;
        cu_ret_rti         : in  std_logic;
        id_ex1_ret_rti     : in  std_logic;
        ex1_ex2_ret_rti    : in  std_logic;
        ex2_mem_ret_rti    : in  std_logic;
        if_id_a            : in  std_logic_vector(2 downto 0);
        if_id_b            : in  std_logic_vector(2 downto 0);
        read_a             : in  std_logic;
        read_b             : in  std_logic;
        id_ex1_mem_to_reg  : in  std_logic;
        id_ex1_d           : in  std_logic_vector(2 downto 0);
        ex1_ex2_mem_to_reg : in  std_logic;
        ex1_ex2_d          : in  std_logic_vector(2 downto 0);
        ex2_mem_mem_to_reg : in  std_logic;
        ex2_mem_d          : in  std_logic_vector(2 downto 0);
        stall_id           : out std_logic;
        redirect_active    : out std_logic;
        refetch            : out std_logic;
        pc_f2_en           : out std_logic;
        f2_flush_d         : out std_logic;
        flush_if_id        : out std_logic;
        flush_id_ex1       : out std_logic;
        flush_ex1_ex2      : out std_logic;
        flush_ex2_mem      : out std_logic;
        flush_mem_wb       : out std_logic
    );
end hazard_detection_unit;

architecture rtl of hazard_detection_unit is
    signal rst_active        : std_logic;
    signal match_a_id_ex1    : std_logic;
    signal match_a_ex1_ex2   : std_logic;
    signal match_a_ex2_mem   : std_logic;
    signal match_b_id_ex1    : std_logic;
    signal match_b_ex1_ex2   : std_logic;
    signal match_b_ex2_mem   : std_logic;
    signal load_use_match_a  : std_logic;
    signal load_use_match_b  : std_logic;
    signal load_use_stall    : std_logic;
    signal stall_id_i        : std_logic;
    signal ret_rti_in_pipe   : std_logic;
    signal redirect_active_i : std_logic;
    signal refetch_i         : std_logic;
begin

    -- Convert active-low rst to active-high internal reset term
    rst_active <= not rst;

    -- 3-stage Load-Use comparison (qualified by CU ReadA / ReadB)
    match_a_id_ex1  <= '1' when (id_ex1_mem_to_reg  = '1' and id_ex1_d  = if_id_a) else '0';
    match_a_ex1_ex2 <= '1' when (ex1_ex2_mem_to_reg = '1' and ex1_ex2_d = if_id_a) else '0';
    match_a_ex2_mem <= '1' when (ex2_mem_mem_to_reg = '1' and ex2_mem_d = if_id_a) else '0';

    match_b_id_ex1  <= '1' when (id_ex1_mem_to_reg  = '1' and id_ex1_d  = if_id_b) else '0';
    match_b_ex1_ex2 <= '1' when (ex1_ex2_mem_to_reg = '1' and ex1_ex2_d = if_id_b) else '0';
    match_b_ex2_mem <= '1' when (ex2_mem_mem_to_reg = '1' and ex2_mem_d = if_id_b) else '0';

    load_use_match_a <= read_a and (match_a_id_ex1 or match_a_ex1_ex2 or match_a_ex2_mem);
    load_use_match_b <= read_b and (match_b_id_ex1 or match_b_ex1_ex2 or match_b_ex2_mem);
    load_use_stall   <= load_use_match_a or load_use_match_b;

    -- Internal hazard and redirect terms
    stall_id_i        <= w8_imm32 or load_use_stall;
    ret_rti_in_pipe   <= cu_ret_rti or id_ex1_ret_rti or ex1_ex2_ret_rti or ex2_mem_ret_rti;
    redirect_active_i <= rst_active or mem_wb_ret or cond_jump or uncond_jump_call;
    refetch_i         <= (stall_id_i or is_swp) and (not f2_invalid);

    -- Outputs
    stall_id        <= stall_id_i;
    redirect_active <= redirect_active_i;
    refetch         <= refetch_i;
    pc_f2_en        <= not refetch_i;
    f2_flush_d      <= redirect_active_i or refetch_i;
    flush_if_id     <= (f2_invalid and (not is_swp)) or cond_jump or ret_rti_in_pipe or mem_wb_ret or rst_active;
    flush_id_ex1    <= stall_id_i or cond_jump or hlt_halted or rst_active;
    flush_ex1_ex2   <= cond_jump or rst_active;
    flush_ex2_mem   <= rst_active;
    flush_mem_wb    <= rst_active;

end rtl;
