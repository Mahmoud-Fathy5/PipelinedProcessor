library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

-- Unified Von-Neumann memory: 4096 words x 32 bits, single port, word-addressed
-- (address 0..4095), synchronous read and write. Shared by instruction fetch
-- and data/stack accesses (docs/diagram_documentation.md sections 2, 6, 7).
--
-- Ports are the diagram "Mem" block signals (Address, WriteData, MemWrite,
-- MemRead, ReadData) in the snake_case style used in src/ (cf. StackOp ->
-- stack_op in sp_unit.vhd); MemWrite is the template's "we".
--   mem_read = '1'  : read_data <= ram(address) on rising_edge(clk)
--   mem_read = '0'  : read_data holds its previous value
--   mem_write = '1' : ram(address) <= write_data on rising_edge(clk)
-- Both enables are active-high. There is deliberately NO reset port: the
-- required M10K template (agents/VHDL_STYLE_GUIDE.md) clocks with
-- process(clk) only, and memory contents must survive a processor reset
-- (reset loads PC <= M[0]; see RST_FSM in diagram_documentation.md 7.2).
--
-- MemoryOP is not a memory port. It is the CU/pipeline signal
-- MemoryOP = MemRead OR MemWrite (docs/instructions.md section 4) that
-- drives the upstream muxes: MemoryOP = 0 (fetch/reset/idle) forces
-- mem_read = '1', mem_write = '0' at this port; MemoryOP = 1 passes the
-- MEM-stage MemRead/MemWrite through. The CU equations make MemRead and
-- MemWrite mutually exclusive, so mem_read = mem_write = '1' never occurs
-- in the datapath. If driven anyway, the template's signal-assignment
-- order gives read_data the OLD word (read-before-write in the same edge)
-- and the write still lands; the datapath must not rely on this.
--
-- INIT_FILE loads an assembler .mem image (one 8-hex-digit word per line,
-- dense from address 0; see asm/assembler.py format_mem) in simulation:
-- empty string (default) leaves the RAM all-zero, i.e. NOP words
-- (docs/instructions.md: "Uninitialized memory and pipeline bubbles are
-- NOPs"). The file read is simulation-only (-- synthesis translate_off):
-- Quartus cannot elaborate TEXTIO file loops (its elaboration limit
-- aborts unguarded file reads), so synthesis always zero-initialises this
-- entity. Loading a program into the FPGA bitstream via assembler .mif
-- output belongs to the future processor top-level integration. Implemented
-- as an impure function (IEEE 1076-1993 standard for file I/O), verified
-- by testbench/memory_tb.vhd.
entity memory is
    generic(
        INIT_FILE : string := ""  -- simulation .mem image path; "" = all zero
    );
    port(
        clk        : in  std_logic;                      -- clock
        mem_read   : in  std_logic;                      -- post-mux MemRead: sync-read enable
        mem_write  : in  std_logic;                      -- post-mux MemWrite: sync-write enable
        address    : in  std_logic_vector(11 downto 0);  -- word address 0..4095
        write_data : in  std_logic_vector(31 downto 0);  -- word to store (Mem.WriteData)
        read_data  : out std_logic_vector(31 downto 0)   -- word read (Mem.ReadData)
    );
end memory;

architecture sync_ram of memory is
    type ram_type is array(0 to 4095) of std_logic_vector(31 downto 0);

    -- Simulation-only .mem loader (see header). Words are 8 hex digits per
    -- line, most-significant nibble first, placed from address 0 upward;
    -- addresses past the end of the file stay zero.
    impure function load_mem(path : string) return ram_type is
        variable ram_v : ram_type := (others => (others => '0'));
-- synthesis translate_off
        file fin       : text;
        variable ln    : line;
        variable tok   : string(1 to 8);
        variable good  : boolean;
        variable word  : std_logic_vector(31 downto 0);
        variable idx   : integer := 0;
        variable nib   : integer;
        variable nib_u : unsigned(3 downto 0);
        variable ch    : character;
-- synthesis translate_on
    begin
-- synthesis translate_off
        if path /= "" then
            file_open(fin, path, read_mode);
            while not endfile(fin) loop
                readline(fin, ln);
                read(ln, tok, good);
                if good and idx < 4096 then
                    word := (others => '0');
                    for i in 1 to 8 loop
                        ch := tok(i);
                        case ch is
                            when '0' => nib := 0;  when '1' => nib := 1;
                            when '2' => nib := 2;  when '3' => nib := 3;
                            when '4' => nib := 4;  when '5' => nib := 5;
                            when '6' => nib := 6;  when '7' => nib := 7;
                            when '8' => nib := 8;  when '9' => nib := 9;
                            when 'a' | 'A' => nib := 10;  when 'b' | 'B' => nib := 11;
                            when 'c' | 'C' => nib := 12;  when 'd' | 'D' => nib := 13;
                            when 'e' | 'E' => nib := 14;  when 'f' | 'F' => nib := 15;
                            when others    => nib := 0;
                        end case;
                        nib_u := to_unsigned(nib, 4);
                        for b in 0 to 3 loop
                            if nib_u(b) = '1' then
                                word(32 - i*4 + b) := '1';
                            end if;
                        end loop;
                    end loop;
                    ram_v(idx) := word;
                    idx := idx + 1;
                end if;
            end loop;
            file_close(fin);
        end if;
-- synthesis translate_on
        return ram_v;
    end function;

    signal ram : ram_type := load_mem(INIT_FILE);
begin
    -- Required M10K inference pattern (VHDL_STYLE_GUIDE.md): single clocked
    -- process, synchronous write then synchronous read of the RAM signal.
    mem_proc : process(clk)
    begin
        if rising_edge(clk) then
            if mem_write = '1' then
                ram(to_integer(unsigned(address))) <= write_data;
            end if;
            if mem_read = '1' then
                read_data <= ram(to_integer(unsigned(address)));  -- SYNCHRONOUS read
            end if;
        end if;
    end process mem_proc;
end sync_ram;
