library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Pipeline registers (6 entities). All use SYNCHRONOUS active-high rst_eff.
-- Address/PC fields are 12 bits [11:0]. Control bundles are plain pass-through vectors.
--
-- Control bundle bit order (MSB..LSB):
--   ex1 (6:0) = ALUSrc, InOp, OutOp, MOVS, FlagWrite, CarryWrite, SETC
--   ex2 (1b)  = CondJump
--   m   (2:0) = binary-encoded memory op (000=NONE, 001=LDD, 010=STD, 011=POP,
--               100=PUSH, 101=RET/RTI, 110=CALL, 111=INT/HWINT)
--   wb  (1:0) = RegWrite, MemToReg                (id_ex1, ex1_ex2)
--   wb  (2:0) = RegWrite, MemToReg, RTI           (ex2_mem, mem_wb)
--
-- HWINT metadata bit is flushed together with the control bits (deliberate deviation
-- from the docs) so a squashed HWINT never reaches EX2/MEM.HWINT and clears HWINT PENDING FF.

------------------------------------------------------------------------------
-- 1) PC_F2 + f2 Flush FF (F1 -> F2): 13 FFs
------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pc_f2_reg is
    port(
        clk       : in  std_logic;                      -- system clock (rising edge)
        rst_eff   : in  std_logic;                      -- internal reset, active-high, synchronous
        en        : in  std_logic;                      -- PC_F2 enable (f2_flush is NOT gated by it)
        pc_in     : in  std_logic_vector(11 downto 0);  -- PC from F1
        f2_flush_d : in std_logic;                      -- Redirect_Active OR Refetch
        pc_f2     : out std_logic_vector(11 downto 0);  -- PC of the word currently in F2
        f2_flush  : out std_logic                       -- F2 word is invalid (preset to '1' on reset)
    );
end entity pc_f2_reg;

architecture rtl of pc_f2_reg is
begin

    -- PC_F2: sync clear on rst_eff, load when enabled
    pc_f2_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                pc_f2 <= (others => '0');
            elsif en = '1' then
                pc_f2 <= pc_in;
            end if;
        end if;
    end process pc_f2_proc;

    -- f2 Flush FF: sync preset on rst_eff, otherwise follows input every clock
    f2_flush_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                f2_flush <= '1';
            else
                f2_flush <= f2_flush_d;
            end if;
        end if;
    end process f2_flush_proc;

end architecture rtl;

------------------------------------------------------------------------------
-- 2) IF/ID (F2 -> Decode): 44 FFs. Flush mux Mux[Z-82] lives upstream.
------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity if_id_reg is
    port(
        clk      : in  std_logic;                      -- system clock (rising edge)
        rst_eff  : in  std_logic;                      -- internal reset, active-high, synchronous
        en       : in  std_logic;                      -- IF/ID_EN = HLT_EN AND NOT Stall_ID
        instr_in : in  std_logic_vector(31 downto 0);  -- instruction after Mux[Z-82]
        pc_in    : in  std_logic_vector(11 downto 0);  -- PC_F2
        instr    : out std_logic_vector(31 downto 0);  -- IF/ID instruction (0 = NOP on reset)
        pc       : out std_logic_vector(11 downto 0)   -- IF/ID PC
    );
end entity if_id_reg;

architecture rtl of if_id_reg is
begin

    if_id_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                instr <= (others => '0');
                pc    <= (others => '0');
            elsif en = '1' then
                instr <= instr_in;
                pc    <= pc_in;
            end if;
        end if;
    end process if_id_proc;

end architecture rtl;

------------------------------------------------------------------------------
-- 3) ID/EX1 (Decode -> EX1): 134 FFs, always enabled
--    Data fields free-run; ex1/ex2/m/wb/hwint cleared on rst_eff or flush.
------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity id_ex1_reg is
    port(
        clk          : in  std_logic;                      -- system clock (rising edge)
        rst_eff      : in  std_logic;                      -- internal reset, active-high, synchronous
        flush        : in  std_logic;                      -- Flush_ID_EX1 (bubble)
        read_data1_i : in  std_logic_vector(31 downto 0);  -- RegFile ReadData1
        read_data2_i : in  std_logic_vector(31 downto 0);  -- RegFile ReadData2
        imm32_i      : in  std_logic_vector(31 downto 0);  -- immediate
        pc_i         : in  std_logic_vector(11 downto 0);  -- IF/ID PC
        a_i          : in  std_logic_vector(2 downto 0);   -- Rsrc1 index
        b_i          : in  std_logic_vector(2 downto 0);   -- Rsrc2 index
        d_i          : in  std_logic_vector(2 downto 0);   -- Rdst index
        func_i       : in  std_logic_vector(2 downto 0);   -- Func[2:0]
        hwint_i      : in  std_logic;                      -- HWINT metadata
        ex1_i        : in  std_logic_vector(6 downto 0);   -- EX1 controls
        ex2_i        : in  std_logic;                      -- EX2 control (CondJump)
        m_i          : in  std_logic_vector(2 downto 0);   -- M encoded op
        wb_i         : in  std_logic_vector(1 downto 0);   -- WB controls
        read_data1_o : out std_logic_vector(31 downto 0);
        read_data2_o : out std_logic_vector(31 downto 0);
        imm32_o      : out std_logic_vector(31 downto 0);
        pc_o         : out std_logic_vector(11 downto 0);
        a_o          : out std_logic_vector(2 downto 0);
        b_o          : out std_logic_vector(2 downto 0);
        d_o          : out std_logic_vector(2 downto 0);
        func_o       : out std_logic_vector(2 downto 0);
        hwint_o      : out std_logic;
        ex1_o        : out std_logic_vector(6 downto 0);
        ex2_o        : out std_logic;
        m_o          : out std_logic_vector(2 downto 0);
        wb_o         : out std_logic_vector(1 downto 0)
    );
