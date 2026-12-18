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
-- One shared 33-bit adder/subtractor and one unified 32x32 DSP barrel shifter (SHL/SHR).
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
    signal b_eff        : unsigned(31 downto 0);         -- adder operand B: b, ~b or 0
    signal b_inv        : std_logic_vector(31 downto 0); -- FUNC[0] replicated (invert B for SUB)
    signal cin          : std_logic;                     -- adder carry-in
    signal sum34        : unsigned(33 downto 0);         -- 2-operand adder with cin folded at bit 0
    signal sum33        : std_logic_vector(32 downto 0); -- shared adder/subtractor output
    signal eff_s        : std_logic_vector(4 downto 0);  -- SHL: b[4:0], SHR: 31 - b[4:0]
    signal sh_mask      : unsigned(31 downto 0);         -- 2**eff_s one-hot multiplier operand
    signal sh_prod      : unsigned(63 downto 0);         -- 32x32 DSP product
    signal logic_pass_b : std_logic_vector(31 downto 0); -- factored AND / NOT / PASS B pre-mux
    signal res_sel      : std_logic_vector(1 downto 0);  -- 00=adder, 01=SHL, 10=SHR, 11=logic_pass_b
    signal res_i        : std_logic_vector(31 downto 0);
    signal c_i          : std_logic;

    attribute keep      : boolean;
    attribute keep of sh_mask : signal is true;
    attribute multstyle : string;
    attribute multstyle of sh_prod : signal is "dsp";
begin

    -- Shared adder/subtractor: ADD (b,0)  SUB (~b,1)  INC (0,1)
    b_inv <= (others => func(0));
    b_eff <= (others => '0') when func(1) = '1'
             else unsigned(b xor b_inv);
    cin   <= func(0) or func(1);
    sum34 <= ('0' & unsigned(a) & cin) + ('0' & b_eff & cin);
    sum33 <= std_logic_vector(sum34(33 downto 1));

    -- Unified 32x32 DSP barrel shifter:
    --   SHL (func(2)=0): eff_s = s      -> a * 2^s      -> result = sh_prod(31 downto 0), C = sh_prod(32)
    --   SHR (func(2)=1): eff_s = 31 - s -> a * 2^(31-s) -> result = sh_prod(62 downto 31)
    eff_s <= (not b(4 downto 0)) when func(2) = '1' else b(4 downto 0);

    onehot_gen : for i in 0 to 31 generate
        sh_mask(i) <= '1' when eff_s = std_logic_vector(to_unsigned(i, 5)) else '0';
    end generate onehot_gen;

    sh_prod <= unsigned(a) * sh_mask;

    -- Factored 4-input pre-mux for AND (100), NOT (101), PASS B (111)
    logic_pass_b <= (a and b) when func(1 downto 0) = "00" else
                    (not a)   when func(1 downto 0) = "01" else
                    b;

    -- Final 4:1 result select (folds SHR output reversal)
    res_sel(1) <= func(2);
    res_sel(0) <= (func(2) and (not (func(1) and (not func(0)))))
                  or ((not func(2)) and func(1) and func(0));

    res_mux_gen : for i in 0 to 31 generate
        with res_sel select
            res_i(i) <= sum33(i)        when "00",
                        sh_prod(i)      when "01",
                        sh_prod(i + 31) when "10",
                        logic_pass_b(i) when others;
    end generate res_mux_gen;

    -- Carry select: adder carry-out, SHL shifted-out bit, else 0
    c_i <= '0'         when func(2) = '1' else
           sh_prod(32) when func(1 downto 0) = "11" else
           sum33(32);

    result <= res_i;
    z      <= '1' when res_i = x"00000000" else '0';
    n      <= res_i(31);
    c      <= c_i;

end rtl;
