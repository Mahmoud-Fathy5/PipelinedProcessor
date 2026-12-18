library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Milestone 1 Self-Checking Testbench (VHDL-2008 external names for internal inspection)
-- Tests:
--   1. dut_boot (mem/m1_boot_alu.mem):
--      - Boot PC <= M[0] (0x010), SP=0xFFF, CCR="000", OUT=0, R0..R7=0, zero U/X
--      - Group A (NOT, INC, MOV, ADD, SUB, AND, CMP) & Group D (NOP, SETC, IN, OUT, HLT)
--      - Flag updates (Z, N, C) & preservation (IN, MOV, AND C-preserve, NOT C-preserve, SETC Z/N-preserve)
--      - HLT drain of older in-flight instructions & freeze of PC / IF_ID
--      - 1-cycle reset recovery & sub-cycle (< 1 clk) reset recovery via RST_FSM
--   2. dut_haz (mem/m1_hazards_s2_d1.mem):
--      - Boot PC <= M[0] (0x020), zero U/X
--      - S2 half-cycle RegFile WB-to-ID timing (4-instruction gap, Port A & Port B)
--      - D1 EX1 forwarding: 1-slot, 2-slot, 3-slot gaps into Port A & Port B
--      - Priority EX1/EX2 > EX2/MEM > MEM/WB
--      - IN -> dependent ALU (0 stalls) & ALU -> OUT (0 stalls, FwdB -> OUT.PORT)
--      - R0 as normal GPR (forwarding, writeback, CMP RegWrite=0 non-forwarding)
entity m1_tb is
    generic(ENABLE_DYNAMIC_BP : boolean := true);
end entity m1_tb;

