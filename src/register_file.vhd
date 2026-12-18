library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity register_file is
    port(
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
    type   reg_array_t is array (0 to 7) of std_logic_vector(31 downto 0);
    signal regs        : reg_array_t;
    signal regs_b      : reg_array_t;
    signal reg_written : std_logic_vector(7 downto 0);
    signal raw_data1   : std_logic_vector(31 downto 0);
    signal raw_data2   : std_logic_vector(31 downto 0);

    attribute ramstyle           : string;
    attribute ramstyle of regs   : signal is "MLAB, no_rw_check";
    attribute ramstyle of regs_b : signal is "MLAB, no_rw_check";
begin

    -- Dual-MLAB write on falling_edge(clk) (no reset so Quartus infers MLAB LUTRAM)
    ram_write_proc : process(clk)
    begin
        if falling_edge(clk) then
            if reg_write = '1' then
                regs(to_integer(unsigned(write_addr)))   <= write_data;
                regs_b(to_integer(unsigned(write_addr))) <= write_data;
            end if;
        end if;
    end process ram_write_proc;

    -- 8-bit async active-low reset mask tracking which registers have been written since reset
    written_mask_proc : process(clk, rst)
    begin
        if rst = '0' then
            reg_written <= (others => '0');
        elsif falling_edge(clk) then
            if reg_write = '1' then
                reg_written(to_integer(unsigned(write_addr))) <= '1';
            end if;
        end if;
    end process written_mask_proc;

    -- Combinational dual-port read masked by reg_written (returns 0 before first write post-reset)
    raw_data1  <= regs(to_integer(unsigned(read_addr1)));
    raw_data2  <= regs_b(to_integer(unsigned(read_addr2)));
    read_data1 <= raw_data1 when reg_written(to_integer(unsigned(read_addr1))) = '1' else (others => '0');
    read_data2 <= raw_data2 when reg_written(to_integer(unsigned(read_addr2))) = '1' else (others => '0');

end architecture rtl;
