"""Drop one armed application ACK datagram; keep ENet retransmission real."""
from pathlib import Path
import argparse,asyncio,hashlib,json,struct,sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'replay_network_faults'))
import proxy as link

ACK_KIND=11
INPUT_KINDS={4,15} # Inputs and Inputs_Compact in gameplay protocol 8.

def digest(data,seed=0xcbf29ce484222325):
 for byte in data:seed=((seed^byte)*0x100000001b3)&0xffffffffffffffff
 return seed

# Only select whole, uncompressed ENet commands. Unknown commands, fragments
# and incomplete application messages disqualify the entire datagram. Never
# scan inside a copy bundle or treat payload bytes as another header.
def envelopes(data, context):
 if len(data)<2 or data[0]&0x40:return []
 at=4 if data[0]&0x80 else 2
 result=[]
 while at<len(data):
  if at+4>len(data):return []
  cmd=data[at]&15
  if cmd in (1,5): # protocol acknowledgement or ping
   at+=8 if cmd==1 else 4
   continue
  if cmd not in (6,7,9):return []
  at+=6 if cmd==6 else 8
  if at>len(data):return []
  size=int.from_bytes(data[at-2:at],'big')
  record=data[at:at+size]
  at+=size
  if len(record)!=size or size<11 or record[0]&0xf8!=0xd0:return []
  width=(record[0]&7)+1
  kind=record[1]
  name={4:'inputs',15:'inputs',5:'action',9:'request',11:'snapshot_ack'}.get(kind)
  if not name or size<10+width or (width>1 and record[1+width]==0):return []
  tick=int.from_bytes(record[2:2+width],'little')
  body=record[10+width:]
  fp=int(context[name])&0xffffffffffffffff
  header=struct.pack('<4sHHQQQQI',b'RPLY',1,kind,int(context['epoch']),tick,fp,int(context['content']),len(body))
  if digest(body,digest(header))!=int.from_bytes(record[2+width:10+width],'little'):return []
  result.append({'kind':kind,'bytes':len(body),'tick':tick})
 return result if at==len(data) else []

def armed_envelopes(data,path):
 try:return envelopes(data,json.loads(path.read_text()))
 except (OSError,ValueError,KeyError):return []

def ack_only(values):
 kinds={v['kind'] for v in values}
 return ACK_KIND in kinds and kinds<=INPUT_KINDS|{ACK_KIND}

original=link.Direction
class Targeted(original):
 def receive(self,data):
  if self.name=='up' and not dropped.exists() and armed.exists():
   values=armed_envelopes(data,armed);kinds={v['kind'] for v in values}
   # No action, heartbeat, feature negotiation or other application reliable
   # message may ride in the dropped datagram. Neutral input copies may drop.
   if ack_only(values):
    self.stats['received_packets']+=1;self.stats['received_bytes']+=len(data);self.stats['loss_dropped_packets']+=1
    h=hashlib.sha256(data).hexdigest();self.event('drop',id=self.stats['received_packets'],copy=0,bytes=len(data),reason='targeted_ack',sha256=h)
    dropped.write_text(json.dumps({'sha256':h,'bytes':len(data),'envelopes':values,'scope':'Exactly one raw datagram containing Snapshot_Ack and no other application reliable envelope.'},indent=2)+'\n')
    return
  super().receive(data)

if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--listen',type=int,required=True);p.add_argument('--host',type=int,required=True);p.add_argument('--config',required=True);p.add_argument('--out',required=True);p.add_argument('--seed',type=int,default=1337)
 a=p.parse_args();dropped=Path(a.out)/'dropped.json';armed=Path(a.out).parent/'armed.json'
 link.Direction=Targeted;asyncio.run(link.main(a))
