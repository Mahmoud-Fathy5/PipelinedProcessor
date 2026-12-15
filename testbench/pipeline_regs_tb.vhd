library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Testbench for the six pipeline registers in pipeline_regs.vhd.
-- Each register has its own stimulus process / failure counter; all share one clock.
entity pipeline_regs_tb is
end pipeline_regs_tb;

architecture tb of pipeline_regs_tb is
    signal clk : std_logic := '0';

    -- ---------------- pc_f2_reg ----------------
    signal pf_rst, pf_en, pf_fd, pf_flush : std_logic := '0';
    signal pf_pc_in, pf_pc : std_logic_vector(11 downto 0);
    -- ---------------- if_id_reg ----------------
    signal ii_rst, ii_en : std_logic := '0';
    signal ii_instr_in, ii_instr : std_logic_vector(31 downto 0);
    signal ii_pc_in, ii_pc : std_logic_vector(11 downto 0);
    -- ---------------- id_ex1_reg ----------------
    signal ie_rst, ie_flush : std_logic := '0';
    signal ie_rd1_i, ie_rd2_i, ie_imm_i, ie_rd1_o, ie_rd2_o, ie_imm_o : std_logic_vector(31 downto 0);
    signal ie_pc_i, ie_pc_o : std_logic_vector(11 downto 0);
    signal ie_a_i, ie_b_i, ie_d_i, ie_f_i, ie_a_o, ie_b_o, ie_d_o, ie_f_o : std_logic_vector(2 downto 0);
    signal ie_hw_i, ie_hw_o, ie_x2_i, ie_x2_o : std_logic;
    signal ie_x1_i, ie_x1_o : std_logic_vector(6 downto 0);
    signal ie_m_i, ie_m_o   : std_logic_vector(2 downto 0);
    signal ie_wb_i, ie_wb_o : std_logic_vector(1 downto 0);
    -- ---------------- ex1_ex2_reg ----------------
    signal ee_rst, ee_flush : std_logic := '0';
    signal ee_cv_i, ee_cv_o, ee_rd2_i, ee_rd2_o : std_logic_vector(31 downto 0);
    signal ee_rd1_i, ee_rd1_o, ee_imm_i, ee_imm_o, ee_pc_i, ee_pc_o : std_logic_vector(11 downto 0);
    signal ee_d_i, ee_d_o, ee_f_i, ee_f_o : std_logic_vector(2 downto 0);
    signal ee_hw_i, ee_hw_o, ee_x2_i, ee_x2_o : std_logic;
    signal ee_m_i, ee_m_o : std_logic_vector(2 downto 0);
    signal ee_wb_i, ee_wb_o : std_logic_vector(1 downto 0);
    -- ---------------- ex2_mem_reg ----------------
    signal em_rst : std_logic := '0';
    signal em_cv_i, em_cv_o, em_rd2_i, em_rd2_o : std_logic_vector(31 downto 0);
    signal em_ca_i, em_ca_o, em_pc_i, em_pc_o : std_logic_vector(11 downto 0);
    signal em_ccr_i, em_ccr_o, em_d_i, em_d_o : std_logic_vector(2 downto 0);
    signal em_f0_i, em_f0_o, em_hw_i, em_hw_o : std_logic;
    signal em_m_i, em_m_o : std_logic_vector(2 downto 0);
    signal em_wb_i, em_wb_o : std_logic_vector(2 downto 0);
    -- ---------------- mem_wb_reg ----------------
    signal mw_rst : std_logic := '0';
    signal mw_cv_i, mw_cv_o : std_logic_vector(31 downto 0);
    signal mw_d_i, mw_d_o, mw_wb_i, mw_wb_o : std_logic_vector(2 downto 0);
    signal mw_mo_i, mw_mo_o, mw_rr_i, mw_rr_o : std_logic;

    -- ---------------- bit-width totals (sum of 'length of the TB signals bound to ports) ----------------
    constant W_PF_IN  : integer := pf_pc_in'length + 1;
    constant W_PF_OUT : integer := pf_pc'length + 1;
    constant W_II_IN  : integer := ii_instr_in'length + ii_pc_in'length;
    constant W_II_OUT : integer := ii_instr'length + ii_pc'length;
    constant W_IE_IN  : integer := ie_rd1_i'length + ie_rd2_i'length + ie_imm_i'length + ie_pc_i'length
                                 + ie_a_i'length + ie_b_i'length + ie_d_i'length + ie_f_i'length
                                 + 1 + ie_x1_i'length + 1 + ie_m_i'length
                                 + ie_wb_i'length;
    constant W_IE_OUT : integer := ie_rd1_o'length + ie_rd2_o'length + ie_imm_o'length + ie_pc_o'length
                                 + ie_a_o'length + ie_b_o'length + ie_d_o'length + ie_f_o'length
                                 + 1 + ie_x1_o'length + 1 + ie_m_o'length
                                 + ie_wb_o'length;
    constant W_EE_IN  : integer := ee_cv_i'length + ee_rd1_i'length + ee_rd2_i'length + ee_imm_i'length
                                 + ee_pc_i'length + ee_d_i'length + ee_f_i'length + 1
                                 + 1 + ee_m_i'length + ee_wb_i'length;
    constant W_EE_OUT : integer := ee_cv_o'length + ee_rd1_o'length + ee_rd2_o'length + ee_imm_o'length
                                 + ee_pc_o'length + ee_d_o'length + ee_f_o'length + 1
                                 + 1 + ee_m_o'length + ee_wb_o'length;
    constant W_EM_IN  : integer := em_cv_i'length + em_ca_i'length + em_rd2_i'length + em_pc_i'length
                                 + em_ccr_i'length + em_d_i'length + 1 + 1
                                 + em_m_i'length + em_wb_i'length;
    constant W_EM_OUT : integer := em_cv_o'length + em_ca_o'length + em_rd2_o'length + em_pc_o'length
                                 + em_ccr_o'length + em_d_o'length + 1 + 1
                                 + em_m_o'length + em_wb_o'length;
    constant W_MW_IN  : integer := mw_cv_i'length + mw_d_i'length + mw_wb_i'length + 1
                                 + 1;
    constant W_MW_OUT : integer := mw_cv_o'length + mw_d_o'length + mw_wb_o'length + 1
                                 + 1;

    signal d_pf, d_ii, d_ie, d_ee, d_em, d_mw : boolean := false;
    signal f_pf, f_ii, f_ie, f_ee, f_em, f_mw : integer := 0;
    signal all_done : boolean := false;

    -- deterministic pseudo-random vector, distinct per seed
    function pat(seed : integer; w : integer) return std_logic_vector is
        variable v : std_logic_vector(w-1 downto 0);
        variable s : integer;
    begin
        s := (seed * 7919 + 13) mod 65521;
        for i in 0 to w-1 loop
            s := (s * 75 + 74) mod 65537;
            if ((s / 256) mod 2) = 1 then v(i) := '1'; else v(i) := '0'; end if;
        end loop;
        return v;
    end function;

    function pb(seed : integer) return std_logic is
        variable v : std_logic_vector(0 downto 0);
    begin
        v := pat(seed, 1);
        return v(0);
    end function;

    -- field generator: all-ones on every 7th round (guarantees non-zero control values)
    function fld(n : integer; id : integer; w : integer) return std_logic_vector is
        variable o : std_logic_vector(w-1 downto 0) := (others => '1');
    begin
        if (n mod 7) = 3 then return o; end if;
        return pat(n * 64 + id, w);
    end function;

    function fb(n : integer; id : integer) return std_logic is
    begin
        if (n mod 7) = 3 then return '1'; end if;
        return pb(n * 64 + id);
    end function;

    function zeros(w : integer) return std_logic_vector is
        variable o : std_logic_vector(w-1 downto 0) := (others => '0');
    begin
        return o;
    end function;
begin
    -- ======================= DUTs =======================
    u_pf : entity work.pc_f2_reg port map(clk => clk, rst_eff => pf_rst, en => pf_en,
              pc_in => pf_pc_in, f2_flush_d => pf_fd, pc_f2 => pf_pc, f2_flush => pf_flush);

    u_ii : entity work.if_id_reg port map(clk => clk, rst_eff => ii_rst, en => ii_en,
              instr_in => ii_instr_in, pc_in => ii_pc_in, instr => ii_instr, pc => ii_pc);

    u_ie : entity work.id_ex1_reg port map(clk => clk, rst_eff => ie_rst, flush => ie_flush,
              read_data1_i => ie_rd1_i, read_data2_i => ie_rd2_i, imm32_i => ie_imm_i, pc_i => ie_pc_i,
              a_i => ie_a_i, b_i => ie_b_i, d_i => ie_d_i, func_i => ie_f_i, hwint_i => ie_hw_i,
              ex1_i => ie_x1_i, ex2_i => ie_x2_i, m_i => ie_m_i, wb_i => ie_wb_i,
              read_data1_o => ie_rd1_o, read_data2_o => ie_rd2_o, imm32_o => ie_imm_o, pc_o => ie_pc_o,
              a_o => ie_a_o, b_o => ie_b_o, d_o => ie_d_o, func_o => ie_f_o, hwint_o => ie_hw_o,
              ex1_o => ie_x1_o, ex2_o => ie_x2_o, m_o => ie_m_o, wb_o => ie_wb_o);

    u_ee : entity work.ex1_ex2_reg port map(clk => clk, rst_eff => ee_rst, flush => ee_flush,
              calc_value_i => ee_cv_i, read_data1_i => ee_rd1_i, read_data2_i => ee_rd2_i,
              imm_i => ee_imm_i, pc_i => ee_pc_i, d_i => ee_d_i, func_i => ee_f_i,
              hwint_i => ee_hw_i, ex2_i => ee_x2_i, m_i => ee_m_i, wb_i => ee_wb_i,
              calc_value_o => ee_cv_o, read_data1_o => ee_rd1_o, read_data2_o => ee_rd2_o,
              imm_o => ee_imm_o, pc_o => ee_pc_o, d_o => ee_d_o, func_o => ee_f_o,
              hwint_o => ee_hw_o, ex2_o => ee_x2_o, m_o => ee_m_o, wb_o => ee_wb_o);

    u_em : entity work.ex2_mem_reg port map(clk => clk, rst_eff => em_rst,
              calc_value_i => em_cv_i, calc_addr_i => em_ca_i, read_data2_i => em_rd2_i,
              pc_i => em_pc_i, ccr_i => em_ccr_i, d_i => em_d_i, func0_i => em_f0_i,
              hwint_i => em_hw_i, m_i => em_m_i, wb_i => em_wb_i,
              calc_value_o => em_cv_o, calc_addr_o => em_ca_o, read_data2_o => em_rd2_o,
              pc_o => em_pc_o, ccr_o => em_ccr_o, d_o => em_d_o, func0_o => em_f0_o,
              hwint_o => em_hw_o, m_o => em_m_o, wb_o => em_wb_o);

    u_mw : entity work.mem_wb_reg port map(clk => clk, rst_eff => mw_rst,
              calc_value_i => mw_cv_i, d_i => mw_d_i, wb_i => mw_wb_i, mem_op_i => mw_mo_i,
              ret_rti_i => mw_rr_i, calc_value_o => mw_cv_o, d_o => mw_d_o, wb_o => mw_wb_o,
              mem_op_o => mw_mo_o, ret_rti_o => mw_rr_o);

    clk_gen : process
    begin
        while not all_done loop
            clk <= '0'; wait for 10 ns;
            clk <= '1'; wait for 10 ns;
        end loop;
        wait;
    end process clk_gen;

    -- ======================= pc_f2_reg =======================
    p_pf : process
        variable e_pc : std_logic_vector(11 downto 0) := (others => '0');
        variable e_fl : std_logic := '1';
        variable n_bad : integer := 0;
        variable known : boolean := false;
        variable r, en, fd : std_logic;
    begin
        for n in 0 to 119 loop
            if n = 0 or (n mod 13) = 5 then r := '1'; else r := '0'; end if;
            if (n mod 3) /= 1 then en := '1'; else en := '0'; end if;
            if (n mod 4) < 2 then fd := '1'; else fd := '0'; end if;
            if n = 0 then en := '0'; end if;   -- reset must win over a disabled register
            pf_rst <= r; pf_en <= en; pf_fd <= fd;
            pf_pc_in <= pat(n * 64 + 1, 12);
            if r = '1' then
                e_pc := (others => '0'); e_fl := '1'; known := true;
            else
                if en = '1' then e_pc := pat(n * 64 + 1, 12); end if;
                e_fl := fd;
            end if;
            wait until rising_edge(clk);
            wait for 1 ns;
            if known then
                if pf_pc /= e_pc then
                    n_bad := n_bad + 1;
                    report "[FAIL] pc_f2_reg pc_f2 mismatch at step " & integer'image(n)
                           & " rst=" & std_logic'image(r) & " en=" & std_logic'image(en) severity error;
                end if;
                if pf_flush /= e_fl then
                    n_bad := n_bad + 1;
                    report "[FAIL] pc_f2_reg f2_flush mismatch at step " & integer'image(n)
                           & " rst=" & std_logic'image(r) & " en=" & std_logic'image(en)
                           & " exp=" & std_logic'image(e_fl) severity error;
                end if;
            end if;
        end loop;
        -- directed: reset presets f2_flush to 1 with fd=0, clears pc, even with en=0
        pf_pc_in <= X"ABC"; pf_en <= '1'; pf_fd <= '0'; pf_rst <= '0';
        wait until rising_edge(clk); wait for 1 ns;
        pf_rst <= '1'; pf_en <= '0'; pf_fd <= '0';
        wait until rising_edge(clk); wait for 1 ns;
        if pf_pc = X"000" and pf_flush = '1' then
            report "[PASS] pc_f2_reg reset: pc_f2=0, f2_flush preset to 1 (en=0, fd=0)" severity note;
        else
            n_bad := n_bad + 1;
            report "[FAIL] pc_f2_reg reset values" severity error;
        end if;
        -- directed: en=0 holds pc but f2_flush follows fd
        pf_rst <= '0'; pf_en <= '1'; pf_pc_in <= X"5A5"; pf_fd <= '0';
        wait until rising_edge(clk); wait for 1 ns;
        pf_en <= '0'; pf_pc_in <= X"A5A"; pf_fd <= '1';
        wait until rising_edge(clk); wait for 1 ns;
        if pf_pc = X"5A5" and pf_flush = '1' then
            report "[PASS] pc_f2_reg en=0: pc held, f2_flush updates (->1)" severity note;
        else
            n_bad := n_bad + 1;
            report "[FAIL] pc_f2_reg en=0 hold / flush update (1)" severity error;
        end if;
        pf_fd <= '0';
        wait until rising_edge(clk); wait for 1 ns;
        if pf_pc = X"5A5" and pf_flush = '0' then
            report "[PASS] pc_f2_reg en=0: pc held, f2_flush updates (->0)" severity note;
        else
            n_bad := n_bad + 1;
            report "[FAIL] pc_f2_reg en=0 hold / flush update (0)" severity error;
        end if;
        if n_bad = 0 then report "[PASS] pc_f2_reg 120-step model check" severity note; end if;
        f_pf <= n_bad;
        d_pf <= true;
        wait;
    end process p_pf;

    -- ======================= if_id_reg =======================
    p_ii : process
        variable e_i : std_logic_vector(31 downto 0) := (others => '0');
        variable e_p : std_logic_vector(11 downto 0) := (others => '0');
        variable n_bad : integer := 0;
        variable r, en : std_logic;
    begin
        for n in 0 to 119 loop
            if n = 0 or (n mod 11) = 4 then r := '1'; else r := '0'; end if;
            if (n mod 3) /= 1 then en := '1'; else en := '0'; end if;
            if r = '1' and (n mod 2) = 0 then en := '0'; end if;   -- reset with en=0 for some
            ii_rst <= r; ii_en <= en;
            ii_instr_in <= fld(n, 2, 32);
            ii_pc_in    <= fld(n, 3, 12);
            if r = '1' then
                e_i := (others => '0'); e_p := (others => '0');
            elsif en = '1' then
                e_i := fld(n, 2, 32); e_p := fld(n, 3, 12);
            end if;
            wait until rising_edge(clk);
            wait for 1 ns;
            if ii_instr /= e_i then
                n_bad := n_bad + 1;
                report "[FAIL] if_id_reg instr mismatch at step " & integer'image(n) severity error;
            end if;
            if ii_pc /= e_p then
                n_bad := n_bad + 1;
                report "[FAIL] if_id_reg pc mismatch at step " & integer'image(n) severity error;
            end if;
        end loop;
        if n_bad = 0 then report "[PASS] if_id_reg 120-step model check (reset, hold, load)" severity note; end if;
        f_ii <= n_bad;
        d_ii <= true;
        wait;
    end process p_ii;

    -- ======================= id_ex1_reg =======================
    p_ie : process
        variable n_bad : integer := 0;
        variable r, fl, clr : std_logic;
        variable mode : integer;

        procedure cmp(name : string; g, e : std_logic_vector; step : integer) is
        begin
            if g /= e then
                n_bad := n_bad + 1;
                report "[FAIL] id_ex1_reg " & name & " mismatch at step " & integer'image(step)
                       & " rst=" & std_logic'image(r) & " flush=" & std_logic'image(fl) severity error;
            end if;
        end procedure;
        procedure cmp1(name : string; g, e : std_logic; step : integer) is
        begin
            if g /= e then
                n_bad := n_bad + 1;
                report "[FAIL] id_ex1_reg " & name & " mismatch at step " & integer'image(step)
                       & " rst=" & std_logic'image(r) & " flush=" & std_logic'image(fl) severity error;
            end if;
        end procedure;
    begin
        for n in 0 to 149 loop
            mode := (n + 2) mod 5;   -- n=0 -> mode 2 (reset)
            case mode is
                when 0 | 4  => r := '0'; fl := '0';
                when 1      => r := '0'; fl := '1';
                when 2      => r := '1'; fl := '0';
                when others => r := '1'; fl := '1';
            end case;
            clr := r or fl;
            ie_rst <= r; ie_flush <= fl;
            ie_rd1_i <= fld(n, 10, 32); ie_rd2_i <= fld(n, 11, 32); ie_imm_i <= fld(n, 12, 32);
            ie_pc_i  <= fld(n, 13, 12);
            ie_a_i <= fld(n, 14, 3); ie_b_i <= fld(n, 15, 3); ie_d_i <= fld(n, 16, 3);
            ie_f_i <= fld(n, 17, 3);
            ie_hw_i <= fb(n, 18);
            ie_x1_i <= fld(n, 19, 7); ie_x2_i <= fb(n, 20);
            ie_m_i <= fld(n, 21, 3); ie_wb_i <= fld(n, 22, 2);
            wait until rising_edge(clk);
            wait for 1 ns;
            -- data fields are never cleared
            cmp("read_data1", ie_rd1_o, fld(n, 10, 32), n);
            cmp("read_data2", ie_rd2_o, fld(n, 11, 32), n);
            cmp("imm32", ie_imm_o, fld(n, 12, 32), n);
            cmp("pc", ie_pc_o, fld(n, 13, 12), n);
            cmp("a", ie_a_o, fld(n, 14, 3), n);
            cmp("b", ie_b_o, fld(n, 15, 3), n);
            cmp("d", ie_d_o, fld(n, 16, 3), n);
            cmp("func", ie_f_o, fld(n, 17, 3), n);
            if clr = '1' then
                cmp1("hwint", ie_hw_o, '0', n);
                cmp("ex1", ie_x1_o, zeros(7), n);
                cmp1("ex2", ie_x2_o, '0', n);
                cmp("m", ie_m_o, zeros(3), n);
                cmp("wb", ie_wb_o, zeros(2), n);
            else
                cmp1("hwint", ie_hw_o, fb(n, 18), n);
                cmp("ex1", ie_x1_o, fld(n, 19, 7), n);
                cmp1("ex2", ie_x2_o, fb(n, 20), n);
                cmp("m", ie_m_o, fld(n, 21, 3), n);
                cmp("wb", ie_wb_o, fld(n, 22, 2), n);
            end if;
        end loop;
        if n_bad = 0 then
            report "[PASS] id_ex1_reg 150-step check: rst/flush clear control+hwint only, data free-runs, rst priority" severity note;
        end if;
        f_ie <= n_bad;
        d_ie <= true;
        wait;
    end process p_ie;

    -- ======================= ex1_ex2_reg =======================
    p_ee : process
        variable n_bad : integer := 0;
        variable r, fl, clr : std_logic;
        variable mode : integer;

        procedure cmp(name : string; g, e : std_logic_vector; step : integer) is
        begin
            if g /= e then
                n_bad := n_bad + 1;
                report "[FAIL] ex1_ex2_reg " & name & " mismatch at step " & integer'image(step)
                       & " rst=" & std_logic'image(r) & " flush=" & std_logic'image(fl) severity error;
            end if;
        end procedure;
        procedure cmp1(name : string; g, e : std_logic; step : integer) is
        begin
            if g /= e then
                n_bad := n_bad + 1;
                report "[FAIL] ex1_ex2_reg " & name & " mismatch at step " & integer'image(step)
                       & " rst=" & std_logic'image(r) & " flush=" & std_logic'image(fl) severity error;
            end if;
        end procedure;
    begin
        for n in 0 to 149 loop
            mode := (n + 2) mod 5;
            case mode is
                when 0 | 4  => r := '0'; fl := '0';
                when 1      => r := '0'; fl := '1';
                when 2      => r := '1'; fl := '0';
                when others => r := '1'; fl := '1';
            end case;
            clr := r or fl;
            ee_rst <= r; ee_flush <= fl;
            ee_cv_i <= fld(n, 30, 32); ee_rd1_i <= fld(n, 31, 12); ee_rd2_i <= fld(n, 32, 32);
            ee_imm_i <= fld(n, 33, 12); ee_pc_i <= fld(n, 34, 12);
            ee_d_i <= fld(n, 35, 3); ee_f_i <= fld(n, 36, 3);
            ee_hw_i <= fb(n, 37); ee_x2_i <= fb(n, 38);
            ee_m_i <= fld(n, 39, 3); ee_wb_i <= fld(n, 40, 2);
            wait until rising_edge(clk);
            wait for 1 ns;
            cmp("calc_value", ee_cv_o, fld(n, 30, 32), n);
            cmp("read_data1", ee_rd1_o, fld(n, 31, 12), n);
            cmp("read_data2", ee_rd2_o, fld(n, 32, 32), n);
            cmp("imm", ee_imm_o, fld(n, 33, 12), n);
            cmp("pc", ee_pc_o, fld(n, 34, 12), n);
            cmp("d", ee_d_o, fld(n, 35, 3), n);
            cmp("func", ee_f_o, fld(n, 36, 3), n);
            if clr = '1' then
                cmp1("hwint", ee_hw_o, '0', n);
                cmp1("ex2", ee_x2_o, '0', n);
                cmp("m", ee_m_o, zeros(3), n);
                cmp("wb", ee_wb_o, zeros(2), n);
            else
                cmp1("hwint", ee_hw_o, fb(n, 37), n);
                cmp1("ex2", ee_x2_o, fb(n, 38), n);
                cmp("m", ee_m_o, fld(n, 39, 3), n);
                cmp("wb", ee_wb_o, fld(n, 40, 2), n);
            end if;
        end loop;
        if n_bad = 0 then
            report "[PASS] ex1_ex2_reg 150-step check: rst/flush clear ex2/m/wb/hwint only, data free-runs" severity note;
        end if;
        f_ee <= n_bad;
        d_ee <= true;
        wait;
    end process p_ee;

    -- ======================= ex2_mem_reg =======================
    p_em : process
        variable n_bad : integer := 0;
        variable r : std_logic;

        procedure cmp(name : string; g, e : std_logic_vector; step : integer) is
        begin
            if g /= e then
                n_bad := n_bad + 1;
                report "[FAIL] ex2_mem_reg " & name & " mismatch at step " & integer'image(step)
                       & " rst=" & std_logic'image(r) severity error;
            end if;
        end procedure;
        procedure cmp1(name : string; g, e : std_logic; step : integer) is
        begin
            if g /= e then
                n_bad := n_bad + 1;
                report "[FAIL] ex2_mem_reg " & name & " mismatch at step " & integer'image(step)
                       & " rst=" & std_logic'image(r) severity error;
            end if;
        end procedure;
    begin
        for n in 0 to 119 loop
            if n = 0 or (n mod 4) = 2 then r := '1'; else r := '0'; end if;
            em_rst <= r;
            em_cv_i <= fld(n, 50, 32); em_ca_i <= fld(n, 51, 12); em_rd2_i <= fld(n, 52, 32);
            em_pc_i <= fld(n, 53, 12); em_ccr_i <= fld(n, 54, 3); em_d_i <= fld(n, 55, 3);
            em_f0_i <= fb(n, 56); em_hw_i <= fb(n, 57);
            em_m_i <= fld(n, 58, 3); em_wb_i <= fld(n, 59, 3);
            wait until rising_edge(clk);
            wait for 1 ns;
            cmp("calc_value", em_cv_o, fld(n, 50, 32), n);
            cmp("calc_addr", em_ca_o, fld(n, 51, 12), n);
            cmp("read_data2", em_rd2_o, fld(n, 52, 32), n);
            cmp("pc", em_pc_o, fld(n, 53, 12), n);
            cmp("ccr", em_ccr_o, fld(n, 54, 3), n);
            cmp("d", em_d_o, fld(n, 55, 3), n);
            cmp1("func0", em_f0_o, fb(n, 56), n);
            if r = '1' then
                cmp1("hwint", em_hw_o, '0', n);
                cmp("m", em_m_o, zeros(3), n);
                cmp("wb", em_wb_o, zeros(3), n);
            else
                cmp1("hwint", em_hw_o, fb(n, 57), n);
                cmp("m", em_m_o, fld(n, 58, 3), n);
                cmp("wb", em_wb_o, fld(n, 59, 3), n);
            end if;
        end loop;
        if n_bad = 0 then
            report "[PASS] ex2_mem_reg 120-step check: rst clears m/wb/hwint only, data free-runs" severity note;
        end if;
        f_em <= n_bad;
        d_em <= true;
        wait;
    end process p_em;

    -- ======================= mem_wb_reg =======================
    p_mw : process
        variable n_bad : integer := 0;
        variable r : std_logic;

        procedure cmp(name : string; g, e : std_logic_vector; step : integer) is
        begin
            if g /= e then
                n_bad := n_bad + 1;
                report "[FAIL] mem_wb_reg " & name & " mismatch at step " & integer'image(step)
                       & " rst=" & std_logic'image(r) severity error;
            end if;
        end procedure;
        procedure cmp1(name : string; g, e : std_logic; step : integer) is
        begin
            if g /= e then
                n_bad := n_bad + 1;
                report "[FAIL] mem_wb_reg " & name & " mismatch at step " & integer'image(step)
                       & " rst=" & std_logic'image(r) severity error;
            end if;
        end procedure;
    begin
        for n in 0 to 119 loop
            if n = 0 or (n mod 4) = 1 then r := '1'; else r := '0'; end if;
            mw_rst <= r;
            mw_cv_i <= fld(n, 70, 32); mw_d_i <= fld(n, 71, 3); mw_wb_i <= fld(n, 72, 3);
            mw_mo_i <= fb(n, 73); mw_rr_i <= fb(n, 74);
            wait until rising_edge(clk);
            wait for 1 ns;
            cmp("calc_value", mw_cv_o, fld(n, 70, 32), n);
            cmp("d", mw_d_o, fld(n, 71, 3), n);
            if r = '1' then
                cmp("wb", mw_wb_o, zeros(3), n);
                cmp1("mem_op", mw_mo_o, '0', n);
                cmp1("ret_rti", mw_rr_o, '0', n);
            else
                cmp("wb", mw_wb_o, fld(n, 72, 3), n);
                cmp1("mem_op", mw_mo_o, fb(n, 73), n);
                cmp1("ret_rti", mw_rr_o, fb(n, 74), n);
            end if;
        end loop;
        if n_bad = 0 then
            report "[PASS] mem_wb_reg 120-step check: rst clears wb/mem_op/ret_rti only, data free-runs" severity note;
        end if;
        f_mw <= n_bad;
        d_mw <= true;
        wait;
    end process p_mw;

    -- ======================= widths + final summary =======================
    p_final : process
        variable w_bad : integer := 0;
        procedure wchk(name : string; got, exp : integer) is
        begin
            if got = exp then
                report "[PASS] width " & name & " = " & integer'image(got) severity note;
            else
                w_bad := w_bad + 1;
                report "[FAIL] width " & name & " = " & integer'image(got)
                       & " expected " & integer'image(exp) severity error;
            end if;
        end procedure;
    begin
        wchk("pc_f2_reg in",  W_PF_IN, 13);  wchk("pc_f2_reg out", W_PF_OUT, 13);
        wchk("if_id_reg in",  W_II_IN, 44);  wchk("if_id_reg out", W_II_OUT, 44);
        wchk("id_ex1_reg in", W_IE_IN, 134); wchk("id_ex1_reg out", W_IE_OUT, 134);
        wchk("ex1_ex2_reg in", W_EE_IN, 113); wchk("ex1_ex2_reg out", W_EE_OUT, 113);
        wchk("ex2_mem_reg in", W_EM_IN, 102); wchk("ex2_mem_reg out", W_EM_OUT, 102);
        wchk("mem_wb_reg in", W_MW_IN, 40);  wchk("mem_wb_reg out", W_MW_OUT, 40);
        wchk("pc_f2 address field", pf_pc'length, 12);
        wchk("if_id pc field", ii_pc'length, 12);
        wchk("id_ex1 pc field", ie_pc_o'length, 12);
        wchk("ex1_ex2 pc field", ee_pc_o'length, 12);
        wchk("ex1_ex2 read_data1 field", ee_rd1_o'length, 12);
        wchk("ex1_ex2 imm field", ee_imm_o'length, 12);
        wchk("ex2_mem pc field", em_pc_o'length, 12);
        wchk("ex2_mem calc_addr field", em_ca_o'length, 12);
        wait until d_pf and d_ii and d_ie and d_ee and d_em and d_mw;
        wait for 2 ns;
        report "fails: pc_f2_reg=" & integer'image(f_pf) & " if_id_reg=" & integer'image(f_ii)
               & " id_ex1_reg=" & integer'image(f_ie) & " ex1_ex2_reg=" & integer'image(f_ee)
               & " ex2_mem_reg=" & integer'image(f_em) & " mem_wb_reg=" & integer'image(f_mw)
               & " widths=" & integer'image(w_bad) severity note;
        if f_pf + f_ii + f_ie + f_ee + f_em + f_mw + w_bad = 0 then
            report "ALL TESTS PASSED" severity note;
        else
            report integer'image(f_pf + f_ii + f_ie + f_ee + f_em + f_mw + w_bad) & " TEST(S) FAILED" severity error;
        end if;
        all_done <= true;
        wait;
    end process p_final;
end tb;
