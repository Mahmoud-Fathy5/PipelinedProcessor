library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Local BHT and direct-mapped BTB. Reset is synchronous active high (rst_eff).
entity branch_predictor is
    generic(
        PC_WIDTH   : positive := 12;
        INDEX_BITS : positive := 5;
        FSM_MODE   : integer := 0;
        INIT_STATE : std_logic_vector(1 downto 0) := "01"
    );
    port(
        clk          : in  std_logic;
        rst_eff      : in  std_logic;
        pc_if        : in  std_logic_vector(PC_WIDTH-1 downto 0);
        pred_taken   : out std_logic;
        pred_target  : out std_logic_vector(PC_WIDTH-1 downto 0);
        update_en    : in  std_logic;
        update_pc    : in  std_logic_vector(PC_WIDTH-1 downto 0);
        update_taken : in  std_logic;
        update_target: in  std_logic_vector(PC_WIDTH-1 downto 0)
    );
end entity branch_predictor;

architecture rtl of branch_predictor is
    constant ENTRY_COUNT : positive := 2 ** INDEX_BITS;
    constant TAG_WIDTH   : positive := PC_WIDTH - INDEX_BITS;
    subtype tag_t is std_logic_vector(TAG_WIDTH-1 downto 0);
    subtype pc_t is std_logic_vector(PC_WIDTH-1 downto 0);
    type state_array_t is array (0 to ENTRY_COUNT-1) of std_logic_vector(1 downto 0);
    type tag_array_t is array (0 to ENTRY_COUNT-1) of tag_t;
    type pc_array_t is array (0 to ENTRY_COUNT-1) of pc_t;
    type bit_array_t is array (0 to ENTRY_COUNT-1) of std_logic;
    signal states_q : state_array_t;
    signal tags_q   : tag_array_t;
    signal targets_q: pc_array_t;
    signal valid_q  : bit_array_t;
    signal next_states : state_array_t;
    signal predictions: bit_array_t;
    signal read_idx : integer range 0 to ENTRY_COUNT-1;
    signal write_idx: integer range 0 to ENTRY_COUNT-1;
begin
    assert INDEX_BITS < PC_WIDTH report "INDEX_BITS must be smaller than PC_WIDTH" severity failure;

    read_idx <= to_integer(unsigned(pc_if(INDEX_BITS-1 downto 0)));
    write_idx <= to_integer(unsigned(update_pc(INDEX_BITS-1 downto 0)));

    fsm_entries : for i in 0 to ENTRY_COUNT-1 generate
        fsm_inst : entity work.bp_fsm
            generic map(FSM_MODE => FSM_MODE, INIT_STATE => INIT_STATE)
            port map(state_i => states_q(i), taken_i => update_taken,
                     state_o => next_states(i), predict_o => predictions(i));
    end generate fsm_entries;

    pred_target <= targets_q(read_idx) when valid_q(read_idx) = '1' and
                    tags_q(read_idx) = pc_if(PC_WIDTH-1 downto INDEX_BITS)
                    else (others => '0');
    pred_taken <= predictions(read_idx) when valid_q(read_idx) = '1' and
                   tags_q(read_idx) = pc_if(PC_WIDTH-1 downto INDEX_BITS)
                   else '0';

    update_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                for i in 0 to ENTRY_COUNT-1 loop
                    states_q(i) <= INIT_STATE;
                    valid_q(i) <= '0';
                    tags_q(i) <= (others => '0');
                    targets_q(i) <= (others => '0');
                end loop;
            elsif update_en = '1' then
                states_q(write_idx) <= next_states(write_idx);
                valid_q(write_idx) <= '1';
                tags_q(write_idx) <= update_pc(PC_WIDTH-1 downto INDEX_BITS);
                targets_q(write_idx) <= update_target;
            end if;
        end if;
    end process update_proc;
end architecture rtl;
