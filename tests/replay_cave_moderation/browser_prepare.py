from pathlib import Path
import hashlib,json,re,shutil,subprocess,sys
root=Path(__file__).resolve().parents[2];out=Path(sys.argv[1]).resolve();out.mkdir(parents=True,exist_ok=True)
project=out/'project'
shutil.copytree(root/'examples/replay_cavecrawl',project,ignore=shutil.ignore_patterns('.godot','bin','out','addons','node_modules','*.gen.odin','*.uid','*.import','__pycache__'))
shutil.copy2(root/'tests/replay_cave_moderation/probe.odin',project/'scripts/moderation_probe.odin')
shutil.copy2(root/'tests/replay_cave_moderation/browser.gd',project/'moderation_test.gd')
p=project/'scripts/cave.odin';s=p.read_text();assert s.count('options.session.replication.accept_checkpoints = member <= 2')==1;s=s.replace('options.session.replication.accept_checkpoints = member <= 2','options.automatic_successor=true\n\t\toptions.session.replication.accept_checkpoints = true');p.write_text(s)
p=project/'cave.tscn';s=p.read_text().replace('[gd_scene load_steps=7 format=3]','[gd_scene load_steps=8 format=3]\n[ext_resource type="Script" path="res://moderation_test.gd" id="moderation"]',1);s+='\n[node name="ModerationTest" type="Node" parent="."]\nscript = ExtResource("moderation")\n';p.write_text(s)
shutil.copytree(root/'tests/replay_web_authority/server',out/'server',ignore=shutil.ignore_patterns('.godot','bin','out','addons','*.gen.odin','*.uid','__pycache__'))
# Every nominee may host and is trusted with authority, as in the native moderation fixture.
p=out/'server/scripts/probe.odin';s=p.read_text()
for field in ['can_host','trusted_authority']:
 s,n=re.subn(r'^([ \t]*'+field+r'\s*=\s*)i\s*<\s*2\s*,',r'\1true,',s,flags=re.M)
 if n!=1:raise SystemExit(f'{p}: expected one {field} = i < 2, found {n}')
p.write_text(s)
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
(out/'prepared.json').write_text(json.dumps({str(p.relative_to(out)):sha(p) for base in [project,out/'server'] for p in base.rglob('*') if p.is_file()},indent=2)+'\n')
paths=subprocess.check_output(['rg','--files','replay','godot','gdext','runtime','core','build','scriptgen','examples/replay_cavecrawl/shared'],cwd=root,text=True).splitlines()
(out/'framework.json').write_text(json.dumps({n:sha(root/n) for n in paths if Path(n).suffix in ('.odin','.sh','.py','.nix')},indent=2)+'\n')
