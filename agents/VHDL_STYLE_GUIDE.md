# VHDL Coding Rules & Allowed Syntax

This is the **single source of truth** for VHDL coding style in this project.
Every agent that writes or reviews VHDL MUST follow these rules.

---

## Libraries — ONLY These Are Allowed

```vhdl
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
```

> **BANNED:** `ieee.std_logic_arith`, `ieee.std_logic_unsigned`, `ieee.std_logic_signed`.
> These are non-standard Synopsys libraries. Use `numeric_std` for all arithmetic.

---

## Entity Declaration

```vhdl
entity my_component is
    generic(
        DATA_WIDTH : integer := 32;
        ADDR_WIDTH : integer := 12
    );
    port(
        clk     : in  std_logic;
        rst     : in  std_logic;                              -- active-low reset
        input_a : in  std_logic_vector(DATA_WIDTH-1 downto 0);
        output_b: out std_logic_vector(DATA_WIDTH-1 downto 0)
    );
end my_component;
```

**Rules:**
- Use `generic` for parameterizable widths (number of floors, data width, etc.)
- Port mode is `in`, `out`, or `inout` — avoid `buffer`
- Reset is **active-low** (active when `'0'`)
- Comment every port with its purpose

---

## Architecture — Three Modeling Styles

### 1. Dataflow (combinational, concurrent)

```vhdl
architecture dataflow of my_mux is
begin
    -- WHEN...ELSE (concurrent — outside process)
    output <= a when sel = "00" else
              b when sel = "01" else
              c when sel = "10" else
              d;

    -- WITH...SELECT (concurrent — outside process)
    with sel select
        output <= a when "00",
                  b when "01",
                  c when "10",
                  d when others;   -- ALWAYS include "others"
end dataflow;
```

### 2. Behavioral (sequential, inside process)

```vhdl
architecture behavioral of my_decoder is
begin
    process(all_inputs_in_sensitivity_list)
    begin
        -- IF...ELSIF...ELSE (sequential — inside process only)
        if sel = "00" then
            output <= a;
        elsif sel = "01" then
            output <= b;
        else
            output <= c;         -- ALWAYS have else/others
        end if;

        -- CASE...WHEN (sequential — inside process only)
        case sel is
            when "00"    => output <= a;
            when "01"    => output <= b;
            when "10"    => output <= c;
            when others  => output <= d;   -- ALWAYS include "when others"
        end case;
    end process;
end behavioral;
```

### 3. Structural (component instantiation)

```vhdl
architecture structural of my_top is
    component my_adder is
        port(a, b, cin : in std_logic; s, cout : out std_logic);
    end component;
    signal carry : std_logic_vector(4 downto 0);
begin
    carry(0) <= '0';
    gen_adders: for i in 0 to 3 generate
        adder_i: my_adder port map(
            a    => input_a(i),
            b    => input_b(i),
            cin  => carry(i),
            s    => sum(i),
            cout => carry(i+1)
        );
    end generate;
end structural;
```

**Rules:**
- Use **named association** (`a => x`) not positional for clarity
- Use `for...generate` to instantiate repeated components
- Port map is a PHYSICAL insertion of hardware — cannot be conditional

---

## Registered Logic (Flip-Flops)

```vhdl
-- Single-bit D flip-flop with async active-low reset
process(clk, rst)
begin
    if rst = '0' then
        q <= '0';
    elsif rising_edge(clk) then
        q <= d;
    end if;
end process;

-- N-bit register with async active-low reset
process(clk, rst)
begin
    if rst = '0' then
        q <= (others => '0');
    elsif rising_edge(clk) then
        q <= d;
    end if;
end process;
```

**Rules:**
- Use `rising_edge(clk)` — NOT `clk'event and clk = '1'`
- Reset is **active-low** (`rst = '0'` triggers reset)
- Sensitivity list for clocked process: `(clk, rst)` only
- Missing `else` after `rising_edge` is CORRECT here — it creates a register (intentional latch)

