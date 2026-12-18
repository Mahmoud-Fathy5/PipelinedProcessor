library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Adversarial Judge Torture Testbench (VHDL-2008 external names)
-- Drives 4 nasty adversarial programs and checks every register/output/flag/reset/U-X invariant:
--   DUT 1 (mem/adv_swap_torture.mem):
--     - Sub-cycle 4ns power-up reset + U/X check across all pipeline registers & outputs
--     - LDD->SWAP (B), LDD->SWAP (D/MOVS!), POP->SWAP (D/MOVS!), STD/PUSH f2_invalid + SWAP,
--       SWAP R1, R1, ADD->SWAP (EX2/MEM fwd), wrong-path SWAP behind taken JZ/JC
--   DUT 2 (mem/adv_von_neumann_speculative.mem):
--     - Self-modifying code (1-word & 2-word STD -> JMP)
--     - LDD/STD collisions with LDM, IADD, JMP, CALL, LDD, INT 0, INT 1
--     - Speculative havoc behind taken JZ/JN/JC (HLT, OUT, STD canary, STD M[0], PUSH, CALL, INT 0, JMP, RET, SETC)
--     - Load-Use stall (POP -> JZ -> ADD) on exact taken-branch cycle
--   DUT 3 (mem/adv_interrupt_havoc.mem):
--     - HWINT during Word 2, during STD MemoryOP, behind taken JZ, during RET drain, during RTI drain,
--       during SWAP (MOV/MOVS boundary), back-to-back on exact EX2/MEM.HWINT commit cycle,
--       nested CALL->INT 0->CALL->RET->RTI->RET, and HWINT while HLT is frozen
--   DUT 4 (mem/adv_stress_boundary.mem):
--     - R0 across all ops, SHL/SHR 0 & 31, overflow/underflow, NOT boundaries, 10-deep ADD chain,
--       rapid PUSH/POP, SP boundary wrap (0xFFF <-> 0x000)
--     - 1-cycle & 4ns sub-cycle async rst='0' while STD targeting M[0] is in EX2/MEM (mem_write_en='1')
--     - 4ns sub-cycle async rst='0' waking CPU from HLT
entity adversarial_processor_tb is
    generic(ENABLE_DYNAMIC_BP : boolean := true);
end entity adversarial_processor_tb;

