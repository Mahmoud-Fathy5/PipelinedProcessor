# all numbers in hex format
# we always start by reset signal
# this is a commented line
# you should ignore empty lines

.ORG 0  #this is the reset address
200

.ORG 200
NOT R1     #R1 = FFFFFFFF, Z=0, N=1
NOP            #No change
INC R1     #R1 = 00000000, Z=1, N=0, C=1
IN R1	       #R1= 000E, add E on the in port
IN R2          #R2= 0010, add 10 on the in port
NOT R2     #R2= FFFFFFEF, Z=0, N=1
INC R1     #R1= 000F, Z=0, N=0, C=0
SETC       #C=1, Z and N no change
LDM R3, 0005
SUB R2, R2, R3    #R2= FFFFFFEA, N=1, (R2 - R3)
OUT R1        #OUT.PORT = 0000000F
OUT R2        #OUT.PORT = FFFFFFEA
HLT
