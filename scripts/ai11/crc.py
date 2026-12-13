import struct,sys
M=0xffffffff
def crc(d,seed):
    t=[seed]*6
    t1=t2=t3=t4=t5=t6=seed
    for (v,) in struct.iter_unpack('>I',d[0x1000:0x101000]):
        r=((v<<(v&31))|(v>>(32-(v&31))))&M if v&31 else v
        s=(t6+v)&M
        if s<t6: t4=(t4+1)&M
        t6=s; t3^=v; t5=(t5+r)&M
        t2^= r if t2>v else t6^v
        t1=(t1+(t5^v))&M
    return ((t6^t4)+t3)&M, ((t5^t2)+t1)&M
d=bytearray(open(sys.argv[1],'rb').read())
seed=0xA3886759  # CIC-6103
a,b=crc(d,seed)
if len(sys.argv)>2:
    d[0x10:0x18]=struct.pack('>II',a,b); open(sys.argv[2],'wb').write(d)
print(hex(a),hex(b),'header was',d[0x10:0x18].hex())
