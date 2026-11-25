#https://www.w3schools.com/python/ref_string_format.asp


from PIL import Image

im = Image.open("C:/Users/bucht_py63voz/OneDrive - Worcester Polytechnic Institute (wpi.edu)/Projects/FPGA PCB/Spartan7 (xc7s25)(turned artix)/Vivado_verilog/python/board.png")
file = open("C:/Users/bucht_py63voz/OneDrive - Worcester Polytechnic Institute (wpi.edu)/Projects/FPGA PCB/Spartan7 (xc7s25)(turned artix)/Vivado_verilog/python/Outverilog.txt", "w")
pix = im.load()
#print(im.size)
#print(pix[0,0])
for y in range(256):
	for x in range(256):
		outBit = y<<8 | x;
		#file.write("16'd{}: out_color = 24'd{};\n".format(outBit, pix[x,y][0] << 16 | pix[x,y][1] << 8 | pix[x,y][2]))
		file.write("16'd{0:d}: out_color = 24'h{1:X}{2:X}{3:X};\n".format(outBit, pix[x,y][0], pix[x,y][1], pix[x,y][2]))

print("Finished")
file.close()