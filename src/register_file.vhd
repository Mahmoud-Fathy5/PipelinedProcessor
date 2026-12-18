library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity register_file is
    port (
        clk        : in  std_logic;
        rst        : in  std_logic;
        reg_write  : in  std_logic;
        read_addr1 : in  std_logic_vector(2 downto 0);
        read_addr2 : in  std_logic_vector(2 downto 0);
        write_addr : in  std_logic_vector(2 downto 0);
        write_data : in  std_logic_vector(31 downto 0);
        read_data1 : out std_logic_vector(31 downto 0);
        read_data2 : out std_logic_vector(31 downto 0)
    );
end entity register_file;

architecture rtl of register_file is
    type reg_array_t is array (0 to 7) of std_logic_vector(31 downto 0);
    signal regs : reg_array_t := (others => (others => '0'));
begin

    -- Synchronous write on falling_edge(clk) (1st half of WB cycle)
    -- Async active-low reset clears all 8 general-purpose registers (R0-R7)
    reg_write_proc: process(clk, rst)
    begin
        if rst = '0' then
            regs <= (others => (others => '0'));
        elsif falling_edge(clk) then
            if reg_write = '1' then
                regs(to_integer(unsigned(write_addr))) <= write_data;
            end if;
        end if;
    end process reg_write_proc;

    -- Combinational read (2nd half of cycle into ID/EX1)
    read_data1 <= regs(to_integer(unsigned(read_addr1)));
    read_data2 <= regs(to_integer(unsigned(read_addr2)));

end architecture rtl;
