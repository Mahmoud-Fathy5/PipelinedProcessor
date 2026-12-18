# Branch.asm
catch {quit -sim}
vsim -voptargs=+acc -gINIT_FILE=mem/Branch.mem work.processor
do do_files/common_wave.do

# Clock (20 ns), interrupt, and active-low reset
force -freeze /processor/clk 0 0ns, 1 10ns -repeat 20ns
force -freeze /processor/intr 0
force -freeze /processor/in_port 16#00000000
force -freeze /processor/rst 0
run 40ns
force -freeze /processor/rst 1

# IN.PORT inputs timed to each IN instruction
run 100ns
force -freeze /processor/in_port 16#00000030
run 20ns
force -freeze /processor/in_port 16#00000050
run 20ns
force -freeze /processor/in_port 16#00000100
run 20ns
force -freeze /processor/in_port 16#00000300
run 20ns
force -freeze /processor/in_port 16#0000FFFF
run 20ns
force -freeze /processor/in_port 16#0000FFFF
run 580ns
force -freeze /processor/in_port 16#00000400

# Run until HLT drains
run 800ns

