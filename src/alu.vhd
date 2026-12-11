library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- EX1 ALU, driven directly by FUNC[2:0] (see docs/instructions.md section 3.1).
--   000 A + B      (ADD, IADD)     Z N C
--   001 A - B      (SUB, CMP)      Z N C   C = adder carry-out of A + ~B + 1 (C=1 : no borrow)
--   010 A + 1      (INC)           Z N C
--   011 A << B     (SHL)           Z N C   C = last bit shifted out (0 when shift = 0)
--   100 A AND B    (AND)           Z N
--   101 NOT A      (NOT)           Z N
--   110 A >> B     (SHR)           Z N     (logical)
--   111 pass B     (MOV/SWAP/MOVS/LDM/IN)  no flags
-- One shared 33-bit adder/subtractor and one shared (bit-reversing) barrel shifter.
-- Flag write enables (FlagWrite / CarryWrite) live in the control unit; the
-- ALU always reports z/n/c of the current result and drives c = '0' when
-- FUNC[2] = '1' (carry never updated for those operations).
entity alu is
    port(
        a      : in  std_logic_vector(31 downto 0);  -- operand A (forwarded ReadData1)
        b      : in  std_logic_vector(31 downto 0);  -- operand B (reg / imm32 / IN.PORT)
        func   : in  std_logic_vector(2 downto 0);   -- ALU operation select
        result : out std_logic_vector(31 downto 0);  -- ALU result
        z      : out std_logic;                      -- result = 0
        n      : out std_logic;                      -- result(31)
        c      : out std_logic                       -- carry (ADD/SUB/INC/SHL)
    );
end alu;

architecture rtl of alu is
    signal b_eff     : unsigned(31 downto 0);  -- adder operand B: b, ~b or 0
    signal b_inv     : std_logic_vector(31 downto 0);  -- FUNC[0] replicated (invert B for SUB)
    signal cin       : std_logic;             -- adder carry-in
    signal sum33     : unsigned(32 downto 0);  -- shared adder/subtractor output
    signal sh_rev    : std_logic;              -- 1 = SHR (reverse in and out)
    signal sh_in     : std_logic_vector(31 downto 0);
    signal sh_wide   : unsigned(32 downto 0);  -- shifted value, bit 32 = bit shifted out
    signal sh_out    : std_logic_vector(31 downto 0);
    signal sh_res    : std_logic_vector(31 downto 0);
    signal res_i     : std_logic_vector(31 downto 0);
    signal c_i       : std_logic;
begin

    -- Shared adder/subtractor: ADD (b,0)  SUB (~b,1)  INC (0,1)
    b_inv <= (others => func(0));
    b_eff <= (others => '0') when func(1) = '1'
             else unsigned(b xor b_inv);
    cin   <= func(0) or func(1);

    adder_proc : process(a, b_eff, cin)
        variable cin_v : unsigned(0 downto 0);
    begin
        cin_v(0) := cin;
        sum33 <= ('0' & unsigned(a)) + ('0' & b_eff) + resize(cin_v, 33);
    end process adder_proc;

    -- Shared reversible barrel shifter: SHR = reverse, shift left, reverse
    sh_rev <= func(2);

    rev_in_gen : for i in 0 to 31 generate
        sh_in(i)  <= a(31 - i) when sh_rev = '1' else a(i);
        sh_res(i) <= sh_out(31 - i) when sh_rev = '1' else sh_out(i);
    end generate rev_in_gen;

    shift_proc : process(sh_in, b)
    begin
        sh_wide <= shift_left('0' & unsigned(sh_in), to_integer(unsigned(b(4 downto 0))));
    end process shift_proc;
    sh_out <= std_logic_vector(sh_wide(31 downto 0));

    -- Result select
    with func select
        res_i <= std_logic_vector(sum33(31 downto 0)) when "000" | "001" | "010",
                 sh_res                               when "011" | "110",
                 a and b                              when "100",
                 not a                                when "101",
                 b                                    when others;  -- "111" pass B

    -- Carry select: adder carry-out, SHL shifted-out bit, else 0
    c_i <= '0'       when func(2) = '1' else
           sh_wide(32) when func(1 downto 0) = "11" else
           sum33(32);

    result <= res_i;
    z      <= '1' when res_i = x"00000000" else '0';
    n      <= res_i(31);
    c      <= c_i;

end rtl;
