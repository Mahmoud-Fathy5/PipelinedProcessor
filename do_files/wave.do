onerror {resume}
quietly WaveActivateNextPane {} 0

# Top-level Ports & System State (/processor_tb/dut -> src/processor.vhd)
add wave -divider "System & I/O"
add wave -label CLK /processor_tb/clk
add wave -label Reset /processor_tb/rst
add wave -label RST_eff /processor_tb/dut/rst_eff
add wave -label Interrupt /processor_tb/intr
add wave -label HALTED /processor_tb/dut/hlt_halted
add wave -label IN_PORT -radix hex /processor_tb/in_port
add wave -label OUT_PORT -radix hex /processor_tb/out_port

# Architectural Registers
add wave -divider "Architectural State"
add wave -label PC -radix hex /processor_tb/dut/pc_f1
add wave -label SP -radix hex /processor_tb/dut/sp_val
add wave -label R0 -radix hex /processor_tb/dut/reg_file_inst/regs(0)
add wave -label R1 -radix hex /processor_tb/dut/reg_file_inst/regs(1)
add wave -label R2 -radix hex /processor_tb/dut/reg_file_inst/regs(2)
add wave -label R3 -radix hex /processor_tb/dut/reg_file_inst/regs(3)
add wave -label R4 -radix hex /processor_tb/dut/reg_file_inst/regs(4)
add wave -label R5 -radix hex /processor_tb/dut/reg_file_inst/regs(5)
add wave -label R6 -radix hex /processor_tb/dut/reg_file_inst/regs(6)
add wave -label R7 -radix hex /processor_tb/dut/reg_file_inst/regs(7)
add wave -label Z /processor_tb/dut/ccr_val(0)
add wave -label N /processor_tb/dut/ccr_val(1)
add wave -label C /processor_tb/dut/ccr_val(2)

# Pipeline Stages & Memory Bus
add wave -divider "Pipeline Stages"
add wave -label PC_F2 -radix hex /processor_tb/dut/pc_f2
add wave -label IF_ID_PC -radix hex /processor_tb/dut/if_id_pc
add wave -label IF_ID_Instr -radix hex /processor_tb/dut/if_id_instr
add wave -label ID_EX1_PC -radix hex /processor_tb/dut/id_ex1_pc
add wave -label EX1_EX2_PC -radix hex /processor_tb/dut/ex1_ex2_pc
add wave -label EX2_MEM_CalcAddr -radix hex /processor_tb/dut/ex2_mem_calc_addr
add wave -label MemAddr -radix hex /processor_tb/dut/mem_addr_muxed
add wave -label MemRead /processor_tb/dut/mem_read_en
add wave -label MemWrite /processor_tb/dut/mem_write_en
add wave -label MemWriteData -radix hex /processor_tb/dut/mem_store_data
add wave -label MemReadData -radix hex /processor_tb/dut/mem_read_data

# Hazards, Forwarding, Branches & Interrupts
add wave -divider "Hazards & Control"
add wave -label FwdA /processor_tb/dut/fwd_a
add wave -label FwdB /processor_tb/dut/fwd_b
add wave -label Stall_ID /processor_tb/dut/stall_id
add wave -label F2_Invalid /processor_tb/dut/f2_invalid
add wave -label Redirect /processor_tb/dut/redirect_active
add wave -label UncondJumpCall /processor_tb/dut/uncond_jump_call
add wave -label CondJumpTaken /processor_tb/dut/cond_jump_taken
add wave -label MEM_WB_RET_RTI /processor_tb/dut/mem_wb_ret_rti
add wave -label Flush_IF_ID /processor_tb/dut/flush_if_id
add wave -label Flush_ID_EX1 /processor_tb/dut/flush_id_ex1
add wave -label Flush_EX1_EX2 /processor_tb/dut/flush_ex1_ex2
add wave -label HWINT_Pending /processor_tb/dut/int_inst/pending_q
add wave -label Inject_HWINT /processor_tb/dut/inject_hwint
add wave -label IS_INT /processor_tb/dut/is_int

TreeUpdate [SetDefaultTree]
configure wave -namecolwidth 190
configure wave -valuecolwidth 110
configure wave -justifyvalue left
configure wave -signalnamewidth 0
configure wave -snapdistance 10
configure wave -datasetprefix 0
configure wave -rowmargin 4
configure wave -childrowmargin 2
run -all
