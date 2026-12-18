library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Milestone 2 Self-Checking Testbench (VHDL-2008 external names for internal inspection)
-- Tests:
--   1. dut_imm (mem/m2_imm_swap.mem):
--      - Boot PC <= M[0] (0x010), SP=0xFFF, CCR="000", zero U/X
--      - LDM (32-bit positive & negative/high-bit immediates, Word-2 bit[3]=1, flags unchanged)
--      - IADD (positive & negative 32-bit immediates, Z/N/C flags)
--      - SHL (shift 0 -> C=0; shift 1..31 -> C=last bit shifted out, Z/N updated)
--      - SHR (logical shift 0..31, Z/N updated, C unchanged)
--      - SWAP (S3 split MOV+MOVS, D4 MOVS EX1/EX2 mask while forwarding EX2/MEM & MEM/WB,
--              downstream forwarding from MOV + MOVS, SWAP -> 2-word LDM/IADD C1 re-fetch)
--   2. dut_mem (mem/m2_mem_stack_hazards.mem):
--      - Boot PC <= M[0] (0x020), SP=0xFFF, CCR="000", zero U/X
--      - LDD & STD positive/negative 12-bit offsets, actual Mem write addr/data & flags unchanged
--      - PUSH & POP (SP=0xFFF init, post-dec, pre-inc, nested, PUSH FwdB 1/2/3-slot, flags unchanged)
--      - 3-stage Load-Use stall (D2/D3) for LDD & POP (Port A, Port B, STD data/base)
--      - ReadA/ReadB R0 false-stall guard (D3)
--      - Von-Neumann MemoryOP collisions (S1: F2_invalid, W8_IMM32, SWAP + F2_invalid)
entity m2_tb is
    generic(ENABLE_DYNAMIC_BP : boolean := true);
end entity m2_tb;

architecture tb of m2_tb is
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

    signal clk          : std_logic := '0';
    signal done         : boolean := false;
    signal fail_cnt     : integer := 0;
    signal xfail_cnt    : integer := 0;

    -- dut_imm ports
    signal rst_imm      : std_logic := '0';
    signal in_port_imm  : std_logic_vector(31 downto 0) := (others => '0');
    signal out_port_imm : std_logic_vector(31 downto 0);

    -- dut_mem ports
    signal rst_mem      : std_logic := '0';
    signal in_port_mem  : std_logic_vector(31 downto 0) := (others => '0');
    signal out_port_mem : std_logic_vector(31 downto 0);

    -- X-check enable flags (armed after reset completes)
    signal xchk_imm     : boolean := false;
    signal xchk_mem     : boolean := false;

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

    function bin2(v : std_logic_vector(1 downto 0)) return string is
        variable res : string(1 to 2);
    begin
        for i in 0 to 1 loop
            if v(1 - i) = '1' then res(i+1) := '1';
            elsif v(1 - i) = '0' then res(i+1) := '0';
            else res(i+1) := 'X';
            end if;
        end loop;
        return res;
    end function;

