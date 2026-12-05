from pathlib import Path
import hashlib,json,re,shutil,subprocess,sys
root=Path(__file__).resolve().parents[2];out=Path(sys.argv[1]).resolve();out.mkdir(parents=True,exist_ok=True)
subprocess.run([sys.executable,str(root/'tests/replay_cave_feedback/prepare.py'),str(out)],check=True)
project=out/'project';shutil.copy2(root/'tests/replay_cave_moderation/probe.odin',project/'scripts/moderation_probe.odin')
p=project/'scripts/cave.odin';s=p.read_text()
def patch(pattern,replacement,label):
 global s
 s,count=re.subn(pattern,replacement,s,flags=re.M)
 if count!=1:raise RuntimeError(f'{label}: expected one source anchor, found {count}')
patch(r'^([ \t]*)options\.session\.replication\.accept_checkpoints\s*=\s*member\s*<=\s*2\s*$',r'\1options.automatic_successor = true\n\1options.session.replication.accept_checkpoints = true','all nominee receivers')
p.write_text(s)

shutil.copytree(root/'tests/replay_migration',out/'coordinator',ignore=shutil.ignore_patterns('.godot','bin','out','addons','*.gen.odin','*.uid','__pycache__'))
p=out/'coordinator/scripts/coordinator.odin';s=p.read_text()
patch(r'^([ \t]*)can_host\s*=\s*i\s*<\s*2\s*,',r'\1can_host = true,','all nominee host permissions')
patch(r'^([ \t]*)trusted_authority\s*=\s*i\s*<\s*2\s*,',r'\1trusted_authority = true,','all nominee authority permissions')
assert s.count('import transport "godot:replay/transport"')==1
s=s.replace('import transport "godot:replay/transport"','import transport "godot:replay/transport"\nimport schema "godot:replay/schema"')
patch(r'if\s+authority\.service_pump\(&self\.service\)\s*!=\s*\.None','''if gd.env_int("MODERATION_IGNORE",0)==1 {
 buffer:[transport.MAX_PACKET_BYTES]u8;transport.poll(&self.wire)
 for _ in 0..<32 {
  packet:=transport.receive(&self.wire,buffer[:]);if packet.state!=.Received {break}
  meta,_,report:=schema.inspect(buffer[:packet.count-32])
  if report.error==.None && meta.kind==authority.RPC_REMOVE_REQUEST {continue}
  authority.service_receive(&self.service,packet.from,buffer[:packet.count])
 }
} else if authority.service_pump(&self.service) != .None''','unsupported removal transport')
patch(r'if\s+authority\.service_init\(\s*&self\.service,\s*record,\s*authority_sqlite\.commit,\s*&self\.store,\s*authority\.native_clock\(\),\s*self\.wire,\s*keys\[:\]\s*,?\s*\)\s*!=\s*\.None','''control_wire:=self.wire
 if gd.env_int("MODERATION_DROP_REPLY",0)==1 {
  control_wire.user=self
  control_wire.send=proc(raw:rawptr,to:transport.Peer_Id,channel:transport.Channel,bytes:[]u8)->transport.Send_Result {
   self:=cast(^ReplayMigrationCoordinator)raw
   meta,_,report:=schema.inspect(bytes[:len(bytes)-32])
   if report.error==.None && meta.kind==authority.RPC_REMOVE_REPLY {gd.print("MODERATION_REPLY_DROPPED");return .Sent}
   return transport.send(&self.wire,to,channel,bytes)
  }
  control_wire.receive=proc(raw:rawptr,dst:[]u8)->transport.Received {return transport.receive(&(cast(^ReplayMigrationCoordinator)raw).wire,dst)}
  control_wire.poll=proc(raw:rawptr){transport.poll(&(cast(^ReplayMigrationCoordinator)raw).wire)}
  control_wire.status=proc(raw:rawptr)->transport.Status{return transport.status(&(cast(^ReplayMigrationCoordinator)raw).wire)}
  control_wire.connected=proc(raw:rawptr,id:transport.Peer_Id)->bool{return transport.peer_connected(&(cast(^ReplayMigrationCoordinator)raw).wire,id)}
  control_wire.generation=proc(raw:rawptr,id:transport.Peer_Id)->u64{return transport.peer_generation(&(cast(^ReplayMigrationCoordinator)raw).wire,id)}
  control_wire.close=nil
 }
 if authority.service_init(&self.service, record, authority_sqlite.commit, &self.store, authority.native_clock(), control_wire, keys[:]) != .None''','dropped removal reply transport')
p.write_text(s)
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
(out/'prepared.json').write_text(json.dumps({str(p.relative_to(project)):sha(p) for p in project.rglob('*') if p.is_file()},indent=2)+'\n')
(out/'coordinator.json').write_text(json.dumps({str(p.relative_to(out/'coordinator')):sha(p) for p in (out/'coordinator').rglob('*') if p.is_file()},indent=2)+'\n')
