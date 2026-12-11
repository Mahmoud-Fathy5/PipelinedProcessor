library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity forwarding_unit_tb is
end forwarding_unit_tb;

architecture tb of forwarding_unit_tb is
    component forwarding_unit is
        port(
            id_ex1_a           : in  std_logic_vector(2 downto 0);
            id_ex1_b           : in  std_logic_vector(2 downto 0);
            id_ex1_movs        : in  std_logic;
            ex1_ex2_d          : in  std_logic_vector(2 downto 0);
            ex1_ex2_reg_write  : in  std_logic;
            ex1_ex2_mem_to_reg : in  std_logic;
            ex2_mem_d          : in  std_logic_vector(2 downto 0);
            ex2_mem_reg_write  : in  std_logic;
            ex2_mem_mem_to_reg : in  std_logic;
            mem_wb_d           : in  std_logic_vector(2 downto 0);
            mem_wb_reg_write   : in  std_logic;
            fwd_a              : out std_logic_vector(1 downto 0);
            fwd_b              : out std_logic_vector(1 downto 0)
        );
    end component;

    signal id_ex1_a           : std_logic_vector(2 downto 0) := "000";
    signal id_ex1_b           : std_logic_vector(2 downto 0) := "000";
    signal id_ex1_movs        : std_logic := '0';
    signal ex1_ex2_d          : std_logic_vector(2 downto 0) := "000";
    signal ex1_ex2_reg_write  : std_logic := '0';
    signal ex1_ex2_mem_to_reg : std_logic := '0';
    signal ex2_mem_d          : std_logic_vector(2 downto 0) := "000";
    signal ex2_mem_reg_write  : std_logic := '0';
    signal ex2_mem_mem_to_reg : std_logic := '0';
    signal mem_wb_d           : std_logic_vector(2 downto 0) := "000";
    signal mem_wb_reg_write   : std_logic := '0';
    signal fwd_a              : std_logic_vector(1 downto 0);
    signal fwd_b              : std_logic_vector(1 downto 0);

    -- Counters tracked as variables inside stim for exact immediate updates

    function slv2_to_str(v : std_logic_vector(1 downto 0)) return string is
    begin
        return std_logic'image(v(1)) & std_logic'image(v(0));
    end function;
