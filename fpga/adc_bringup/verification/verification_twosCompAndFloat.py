def convertToInt(mantissa_str):
    power_count = -1
    mantissa_int = 0
    for i in mantissa_str:
        mantissa_int += (int(i) * pow(2, power_count))
        power_count -= 1
    return (mantissa_int + 1)
 
if __name__ == "__main__":

    prev = 0.0
    f1 = open("C:\\Users\\bucht\\OneDrive - Worcester Polytechnic Institute (wpi.edu)\\Projects\\FPGA PCB\\Spartan7 (xc7s25)(artix)\\Vivado\\twosCompAndFloat.txt")
    for i in range (0, 1000, 2):
        twosComp = f1.readline()
        unsigned = int(twosComp, 2)

        ieee_32 = f1.readline()



        sign_bit = int(ieee_32[0])
        exponent_bias = int(ieee_32[1 : 9], 2)
        exponent_unbias = exponent_bias - 127
        mantissa_str = ieee_32[10 : 31]
        mantissa_int = convertToInt(mantissa_str)

        real_no = pow(-1, sign_bit) * mantissa_int * pow(2, exponent_unbias)
                 
        #print("The number {} is {}. Difference: \t{}".format(ieee_32[0:31], real_no, abs(real_no - prev)))
        print("Code {} is calculated to be {} volts. \tShould be {}".format(num, real_no, (float(num)-512)/512))
        prev = real_no