architecture tb of m1_tb is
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

    -- dut_boot ports
    signal rst_boot      : std_logic := '0';
    signal in_port_boot  : std_logic_vector(31 downto 0) := (others => '0');
    signal out_port_boot : std_logic_vector(31 downto 0);

    -- dut_haz ports
    signal rst_haz       : std_logic := '0';
    signal in_port_haz   : std_logic_vector(31 downto 0) := (others => '0');
    signal out_port_haz  : std_logic_vector(31 downto 0);

    -- X-check enable flags (armed after initial reset completes)
    signal xchk_boot     : boolean := false;
    signal xchk_haz      : boolean := false;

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

    dut_boot : processor
        generic map(
            INIT_FILE => "mem/m1_boot_alu.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP
        )
        port map(
            clk      => clk,
            rst      => rst_boot,
            intr     => '0',
            in_port  => in_port_boot,
            out_port => out_port_boot
        );

    dut_haz : processor
        generic map(
            INIT_FILE => "mem/m1_hazards_s2_d1.mem", ENABLE_DYNAMIC_BP => ENABLE_DYNAMIC_BP
        )
        port map(
            clk      => clk,
            rst      => rst_haz,
            intr     => '0',
            in_port  => in_port_haz,
            out_port => out_port_haz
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

    -- Placed after dut_boot/dut_haz so external names resolve after DUT elaboration
    monitor_blk : block
        -- VHDL-2008 External Names: dut_boot internal signals
        alias boot_rst_eff       : std_logic is << signal .m1_tb.dut_boot.rst_eff : std_logic >>;
        alias boot_pc_f1         : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_boot.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias boot_sp_val        : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_boot.sp_val : std_logic_vector(11 downto 0) >>;
        alias boot_ccr_val       : std_logic_vector(2 downto 0) is << signal .m1_tb.dut_boot.ccr_val : std_logic_vector(2 downto 0) >>;
        alias boot_hlt_halted    : std_logic is << signal .m1_tb.dut_boot.hlt_halted : std_logic >>;
        alias boot_if_id_pc      : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_boot.if_id_pc : std_logic_vector(11 downto 0) >>;
        alias boot_if_id_instr   : std_logic_vector(31 downto 0) is << signal .m1_tb.dut_boot.if_id_instr : std_logic_vector(31 downto 0) >>;
        alias boot_id_ex1_pc     : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_boot.id_ex1_pc : std_logic_vector(11 downto 0) >>;
        alias boot_id_ex1_ex1    : std_logic_vector(6 downto 0) is << signal .m1_tb.dut_boot.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias boot_ex1_ex2_pc    : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_boot.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        alias boot_rf_rd1        : std_logic_vector(31 downto 0) is << signal .m1_tb.dut_boot.rf_read_data1 : std_logic_vector(31 downto 0) >>;
        alias boot_rf_rd2        : std_logic_vector(31 downto 0) is << signal .m1_tb.dut_boot.rf_read_data2 : std_logic_vector(31 downto 0) >>;
        alias boot_wb_reg_write  : std_logic is << signal .m1_tb.dut_boot.wb_reg_write : std_logic >>;
        alias boot_mem_wb_d      : std_logic_vector(2 downto 0) is << signal .m1_tb.dut_boot.mem_wb_d : std_logic_vector(2 downto 0) >>;
        alias boot_wb_write_data : std_logic_vector(31 downto 0) is << signal .m1_tb.dut_boot.wb_write_data : std_logic_vector(31 downto 0) >>;

        -- VHDL-2008 External Names: dut_haz internal signals
        alias haz_rst_eff        : std_logic is << signal .m1_tb.dut_haz.rst_eff : std_logic >>;
        alias haz_pc_f1          : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_haz.pc_f1 : std_logic_vector(11 downto 0) >>;
        alias haz_sp_val         : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_haz.sp_val : std_logic_vector(11 downto 0) >>;
        alias haz_ccr_val        : std_logic_vector(2 downto 0) is << signal .m1_tb.dut_haz.ccr_val : std_logic_vector(2 downto 0) >>;
        alias haz_hlt_halted     : std_logic is << signal .m1_tb.dut_haz.hlt_halted : std_logic >>;
        alias haz_id_ex1_pc      : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_haz.id_ex1_pc : std_logic_vector(11 downto 0) >>;
        alias haz_id_ex1_ex1     : std_logic_vector(6 downto 0) is << signal .m1_tb.dut_haz.id_ex1_ex1 : std_logic_vector(6 downto 0) >>;
        alias haz_fwd_a          : std_logic_vector(1 downto 0) is << signal .m1_tb.dut_haz.fwd_a : std_logic_vector(1 downto 0) >>;
        alias haz_fwd_b          : std_logic_vector(1 downto 0) is << signal .m1_tb.dut_haz.fwd_b : std_logic_vector(1 downto 0) >>;
        alias haz_ex1_ex2_pc     : std_logic_vector(11 downto 0) is << signal .m1_tb.dut_haz.ex1_ex2_pc : std_logic_vector(11 downto 0) >>;
        alias haz_ex1_ex2_val    : std_logic_vector(31 downto 0) is << signal .m1_tb.dut_haz.ex1_ex2_calc_value : std_logic_vector(31 downto 0) >>;
        alias haz_rf_rd1         : std_logic_vector(31 downto 0) is << signal .m1_tb.dut_haz.rf_read_data1 : std_logic_vector(31 downto 0) >>;
        alias haz_rf_rd2         : std_logic_vector(31 downto 0) is << signal .m1_tb.dut_haz.rf_read_data2 : std_logic_vector(31 downto 0) >>;
        alias haz_wb_reg_write   : std_logic is << signal .m1_tb.dut_haz.wb_reg_write : std_logic >>;
        alias haz_mem_wb_d       : std_logic_vector(2 downto 0) is << signal .m1_tb.dut_haz.mem_wb_d : std_logic_vector(2 downto 0) >>;
        alias haz_wb_write_data  : std_logic_vector(31 downto 0) is << signal .m1_tb.dut_haz.wb_write_data : std_logic_vector(31 downto 0) >>;
    begin

        -- Continuous U/X monitor on key state/output/RegFile read signals after reset
        x_monitor : process(clk)
        begin
            if rising_edge(clk) or falling_edge(clk) then
                if xchk_boot then
                    if is_x(out_port_boot) or is_x(boot_pc_f1) or is_x(boot_sp_val) or
                       is_x(boot_ccr_val) or is_x(boot_rf_rd1) or is_x(boot_rf_rd2) or
                       is_x(boot_hlt_halted) then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_boot U/X detected after reset" severity error;
                    end if;
                end if;
                if xchk_haz then
                    if is_x(out_port_haz) or is_x(haz_pc_f1) or is_x(haz_sp_val) or
                       is_x(haz_ccr_val) or is_x(haz_rf_rd1) or is_x(haz_rf_rd2) or
                       is_x(haz_hlt_halted) then
                        xfail_cnt <= xfail_cnt + 1;
                        report "[FAIL] dut_haz U/X detected after reset" severity error;
                    end if;
                end if;
            end if;
        end process x_monitor;

        -- Drive IN.PORT for dut_boot whenever an IN instruction enters EX1
        in_drv_boot : process(boot_id_ex1_pc, boot_id_ex1_ex1)
        begin
            if boot_id_ex1_ex1(5) = '1' then
                case boot_id_ex1_pc is
                    when x"01A" => in_port_boot <= x"00000005";
                    when x"01B" => in_port_boot <= x"00000003";
                    when x"022" => in_port_boot <= x"80000000";
                    when x"023" => in_port_boot <= x"80000001";
                    when x"028" => in_port_boot <= x"FFFFFFFF";
                    when x"02B" => in_port_boot <= x"7FFFFFFF";
                    when x"02D" => in_port_boot <= x"FFFFFFFF";
                    when x"02F" => in_port_boot <= x"0000000A";
                    when x"030" => in_port_boot <= x"0000000A";
                    when x"032" => in_port_boot <= x"00000014";
                    when x"046" => in_port_boot <= x"DEADBEF1"; -- behind HLT (must not execute)
                    when others => in_port_boot <= x"00000000";
                end case;
            else
                in_port_boot <= x"00000000";
            end if;
        end process in_drv_boot;

        -- Drive IN.PORT for dut_haz whenever an IN instruction enters EX1
        in_drv_haz : process(haz_id_ex1_pc, haz_id_ex1_ex1)
        begin
            if haz_id_ex1_ex1(5) = '1' then
                case haz_id_ex1_pc is
                    when x"020" => in_port_haz <= x"0000000A"; -- 10
                    when x"021" => in_port_haz <= x"00000003"; -- 3
                    when x"04E" => in_port_haz <= x"00000064"; -- 100
                    when x"04F" => in_port_haz <= x"000000C8"; -- 200
                    when x"050" => in_port_haz <= x"0000012C"; -- 300
                    when x"052" => in_port_haz <= x"00000001"; -- 1
                    when x"053" => in_port_haz <= x"00000002"; -- 2
                    when x"056" => in_port_haz <= x"00000032"; -- 50
                    when x"060" => in_port_haz <= x"0000002A"; -- 42
                    when others => in_port_haz <= x"00000000";
                end case;
            else
                in_port_haz <= x"00000000";
            end if;
        end process in_drv_haz;

        stim : process
            variable frozen_pc      : std_logic_vector(11 downto 0);
            variable frozen_ifid_pc : std_logic_vector(11 downto 0);
            variable frozen_ifid_ir : std_logic_vector(31 downto 0);
            variable saw_hlt        : boolean;
            variable cycles         : integer;
            variable saw_r1_wb      : boolean;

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

            procedure check_boot_reset_state(label_str : string) is
            begin
                if is_x(out_port_boot) or is_x(boot_pc_f1) or is_x(boot_sp_val) or
                   is_x(boot_ccr_val) or is_x(boot_rf_rd1) or is_x(boot_rf_rd2) then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & label_str & ": U/X found after reset" severity error;
                end if;
                check_slv12(label_str & " PC", boot_pc_f1, x"010");
                check_slv12(label_str & " SP", boot_sp_val, x"FFF");
                check_ccr(label_str & " CCR", boot_ccr_val, "000");
                check_slv32(label_str & " OUT", out_port_boot, x"00000000");
                if boot_hlt_halted /= '0' then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & label_str & " hlt_halted /= 0" severity error;
                end if;
            end procedure;

            procedure verify_boot_regs_zero_after_reset(label_str : string) is
                variable c : integer := 0;
            begin
                while c < 20 loop
                    tick;
                    c := c + 1;
                    case boot_ex1_ex2_pc is
                        when x"011" => check_slv32(label_str & " R0=0", out_port_boot, x"00000000");
                        when x"012" => check_slv32(label_str & " R1=0", out_port_boot, x"00000000");
                        when x"013" => check_slv32(label_str & " R2=0", out_port_boot, x"00000000");
                        when x"014" => check_slv32(label_str & " R3=0", out_port_boot, x"00000000");
                        when x"015" => check_slv32(label_str & " R4=0", out_port_boot, x"00000000");
                        when x"016" => check_slv32(label_str & " R5=0", out_port_boot, x"00000000");
                        when x"017" => check_slv32(label_str & " R6=0", out_port_boot, x"00000000");
                        when x"018" => check_slv32(label_str & " R7=0", out_port_boot, x"00000000");
                        when x"019" =>
                            check_ccr(label_str & " SETC", boot_ccr_val, "100");
                            exit;
                        when others => null;
                    end case;
                end loop;
                if boot_ex1_ex2_pc /= x"019" then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] " & label_str & ": did not reach 0x019 SETC" severity error;
                end if;
            end procedure;

        begin
            -- ================================================================
            -- PHASE 1: dut_boot (mem/m1_boot_alu.mem)
            -- ================================================================
            rst_boot <= '0';
            rst_haz  <= '0';
            wait for 1 ns;
            assert boot_rst_eff = '1' report "[FAIL] power-up boot_rst_eff /= 1" severity error;
            tick;
            tick;
            rst_boot <= '1';
            wait for 1 ns;
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] boot Wait_M0: rst_eff dropped early" severity error;
            end if;
            tick; -- Edge 1 -> Load_PC
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] boot Load_PC: rst_eff dropped early" severity error;
            end if;
            tick; -- Edge 2 -> RUN
            if boot_rst_eff /= '0' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] boot RUN: rst_eff stayed 1" severity error;
            end if;

            xchk_boot <= true;
            check_boot_reset_state("Power-up boot");
            report "[PASS] dut_boot power-up boot PC <= M[0] = 0x010 & zero U/X" severity note;

            -- Step through m1_boot_alu.asm and check R0..R7=0, CCR, OUT_PORT
            saw_hlt := false;
            cycles  := 0;
            while not saw_hlt and cycles < 100 loop
                tick;
                cycles := cycles + 1;

                if boot_hlt_halted = '1' then
                    saw_hlt := true;
                end if;

                if not saw_hlt then
                    case boot_ex1_ex2_pc is
                        when x"010" => check_ccr("0x010 NOP",  boot_ccr_val, "000");
                        when x"011" => check_slv32("0x011 reset R0", out_port_boot, x"00000000");
                        when x"012" => check_slv32("0x012 reset R1", out_port_boot, x"00000000");
                        when x"013" => check_slv32("0x013 reset R2", out_port_boot, x"00000000");
                        when x"014" => check_slv32("0x014 reset R3", out_port_boot, x"00000000");
                        when x"015" => check_slv32("0x015 reset R4", out_port_boot, x"00000000");
                        when x"016" => check_slv32("0x016 reset R5", out_port_boot, x"00000000");
                        when x"017" => check_slv32("0x017 reset R6", out_port_boot, x"00000000");
                        when x"018" => check_slv32("0x018 reset R7", out_port_boot, x"00000000");
                        when x"019" => check_ccr("0x019 SETC", boot_ccr_val, "100");
                        when x"01A" => check_ccr("0x01A IN R1 (preserve)",  boot_ccr_val, "100");
                        when x"01B" => check_ccr("0x01B IN R2 (preserve)",  boot_ccr_val, "100");
                        when x"01C" => check_ccr("0x01C MOV R3,R1 (pres)",  boot_ccr_val, "100");
                        when x"01D" => check_ccr("0x01D ADD 5+3",           boot_ccr_val, "000");
                        when x"01E" => check_ccr("0x01E SUB 5-3",           boot_ccr_val, "100");
                        when x"01F" => check_ccr("0x01F SUB 3-5",           boot_ccr_val, "010");
                        when x"020" => check_ccr("0x020 SUB 5-5",           boot_ccr_val, "101");
                        when x"021" => check_ccr("0x021 AND C=1 pres",      boot_ccr_val, "100");
                        when x"022" => check_ccr("0x022 IN (preserve)",     boot_ccr_val, "100");
                        when x"023" => check_ccr("0x023 IN (preserve)",     boot_ccr_val, "100");
                        when x"024" => check_ccr("0x024 ADD 8000..+8000..", boot_ccr_val, "100");
                        when x"025" => check_ccr("0x025 AND neg C=1 pres",  boot_ccr_val, "110");
                        when x"026" => check_ccr("0x026 ADD neg no-carry",  boot_ccr_val, "010");
                        when x"027" => check_ccr("0x027 NOT C=0 pres",      boot_ccr_val, "010");
                        when x"028" => check_ccr("0x028 IN (preserve)",     boot_ccr_val, "010");
                        when x"029" => check_ccr("0x029 SETC Z/N pres",     boot_ccr_val, "110");
                        when x"02A" => check_ccr("0x02A NOT zero C=1 pres", boot_ccr_val, "101");
                        when x"02B" => check_ccr("0x02B IN (preserve)",     boot_ccr_val, "101");
                        when x"02C" => check_ccr("0x02C INC 7FFFFFFF",      boot_ccr_val, "010");
                        when x"02D" => check_ccr("0x02D IN (preserve)",     boot_ccr_val, "010");
                        when x"02E" => check_ccr("0x02E INC FFFFFFFF",      boot_ccr_val, "101");
                        when x"02F" => check_ccr("0x02F IN (preserve)",     boot_ccr_val, "101");
                        when x"030" => check_ccr("0x030 IN (preserve)",     boot_ccr_val, "101");
                        when x"031" => check_ccr("0x031 CMP 10-10",         boot_ccr_val, "101");
                        when x"032" => check_ccr("0x032 IN (preserve)",     boot_ccr_val, "101");
                        when x"033" => check_ccr("0x033 CMP 10-20",         boot_ccr_val, "010");
                        when x"034" => check_ccr("0x034 AND zero C=0 pres", boot_ccr_val, "001");
                        when x"035" => check_ccr("0x035 NOT neg C=0 pres",  boot_ccr_val, "010");
                        when x"036" => check_ccr("0x036 CMP 20-10",         boot_ccr_val, "100");
                        when x"037" => check_ccr("0x037 MOV (preserve)",    boot_ccr_val, "100");
                        when x"03B" => check_slv32("Final RegFile R0", out_port_boot, x"80000000");
                        when x"03C" => check_slv32("Final RegFile R1", out_port_boot, x"80000000");
                        when x"03D" => check_slv32("Final RegFile R2", out_port_boot, x"FFFFFFFF");
                        when x"03E" => check_slv32("Final RegFile R3", out_port_boot, x"00000001");
                        when x"03F" => check_slv32("Final RegFile R4", out_port_boot, x"80000000");
                        when x"040" => check_slv32("Final RegFile R5", out_port_boot, x"00000000");
                        when x"041" => check_slv32("Final RegFile R6", out_port_boot, x"0000000A");
                        when x"042" => check_slv32("Final RegFile R7", out_port_boot, x"00000014");
                        when x"043" => check_ccr("0x043 ADD 10+20",         boot_ccr_val, "000");
                        when others => null;
                    end case;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_boot did not reach HLT within 100 cycles" severity error;
            end if;

            frozen_pc      := boot_pc_f1;
            frozen_ifid_pc := boot_if_id_pc;
            frozen_ifid_ir := boot_if_id_instr;
            check_slv12("HLT IF/ID PC", frozen_ifid_pc, x"045");

            saw_r1_wb := false;
            for i in 1 to 10 loop
                tick;
                if boot_hlt_halted /= '1' then
                    fail_cnt <= fail_cnt + 1;
                    report "[FAIL] hlt_halted dropped without reset" severity error;
                end if;
                check_slv12("HLT frozen PC_F1", boot_pc_f1, frozen_pc);
                check_slv12("HLT frozen IF/ID PC", boot_if_id_pc, frozen_ifid_pc);
                check_slv32("HLT frozen IF/ID instr", boot_if_id_instr, frozen_ifid_ir);
                if boot_wb_reg_write = '1' and boot_mem_wb_d = "001" and boot_wb_write_data = x"0000001E" then
                    saw_r1_wb := true;
                end if;
            end loop;

            if not saw_r1_wb then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] 0x043 ADD R1=30 did not drain through WB during HLT" severity error;
            end if;
            check_slv32("HLT drained OUT_PORT (0x044)", out_port_boot, x"0000001E");
            check_ccr("HLT final CCR", boot_ccr_val, "000");
            report "[PASS] dut_boot Group A/D flags, RegFile R0..R7, HLT drain & freeze verified" severity note;

            -- ================================================================
            -- PHASE 1B: 1-cycle reset test on dut_boot (exiting HLT, non-zero regs)
            -- ================================================================
            wait for 2 ns;
            rst_boot <= '0';
            wait for 1 ns;
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] 1-cycle reset: rst_eff /= 1 immediately" severity error;
            end if;
            tick; -- 1 rising edge while rst_boot = '0'
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] 1-cycle reset: rst_eff /= 1 during reset edge" severity error;
            end if;
            rst_boot <= '1';
            wait for 1 ns;
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] 1-cycle reset: Wait_M0 rst_eff /= 1 after release" severity error;
            end if;
            tick; -- Edge 1 -> Load_PC
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] 1-cycle reset: Load_PC rst_eff /= 1" severity error;
            end if;
            tick; -- Edge 2 -> RUN
            if boot_rst_eff /= '0' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] 1-cycle reset: RUN rst_eff /= 0" severity error;
            end if;
            check_boot_reset_state("1-cycle reset");
            verify_boot_regs_zero_after_reset("1-cycle reset");
            report "[PASS] dut_boot 1-cycle reset (incl. R0..R7=0 & PC<=M[0]) verified" severity note;

            -- ================================================================
            -- PHASE 1C: Sub-cycle reset test (< 1 clock period, no rising edge inside)
            -- ================================================================
            for i in 1 to 10 loop
                tick;
            end loop;
            wait for 4 ns; -- edge + 5 ns
            rst_boot <= '0';
            wait for 1 ns; -- edge + 6 ns
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] sub-cycle reset: rst_eff /= 1 during 4ns pulse" severity error;
            end if;
            wait for 3 ns; -- edge + 9 ns (4 ns pulse width total)
            rst_boot <= '1';
            wait for 1 ns; -- edge + 10 ns
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] sub-cycle reset: Wait_M0 rst_eff /= 1 after release" severity error;
            end if;
            tick; -- Edge 1 -> Load_PC
            if boot_rst_eff /= '1' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] sub-cycle reset: Load_PC rst_eff /= 1" severity error;
            end if;
            tick; -- Edge 2 -> RUN
            if boot_rst_eff /= '0' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] sub-cycle reset: RUN rst_eff /= 0" severity error;
            end if;
            check_boot_reset_state("Sub-cycle reset");
            verify_boot_regs_zero_after_reset("Sub-cycle reset");
            report "[PASS] dut_boot sub-cycle reset (incl. R0..R7=0 & PC<=M[0]) verified" severity note;

            -- ================================================================
            -- PHASE 2: dut_haz (mem/m1_hazards_s2_d1.mem)
            -- ================================================================
            xchk_boot <= false;
            rst_haz <= '1';
            wait for 1 ns;
            tick; -- Edge 1 -> Load_PC
            tick; -- Edge 2 -> RUN
            if haz_rst_eff /= '0' then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_haz RUN rst_eff /= 0" severity error;
            end if;
            xchk_haz <= true;
            check_slv12("dut_haz boot PC", haz_pc_f1, x"020");
            check_slv12("dut_haz boot SP", haz_sp_val, x"FFF");
            check_ccr("dut_haz boot CCR", haz_ccr_val, "000");
            report "[PASS] dut_haz boot PC <= M[0] = 0x020 & zero U/X" severity note;

            saw_hlt := false;
            cycles  := 0;
            while not saw_hlt and cycles < 130 loop
                tick;
                cycles := cycles + 1;

                if haz_hlt_halted = '1' then
                    saw_hlt := true;
                end if;

                if not saw_hlt then
                    case haz_id_ex1_pc is
                        when x"029" => check_fwd("0x029 S2 Port A (no fwd)", haz_fwd_a, "00", haz_fwd_b, "00");
                        when x"02F" => check_fwd("0x02F S2 Port B (no fwd)", haz_fwd_a, "00", haz_fwd_b, "00");
                        when x"034" => check_fwd("0x034 1-slot Port A",     haz_fwd_a, "01", haz_fwd_b, "00");
                        when x"035" => check_fwd("0x035 1-slot Port A",     haz_fwd_a, "01", haz_fwd_b, "00");
                        when x"036" => check_fwd("0x036 1-slot Port B",     haz_fwd_a, "00", haz_fwd_b, "01");
                        when x"03C" => check_fwd("0x03C 2-slot Port A",     haz_fwd_a, "10", haz_fwd_b, "00");
                        when x"03E" => check_fwd("0x03E 2-slot Port A",     haz_fwd_a, "10", haz_fwd_b, "00");
                        when x"040" => check_fwd("0x040 2-slot Port B",     haz_fwd_a, "00", haz_fwd_b, "10");
                        when x"047" => check_fwd("0x047 3-slot Port A",     haz_fwd_a, "11", haz_fwd_b, "00");
                        when x"04A" => check_fwd("0x04A 3-slot Port B",     haz_fwd_a, "00", haz_fwd_b, "11");
                        when x"051" => check_fwd("0x051 prio EX1>EX2>WB",   haz_fwd_a, "01", haz_fwd_b, "01");
                        when x"055" => check_fwd("0x055 prio EX2>WB",       haz_fwd_a, "10", haz_fwd_b, "10");
                        when x"057" => check_fwd("0x057 IN->INC 1-slot",    haz_fwd_a, "01", haz_fwd_b, "00");
                        when x"058" => check_fwd("0x058 INC->OUT 1-slot",   haz_fwd_a, "00", haz_fwd_b, "01");
                        when x"059" => check_fwd("0x059 2-slot R6",         haz_fwd_a, "10", haz_fwd_b, "00");
                        when x"05B" => check_fwd("0x05B 2-slot OUT",        haz_fwd_a, "00", haz_fwd_b, "10");
                        when x"05C" => check_fwd("0x05C 3-slot R7",         haz_fwd_a, "11", haz_fwd_b, "00");
                        when x"05F" => check_fwd("0x05F 3-slot OUT",        haz_fwd_a, "00", haz_fwd_b, "11");
                        when x"061" => check_fwd("0x061 R0 1-slot",         haz_fwd_a, "01", haz_fwd_b, haz_fwd_b);
                        when x"063" => check_fwd("0x063 R0 2-slot",         haz_fwd_a, "10", haz_fwd_b, "00");
                        when x"064" => check_fwd("0x064 R0 1-slot OUT",     haz_fwd_a, haz_fwd_a, haz_fwd_b, "01");
                        when x"066" => check_fwd("0x066 R0 3-slot + CMP",   haz_fwd_a, "11", haz_fwd_b, "11");
                        when x"06A" => check_fwd("0x06A R0 S2 MOV",         haz_fwd_a, "00", haz_fwd_b, "00");
                        when others => null;
                    end case;

                    case haz_ex1_ex2_pc is
                        when x"025" => check_slv32("0x025 R1=13",             haz_ex1_ex2_val, x"0000000D");
                        when x"029" => check_slv32("0x029 S2 Port A R4=23",   haz_ex1_ex2_val, x"00000017");
                        when x"02A" => check_slv32("0x02A S2+1 Port B R5=16", haz_ex1_ex2_val, x"00000010");
                        when x"02B" => check_slv32("0x02B R6=7",              haz_ex1_ex2_val, x"00000007");
                        when x"02F" => check_slv32("0x02F S2 Port B R7=10",   haz_ex1_ex2_val, x"0000000A");
                        when x"033" => check_slv32("0x033 R1=13",             haz_ex1_ex2_val, x"0000000D");
                        when x"034" => check_slv32("0x034 1-slot A R4=23",    haz_ex1_ex2_val, x"00000017");
                        when x"035" => check_slv32("0x035 1-slot A R5=20",    haz_ex1_ex2_val, x"00000014");
                        when x"036" => check_slv32("0x036 1-slot B R6=30",    haz_ex1_ex2_val, x"0000001E");
                        when x"03A" => check_slv32("0x03A R1=20",             haz_ex1_ex2_val, x"00000014");
                        when x"03C" => check_slv32("0x03C 2-slot A R4=23",    haz_ex1_ex2_val, x"00000017");
                        when x"03E" => check_slv32("0x03E 2-slot A R5=13",    haz_ex1_ex2_val, x"0000000D");
                        when x"040" => check_slv32("0x040 2-slot B R6=23",    haz_ex1_ex2_val, x"00000017");
                        when x"044" => check_slv32("0x044 R1=6",              haz_ex1_ex2_val, x"00000006");
                        when x"047" => check_slv32("0x047 3-slot A R4=16",    haz_ex1_ex2_val, x"00000010");
                        when x"04A" => check_slv32("0x04A 3-slot B R5=19",    haz_ex1_ex2_val, x"00000013");
                        when x"051" => check_slv32("0x051 prio R4=600",       haz_ex1_ex2_val, x"00000258");
                        when x"055" => check_slv32("0x055 prio R5=4",         haz_ex1_ex2_val, x"00000004");
                        when x"056" => check_slv32("0x056 IN R6=50",          haz_ex1_ex2_val, x"00000032");
                        when x"057" => check_slv32("0x057 INC R6=51",         haz_ex1_ex2_val, x"00000033");
                        when x"058" => check_slv32("0x058 OUT R6=51",         out_port_haz,    x"00000033");
                        when x"059" => check_slv32("0x059 ADD R7=54",         haz_ex1_ex2_val, x"00000036");
                        when x"05B" => check_slv32("0x05B OUT R7=54",         out_port_haz,    x"00000036");
                        when x"05C" => check_slv32("0x05C ADD R7=57",         haz_ex1_ex2_val, x"00000039");
                        when x"05F" => check_slv32("0x05F OUT R7=57",         out_port_haz,    x"00000039");
                        when x"060" => check_slv32("0x060 IN R0=42",          haz_ex1_ex2_val, x"0000002A");
                        when x"061" => check_slv32("0x061 INC R0=43",         haz_ex1_ex2_val, x"0000002B");
                        when x"063" => check_slv32("0x063 ADD R0=53",         haz_ex1_ex2_val, x"00000035");
                        when x"064" => check_slv32("0x064 OUT R0=53",         out_port_haz,    x"00000035");
                        when x"066" => check_slv32("0x066 R0+R0 R4=106",      haz_ex1_ex2_val, x"0000006A");
                        when x"06A" => check_slv32("0x06A S2 MOV R0->R1=53",  haz_ex1_ex2_val, x"00000035");
                        when x"06E" => check_slv32("dut_haz RegFile R0",      out_port_haz,    x"00000035");
                        when x"06F" => check_slv32("dut_haz RegFile R1",      out_port_haz,    x"00000035");
                        when x"070" => check_slv32("dut_haz RegFile R2",      out_port_haz,    x"0000000A");
                        when x"071" => check_slv32("dut_haz RegFile R3",      out_port_haz,    x"00000003");
                        when x"072" => check_slv32("dut_haz RegFile R4",      out_port_haz,    x"0000006A");
                        when x"073" => check_slv32("dut_haz RegFile R5",      out_port_haz,    x"00000004");
                        when x"074" => check_slv32("dut_haz RegFile R6",      out_port_haz,    x"00000033");
                        when x"075" => check_slv32("dut_haz RegFile R7",      out_port_haz,    x"00000039");
                        when others => null;
                    end case;
                end if;
            end loop;

            if not saw_hlt then
                fail_cnt <= fail_cnt + 1;
                report "[FAIL] dut_haz did not reach HLT within 130 cycles" severity error;
            end if;

            for i in 1 to 6 loop
                tick;
            end loop;
            check_slv32("dut_haz Final OUT (R7=57)", out_port_haz, x"00000039");
            report "[PASS] dut_haz S2 & D1 forwarding, priority, IN/OUT 0-stall, R0 GPR verified" severity note;

            -- ================================================================
            -- Summary
            -- ================================================================
            wait for 1 ns;
            if fail_cnt + xfail_cnt = 0 then
                report "ALL TESTS PASSED (Milestone 1)" severity note;
            else
                report "[FAIL] Milestone 1 finished with " & integer'image(fail_cnt + xfail_cnt) & " error(s)" severity error;
            end if;

            done <= true;
            wait;
        end process stim;
    end block monitor_blk;

end architecture tb;
