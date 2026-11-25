import csv
from tkinter import filedialog as fd

#USER PARAMETERS

#see Appendix A of UG475: packaging and pinout user guide
#FT and FTG packages have 0.4mm pad!! NOT the typical 0.53mm
pitch = 1.0 #mm
padDia = 0.4 #mm
solderMaskOpening = 0.5 #mm

nRows = 16
nCols = 16

#pitch = input("Enter BGA Pitch (mm): ")
#padSize = input("Enter Pad Size (mm): ")


pathToFile = fd.askopenfilename()
#pathToFile = "C:\\Users\\bucht\\OneDrive - Worcester Polytechnic Institute (wpi.edu)\\Projects\\FPGA PCB\\a7all\\xc7a50tftg256pkg.csv"

packageData = list(csv.reader(open(pathToFile)))
indOfFamily = pathToFile.find('xc7')
partName = pathToFile[-(len(pathToFile) - indOfFamily) : -7]
partName = partName.upper()
print (partName)

#    row[...]  0      1           2        3         4               5               6        7
#file format: Pin, Pin Name, Memory Bank, Bank, VCCAUX Group, Super Logic Region, IO Type, No-Conn
#only really care about: pin, pin name, Bank, IO type
#create the following outputs: config block, block for each bank, power, gnd

#If any of the pins are used for configuration, this returns true.
#see table 2-2 of user guide 470
#I am ONLY DOING JTAG, Slave Serial, Master Serial, Master SPI
#NOT SUPPORTING master SelectMAP, Slave SelectMAP, Master BPI
def pinIsConfig(rowOfCSV):
	retVal = "CONFIG" in rowOfCSV[6]
	#retVal |= "0" == rowOfCSV[1][-1]
	#the following pins are in bank 14
	retVal |= "PUDC_B" in rowOfCSV[1]
	retVal |= "CCLK" in rowOfCSV[1] #cclk or emcclk
	retVal |= "CSI_B" in rowOfCSV[1]
	retVal |= "DOUT_CSO_B" in rowOfCSV[1]
	retVal |= "RDWR_B" in rowOfCSV[1]
	retVal |= "FCS_B" in rowOfCSV[1]
	retVal |= "D00_MOSI" in rowOfCSV[1]
	retVal |= "D01_DIN" in rowOfCSV[1]
	retVal |= "D02" in rowOfCSV[1]
	retVal |= "D03" in rowOfCSV[1]
	retVal |= "RS" in rowOfCSV[1]

	retVal &= "VCC" not in rowOfCSV[1]
	retVal &= "GND" not in rowOfCSV[1]

	retVal |= "BAT" in rowOfCSV[1] or "ADC" in rowOfCSV[1]
	return retVal;


def findLongestPinName(listOfPins):
	longest = 0
	for row in listOfPins:
		if len(row[1]) > longest:
			longest = len(row[1])
	return longest

#each entry in the following lists is a list
#not all parts may have bank 35
config = []
bank14 = []
bank15 = []
bank34 = []
bank35 = []
pwr    = []
gnd    = []

#for row in packageData:
#	print('{}, {}'.format(row, pinIsConfig(row)))

#remove first three and last two items from packageData (headers)
packageData.pop(len(packageData) - 1)
packageData.pop(len(packageData) - 1)
packageData.pop(0)
packageData.pop(0)
packageData.pop(0)

#sort the csv into banks
#each bank does NOT have repeating pins after this loop
for row in packageData:
	if(pinIsConfig(row)):
		config.append(row)
	elif("VCC" in row[1]):
		pwr.append(row)
	elif(row[3] == "35"):
		bank35.append(row)
	elif(row[3] == "34"):
		bank34.append(row)
	elif(row[3] == "15"):
		bank15.append(row)
	elif(row[3] == "14"):
		bank14.append(row)
	elif ("GND" in row[1]): 
		gnd.append(row)
	#else: packageData.remove(row)




######################################################################################################
####    Banks are now filled, create the script     ##################################################
######################################################################################################

#    row[...]  0      1           2        3         4               5               6        7
#file format: Pin, Pin Name, Memory Bank, Bank, VCCAUX Group, Super Logic Region, IO Type, No-Conn

file = open('C:\\Users\\bucht\\OneDrive - Worcester Polytechnic Institute (wpi.edu)\\Projects\\FPGA PCB\\EagleSymbolCreation\\{}.scr'.format(partName),'w')
totalPins = 0
i = 0

