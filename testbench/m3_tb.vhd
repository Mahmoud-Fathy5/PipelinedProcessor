library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Milestone 3 Self-Checking Testbench (VHDL-2008 external names for internal inspection)
-- Tests:
--   1. dut_br (mem/m3_branches.mem):
--      - Boot PC <= M[0] (0x020), SP=0xFFF, CCR="000", zero U/X
--      - JZ/JN/JC NOT taken (0-cycle penalty) & CCR preservation
--      - JZ/JN/JC TAKEN (3-cycle flush), D5 0-stall flag visibility & tested-flag clear only
--      - C2 early Decode JMP (forward & backward loop)
--      - C3 EX2 ConditionalJump overriding wrong-path JMP, CALL, HLT, OUT, ADD, SETC, STD
--   2. dut_cr (mem/m3_call_ret.mem):
--      - CALL (pushes zero-extended PC+2, SP-=1) & RET (C4 drain via RET/RTI_in_pipe, SP+=1)
--      - CALL into 1-word & 2-word callee (S1 + W8_IMM32)
--      - Nested CALL -> CALL -> RET -> RET with register args & PUSH/POP
--      - Wrong-path HLT/OUT/ADD/JMP after RET squashed by C4
--   3. dut_int (mem/m3_int_hwint_rti.mem):
--      - Vector table M[0..3], INT 0 (M[2]), INT 1 (M[3] + Retry_INT on STD MemoryOP), RTI
--      - CCR preserved on INT entry, clobbered in ISR, restored by RTI
--      - Async external HWINT (intr -> M[1]): normal ALU, C5 Word-2 block, C5 MemoryOP block,
--        C5 behind taken EX2 JC (flushed & auto-retried), C5 during RET drain (squashed & auto-retried),
--        and C5 while HLT is halted (stays frozen until reset)
entity m3_tb is
    generic(ENABLE_DYNAMIC_BP : boolean := true);
end entity m3_tb;

architecture tb of m3_tb is
    component processor is
        generic(
            INIT_FILE : string := "";
            ENABLE_DYNAMIC_BP : boolean := true;
            BP_INIT_STATE : std_logic_vector(1 downto 0) := "01"
        );
        port(
            clk      : in  std_logic;
            rst      : in  std_logic;
            intr     : in  std_logic;
            in_port  : in  std_logic_vector(31 downto 0);
            out_port : out std_logic_vector(31 downto 0)
        );
    end component processor;

    constant CLK_PERIOD : time := 20 ns;

    signal clk          : std_logic := '0';
    signal done         : boolean := false;
    signal fail_cnt     : integer := 0;
    signal xfail_cnt    : integer := 0;

    -- dut_br ports
    signal rst_br       : std_logic := '0';
    signal out_port_br  : std_logic_vector(31 downto 0);

    -- dut_cr ports
    signal rst_cr       : std_logic := '0';
    signal out_port_cr  : std_logic_vector(31 downto 0);

    -- dut_int ports
    signal rst_int      : std_logic := '0';
    signal intr_int     : std_logic := '0';
    signal out_port_int : std_logic_vector(31 downto 0);

    -- X-check enable flags
    signal xchk_br      : boolean := false;
    signal xchk_cr      : boolean := false;
    signal xchk_int     : boolean := false;

    function hex32(v : std_logic_vector(31 downto 0)) return string is
        constant HEX : string := "0123456789ABCDEF";
        variable res : string(1 to 8);
        variable nib : integer;
    begin
        for i in 0 to 7 loop
            if is_x(v(31 - i*4 downto 28 - i*4)) then
                res(i+1) := 'X';
            else
                nib := to_integer(unsigned(v(31 - i*4 downto 28 - i*4)));
                res(i+1) := HEX(nib + 1);
            end if;
        end loop;
        return res;
    end function;

    function hex12(v : std_logic_vector(11 downto 0)) return string is
        constant HEX : string := "0123456789ABCDEF";
        variable res : string(1 to 3);
        variable nib : integer;
    begin
        for i in 0 to 2 loop
            if is_x(v(11 - i*4 downto 8 - i*4)) then
                res(i+1) := 'X';
            else
                nib := to_integer(unsigned(v(11 - i*4 downto 8 - i*4)));
                res(i+1) := HEX(nib + 1);
            end if;
        end loop;
        return res;
    end function;

    function bin3(v : std_logic_vector(2 downto 0)) return string is
        variable res : string(1 to 3);
    begin
        for i in 0 to 2 loop
            if v(2 - i) = '1' then res(i+1) := '1';
            elsif v(2 - i) = '0' then res(i+1) := '0';
            else res(i+1) := 'X';
            end if;
        end loop;
        return res;
    end function;