---

## Memory (RAM) — M10K Inference Pattern

This exact pattern is REQUIRED for Quartus to infer M10K block RAM:

```vhdl
architecture sync_ram of memory is
    type ram_type is array(0 to 4095) of std_logic_vector(31 downto 0);
    signal ram : ram_type;
begin
    process(clk)
    begin
        if rising_edge(clk) then
            if we = '1' then
                ram(to_integer(unsigned(address))) <= datain;
            end if;
            dataout <= ram(to_integer(unsigned(address)));  -- SYNCHRONOUS read
        end if;
    end process;
end sync_ram;
```

**Critical:**
- Read MUST be synchronous (inside `rising_edge(clk)`) for M10K inference
- If read is outside the clocked process (asynchronous), Quartus uses ALMs instead = area explosion
- Data appears ONE clock cycle after address is set

---

## Signals vs Variables vs Constants

| Aspect | Signal | Variable | Constant |
|--------|--------|----------|----------|
| Declared | Before `begin` in architecture | Before `begin` in process | Either location |
| Scope | Global to architecture | Local to process | Depends on location |
| Assignment | `<=` | `:=` | Cannot change |
| Update timing | End of process (delayed) | Immediately | N/A |
| Maps to | Wires / flip-flops | Combinational temp values | Hardcoded values |

```vhdl
architecture example of demo is
    signal result : std_logic_vector(31 downto 0);  -- wire/register
    constant ZERO : std_logic_vector(31 downto 0) := (others => '0');
begin
    process(clk, rst)
        variable temp : unsigned(31 downto 0);  -- temporary computation
    begin
        if rst = '0' then
            result <= ZERO;
        elsif rising_edge(clk) then
            temp := unsigned(a) + unsigned(b);  -- immediate update
            result <= std_logic_vector(temp);    -- delayed to end of process
        end if;
    end process;
end example;
```

**Rules:**
- Use **variables** for intermediate combinational computations inside processes
- Use **signals** for values that need to cross process/component boundaries
- Use **constants** for fixed values (opcodes, widths, etc.)
- NEVER read a signal you just assigned in the same process — it has the OLD value

---

## Type Conversions (numeric_std)

```vhdl
-- std_logic_vector → unsigned → integer (for array indexing)
index := to_integer(unsigned(address_slv));

-- integer → std_logic_vector
slv := std_logic_vector(to_unsigned(int_val, 32));

-- std_logic_vector → signed (for arithmetic)
signed_val := signed(slv);

-- signed → std_logic_vector
slv := std_logic_vector(signed_val);

-- Arithmetic on std_logic_vector (convert first!)
result_slv <= std_logic_vector(unsigned(a_slv) + unsigned(b_slv));
result_slv <= std_logic_vector(signed(a_slv) - signed(b_slv));

-- Concatenation
wide <= high_bits & low_bits;
extended <= (others => '0') & narrow;  -- zero extend
sign_ext <= (others => narrow(15)) & narrow;  -- sign extend 16→32
```

---

## FSM Pattern (State Machines)

```vhdl
architecture fsm of controller is
    type state_type is (idle, fetch, decode, execute);
    signal current_state : state_type;
begin
    process(clk, rst)
    begin
        if rst = '0' then
            current_state <= idle;
        elsif rising_edge(clk) then
            case current_state is
                when idle =>
                    if start = '1' then
                        current_state <= fetch;
                    end if;
                when fetch =>
                    current_state <= decode;
                when decode =>
                    current_state <= execute;
                when execute =>
                    current_state <= idle;
                when others =>
                    current_state <= idle;  -- safety net
            end case;
        end if;
    end process;
end fsm;
```

---

## The "Others" Keyword