#does not apply to power or gnd banks
def createBankSymbol(bankList, suffix):
	global file
	global totalPins
	i = 0
	longestLen = findLongestPinName(bankList)

	numOfPinsInBank = len(bankList)
	file.write('\n\nEdit \'{}_{}.sym\'\n'.format(partName, suffix))
	file.write('Grid mil;\n')
	file.write('Layer 94;\n')
	for row in bankList:
		whiteSpaces = ' '
		for j in range(longestLen - len(row[1])):
			whiteSpaces = whiteSpaces + ' '

		if('VCC' in row[1] or 'GND' in row[1]): 
			file.write('Pin \'{}\'{}PWR None short R0 Both 0 (0 {})\n'.format(row[1], whiteSpaces, (100*i)))
		else: 
			file.write('Pin \'{}\'{}I/O None short R0 Both 0 (0 {})\n'.format(row[1], whiteSpaces, (100*i)))
		i = i + 1

	file.write('Layer 95;\nchange size 82;\nchange ratio 6;\ntext \'>Name\' SR0 (500 {});\n'.format(100*(i+1) + 50))
	file.write('Layer 96;\nchange size 82;\nchange ratio 6;\ntext \'>Value\' SR0 (500 {});\n'.format(100*(i+2) + 50))
	#put a box around it
	file.write('Layer 94;\n')
	file.write('wire 12 (100 -100) (100 {});\n'.format(100*(i+1)))
	file.write('wire 12 (1600 -100) (1600 {});\n'.format(100*(i+1)))
	file.write('wire 12 (100 -100) (1600 -100);\n'.format(100*(i+1)))
	file.write('wire 12 (100 {}) (1600 {});\n'.format(100*(i+1), 100*(i+1)))

	totalPins += i


#create configuration symbol 
createBankSymbol(config, 'conf')
if len(bank14) > 0: createBankSymbol(bank14, '14')
if len(bank15) > 0: createBankSymbol(bank15, '15')
if len(bank34) > 0: createBankSymbol(bank34, '34')
if len(bank35) > 0: createBankSymbol(bank35, '35')

################### now do gnd bank
i = 0
numOfPinsInBank = len(gnd)
file.write('\n\nEdit \'{}_gnd.sym\'\n'.format(partName))
file.write('Grid mil;\n')
file.write('Layer 94;\n')
for row in gnd:
	file.write('Pin \'GND@{}\' PWR none short R0 Both 0 (0 {})\n'.format(i, 100*i))
	i = i + 1
file.write('Layer 95;\nchange size 82;\nchange ratio 6;\ntext \'>Name\' SR0 (200 {});\n'.format(100*i))
file.write('Layer 96;\nchange size 82;\nchange ratio 6;\ntext \'>Value\' SR0 (200 {});\n'.format(100*(i+1)))
file.write('Layer 94;\n')
file.write('wire 12 (100 -100) (100 {});\n'.format(100*(i+1)))
file.write('wire 12 (1000 -100) (1000 {});\n'.format(100*(i+1)))
file.write('wire 12 (100 -100) (1000 -100);\n'.format(100*(i+1)))
file.write('wire 12 (100 {}) (1000 {});\n'.format(100*(i+1), 100*(i+1)))
totalPins += i

########################### power bank
i = 0
file.write('\n\nEdit \'{}_pwr.sym\'\n'.format(partName))
file.write('Grid mil;\n')
file.write('Layer 94;\n')
for row in pwr:
	file.write('Pin \'{}@{}\' PWR none short R0 Both 0 (0 {})\n'.format(row[1], i, 100*i))
	i = i + 1
file.write('Layer 95;\nchange size 82;\nchange ratio 6;\ntext \'>Name\' SR0 (200 {});\n'.format(100*i))
file.write('Layer 96;\nchange size 82;\nchange ratio 6;\ntext \'>Value\' SR0 (200 {});\n'.format(100*(i+1)))
file.write('Layer 94;\n')
file.write('wire 12 (100 -100) (100 {});\n'.format(100*(i+1)))
file.write('wire 12 (1000 -100) (1000 {});\n'.format(100*(i+1)))
file.write('wire 12 (100 -100) (1000 -100);\n'.format(100*(i+1)))
file.write('wire 12 (100 {}) (1000 {});\n'.format(100*(i+1), 100*(i+1)))
totalPins += i
###################################

