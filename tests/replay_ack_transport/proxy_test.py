from pathlib import Path
import importlib.util,json,struct,sys
spec=importlib.util.spec_from_file_location('ack_link',Path(__file__).with_name('proxy.py'));p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)
context=dict.fromkeys(['inputs','action','request','snapshot_ack','epoch','content'],1)
def packet(kind,version=1,epoch=1,tick=10,body=bytes(32)):
 header=struct.pack('<4sHHQQQQI',b'RPLY',version,kind,epoch,tick,1,1,len(body))
 width=max(1,(tick.bit_length()+7)//8)
 encoded=bytes([0xd0+width-1,kind])+tick.to_bytes(width,'little')+struct.pack('<Q',p.digest(body,p.digest(header)))+body
 return struct.pack('>BBHH',0x86,0,1,len(encoded))+encoded
def selected(data):return p.ack_only(p.envelopes(b'\x80\0\0\0'+data,context))
assert selected(packet(11))
assert selected(packet(4)+packet(11,tick=72000)+packet(15))
assert selected(packet(11,body=packet(5)))
assert not selected(packet(4,body=packet(11)))
assert not selected(packet(11)+packet(5)[:-1])
assert not selected(packet(11)+bytes([8,0,0,0]))
for kind in (1,2,3,5,6,7,8,9,10,12,13,14,16,17,18,19,20,21):assert not selected(packet(11)+packet(kind)),kind
assert not selected(packet(4)) and not selected(packet(11,version=2)) and not selected(packet(11,epoch=0))
bad=bytearray(packet(11));bad[-1]^=1;assert not selected(bad)
assert not selected(packet(11)[:-1])
for path in sys.argv[1:]:
 dropped=json.loads((Path(path)/'proxy/dropped.json').read_text());assert p.ack_only(dropped['envelopes'])
print('REPLAY_ACK_PROXY_TEST_OK')