```vhdl
-- Set all bits to zero
signal_32bit <= (others => '0');

-- Set specific bits, rest zero
signal_32bit <= (7 => '1', others => '0');   -- bit 7 = 1, rest = 0

-- Default case in CASE/WITH
when others => output <= '0';
```

---

## Testbench Pattern (Self-Checking)

```vhdl
entity my_tb is
end my_tb;

architecture tb of my_tb is
    -- Component under test
    component my_design is
        port(clk, rst : in std_logic; ...);
    end component;

    signal clk  : std_logic := '0';
    signal rst   : std_logic := '0';
    signal done : boolean := false;
begin
    -- DUT instantiation
    dut: my_design port map(clk => clk, rst => rst, ...);

    -- Clock generator (50 MHz = 20 ns period)
    clk_gen: process
    begin
        while not done loop
            clk <= '0'; wait for 10 ns;
            clk <= '1'; wait for 10 ns;
        end loop;
        wait;
    end process;

    -- Stimulus + checking
    stim: process
    begin
        -- Reset
        rst <= '0';
        wait for 40 ns;
        rst <= '1';
        wait for 20 ns;

        -- Test case 1
        -- ... apply inputs ...
        wait for 100 ns;
        assert (output = expected)
            report "[FAIL] Test 1: got " & integer'image(to_integer(unsigned(output)))
            severity error;
        report "[PASS] Test 1" severity note;

        -- End simulation
        done <= true;
        wait;
    end process;
end tb;
```

**Rules:**
- Testbench entity has NO ports
- Clock stops via a `done` boolean flag
- Use `assert` for self-checking
- Use `report` with `severity note` for PASS, `severity error` for FAIL
- Use `wait for` between stimulus (NOT in synthesizable code!)
- Use `wait` (forever) at end of process to stop it

---

## CRITICAL DON'TS — Will Cause Bugs or Synthesis Failures

| ❌ DON'T | ✅ DO INSTEAD |
|----------|---------------|
| `use ieee.std_logic_arith.all` | `use ieee.numeric_std.all` |
| `clk'event and clk='1'` | `rising_edge(clk)` |
| Missing `else` in combinational `if` | Always have `else` (or you get a latch) |
| Missing `when others` in `case` | Always include `when others =>` |
| `port map` inside a condition | Port map is concurrent, never conditional |
| Reading a signal just assigned | Use a variable for immediate values |
| `signal` declared inside a process | Signals go BEFORE `begin` in architecture |
| `variable` declared in architecture | Variables go BEFORE `begin` in process |
| Asynchronous memory read (outside clock) | Synchronous read inside `rising_edge(clk)` |
| Initial values on signals (`signal x := '0'`) | Only works in simulation, NOT synthesis — use reset |
| Incomplete sensitivity list | Put ALL read signals in sensitivity list (or use `process(all)` in VHDL-2008) |
| Driving a signal from two processes | One signal = one driver. Use separate signals and merge. |

---

## Naming Conventions

| Thing | Convention | Example |
|-------|-----------|---------|
| Entity | `snake_case` | `fetch_stage`, `hazard_detection_unit` |
| Architecture | `arch_<entity>` or descriptive | `arch_fetch`, `behavioral` |
| Signal | `snake_case` | `pc_next`, `alu_result`, `mem_write_en` |
| Variable | `snake_case` with `_v` suffix | `temp_v`, `carry_v` |
| Constant | `UPPER_SNAKE` | `DATA_WIDTH`, `NUM_REGS` |
| Generic | `UPPER_SNAKE` | `DATA_WIDTH`, `ADDR_WIDTH` |
| Component instance | `descriptive_label` | `alu_inst`, `reg_file_inst`, `fetch_decode_reg` |
| State type | `state_type` or `_state` | `fsm_state` |
| State values | `s_<name>` or descriptive | `s_idle`, `s_fetch`, `closed`, `opened` |
| Pipeline register | `<from>_<to>_reg` | `fd_reg` (fetch→decode), `de1_reg` (decode→execute1) |