begin

    dut_imm : processor
        generic map(
            INIT_FILE => "mem/m2_imm_swap.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP
        )
        port map(
            clk      => clk,
            rst      => rst_imm,
            intr     => '0',
            in_port  => in_port_imm,
            out_port => out_port_imm
        );

    dut_mem : processor
        generic map(
            INIT_FILE => "mem/m2_mem_stack_hazards.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP
        )
        port map(
            clk      => clk,
            rst      => rst_mem,
            intr     => '0',
            in_port  => in_port_mem,
            out_port => out_port_mem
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
        -- VHDL-2008 External Names: dut_imm internal signals
        alias imm_rst_eff        : std_logic is << signal .m2_tb.dut_imm.rst_eff : std_logic >>;
        alias imm_pc_f1          : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_imm.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias imm_sp_val         : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_imm.sp_val : std_logic_vector(11 downto 0) >>;
        alias imm_ccr_val        : std_logic_vector(2 downto 0) is << signal .m2_tb.dut_imm.ccr_val : std_logic_vector(2 downto 0) >>;
        alias imm_hlt_halted     : std_logic is << signal .m2_tb.dut_imm.hlt_halted : std_logic >>;
        alias imm_id_ex1_pc      : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_imm.id_ex1_pc : std_logic_vector(11 downto 0) >>;
        alias imm_id_ex1_ex1     : std_logic_vector(6 downto 0) is << signal .m2_tb.dut_imm.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias imm_id_ex1_wb      : std_logic_vector(1 downto 0) is << signal .m2_tb.dut_imm.id_ex1_wb : std_logic_vector(1 downto 0) >>;
        alias imm_ex1_ex2_pc     : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_imm.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        alias imm_ex1_ex2_val    : std_logic_vector(31 downto 0) is << signal .m2_tb.dut_imm.ex1_ex2_calc_value : std_logic_vector(31 downto 0) >>;
        alias imm_ex1_ex2_wb     : std_logic_vector(1 downto 0) is << signal .m2_tb.dut_imm.ex1_ex2_wb : std_logic_vector(1 downto 0) >>;
        alias imm_fwd_a          : std_logic_vector(1 downto 0) is << signal .m2_tb.dut_imm.fwd_a : std_logic_vector(1 downto 0) >>;
        alias imm_fwd_b          : std_logic_vector(1 downto 0) is << signal .m2_tb.dut_imm.fwd_b : std_logic_vector(1 downto 0) >>;
        alias imm_rf_rd1         : std_logic_vector(31 downto 0) is << signal .m2_tb.dut_imm.rf_read_data1 : std_logic_vector(31 downto 0) >>;
        alias imm_rf_rd2         : std_logic_vector(31 downto 0) is << signal .m2_tb.dut_imm.rf_read_data2 : std_logic_vector(31 downto 0) >>;
        alias imm_stall_id       : std_logic is << signal .m2_tb.dut_imm.stall_id : std_logic >>;
        alias imm_is_int         : std_logic is << signal .m2_tb.dut_imm.is_int : std_logic >>;

        -- VHDL-2008 External Names: dut_mem internal signals
        alias mem_rst_eff        : std_logic is << signal .m2_tb.dut_mem.rst_eff : std_logic >>;
        alias mem_pc_f1          : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_mem.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias mem_sp_val         : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_mem.sp_val : std_logic_vector(11 downto 0) >>;
        alias mem_ccr_val        : std_logic_vector(2 downto 0) is << signal .m2_tb.dut_mem.ccr_val : std_logic_vector(2 downto 0) >>;
        alias mem_hlt_halted     : std_logic is << signal .m2_tb.dut_mem.hlt_halted : std_logic >>;
        alias mem_if_id_pc       : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_mem.if_id_pc : std_logic_vector(11 downto 0) >>;
        alias mem_id_ex1_pc      : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_mem.id_ex1_pc : std_logic_vector(11 downto 0) >>;
        alias mem_id_ex1_ex1     : std_logic_vector(6 downto 0) is << signal .m2_tb.dut_mem.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias mem_id_ex1_m       : std_logic_vector(2 downto 0) is << signal .m2_tb.dut_mem.id_ex1_m : std_logic_vector(2 downto 0) >>;
        alias mem_ex1_ex2_pc     : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_mem.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        signal mem_ex2_mem_pc    : std_logic_vector(11 downto 0) := (others => '0');
        alias mem_ex2_mem_m      : std_logic_vector(2 downto 0) is << signal .m2_tb.dut_mem.ex2_mem_m : std_logic_vector(2 downto 0) >>;
        alias mem_fwd_a          : std_logic_vector(1 downto 0) is << signal .m2_tb.dut_mem.fwd_a : std_logic_vector(1 downto 0) >>;
        alias mem_fwd_b          : std_logic_vector(1 downto 0) is << signal .m2_tb.dut_mem.fwd_b : std_logic_vector(1 downto 0) >>;
        alias mem_rf_rd1         : std_logic_vector(31 downto 0) is << signal .m2_tb.dut_mem.rf_read_data1 : std_logic_vector(31 downto 0) >>;
        alias mem_rf_rd2         : std_logic_vector(31 downto 0) is << signal .m2_tb.dut_mem.rf_read_data2 : std_logic_vector(31 downto 0) >>;
        alias mem_stall_id       : std_logic is << signal .m2_tb.dut_mem.stall_id : std_logic >>;
        alias mem_w8_imm32       : std_logic is << signal .m2_tb.dut_mem.cu_w8_imm32 : std_logic >>;
        alias mem_f2_invalid     : std_logic is << signal .m2_tb.dut_mem.f2_invalid : std_logic >>;
        alias mem_flush_if_id    : std_logic is << signal .m2_tb.dut_mem.flush_if_id : std_logic >>;
        alias mem_cu_is_swp      : std_logic is << signal .m2_tb.dut_mem.cu_is_swp : std_logic >>;
        alias mem_is_int         : std_logic is << signal .m2_tb.dut_mem.is_int : std_logic >>;
        alias mem_addr_muxed     : std_logic_vector(11 downto 0) is << signal .m2_tb.dut_mem.mem_addr_muxed : std_logic_vector(11 downto 0) >>;
        alias mem_write_en       : std_logic is << signal .m2_tb.dut_mem.mem_write_en : std_logic >>;
        alias mem_store_data     : std_logic_vector(31 downto 0) is << signal .m2_tb.dut_mem.mem_store_data : std_logic_vector(31 downto 0) >>;
        alias mem_read_data      : std_logic_vector(31 downto 0) is << signal .m2_tb.dut_mem.mem_read_data : std_logic_vector(31 downto 0) >>;
    begin

        -- Mirror removed ex2_mem_pc pipeline stage inside TB monitor
        mem_pc_trk : process(clk)
        begin
            if rising_edge(clk) then
                mem_ex2_mem_pc <= mem_ex1_ex2_pc;
            end if;
        end process mem_pc_trk;

        -- Continuous U/X monitor & spurious INT guard after reset
        x_monitor : process(clk)
        begin
            if rising_edge(clk) or falling_edge(clk) then
                if xchk_imm then
                    if is_x(out_port_imm) or is_x(imm_pc_f1) or is_x(imm_sp_val) or
                       is_x(imm_ccr_val) or is_x(imm_rf_rd1) or is_x(imm_rf_rd2) or
                       is_x(imm_hlt_halted) or is_x(imm_stall_id) then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_imm U/X detected after reset" severity error;
                    end if;
                    if imm_is_int = '1' then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_imm spurious is_int=1 (Word-2 bit[3]=1 leaked?)" severity error;
                    end if;
                end if;
                if xchk_mem then
                    if is_x(out_port_mem) or is_x(mem_pc_f1) or is_x(mem_sp_val) or
                       is_x(mem_ccr_val) or is_x(mem_rf_rd1) or is_x(mem_rf_rd2) or
                       is_x(mem_hlt_halted) or is_x(mem_stall_id) or
                       is_x(mem_w8_imm32) or is_x(mem_f2_invalid) or
                       is_x(mem_addr_muxed) or is_x(mem_store_data) or is_x(mem_read_data) then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_mem U/X detected after reset" severity error;
                    end if;
                    if mem_is_int = '1' then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_mem spurious is_int=1 (data/Word-2 bit[3]=1 leaked?)" severity error;
                    end if;
                end if;
            end if;
        end process x_monitor;

        -- Drive IN.PORT for dut_mem whenever an IN instruction enters EX1
        in_drv_mem : process(mem_id_ex1_pc, mem_id_ex1_ex1)
        begin
            if mem_id_ex1_ex1(5) = '1' then
                case mem_id_ex1_pc is
                    when x"0E7" => in_port_mem <= x"0000BEEF";
                    when x"100" => in_port_mem <= x"0000CAFE";
                    when others => in_port_mem <= x"00000000";
                end case;
            else
                in_port_mem <= x"00000000";
            end if;
        end process in_drv_mem;

        stim : process
            variable saw_hlt      : boolean;
            variable cycles       : integer;
            variable movs_idx     : integer;
            variable was_out_imm  : boolean;
            variable was_out_mem  : boolean;

            -- Stall / collision counters for dut_mem (updated addresses)
            variable st_09e, st_0a1, st_0a5, st_0aa : integer := 0;
            variable st_0c3, st_0c5, st_0c8, st_0cc : integer := 0;
            variable st_0ce, st_0d1                 : integer := 0;
            variable st_0e5, st_0e7, st_0f6, st_0f7 : integer := 0;
            variable st_0fa, st_100, st_105, st_10f, st_114 : integer := 0;
            variable w8_11f, w8_12b, w8_132, w8_139 : integer := 0;
            variable st_11f, st_12b, st_132, st_139 : integer := 0;
            variable saw_swp_147, saw_swp_151       : boolean := false;
            variable sp_hist_ok                     : integer := 0;
            variable wr_checks                      : integer := 0;
            variable out_checks_imm                 : integer := 0;
            variable out_checks_mem                 : integer := 0;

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

            procedure check_fwd(name : string; got_a, exp_a, got_b, exp_b : std_logic_vector(1 downto 0)) is
            begin
                if got_a /= exp_a or got_b /= exp_b then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " fwd_a=" & bin2(got_a) & "(exp " & bin2(exp_a) & ")"
                           & " fwd_b=" & bin2(got_b) & "(exp " & bin2(exp_b) & ")" severity error;
                end if;
            end procedure;

            procedure check_int(name : string; got, exp : integer) is
            begin
                if got /= exp then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " got=" & integer'image(got) & " exp=" & integer'image(exp) severity error;
                end if;
            end procedure;

            procedure check_mem_wr(name : string; exp_addr : std_logic_vector(11 downto 0); exp_data : std_logic_vector(31 downto 0)) is
            begin
                if mem_write_en /= '1' then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & name & " mem_write_en /= 1" severity error;
                end if;
                check_slv12(name & " addr", mem_addr_muxed, exp_addr);
                check_slv32(name & " data", mem_store_data, exp_data);
                wr_checks := wr_checks + 1;
            end procedure;

        begin
            -- ================================================================
            -- PHASE 1: dut_imm (mem/m2_imm_swap.mem)
            -- ================================================================
            rst_imm <= '0';
            rst_mem <= '0';
            wait for 1 ns;
            tick;
            tick;
            rst_imm <= '1';
            wait for 1 ns;
            tick; -- Wait_M0 -> Load_PC
            tick; -- Load_PC -> RUN
            if imm_rst_eff /= '0' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_imm RUN rst_eff /= 0" severity error;
            end if;
            xchk_imm <= true;

            check_slv12("dut_imm boot PC",  imm_pc_f1,   x"010");
            check_slv12("dut_imm boot SP",  imm_sp_val,  x"FFF");
            check_ccr  ("dut_imm boot CCR", imm_ccr_val, "000");
            report "[PASS] dut_imm boot PC <= M[0] = 0x010 & zero U/X" severity note;

            saw_hlt     := false;
            cycles      := 0;
            movs_idx    := 0;
            was_out_imm := false;

            while not saw_hlt and cycles < 250 loop
                was_out_imm := (imm_id_ex1_ex1(4) = '1');
                tick;
                cycles := cycles + 1;

                if imm_hlt_halted = '1' then
                    saw_hlt := true;
                end if;

                if was_out_imm then
                    out_checks_imm := out_checks_imm + 1;
                    case imm_ex1_ex2_pc is
                        when x"067" => check_slv32("0x067 SWAP1 R1", out_port_imm, x"33334444");
                        when x"068" => check_slv32("0x068 SWAP1 R2", out_port_imm, x"11112222");
                        when x"078" => check_slv32("0x078 SWAP2 R1 (EX2/MEM fwd)", out_port_imm, x"00000155");
                        when x"079" => check_slv32("0x079 SWAP2 R2", out_port_imm, x"AAAAAAAA");
                        when x"083" => check_slv32("0x083 SWAP3 R1 (MEM/WB fwd)", out_port_imm, x"00000200");
                        when x"084" => check_slv32("0x084 SWAP3 R2", out_port_imm, x"0000CAFE");
                        when x"08B" => check_slv32("0x08B SWAP4->ADD R5", out_port_imm, x"00000030");
                        when x"08C" => check_slv32("0x08C SWAP4 R1", out_port_imm, x"00000020");
                        when x"08D" => check_slv32("0x08D SWAP4 R2", out_port_imm, x"00000010");
                        when x"095" => check_slv32("0x095 SWAP5->LDM R0", out_port_imm, x"76543210");
                        when x"099" => check_slv32("0x099 SWAP6->IADD R5", out_port_imm, x"0000000A");
                        when x"09A" => check_slv32("0x09A SWAP6 R6", out_port_imm, x"00000001");
                        when x"09B" => check_slv32("0x09B SWAP6 R7", out_port_imm, x"00000002");
                        when x"09F" => check_slv32("dut_imm Final R0", out_port_imm, x"76543210");
                        when x"0A0" => check_slv32("dut_imm Final R1", out_port_imm, x"00000020");
                        when x"0A1" => check_slv32("dut_imm Final R2", out_port_imm, x"00000010");
                        when x"0A2" => check_slv32("dut_imm Final R3", out_port_imm, x"00000100");
                        when x"0A3" => check_slv32("dut_imm Final R4", out_port_imm, x"00000055");
                        when x"0A4" => check_slv32("dut_imm Final R5", out_port_imm, x"0000000A");
                        when x"0A5" => check_slv32("dut_imm Final R6", out_port_imm, x"00000001");
                        when x"0A6" => check_slv32("dut_imm Final R7", out_port_imm, x"00000002");
                        when others => null;
                    end case;
                end if;

                if not saw_hlt then
                    -- Check forwarding on MOVS and downstream ADD/IADD after SWAP
                    if imm_id_ex1_ex1(3) = '1' then
                        movs_idx := movs_idx + 1;
                        case movs_idx is
                            when 1 => check_fwd("SWAP1 MOVS (0x063 basic)",    imm_fwd_a, "00", imm_fwd_b, "00");
                            when 2 => check_fwd("SWAP2 MOVS (0x074 EX2/MEM)",  imm_fwd_a, "00", imm_fwd_b, "10");
                            when 3 => check_fwd("SWAP3 MOVS (0x080 MEM/WB)",   imm_fwd_a, "00", imm_fwd_b, "11");
                            when 4 => check_fwd("SWAP4 MOVS (0x089 MEM/WB)",   imm_fwd_a, "00", imm_fwd_b, "11");
                            when 5 => check_fwd("SWAP5 MOVS (0x092 MEM/WB)",   imm_fwd_a, "00", imm_fwd_b, "11");
                            when 6 => check_fwd("SWAP6 MOVS (0x096)",          imm_fwd_a, "00", imm_fwd_b, "00");
                            when others => null;
                        end case;
                    end if;

                    -- Qualify active ALU instruction (not MOVS and not NOP bubble)
                    if imm_id_ex1_pc = x"08A" and imm_id_ex1_wb(1) = '1' and imm_id_ex1_ex1(3) = '0' then
                        check_fwd("0x08A ADD R5,R1,R2 after SWAP", imm_fwd_a, "10", imm_fwd_b, "11");
                    elsif imm_id_ex1_pc = x"097" and imm_id_ex1_wb(1) = '1' and imm_id_ex1_ex1(3) = '0' then
                        check_fwd("0x097 IADD R5,R6,9 after SWAP", imm_fwd_a, "10", imm_fwd_b, "00");
                    end if;

                    -- Check EX1 result & CCR at end of EX1 (when PC enters EX1/EX2)
                    case imm_ex1_ex2_pc is
                        -- 1. LDM
                        when x"010" => check_ccr("0x010 SETC", imm_ccr_val, "100");
                        when x"011" =>
                            check_slv32("0x011 LDM R1", imm_ex1_ex2_val, x"12345678");
                            check_ccr  ("0x011 LDM CCR pres", imm_ccr_val, "100");
                        when x"013" =>
                            check_slv32("0x013 LDM R2", imm_ex1_ex2_val, x"80000001");
                            check_ccr  ("0x013 LDM CCR pres", imm_ccr_val, "100");
                        when x"015" =>
                            check_slv32("0x015 LDM -42", imm_ex1_ex2_val, x"FFFFFFD6");
                            check_ccr  ("0x015 LDM CCR pres", imm_ccr_val, "100");
                        when x"017" =>
                            check_slv32("0x017 LDM 0", imm_ex1_ex2_val, x"00000000");
                            check_ccr  ("0x017 LDM CCR pres", imm_ccr_val, "100");
                        when x"019" =>
                            check_slv32("0x019 LDM 0x00000008", imm_ex1_ex2_val, x"00000008");
                            check_ccr  ("0x019 LDM CCR pres", imm_ccr_val, "100");
                        when x"01B" => check_ccr("0x01B SUB 0-0", imm_ccr_val, "101");
                        when x"01C" =>
                            check_slv32("0x01C LDM FFFFFFFF", imm_ex1_ex2_val, x"FFFFFFFF");
                            check_ccr  ("0x01C LDM CCR pres", imm_ccr_val, "101");

                        -- 2. IADD
                        when x"01E" =>
                            check_slv32("0x01E IADD pos", imm_ex1_ex2_val, x"22345678");
                            check_ccr  ("0x01E IADD pos", imm_ccr_val, "000");
                        when x"020" =>
                            check_slv32("0x020 IADD -1", imm_ex1_ex2_val, x"80000000");
                            check_ccr  ("0x020 IADD -1", imm_ccr_val, "110");
                        when x"022" =>
                            check_slv32("0x022 IADD wrap0", imm_ex1_ex2_val, x"00000000");
                            check_ccr  ("0x022 IADD wrap0", imm_ccr_val, "101");
                        when x"024" =>
                            check_slv32("0x024 IADD 0-100", imm_ex1_ex2_val, x"FFFFFF9C");
                            check_ccr  ("0x024 IADD 0-100", imm_ccr_val, "010");
                        when x"026" =>
                            check_slv32("0x026 LDM 7FFFFFFF", imm_ex1_ex2_val, x"7FFFFFFF");
                            check_ccr  ("0x026 LDM CCR pres", imm_ccr_val, "010");
                        when x"028" =>
                            check_slv32("0x028 IADD 7FFFFFFF+1", imm_ex1_ex2_val, x"80000000");
                            check_ccr  ("0x028 IADD 7FFFFFFF+1", imm_ccr_val, "010");
                        when x"02A" =>
                            check_slv32("0x02A IADD 7FFFFFFF+80000001", imm_ex1_ex2_val, x"00000000");
                            check_ccr  ("0x02A IADD 7FFFFFFF+80000001", imm_ccr_val, "101");

                        -- 3. SHL
                        when x"02E" =>
                            check_slv32("0x02E SHL 0", imm_ex1_ex2_val, x"00000005");
                            check_ccr  ("0x02E SHL 0 clears C", imm_ccr_val, "000");
                        when x"032" =>
                            check_slv32("0x032 SHL 1 C=1", imm_ex1_ex2_val, x"00000002");
                            check_ccr  ("0x032 SHL 1 C=1", imm_ccr_val, "100");
                        when x"036" =>
                            check_slv32("0x036 SHL 1 N=1 C=0", imm_ex1_ex2_val, x"80000000");
                            check_ccr  ("0x036 SHL 1 N=1 C=0", imm_ccr_val, "010");
                        when x"038" =>
                            check_slv32("0x038 SHL 1 Z=1 C=1", imm_ex1_ex2_val, x"00000000");
                            check_ccr  ("0x038 SHL 1 Z=1 C=1", imm_ccr_val, "101");
                        when x"03C" =>
                            check_slv32("0x03C SHL 31 N=1 C=0", imm_ex1_ex2_val, x"80000000");
                            check_ccr  ("0x03C SHL 31 N=1 C=0", imm_ccr_val, "010");
                        when x"040" =>
                            check_slv32("0x040 SHL 31 Z=1 C=1", imm_ex1_ex2_val, x"00000000");
                            check_ccr  ("0x040 SHL 31 Z=1 C=1", imm_ccr_val, "101");
                        when x"044" =>
                            check_slv32("0x044 SHL 4", imm_ex1_ex2_val, x"00000F00");
                            check_ccr  ("0x044 SHL 4", imm_ccr_val, "000");

                        -- 4. SHR (logical, C unchanged)
                        when x"046" => check_ccr("0x046 SETC", imm_ccr_val, "100");
                        when x"049" =>
                            check_slv32("0x049 SHR 0", imm_ex1_ex2_val, x"80000000");
                            check_ccr  ("0x049 SHR 0 C=1 pres", imm_ccr_val, "110");
                        when x"04B" =>
                            check_slv32("0x04B SHR 1 logical", imm_ex1_ex2_val, x"40000000");
                            check_ccr  ("0x04B SHR 1 C=1 pres", imm_ccr_val, "100");
                        when x"04F" =>
                            check_slv32("0x04F SHR 1 zero", imm_ex1_ex2_val, x"00000000");
                            check_ccr  ("0x04F SHR 1 Z=1 C=1 pres", imm_ccr_val, "101");
                        when x"053" =>
                            check_slv32("0x053 SHL 0 clears C", imm_ex1_ex2_val, x"80000001");
                            check_ccr  ("0x053 SHL 0 clears C", imm_ccr_val, "010");
                        when x"055" =>
                            check_slv32("0x055 SHR 1 LSB=1 C=0 pres", imm_ex1_ex2_val, x"40000000");
                            check_ccr  ("0x055 SHR 1 C=0 pres", imm_ccr_val, "000");
                        when x"059" =>
                            check_slv32("0x059 SHR 31", imm_ex1_ex2_val, x"00000001");
                            check_ccr  ("0x059 SHR 31 C=0 pres", imm_ccr_val, "000");

                        -- 5. SWAP CCR check
                        when x"063" => check_ccr("0x063 SWAP CCR pres", imm_ccr_val, "100");
                        when others => null;
                    end case;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_imm did not reach HLT within 250 cycles" severity error;
            end if;
            for i in 1 to 6 loop
                was_out_imm := (imm_id_ex1_ex1(4) = '1');
                tick;
                if was_out_imm then
                    out_checks_imm := out_checks_imm + 1;
                    case imm_ex1_ex2_pc is
                        when x"0A5" => check_slv32("dut_imm Final R6 (drain)", out_port_imm, x"00000001");
                        when x"0A6" => check_slv32("dut_imm Final R7 (drain)", out_port_imm, x"00000002");
                        when others => null;
                    end case;
                end if;
            end loop;

            check_int("dut_imm MOVS count", movs_idx, 6);
            check_int("dut_imm OUT count",  out_checks_imm, 21);
            check_slv32("dut_imm Drained OUT (R7)", out_port_imm, x"00000002");
            check_slv12("dut_imm Final SP", imm_sp_val, x"FFF");
            report "[PASS] dut_imm (LDM, IADD, SHL, SHR, SWAP S3/D4/C1) verified" severity note;

            -- ================================================================
            -- PHASE 2: dut_mem (mem/m2_mem_stack_hazards.mem)
            -- ================================================================
            xchk_imm <= false;
            rst_mem <= '1';
            wait for 1 ns;
            tick; -- Wait_M0 -> Load_PC
            tick; -- Load_PC -> RUN
            if mem_rst_eff /= '0' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_mem RUN rst_eff /= 0" severity error;
            end if;
            xchk_mem <= true;

            check_slv12("dut_mem boot PC",  mem_pc_f1,   x"020");
            check_slv12("dut_mem boot SP",  mem_sp_val,  x"FFF");
            check_ccr  ("dut_mem boot CCR", mem_ccr_val, "000");
            report "[PASS] dut_mem boot PC <= M[0] = 0x020 & SP = 0xFFF & zero U/X" severity note;

            saw_hlt     := false;
            cycles      := 0;
            was_out_mem := false;

            while not saw_hlt and cycles < 500 loop
                was_out_mem := (mem_id_ex1_ex1(4) = '1');
                tick;
                cycles := cycles + 1;

                if mem_hlt_halted = '1' then
                    saw_hlt := true;
                end if;

                if was_out_mem then
                    out_checks_mem := out_checks_mem + 1;
                    case mem_ex1_ex2_pc is
                        when x"04F" => check_slv32("0x04F LDD +4",          out_port_mem, x"CAFEBABE");
                        when x"050" => check_slv32("0x050 LDD -2",          out_port_mem, x"12345678");
                        when x"051" => check_slv32("0x051 LDD +2047",       out_port_mem, x"BEEF0001");
                        when x"052" => check_slv32("0x052 LDD -2048",       out_port_mem, x"DEAD0002");
                        when x"053" => check_slv32("0x053 STD->LDD R0",     out_port_mem, x"5A5A3C3C");
                        when x"066" => check_slv32("0x066 POP R4",          out_port_mem, x"33333333");
                        when x"067" => check_slv32("0x067 POP R5",          out_port_mem, x"22222222");
                        when x"068" => check_slv32("0x068 POP R6",          out_port_mem, x"11111111");
                        when x"080" => check_slv32("0x080 PUSH FwdB 3-slot",out_port_mem, x"44444444");
                        when x"081" => check_slv32("0x081 PUSH FwdB 2-slot",out_port_mem, x"22222223");
                        when x"082" => check_slv32("0x082 PUSH FwdB 1-slot",out_port_mem, x"55555555");
                        when x"0AB" => check_slv32("0x0AB LDD 1-op R4",     out_port_mem, x"00000035");
                        when x"0AC" => check_slv32("0x0AC LDD 2-op R5",     out_port_mem, x"00000045");
                        when x"0D6" => check_slv32("0x0D6 POP 1-op R4",     out_port_mem, x"00000069");
                        when x"0D7" => check_slv32("0x0D7 POP 2-op R5",     out_port_mem, x"00000131");
                        when x"115" => check_slv32("0x115 LDD R0->ADD R4",  out_port_mem, x"00001077");
                        when x"121" => check_slv32("0x121 W8 PUSH->LDM",    out_port_mem, x"00000008");
                        when x"12D" => check_slv32("0x12D W8 STD->IADD",    out_port_mem, x"00000108");
                        when x"134" => check_slv32("0x134 W8 LDD->LDM",     out_port_mem, x"ABCD0008");
                        when x"13B" => check_slv32("0x13B W8 POP->LDD",     out_port_mem, x"00000077");
                        when x"14A" => check_slv32("0x14A SWAP+f2 -> IADD", out_port_mem, x"55667789");
                        when x"14B" => check_slv32("0x14B SWAP+f2 R1",      out_port_mem, x"55667788");
                        when x"14C" => check_slv32("0x14C SWAP+f2 R2",      out_port_mem, x"11223344");
                        when x"155" => check_slv32("0x155 SWAP2+f2 R1",     out_port_mem, x"11223344");
                        when x"156" => check_slv32("0x156 SWAP2+f2 R2",     out_port_mem, x"55667788");
                        when x"157" => check_slv32("0x157 SWAP2+f2->LDM R6",out_port_mem, x"55556666");
                        when x"15B" => check_slv32("dut_mem Final R0",      out_port_mem, x"11223344");
                        when x"15C" => check_slv32("dut_mem Final R1",      out_port_mem, x"11223344");
                        when x"15D" => check_slv32("dut_mem Final R2",      out_port_mem, x"55667788");
                        when x"15E" => check_slv32("dut_mem Final R3",      out_port_mem, x"ABCD0008");
                        when x"15F" => check_slv32("dut_mem Final R4",      out_port_mem, x"00000077");
                        when x"160" => check_slv32("dut_mem Final R5",      out_port_mem, x"55667789");
                        when x"161" => check_slv32("dut_mem Final R6",      out_port_mem, x"55556666");
                        when x"162" => check_slv32("dut_mem Final R7",      out_port_mem, x"00000220");
                        when others => null;
                    end case;
                end if;

                if not saw_hlt then
                    -- Track Load-Use & R0 false-stall & W8_IMM32 cycles while instruction is in IF/ID
                    if mem_stall_id = '1' then
                        case mem_if_id_pc is
                            when x"09E" => st_09e := st_09e + 1;
                            when x"0A1" => st_0a1 := st_0a1 + 1;
                            when x"0A5" => st_0a5 := st_0a5 + 1;
                            when x"0AA" => st_0aa := st_0aa + 1;
                            when x"0C3" => st_0c3 := st_0c3 + 1;
                            when x"0C5" => st_0c5 := st_0c5 + 1;
                            when x"0C8" => st_0c8 := st_0c8 + 1;
                            when x"0CC" => st_0cc := st_0cc + 1;
                            when x"0CE" => st_0ce := st_0ce + 1;
                            when x"0D1" => st_0d1 := st_0d1 + 1;
                            when x"0E5" => st_0e5 := st_0e5 + 1;
                            when x"0E7" => st_0e7 := st_0e7 + 1;
                            when x"0F6" => st_0f6 := st_0f6 + 1;
                            when x"0F7" => st_0f7 := st_0f7 + 1;
                            when x"0FA" => st_0fa := st_0fa + 1;
                            when x"100" => st_100 := st_100 + 1;
                            when x"105" => st_105 := st_105 + 1;
                            when x"10F" => st_10f := st_10f + 1;
                            when x"114" => st_114 := st_114 + 1;
                            when x"11F" => st_11f := st_11f + 1;
                            when x"12B" => st_12b := st_12b + 1;
                            when x"132" => st_132 := st_132 + 1;
                            when x"139" => st_139 := st_139 + 1;
                            when others => null;
                        end case;
                    end if;

                    if mem_w8_imm32 = '1' then
                        case mem_if_id_pc is
                            when x"11F" => w8_11f := w8_11f + 1;
                            when x"12B" => w8_12b := w8_12b + 1;
                            when x"132" => w8_132 := w8_132 + 1;
                            when x"139" => w8_139 := w8_139 + 1;
                            when others => null;
                        end case;
                    end if;

                    -- Check SWAP + f2_invalid collision in IF/ID (NOT IS_SWP preserves MOVS)
                    if mem_cu_is_swp = '1' and mem_if_id_pc = x"147" then
                        saw_swp_147 := true;
                        if mem_f2_invalid /= '1' then
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] 0x147 SWAP expected f2_invalid=1" severity error;
                        end if;
                        if mem_flush_if_id /= '0' then
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] 0x147 SWAP expected flush_if_id=0 (NOT IS_SWP)" severity error;
                        end if;
                    end if;

                    if mem_cu_is_swp = '1' and mem_if_id_pc = x"151" then
                        saw_swp_151 := true;
                        if mem_f2_invalid /= '1' then
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] 0x151 SWAP expected f2_invalid=1" severity error;
                        end if;
                        if mem_flush_if_id /= '0' then
                            fail_cnt <= fail_cnt + 1;
                            report "[FAIL] 0x151 SWAP expected flush_if_id=0 (NOT IS_SWP)" severity error;
                        end if;
                    end if;

                    -- PUSH FwdB checks in EX1 (qualified by MemWrite=1 so NOP bubbles are ignored)
                    if mem_id_ex1_m = "010" or mem_id_ex1_m = "100" or mem_id_ex1_m = "110" or mem_id_ex1_m = "111" then
                        case mem_id_ex1_pc is
                            when x"06A" => check_fwd("0x06A PUSH 1-slot FwdB", mem_fwd_a, "00", mem_fwd_b, "01");
                            when x"071" => check_fwd("0x071 PUSH 2-slot FwdB", mem_fwd_a, "00", mem_fwd_b, "10");
                            when x"079" => check_fwd("0x079 PUSH 3-slot FwdB", mem_fwd_a, "00", mem_fwd_b, "11");
                            when others => null;
                        end case;
                    end if;

                    -- Verify exact memory writes (addr + data) & SP progression in EX2/MEM
                    -- Qualified by MemoryOP=1 (mem_ex2_mem_m /= "000") so NOP bubbles are ignored
                    if mem_ex2_mem_m /= "000" then
                        case mem_ex2_mem_pc is
                            when x"025" => check_mem_wr("0x025 STD +4",      x"204", x"CAFEBABE");
                            when x"029" => check_mem_wr("0x029 STD -2",      x"1FE", x"12345678");
                            when x"02F" => check_mem_wr("0x02F STD +2047",   x"8FF", x"BEEF0001");
                            when x"035" => check_mem_wr("0x035 STD -2048",   x"200", x"DEAD0002");
                            when x"048" => check_mem_wr("0x048 STD +8",      x"208", x"5A5A3C3C");
                            when x"05D" => check_slv12("SP before 0x05D PUSH", mem_sp_val, x"FFF");
                                           check_mem_wr("0x05D PUSH R1",     x"FFF", x"11111111");
                            when x"05E" => check_slv12("SP after 0x05D PUSH",  mem_sp_val, x"FFE");
                                           check_mem_wr("0x05E PUSH R2",     x"FFE", x"22222222");
                                           sp_hist_ok := sp_hist_ok + 1;
                            when x"05F" => check_slv12("SP after 0x05E PUSH",  mem_sp_val, x"FFD");
                                           check_mem_wr("0x05F PUSH R3",     x"FFD", x"33333333");
                                           sp_hist_ok := sp_hist_ok + 1;
                            when x"060" => check_slv12("SP after 0x05F PUSH",  mem_sp_val, x"FFC");
                                           check_slv12("0x060 POP addr",     mem_addr_muxed, x"FFD");
                                           sp_hist_ok := sp_hist_ok + 1;
                            when x"061" => check_slv12("SP after 0x060 POP",   mem_sp_val, x"FFD");
                                           check_slv12("0x061 POP addr",     mem_addr_muxed, x"FFE");
                                           sp_hist_ok := sp_hist_ok + 1;
                            when x"062" => check_slv12("SP after 0x061 POP",   mem_sp_val, x"FFE");
                                           check_slv12("0x062 POP addr",     mem_addr_muxed, x"FFF");
                                           sp_hist_ok := sp_hist_ok + 1;
                            when x"06A" => check_mem_wr("0x06A PUSH 1-slot", x"FFF", x"55555555");
                            when x"071" => check_mem_wr("0x071 PUSH 2-slot", x"FFE", x"22222223");
                            when x"079" => check_mem_wr("0x079 PUSH 3-slot", x"FFD", x"44444444");
                            when x"0CE" => check_mem_wr("0x0CE POP->STD data", x"215", x"000000C8");
                            when x"0D1" => check_mem_wr("0x0D1 POP->STD base", x"216", x"00000005");
                            when x"127" => check_mem_wr("0x127 STD 0x08",    x"221", x"00000008");
                            when x"14D" => check_mem_wr("0x14D STD SWAP",    x"222", x"55667788");
                            when others => null;
                        end case;
                    end if;

                    -- CCR preservation checks
                    case mem_ex1_ex2_pc is
                        when x"020" => check_ccr("0x020 SETC", mem_ccr_val, "100");
                        when x"04A" => check_ccr("0x04A LDD CCR pres", mem_ccr_val, "100");
                        when x"062" => check_ccr("0x062 POP CCR pres", mem_ccr_val, "100");
                        when others => null;
                    end case;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_mem did not reach HLT within 500 cycles" severity error;
            end if;
            for i in 1 to 6 loop
                was_out_mem := (mem_id_ex1_ex1(4) = '1');
                tick;
                if was_out_mem then
                    out_checks_mem := out_checks_mem + 1;
                    case mem_ex1_ex2_pc is
                        when x"161" => check_slv32("dut_mem Final R6 (drain)", out_port_mem, x"55556666");
                        when x"162" => check_slv32("dut_mem Final R7 (drain)", out_port_mem, x"00000220");
                        when others => null;
                    end case;
                end if;
            end loop;

            -- Verify memory write checks, OUT count & SP sequence count
            check_int("Memory write bus checks", wr_checks, 15);
            check_int("dut_mem OUT count",       out_checks_mem, 34);
            check_int("SP nested PUSH/POP checks", sp_hist_ok, 5);
            check_slv12("dut_mem Final SP", mem_sp_val, x"FFF");
            check_slv32("dut_mem Drained OUT (R7)", out_port_mem, x"00000220");

            -- Verify Load-Use stall counts (LDD & POP)
            check_int("0x09E LDD->ADD Port A stalls", st_09e, 2);
            check_int("0x0A1 LDD->ADD Port B stalls", st_0a1, 2);
            check_int("0x0A5 LDD+1op->ADD stalls",    st_0a5, 1);
            check_int("0x0AA LDD+2op->ADD stalls",    st_0aa, 0);
            check_int("0x0C3 POP->ADD Port A stalls", st_0c3, 3);
            check_int("0x0C5 POP->ADD Port B stalls", st_0c5, 3);
            check_int("0x0C8 POP+1op->ADD stalls",    st_0c8, 2);
            check_int("0x0CC POP+2op->ADD stalls",    st_0cc, 1);
            -- 2-word STD immediately after 1-word POP: 3 load-use stalls + 1 W8_IMM32 stall = 4
            check_int("0x0CE POP->STD data stalls",   st_0ce, 4);
            check_int("0x0D1 POP->STD base stalls",   st_0d1, 4);

            -- Verify ReadA/ReadB R0 false-stall guard
            check_int("0x0E5 POP R0 -> LDM stalls",   st_0e5, 0);
            check_int("0x0E7 POP R0 -> IN stalls",    st_0e7, 0);
            check_int("0x0F6 POP R0 -> POP stalls",   st_0f6, 0);
            check_int("0x0F7 POP R0 -> ADD stalls",   st_0f7, 1);
            check_int("0x0FA LDD R0 -> LDM stalls",   st_0fa, 0);
            check_int("0x100 LDD R0 -> IN stalls",    st_100, 0);
            check_int("0x105 LDD R0 -> NOP stalls",   st_105, 0);
            check_int("0x10F LDD R0 -> POP stalls",   st_10f, 0);
            check_int("0x114 LDD R0 -> ADD stalls",   st_114, 2);

            -- Verify W8_IMM32 collisions & SWAP+f2_invalid
            check_int("0x11F PUSH->LDM w8_imm32",     w8_11f, 1);
            check_int("0x11F PUSH->LDM stall_id",     st_11f, 1);
            check_int("0x12B STD->IADD w8_imm32",     w8_12b, 1);
            check_int("0x12B STD->IADD stall_id",     st_12b, 1);
            check_int("0x132 LDD->LDM w8_imm32",      w8_132, 1);
            check_int("0x132 LDD->LDM stall_id",      st_132, 1);
            check_int("0x139 POP->LDD w8_imm32",      w8_139, 1);
            check_int("0x139 POP->LDD stall_id",      st_139, 1);

            if not saw_swp_147 then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] did not observe 0x147 SWAP collision" severity error;
            end if;
            if not saw_swp_151 then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] did not observe 0x151 SWAP collision" severity error;
            end if;

            report "[PASS] dut_mem (LDD/STD, PUSH/POP, D2/D3 Load-Use, R0 guard, S1 W8_IMM32 & SWAP+F2_invalid) verified" severity note;

            -- ================================================================
            -- Summary
            -- ================================================================
            wait for 1 ns;
            if fail_cnt + xfail_cnt = 0 then
                report "ALL TESTS PASSED (Milestone 2)" severity note;
            else
                report "[FAIL] Milestone 2 finished with " & integer'image(fail_cnt + xfail_cnt) & " error(s)" severity error;
            end if;

            done <= true;
            wait;
        end process stim;
    end block monitor_blk;

end architecture tb;