begin

    dut : forwarding_unit
        port map(
            id_ex1_a           => id_ex1_a,
            id_ex1_b           => id_ex1_b,
            id_ex1_movs        => id_ex1_movs,
            ex1_ex2_d          => ex1_ex2_d,
            ex1_ex2_reg_write  => ex1_ex2_reg_write,
            ex1_ex2_mem_to_reg => ex1_ex2_mem_to_reg,
            ex2_mem_d          => ex2_mem_d,
            ex2_mem_reg_write  => ex2_mem_reg_write,
            ex2_mem_mem_to_reg => ex2_mem_mem_to_reg,
            mem_wb_d           => mem_wb_d,
            mem_wb_reg_write   => mem_wb_reg_write,
            fwd_a              => fwd_a,
            fwd_b              => fwd_b
        );

    stim : process
        variable fail_count : integer := 0;
        variable test_count : integer := 0;

        procedure check(
            name        : string;
            a_in        : std_logic_vector(2 downto 0);
            b_in        : std_logic_vector(2 downto 0);
            movs_in     : std_logic;
            e1_d        : std_logic_vector(2 downto 0);
            e1_rw       : std_logic;
            e1_m2r      : std_logic;
            e2_d        : std_logic_vector(2 downto 0);
            e2_rw       : std_logic;
            e2_m2r      : std_logic;
            wb_d        : std_logic_vector(2 downto 0);
            wb_rw       : std_logic;
            exp_fwd_a   : std_logic_vector(1 downto 0);
            exp_fwd_b   : std_logic_vector(1 downto 0)
        ) is
            variable ok : boolean;
        begin
            id_ex1_a           <= a_in;
            id_ex1_b           <= b_in;
            id_ex1_movs        <= movs_in;
            ex1_ex2_d          <= e1_d;
            ex1_ex2_reg_write  <= e1_rw;
            ex1_ex2_mem_to_reg <= e1_m2r;
            ex2_mem_d          <= e2_d;
            ex2_mem_reg_write  <= e2_rw;
            ex2_mem_mem_to_reg <= e2_m2r;
            mem_wb_d           <= wb_d;
            mem_wb_reg_write   <= wb_rw;
            wait for 10 ns;

            ok := (fwd_a = exp_fwd_a) and (fwd_b = exp_fwd_b);
            test_count := test_count + 1;
            if ok then
                report "[PASS] " & name severity note;
            else
                fail_count := fail_count + 1;
                report "[FAIL] " & name
                       & " got fwd_a=" & slv2_to_str(fwd_a) & " fwd_b=" & slv2_to_str(fwd_b)
                       & " expected fwd_a=" & slv2_to_str(exp_fwd_a) & " fwd_b=" & slv2_to_str(exp_fwd_b)
                       severity error;
            end if;
        end procedure;

        variable rnd     : std_logic_vector(31 downto 0) := x"13579BDF";
        variable va, vb  : std_logic_vector(2 downto 0);
        variable ve1, ve2, vwb : std_logic_vector(2 downto 0);
        variable vmovs, ve1_rw, ve1_m2r, ve2_rw, ve2_m2r, vwb_rw : std_logic;
        variable en1, en2, en3 : boolean;
        variable exp_a, exp_b : std_logic_vector(1 downto 0);
    begin
        -- 1. No forwarding cases ("00")
        check("No fwd: idle (all zeros, reg_write=0)",
              "000","000",'0', "000",'0','0', "000",'0','0', "000",'0', "00","00");
        check("No fwd: all reg_write=1 but no register match",
              "001","010",'0', "011",'1','0', "100",'1','0', "101",'1', "00","00");
        check("No fwd: registers match but all reg_write=0",
              "011","100",'0', "011",'0','0', "100",'0','0', "011",'0', "00","00");

        -- 2. Single-port forwarding from all 3 stages
        check("Port A <- EX1/EX2 (01)",
              "010","001",'0', "010",'1','0', "100",'1','0', "101",'1', "01","00");
        check("Port A <- EX2/MEM (10)",
              "010","001",'0', "111",'1','0', "010",'1','0', "101",'1', "10","00");
        check("Port A <- MEM/WB  (11)",
              "010","001",'0', "111",'1','0', "100",'1','0', "010",'1', "11","00");

        check("Port B <- EX1/EX2 (01)",
              "001","010",'0', "010",'1','0', "100",'1','0', "101",'1', "00","01");
        check("Port B <- EX2/MEM (10)",
              "001","010",'0', "111",'1','0', "010",'1','0', "101",'1', "00","10");
        check("Port B <- MEM/WB  (11)",
              "001","010",'0', "111",'1','0', "100",'1','0', "010",'1', "00","11");

        -- 3. Simultaneous forwarding on Port A and Port B
        check("Simul: A<-EX1/EX2, B<-EX1/EX2 (same reg)",
              "011","011",'0', "011",'1','0', "100",'1','0', "101",'1', "01","01");
        check("Simul: A<-EX1/EX2, B<-EX2/MEM",
              "011","100",'0', "011",'1','0', "100",'1','0', "101",'1', "01","10");
        check("Simul: A<-EX1/EX2, B<-MEM/WB",
              "011","101",'0', "011",'1','0', "100",'1','0', "101",'1', "01","11");
        check("Simul: A<-EX2/MEM, B<-EX1/EX2",
              "100","011",'0', "011",'1','0', "100",'1','0', "101",'1', "10","01");
        check("Simul: A<-MEM/WB,  B<-EX2/MEM",
              "101","100",'0', "011",'1','0', "100",'1','0', "101",'1', "11","10");
        check("Simul: A<-MEM/WB,  B<-MEM/WB (same reg)",
              "111","111",'0', "001",'1','0', "010",'1','0', "111",'1', "11","11");

        -- 4. R0 ("000") forwarding (R0 is a writable GP register in this ISA)
        check("R0 fwd: A<-EX1/EX2 (01)",
              "000","001",'0', "000",'1','0', "010",'1','0', "011",'1', "01","00");
        check("R0 fwd: B<-EX2/MEM (10)",
              "001","000",'0', "010",'1','0', "000",'1','0', "011",'1', "00","10");
        check("R0 fwd: A&B<-MEM/WB (11)",
              "000","000",'0', "001",'1','0', "010",'1','0', "000",'1', "11","11");

        -- 5. Exact Priority: EX1/EX2 > EX2/MEM > MEM/WB
        check("Priority A: EX1/EX2 vs EX2/MEM vs MEM/WB -> EX1/EX2",
              "110","001",'0', "110",'1','0', "110",'1','0', "110",'1', "01","00");
        check("Priority A: EX1/EX2 vs MEM/WB -> EX1/EX2",
              "110","001",'0', "110",'1','0', "010",'1','0', "110",'1', "01","00");
        check("Priority A: EX2/MEM vs MEM/WB -> EX2/MEM",
              "110","001",'0', "011",'1','0', "110",'1','0', "110",'1', "10","00");
        check("Priority B: EX1/EX2 vs EX2/MEM vs MEM/WB -> EX1/EX2",
              "001","110",'0', "110",'1','0', "110",'1','0', "110",'1', "00","01");
        check("Priority B: EX2/MEM vs MEM/WB -> EX2/MEM",
              "001","110",'0', "011",'1','0', "110",'1','0', "110",'1', "00","10");
        check("Priority A&B: EX1/EX2 masked by reg_write=0 -> EX2/MEM wins",
              "110","110",'0', "110",'0','0', "110",'1','0', "110",'1', "10","10");

        -- 6. MemToReg suppression on EX1/EX2 and EX2/MEM (with fallback)
        check("MemToReg EX1/EX2: no older producer -> 00",
              "010","010",'0', "010",'1','1', "001",'1','0', "011",'1', "00","00");
        check("MemToReg EX1/EX2: fallback to EX2/MEM (10)",
              "010","011",'0', "010",'1','1', "010",'1','0', "010",'1', "10","00");
        check("MemToReg EX1/EX2: fallback to MEM/WB (11)",
              "010","011",'0', "010",'1','1', "001",'1','0', "010",'1', "11","00");
        check("MemToReg EX2/MEM: no older producer -> 00",
              "010","010",'0', "001",'1','0', "010",'1','1', "011",'1', "00","00");
        check("MemToReg EX2/MEM: fallback to MEM/WB (11)",
              "001","010",'0', "100",'1','0', "010",'1','1', "010",'1', "00","11");
        check("MemToReg EX2/MEM: EX1/EX2 still wins (01)",
              "010","010",'0', "010",'1','0', "010",'1','1', "010",'1', "01","01");
        check("MemToReg EX1/EX2 & EX2/MEM: fallback to MEM/WB (11)",
              "010","010",'0', "010",'1','1', "010",'1','1', "010",'1', "11","11");

        -- 7. id_ex1_movs = '1' masks ONLY EX1/EX2 while preserving EX2/MEM and MEM/WB
        check("MOVS: masks EX1/EX2 alone -> 00",
              "001","010",'1', "010",'1','0', "011",'1','0', "100",'1', "00","00");
        check("MOVS: masks EX1/EX2 on A and B -> 00",
              "010","010",'1', "010",'1','0', "011",'1','0', "100",'1', "00","00");
        check("MOVS: masks EX1/EX2, falls back to EX2/MEM (10)",
              "001","010",'1', "010",'1','0', "010",'1','0', "010",'1', "00","10");
        check("MOVS: masks EX1/EX2, falls back to MEM/WB (11)",
              "001","010",'1', "010",'1','0', "011",'1','0', "010",'1', "00","11");
        check("MOVS: preserves EX2/MEM (A) and MEM/WB (B) simultaneously",
              "100","101",'1', "010",'1','0', "100",'1','0', "101",'1', "10","11");

        -- 8. Pseudo-random exhaustive cross-check against exact reference model
        rand_loop : for i in 0 to 499 loop
            rnd := rnd xor (rnd(18 downto 0) & "0000000000000");
            rnd := rnd xor ("00000000000000000" & rnd(31 downto 17));
            rnd := rnd xor (rnd(26 downto 0) & "00000");

            va      := rnd(2 downto 0);
            vb      := rnd(5 downto 3);
            ve1     := rnd(8 downto 6);
            ve2     := rnd(11 downto 9);
            vwb     := rnd(14 downto 12);
            vmovs   := rnd(15);
            ve1_rw  := rnd(16);
            ve1_m2r := rnd(17);
            ve2_rw  := rnd(18);
            ve2_m2r := rnd(19);
            vwb_rw  := rnd(20);

            en1 := (ve1_rw = '1') and (ve1_m2r = '0') and (vmovs = '0');
            en2 := (ve2_rw = '1') and (ve2_m2r = '0');
            en3 := (vwb_rw = '1');

            if en1 and (ve1 = va) then
                exp_a := "01";
            elsif en2 and (ve2 = va) then
                exp_a := "10";
            elsif en3 and (vwb = va) then
                exp_a := "11";
            else
                exp_a := "00";
            end if;

            if en1 and (ve1 = vb) then
                exp_b := "01";
            elsif en2 and (ve2 = vb) then
                exp_b := "10";
            elsif en3 and (vwb = vb) then
                exp_b := "11";
            else
                exp_b := "00";
            end if;

            check("random #" & integer'image(i),
                  va, vb, vmovs, ve1, ve1_rw, ve1_m2r, ve2, ve2_rw, ve2_m2r, vwb, vwb_rw,
                  exp_a, exp_b);
        end loop rand_loop;

        report "forwarding_unit_tb finished: " & integer'image(test_count) & " checks, "
               & integer'image(fail_count) & " failures" severity note;
        assert fail_count = 0 report "FORWARDING_UNIT TESTBENCH FAILED" severity failure;
        report "FORWARDING_UNIT TESTBENCH PASSED" severity note;
        wait;
    end process stim;
end tb;
