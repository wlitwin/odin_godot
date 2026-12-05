from pathlib import Path
import hashlib, json, re, shutil, subprocess, sys

root=Path(__file__).resolve().parents[2];out=Path(sys.argv[1]).resolve()
subprocess.run([sys.executable,str(root/'tests/replay_claimball_trace/prepare.py'),str(out)],check=True)
p=out/'project/scripts/observer_trace.odin';s=p.read_text()
def patch(pattern,replacement,label):
 global s
 s,count=re.subn(pattern,replacement,s,flags=re.M)
 if count!=1:raise RuntimeError(f'{label}: expected one source anchor, found {count}')
patch(r'^([ \t]*)ready\s*,\s*paused\s*:\s*bool\s*,[ \t]*$',r'\1ready, paused, requested: bool,','refresh storage')
patch(r'^([ \t]*)(pause\s*:=\s*gd\.env_int\("RCB_TRACE_PAUSE_MS",\s*0\))\s*$',r'\1trace_maybe_refresh(self)\n\1\2','refresh call')
patch(r'^([ \t]*)(data\s*,\s*error\s*:=\s*trace\.encode\(&t\.log\))\s*$',r'\1if gd.env_int("RCB_TRACE_REFRESH", 0) == 1 {assert(t.requested)}\n\1\2','refresh completion')
s+='''
trace_maybe_refresh :: proc(self:^ReplayClaimball) {
 t:=&self.observer_trace[0];c:=&self.session.client
 if t.requested || gd.env_int("RCB_TRACE_REFRESH",0)!=1 || c.phase!=.Running {return}
 for batch in c.journal.batches {
  if !batch.valid || batch.tick>c.journal.confirmed {continue}
  for item in batch.items[:batch.count] {
   e:=item.occurrence.value
   if item.begun || e.kind!=.Gameplay || e.value.kind!=.Kick {continue}
   t.requested=true
   gd.print(fmt.tprintf("RCB_TRACE_REFRESH target=%d seat=%d serial=%d confirmed=%d watched=%d",batch.tick,r.seat_number(e.seat),c.serial,c.journal.confirmed,c.journal.watch_tick))
   trace.mark(&t.log,3,batch.tick)
   claimball_trace.request_refresh(c)
   return
  }
 }
}
'''
patch(r'^import gd "godot:godot"$','import gd "godot:godot"\\nimport r "godot:replay"\\nimport net "godot:replay/net"','refresh imports');p.write_text(s)
manifest=json.loads((out/'prepared.json').read_text());manifest['scripts/observer_trace.odin']=hashlib.sha256(p.read_bytes()).hexdigest()
(out/'prepared.json').write_text(json.dumps(manifest,indent=2)+'\n')
shutil.copy2(root/'tests/replay_claimball_resync/prepare.py',out/'prepare-resync.py')
