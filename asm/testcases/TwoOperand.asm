# all numbers in hex format
# we always start by reset signal
# this is a commented line
# you should ignore empty lines

.ORG 0  #this is the reset address
200

.ORG 200
IN R1       #add 6 in R1
IN R2       #add 20 in R2
LDM R3, FFFC
LDM R4, F322
IADD R5,R3,2  #R5 = FFFE,
ADD  R4,R1,R4    #R4= F328 , 
SUB  R6,R5,R4    #R6= 0CD6 , (R6 = R5 - R4)
AND  R6,R7,R6    #R6= 00000000 , Z=1 (R7 = 0 after reset)
SWAP R6,R1    #R1=00000000, R6=6,
MOV  R3, R1    #R3=00000000,
ADD  R2,R5,R2    #R2= 0001001E, Z=0

CMP  R4,R5       #F328 - FFFE: Z=0, N=1, no register changes
CMP  R4,R4       #equal: Z=1, N=0, no register changes
SHL  R6,4        #R6= 60, Z=0, N=0, C=0
SHR  R6,5        #R6= 3, Z=0, N=0
SHL  R2,0F       #R2= 800F0000, Z=0, N=1, C=0 (shift by 15)
SHL  R2,1        #R2= 001E0000, Z=0, N=0, C=1
OUT  R2          #OUT.PORT = 001E0000
HLT