print('This number should equal the number of package pins: {}'.format(totalPins))



##########################################################################################
#now create the SMD part
##########################################################################################

xilinxRowLettering = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'J', 'K',
					  'L', 'M', 'N', 'P', 'R', 'T', 'U', 'V', 'W', 'Y',
					  'AA','AB','AC','AD','AE','AF','AG','AH','AJ','AK']


				  
file.write('\n\nEdit \'{}.pac\';\n'.format(partName))
file.write('Grid MM;\nLayer 1;\n')

'''for row in packageData:
	colWidth = len(row[0])
	bro = ''
	for x in range(4-colWidth):
		row[0] = row[0] + ' '
'''
#packageData.sort(key=lambda bruh: (bruh[0]), reverse=False)

#top view:
#   1 2 3
# A . . .
# B . . .
# C . . .

solderMaskRad = solderMaskOpening / 2
for row in packageData:
	#coordinates start at (0 0) and go to (width, length)
	currentCol = int(row[0][1:]) #1 indexed
	currentRow = xilinxRowLettering.index(row[0][0:1]) + 1 #change to 1 indexed
	#print ('{} {}    {}   {}'.format(currentRow, currentCol, row[0], xilinxRowLettering[currentRow-1]))
	file.write('SMD \'{}\' {} {} -100 R0 NOSTOP ({} -{});\n'.format(row[0], padDia, padDia, pitch*currentCol, pitch*currentRow))


file.write('Layer 29;\n') #tStop
#circle 0 (1 -1) (1 -0.75)
for row in packageData:
	currentCol = int(row[0][1:]) #1 indexed
	currentRow = xilinxRowLettering.index(row[0][0:1]) + 1 #change to 1 indexed
	file.write('Circle 0 ({} -{}) ({} -{});\n'.format(pitch*currentCol, pitch*currentRow, pitch*currentCol, (pitch*currentRow + solderMaskRad)))


############################################################################################
## create the device
############################################################################################
file.write('\nEdit \'{}.dev\';\n'.format(partName))
file.write('Grid mil;')
file.write('Prefix \'IC\';\n')
file.write('Description \'FPGA\'\n')
file.write('Value Off;\n')
'''file.write('Add {}_pwr \'P\'  Next 0 (0 0);\n'.format(partName))
file.write('Add {}_gnd \'G\'  Next 0 (1500 0);\n'.format(partName))
file.write('Add {}_conf \'C\' Next 0 (3000 0);\n'.format(partName))
file.write('Add {}_14 \'B14\' Next 0 (4500 0);\n'.format(partName))
file.write('Add {}_15 \'B15\' Next 0 (6000 0);\n'.format(partName))
if len(bank34) > 0: file.write('Add {}_34 \'B34\' Next 0 (7500 0);\n'.format(partName))
if len(bank35) > 0: file.write('Add {}_35 \'B35\' Next 0 (9000 0);\n'.format(partName))'''
file.write('Add {}_pwr \'A\'  Next 0 (0 0);\n'.format(partName))
file.write('Add {}_gnd \'B\'  Next 0 (1800 0);\n'.format(partName))
file.write('Add {}_conf \'C\' Next 0 (3600 0);\n'.format(partName))
file.write('Add {}_14 \'D\' Next 0 (4800 0);\n'.format(partName))
file.write('Add {}_15 \'E\' Next 0 (6600 0);\n'.format(partName))
if len(bank34) > 0: file.write('Add {}_34 \'F\' Next 0 (8400 0);\n'.format(partName))
if len(bank35) > 0: file.write('Add {}_35 \'G\' Next 0 (10200 0);\n'.format(partName))

file.write('Package {};\n'.format(partName))
allBanks = [config, bank14, bank15, bank34, bank35]
#need to do power and ground separate

#start at configuration bank
bankNum = 0
for bank in allBanks:
	for row in bank:
		file.write('Connect \'{}.{}\' \'{}\';\n'.format(chr(ord('C') + bankNum), row[1], row[0]))
	bankNum = bankNum + 1

num = 0
for row in pwr:
	file.write('Connect \'A.{}@{}\' \'{}\';\n'.format(row[1], num, row[0]))
	num = num + 1

num = 0
for row in gnd:
	file.write('Connect \'B.{}@{}\' \'{}\';\n'.format(row[1], num, row[0]))
	num = num + 1

file.close()





