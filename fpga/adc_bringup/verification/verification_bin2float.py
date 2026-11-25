# Python program to convert
# IEEE 754 floating point representation
# into real value
#https://www.geeksforgeeks.org/program-for-conversion-of-32-bits-single-precision-ieee-754-floating-point-representation/
 
# Function to convert Binary
# of Mantissa to float value.
def convertToInt(mantissa_str):
 
    # variable to make a count
    # of negative power of 2.
    power_count = -1
 
    # variable to store
    # float value of mantissa.
    mantissa_int = 0
 
    # Iterations through binary
    # Number. Standard form of
    # Mantissa is 1.M so we have
    # 0.M therefore we are taking
    # negative powers on 2 for
    # conversion.
    for i in mantissa_str:
 
        # Adding converted value of
        # Binary bits in every
        # iteration to float mantissa.
        mantissa_int += (int(i) * pow(2, power_count))
 
        # count will decrease by 1
        # as we move toward right.
        power_count -= 1
         
    # returning mantissa in 1.M form.
    return (mantissa_int + 1)
 
if __name__ == "__main__":
    # Floating Point Representation
    # to be converted into real
    # value.
    #ieee_32 = '1|10000000|00100000000000000000000'

    prev = 0.0
    with open("C:\\Users\\bucht\\OneDrive - Worcester Polytechnic Institute (wpi.edu)\\Projects\\FPGA PCB\\Spartan7 (xc7s25)(artix)\\Vivado\\testvector.txt") as testvector:
        for line in testvector:
            ieee_32 = line
 
            # First bit will be sign bit.
            sign_bit = int(ieee_32[0])
            exponent_bias = int(ieee_32[1 : 9], 2)
            exponent_unbias = exponent_bias - 127
            mantissa_str = ieee_32[10 : 31]
            mantissa_int = convertToInt(mantissa_str)
         
            real_no = pow(-1, sign_bit) * mantissa_int * pow(2, exponent_unbias)
         
            # Printing the obtained
            # Real value of floating
            # Point Representation.
            print("The number {} is {}. Difference: \t{}".format(line[0:31], real_no, abs(real_no - prev)))
            prev = real_no
            #print("The number ", line," is:",real_no)



    '''        
    ieee_32 = '00111111011111111000000000000000'
 
    # First bit will be sign bit.
    sign_bit = int(ieee_32[0])
    exponent_bias = int(ieee_32[1 : 9], 2)
    exponent_unbias = exponent_bias - 127
    mantissa_str = ieee_32[10 : ]
    mantissa_int = convertToInt(mantissa_str)
 
    real_no = pow(-1, sign_bit) * mantissa_int * pow(2, exponent_unbias)
 
    # Printing the obtained
    # Real value of floating
    # Point Representation.
    print("The float value of the given IEEE-754 representation is :",real_no)'''