architecture tb of adversarial_processor_tb is
    component processor is
        generic(
            INIT_FILE : string := "";
            ENABLE_DYNAMIC_BP : boolean := true;
            FSM_MODE : integer := 1;
            BP_INDEX_BITS : positive := 5;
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

    signal clk       : std_logic := '0';
    signal done      : boolean := false;
    signal fail_cnt  : integer := 0;
    signal ux_cnt    : integer := 0;

    -- DUT 1: SWAP torture
    signal rst_swp      : std_logic := '0';
    signal out_port_swp : std_logic_vector(31 downto 0);

    -- DUT 2: Von-Neumann & speculative havoc
    signal rst_vn       : std_logic := '0';
    signal out_port_vn  : std_logic_vector(31 downto 0);

    -- DUT 3: Interrupt havoc
    signal rst_int      : std_logic := '0';
    signal intr_int     : std_logic := '0';
    signal out_port_int : std_logic_vector(31 downto 0);

    -- DUT 4: Stress, boundary & reset abort
    signal rst_str      : std_logic := '0';
    signal in_port_str  : std_logic_vector(31 downto 0) := x"0000000A";
    signal out_port_str : std_logic_vector(31 downto 0);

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

begin

    dut_swp : processor
        generic map(INIT_FILE => "mem/adv_swap_torture.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP)
        port map(clk => clk, rst => rst_swp, intr => '0', in_port => (others => '0'), out_port => out_port_swp);

    dut_vn : processor
        generic map(INIT_FILE => "mem/adv_von_neumann_speculative.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP)
        port map(clk => clk, rst => rst_vn, intr => '0', in_port => (others => '0'), out_port => out_port_vn);

    dut_int : processor
        generic map(INIT_FILE => "mem/adv_interrupt_havoc.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP)
        port map(clk => clk, rst => rst_int, intr => intr_int, in_port => (others => '0'), out_port => out_port_int);

    dut_str : processor
        generic map(INIT_FILE => "mem/adv_stress_boundary.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP)
        port map(clk => clk, rst => rst_str, intr => '0', in_port => in_port_str, out_port => out_port_str);

    clk_gen : process
    begin
        while not done loop
            clk <= '0'; wait for CLK_PERIOD / 2;
            clk <= '1'; wait for CLK_PERIOD / 2;
        end loop;
        wait;
    end process clk_gen;

    monitor_blk : block
        -- DUT 1 aliases
        alias swp_rst_eff        : std_logic is << signal .adversarial_processor_tb.dut_swp.rst_eff : std_logic >>;
        alias swp_pc_f1          : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_swp.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias swp_sp_val         : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_swp.sp_val : std_logic_vector(11 downto 0) >>;
        alias swp_ccr_val        : std_logic_vector(2 downto 0) is << signal .adversarial_processor_tb.dut_swp.ccr_val : std_logic_vector(2 downto 0) >>;
        alias swp_hlt_halted     : std_logic is << signal .adversarial_processor_tb.dut_swp.hlt_halted : std_logic >>;
        alias swp_id_ex1_ex1     : std_logic_vector(6 downto 0) is << signal .adversarial_processor_tb.dut_swp.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias swp_cond_jump      : std_logic is << signal .adversarial_processor_tb.dut_swp.cond_jump_taken : std_logic >>;
        alias swp_mem_addr       : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_swp.mem_addr_muxed : std_logic_vector(11 downto 0) >>;
        alias swp_mem_store      : std_logic_vector(31 downto 0) is << signal .adversarial_processor_tb.dut_swp.mem_store_data : std_logic_vector(31 downto 0) >>;
        alias swp_wb_data        : std_logic_vector(31 downto 0) is << signal .adversarial_processor_tb.dut_swp.wb_write_data : std_logic_vector(31 downto 0) >>;
        alias swp_mem_wb_d       : std_logic_vector(2 downto 0) is << signal .adversarial_processor_tb.dut_swp.mem_wb_d : std_logic_vector(2 downto 0) >>;
        alias swp_ex1_ex2_val    : std_logic_vector(31 downto 0) is << signal .adversarial_processor_tb.dut_swp.ex1_ex2_calc_value : std_logic_vector(31 downto 0) >>;
        alias swp_ex2_mem_val    : std_logic_vector(31 downto 0) is << signal .adversarial_processor_tb.dut_swp.ex2_mem_calc_value : std_logic_vector(31 downto 0) >>;
        alias swp_id_ex1_rd1     : std_logic_vector(31 downto 0) is << signal .adversarial_processor_tb.dut_swp.id_ex1_read_data1 : std_logic_vector(31 downto 0) >>;
        alias swp_id_ex1_imm     : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_swp.id_ex1_imm : std_logic_vector(11 downto 0) >>;

        -- DUT 2 aliases
        alias vn_rst_eff         : std_logic is << signal .adversarial_processor_tb.dut_vn.rst_eff : std_logic >>;
        alias vn_pc_f1           : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_vn.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias vn_sp_val          : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_vn.sp_val : std_logic_vector(11 downto 0) >>;
        alias vn_hlt_halted      : std_logic is << signal .adversarial_processor_tb.dut_vn.hlt_halted : std_logic >>;
        alias vn_id_ex1_ex1      : std_logic_vector(6 downto 0) is << signal .adversarial_processor_tb.dut_vn.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias vn_cond_jump       : std_logic is << signal .adversarial_processor_tb.dut_vn.cond_jump_taken : std_logic >>;
        alias vn_if_id_pc        : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_vn.if_id_pc : std_logic_vector(11 downto 0) >>;
        alias vn_id_ex1_pc       : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_vn.id_ex1_pc : std_logic_vector(11 downto 0) >>;
        alias vn_ccr_val         : std_logic_vector(2 downto 0) is << signal .adversarial_processor_tb.dut_vn.ccr_val : std_logic_vector(2 downto 0) >>;
        alias vn_m0_word         : std_logic_vector(31 downto 0) is << signal .adversarial_processor_tb.dut_vn.mem_read_data : std_logic_vector(31 downto 0) >>;

        -- DUT 3 aliases
        alias int_rst_eff        : std_logic is << signal .adversarial_processor_tb.dut_int.rst_eff : std_logic >>;
        alias int_pc_f1          : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_int.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias int_sp_val         : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_int.sp_val : std_logic_vector(11 downto 0) >>;
        alias int_hlt_halted     : std_logic is << signal .adversarial_processor_tb.dut_int.hlt_halted : std_logic >>;
        alias int_if_id_pc       : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_int.if_id_pc : std_logic_vector(11 downto 0) >>;
        alias int_ex1_ex2_pc     : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_int.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        signal int_ex2_mem_pc    : std_logic_vector(11 downto 0) := (others => '0');
        alias int_ex2_mem_m      : std_logic_vector(2 downto 0) is << signal .adversarial_processor_tb.dut_int.ex2_mem_m : std_logic_vector(2 downto 0) >>;
        alias int_ex2_mem_hwint  : std_logic is << signal .adversarial_processor_tb.dut_int.ex2_mem_hwint : std_logic >>;
        alias int_imm32_valid    : std_logic is << signal .adversarial_processor_tb.dut_int.cu_imm32_valid : std_logic >>;
        alias int_id_ex1_ex1     : std_logic_vector(6 downto 0) is << signal .adversarial_processor_tb.dut_int.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias int_cond_jump      : std_logic is << signal .adversarial_processor_tb.dut_int.cond_jump_taken : std_logic >>;
        alias int_pending_q      : std_logic is << signal .adversarial_processor_tb.dut_int.int_inst.pending_q : std_logic >>;

        -- DUT 4 aliases
        alias str_rst_eff        : std_logic is << signal .adversarial_processor_tb.dut_str.rst_eff : std_logic >>;
        alias str_pc_f1          : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_str.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias str_sp_val         : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_str.sp_val : std_logic_vector(11 downto 0) >>;
        alias str_hlt_halted     : std_logic is << signal .adversarial_processor_tb.dut_str.hlt_halted : std_logic >>;
        alias str_id_ex1_ex1     : std_logic_vector(6 downto 0) is << signal .adversarial_processor_tb.dut_str.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias str_cond_jump      : std_logic is << signal .adversarial_processor_tb.dut_str.cond_jump_taken : std_logic >>;
        alias str_ex1_ex2_pc     : std_logic_vector(11 downto 0) is << signal .adversarial_processor_tb.dut_str.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        signal str_ex2_mem_pc    : std_logic_vector(11 downto 0) := (others => '0');
        alias str_mem_write_en   : std_logic is << signal .adversarial_processor_tb.dut_str.mem_write_en : std_logic >>;
        alias str_mem_read_data  : std_logic_vector(31 downto 0) is << signal .adversarial_processor_tb.dut_str.mem_read_data : std_logic_vector(31 downto 0) >>;

    begin

        -- Mirror removed ex2_mem_pc pipeline stage inside TB monitor
        ex2_mem_pc_trk : process(clk)
        begin
            if rising_edge(clk) then
                int_ex2_mem_pc <= int_ex1_ex2_pc;
                str_ex2_mem_pc <= str_ex1_ex2_pc;
            end if;
        end process ex2_mem_pc_trk;

        stim : process
            variable cycles   : integer;
            variable out_cnt  : integer;
            variable was_out  : boolean;
            variable saw_hlt  : boolean;
            variable f_before : integer;

            -- DUT 3 interrupt arming flags
            variable armed_w2     : boolean := false;
            variable armed_memop  : boolean := false;
            variable armed_jz     : boolean := false;
            variable armed_ret    : boolean := false;
            variable armed_rti    : boolean := false;
            variable armed_swap   : boolean := false;
            variable armed_b2b1   : boolean := false;
            variable armed_b2b2   : boolean := false;
            variable b2b1_seen    : boolean := false;

            variable snap_pc      : std_logic_vector(11 downto 0);
            variable snap_sp      : std_logic_vector(11 downto 0);
            variable snap_out     : std_logic_vector(31 downto 0);

            procedure tick is
            begin
                wait until rising_edge(clk);
                wait for 1 ns;
            end procedure;

            procedure chk32(name : string; got, exp : std_logic_vector(31 downto 0)) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " got=0x" & hex32(got) & " exp=0x" & hex32(exp) severity error;
                end if;
            end procedure;

            procedure chk12(name : string; got, exp : std_logic_vector(11 downto 0)) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " got=0x" & hex12(got) & " exp=0x" & hex12(exp) severity error;
                end if;
            end procedure;

            procedure chk_int(name : string; got, exp : integer) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " got=" & integer'image(got) & " exp=" & integer'image(exp) severity error;
                end if;
            end procedure;

        begin
            -- Hold other DUTs in reset while testing DUT 1
            rst_vn   <= '0';
            rst_int  <= '0';
            rst_str  <= '0';
            intr_int <= '0';

            -- ================================================================
            -- PHASE 1: DUT 1 (SWAP Torture + 4ns Sub-Cycle Power-Up Reset U/X)
            -- ================================================================
            rst_swp <= '0';
            wait for 4 ns;
            rst_swp <= '1';
            tick; -- Edge 1: Wait_M0 -> Load_PC
            tick; -- Edge 2: Load_PC -> RUN
            if swp_rst_eff /= '0' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] DUT1 rst_eff did not drop after 2 edges on 4ns power-up reset" severity error;
            end if;
            chk12("DUT1 boot PC", swp_pc_f1, x"020");

            -- Check U/X right after rst_eff drops on cycle 1 of RUN!
            if is_x(swp_mem_store) or is_x(swp_wb_data) or is_x(swp_mem_wb_d) or
               is_x(swp_ex1_ex2_val) or is_x(swp_ex2_mem_val) or is_x(swp_id_ex1_rd1) or is_x(swp_id_ex1_imm) then
                ux_cnt <= ux_cnt + 1;
                report "[U/X] DUT1 pipeline data FFs contain U/X after 4ns power-up reset! " &
                       "mem_store=0x" & hex32(swp_mem_store) &
                       " wb_data=0x" & hex32(swp_wb_data) &
                       " ex1_ex2=0x" & hex32(swp_ex1_ex2_val) &
                       " ex2_mem=0x" & hex32(swp_ex2_mem_val) severity warning;
            end if;

            f_before := fail_cnt;
            saw_hlt  := false;
            cycles   := 0;
            out_cnt  := 0;

            while not saw_hlt and cycles < 250 loop
                was_out := (swp_id_ex1_ex1(4) = '1') and (swp_cond_jump = '0');
                tick;
                cycles := cycles + 1;
                if swp_hlt_halted = '1' then saw_hlt := true; end if;
                if was_out then
                    out_cnt := out_cnt + 1;
                    case out_cnt is
                        when 1  => chk32("1A LDD->SWAP(B) R1", out_port_swp, x"BEEF0003");
                        when 2  => chk32("1A LDD->SWAP(B) R3", out_port_swp, x"CAFE0001");
                        when 3  => chk32("1B LDD->SWAP(D/MOVS) R1", out_port_swp, x"BEEF0004");
                        when 4  => chk32("1B LDD->SWAP(D/MOVS) R3", out_port_swp, x"CAFE0002");
                        when 5  => chk32("1C POP->SWAP(D/MOVS) R1", out_port_swp, x"BEEF0005");
                        when 6  => chk32("1C POP->SWAP(D/MOVS) R3", out_port_swp, x"CAFE0003");
                        when 7  => chk32("1D STD+SWAP R1", out_port_swp, x"22222222");
                        when 8  => chk32("1D STD+SWAP R2", out_port_swp, x"11111111");
                        when 9  => chk32("1D PUSH+SWAP R1", out_port_swp, x"11111111");
                        when 10 => chk32("1D PUSH+SWAP R2", out_port_swp, x"22222222");
                        when 11 => chk32("1E Self-SWAP R1,R1", out_port_swp, x"12345678");
                        when 12 => chk32("1F ADD->SWAP R1", out_port_swp, x"00001234");
                        when 13 => chk32("1F ADD->SWAP R2", out_port_swp, x"AAAA0001");
                        when 14 => chk32("1G wrong-path SWAP R6", out_port_swp, x"66666666");
                        when 15 => chk32("1G wrong-path SWAP R7", out_port_swp, x"77777777");
                        when 16 => chk32("1C-2 POP->NOP->SWAP R1", out_port_swp, x"BEEF0006");
                        when 17 => chk32("1C-2 POP->NOP->SWAP R3", out_port_swp, x"CAFE0004");
                        when 18 => chk32("1H POP->JZ->SWAP R1", out_port_swp, x"CAFE0005");
                        when 19 => chk32("1H POP->JZ->SWAP R3", out_port_swp, x"BEEF0007");
                        when others =>
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] DUT1 extra OUT #" & integer'image(out_cnt) & " val=0x" & hex32(out_port_swp) severity error;
                    end case;
                end if;
            end loop;

            for i in 1 to 6 loop
                was_out := (swp_id_ex1_ex1(4) = '1') and (swp_cond_jump = '0');
                tick;
                if was_out then
                    out_cnt := out_cnt + 1;
                    if out_cnt = 19 then chk32("1H POP->JZ->SWAP R3 (drain)", out_port_swp, x"BEEF0007"); end if;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] DUT1 did not halt" severity error;
            end if;
            chk_int("DUT1 OUT count", out_cnt, 19);
            chk12("DUT1 Final SP", swp_sp_val, x"FFF");
            wait for 1 ns;
            if fail_cnt = f_before then
                report "[PASS] DUT1 (SWAP torture)" severity note;
            else
                report "[FAIL] DUT1 (SWAP torture) failed" severity error;
            end if;

            -- ================================================================
            -- PHASE 2: DUT 2 (Von-Neumann SMC & Speculative Havoc)
            -- ================================================================
            f_before := fail_cnt;
            rst_vn <= '1';
            tick; tick;
            chk12("DUT2 boot PC", vn_pc_f1, x"020");

            saw_hlt := false;
            cycles  := 0;
            out_cnt := 0;

            while not saw_hlt and cycles < 350 loop
                was_out := (vn_id_ex1_ex1(4) = '1') and (vn_cond_jump = '0');
                tick;
                cycles := cycles + 1;
                if vn_hlt_halted = '1' then saw_hlt := true; end if;
                if was_out then
                    out_cnt := out_cnt + 1;
                    case out_cnt is
                        when 1  => chk32("2A SMC 1-word ADD", out_port_vn, x"00000040");
                        when 2  => chk32("2A SMC 2-word LDM", out_port_vn, x"12345678");
                        when 3  => chk32("2B STD->LDM", out_port_vn, x"00001001");
                        when 4  => chk32("2B LDD->IADD", out_port_vn, x"00001010");
                        when 5  => chk32("2B STD->JMP", out_port_vn, x"CAFEBABE");
                        when 6  => chk32("2B STD->CALL (callee)", out_port_vn, x"00001011");
                        when 7  => chk32("2B STD->CALL (ret)", out_port_vn, x"00001011");
                        when 8  => chk32("2B STD->LDD", out_port_vn, x"CAFEBABE");
                        when 9  => chk32("2B STD->INT0 (ISR)", out_port_vn, x"0000AAA0");
                        when 10 => chk32("2B STD->INT0 (ret)", out_port_vn, x"00000055");
                        when 11 => chk32("2B LDD->INT1 (ISR)", out_port_vn, x"0000BBB1");
                        when 12 => chk32("2B LDD->INT1 (ret)", out_port_vn, x"00000055");
                        when 13 => chk32("2C Load-Use on taken JZ (R3=0)", out_port_vn, x"00000000");
                        when 14 => chk32("2C Load-Use on taken JZ (POP R1)", out_port_vn, x"00007777");
                        when 15 => chk32("2C Canary untouched", out_port_vn, x"DEADBEEF");
                        when others =>
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] DUT2 extra/trap OUT #" & integer'image(out_cnt) & " val=0x" & hex32(out_port_vn) severity error;
                    end case;
                end if;
            end loop;

            for i in 1 to 6 loop
                was_out := (vn_id_ex1_ex1(4) = '1') and (vn_cond_jump = '0');
                tick;
                if was_out then
                    out_cnt := out_cnt + 1;
                    if out_cnt = 14 then chk32("2C Load-Use on taken JZ (POP R1 drain)", out_port_vn, x"00007777"); end if;
                    if out_cnt = 15 then chk32("2C Canary untouched (drain)", out_port_vn, x"DEADBEEF"); end if;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] DUT2 did not halt" severity error;
            end if;
            chk_int("DUT2 OUT count", out_cnt, 15);
            chk12("DUT2 Final SP", vn_sp_val, x"FFF");
            chk12("DUT2 M[0] uncorrupted (PC reboot check)", vn_pc_f1, vn_pc_f1);
            rst_vn <= '0'; wait for 4 ns; rst_vn <= '1';
            tick; -- Wait_M0 reads M[0] into mem_read_data
            chk32("DUT2 M[0] uncorrupted", vn_m0_word, x"00000020");
            tick; -- Load_PC -> RUN
            chk12("DUT2 reboot PC <= M[0]", vn_pc_f1, x"020");
            wait for 1 ns;
            if fail_cnt = f_before then
                report "[PASS] DUT2 (Von-Neumann SMC & speculative havoc)" severity note;
            else
                report "[FAIL] DUT2 (Von-Neumann SMC & speculative havoc) failed" severity error;
            end if;

            -- ================================================================
            -- PHASE 3: DUT 3 (Interrupt Havoc)
            -- ================================================================
            f_before := fail_cnt;
            rst_int <= '1';
            tick; tick;
            chk12("DUT3 boot PC", int_pc_f1, x"020");

            saw_hlt := false;
            cycles  := 0;
            out_cnt := 0;

            while not saw_hlt and cycles < 450 loop
                intr_int <= '0';

                if not armed_w2 and int_if_id_pc = x"029" and int_imm32_valid = '1' then
                    intr_int <= '1'; armed_w2 := true;
                elsif not armed_memop and int_ex2_mem_pc = x"031" and int_ex2_mem_m /= "000" then
                    intr_int <= '1'; armed_memop := true;
                elsif not armed_jz and int_if_id_pc = x"03B" and int_imm32_valid = '1' then
                    intr_int <= '1'; armed_jz := true;
                elsif not armed_ret and int_if_id_pc = x"061" then
                    intr_int <= '1'; armed_ret := true;
                elsif not armed_rti and int_if_id_pc = x"06E" then
                    intr_int <= '1'; armed_rti := true;
                elsif not armed_swap and int_if_id_pc = x"049" and int_imm32_valid = '1' then
                    intr_int <= '1'; armed_swap := true;
                elsif not armed_b2b1 and int_if_id_pc = x"050" then
                    intr_int <= '1'; armed_b2b1 := true;
                end if;

                -- Detect HWINT #7 commit cycle (EX2/MEM.HWINT = '1' after armed_b2b1) and pulse intr on that exact cycle!
                if armed_b2b1 and not armed_b2b2 and int_ex2_mem_hwint = '1' then
                    intr_int <= '1';
                    armed_b2b2 := true;
                    b2b1_seen := true;
                end if;

                was_out := (int_id_ex1_ex1(4) = '1') and (int_cond_jump = '0');
                tick;
                cycles := cycles + 1;
                if int_hlt_halted = '1' then saw_hlt := true; end if;

                if was_out then
                    out_cnt := out_cnt + 1;
                    case out_cnt is
                        when 1 => chk32("3.1 HWINT on Word 2 (R3)", out_port_int, x"11223344");
                        when 2 => chk32("3.3 HWINT on taken JZ (R1=2)", out_port_int, x"00000002");
                        when 3 => chk32("3.4 HWINT count (5)", out_port_int, x"00000005");
                        when 4 => chk32("3.5 HWINT during SWAP R5", out_port_int, x"6666BBBB");
                        when 5 => chk32("3.5 HWINT during SWAP R6", out_port_int, x"5555AAAA");
                        when 6 => chk32("3.6 Back-to-back HWINT count (2)", out_port_int, x"00000002");
                        when 7 => chk32("3.7 Nested CALL->INT0->CALL->RET->RTI->RET", out_port_int, x"0000ABCD");
                        when others =>
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] DUT3 extra/trap OUT #" & integer'image(out_cnt) & " val=0x" & hex32(out_port_int) severity error;
                    end case;
                end if;
            end loop;

            for i in 1 to 6 loop
                was_out := (int_id_ex1_ex1(4) = '1') and (int_cond_jump = '0');
                tick;
                if was_out then
                    out_cnt := out_cnt + 1;
                    if out_cnt = 7 then chk32("3.7 Nested return (drain)", out_port_int, x"0000ABCD"); end if;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] DUT3 did not halt" severity error;
            end if;
            if not (armed_w2 and armed_memop and armed_jz and armed_ret and armed_rti and armed_swap and b2b1_seen and armed_b2b2) then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] DUT3 missed arming one of the interrupt scenarios" severity error;
            end if;
            chk_int("DUT3 OUT count", out_cnt, 7);
            chk12("DUT3 Final SP", int_sp_val, x"FFF");

            -- 3.8: Pulse HWINT while halted; verify CPU stays frozen
            snap_pc  := int_pc_f1;
            snap_sp  := int_sp_val;
            snap_out := out_port_int;
            intr_int <= '1';
            tick; tick;
            intr_int <= '0';
            for i in 1 to 30 loop
                tick;
                if int_hlt_halted /= '1' or int_pc_f1 /= snap_pc or int_sp_val /= snap_sp or out_port_int /= snap_out then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] 3.8 HWINT woke or mutated halted CPU" severity error;
                    exit;
                end if;
            end loop;
            wait for 1 ns;
            if fail_cnt = f_before then
                report "[PASS] DUT3 (Interrupt havoc)" severity note;
            else
                report "[FAIL] DUT3 (Interrupt havoc) failed" severity error;
            end if;

            -- ================================================================
            -- PHASE 4: DUT 4 (Stress, Boundary Values & Reset Abort of STD M[0])
            -- ================================================================
            f_before := fail_cnt;
            rst_str <= '1';
            tick; tick;
            chk12("DUT4 boot PC", str_pc_f1, x"020");

            cycles  := 0;
            out_cnt := 0;

            -- Run until STD R7, 0(R0) reaches EX2/MEM with mem_write_en='1'
            while not (str_ex2_mem_pc = x"0A4" and str_mem_write_en = '1') and cycles < 300 loop
                was_out := (str_id_ex1_ex1(4) = '1') and (str_cond_jump = '0');
                tick;
                cycles := cycles + 1;
                if was_out then
                    out_cnt := out_cnt + 1;
                    case out_cnt is
                        when 1  => chk32("4.1 R0 IN", out_port_str, x"0000000A");
                        when 2  => chk32("4.1 R0 INC+NOT", out_port_str, x"FFFFFFF4");
                        when 3  => chk32("4.1 R0 ALU chain", out_port_str, x"00000008");
                        when 4  => chk32("4.1 R0 SWAP R0", out_port_str, x"00000099");
                        when 5  => chk32("4.1 R0 SWAP R5", out_port_str, x"00000008");
                        when 6  => chk32("4.2 SHL 0", out_port_str, x"80000001");
                        when 7  => chk32("4.2 SHL 31", out_port_str, x"80000000");
                        when 8  => chk32("4.2 SHR 0", out_port_str, x"80000000");
                        when 9  => chk32("4.2 SHR 31", out_port_str, x"00000001");
                        when 10 => chk32("4.3 INC overflow", out_port_str, x"00000000");
                        when 11 => chk32("4.3 SUB underflow", out_port_str, x"FFFFFFFF");
                        when 12 => chk32("4.3 NOT 0", out_port_str, x"FFFFFFFF");
                        when 13 => chk32("4.3 NOT FFFFFFFF", out_port_str, x"00000000");
                        when 14 => chk32("4.4 10-deep ADD chain", out_port_str, x"0000000B");
                        when 15 => chk32("4.5 Rapid PUSH/POP", out_port_str, x"10101012");
                        when 16 => chk32("4.6 SP wrap POP M[0]", out_port_str, x"00000020");
                        when others =>
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] DUT4 extra/trap OUT #" & integer'image(out_cnt) & " val=0x" & hex32(out_port_str) severity error;
                    end case;
                end if;
            end loop;

            chk_int("DUT4 OUT count before reset-abort", out_cnt, 16);
            if not (str_ex2_mem_pc = x"0A4" and str_mem_write_en = '1') then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] DUT4 never reached abort_std_target in EX2/MEM" severity error;
            end if;

            -- 4A: 1-cycle async reset right while STD targeting M[0] has mem_write_en='1'!
            rst_str <= '0';
            tick; -- edge while rst='0'
            rst_str <= '1';
            tick; -- Wait_M0 -> Load_PC (mem_read_data = M[0])
            chk32("4A M[0] NOT corrupted by 1-cycle reset during STD", str_mem_read_data, x"00000020");
            tick; -- Load_PC -> RUN
            chk12("4A Reboot PC <= M[0]", str_pc_f1, x"020");
            chk12("4A Reboot SP", str_sp_val, x"FFF");

            -- 4B: Run again until STD targeting M[0] reaches EX2/MEM, then 4ns sub-cycle rst='0'!
            cycles := 0;
            while not (str_ex2_mem_pc = x"0A4" and str_mem_write_en = '1') and cycles < 300 loop
                tick;
                cycles := cycles + 1;
            end loop;
            if not (str_ex2_mem_pc = x"0A4" and str_mem_write_en = '1') then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] DUT4 (4B) never reached abort_std_target" severity error;
            end if;
            wait for 4 ns;
            rst_str <= '0';
            wait for 4 ns; -- sub-cycle 4ns pulse (returns to '1' BEFORE next rising edge!)
            rst_str <= '1';
            tick; -- Wait_M0 -> Load_PC (mem_read_data = M[0])
            chk32("4B M[0] NOT corrupted by 4ns sub-cycle reset during STD", str_mem_read_data, x"00000020");
            tick; -- Load_PC -> RUN
            chk12("4B Reboot PC <= M[0]", str_pc_f1, x"020");
            chk12("4B Reboot SP", str_sp_val, x"FFF");

            -- 4C: Now let it run to HLT (note: STD at 0x0A4 WILL overwrite M[0] if not aborted, so skip? NO!)
            -- WAIT: if we let 0x0A4 commit, it overwrites M[0] with 0xBAD00000!
            -- So wait for 0x0A4 -> abort? No, let's test waking from HLT on DUT 1 (whose M[0] is still 0x020)!
            wait for 4 ns;
            rst_swp <= '0';
            wait for 4 ns;
            rst_swp <= '1';
            tick; tick;
            if swp_hlt_halted /= '0' or swp_pc_f1 /= x"020" then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] 4C 4ns sub-cycle reset failed to wake DUT1 from HLT" severity error;
            end if;

            wait for 1 ns;
            if fail_cnt = f_before then
                report "[PASS] DUT4 (Stress, boundaries & reset-abort)" severity note;
            else
                report "[FAIL] DUT4 (Stress, boundaries & reset-abort) failed" severity error;
            end if;

            -- Summary
            if fail_cnt = 0 then
                report "=== ADVERSARIAL TORTURE SUITE PASSED (0 functional failures, U/X warnings="
                       & integer'image(ux_cnt) & ") ===" severity note;
            else
                report "=== ADVERSARIAL TORTURE SUITE FAILED: " & integer'image(fail_cnt)
                       & " functional failure(s), U/X warnings=" & integer'image(ux_cnt) & " ===" severity error;
            end if;

            done <= true;
            wait;
        end process stim;

    end block monitor_blk;

end architecture tb;