begin

    dut_br : processor
        generic map(
            INIT_FILE => "mem/m3_branches.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP
        )
        port map(
            clk      => clk,
            rst      => rst_br,
            intr     => '0',
            in_port  => (others => '0'),
            out_port => out_port_br
        );

    dut_cr : processor
        generic map(
            INIT_FILE => "mem/m3_call_ret.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP
        )
        port map(
            clk      => clk,
            rst      => rst_cr,
            intr     => '0',
            in_port  => (others => '0'),
            out_port => out_port_cr
        );

    dut_int : processor
        generic map(
            INIT_FILE => "mem/m3_int_hwint_rti.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP
        )
        port map(
            clk      => clk,
            rst      => rst_int,
            intr     => intr_int,
            in_port  => (others => '0'),
            out_port => out_port_int
        );

    -- 50 MHz clock (20 ns period)
    clk_gen : process
    begin
        while not done loop
            clk <= '0'; wait for CLK_PERIOD / 2;
            clk <= '1'; wait for CLK_PERIOD / 2;
        end loop;
        wait;
    end process clk_gen;

    monitor_blk : block
        -- VHDL-2008 External Names: dut_br
        alias br_rst_eff         : std_logic is << signal .m3_tb.dut_br.rst_eff : std_logic >>;
        alias br_pc_f1           : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_br.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias br_sp_val          : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_br.sp_val : std_logic_vector(11 downto 0) >>;
        alias br_ccr_val         : std_logic_vector(2 downto 0) is << signal .m3_tb.dut_br.ccr_val : std_logic_vector(2 downto 0) >>;
        alias br_hlt_halted      : std_logic is << signal .m3_tb.dut_br.hlt_halted : std_logic >>;
        alias br_if_id_pc        : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_br.if_id_pc : std_logic_vector(11 downto 0) >>;
        alias br_id_ex1_ex1      : std_logic_vector(6 downto 0) is << signal .m3_tb.dut_br.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias br_ex1_ex2_pc      : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_br.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        alias br_ex1_ex2_ex2     : std_logic is << signal .m3_tb.dut_br.ex1_ex2_ex2 : std_logic >>;
        alias br_cond_jump_taken   : std_logic is << signal .m3_tb.dut_br.cond_jump_taken : std_logic >>;
        alias br_branch_mispredict : std_logic is << signal .m3_tb.dut_br.branch_mispredict : std_logic >>;
        alias br_uncond_jump     : std_logic is << signal .m3_tb.dut_br.uncond_jump_call : std_logic >>;
        alias br_cu_is_hlt       : std_logic is << signal .m3_tb.dut_br.cu_is_hlt : std_logic >>;
        alias br_flush_if_id     : std_logic is << signal .m3_tb.dut_br.flush_if_id : std_logic >>;
        alias br_flush_id_ex1    : std_logic is << signal .m3_tb.dut_br.flush_id_ex1 : std_logic >>;
        alias br_flush_ex1_ex2   : std_logic is << signal .m3_tb.dut_br.flush_ex1_ex2 : std_logic >>;
        alias br_mem_write_en    : std_logic is << signal .m3_tb.dut_br.mem_write_en : std_logic >>;

        -- VHDL-2008 External Names: dut_cr
        alias cr_rst_eff         : std_logic is << signal .m3_tb.dut_cr.rst_eff : std_logic >>;
        alias cr_pc_f1           : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_cr.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias cr_sp_val          : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_cr.sp_val : std_logic_vector(11 downto 0) >>;
        alias cr_ccr_val         : std_logic_vector(2 downto 0) is << signal .m3_tb.dut_cr.ccr_val : std_logic_vector(2 downto 0) >>;
        alias cr_hlt_halted      : std_logic is << signal .m3_tb.dut_cr.hlt_halted : std_logic >>;
        alias cr_if_id_pc        : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_cr.if_id_pc : std_logic_vector(11 downto 0) >>;
        alias cr_id_ex1_ex1      : std_logic_vector(6 downto 0) is << signal .m3_tb.dut_cr.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias cr_ex1_ex2_pc      : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_cr.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        signal cr_ex2_mem_pc     : std_logic_vector(11 downto 0) := (others => '0');
        alias cr_ex2_mem_m       : std_logic_vector(2 downto 0) is << signal .m3_tb.dut_cr.ex2_mem_m : std_logic_vector(2 downto 0) >>;
        alias cr_mem_wb_ret      : std_logic is << signal .m3_tb.dut_cr.mem_wb_ret_rti : std_logic >>;
        alias cr_ret_in_pipe     : std_logic is << signal .m3_tb.dut_cr.hdu_inst.ret_rti_in_pipe : std_logic >>;
        alias cr_flush_if_id     : std_logic is << signal .m3_tb.dut_cr.flush_if_id : std_logic >>;
        alias cr_w8_imm32        : std_logic is << signal .m3_tb.dut_cr.cu_w8_imm32 : std_logic >>;
        alias cr_mem_addr_muxed  : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_cr.mem_addr_muxed : std_logic_vector(11 downto 0) >>;
        alias cr_mem_write_en    : std_logic is << signal .m3_tb.dut_cr.mem_write_en : std_logic >>;
        alias cr_mem_store_data  : std_logic_vector(31 downto 0) is << signal .m3_tb.dut_cr.mem_store_data : std_logic_vector(31 downto 0) >>;

        -- VHDL-2008 External Names: dut_int
        alias int_rst_eff        : std_logic is << signal .m3_tb.dut_int.rst_eff : std_logic >>;
        alias int_pc_f1          : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_int.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias int_pc_f2          : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_int.pc_f2 : std_logic_vector(11 downto 0) >>;
        alias int_f2_flush       : std_logic is << signal .m3_tb.dut_int.f2_flush : std_logic >>;
        alias int_f2_invalid     : std_logic is << signal .m3_tb.dut_int.f2_invalid : std_logic >>;
        alias int_imm32_valid    : std_logic is << signal .m3_tb.dut_int.cu_imm32_valid : std_logic >>;
        alias int_w8_imm32       : std_logic is << signal .m3_tb.dut_int.cu_w8_imm32 : std_logic >>;
        alias int_sp_val         : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_int.sp_val : std_logic_vector(11 downto 0) >>;
        alias int_ccr_val        : std_logic_vector(2 downto 0) is << signal .m3_tb.dut_int.ccr_val : std_logic_vector(2 downto 0) >>;
        alias int_hlt_halted     : std_logic is << signal .m3_tb.dut_int.hlt_halted : std_logic >>;
        alias int_if_id_pc       : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_int.if_id_pc : std_logic_vector(11 downto 0) >>;
        alias int_id_ex1_pc      : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_int.id_ex1_pc : std_logic_vector(11 downto 0) >>;
        alias int_id_ex1_ex1     : std_logic_vector(6 downto 0) is << signal .m3_tb.dut_int.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias int_ex1_ex2_pc     : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_int.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        signal int_ex2_mem_pc    : std_logic_vector(11 downto 0) := (others => '0');
        alias int_ex2_mem_m      : std_logic_vector(2 downto 0) is << signal .m3_tb.dut_int.ex2_mem_m : std_logic_vector(2 downto 0) >>;
        alias int_ex2_mem_hwint  : std_logic is << signal .m3_tb.dut_int.ex2_mem_hwint : std_logic >>;
        alias int_mem_wb_ret     : std_logic is << signal .m3_tb.dut_int.mem_wb_ret_rti : std_logic >>;
        alias int_wb_rti         : std_logic is << signal .m3_tb.dut_int.wb_rti : std_logic >>;
        alias int_cond_jump       : std_logic is << signal .m3_tb.dut_int.cond_jump_taken : std_logic >>;
        alias int_bp_ex1ex2_taken : std_logic is << signal .m3_tb.dut_int.bp_ex1ex2_taken_q : std_logic >>;
        alias int_flush_if_id    : std_logic is << signal .m3_tb.dut_int.flush_if_id : std_logic >>;
        alias int_pending_q      : std_logic is << signal .m3_tb.dut_int.int_inst.pending_q : std_logic >>;
        alias int_inject_hwint   : std_logic is << signal .m3_tb.dut_int.inject_hwint : std_logic >>;
        alias int_is_int         : std_logic is << signal .m3_tb.dut_int.is_int : std_logic >>;
        alias int_ret_in_pipe    : std_logic is << signal .m3_tb.dut_int.hdu_inst.ret_rti_in_pipe : std_logic >>;
        alias int_mem_addr_muxed : std_logic_vector(11 downto 0) is << signal .m3_tb.dut_int.mem_addr_muxed : std_logic_vector(11 downto 0) >>;
        alias int_mem_write_en   : std_logic is << signal .m3_tb.dut_int.mem_write_en : std_logic >>;
        alias int_mem_store_data : std_logic_vector(31 downto 0) is << signal .m3_tb.dut_int.mem_store_data : std_logic_vector(31 downto 0) >>;
        alias int_wb_reg_write   : std_logic is << signal .m3_tb.dut_int.wb_reg_write : std_logic >>;
    begin

        -- Mirror removed ex2_mem_pc pipeline stage inside TB monitor
        ex2_mem_pc_trk : process(clk)
        begin
            if rising_edge(clk) then
                cr_ex2_mem_pc  <= cr_ex1_ex2_pc;
                int_ex2_mem_pc <= int_ex1_ex2_pc;
            end if;
        end process ex2_mem_pc_trk;

        -- Continuous U/X monitor after reset
        x_monitor : process(clk)
        begin
            if rising_edge(clk) or falling_edge(clk) then
                if xchk_br then
                    if is_x(out_port_br) or is_x(br_pc_f1) or is_x(br_sp_val) or
                       is_x(br_ccr_val) or is_x(br_hlt_halted) or is_x(br_cond_jump_taken) then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_br U/X detected after reset" severity error;
                    end if;
                    if br_mem_write_en = '1' then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_br unexpected mem_write_en=1 (wrong-path CALL/STD?)" severity error;
                    end if;
                end if;
                if xchk_cr then
                    if is_x(out_port_cr) or is_x(cr_pc_f1) or is_x(cr_sp_val) or
                       is_x(cr_ccr_val) or is_x(cr_hlt_halted) or is_x(cr_mem_addr_muxed) or
                       is_x(cr_mem_store_data) then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_cr U/X detected after reset" severity error;
                    end if;
                end if;
                if xchk_int then
                    if is_x(out_port_int) or is_x(int_pc_f1) or is_x(int_sp_val) or
                       is_x(int_ccr_val) or is_x(int_hlt_halted) or is_x(int_pending_q) or
                       is_x(int_inject_hwint) or is_x(int_is_int) or
                       is_x(int_mem_addr_muxed) or is_x(int_mem_store_data) then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_int U/X detected after reset" severity error;
                    end if;
                end if;
            end if;
        end process x_monitor;

        stim : process
            variable prev_fails     : integer := 0;
            variable saw_hlt        : boolean;
            variable cycles         : integer;
            variable was_out        : boolean;
            variable out_cnt        : integer;

            -- dut_br tracking
            variable nt_checks      : integer := 0;
            variable tk_checks      : integer := 0;
            variable c2_loop_jmps   : integer := 0;
            variable c3_loop_ovr    : integer := 0;
            variable prev_br_ex2_pc : std_logic_vector(11 downto 0) := (others => '0');
            variable prev_br_ex2_en : std_logic := '0';
            variable prev_br_misp   : std_logic := '0';
            variable saw_c2_fwd     : boolean := false;
            variable saw_c3_jmp     : boolean := false;
            variable saw_c3_call    : boolean := false;
            variable saw_c3_hlt     : boolean := false;

            -- dut_cr tracking
            variable wr_checks      : integer := 0;
            variable ret_wb_cnt     : integer := 0;
            variable ret_drain_cnt  : integer := 0;
            variable saw_s1_2w      : boolean := false;
            variable saw_ret_ccr    : boolean := false;

            -- dut_int tracking
            variable saw_int0_wr    : boolean := false;
            variable saw_int0_entry : boolean := false;
            variable saw_int0_rti   : boolean := false;
            variable saw_int1_retry : boolean := false;
            variable saw_int1_wr    : boolean := false;
            variable saw_int1_entry : boolean := false;
            variable saw_int1_rti   : boolean := false;
            variable saw_hw1_wr     : boolean := false;
            variable saw_hw2_block  : boolean := false;
            variable saw_hw2_inj    : boolean := false;
            variable saw_hw3_block  : boolean := false;
            variable saw_hw3_inj    : boolean := false;
            variable saw_hw4_inj        : boolean := false;
            variable saw_hw4_flush      : boolean := false;
            variable saw_hw4_retry      : boolean := false;
            variable saw_hw4_pred_taken : boolean := false;
            variable saw_hw5_squash : boolean := false;
            variable saw_hw5_retry  : boolean := false;
            variable hw_wr_cnt      : integer := 0;
            variable hw1_armed      : boolean := false;
            variable hw2_armed      : boolean := false;
            variable hw3_armed      : boolean := false;
            variable hw4_armed      : boolean := false;
            variable hw5_armed      : boolean := false;

            procedure tick is
            begin
                wait until rising_edge(clk);
                wait for 1 ns;
            end procedure;

            procedure check_slv32(name : string; got, exp : std_logic_vector(31 downto 0)) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " got=0x" & hex32(got) & " exp=0x" & hex32(exp) severity error;
                end if;
            end procedure;

            procedure check_slv12(name : string; got, exp : std_logic_vector(11 downto 0)) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " got=0x" & hex12(got) & " exp=0x" & hex12(exp) severity error;
                end if;
            end procedure;

            procedure check_ccr(name : string; got, exp : std_logic_vector(2 downto 0)) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " CCR got=" & bin3(got) & " exp=" & bin3(exp) severity error;
                end if;
            end procedure;

            procedure check_int(name : string; got, exp : integer) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " got=" & integer'image(got) & " exp=" & integer'image(exp) severity error;
                end if;
            end procedure;

            procedure check_bit(name : string; got, exp : std_logic) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " got=" & std_logic'image(got) & " exp=" & std_logic'image(exp) severity error;
                end if;
            end procedure;

        begin
            -- ================================================================
            -- PHASE 1: dut_br (mem/m3_branches.mem)
            -- ================================================================
            rst_br  <= '0';
            rst_cr  <= '0';
            rst_int <= '0';
            intr_int <= '0';
            wait for 1 ns;
            tick;
            tick;
            rst_br <= '1';
            wait for 1 ns;
            tick; -- Wait_M0 -> Load_PC
            tick; -- Load_PC -> RUN
            check_bit("dut_br RUN rst_eff", br_rst_eff, '0');
            xchk_br <= true;

            check_slv12("dut_br boot PC",  br_pc_f1,   x"020");
            check_slv12("dut_br boot SP",  br_sp_val,  x"FFF");
            check_ccr  ("dut_br boot CCR", br_ccr_val, "000");
            report "[PASS] dut_br boot PC <= M[0] = 0x020 & zero U/X" severity note;

            saw_hlt := false;
            cycles  := 0;
            out_cnt := 0;

            while not saw_hlt and cycles < 250 loop
                -- Pre-edge checks in EX2 / Decode
                if br_ex1_ex2_ex2 = '1' then
                    case br_ex1_ex2_pc is
                        -- Not-taken branches: 0-cycle penalty
                        when x"025" | x"027" | x"029" | x"02E" | x"030" | x"033" | x"039" | x"03B" =>
                            check_bit("NT branch cond_jump_taken", br_cond_jump_taken, '0');
                            check_bit("NT branch flush_ex1_ex2", br_flush_ex1_ex2, '0');
                            nt_checks := nt_checks + 1;

                        -- Taken branches: 3-cycle flush & C3 override checks
                        when x"03F" =>
                            check_bit("0x03F JZ taken", br_cond_jump_taken, '1');
                            check_bit("0x03F C3 flush_if_id", br_flush_if_id, '1');
                            check_bit("0x03F C3 flush_id_ex1", br_flush_id_ex1, '1');
                            check_bit("0x03F C3 flush_ex1_ex2", br_flush_ex1_ex2, '1');
                            check_bit("0x03F C3 overrides ID JMP", br_uncond_jump, '1');
                            saw_c3_jmp := true;
                            tk_checks := tk_checks + 1;

                        when x"044" =>
                            check_bit("0x044 JC taken", br_cond_jump_taken, '1');
                            check_bit("0x044 C3 overrides ID CALL", br_uncond_jump, '1');
                            saw_c3_call := true;
                            tk_checks := tk_checks + 1;

                        when x"04D" =>
                            check_bit("0x04D JN taken", br_cond_jump_taken, '1');
                            if br_branch_mispredict = '1' then
                                check_bit("0x04D C3 blocks ID HLT", br_cu_is_hlt, '1');
                            end if;
                            saw_c3_hlt := true;
                            tk_checks := tk_checks + 1;

                        when x"052" | x"05C" | x"061" | x"066" | x"06A" | x"06F" | x"078" | x"07C" =>
                            check_bit("Taken branch cond_jump_taken", br_cond_jump_taken, '1');
                            check_bit("Taken branch flush_ex1_ex2", br_flush_ex1_ex2, br_branch_mispredict);
                            tk_checks := tk_checks + 1;

                        when x"086" =>
                            -- JZ loop_done: not taken twice, taken on 3rd iter
                            if br_cond_jump_taken = '1' then
                                tk_checks := tk_checks + 1;
                            else
                                nt_checks := nt_checks + 1;
                            end if;
                        when others => null;
                    end case;
                end if;

                if br_uncond_jump = '1' and br_if_id_pc = x"088" then
                    if br_cond_jump_taken = '0' then
                        c2_loop_jmps := c2_loop_jmps + 1;
                    else
                        c3_loop_ovr := c3_loop_ovr + 1;
                    end if;
                elsif br_uncond_jump = '1' and br_if_id_pc = x"08C" then
                    saw_c2_fwd := true;
                end if;

                prev_br_ex2_pc := br_ex1_ex2_pc;
                prev_br_ex2_en := br_ex1_ex2_ex2;
                prev_br_misp   := br_branch_mispredict;
                was_out := (br_id_ex1_ex1(4) = '1') and (br_cond_jump_taken = '0');
                tick;
                cycles := cycles + 1;

                if br_hlt_halted = '1' then
                    saw_hlt := true;
                end if;

                if was_out then
                    out_cnt := out_cnt + 1;
                    case out_cnt is
                        when 1 => check_slv32("dut_br OUT 1 (R3=9)", out_port_br, x"00000009");
                        when 2 => check_slv32("dut_br OUT 2 (R4=-1)", out_port_br, x"FFFFFFFF");
                        when 3 => check_slv32("dut_br OUT 3 (loop R3=3)", out_port_br, x"00000003");
                        when 4 => check_slv32("dut_br OUT 4 (final R1=5)", out_port_br, x"00000005");
                        when 5 => check_slv32("dut_br OUT 5 (final R3=3)", out_port_br, x"00000003");
                        when 6 => check_slv32("dut_br OUT 6 (final R5=0)", out_port_br, x"00000000");
                        when others =>
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] dut_br unexpected extra OUT #" & integer'image(out_cnt)
                                   & " val=0x" & hex32(out_port_br) severity error;
                    end case;
                end if;

                if not saw_hlt and prev_br_ex2_en = '1' then
                    -- Post-edge CCR & PC checks (right after branch finishes EX2)
                    case prev_br_ex2_pc is
                        when x"02E" => check_ccr("0x02E NT JZ pres C=1", br_ccr_val, "100");
                        when x"030" => check_ccr("0x030 NT JN pres C=1", br_ccr_val, "100");
                        when x"033" => check_ccr("0x033 NT JN pres Z/C", br_ccr_val, "101");
                        when x"039" => check_ccr("0x039 NT JZ pres N=1", br_ccr_val, "010");
                        when x"03B" => check_ccr("0x03B NT JC pres N=1", br_ccr_val, "010");
                        when x"03F" => check_ccr("0x03F JZ clears Z, pres C=1", br_ccr_val, "100");
                                       check_slv12("0x03F JZ target PC", br_pc_f1, x"044");
                        when x"044" => check_ccr("0x044 JC clears C", br_ccr_val, "000");
                                       check_slv12("0x044 JC target PC", br_pc_f1, x"049");
                        when x"04D" => check_ccr("0x04D JN clears N, pres C=1", br_ccr_val, "100");
                                       if prev_br_misp = '1' then
                                           check_slv12("0x04D JN target PC", br_pc_f1, x"052");
                                       end if;
                        when x"052" => check_ccr("0x052 JC clears C", br_ccr_val, "000");
                        when x"05C" => check_ccr("0x05C JC clears C, pres N=1", br_ccr_val, "010");
                        when x"061" => check_ccr("0x061 JN clears N", br_ccr_val, "000");
                        when x"066" => check_ccr("0x066 JC clears C, pres Z=1", br_ccr_val, "001");
                        when x"06A" => check_ccr("0x06A JZ clears Z", br_ccr_val, "000");
                        when x"06F" => check_ccr("0x06F SETC->JC clears C", br_ccr_val, "000");
                        when x"078" => check_ccr("0x078 ADD->JC clears C, pres Z=1", br_ccr_val, "001");
                        when x"07C" => check_ccr("0x07C JZ clears Z", br_ccr_val, "000");
                        when others => null;
                    end case;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_br did not reach HLT within 250 cycles" severity error;
            end if;
            for i in 1 to 6 loop
                was_out := (br_id_ex1_ex1(4) = '1') and (br_cond_jump_taken = '0');
                tick;
                if was_out then
                    out_cnt := out_cnt + 1;
                    if out_cnt = 6 then
                        check_slv32("dut_br OUT 6 drain (R5=0)", out_port_br, x"00000000");
                    end if;
                end if;
            end loop;

            check_int("dut_br NT branch count", nt_checks, 10);
            check_int("dut_br Taken branch count", tk_checks, 12);
            check_int("dut_br C2 loop JMP count", c2_loop_jmps, 2);
            check_int("dut_br C3 loop exit override", c3_loop_ovr, 1);
            check_int("dut_br OUT count", out_cnt, 6);
            if not (saw_c2_fwd and saw_c3_jmp and saw_c3_call and saw_c3_hlt) then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_br missed C2/C3 override event" severity error;
            end if;
            check_slv12("dut_br Final SP", br_sp_val, x"FFF");
            check_slv32("dut_br Drained OUT (R5=0)", out_port_br, x"00000000");
            wait for 1 ns;
            if fail_cnt + xfail_cnt = prev_fails then
                report "[PASS] dut_br (JZ/JN/JC NT & Taken, D5 flag clear/0-stall, C2 JMP, C3 overrides) verified" severity note;
            end if;
            prev_fails := fail_cnt + xfail_cnt;

            -- ================================================================
            -- PHASE 2: dut_cr (mem/m3_call_ret.mem)
            -- ================================================================
            xchk_br <= false;
            rst_cr  <= '1';
            wait for 1 ns;
            tick; -- Wait_M0 -> Load_PC
            tick; -- Load_PC -> RUN
            check_bit("dut_cr RUN rst_eff", cr_rst_eff, '0');
            xchk_cr <= true;

            check_slv12("dut_cr boot PC",  cr_pc_f1,   x"020");
            check_slv12("dut_cr boot SP",  cr_sp_val,  x"FFF");
            check_ccr  ("dut_cr boot CCR", cr_ccr_val, "000");
            report "[PASS] dut_cr boot PC <= M[0] = 0x020 & zero U/X" severity note;

            saw_hlt := false;
            cycles  := 0;
            out_cnt := 0;

            while not saw_hlt and cycles < 250 loop
                -- Pre-edge checks in MEM / WB / IF-ID
                if cr_ex2_mem_m /= "000" then
                    case cr_ex2_mem_pc is
                        when x"02B" =>
                            check_bit("0x02B CALL1 we", cr_mem_write_en, '1');
                            check_slv12("0x02B CALL1 addr", cr_mem_addr_muxed, x"FFF");
                            check_slv32("0x02B CALL1 data (PC+2)", cr_mem_store_data, x"0000002D");
                            wr_checks := wr_checks + 1;
                        when x"02F" =>
                            check_bit("0x02F CALL2 we", cr_mem_write_en, '1');
                            check_slv12("0x02F CALL2 addr", cr_mem_addr_muxed, x"FFF");
                            check_slv32("0x02F CALL2 data (PC+2)", cr_mem_store_data, x"00000031");
                            wr_checks := wr_checks + 1;
                        when x"034" =>
                            check_slv12("0x034 PUSH R6 addr", cr_mem_addr_muxed, x"FFF");
                            check_slv32("0x034 PUSH R6 data", cr_mem_store_data, x"00000007");
                            wr_checks := wr_checks + 1;
                        when x"035" =>
                            check_slv12("0x035 CALL outer addr", cr_mem_addr_muxed, x"FFE");
                            check_slv32("0x035 CALL outer data", cr_mem_store_data, x"00000037");
                            wr_checks := wr_checks + 1;
                        when x"04C" =>
                            check_slv12("0x04C PUSH R4 addr", cr_mem_addr_muxed, x"FFD");
                            check_slv32("0x04C PUSH R4 data", cr_mem_store_data, x"AAAAAAAA");
                            wr_checks := wr_checks + 1;
                        when x"050" =>
                            check_slv12("0x050 CALL inner addr", cr_mem_addr_muxed, x"FFC");
                            check_slv32("0x050 CALL inner data", cr_mem_store_data, x"00000052");
                            wr_checks := wr_checks + 1;
                        when x"05A" =>
                            check_slv12("0x05A PUSH R5 addr", cr_mem_addr_muxed, x"FFB");
                            check_slv32("0x05A PUSH R5 data", cr_mem_store_data, x"BBBBBBBB");
                            wr_checks := wr_checks + 1;
                        when others => null;
                    end case;
                end if;

                if cr_w8_imm32 = '1' and cr_if_id_pc = x"045" then
                    saw_s1_2w := true;
                end if;
                if cr_ret_in_pipe = '1' then
                    check_bit("C4 ret_rti_in_pipe -> flush_if_id", cr_flush_if_id, '1');
                    ret_drain_cnt := ret_drain_cnt + 1;
                end if;
                if cr_mem_wb_ret = '1' then
                    ret_wb_cnt := ret_wb_cnt + 1;
                end if;

                was_out := (cr_id_ex1_ex1(4) = '1');
                tick;
                cycles := cycles + 1;

                if cr_hlt_halted = '1' then
                    saw_hlt := true;
                end if;

                if was_out then
                    out_cnt := out_cnt + 1;
                    case out_cnt is
                        when 1 => check_slv32("dut_cr OUT 1 (leaf_add=30)", out_port_cr, x"0000001E");
                        when 2 => check_slv32("dut_cr OUT 2 (two_word=0x12345678)", out_port_cr, x"12345678");
                                  check_ccr("0x031 CCR pres across CALL/RET", cr_ccr_val, "100");
                                  saw_ret_ccr := true;
                        when 3 => check_slv32("dut_cr OUT 3 (nested=167)", out_port_cr, x"000000A7");
                        when 4 => check_slv32("dut_cr OUT 4 (R4=0xAAAAAAAA)", out_port_cr, x"AAAAAAAA");
                        when 5 => check_slv32("dut_cr OUT 5 (R5=0xBBBBBBBB)", out_port_cr, x"BBBBBBBB");
                        when 6 => check_slv32("dut_cr OUT 6 (R6=7)", out_port_cr, x"00000007");
                        when others =>
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] dut_cr unexpected extra OUT #" & integer'image(out_cnt) severity error;
                    end case;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_cr did not reach HLT within 250 cycles" severity error;
            end if;
            for i in 1 to 6 loop
                was_out := (cr_id_ex1_ex1(4) = '1');
                tick;
                if was_out then
                    out_cnt := out_cnt + 1;
                    if out_cnt = 6 then
                        check_slv32("dut_cr OUT 6 drain (R6=7)", out_port_cr, x"00000007");
                    end if;
                end if;
            end loop;

            check_int("dut_cr stack write checks", wr_checks, 7);
            check_int("dut_cr RET WB count", ret_wb_cnt, 4);
            check_int("dut_cr C4 RET drain cycles", ret_drain_cnt, 16);
            check_int("dut_cr OUT count", out_cnt, 6);
            if not saw_s1_2w then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_cr missed S1 W8_IMM32 on CALL->LDM" severity error;
            end if;
            if not saw_ret_ccr then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_cr missed CCR check after CALL/RET" severity error;
            end if;
            check_slv12("dut_cr Final SP", cr_sp_val, x"FFF");
            check_slv32("dut_cr Drained OUT (R6=7)", out_port_cr, x"00000007");
            wait for 1 ns;
            if fail_cnt + xfail_cnt = prev_fails then
                report "[PASS] dut_cr (CALL/RET, nested CALL, C4 drain, S1 2-word callee) verified" severity note;
            end if;
            prev_fails := fail_cnt + xfail_cnt;

            -- ================================================================
            -- PHASE 3: dut_int (mem/m3_int_hwint_rti.mem)
            -- ================================================================
            xchk_cr <= false;
            rst_int <= '1';
            wait for 1 ns;
            tick; -- Wait_M0 -> Load_PC
            tick; -- Load_PC -> RUN
            check_bit("dut_int RUN rst_eff", int_rst_eff, '0');
            xchk_int <= true;

            check_slv12("dut_int boot PC",  int_pc_f1,   x"020");
            check_slv12("dut_int boot SP",  int_sp_val,  x"FFF");
            check_ccr  ("dut_int boot CCR", int_ccr_val, "000");
            report "[PASS] dut_int boot PC <= M[0] = 0x020 & zero U/X" severity note;

            saw_hlt := false;
            cycles  := 0;
            out_cnt := 0;

            while not saw_hlt and cycles < 400 loop
                -- Drive async external HWINT (intr_int) at targeted pipeline windows
                intr_int <= '0';
                if not hw1_armed and int_if_id_pc = x"046" then
                    intr_int <= '1';
                    hw1_armed := true;
                elsif not hw2_armed and int_pc_f2 = x"052" and int_f2_flush = '0' then
                    intr_int <= '1';
                    hw2_armed := true;
                elsif not hw3_armed and int_ex2_mem_pc = x"05B" and int_ex2_mem_m /= "000" then
                    intr_int <= '1';
                    hw3_armed := true;
                elsif not hw4_armed and int_if_id_pc = x"066" and int_imm32_valid = '1' then
                    intr_int <= '1';
                    hw4_armed := true;
                elsif not hw5_armed and int_if_id_pc = x"07E" then
                    intr_int <= '1';
                    hw5_armed := true;
                end if;

                -- Pre-edge checks
                if int_w8_imm32 = '1' and int_if_id_pc = x"03A" then
                    saw_int1_retry := true;
                end if;

                -- Check INT0 / INT1 / HWINT stack pushes in EX2/MEM
                if int_ex2_mem_m /= "000" then
                    if int_ex2_mem_pc = x"02C" then
                        check_bit("0x02C INT0 we", int_mem_write_en, '1');
                        check_slv12("0x02C INT0 addr", int_mem_addr_muxed, x"FFF");
                        check_slv32("0x02C INT0 data {110, 0x02D}", int_mem_store_data, x"C000002D");
                        saw_int0_wr := true;
                    elsif int_ex2_mem_pc = x"03A" then
                        check_bit("0x03A INT1 we", int_mem_write_en, '1');
                        check_slv12("0x03A INT1 addr", int_mem_addr_muxed, x"FFF");
                        check_slv32("0x03A INT1 data {101, 0x03B}", int_mem_store_data, x"A000003B");
                        saw_int1_wr := true;
                    elsif int_ex2_mem_hwint = '1' then
                        hw_wr_cnt := hw_wr_cnt + 1;
                        case hw_wr_cnt is
                            when 1 =>
                                check_slv12("HWINT1 addr", int_mem_addr_muxed, x"FFF");
                                check_slv32("HWINT1 data {110, 0x048}", int_mem_store_data, x"C0000048");
                                saw_hw1_wr := true;
                            when 2 =>
                                check_slv12("HWINT2 addr", int_mem_addr_muxed, x"FFF");
                                check_slv32("HWINT2 data {100, 0x054}", int_mem_store_data, x"80000054");
                            when 3 =>
                                check_slv12("HWINT3 addr", int_mem_addr_muxed, x"FFE");
                                check_slv32("HWINT3 data {110, 0x060}", int_mem_store_data, x"C0000060");
                            when 4 =>
                                check_slv12("HWINT4 addr", int_mem_addr_muxed, x"FFF");
                                check_slv32("HWINT4 data {010, 0x06A}", int_mem_store_data, x"4000006A");
                            when 5 =>
                                check_slv12("HWINT5 addr", int_mem_addr_muxed, x"FFF");
                                check_slv32("HWINT5 data {010, 0x06E}", int_mem_store_data, x"4000006E");
                            when others =>
                                fail_cnt <= fail_cnt + 1;
                                report "[FAIL] unexpected HWINT commit #" & integer'image(hw_wr_cnt) severity error;
                        end case;
                    end if;
                end if;

                -- Check C5 HWINT gates before edge
                -- Case 2: Word 2 in F2 blocks inject_hwint
                if hw2_armed and not saw_hw2_block and int_if_id_pc = x"052" and int_imm32_valid = '1' then
                    check_bit("C5 HWINT2 pending_q", int_pending_q, '1');
                    check_bit("C5 HWINT2 blocked by imm32_valid", int_inject_hwint, '0');
                    saw_hw2_block := true;
                elsif saw_hw2_block and not saw_hw2_inj and int_inject_hwint = '1' then
                    check_slv12("C5 HWINT2 injects at 0x054", int_pc_f2, x"054");
                    saw_hw2_inj := true;
                end if;

                -- Case 3: f2_invalid=1 blocks inject_hwint
                if hw3_armed and not saw_hw3_block and int_pending_q = '1' and int_f2_invalid = '1' then
                    check_bit("C5 HWINT3 blocked by f2_invalid", int_inject_hwint, '0');
                    saw_hw3_block := true;
                elsif saw_hw3_block and not saw_hw3_inj and int_inject_hwint = '1' then
                    check_slv12("C5 HWINT3 injects at 0x060", int_pc_f2, x"060");
                    saw_hw3_inj := true;
                end if;

                -- Case 4: HWINT injected behind JC -> overridden & flushed by EX2 JC -> auto-retries at 0x06A
                if hw4_armed and not saw_hw4_inj and int_id_ex1_pc = x"066" and int_inject_hwint = '1' then
                    check_slv12("C5 HWINT4 speculative slot 0x068", int_pc_f2, x"068");
                    saw_hw4_inj := true;
                elsif saw_hw4_inj and not saw_hw4_flush and int_ex1_ex2_pc = x"066" and int_cond_jump = '1' then
                    check_bit("C5 HWINT4 EX2 JC flushes IF/ID", int_flush_if_id, '1');
                    check_bit("C5 HWINT4 EX2/MEM.HWINT stays 0", int_ex2_mem_hwint, '0');
                    check_bit("C5 HWINT4 pending_q stays 1", int_pending_q, '1');
                    saw_hw4_flush := true;
                elsif saw_hw4_flush and not saw_hw4_retry and int_inject_hwint = '1' and int_flush_if_id = '0' then
                    check_slv12("C5 HWINT4 auto-retries at 0x06A", int_pc_f2, x"06A");
                    saw_hw4_retry := true;
                end if;
                if hw4_armed and not saw_hw4_pred_taken and int_ex1_ex2_pc = x"066" and
                   int_cond_jump = '1' and int_bp_ex1ex2_taken = '1' then
                    saw_hw4_pred_taken := true;
                end if;

                -- Case 5: HWINT during RET drain -> squashed at Mux[Z-82] -> auto-retries at 0x06E
                if hw5_armed and not saw_hw5_squash and int_ret_in_pipe = '1' and int_pending_q = '1' and int_f2_invalid = '0' then
                    check_bit("C5 HWINT5 Mux[Z-82] squashes is_int=0", int_is_int, '0');
                    check_bit("C5 HWINT5 pending_q stays 1", int_pending_q, '1');
                    saw_hw5_squash := true;
                elsif saw_hw5_squash and not saw_hw5_retry and int_inject_hwint = '1' and int_flush_if_id = '0' then
                    check_slv12("C5 HWINT5 auto-retries at 0x06E", int_pc_f2, x"06E");
                    saw_hw5_retry := true;
                end if;

                -- Check INT0 / INT1 entry CCR (before ISR modifies flags) & RTI restores
                if int_ex1_ex2_pc = x"140" and not saw_int0_entry then
                    check_ccr("0x140 INT0 entry preserves CCR=110", int_ccr_val, "110");
                    saw_int0_entry := true;
                elsif int_ex1_ex2_pc = x"180" and not saw_int1_entry then
                    check_ccr("0x180 INT1 entry preserves CCR=101", int_ccr_val, "101");
                    saw_int1_entry := true;
                end if;

                was_out := (int_id_ex1_ex1(4) = '1');
                tick;
                cycles := cycles + 1;

                if int_hlt_halted = '1' then
                    saw_hlt := true;
                end if;

                if was_out then
                    out_cnt := out_cnt + 1;
                    case out_cnt is
                        when 1 => check_slv32("dut_int OUT 1 (HWINT #1)", out_port_int, x"00000001");
                        when 2 => check_slv32("dut_int OUT 2 (HWINT #2)", out_port_int, x"00000002");
                        when 3 => check_slv32("dut_int OUT 3 (HWINT #3)", out_port_int, x"00000003");
                        when 4 => check_slv32("dut_int OUT 4 (HWINT #4)", out_port_int, x"00000004");
                        when 5 => check_slv32("dut_int OUT 5 (HWINT #5)", out_port_int, x"00000005");
                        when 6 => check_slv32("dut_int OUT 6 (R1=0x12)",  out_port_int, x"00000012");
                        when 7 => check_slv32("dut_int OUT 7 (R2=0x2A)",  out_port_int, x"0000002A");
                        when 8 => check_slv32("dut_int OUT 8 (R5=0xABCD1237)", out_port_int, x"ABCD1237");
                        when 9 => check_slv32("dut_int OUT 9 (R7=5)",     out_port_int, x"00000005");
                        when others =>
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] dut_int unexpected extra OUT #" & integer'image(out_cnt)
                                   & " val=0x" & hex32(out_port_int) severity error;
                    end case;
                end if;

                -- Post-edge RTI restore check (1 cycle after MEM/WB.RTI=1)
                if int_ex1_ex2_pc = x"02D" and not saw_int0_rti then
                    check_ccr("INT0 RTI restored CCR=110", int_ccr_val, "110");
                    saw_int0_rti := true;
                elsif int_ex1_ex2_pc = x"03B" and not saw_int1_rti then
                    check_ccr("INT1 RTI restored CCR=101", int_ccr_val, "101");
                    saw_int1_rti := true;
                end if;
            end loop;

            intr_int <= '0';
            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_int did not reach HLT within 400 cycles" severity error;
            end if;
            for i in 1 to 6 loop
                was_out := (int_id_ex1_ex1(4) = '1');
                tick;
                if was_out then
                    out_cnt := out_cnt + 1;
                    if out_cnt = 9 then
                        check_slv32("dut_int OUT 9 drain (R7=5)", out_port_int, x"00000005");
                    end if;
                end if;
            end loop;

            check_int("dut_int HWINT commit count", hw_wr_cnt, 5);
            check_int("dut_int OUT count", out_cnt, 9);
            check_slv12("dut_int Final SP", int_sp_val, x"FFF");
            check_slv32("dut_int Drained OUT (R7=5)", out_port_int, x"00000005");

            if not (saw_int0_wr and saw_int0_entry and saw_int0_rti and
                    saw_int1_retry and saw_int1_wr and saw_int1_entry and saw_int1_rti and
                    saw_hw1_wr and saw_hw2_block and saw_hw2_inj and
                    saw_hw3_block and saw_hw3_inj and
                    ((saw_hw4_inj and saw_hw4_flush and saw_hw4_retry) or saw_hw4_pred_taken) and
                    saw_hw5_squash and saw_hw5_retry) then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_int missed one or more INT/HWINT/C5 checkpoints" severity error;
            end if;

            -- Case 6: C5 HWINT arriving while HLT is halted (must NOT wake CPU!)
            intr_int <= '1';
            tick;
            tick;
            intr_int <= '0';
            wait for 1 ns;
            check_bit("C5 HWINT while HLT: pending_q=1", int_pending_q, '1');
            check_bit("C5 HWINT while HLT: inject_hwint=0", int_inject_hwint, '0');
            for i in 1 to 25 loop
                tick;
                check_bit("C5 HWINT while HLT: hlt_halted stays 1", int_hlt_halted, '1');
                check_bit("C5 HWINT while HLT: inject_hwint stays 0", int_inject_hwint, '0');
                check_bit("C5 HWINT while HLT: ex2_mem_hwint stays 0", int_ex2_mem_hwint, '0');
                check_bit("C5 HWINT while HLT: wb_reg_write stays 0", int_wb_reg_write, '0');
            end loop;
            check_slv32("C5 HWINT while HLT: OUT unchanged", out_port_int, x"00000005");
            check_slv12("C5 HWINT while HLT: SP unchanged", int_sp_val, x"FFF");

            -- Reset recovery out of HLT + pending_q=1
            rst_int <= '0';
            tick;
            tick;
            rst_int <= '1';
            wait for 1 ns;
            tick; -- Wait_M0 -> Load_PC
            tick; -- Load_PC -> RUN
            check_bit("Post-HLT reset: rst_eff=0", int_rst_eff, '0');
            check_bit("Post-HLT reset: hlt_halted=0", int_hlt_halted, '0');
            check_bit("Post-HLT reset: pending_q=0", int_pending_q, '0');
            check_slv12("Post-HLT reset: PC=0x020", int_pc_f1, x"020");
            check_slv32("Post-HLT reset: OUT=0", out_port_int, x"00000000");

            wait for 1 ns;
            if fail_cnt + xfail_cnt = prev_fails then
                report "[PASS] dut_int (INT 0/1, RTI, HWINT & all 5 C5 corner cases + HLT lock) verified" severity note;
            else
                report "[FAIL] dut_int failed (see errors above)" severity error;
            end if;

            -- ================================================================
            -- Summary
            -- ================================================================
            wait for 1 ns;
            if fail_cnt + xfail_cnt = 0 then
                report "ALL TESTS PASSED (Milestone 3)" severity note;
            else
                report "[FAIL] Milestone 3 finished with " & integer'image(fail_cnt + xfail_cnt) & " error(s)" severity error;
            end if;

            done <= true;
            wait;
        end process stim;
    end block monitor_blk;

end architecture tb;
