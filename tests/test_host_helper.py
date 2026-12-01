"""Exercise the computer helper without SSH/network or device changes."""
from pathlib import Path
import tempfile,subprocess,os,json
BASE=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as td:
 p=Path(td);log=p/'calls.jsonl';tools=p/'bin';tools.mkdir()
 mock=tools/'mock';mock.write_text('''#!/usr/bin/env python3
import os,sys,json,subprocess
from pathlib import Path
name=Path(sys.argv[0]).name;a=sys.argv[1:]
with open(os.environ['HELPER_LOG'],'a') as f:f.write(json.dumps([name,a])+'\\n')
if name=='scp':
 if a==['-O']:print('usage: scp ...',file=sys.stderr);sys.exit(1)
 sys.exit(0)
cmd=a[-1] if a else ''
if '-O' in a:sys.exit(0)
if cmd.startswith('test -f /opt/rm-ru/confirmed'):
 # The entire SSH command must remain valid quoted shell code.
 subprocess.run(['sh','-n','-c',cmd],check=True)
 sys.exit(0 if os.environ.get('HELPER_ALREADY_INSTALLED') else 1)
sys.exit(0)
''');mock.chmod(0o755)
 for name in ['ssh','scp']:(tools/name).symlink_to(mock)
 env=dict(os.environ,PATH=str(tools)+':'+os.environ['PATH'],HELPER_LOG=str(log))
 bad=subprocess.run(['sh',str(BASE/'install-from-computer.sh'),'-oProxyCommand=bad'],env=env,capture_output=True,text=True)
 assert bad.returncode!=0 and not log.exists()
 for installed in (False,True):
  log.write_text('')
  if installed:env['HELPER_ALREADY_INSTALLED']='1'
  else:env.pop('HELPER_ALREADY_INSTALLED',None)
  r=subprocess.run(['sh',str(BASE/'install-from-computer.sh')],env=env,stdin=subprocess.DEVNULL,capture_output=True,text=True)
  assert r.returncode==0,(r.stdout,r.stderr)
  calls=[json.loads(line) for line in log.read_text().splitlines()]
  copies=[a for name,a in calls if name=='scp' and '-r' in a]
  assert bool(copies)==(not installed)
  if not installed:
   assert any('sh install.sh check && sh install.sh install' in str(a) for name,a in calls if name=='ssh')
   assert not any('control.sh confirm'==a[-1] for name,a in calls if name=='ssh')
print('PASS: address injection rejected; install calls quoted and ordered; noninteractive run never confirms; active installation not copied over.')
