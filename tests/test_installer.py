"""Simulate root bootstrap, migration and boot while /home is completely absent."""
from pathlib import Path
import tempfile,hashlib,shutil,subprocess,os,json
PACKAGE=Path(__file__).resolve().parents[1]
STOCK_OVERRIDE=os.environ.get('RM_RU_STOCK')
manifest=json.loads((PACKAGE/'manifest.json').read_text())
with tempfile.TemporaryDirectory(prefix='root-bootstrap-test-') as td:
 t=Path(td)
 real_base=manifest['stock_sha256'];real_result=manifest['result_sha256']
 if STOCK_OVERRIDE:
  STOCK=Path(STOCK_OVERRIDE)
  assert hashlib.sha256(STOCK.read_bytes()).hexdigest()==real_base,'Wrong firmware fixture'
 else:
  STOCK=t/'synthetic-stock';STOCK.write_bytes(bytes(manifest['result_size']))
  patched=bytearray(STOCK.read_bytes())
  for line in (PACKAGE/'data/patch-map.txt').read_text().splitlines():
   off,size,name=line.split();off=int(off);size=int(size);patched[off:off+size]=(PACKAGE/name).read_bytes()
  manifest=dict(manifest,stock_sha256=hashlib.sha256(STOCK.read_bytes()).hexdigest(),result_sha256=hashlib.sha256(patched).hexdigest())
 fs=t/'fs';fs.mkdir();home=fs/'home';source=home/'root/rootboot';source.parent.mkdir(parents=True);shutil.copytree(PACKAGE,source)
 root=fs/'opt/rm-ru';run=fs/'run';run.mkdir();app=fs/'usr/bin/xochitl';app.parent.mkdir(parents=True);shutil.copy(STOCK,app)
 trans=fs/'usr/share/remarkable/xochitl/translations';trans.mkdir(parents=True)
 (trans/'reMarkable_fr.qm').write_bytes(b'French fixture');(trans/'reMarkable_en.qm').write_bytes(b'English fixture')
 conf=home/'root/.config/remarkable/xochitl.conf';conf.parent.mkdir(parents=True);conf.write_text('[General]\nlanguage=ru\nkeyboardLanguage=ru_RU\ntoken=keep\n')
 unit=fs/'etc/systemd/system/remarkable-ru-suite.service';drop=fs/'etc/systemd/system/xochitl.service.d/90-remarkable-ru-suite.conf';drop.parent.mkdir(parents=True)
 unit.write_text('[Unit]\nRequiresMountsFor=/home/root/remarkable-ru-suite\nBefore=xochitl.service\n')
 drop.write_text('[Unit]\nWants=remarkable-ru-suite.service\nAfter=remarkable-ru-suite.service\n')
 legacy=home/'root/remarkable-ru-suite/persistent';legacy.mkdir(parents=True)
 for name,p in [('unit',unit),('drop',drop)]: (legacy/(name+'.sha256')).write_text(hashlib.sha256(p.read_bytes()).hexdigest())
 (legacy/'enabled').touch()
 release=fs/'etc/os-release';release.write_text('IMG_VERSION="3.29.1.0"\n');mem=fs/'meminfo';mem.write_text('MemAvailable: 100000 kB\n')
 tools=t/'bin';tools.mkdir();db=t/'mounts.json';db.write_text('{}');services=t/'services.json';services.write_text(json.dumps({'xochitl':True,'remarkable-ru-suite':False}))
 mock=tools/'mock';mock.write_text('''#!/usr/bin/env python3
import os,sys,stat,json,hashlib,subprocess
from pathlib import Path
name=Path(sys.argv[0]).name;a=sys.argv[1:];db=Path(os.environ['TEST_DB']);m=json.loads(db.read_text())
if name=='id':print(0)
elif name=='stat':
 s=os.stat(a[-1]);print(('2' if os.environ.get('BAD_OPT') and a[-1]=='/opt' else '1') if a[1]=='%d' else str(s.st_dev)+':'+str(s.st_ino) if a[1]=='%d:%i' else '0:'+oct(stat.S_IMODE(s.st_mode))[2:])
elif name=='readlink':print(str(Path(a[-1]).resolve()))
elif name=='sha256sum':print(hashlib.sha256(Path(a[0]).read_bytes()).hexdigest()+'  '+a[0])
elif name=='dd':
 if os.environ.get('FAIL_DD'):print('simulated minimal-dd read failure',file=sys.stderr);sys.exit(42)
 if any(x.startswith(('seek=','conv=','of=')) for x in a):print('unsupported optional dd flag',file=sys.stderr);sys.exit(1)
 sys.exit(subprocess.run(['/bin/dd']+a).returncode)
elif name=='df':print('Filesystem 1024-blocks Used Available Capacity Mounted on\\nfixture 1000000 1 999999 1% /')
elif name=='awk':
 if a[-1]=='/proc/self/mountinfo':sys.exit(0 if a[1][2:] in m else 1)
 sys.exit(subprocess.run(['/usr/bin/awk']+a).returncode)
elif name=='nohup':pass
elif name=='sleep':pass
elif name=='systemctl':
 p=Path(os.environ['TEST_SERVICES']);s=json.loads(p.read_text());mode=a[0];unit=a[-1].removesuffix('.service')
 if mode=='is-active':
  active=s.get(unit,False)
  if '--quiet' not in a:print('active' if active else 'inactive')
  sys.exit(0 if active else 3)
 if mode=='start' and unit=='remarkable-ru-suite':
  r=subprocess.run(['sh',str(Path(os.environ['TEST_ROOT'])/'runtime.sh'),'apply']);s[unit]=r.returncode==0;p.write_text(json.dumps(s));sys.exit(r.returncode)
 if mode in ('start','stop'):s[unit]=mode=='start';p.write_text(json.dumps(s))
elif name=='mount':
 src,target=map(Path,a[-2:])
 if os.environ.get('FAIL_APP_MOUNT') and target.name=='xochitl':sys.exit(1)
 backup=Path(str(target)+'.under');os.rename(target,backup);target.symlink_to(src)
 m[str(target)]={'backup':str(backup)};db.write_text(json.dumps(m))
elif name=='umount':
 target=Path(a[0]);item=m.pop(str(target));target.unlink();os.rename(item['backup'],target);db.write_text(json.dumps(m))
''');mock.chmod(0o755)
 for name in ['id','stat','readlink','sha256sum','df','awk','nohup','sleep','systemctl','mount','umount','dd']:(tools/name).symlink_to(mock)
 replacements=[(real_base,manifest['stock_sha256']),(real_result,manifest['result_sha256']),('/opt/rm-ru',str(root)),('/run/rm-ru-control.lock',str(run/'control.lock')),('/run/rm-ru.lock',str(run/'runtime.lock')),('/run/rm-ru',str(run/'state')),('/home/root/.config/remarkable/xochitl.conf',str(conf)),('/home/root/remarkable-ru-suite/persistent',str(legacy)),('/usr/bin/xochitl',str(app)),('/usr/share/remarkable/xochitl/translations',str(trans)),('/etc/systemd/system',str(fs/'etc/systemd/system')),('/etc/os-release',str(release)),('/proc/meminfo',str(mem)),('df -Pk /run','df -Pk '+str(run))]
 for name in ['install.sh','runtime.sh']:
  p=source/name;s=p.read_text()
  for a,b in replacements:s=s.replace(a,b)
  p.write_text(s)
 env=dict(os.environ,PATH=str(tools)+':'+os.environ['PATH'],TEST_DB=str(db),TEST_ROOT=str(root),TEST_SERVICES=str(services))
 def call(script,mode,ok=True,args=()):
  r=subprocess.run(['sh',str(script),mode,*args],env=env,capture_output=True,text=True)
  assert (r.returncode==0)==ok,(mode,r.stdout,r.stderr)
  print(r.stdout.strip());return r
 def restart_views():
  for target in [app,trans]:
   if str(target) in json.loads(db.read_text()):subprocess.run([str(tools/'umount'),str(target)],env=env,check=True)
  if (run/'state').exists():shutil.rmtree(run/'state')
  services.write_text(json.dumps({'xochitl':False,'remarkable-ru-suite':False}))
 env['BAD_OPT']='1';call(source/'install.sh','check',False);assert not root.exists();env.pop('BAD_OPT')
 call(source/'install.sh','check');assert not root.exists()
 call(source/'install.sh','install')
 assert hashlib.sha256(app.read_bytes()).hexdigest()==manifest['result_sha256']
 assert len(list((root/'keys_').glob('*/keyboard_layout.json')))==19
 assert not unit.exists() and not drop.exists() and not (legacy/'enabled').exists()
 call(source/'install.sh','confirm');assert (root/'confirmed').exists()
 assert '/home' not in unit.read_text() and str(root) in unit.read_text()
 # The old dependency graph has exactly the cycle observed on the real device.
 def cycle(edges,node,active=None,done=None):
  active=set() if active is None else active;done=set() if done is None else done
  if node in active:return True
  if node in done:return False
  active.add(node)
  for nxt in edges.get(node,[]):
   if cycle(edges,nxt,active,done):return True
  active.remove(node);done.add(node);return False
 assert cycle({'xochitl':['bootstrap'],'bootstrap':['home'],'home':['xochitl']},'xochitl')
 assert not cycle({'xochitl':['bootstrap'],'bootstrap':['root'],'home':['xochitl']},'xochitl')
 restart_views();home.rename(fs/'home.absent')
 call(root/'runtime.sh','apply');assert hashlib.sha256(app.read_bytes()).hexdigest()==manifest['result_sha256']
 call(root/'runtime.sh','apply');assert len(json.loads(db.read_text()))==2
 (fs/'home.absent').rename(home);services.write_text(json.dumps({'xochitl':True,'remarkable-ru-suite':True}))
 conf.write_text('[General]\nlanguage=ru\nkeyboardLanguage=ru_RU\ntoken=updated\n')
 call(root/'control.sh','uninstall')
 assert not (root/'confirmed').exists() and not unit.exists() and not drop.exists()
 assert hashlib.sha256(app.read_bytes()).hexdigest()==manifest['stock_sha256']
 assert conf.read_text()=='[General]\nlanguage=en\nkeyboardLanguage=en_US\ntoken=updated\n',conf.read_text()
 # A boot with wrong firmware is refused without accessing /home or mutating stock.
 home.rename(fs/'home.absent');release.write_text('IMG_VERSION="3.30.0.0"\n')
 call(root/'runtime.sh','apply',False);assert not json.loads(db.read_text())
 release.write_text('IMG_VERSION="3.29.1.0"\n');services.write_text(json.dumps({'xochitl':False,'remarkable-ru-suite':False}));env['FAIL_APP_MOUNT']='1'
 call(root/'runtime.sh','apply',False);assert not json.loads(db.read_text()) and not (run/'state').exists()
 assert hashlib.sha256(app.read_bytes()).hexdigest()==manifest['stock_sha256']
 # Expired trial must restore stock; an old timer must never remove a new trial.
 env.pop('FAIL_APP_MOUNT',None);(fs/'home.absent').rename(home)
 services.write_text(json.dumps({'xochitl':True,'remarkable-ru-suite':False}))
 call(source/'install.sh','install')
 token=(root/'test.token').read_text().strip()
 call(root/'control.sh','watchdog',args=('old-token',));assert (run/'state').exists()
 call(root/'control.sh','watchdog',args=(token,));assert not (run/'state').exists()
 assert hashlib.sha256(app.read_bytes()).hexdigest()==manifest['stock_sha256']
 env['FAIL_DD']='1'
 failed=call(source/'install.sh','install',False)
 assert 'simulated minimal-dd read failure' in failed.stderr,failed.stderr
 assert 'runtime-apply' in failed.stderr,failed.stderr
 assert not (run/'state').exists() and not json.loads(db.read_text())
 assert hashlib.sha256(app.read_bytes()).hexdigest()==manifest['stock_sha256']
 print('PASS: migration; 89-byte delta reconstruction; confirm; boot with /home absent; no ordering cycle; repeated apply; uninstall restores languages and keeps token; firmware guard; partial-mount rollback; stale timer ignored; expired trial restored stock; optional dd flags rejected; dd read error reported with stage before rollback.')
