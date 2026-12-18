# Counted loop: JN is taken eleven times, then falls through.
# The same instruction address quickly trains the dynamic predictor.
.org 0
    .word start

.org 0x020
start:
    LDM R1, 0
    LDM R2, 12
loop:
    INC R1
    SUB R3, R1, R2
    JN loop
    OUT R1
    HLT
