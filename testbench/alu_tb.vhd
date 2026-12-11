library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity alu_tb is
end alu_tb;

architecture tb of alu_tb is
    component alu is
        port(
            a      : in  std_logic_vector(31 downto 0);
            b      : in  std_logic_vector(31 downto 0);
            func   : in  std_logic_vector(2 downto 0);
            result : out std_logic_vector(31 downto 0);
            z      : out std_logic;
            n      : out std_logic;
            c      : out std_logic
        );
    end component;

    signal a, b   : std_logic_vector(31 downto 0) := (others => '0');
    signal func   : std_logic_vector(2 downto 0)  := "111";
    signal result : std_logic_vector(31 downto 0);
    signal z, n, c : std_logic;

    signal fail_count : integer := 0;
    signal test_count : integer := 0;
begin

    dut : alu port map(a => a, b => b, func => func, result => result, z => z, n => n, c => c);

    stim : process
        -- Apply inputs, check result and flags. exp_c is checked always
        -- (ALU drives c = '0' for FUNC[2] = '1').
        procedure check(name : string; f : std_logic_vector(2 downto 0);
                        av, bv, exp_r : std_logic_vector(31 downto 0);
                        exp_z, exp_n, exp_c : std_logic) is
            variable ok : boolean;
        begin
            a <= av; b <= bv; func <= f;
            wait for 10 ns;
            ok := (result = exp_r) and (z = exp_z) and (n = exp_n) and (c = exp_c);
            test_count <= test_count + 1;
            if ok then
                report "[PASS] " & name severity note;
            else
                fail_count <= fail_count + 1;
                report "[FAIL] " & name & " got r=" & integer'image(to_integer(signed(result)))
                       & " z=" & std_logic'image(z) & " n=" & std_logic'image(n)
                       & " c=" & std_logic'image(c) & " expected r="
                       & integer'image(to_integer(signed(exp_r)))
                       & " z=" & std_logic'image(exp_z) & " n=" & std_logic'image(exp_n)
                       & " c=" & std_logic'image(exp_c) severity error;
            end if;
        end procedure;

        constant ZERO : std_logic_vector(31 downto 0) := x"00000000";
        constant ONES : std_logic_vector(31 downto 0) := x"FFFFFFFF";
        constant MINV : std_logic_vector(31 downto 0) := x"80000000";
        constant MAXV : std_logic_vector(31 downto 0) := x"7FFFFFFF";
        variable rnd, rnd2, av, bv, er : std_logic_vector(31 downto 0);
        variable rf : std_logic_vector(2 downto 0);
        variable ea, eb, ex : unsigned(32 downto 0);
        variable sh : integer;
        variable ec, ez : std_logic;
    begin
        rnd := x"A5C3E179";
        -- ADD (000)
        check("ADD 5+3",              "000", x"00000005", x"00000003", x"00000008", '0','0','0');
        check("ADD 0+0 -> Z",         "000", ZERO, ZERO, ZERO, '1','0','0');
        check("ADD FFFFFFFF+1 -> Z,C","000", ONES, x"00000001", ZERO, '1','0','1');
        check("ADD 7FFFFFFF+1 -> N",  "000", MAXV, x"00000001", MINV, '0','1','0');
        check("ADD 80000000+80000000","000", MINV, MINV, ZERO, '1','0','1');
        check("ADD FFFFFFFF+FFFFFFFF","000", ONES, ONES, x"FFFFFFFE", '0','1','1');
        -- SUB / CMP (001): C = carry-out of A + ~B + 1 (1 = no borrow)
        check("SUB 5-3",              "001", x"00000005", x"00000003", x"00000002", '0','0','1');
        check("SUB 5-5 -> Z,C",       "001", x"00000005", x"00000005", ZERO, '1','0','1');
        check("SUB 3-5 -> N, borrow", "001", x"00000003", x"00000005", x"FFFFFFFE", '0','1','0');
        check("SUB 0-1",              "001", ZERO, x"00000001", ONES, '0','1','0');
        check("SUB 0-0",              "001", ZERO, ZERO, ZERO, '1','0','1');
        check("SUB 80000000-1",       "001", MINV, x"00000001", MAXV, '0','0','1');
        check("SUB FFFFFFFF-FFFFFFFF","001", ONES, ONES, ZERO, '1','0','1');
        -- INC (010): B ignored
        check("INC 0",                "010", ZERO, x"DEADBEEF", x"00000001", '0','0','0');
        check("INC FFFFFFFF -> Z,C",  "010", ONES, x"DEADBEEF", ZERO, '1','0','1');
        check("INC 7FFFFFFF -> N",    "010", MAXV, ZERO, MINV, '0','1','0');
        -- SHL (011): B[4:0] = amount, C = last bit shifted out
        check("SHL by 0",             "011", x"80000001", x"00000000", x"80000001", '0','1','0');
        check("SHL by 1",             "011", x"00000001", x"00000001", x"00000002", '0','0','0');
        check("SHL by 1 carry",       "011", x"80000001", x"00000001", x"00000002", '0','0','1');
        check("SHL by 4",             "011", x"F0000001", x"00000004", x"00000010", '0','0','1');
        check("SHL by 31 (1)",        "011", x"00000001", x"0000001F", MINV, '0','1','0');
        check("SHL by 31 (3)",        "011", x"00000003", x"0000001F", MINV, '0','1','1');
        check("SHL by 31 (2)->Z,C",   "011", x"00000002", x"0000001F", ZERO, '1','0','1');
        check("SHL by 31 (0)->Z",     "011", ZERO, x"0000001F", ZERO, '1','0','0');
        check("SHL ignores B[31:5]",  "011", x"00000001", x"FFFFFFE1", x"00000002", '0','0','0');
        -- AND (100)
        check("AND basic",            "100", x"F0F0F0F0", x"FF00FF00", x"F000F000", '0','1','0');
        check("AND -> Z",             "100", x"F0F0F0F0", x"0F0F0F0F", ZERO, '1','0','0');
        check("AND with ones",        "100", ONES, ONES, ONES, '0','1','0');
        -- NOT (101)
        check("NOT 0",                "101", ZERO, x"12345678", ONES, '0','1','0');
        check("NOT FFFFFFFF -> Z",    "101", ONES, x"12345678", ZERO, '1','0','0');
        check("NOT 80000000",         "101", MINV, ZERO, MAXV, '0','0','0');
        -- SHR (110): logical, C driven 0 (not updated)
        check("SHR by 0",             "110", x"80000001", x"00000000", x"80000001", '0','1','0');
        check("SHR by 1",             "110", x"80000001", x"00000001", x"40000000", '0','0','0');
        check("SHR by 4",             "110", x"F0000010", x"00000004", x"0F000001", '0','0','0');
        check("SHR by 31 (MSB)",      "110", MINV, x"0000001F", x"00000001", '0','0','0');
        check("SHR by 31 (7FFFFFFF)->Z","110", MAXV, x"0000001F", ZERO, '1','0','0');
        check("SHR by 31 (0)->Z",     "110", ZERO, x"0000001F", ZERO, '1','0','0');
        -- PASS B (111): result = B, flags reported but not written by control
        check("PASS B",               "111", x"AAAAAAAA", x"12345678", x"12345678", '0','0','0');
        check("PASS B zero",          "111", ONES, ZERO, ZERO, '1','0','0');
        check("PASS B negative",      "111", ZERO, MINV, MINV, '0','1','0');

        -- Judge pass: pseudo-random cross-check against an independent reference model
        -- (integer/natural arithmetic via unsigned, all 32 shift amounts)
        lfsr_loop : for i in 0 to 1999 loop
            -- 32-bit xorshift32
            rnd := rnd xor (rnd(18 downto 0) & "0000000000000");
            rnd := rnd xor ("00000000000000000" & rnd(31 downto 17));
            rnd := rnd xor (rnd(26 downto 0) & "00000");
            rnd2 := rnd xor (rnd(15 downto 0) & rnd(31 downto 16));
            rf := std_logic_vector(to_unsigned(i mod 8, 3));
            av := rnd;  bv := rnd2;
            if i mod 5 = 0 then bv := x"000000" & "000" & rnd2(4 downto 0); end if;
            ea := unsigned('0' & av);  eb := unsigned('0' & bv);
            sh := to_integer(unsigned(bv(4 downto 0)));
            case rf is
                when "000" => ex := ea + eb;                  ec := ex(32);
                when "001" => ex := ea + (unsigned('0' & not bv)) + 1; ec := ex(32);
                when "010" => ex := ea + 1;                   ec := ex(32);
                when "011" => ex := shift_left(ea, sh);       ec := ex(32);
                when "100" => ex := ea and eb;                ec := '0';
                when "101" => ex := not ea;                   ec := '0';
                when "110" => ex := shift_right(ea, sh);      ec := '0';
                when others => ex := eb;                      ec := '0';
            end case;
            er := std_logic_vector(ex(31 downto 0));
            if er = x"00000000" then ez := '1'; else ez := '0'; end if;
            check("random #" & integer'image(i) & " func=" & integer'image(i mod 8),
                  rf, av, bv, er, ez, er(31), ec);
        end loop lfsr_loop;

        report "alu_tb finished: " & integer'image(test_count) & " checks, "
               & integer'image(fail_count) & " failures" severity note;
        assert fail_count = 0 report "ALU TESTBENCH FAILED" severity failure;
        report "ALU TESTBENCH PASSED" severity note;
        wait;
    end process stim;
end tb;