end entity id_ex1_reg;

architecture rtl of id_ex1_reg is
begin

    -- Data fields: load every clock, no reset/flush
    id_ex1_data_proc : process(clk)
    begin
        if rising_edge(clk) then
            read_data1_o <= read_data1_i;
            read_data2_o <= read_data2_i;
            imm32_o      <= imm32_i;
            pc_o         <= pc_i;
            a_o          <= a_i;
            b_o          <= b_i;
            d_o          <= d_i;
            func_o       <= func_i;
        end if;
    end process id_ex1_data_proc;

    -- Control fields + HWINT: zeroed on rst_eff or flush
    id_ex1_ctrl_proc : process(clk)
    begin
        if rising_edge(clk) then
            if (rst_eff or flush) = '1' then
                hwint_o <= '0';
                ex1_o   <= (others => '0');
                ex2_o   <= '0';
                m_o     <= (others => '0');
                wb_o    <= (others => '0');
            else
                hwint_o <= hwint_i;
                ex1_o   <= ex1_i;
                ex2_o   <= ex2_i;
                m_o     <= m_i;
                wb_o    <= wb_i;
            end if;
        end if;
    end process id_ex1_ctrl_proc;

end architecture rtl;

------------------------------------------------------------------------------
-- 4) EX1/EX2 (EX1 -> EX2): 113 FFs, always enabled
------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ex1_ex2_reg is
    port(
        clk            : in  std_logic;                      -- system clock (rising edge)
        rst_eff        : in  std_logic;                      -- internal reset, active-high, synchronous
        flush          : in  std_logic;                      -- Flush_EX1_EX2 (bubble)
        calc_value_i   : in  std_logic_vector(31 downto 0);  -- ALU result
        read_data1_i   : in  std_logic_vector(11 downto 0);  -- forwarded ReadData1 [11:0]
        read_data2_i   : in  std_logic_vector(31 downto 0);  -- forwarded ReadData2
        imm_i          : in  std_logic_vector(11 downto 0);  -- immediate/offset [11:0]
        pc_i           : in  std_logic_vector(11 downto 0);
        d_i            : in  std_logic_vector(2 downto 0);
        func_i         : in  std_logic_vector(2 downto 0);
        hwint_i        : in  std_logic;
        ex2_i          : in  std_logic;                      -- CondJump
        m_i            : in  std_logic_vector(2 downto 0);
        wb_i           : in  std_logic_vector(1 downto 0);
        calc_value_o   : out std_logic_vector(31 downto 0);
        read_data1_o   : out std_logic_vector(11 downto 0);
        read_data2_o   : out std_logic_vector(31 downto 0);
        imm_o          : out std_logic_vector(11 downto 0);
        pc_o           : out std_logic_vector(11 downto 0);
        d_o            : out std_logic_vector(2 downto 0);
        func_o         : out std_logic_vector(2 downto 0);
        hwint_o        : out std_logic;
        ex2_o          : out std_logic;
        m_o            : out std_logic_vector(2 downto 0);
        wb_o           : out std_logic_vector(1 downto 0)
    );
end entity ex1_ex2_reg;

architecture rtl of ex1_ex2_reg is
begin

    -- Data fields: load every clock, no reset/flush
    ex1_ex2_data_proc : process(clk)
    begin
        if rising_edge(clk) then
            calc_value_o <= calc_value_i;
            read_data1_o <= read_data1_i;
            read_data2_o <= read_data2_i;
            imm_o        <= imm_i;
            pc_o         <= pc_i;
            d_o          <= d_i;
            func_o       <= func_i;
        end if;
    end process ex1_ex2_data_proc;

    -- Control fields + HWINT: zeroed on rst_eff or flush
    ex1_ex2_ctrl_proc : process(clk)
    begin
        if rising_edge(clk) then
            if (rst_eff or flush) = '1' then
                hwint_o <= '0';
                ex2_o   <= '0';
                m_o     <= (others => '0');
                wb_o    <= (others => '0');
            else
                hwint_o <= hwint_i;
                ex2_o   <= ex2_i;
                m_o     <= m_i;
                wb_o    <= wb_i;
            end if;
        end if;
    end process ex1_ex2_ctrl_proc;

