library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Top-level 6-stage pipelined Von-Neumann processor.
-- Stages: Fetch (F1/F2) -> Decode -> Execute-1 -> Execute-2 -> Memory -> Write-Back.
entity processor is
    generic(
        INIT_FILE : string := "";  -- simulation .mem image path; "" = all zero
        ENABLE_DYNAMIC_BP : boolean := true;
        FSM_MODE : integer := 1;
        BP_INDEX_BITS : positive := 5;
        BP_INIT_STATE : std_logic_vector(1 downto 0) := "01"
    );
    port(
        clk      : in  std_logic;                      -- system clock (rising edge; RegFile writes falling edge)
        rst      : in  std_logic;                      -- external async reset, active-low ('0' = reset)
        intr     : in  std_logic;                      -- external non-maskable hardware interrupt
        in_port  : in  std_logic_vector(31 downto 0);  -- 32-bit input port
        out_port : out std_logic_vector(31 downto 0)   -- 32-bit output port
    );
end entity processor;

architecture structural of processor is

    --------------------------------------------------------------------------
    -- Component Declarations
    --------------------------------------------------------------------------
    component rst_fsm is
        port(
            clk     : in  std_logic;
            rst     : in  std_logic;
            rst_eff : out std_logic
        );
    end component rst_fsm;

    component memory is
        generic(
            INIT_FILE : string := ""
        );
        port(
            clk        : in  std_logic;
            mem_read   : in  std_logic;
            mem_write  : in  std_logic;
            address    : in  std_logic_vector(11 downto 0);
            write_data : in  std_logic_vector(31 downto 0);
            read_data  : out std_logic_vector(31 downto 0)
        );
    end component memory;

    component register_file is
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
    end component register_file;

    component control_unit is
        port(
            opcode       : in  std_logic_vector(4 downto 0);
            func         : in  std_logic_vector(2 downto 0);
            int_bit      : in  std_logic;
            f2_invalid   : in  std_logic;
            imm32_valid  : out std_logic;
            w8_imm32     : out std_logic;
            is_swp       : out std_logic;
            jump_or_call : out std_logic;
            is_hlt       : out std_logic;
            read_a       : out std_logic;
            read_b       : out std_logic;
            alu_src      : out std_logic;
            in_op        : out std_logic;
            out_op       : out std_logic;
            movs         : out std_logic;
            flag_write   : out std_logic;
            carry_write  : out std_logic;
            setc         : out std_logic;
            cond_jump    : out std_logic;
            mem_read     : out std_logic;
            mem_write    : out std_logic;
            memory_op    : out std_logic;
            stack_op     : out std_logic;
            ret_rti      : out std_logic;
            call_op      : out std_logic;
            int_op       : out std_logic;
            reg_write    : out std_logic;
            mem_to_reg   : out std_logic
        );
    end component control_unit;

    component forwarding_unit is
        port(
            id_ex1_a           : in  std_logic_vector(2 downto 0);
            id_ex1_b           : in  std_logic_vector(2 downto 0);
            id_ex1_movs        : in  std_logic;
            ex1_ex2_d          : in  std_logic_vector(2 downto 0);
            ex1_ex2_reg_write  : in  std_logic;
            ex1_ex2_mem_to_reg : in  std_logic;
            ex2_mem_d          : in  std_logic_vector(2 downto 0);
            ex2_mem_reg_write  : in  std_logic;
            ex2_mem_mem_to_reg : in  std_logic;
            mem_wb_d           : in  std_logic_vector(2 downto 0);
            mem_wb_reg_write   : in  std_logic;
            fwd_a              : out std_logic_vector(1 downto 0);
            fwd_b              : out std_logic_vector(1 downto 0)
        );
    end component forwarding_unit;

    component hazard_detection_unit is
        port(
            rst                : in  std_logic;
            f2_invalid         : in  std_logic;
            w8_imm32           : in  std_logic;
            is_swp             : in  std_logic;
            cond_jump          : in  std_logic;
            uncond_jump_call   : in  std_logic;
            hlt_halted         : in  std_logic;
            mem_wb_ret         : in  std_logic;
            cu_ret_rti         : in  std_logic;
            id_ex1_ret_rti     : in  std_logic;
            ex1_ex2_ret_rti    : in  std_logic;
            ex2_mem_ret_rti    : in  std_logic;
            if_id_a            : in  std_logic_vector(2 downto 0);
            if_id_b            : in  std_logic_vector(2 downto 0);
            read_a             : in  std_logic;
            read_b             : in  std_logic;
            id_ex1_mem_to_reg  : in  std_logic;
            id_ex1_d           : in  std_logic_vector(2 downto 0);
            ex1_ex2_mem_to_reg : in  std_logic;
            ex1_ex2_d          : in  std_logic_vector(2 downto 0);
            ex2_mem_mem_to_reg : in  std_logic;
            ex2_mem_d          : in  std_logic_vector(2 downto 0);
            stall_id           : out std_logic;
            redirect_active    : out std_logic;
            refetch            : out std_logic;
            pc_f2_en           : out std_logic;
            f2_flush_d         : out std_logic;
            flush_if_id        : out std_logic;
            flush_id_ex1       : out std_logic;
            flush_ex1_ex2      : out std_logic;
            flush_ex2_mem      : out std_logic;
            flush_mem_wb       : out std_logic
        );
    end component hazard_detection_unit;

    component int_unit is
        port(
            clk           : in  std_logic;
            rst_eff       : in  std_logic;
            hw_int        : in  std_logic;
            f2_inst       : in  std_logic_vector(2 downto 0);
            ifid_inst     : in  std_logic_vector(2 downto 0);
            hwint_exist   : in  std_logic;
            ex2_mem_hwint : in  std_logic;
            f2_invalid    : in  std_logic;
            imm32_valid   : in  std_logic;
            halted        : in  std_logic;
            inject_hwint  : out std_logic;
            is_int        : out std_logic;
            int_index     : out std_logic_vector(1 downto 0)
        );
    end component int_unit;

    component hlt_fsm is
        port(
            clk              : in  std_logic;
            rst_eff          : in  std_logic;
            is_hlt           : in  std_logic;
            conditional_jump : in  std_logic;
            mem_wb_ret       : in  std_logic;
            hlt_en           : out std_logic;
            hlt_pc_en        : out std_logic;
            halted           : out std_logic
        );
    end component hlt_fsm;

    component pc_f2_reg is
        port(
            clk        : in  std_logic;
            rst_eff    : in  std_logic;
            en         : in  std_logic;
            pc_in      : in  std_logic_vector(11 downto 0);
            f2_flush_d : in  std_logic;
            pc_f2      : out std_logic_vector(11 downto 0);
            f2_flush   : out std_logic
        );
    end component pc_f2_reg;

    component if_id_reg is
        port(
            clk      : in  std_logic;
            rst_eff  : in  std_logic;
            en       : in  std_logic;
            instr_in : in  std_logic_vector(31 downto 0);
            pc_in    : in  std_logic_vector(11 downto 0);
            instr    : out std_logic_vector(31 downto 0);
            pc       : out std_logic_vector(11 downto 0)
        );
    end component if_id_reg;

    component id_ex1_reg is
        port(
            clk          : in  std_logic;
            rst_eff      : in  std_logic;
            flush        : in  std_logic;
            read_data1_i : in  std_logic_vector(31 downto 0);
            read_data2_i : in  std_logic_vector(31 downto 0);
            imm32_i      : in  std_logic_vector(31 downto 0);
            pc_i         : in  std_logic_vector(11 downto 0);
            a_i          : in  std_logic_vector(2 downto 0);
            b_i          : in  std_logic_vector(2 downto 0);
            d_i          : in  std_logic_vector(2 downto 0);
            func_i       : in  std_logic_vector(2 downto 0);
            hwint_i      : in  std_logic;
            ex1_i        : in  std_logic_vector(6 downto 0);
            ex2_i        : in  std_logic;
            m_i          : in  std_logic_vector(2 downto 0);
            wb_i         : in  std_logic_vector(1 downto 0);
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
    end component id_ex1_reg;

    component ex1_ex2_reg is
        port(
            clk          : in  std_logic;
            rst_eff      : in  std_logic;
            flush        : in  std_logic;
            calc_value_i : in  std_logic_vector(31 downto 0);
            read_data1_i : in  std_logic_vector(11 downto 0);
            read_data2_i : in  std_logic_vector(31 downto 0);
            imm_i        : in  std_logic_vector(11 downto 0);
            pc_i         : in  std_logic_vector(11 downto 0);
            d_i          : in  std_logic_vector(2 downto 0);
            func_i       : in  std_logic_vector(2 downto 0);
            hwint_i      : in  std_logic;
            ex2_i        : in  std_logic;
            m_i          : in  std_logic_vector(2 downto 0);
            wb_i         : in  std_logic_vector(1 downto 0);
            calc_value_o : out std_logic_vector(31 downto 0);
            read_data1_o : out std_logic_vector(11 downto 0);
            read_data2_o : out std_logic_vector(31 downto 0);
            imm_o        : out std_logic_vector(11 downto 0);
            pc_o         : out std_logic_vector(11 downto 0);
            d_o          : out std_logic_vector(2 downto 0);
            func_o       : out std_logic_vector(2 downto 0);
            hwint_o      : out std_logic;
            ex2_o        : out std_logic;
            m_o          : out std_logic_vector(2 downto 0);
            wb_o         : out std_logic_vector(1 downto 0)
        );
    end component ex1_ex2_reg;

    component ex2_mem_reg is
        port(
            clk          : in  std_logic;
            rst_eff      : in  std_logic;
            calc_value_i : in  std_logic_vector(31 downto 0);
            calc_addr_i  : in  std_logic_vector(11 downto 0);
            read_data2_i : in  std_logic_vector(31 downto 0);
            pc_i         : in  std_logic_vector(11 downto 0);
            ccr_i        : in  std_logic_vector(2 downto 0);
            d_i          : in  std_logic_vector(2 downto 0);
            func0_i      : in  std_logic;
            hwint_i      : in  std_logic;
            m_i          : in  std_logic_vector(2 downto 0);
            wb_i         : in  std_logic_vector(2 downto 0);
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
    end component ex2_mem_reg;

    component mem_wb_reg is
        port(
            clk          : in  std_logic;
            rst_eff      : in  std_logic;
            calc_value_i : in  std_logic_vector(31 downto 0);
            d_i          : in  std_logic_vector(2 downto 0);
            wb_i         : in  std_logic_vector(2 downto 0);
            mem_op_i     : in  std_logic;
            ret_rti_i    : in  std_logic;
            calc_value_o : out std_logic_vector(31 downto 0);
            d_o          : out std_logic_vector(2 downto 0);
            wb_o         : out std_logic_vector(2 downto 0);
            mem_op_o     : out std_logic;
            ret_rti_o    : out std_logic
        );
    end component mem_wb_reg;

    component fetch_stage is
        port(
            clk               : in  std_logic;
            rst_eff           : in  std_logic;
            hlt_pc_en         : in  std_logic;
            ex2_mem_memory_op : in  std_logic;
            ex2_mem_mem_read  : in  std_logic;
            ex2_mem_mem_write : in  std_logic;
            mem_stage_addr    : in  std_logic_vector(11 downto 0);
            redirect_active   : in  std_logic;
            refetch           : in  std_logic;
            cond_jump         : in  std_logic;
            cond_target       : in  std_logic_vector(11 downto 0);
            mem_wb_ret        : in  std_logic;
            ret_target        : in  std_logic_vector(11 downto 0);
            uncond_jump_call  : in  std_logic;
            bp_enable         : in  std_logic;
            bp_pred_taken     : in  std_logic;
            bp_pred_target    : in  std_logic_vector(11 downto 0);
            recover_wait      : in  std_logic;
            pc_f2             : in  std_logic_vector(11 downto 0);
            f2_flush          : in  std_logic;
            mem_wb_mem_op     : in  std_logic;
            mem_read_data     : in  std_logic_vector(31 downto 0);
            imm32_valid       : in  std_logic;
            inject_hwint      : in  std_logic;
            is_swp            : in  std_logic;
            if_id_instr       : in  std_logic_vector(31 downto 0);
            flush_if_id       : in  std_logic;
            is_int            : in  std_logic;
            int_index         : in  std_logic_vector(1 downto 0);
            pc_out            : out std_logic_vector(11 downto 0);
            mem_addr_out      : out std_logic_vector(11 downto 0);
            mem_read_out      : out std_logic;
            mem_write_out     : out std_logic;
            f2_invalid_out    : out std_logic;
            f2_imm32_out      : out std_logic_vector(31 downto 0);
            f2_inst_out       : out std_logic_vector(31 downto 0)
        );
    end component fetch_stage;

    component decode_stage is
        port(
            if_id_instr      : in  std_logic_vector(31 downto 0);
            f2_invalid       : in  std_logic;
            stall_id         : in  std_logic;
            hlt_en           : in  std_logic;
            cond_jump_taken  : in  std_logic;
            mem_wb_ret       : in  std_logic;
            is_swp           : in  std_logic;
            read_a           : in  std_logic;
            jump_or_call     : in  std_logic;
            alu_src          : in  std_logic;
            in_op            : in  std_logic;
            out_op           : in  std_logic;
            movs             : in  std_logic;
            flag_write       : in  std_logic;
            carry_write      : in  std_logic;
            setc             : in  std_logic;
            cond_jump        : in  std_logic;
            mem_read         : in  std_logic;
            mem_write        : in  std_logic;
            stack_op         : in  std_logic;
            ret_rti          : in  std_logic;
            call_op          : in  std_logic;
            int_op           : in  std_logic;
            reg_write        : in  std_logic;
            mem_to_reg       : in  std_logic;
            opcode           : out std_logic_vector(4 downto 0);
            a                : out std_logic_vector(2 downto 0);
            b                : out std_logic_vector(2 downto 0);
            d                : out std_logic_vector(2 downto 0);
            hdu_a            : out std_logic_vector(2 downto 0);
            hdu_read_a       : out std_logic;
            func             : out std_logic_vector(2 downto 0);
            int_bit          : out std_logic;
            id_hwint         : out std_logic;
            uncond_jump_call : out std_logic;
            if_id_en         : out std_logic;
            ex1_ctrl         : out std_logic_vector(6 downto 0);
            ex2_ctrl         : out std_logic;
            m_ctrl           : out std_logic_vector(2 downto 0);
            wb_ctrl          : out std_logic_vector(1 downto 0)
        );
    end component decode_stage;

    component execute1_stage is
        port(
            clk                : in  std_logic;
            rst_eff            : in  std_logic;
            rst_eff_n          : in  std_logic;
            id_ex1_read_data1  : in  std_logic_vector(31 downto 0);
            id_ex1_read_data2  : in  std_logic_vector(31 downto 0);
            id_ex1_imm32       : in  std_logic_vector(31 downto 0);
            id_ex1_func        : in  std_logic_vector(2 downto 0);
            id_ex1_ex1         : in  std_logic_vector(6 downto 0);
            fwd_a              : in  std_logic_vector(1 downto 0);
            fwd_b              : in  std_logic_vector(1 downto 0);
            ex1_ex2_calc_value : in  std_logic_vector(31 downto 0);
            ex2_mem_calc_value : in  std_logic_vector(31 downto 0);
            wb_write_data      : in  std_logic_vector(31 downto 0);
            in_port            : in  std_logic_vector(31 downto 0);
            rti_flags          : in  std_logic_vector(2 downto 0);
            mem_wb_rti         : in  std_logic;
            cond_jump          : in  std_logic;
            ex1_ex2_jump_func  : in  std_logic_vector(1 downto 0);
            calc_value         : out std_logic_vector(31 downto 0);
            fwd_a_addr         : out std_logic_vector(11 downto 0);
            fwd_b_out          : out std_logic_vector(31 downto 0);
            imm_addr           : out std_logic_vector(11 downto 0);
            ccr_out            : out std_logic_vector(2 downto 0);
            out_port           : out std_logic_vector(31 downto 0)
        );
    end component execute1_stage;

    component execute2_stage is
        port(
            ex1_ex2_read_data1 : in  std_logic_vector(11 downto 0);
            ex1_ex2_imm        : in  std_logic_vector(11 downto 0);
            ex1_ex2_func       : in  std_logic_vector(2 downto 0);
            ex1_ex2_cond_jump  : in  std_logic;
            ex1_ex2_ret_rti    : in  std_logic;
            ex1_ex2_wb         : in  std_logic_vector(1 downto 0);
            ccr                : in  std_logic_vector(2 downto 0);
            cond_jump_taken    : out std_logic;
            cond_target        : out std_logic_vector(11 downto 0);
            calc_addr          : out std_logic_vector(11 downto 0);
            wb_out             : out std_logic_vector(2 downto 0)
        );
    end component execute2_stage;

    component memory_stage is
        port(
            clk                : in  std_logic;
            rst_eff_n          : in  std_logic;
            ex2_mem_calc_addr  : in  std_logic_vector(11 downto 0);
            ex2_mem_read_data2 : in  std_logic_vector(31 downto 0);
            ex2_mem_pc         : in  std_logic_vector(11 downto 0);
            ex2_mem_ccr        : in  std_logic_vector(2 downto 0);
            ex2_mem_func0      : in  std_logic;
            ex2_mem_hwint      : in  std_logic;
            ex2_mem_m          : in  std_logic_vector(2 downto 0);
            mem_addr           : out std_logic_vector(11 downto 0);
            store_data         : out std_logic_vector(31 downto 0);
            sp_val             : out std_logic_vector(11 downto 0);
            mem_read           : out std_logic;
            mem_write          : out std_logic;
            memory_op          : out std_logic;
            ret_rti            : out std_logic
        );
    end component memory_stage;

    component writeback_stage is
        port(
            mem_wb_wb         : in  std_logic_vector(2 downto 0);
            mem_wb_calc_value : in  std_logic_vector(31 downto 0);
            mem_read_data     : in  std_logic_vector(31 downto 0);
            reg_write         : out std_logic;
            rti               : out std_logic;
            wb_write_data     : out std_logic_vector(31 downto 0);
            rti_flags         : out std_logic_vector(2 downto 0);
            ret_target_pc     : out std_logic_vector(11 downto 0)
        );
    end component writeback_stage;

    --------------------------------------------------------------------------
    -- Internal Signals
    --------------------------------------------------------------------------
    -- Reset & Halt
    signal rst_eff         : std_logic;
    signal rst_eff_n       : std_logic;
    signal hlt_en          : std_logic;
    signal hlt_pc_en       : std_logic;
    signal hlt_halted      : std_logic;

    -- Memory interface
    signal mem_addr_muxed  : std_logic_vector(11 downto 0);
    signal mem_read_en     : std_logic;
    signal mem_write_en    : std_logic;
    signal mem_read_data   : std_logic_vector(31 downto 0);

    -- Fetch (F1 / F2) & Interrupts
    signal pc_f1           : std_logic_vector(11 downto 0);
    signal pc_f2           : std_logic_vector(11 downto 0);
    signal f2_flush        : std_logic;
    signal f2_invalid      : std_logic;
    signal f2_imm32        : std_logic_vector(31 downto 0);
    signal f2_inst         : std_logic_vector(31 downto 0);
    signal inject_hwint    : std_logic;
    signal is_int          : std_logic;
    signal int_index       : std_logic_vector(1 downto 0);
    signal hwint_exist     : std_logic;

    -- IF/ID & Decode
    signal if_id_en        : std_logic;
    signal if_id_instr     : std_logic_vector(31 downto 0);
    signal if_id_pc        : std_logic_vector(11 downto 0);
    signal id_opcode       : std_logic_vector(4 downto 0);
    signal id_a            : std_logic_vector(2 downto 0);
    signal id_b            : std_logic_vector(2 downto 0);
    signal id_d            : std_logic_vector(2 downto 0);
    signal hdu_if_id_a     : std_logic_vector(2 downto 0);
    signal hdu_read_a      : std_logic;
    signal id_func         : std_logic_vector(2 downto 0);
    signal id_int_bit      : std_logic;
    signal id_hwint        : std_logic;
    signal uncond_jump_call: std_logic;
    signal rf_read_data1   : std_logic_vector(31 downto 0);
    signal rf_read_data2   : std_logic_vector(31 downto 0);

    -- Control Unit outputs
    signal cu_imm32_valid  : std_logic;
    signal cu_w8_imm32     : std_logic;
    signal cu_is_swp       : std_logic;
    signal cu_jump_or_call : std_logic;
    signal cu_is_hlt       : std_logic;
    signal cu_read_a       : std_logic;
    signal cu_read_b       : std_logic;
    signal cu_alu_src      : std_logic;
    signal cu_in_op        : std_logic;
    signal cu_out_op       : std_logic;
    signal cu_movs         : std_logic;
    signal cu_flag_write   : std_logic;
    signal cu_carry_write  : std_logic;
    signal cu_setc         : std_logic;
    signal cu_cond_jump    : std_logic;
    signal cu_mem_read     : std_logic;
    signal cu_mem_write    : std_logic;
    signal cu_memory_op    : std_logic;
    signal cu_stack_op     : std_logic;
    signal cu_ret_rti      : std_logic;
    signal cu_call_op      : std_logic;
    signal cu_int_op       : std_logic;
    signal cu_reg_write    : std_logic;
    signal cu_mem_to_reg   : std_logic;

    signal id_ex1_ctrl     : std_logic_vector(6 downto 0);
    signal id_ex2_ctrl     : std_logic;
    signal id_m_ctrl       : std_logic_vector(2 downto 0);
    signal id_wb_ctrl      : std_logic_vector(1 downto 0);

    -- Hazard Detection Unit
    signal stall_id        : std_logic;
    signal redirect_active : std_logic;
    signal refetch         : std_logic;
    signal pc_f2_en        : std_logic;
    signal f2_flush_d      : std_logic;
    signal flush_if_id     : std_logic;
    signal flush_id_ex1    : std_logic;
    signal flush_ex1_ex2   : std_logic;

    -- ID/EX1 & Execute-1
    signal id_ex1_read_data1 : std_logic_vector(31 downto 0);
    signal id_ex1_read_data2 : std_logic_vector(31 downto 0);
    signal id_ex1_imm32      : std_logic_vector(31 downto 0);
    signal id_ex1_pc         : std_logic_vector(11 downto 0);
    signal id_ex1_a          : std_logic_vector(2 downto 0);
    signal id_ex1_b          : std_logic_vector(2 downto 0);
    signal id_ex1_d          : std_logic_vector(2 downto 0);
    signal id_ex1_func       : std_logic_vector(2 downto 0);
    signal id_ex1_hwint      : std_logic;
    signal id_ex1_ex1        : std_logic_vector(6 downto 0);
    signal id_ex1_ex2        : std_logic;
    signal id_ex1_m          : std_logic_vector(2 downto 0);
    signal id_ex1_ret_rti    : std_logic;
    signal id_ex1_wb         : std_logic_vector(1 downto 0);

    signal fwd_a             : std_logic_vector(1 downto 0);
    signal fwd_b             : std_logic_vector(1 downto 0);
    signal ex1_calc_value    : std_logic_vector(31 downto 0);
    signal ex1_fwd_a_addr    : std_logic_vector(11 downto 0);
    signal ex1_fwd_b_val     : std_logic_vector(31 downto 0);
    signal ex1_imm_addr      : std_logic_vector(11 downto 0);
    signal ccr_val           : std_logic_vector(2 downto 0);

    -- EX1/EX2 & Execute-2
    signal ex1_ex2_calc_value : std_logic_vector(31 downto 0);
    signal ex1_ex2_read_data1 : std_logic_vector(11 downto 0);
    signal ex1_ex2_read_data2 : std_logic_vector(31 downto 0);
    signal ex1_ex2_imm        : std_logic_vector(11 downto 0);
    signal ex1_ex2_pc         : std_logic_vector(11 downto 0);
    signal ex1_ex2_d          : std_logic_vector(2 downto 0);
    signal ex1_ex2_func       : std_logic_vector(2 downto 0);
    signal ex1_ex2_hwint      : std_logic;
    signal ex1_ex2_ex2        : std_logic;
    signal ex1_ex2_m          : std_logic_vector(2 downto 0);
    signal ex1_ex2_ret_rti    : std_logic;
    signal ex1_ex2_wb         : std_logic_vector(1 downto 0);

    signal cond_jump_taken    : std_logic;
    signal cond_target        : std_logic_vector(11 downto 0);
    signal ex2_calc_addr      : std_logic_vector(11 downto 0);
    signal ex2_wb_out         : std_logic_vector(2 downto 0);

    -- EX2/MEM & Memory Stage
    signal ex2_mem_calc_value : std_logic_vector(31 downto 0);
    signal ex2_mem_calc_addr  : std_logic_vector(11 downto 0);
    signal ex2_mem_read_data2 : std_logic_vector(31 downto 0);
    signal ex2_mem_pc         : std_logic_vector(11 downto 0);
    signal ex2_mem_ccr        : std_logic_vector(2 downto 0);
    signal ex2_mem_d          : std_logic_vector(2 downto 0);
    signal ex2_mem_func0      : std_logic;
    signal ex2_mem_hwint      : std_logic;
    signal ex2_mem_m          : std_logic_vector(2 downto 0);
    signal ex2_mem_wb         : std_logic_vector(2 downto 0);

    signal mem_stage_addr     : std_logic_vector(11 downto 0);
    signal mem_store_data     : std_logic_vector(31 downto 0);
    signal sp_val             : std_logic_vector(11 downto 0);
    signal ex2_mem_mem_read   : std_logic;
    signal ex2_mem_mem_write  : std_logic;
    signal ex2_mem_memory_op  : std_logic;
    signal ex2_mem_ret_rti    : std_logic;

    -- MEM/WB & Write-Back Stage
    signal mem_wb_calc_value  : std_logic_vector(31 downto 0);
    signal mem_wb_d           : std_logic_vector(2 downto 0);
    signal mem_wb_wb          : std_logic_vector(2 downto 0);
    signal mem_wb_mem_op      : std_logic;
    signal mem_wb_ret_rti     : std_logic;

    signal wb_reg_write       : std_logic;
    signal wb_rti             : std_logic;
    signal wb_write_data      : std_logic_vector(31 downto 0);
    signal wb_rti_flags       : std_logic_vector(2 downto 0);
    signal ret_target_pc      : std_logic_vector(11 downto 0);

    signal bp_lookup_taken    : std_logic;
    signal bp_lookup_target   : std_logic_vector(11 downto 0);
    signal bp_f2_taken_q      : std_logic := '0';
    signal bp_f2_target_q     : std_logic_vector(11 downto 0) := (others => '0');
    signal bp_ifid_taken_q    : std_logic := '0';
    signal bp_ifid_target_q   : std_logic_vector(11 downto 0) := (others => '0');
    signal bp_idex_taken_q    : std_logic := '0';
    signal bp_idex_target_q   : std_logic_vector(11 downto 0) := (others => '0');
    signal bp_ex1ex2_taken_q  : std_logic := '0';
    signal bp_ex1ex2_target_q : std_logic_vector(11 downto 0) := (others => '0');
    signal branch_mispredict  : std_logic;
    signal branch_recover_pc  : std_logic_vector(11 downto 0);
    signal branch_recovery_pending : std_logic := '0';
    signal branch_recovery_control : std_logic;
    signal bp_update_en       : std_logic;
    signal bp_enable_sl       : std_logic;

begin

    dynamic_bp_gen : if ENABLE_DYNAMIC_BP generate
        bp_inst : entity work.branch_predictor
            generic map(PC_WIDTH => 12, INDEX_BITS => BP_INDEX_BITS,
                        FSM_MODE => FSM_MODE, INIT_STATE => BP_INIT_STATE)
            port map(clk => clk, rst_eff => rst_eff, pc_if => pc_f1,
                     pred_taken => bp_lookup_taken, pred_target => bp_lookup_target,
                     update_en => bp_update_en, update_pc => ex1_ex2_pc,
                     update_taken => cond_jump_taken, update_target => cond_target);

        bp_enable_sl <= '1';
        bp_update_en <= ex1_ex2_ex2 and rst_eff_n and
                        (not ex2_mem_ret_rti) and (not mem_wb_ret_rti) and
                        (not hlt_halted) and (not inject_hwint) and
                        (not is_int) and (not uncond_jump_call);

        branch_mispredict <= '1' when ex1_ex2_ex2 = '1' and
                             ((cond_jump_taken /= bp_ex1ex2_taken_q) or
                              (cond_jump_taken = '1' and bp_ex1ex2_taken_q = '1' and
                               cond_target /= bp_ex1ex2_target_q))
                             else '0';
        branch_recover_pc <= cond_target when cond_jump_taken = '1' else
                             std_logic_vector(unsigned(ex1_ex2_pc) + 2) when ex1_ex2_ex2 = '1' else
                             std_logic_vector(unsigned(ex1_ex2_pc) + 1);
        branch_recovery_control <= branch_mispredict or branch_recovery_pending;

        recovery_pending_proc : process(clk)
        begin
            if rising_edge(clk) then
                if rst_eff = '1' then
                    branch_recovery_pending <= '0';
                else
                    branch_recovery_pending <= branch_mispredict;
                end if;
            end if;
        end process recovery_pending_proc;

        bp_meta_proc : process(clk)
        begin
            if rising_edge(clk) then
                if rst_eff = '1' then
                    bp_f2_taken_q <= '0'; bp_f2_target_q <= (others => '0');
                    bp_ifid_taken_q <= '0'; bp_ifid_target_q <= (others => '0');
                    bp_idex_taken_q <= '0'; bp_idex_target_q <= (others => '0');
                    bp_ex1ex2_taken_q <= '0'; bp_ex1ex2_target_q <= (others => '0');
                else
                    if f2_invalid = '1' or redirect_active = '1' or refetch = '1' then
                        bp_f2_taken_q <= '0';
                        bp_f2_target_q <= (others => '0');
                    elsif pc_f2_en = '1' then
                        bp_f2_taken_q <= bp_lookup_taken;
                        bp_f2_target_q <= bp_lookup_target;
                    end if;
                    if flush_if_id = '1' then
                        bp_ifid_taken_q <= '0'; bp_ifid_target_q <= (others => '0');
                    elsif if_id_en = '1' then
                        bp_ifid_taken_q <= bp_f2_taken_q; bp_ifid_target_q <= bp_f2_target_q;
                    end if;
                    if flush_id_ex1 = '1' then
                        bp_idex_taken_q <= '0'; bp_idex_target_q <= (others => '0');
                    else
                        bp_idex_taken_q <= bp_ifid_taken_q; bp_idex_target_q <= bp_ifid_target_q;
                    end if;
                    if flush_ex1_ex2 = '1' then
                        bp_ex1ex2_taken_q <= '0'; bp_ex1ex2_target_q <= (others => '0');
                    else
                        bp_ex1ex2_taken_q <= bp_idex_taken_q; bp_ex1ex2_target_q <= bp_idex_target_q;
                    end if;
                end if;
            end if;
        end process bp_meta_proc;
    end generate dynamic_bp_gen;

    static_bp_gen : if not ENABLE_DYNAMIC_BP generate
        bp_lookup_taken <= '0';
        bp_lookup_target <= (others => '0');
        bp_f2_taken_q <= '0';
        bp_f2_target_q <= (others => '0');
        bp_ifid_taken_q <= '0';
        bp_ifid_target_q <= (others => '0');
        bp_idex_taken_q <= '0';
        bp_idex_target_q <= (others => '0');
        bp_ex1ex2_taken_q <= '0';
        bp_ex1ex2_target_q <= (others => '0');
        bp_update_en <= '0';
        bp_enable_sl <= '0';
        branch_mispredict <= cond_jump_taken;
        branch_recover_pc <= cond_target;
        branch_recovery_pending <= '0';
        branch_recovery_control <= cond_jump_taken;
    end generate static_bp_gen;

    --------------------------------------------------------------------------
    -- Global Reset FSM & Polarity Conversion
    --------------------------------------------------------------------------
    rst_fsm_inst : rst_fsm
        port map(
            clk     => clk,
            rst     => rst,
            rst_eff => rst_eff
        );

    rst_eff_n <= not rst_eff;

    --------------------------------------------------------------------------
    -- Unified Von-Neumann M10K Memory
    --------------------------------------------------------------------------
    mem_inst : memory
        generic map(
            INIT_FILE => INIT_FILE
        )
        port map(
            clk        => clk,
            mem_read   => mem_read_en,
            mem_write  => mem_write_en,
            address    => mem_addr_muxed,
            write_data => mem_store_data,
            read_data  => mem_read_data
        );

    --------------------------------------------------------------------------
    -- Fetch Stage (F1 + F2) & PC_F2 / f2 Flush Register
    --------------------------------------------------------------------------
    fetch_inst : fetch_stage
        port map(
            clk               => clk,
            rst_eff           => rst_eff,
            hlt_pc_en         => hlt_pc_en,
            ex2_mem_memory_op => ex2_mem_memory_op,
            ex2_mem_mem_read  => ex2_mem_mem_read,
            ex2_mem_mem_write => ex2_mem_mem_write,
            mem_stage_addr    => mem_stage_addr,
            redirect_active   => redirect_active,
            refetch           => refetch,
            cond_jump         => branch_mispredict,
            cond_target       => branch_recover_pc,
            mem_wb_ret        => mem_wb_ret_rti,
            ret_target        => ret_target_pc,
            uncond_jump_call  => uncond_jump_call,
            bp_enable         => bp_enable_sl,
            bp_pred_taken     => bp_f2_taken_q,
            bp_pred_target    => bp_f2_target_q,
            recover_wait      => branch_recovery_pending,
            pc_f2             => pc_f2,
            f2_flush          => f2_flush,
            mem_wb_mem_op     => mem_wb_mem_op,
            mem_read_data     => mem_read_data,
            imm32_valid       => cu_imm32_valid,
            inject_hwint      => inject_hwint,
            is_swp            => cu_is_swp,
            if_id_instr       => if_id_instr,
            flush_if_id       => flush_if_id,
            is_int            => is_int,
            int_index         => int_index,
            pc_out            => pc_f1,
            mem_addr_out      => mem_addr_muxed,
            mem_read_out      => mem_read_en,
            mem_write_out     => mem_write_en,
            f2_invalid_out    => f2_invalid,
            f2_imm32_out      => f2_imm32,
            f2_inst_out       => f2_inst
        );

    pc_f2_inst : pc_f2_reg
        port map(
            clk        => clk,
            rst_eff    => rst_eff,
            en         => pc_f2_en,
            pc_in      => pc_f1,
            f2_flush_d => f2_flush_d,
            pc_f2      => pc_f2,
            f2_flush   => f2_flush
        );

    --------------------------------------------------------------------------
    -- Interrupt Unit (HWINT PENDING FF + INT-as-CALL Vector Lookup)
    --------------------------------------------------------------------------
    hwint_exist <= id_hwint or id_ex1_hwint or ex1_ex2_hwint or ex2_mem_hwint;

    int_inst : int_unit
        port map(
            clk           => clk,
            rst_eff       => rst_eff,
            hw_int        => intr,
            f2_inst       => f2_inst(5 downto 3),
            ifid_inst     => if_id_instr(5 downto 3),
            hwint_exist   => hwint_exist,
            ex2_mem_hwint => ex2_mem_hwint,
            f2_invalid    => f2_invalid,
            imm32_valid   => cu_imm32_valid,
            halted        => hlt_halted,
            inject_hwint  => inject_hwint,
            is_int        => is_int,
            int_index     => int_index
        );

    --------------------------------------------------------------------------
    -- IF/ID Pipeline Register
    --------------------------------------------------------------------------
    if_id_inst : if_id_reg
        port map(
            clk      => clk,
            rst_eff  => rst_eff,
            en       => if_id_en,
            instr_in => f2_inst,
            pc_in    => pc_f2,
            instr    => if_id_instr,
            pc       => if_id_pc
        );

    --------------------------------------------------------------------------
    -- Decode Stage, Control Unit, Register File, HLT FSM & Hazard Detection
    --------------------------------------------------------------------------
    cu_inst : control_unit
        port map(
            opcode       => id_opcode,
            func         => id_func,
            int_bit      => id_int_bit,
            f2_invalid   => f2_invalid,
            imm32_valid  => cu_imm32_valid,
            w8_imm32     => cu_w8_imm32,
            is_swp       => cu_is_swp,
            jump_or_call => cu_jump_or_call,
            is_hlt       => cu_is_hlt,
            read_a       => cu_read_a,
            read_b       => cu_read_b,
            alu_src      => cu_alu_src,
            in_op        => cu_in_op,
            out_op       => cu_out_op,
            movs         => cu_movs,
            flag_write   => cu_flag_write,
            carry_write  => cu_carry_write,
            setc         => cu_setc,
            cond_jump    => cu_cond_jump,
            mem_read     => cu_mem_read,
            mem_write    => cu_mem_write,
            memory_op    => cu_memory_op,
            stack_op     => cu_stack_op,
            ret_rti      => cu_ret_rti,
            call_op      => cu_call_op,
            int_op       => cu_int_op,
            reg_write    => cu_reg_write,
            mem_to_reg   => cu_mem_to_reg
        );

    decode_inst : decode_stage
        port map(
            if_id_instr      => if_id_instr,
            f2_invalid       => f2_invalid,
            stall_id         => stall_id,
            hlt_en           => hlt_en,
            cond_jump_taken  => branch_recovery_control,
            mem_wb_ret       => mem_wb_ret_rti,
            is_swp           => cu_is_swp,
            read_a           => cu_read_a,
            jump_or_call     => cu_jump_or_call,
            alu_src          => cu_alu_src,
            in_op            => cu_in_op,
            out_op           => cu_out_op,
            movs             => cu_movs,
            flag_write       => cu_flag_write,
            carry_write      => cu_carry_write,
            setc             => cu_setc,
            cond_jump        => cu_cond_jump,
            mem_read         => cu_mem_read,
            mem_write        => cu_mem_write,
            stack_op         => cu_stack_op,
            ret_rti          => cu_ret_rti,
            call_op          => cu_call_op,
            int_op           => cu_int_op,
            reg_write        => cu_reg_write,
            mem_to_reg       => cu_mem_to_reg,
            opcode           => id_opcode,
            a                => id_a,
            b                => id_b,
            d                => id_d,
            hdu_a            => hdu_if_id_a,
            hdu_read_a       => hdu_read_a,
            func             => id_func,
            int_bit          => id_int_bit,
            id_hwint         => id_hwint,
            uncond_jump_call => uncond_jump_call,
            if_id_en         => if_id_en,
            ex1_ctrl         => id_ex1_ctrl,
            ex2_ctrl         => id_ex2_ctrl,
            m_ctrl           => id_m_ctrl,
            wb_ctrl          => id_wb_ctrl
        );

    reg_file_inst : register_file
        port map(
            clk        => clk,
            rst        => rst_eff_n,
            reg_write  => wb_reg_write,
            read_addr1 => id_a,
            read_addr2 => id_b,
            write_addr => mem_wb_d,
            write_data => wb_write_data,
            read_data1 => rf_read_data1,
            read_data2 => rf_read_data2
        );

    hlt_inst : hlt_fsm
        port map(
            clk              => clk,
            rst_eff          => rst_eff,
            is_hlt           => cu_is_hlt,
            conditional_jump => branch_recovery_control,
            mem_wb_ret       => mem_wb_ret_rti,
            hlt_en           => hlt_en,
            hlt_pc_en        => hlt_pc_en,
            halted           => hlt_halted
        );

    hdu_inst : hazard_detection_unit
        port map(
            rst                => rst_eff_n,
            f2_invalid         => f2_invalid,
            w8_imm32           => cu_w8_imm32,
            is_swp             => cu_is_swp,
            cond_jump          => branch_recovery_control,
            uncond_jump_call   => uncond_jump_call,
            hlt_halted         => hlt_halted,
            mem_wb_ret         => mem_wb_ret_rti,
            cu_ret_rti         => cu_ret_rti,
            id_ex1_ret_rti     => id_ex1_ret_rti,
            ex1_ex2_ret_rti    => ex1_ex2_ret_rti,
            ex2_mem_ret_rti    => ex2_mem_ret_rti,
            if_id_a            => hdu_if_id_a,
            if_id_b            => id_b,
            read_a             => hdu_read_a,
            read_b             => cu_read_b,
            id_ex1_mem_to_reg  => id_ex1_wb(0),
            id_ex1_d           => id_ex1_d,
            ex1_ex2_mem_to_reg => ex1_ex2_wb(0),
            ex1_ex2_d          => ex1_ex2_d,
            ex2_mem_mem_to_reg => ex2_mem_wb(1),
            ex2_mem_d          => ex2_mem_d,
            stall_id           => stall_id,
            redirect_active    => redirect_active,
            refetch            => refetch,
            pc_f2_en           => pc_f2_en,
            f2_flush_d         => f2_flush_d,
            flush_if_id        => flush_if_id,
            flush_id_ex1       => flush_id_ex1,
            flush_ex1_ex2      => flush_ex1_ex2,
            flush_ex2_mem      => open,
            flush_mem_wb       => open
        );

    -- Decode RET/RTI from 3-bit M bundle ("101") for HDU & EX2
    id_ex1_ret_rti  <= '1' when id_ex1_m  = "101" else '0';
    ex1_ex2_ret_rti <= '1' when ex1_ex2_m = "101" else '0';

    --------------------------------------------------------------------------
    -- ID/EX1 Pipeline Register
    --------------------------------------------------------------------------
    id_ex1_inst : id_ex1_reg
        port map(
            clk          => clk,
            rst_eff      => rst_eff,
            flush        => flush_id_ex1,
            read_data1_i => rf_read_data1,
            read_data2_i => rf_read_data2,
            imm32_i      => f2_imm32,
            pc_i         => if_id_pc,
            a_i          => id_a,
            b_i          => id_b,
            d_i          => id_d,
            func_i       => id_func,
            hwint_i      => id_hwint,
            ex1_i        => id_ex1_ctrl,
            ex2_i        => id_ex2_ctrl,
            m_i          => id_m_ctrl,
            wb_i         => id_wb_ctrl,
            read_data1_o => id_ex1_read_data1,
            read_data2_o => id_ex1_read_data2,
            imm32_o      => id_ex1_imm32,
            pc_o         => id_ex1_pc,
            a_o          => id_ex1_a,
            b_o          => id_ex1_b,
            d_o          => id_ex1_d,
            func_o       => id_ex1_func,
            hwint_o      => id_ex1_hwint,
            ex1_o        => id_ex1_ex1,
            ex2_o        => id_ex1_ex2,
            m_o          => id_ex1_m,
            wb_o         => id_ex1_wb
        );

    --------------------------------------------------------------------------
    -- Execute-1 Stage & Forwarding Unit
    --------------------------------------------------------------------------
    fwd_inst : forwarding_unit
        port map(
            id_ex1_a           => id_ex1_a,
            id_ex1_b           => id_ex1_b,
            id_ex1_movs        => id_ex1_ex1(3),
            ex1_ex2_d          => ex1_ex2_d,
            ex1_ex2_reg_write  => ex1_ex2_wb(1),
            ex1_ex2_mem_to_reg => ex1_ex2_wb(0),
            ex2_mem_d          => ex2_mem_d,
            ex2_mem_reg_write  => ex2_mem_wb(2),
            ex2_mem_mem_to_reg => ex2_mem_wb(1),
            mem_wb_d           => mem_wb_d,
            mem_wb_reg_write   => wb_reg_write,
            fwd_a              => fwd_a,
            fwd_b              => fwd_b
        );

    ex1_inst : execute1_stage
        port map(
            clk                => clk,
            rst_eff            => rst_eff,
            rst_eff_n          => rst_eff_n,
            id_ex1_read_data1  => id_ex1_read_data1,
            id_ex1_read_data2  => id_ex1_read_data2,
            id_ex1_imm32       => id_ex1_imm32,
            id_ex1_func        => id_ex1_func,
            id_ex1_ex1         => id_ex1_ex1,
            fwd_a              => fwd_a,
            fwd_b              => fwd_b,
            ex1_ex2_calc_value => ex1_ex2_calc_value,
            ex2_mem_calc_value => ex2_mem_calc_value,
            wb_write_data      => wb_write_data,
            in_port            => in_port,
            rti_flags          => wb_rti_flags,
            mem_wb_rti         => wb_rti,
            cond_jump          => cond_jump_taken,
            ex1_ex2_jump_func  => ex1_ex2_func(2 downto 1),
            calc_value         => ex1_calc_value,
            fwd_a_addr         => ex1_fwd_a_addr,
            fwd_b_out          => ex1_fwd_b_val,
            imm_addr           => ex1_imm_addr,
            ccr_out            => ccr_val,
            out_port           => out_port
        );

    --------------------------------------------------------------------------
    -- EX1/EX2 Pipeline Register & Execute-2 Stage
    --------------------------------------------------------------------------
    ex1_ex2_inst : ex1_ex2_reg
        port map(
            clk          => clk,
            rst_eff      => rst_eff,
            flush        => flush_ex1_ex2,
            calc_value_i => ex1_calc_value,
            read_data1_i => ex1_fwd_a_addr,
            read_data2_i => ex1_fwd_b_val,
            imm_i        => ex1_imm_addr,
            pc_i         => id_ex1_pc,
            d_i          => id_ex1_d,
            func_i       => id_ex1_func,
            hwint_i      => id_ex1_hwint,
            ex2_i        => id_ex1_ex2,
            m_i          => id_ex1_m,
            wb_i         => id_ex1_wb,
            calc_value_o => ex1_ex2_calc_value,
            read_data1_o => ex1_ex2_read_data1,
            read_data2_o => ex1_ex2_read_data2,
            imm_o        => ex1_ex2_imm,
            pc_o         => ex1_ex2_pc,
            d_o          => ex1_ex2_d,
            func_o       => ex1_ex2_func,
            hwint_o      => ex1_ex2_hwint,
            ex2_o        => ex1_ex2_ex2,
            m_o          => ex1_ex2_m,
            wb_o         => ex1_ex2_wb
        );

    ex2_inst : execute2_stage
        port map(
            ex1_ex2_read_data1 => ex1_ex2_read_data1,
            ex1_ex2_imm        => ex1_ex2_imm,
            ex1_ex2_func       => ex1_ex2_func,
            ex1_ex2_cond_jump  => ex1_ex2_ex2,
            ex1_ex2_ret_rti    => ex1_ex2_ret_rti,
            ex1_ex2_wb         => ex1_ex2_wb,
            ccr                => ccr_val,
            cond_jump_taken    => cond_jump_taken,
            cond_target        => cond_target,
            calc_addr          => ex2_calc_addr,
            wb_out             => ex2_wb_out
        );

    --------------------------------------------------------------------------
    -- EX2/MEM Pipeline Register & Memory Stage
    --------------------------------------------------------------------------
    ex2_mem_inst : ex2_mem_reg
        port map(
            clk          => clk,
            rst_eff      => rst_eff,
            calc_value_i => ex1_ex2_calc_value,
            calc_addr_i  => ex2_calc_addr,
            read_data2_i => ex1_ex2_read_data2,
            pc_i         => ex1_ex2_pc,
            ccr_i        => ccr_val,
            d_i          => ex1_ex2_d,
            func0_i      => ex1_ex2_func(0),
            hwint_i      => ex1_ex2_hwint,
            m_i          => ex1_ex2_m,
            wb_i         => ex2_wb_out,
            calc_value_o => ex2_mem_calc_value,
            calc_addr_o  => ex2_mem_calc_addr,
            read_data2_o => ex2_mem_read_data2,
            pc_o         => ex2_mem_pc,
            ccr_o        => ex2_mem_ccr,
            d_o          => ex2_mem_d,
            func0_o      => ex2_mem_func0,
            hwint_o      => ex2_mem_hwint,
            m_o          => ex2_mem_m,
            wb_o         => ex2_mem_wb
        );

    mem_stage_inst : memory_stage
        port map(
            clk                => clk,
            rst_eff_n          => rst_eff_n,
            ex2_mem_calc_addr  => ex2_mem_calc_addr,
            ex2_mem_read_data2 => ex2_mem_read_data2,
            ex2_mem_pc         => ex2_mem_pc,
            ex2_mem_ccr        => ex2_mem_ccr,
            ex2_mem_func0      => ex2_mem_func0,
            ex2_mem_hwint      => ex2_mem_hwint,
            ex2_mem_m          => ex2_mem_m,
            mem_addr           => mem_stage_addr,
            store_data         => mem_store_data,
            sp_val             => sp_val,
            mem_read           => ex2_mem_mem_read,
            mem_write          => ex2_mem_mem_write,
            memory_op          => ex2_mem_memory_op,
            ret_rti            => ex2_mem_ret_rti
        );

    --------------------------------------------------------------------------
    -- MEM/WB Pipeline Register & Write-Back Stage
    --------------------------------------------------------------------------
    mem_wb_inst : mem_wb_reg
        port map(
            clk          => clk,
            rst_eff      => rst_eff,
            calc_value_i => ex2_mem_calc_value,
            d_i          => ex2_mem_d,
            wb_i         => ex2_mem_wb,
            mem_op_i     => ex2_mem_memory_op,
            ret_rti_i    => ex2_mem_ret_rti,
            calc_value_o => mem_wb_calc_value,
            d_o          => mem_wb_d,
            wb_o         => mem_wb_wb,
            mem_op_o     => mem_wb_mem_op,
            ret_rti_o    => mem_wb_ret_rti
        );

    wb_inst : writeback_stage
        port map(
            mem_wb_wb         => mem_wb_wb,
            mem_wb_calc_value => mem_wb_calc_value,
            mem_read_data     => mem_read_data,
            reg_write         => wb_reg_write,
            rti               => wb_rti,
            wb_write_data     => wb_write_data,
            rti_flags         => wb_rti_flags,
            ret_target_pc     => ret_target_pc
        );

end architecture structural;
