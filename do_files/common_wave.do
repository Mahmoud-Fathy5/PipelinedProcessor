onerror {resume}
if {![batch_mode]} {
    quietly WaveActivateNextPane {} 0
}

add wave -divider "System & I/O"
add wave -label CLK       /processor/clk
add wave -label Reset     /processor/rst
add wave -label RST_eff   /processor/rst_eff
add wave -label Interrupt /processor/intr
add wave -label IN_PORT   -radix hex /processor/in_port
add wave -label OUT_PORT  -radix hex /processor/out_port

add wave -divider "Registers & Flags"
add wave -label PC -radix hex /processor/pc_f1
add wave -label SP -radix hex /processor/sp_val
add wave -label R0 -radix hex /processor/reg_file_inst/regs(0)
add wave -label R1 -radix hex /processor/reg_file_inst/regs(1)
add wave -label R2 -radix hex /processor/reg_file_inst/regs(2)
add wave -label R3 -radix hex /processor/reg_file_inst/regs(3)
add wave -label R4 -radix hex /processor/reg_file_inst/regs(4)
add wave -label R5 -radix hex /processor/reg_file_inst/regs(5)
add wave -label R6 -radix hex /processor/reg_file_inst/regs(6)
add wave -label R7 -radix hex /processor/reg_file_inst/regs(7)
add wave -label Z /processor/ccr_val(0)
add wave -label N /processor/ccr_val(1)
add wave -label C /processor/ccr_val(2)

