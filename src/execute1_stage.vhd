library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Execute-1 Stage: Forwarding MUXes A/B, 3-way Port B priority MUX,
-- ALU instantiation, CCR_REG instantiation, and speculation-safe OUT.PORT register.
entity execute1_stage is
    port(
        clk                : in  std_logic;                      -- system clock
        rst_eff            : in  std_logic;                      -- active-high sync reset (for OUT.PORT)
        rst_eff_n          : in  std_logic;                      -- active-low reset (for CCR_REG)
        id_ex1_read_data1  : in  std_logic_vector(31 downto 0);  -- ID/EX1 ReadData1
        id_ex1_read_data2  : in  std_logic_vector(31 downto 0);  -- ID/EX1 ReadData2 or ALU Imm32
        id_ex1_imm         : in  std_logic_vector(11 downto 0);  -- ID/EX1 imm[11:0]
        id_ex1_func        : in  std_logic_vector(2 downto 0);   -- ID/EX1 Func[2:0]
        id_ex1_ex1         : in  std_logic_vector(6 downto 0);   -- ID/EX1 EX1 control bundle
        fwd_a              : in  std_logic_vector(1 downto 0);   -- Forwarding MUX A select
        fwd_b              : in  std_logic_vector(1 downto 0);   -- Forwarding MUX B select
        ex1_ex2_calc_value : in  std_logic_vector(31 downto 0);  -- EX1/EX2 forwarded value
        ex2_mem_calc_value : in  std_logic_vector(31 downto 0);  -- EX2/MEM forwarded value
        wb_write_data      : in  std_logic_vector(31 downto 0);  -- MEM/WB forwarded value
        in_port            : in  std_logic_vector(31 downto 0);  -- external IN.PORT
        rti_flags          : in  std_logic_vector(2 downto 0);   -- Mem.ReadData[31:29] for RTI
        mem_wb_rti         : in  std_logic;                      -- MEM/WB.WB.RTI
        cond_jump          : in  std_logic;                      -- EX2 taken conditional jump
        ex1_ex2_jump_func  : in  std_logic_vector(1 downto 0);   -- EX1/EX2.Func[2:1] for CCR clear
        calc_value         : out std_logic_vector(31 downto 0);  -- ALU result (or STD/PUSH store data) -> EX1/EX2
        fwd_a_addr         : out std_logic_vector(11 downto 0);  -- forwarded ReadData1[11:0] -> EX1/EX2
        imm_addr           : out std_logic_vector(11 downto 0);  -- imm[11:0] -> EX1/EX2
        ccr_out            : out std_logic_vector(2 downto 0);   -- CCR[2:0] = {C, N, Z}
        out_port           : out std_logic_vector(31 downto 0)   -- registered OUT.PORT
    );
end entity execute1_stage;

architecture rtl of execute1_stage is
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
    end component alu;

    component ccr_reg is
        port(
            clk         : in  std_logic;
            rst         : in  std_logic;
            z_in        : in  std_logic;
            n_in        : in  std_logic;
            c_in        : in  std_logic;
            setc        : in  std_logic;
            rti_flags   : in  std_logic_vector(2 downto 0);
            mem_wb_rti  : in  std_logic;
            flag_write  : in  std_logic;
            carry_write : in  std_logic;
            cond_jump   : in  std_logic;
            jump_func   : in  std_logic_vector(1 downto 0);
            ccr_out     : out std_logic_vector(2 downto 0)
        );
    end component ccr_reg;

    signal alu_src     : std_logic;
    signal in_op       : std_logic;
    signal out_op      : std_logic;
    signal flag_write  : std_logic;
    signal carry_write : std_logic;
    signal setc        : std_logic;

    signal fwd_a_val   : std_logic_vector(31 downto 0);
    signal fwd_b_eff   : std_logic_vector(1 downto 0);
    signal fwd_b_val   : std_logic_vector(31 downto 0);
    signal alu_b       : std_logic_vector(31 downto 0);
    signal alu_z       : std_logic;
    signal alu_n       : std_logic;
    signal alu_c       : std_logic;
    signal out_port_q  : std_logic_vector(31 downto 0);
begin

    -- Unpack EX1 control bundle: ex1(6:0) = is_alu_imm & in_op & out_op & movs & flag_write & carry_write & setc
    alu_src     <= id_ex1_ex1(6);
    in_op       <= id_ex1_ex1(5);
    out_op      <= id_ex1_ex1(4);
    flag_write  <= id_ex1_ex1(2);
    carry_write <= id_ex1_ex1(1);
    setc        <= id_ex1_ex1(0);

    -- Forwarding MUX A (00=ID/EX1, 01=EX1/EX2, 10=EX2/MEM, 11=MEM/WB)
    with fwd_a select
        fwd_a_val <= id_ex1_read_data1  when "00",
                     ex1_ex2_calc_value when "01",
                     ex2_mem_calc_value when "10",
                     wb_write_data      when others;

    -- Suppress Port B forwarding when id_ex1_read_data2 holds imm32 (LDM/IADD/SHL/SHR)
    fwd_b_eff <= "00" when alu_src = '1' else fwd_b;

    -- Forwarding MUX B (00=ID/EX1(ReadData2/imm32), 01=EX1/EX2, 10=EX2/MEM, 11=MEM/WB)
    with fwd_b_eff select
        fwd_b_val <= id_ex1_read_data2  when "00",
                     ex1_ex2_calc_value when "01",
                     ex2_mem_calc_value when "10",
                     wb_write_data      when others;

    -- Simplified 2:1 EX1 Port B MUX: IN.PORT > FwdB(or imm32)
    alu_b <= in_port when in_op = '1' else fwd_b_val;

    -- ALU instance
    alu_inst : alu
        port map(
            a      => fwd_a_val,
            b      => alu_b,
            func   => id_ex1_func,
            result => calc_value,
            z      => alu_z,
            n      => alu_n,
            c      => alu_c
        );

    -- CCR register instance (active-low rst_eff_n)
    ccr_inst : ccr_reg
        port map(
            clk         => clk,
            rst         => rst_eff_n,
            z_in        => alu_z,
            n_in        => alu_n,
            c_in        => alu_c,
            setc        => setc,
            rti_flags   => rti_flags,
            mem_wb_rti  => mem_wb_rti,
            flag_write  => flag_write,
            carry_write => carry_write,
            cond_jump   => cond_jump,
            jump_func   => ex1_ex2_jump_func,
            ccr_out     => ccr_out
        );

    -- Speculation-safe OUT.PORT register: synchronous active-high rst_eff,
    -- updates only when out_op = '1' and cond_jump = '0'
    out_port_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                out_port_q <= (others => '0');
            elsif out_op = '1' and cond_jump = '0' then
                out_port_q <= alu_b;
            end if;
        end if;
    end process out_port_proc;

    out_port <= out_port_q;

    -- Sliced outputs for EX1/EX2
    fwd_a_addr <= fwd_a_val(11 downto 0);
    imm_addr   <= id_ex1_imm;

end architecture rtl;
