library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hazard_detection_unit_tb is
end hazard_detection_unit_tb;

architecture tb of hazard_detection_unit_tb is
    component hazard_detection_unit is
        port(
            rst                : in  std_logic;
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
    end component;

    signal rst                : std_logic := '1';
    signal f2_invalid         : std_logic := '0';
    signal w8_imm32           : std_logic := '0';
    signal is_swp             : std_logic := '0';
    signal cond_jump          : std_logic := '0';
    signal uncond_jump_call   : std_logic := '0';
    signal hlt_halted         : std_logic := '0';
    signal mem_wb_ret         : std_logic := '0';
    signal cu_ret_rti         : std_logic := '0';
    signal id_ex1_ret_rti     : std_logic := '0';
    signal ex1_ex2_ret_rti    : std_logic := '0';
    signal ex2_mem_ret_rti    : std_logic := '0';
    signal if_id_a            : std_logic_vector(2 downto 0) := "000";
    signal if_id_b            : std_logic_vector(2 downto 0) := "000";
    signal read_a             : std_logic := '0';
    signal read_b             : std_logic := '0';
    signal id_ex1_mem_to_reg  : std_logic := '0';
    signal id_ex1_d           : std_logic_vector(2 downto 0) := "000";
    signal ex1_ex2_mem_to_reg : std_logic := '0';
    signal ex1_ex2_d          : std_logic_vector(2 downto 0) := "000";
    signal ex2_mem_mem_to_reg : std_logic := '0';
    signal ex2_mem_d          : std_logic_vector(2 downto 0) := "000";

    signal stall_id           : std_logic;
    signal redirect_active    : std_logic;
    signal refetch            : std_logic;
    signal pc_f2_en           : std_logic;
    signal f2_flush_d         : std_logic;
    signal flush_if_id        : std_logic;
    signal flush_id_ex1       : std_logic;
    signal flush_ex1_ex2      : std_logic;
    signal flush_ex2_mem      : std_logic;
    signal flush_mem_wb       : std_logic;

    -- Counters tracked as variables inside stim for exact immediate updates
begin

    dut : hazard_detection_unit
        port map(
            rst                => rst,
            f2_invalid         => f2_invalid,
            w8_imm32           => w8_imm32,
            is_swp             => is_swp,
            cond_jump          => cond_jump,
            uncond_jump_call   => uncond_jump_call,
            hlt_halted         => hlt_halted,
            mem_wb_ret         => mem_wb_ret,
            cu_ret_rti         => cu_ret_rti,
            id_ex1_ret_rti     => id_ex1_ret_rti,
            ex1_ex2_ret_rti    => ex1_ex2_ret_rti,
            ex2_mem_ret_rti    => ex2_mem_ret_rti,
            if_id_a            => if_id_a,
            if_id_b            => if_id_b,
            read_a             => read_a,
            read_b             => read_b,
            id_ex1_mem_to_reg  => id_ex1_mem_to_reg,
            id_ex1_d           => id_ex1_d,
            ex1_ex2_mem_to_reg => ex1_ex2_mem_to_reg,
            ex1_ex2_d          => ex1_ex2_d,
            ex2_mem_mem_to_reg => ex2_mem_mem_to_reg,
            ex2_mem_d          => ex2_mem_d,
            stall_id           => stall_id,
            redirect_active    => redirect_active,
            refetch            => refetch,
            pc_f2_en           => pc_f2_en,
            f2_flush_d         => f2_flush_d,
            flush_if_id        => flush_if_id,
            flush_id_ex1       => flush_id_ex1,
            flush_ex1_ex2      => flush_ex1_ex2,
            flush_ex2_mem      => flush_ex2_mem,
            flush_mem_wb       => flush_mem_wb
        );

    stim : process
        variable fail_count : integer := 0;
        variable test_count : integer := 0;

        procedure check_hdu(
            name           : string;
            v_rst          : std_logic;
            v_f2_invalid   : std_logic;
            v_w8_imm32     : std_logic;
            v_is_swp       : std_logic;
            v_cond_jump    : std_logic;
            v_uncond_jc    : std_logic;
            v_hlt_halted   : std_logic;
            v_mem_wb_ret   : std_logic;
            v_cu_ret       : std_logic;
            v_e1_ret       : std_logic;
            v_e2_ret       : std_logic;
            v_mem_ret      : std_logic;
            v_a            : std_logic_vector(2 downto 0);
            v_b            : std_logic_vector(2 downto 0);
            v_read_a       : std_logic;
            v_read_b       : std_logic;
            v_e1_m2r       : std_logic;
            v_e1_d         : std_logic_vector(2 downto 0);
            v_e2_m2r       : std_logic;
            v_e2_d         : std_logic_vector(2 downto 0);
            v_mem_m2r      : std_logic;
            v_mem_d        : std_logic_vector(2 downto 0)
        ) is
            variable rst_act         : std_logic;
            variable lu_a            : std_logic;
            variable lu_b            : std_logic;
            variable lu_stall        : std_logic;
            variable ret_in_pipe     : std_logic;
            variable exp_stall_id    : std_logic;
            variable exp_redirect    : std_logic;
            variable exp_refetch     : std_logic;
            variable exp_pc_f2_en    : std_logic;
            variable exp_f2_flush_d  : std_logic;
            variable exp_flush_if_id : std_logic;
            variable exp_flush_id_e1 : std_logic;
            variable exp_flush_e1_e2 : std_logic;
            variable exp_flush_e2_m  : std_logic;
            variable exp_flush_m_wb  : std_logic;
            variable ok              : boolean;
        begin
            rst                <= v_rst;
            f2_invalid         <= v_f2_invalid;
            w8_imm32           <= v_w8_imm32;
            is_swp             <= v_is_swp;
            cond_jump          <= v_cond_jump;
            uncond_jump_call   <= v_uncond_jc;
            hlt_halted         <= v_hlt_halted;
            mem_wb_ret         <= v_mem_wb_ret;
            cu_ret_rti         <= v_cu_ret;
            id_ex1_ret_rti     <= v_e1_ret;
            ex1_ex2_ret_rti    <= v_e2_ret;
            ex2_mem_ret_rti    <= v_mem_ret;
            if_id_a            <= v_a;
            if_id_b            <= v_b;
            read_a             <= v_read_a;
            read_b             <= v_read_b;
            id_ex1_mem_to_reg  <= v_e1_m2r;
            id_ex1_d           <= v_e1_d;
            ex1_ex2_mem_to_reg <= v_e2_m2r;
            ex1_ex2_d          <= v_e2_d;
            ex2_mem_mem_to_reg <= v_mem_m2r;
            ex2_mem_d          <= v_mem_d;
            wait for 10 ns;

            rst_act := not v_rst;

            if (v_read_a = '1') and (
                ((v_e1_m2r  = '1') and (v_e1_d  = v_a)) or
                ((v_e2_m2r  = '1') and (v_e2_d  = v_a)) or
                ((v_mem_m2r = '1') and (v_mem_d = v_a))
            ) then
                lu_a := '1';
            else
                lu_a := '0';
            end if;

            if (v_read_b = '1') and (
                ((v_e1_m2r  = '1') and (v_e1_d  = v_b)) or
                ((v_e2_m2r  = '1') and (v_e2_d  = v_b)) or
                ((v_mem_m2r = '1') and (v_mem_d = v_b))
            ) then
                lu_b := '1';
            else
                lu_b := '0';
            end if;

            lu_stall        := lu_a or lu_b;
            ret_in_pipe     := v_cu_ret or v_e1_ret or v_e2_ret or v_mem_ret;
            exp_stall_id    := v_w8_imm32 or lu_stall;
            exp_redirect    := rst_act or v_mem_wb_ret or v_cond_jump or v_uncond_jc;
            exp_refetch     := (exp_stall_id or v_is_swp) and (not v_f2_invalid);
            exp_pc_f2_en    := not exp_refetch;
            exp_f2_flush_d  := exp_redirect or exp_refetch;
            exp_flush_if_id := (v_f2_invalid and (not v_is_swp)) or v_cond_jump or ret_in_pipe or v_mem_wb_ret or rst_act;
            exp_flush_id_e1 := exp_stall_id or v_cond_jump or v_hlt_halted or rst_act;
            exp_flush_e1_e2 := v_cond_jump or rst_act;
            exp_flush_e2_m  := rst_act;
            exp_flush_m_wb  := rst_act;

            ok := (stall_id        = exp_stall_id)
              and (redirect_active = exp_redirect)
              and (refetch         = exp_refetch)
              and (pc_f2_en        = exp_pc_f2_en)
              and (f2_flush_d      = exp_f2_flush_d)
              and (flush_if_id     = exp_flush_if_id)
              and (flush_id_ex1    = exp_flush_id_e1)
              and (flush_ex1_ex2   = exp_flush_e1_e2)
              and (flush_ex2_mem   = exp_flush_e2_m)
              and (flush_mem_wb    = exp_flush_m_wb);

            test_count := test_count + 1;
            if ok then
                report "[PASS] " & name severity note;
            else
                fail_count := fail_count + 1;
                report "[FAIL] " & name severity error;
                assert stall_id        = exp_stall_id    report "  stall_id mismatch: got "        & std_logic'image(stall_id)        & " exp " & std_logic'image(exp_stall_id)    severity error;
                assert redirect_active = exp_redirect    report "  redirect_active mismatch: got " & std_logic'image(redirect_active) & " exp " & std_logic'image(exp_redirect)    severity error;
                assert refetch         = exp_refetch     report "  refetch mismatch: got "         & std_logic'image(refetch)         & " exp " & std_logic'image(exp_refetch)     severity error;
                assert pc_f2_en        = exp_pc_f2_en    report "  pc_f2_en mismatch: got "        & std_logic'image(pc_f2_en)        & " exp " & std_logic'image(exp_pc_f2_en)    severity error;
                assert f2_flush_d      = exp_f2_flush_d  report "  f2_flush_d mismatch: got "      & std_logic'image(f2_flush_d)      & " exp " & std_logic'image(exp_f2_flush_d)  severity error;
                assert flush_if_id     = exp_flush_if_id report "  flush_if_id mismatch: got "     & std_logic'image(flush_if_id)     & " exp " & std_logic'image(exp_flush_if_id) severity error;
                assert flush_id_ex1    = exp_flush_id_e1 report "  flush_id_ex1 mismatch: got "    & std_logic'image(flush_id_ex1)    & " exp " & std_logic'image(exp_flush_id_e1) severity error;
                assert flush_ex1_ex2   = exp_flush_e1_e2 report "  flush_ex1_ex2 mismatch: got "   & std_logic'image(flush_ex1_ex2)   & " exp " & std_logic'image(exp_flush_e1_e2) severity error;
                assert flush_ex2_mem   = exp_flush_e2_m  report "  flush_ex2_mem mismatch: got "   & std_logic'image(flush_ex2_mem)   & " exp " & std_logic'image(exp_flush_e2_m)  severity error;
                assert flush_mem_wb    = exp_flush_m_wb  report "  flush_mem_wb mismatch: got "    & std_logic'image(flush_mem_wb)    & " exp " & std_logic'image(exp_flush_m_wb)  severity error;
            end if;
        end procedure;

        -- Explicit expected-value check helper for crystal-clear directed tests
        procedure assert_exact(
            name            : string;
            exp_stall_id    : std_logic;
            exp_redirect    : std_logic;
            exp_refetch     : std_logic;
            exp_pc_f2_en    : std_logic;
            exp_f2_flush_d  : std_logic;
            exp_flush_if_id : std_logic;
            exp_flush_id_e1 : std_logic;
            exp_flush_e1_e2 : std_logic;
            exp_flush_e2_m  : std_logic;
            exp_flush_m_wb  : std_logic
        ) is
        begin
            test_count := test_count + 1;
            if (stall_id        = exp_stall_id)
               and (redirect_active = exp_redirect)
               and (refetch         = exp_refetch)
               and (pc_f2_en        = exp_pc_f2_en)
               and (f2_flush_d      = exp_f2_flush_d)
               and (flush_if_id     = exp_flush_if_id)
               and (flush_id_ex1    = exp_flush_id_e1)
               and (flush_ex1_ex2   = exp_flush_e1_e2)
               and (flush_ex2_mem   = exp_flush_e2_m)
               and (flush_mem_wb    = exp_flush_m_wb) then
                report "[PASS] " & name severity note;
            else
                fail_count := fail_count + 1;
                report "[FAIL] " & name severity error;
            end if;
        end procedure;

        variable rnd : std_logic_vector(31 downto 0) := x"CAFEBABE";
    begin
        -- 1. Active-low reset (rst = '0')
        check_hdu("Active-low RST=0 (all others idle)",
                  '0', '0','0','0','0','0','0','0', '0','0','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("Active-low RST=0 explicit outputs",
                     '0', '1', '0', '1', '1', '1', '1', '1', '1', '1');

        -- 2. Idle (rst = '1', no hazards)
        check_hdu("Idle normal execution",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "001","010",'1','1', '0',"001", '0',"010", '0',"011");
        assert_exact("Idle explicit outputs",
                     '0', '0', '0', '1', '0', '0', '0', '0', '0', '0');

        -- 3. 3-stage LDD/POP Load-Use stalls on Port A and Port B
        check_hdu("Load-Use ID/EX1 -> Port A (f2_invalid=0)",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "011","000",'1','0', '1',"011", '0',"000", '0',"000");
        assert_exact("Load-Use ID/EX1 Port A explicit",
                     '1', '0', '1', '0', '1', '0', '1', '0', '0', '0');

        check_hdu("Load-Use EX1/EX2 -> Port A (f2_invalid=0)",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "100","000",'1','0', '0',"000", '1',"100", '0',"000");
        assert_exact("Load-Use EX1/EX2 Port A explicit",
                     '1', '0', '1', '0', '1', '0', '1', '0', '0', '0');

        check_hdu("Load-Use EX2/MEM -> Port A (f2_invalid=0)",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "101","000",'1','0', '0',"000", '0',"000", '1',"101");
        assert_exact("Load-Use EX2/MEM Port A explicit",
                     '1', '0', '1', '0', '1', '0', '1', '0', '0', '0');

        check_hdu("Load-Use ID/EX1 -> Port B (f2_invalid=0)",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "000","110",'0','1', '1',"110", '0',"000", '0',"000");
        assert_exact("Load-Use ID/EX1 Port B explicit",
                     '1', '0', '1', '0', '1', '0', '1', '0', '0', '0');

        check_hdu("Load-Use EX1/EX2 -> Port B (f2_invalid=0)",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "000","111",'0','1', '0',"000", '1',"111", '0',"000");
        assert_exact("Load-Use EX1/EX2 Port B explicit",
                     '1', '0', '1', '0', '1', '0', '1', '0', '0', '0');

        check_hdu("Load-Use EX2/MEM -> Port B (f2_invalid=1)",
                  '1', '1','0','0','0','0','0','0', '0','0','0','0',
                  "000","010",'0','1', '0',"000", '0',"000", '1',"010");
        assert_exact("Load-Use EX2/MEM Port B (f2_invalid=1) explicit",
                     '1', '0', '0', '1', '0', '1', '1', '0', '0', '0');

        -- 4. ReadA / ReadB R0 ("000") guard (no false stall on unused 000 fields)
        check_hdu("R0 guard: read_a=0, all stages load R0 -> NO stall",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "000","001",'0','1', '1',"000", '1',"000", '1',"000");
        assert_exact("R0 guard read_a=0 explicit",
                     '0', '0', '0', '1', '0', '0', '0', '0', '0', '0');

        check_hdu("R0 guard: read_b=0, all stages load R0 -> NO stall",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "001","000",'1','0', '1',"000", '1',"000", '1',"000");
        assert_exact("R0 guard read_b=0 explicit",
                     '0', '0', '0', '1', '0', '0', '0', '0', '0', '0');

        check_hdu("R0 real read: read_a=1, ID/EX1 loads R0 -> STALL",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "000","000",'1','0', '1',"000", '0',"000", '0',"000");
        assert_exact("R0 real read_a=1 explicit",
                     '1', '0', '1', '0', '1', '0', '1', '0', '0', '0');

        check_hdu("R0 real read: read_b=1, EX2/MEM loads R0 -> STALL",
                  '1', '0','0','0','0','0','0','0', '0','0','0','0',
                  "000","000",'0','1', '0',"000", '0',"000", '1',"000");
        assert_exact("R0 real read_b=1 explicit",
                     '1', '0', '1', '0', '1', '0', '1', '0', '0', '0');

        -- 5. W8_IMM32 -> Stall_ID -> Refetch & pc_f2_en
        check_hdu("W8_IMM32=1 with f2_invalid=1 (typical MemOP stall)",
                  '1', '1','1','0','0','0','0','0', '0','0','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("W8_IMM32=1 f2_invalid=1 explicit",
                     '1', '0', '0', '1', '0', '1', '1', '0', '0', '0');

        check_hdu("W8_IMM32=1 with f2_invalid=0 -> Refetch=1, pc_f2_en=0",
                  '1', '0','1','0','0','0','0','0', '0','0','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("W8_IMM32=1 f2_invalid=0 explicit",
                     '1', '0', '1', '0', '1', '0', '1', '0', '0', '0');

        -- 6. IS_SWP? with f2_invalid='0' vs f2_invalid='1' (preserving MOVS on Flush_IF_ID)
        check_hdu("IS_SWP=1 with f2_invalid=0 -> Refetch=1, pc_f2_en=0, Flush_IF_ID=0",
                  '1', '0','0','1','0','0','0','0', '0','0','0','0',
                  "000","010",'0','1', '0',"000", '0',"000", '0',"000");
        assert_exact("IS_SWP=1 f2_invalid=0 explicit",
                     '0', '0', '1', '0', '1', '0', '0', '0', '0', '0');

        check_hdu("IS_SWP=1 with f2_invalid=1 -> Refetch=0, pc_f2_en=1, Flush_IF_ID=0 (preserves MOVS)",
                  '1', '1','0','1','0','0','0','0', '0','0','0','0',
                  "000","010",'0','1', '0',"000", '0',"000", '0',"000");
        assert_exact("IS_SWP=1 f2_invalid=1 explicit",
                     '0', '0', '0', '1', '0', '0', '0', '0', '0', '0');

        -- 7. CondJump, UncondJumpCall, HLT_halted, MEM/WB.RET
        check_hdu("CondJump=1 -> Redirect + Flush F2/IF_ID/ID_EX1/EX1_EX2",
                  '1', '0','0','0','1','0','0','0', '0','0','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("CondJump=1 explicit",
                     '0', '1', '0', '1', '1', '1', '1', '1', '0', '0');

        check_hdu("UncondJumpCall=1 -> Redirect + F2_flush_d (IF_ID/EX1/EX2 preserved)",
                  '1', '0','0','0','0','1','0','0', '0','0','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("UncondJumpCall=1 explicit",
                     '0', '1', '0', '1', '1', '0', '0', '0', '0', '0');

        check_hdu("HLT_halted=1 -> Flush_ID_EX1=1 only",
                  '1', '0','0','0','0','0','1','0', '0','0','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("HLT_halted=1 explicit",
                     '0', '0', '0', '1', '0', '0', '1', '0', '0', '0');

        check_hdu("MEM/WB.RET=1 -> Redirect + F2_flush_d + Flush_IF_ID",
                  '1', '0','0','0','0','0','0','1', '0','0','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("MEM/WB.RET=1 explicit",
                     '0', '1', '0', '1', '1', '1', '0', '0', '0', '0');

        -- 8. HDU-only RET/RTI_in_pipe from all 4 sources
        check_hdu("RET/RTI_in_pipe source 1: cu_ret_rti=1",
                  '1', '0','0','0','0','0','0','0', '1','0','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("cu_ret_rti=1 explicit",
                     '0', '0', '0', '1', '0', '1', '0', '0', '0', '0');

        check_hdu("RET/RTI_in_pipe source 2: id_ex1_ret_rti=1",
                  '1', '0','0','0','0','0','0','0', '0','1','0','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("id_ex1_ret_rti=1 explicit",
                     '0', '0', '0', '1', '0', '1', '0', '0', '0', '0');

        check_hdu("RET/RTI_in_pipe source 3: ex1_ex2_ret_rti=1",
                  '1', '0','0','0','0','0','0','0', '0','0','1','0',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("ex1_ex2_ret_rti=1 explicit",
                     '0', '0', '0', '1', '0', '1', '0', '0', '0', '0');

        check_hdu("RET/RTI_in_pipe source 4: ex2_mem_ret_rti=1",
                  '1', '0','0','0','0','0','0','0', '0','0','0','1',
                  "000","000",'0','0', '0',"000", '0',"000", '0',"000");
        assert_exact("ex2_mem_ret_rti=1 explicit",
                     '0', '0', '0', '1', '0', '1', '0', '0', '0', '0');

        -- 9. Pseudo-random cross-check over combined interactions
        rand_loop : for i in 0 to 499 loop
            rnd := rnd xor (rnd(18 downto 0) & "0000000000000");
            rnd := rnd xor ("00000000000000000" & rnd(31 downto 17));
            rnd := rnd xor (rnd(26 downto 0) & "00000");

            check_hdu("random #" & integer'image(i),
                      rnd(0) or rnd(1),  -- rst='1' ~75% of the time, '0' ~25%
                      rnd(2), rnd(3), rnd(4), rnd(5), rnd(6), rnd(7), rnd(8),
                      rnd(9), rnd(10), rnd(11), rnd(12),
                      rnd(15 downto 13), rnd(18 downto 16), rnd(19), rnd(20),
                      rnd(21), rnd(24 downto 22),
                      rnd(25), rnd(28 downto 26),
                      rnd(29), rnd(31 downto 29));
        end loop rand_loop;

        report "hazard_detection_unit_tb finished: " & integer'image(test_count) & " checks, "
               & integer'image(fail_count) & " failures" severity note;
        assert fail_count = 0 report "HAZARD_DETECTION_UNIT TESTBENCH FAILED" severity failure;
        report "HAZARD_DETECTION_UNIT TESTBENCH PASSED" severity note;
        wait;
    end process stim;
end tb;
