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






run -all