end architecture rtl;

------------------------------------------------------------------------------
-- 5) EX2/MEM (EX2 -> MEM): 102 FFs, always enabled, no flush port
------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ex2_mem_reg is
    port(
        clk          : in  std_logic;                      -- system clock (rising edge)
        rst_eff      : in  std_logic;                      -- internal reset, active-high, synchronous
        calc_value_i : in  std_logic_vector(31 downto 0);
        calc_addr_i  : in  std_logic_vector(11 downto 0);  -- EX2 adder result
        read_data2_i : in  std_logic_vector(31 downto 0);  -- store data
        pc_i         : in  std_logic_vector(11 downto 0);
        ccr_i        : in  std_logic_vector(2 downto 0);   -- {C,N,Z}
        d_i          : in  std_logic_vector(2 downto 0);
        func0_i      : in  std_logic;                      -- FUNC[0]
        hwint_i      : in  std_logic;
        m_i          : in  std_logic_vector(2 downto 0);
        wb_i         : in  std_logic_vector(2 downto 0);   -- RegWrite, MemToReg, RTI
        calc_value_o : out std_logic_vector(31 downto 0);
        calc_addr_o  : out std_logic_vector(11 downto 0);
        read_data2_o : out std_logic_vector(31 downto 0);
        pc_o         : out std_logic_vector(11 downto 0);
        ccr_o        : out std_logic_vector(2 downto 0);
        d_o          : out std_logic_vector(2 downto 0);
        func0_o      : out std_logic;
        hwint_o      : out std_logic;
        m_o          : out std_logic_vector(2 downto 0);
        wb_o         : out std_logic_vector(2 downto 0)
    );
end entity ex2_mem_reg;

architecture rtl of ex2_mem_reg is
begin

    -- Data fields: load every clock, no reset
    ex2_mem_data_proc : process(clk)
    begin
        if rising_edge(clk) then
            calc_value_o <= calc_value_i;
            calc_addr_o  <= calc_addr_i;
            read_data2_o <= read_data2_i;
            pc_o         <= pc_i;
            ccr_o        <= ccr_i;
            d_o          <= d_i;
            func0_o      <= func0_i;
        end if;
    end process ex2_mem_data_proc;

    -- Control fields + HWINT: zeroed on rst_eff only
    ex2_mem_ctrl_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                hwint_o <= '0';
                m_o     <= (others => '0');
                wb_o    <= (others => '0');
            else
                hwint_o <= hwint_i;
                m_o     <= m_i;
                wb_o    <= wb_i;
            end if;
        end if;
    end process ex2_mem_ctrl_proc;

end architecture rtl;

------------------------------------------------------------------------------
-- 6) MEM/WB (MEM -> WB): 40 FFs, always enabled, no flush port
------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity mem_wb_reg is
    port(
        clk          : in  std_logic;                      -- system clock (rising edge)
        rst_eff      : in  std_logic;                      -- internal reset, active-high, synchronous
        calc_value_i : in  std_logic_vector(31 downto 0);
        d_i          : in  std_logic_vector(2 downto 0);
        wb_i         : in  std_logic_vector(2 downto 0);   -- RegWrite, MemToReg, RTI
        mem_op_i     : in  std_logic;                      -- MemoryOP
        ret_rti_i    : in  std_logic;                      -- RET/RTI
        calc_value_o : out std_logic_vector(31 downto 0);
        d_o          : out std_logic_vector(2 downto 0);
        wb_o         : out std_logic_vector(2 downto 0);
        mem_op_o     : out std_logic;
        ret_rti_o    : out std_logic
    );
end entity mem_wb_reg;

architecture rtl of mem_wb_reg is
begin

    -- Data fields: load every clock, no reset
    mem_wb_data_proc : process(clk)
    begin
        if rising_edge(clk) then
            calc_value_o <= calc_value_i;
            d_o          <= d_i;
        end if;
    end process mem_wb_data_proc;

    -- Control fields: zeroed on rst_eff only
    mem_wb_ctrl_proc : process(clk)
    begin
        if rising_edge(clk) then
            if rst_eff = '1' then
                wb_o      <= (others => '0');
                mem_op_o  <= '0';
                ret_rti_o <= '0';
            else
                wb_o      <= wb_i;
                mem_op_o  <= mem_op_i;
                ret_rti_o <= ret_rti_i;
            end if;
        end if;
    end process mem_wb_ctrl_proc;

end architecture rtl;
