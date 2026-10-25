import re,sys
d=bytearray([0xff]*8192)
for m in re.finditer(r"13'h([0-9a-fA-F]+):\s*q\s*<?=\s*8'h([0-9a-fA-F]+)",open(sys.argv[1]).read()):
    d[int(m.group(1),16)]=int(m.group(2),16)
open(sys.argv[2],'wb').write(d)
n=len(re.findall(r"13'h([0-9a-fA-F]+):\s*q\s*<?=",open(sys.argv[1]).read()))
print(sys.argv[1].split('/')[-1],n)
