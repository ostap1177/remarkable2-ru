#!/usr/bin/env python3
from pathlib import Path
import hashlib,json,re,subprocess
BASE=Path(__file__).resolve().parents[1]
m=json.loads((BASE/'manifest.json').read_text())
seen=set()
for line in (BASE/'data.sha256').read_text().splitlines():
 expected,name=line.split('  ',1);p=BASE/name
 assert name.startswith(('data/','keys_/')) and '..' not in Path(name).parts
 assert name not in seen;seen.add(name)
 assert p.is_file() and not p.is_symlink()
 assert hashlib.sha256(p.read_bytes()).hexdigest()==expected,name
actual={p.relative_to(BASE).as_posix() for folder in ('data','keys_') for p in (BASE/folder).rglob('*') if p.is_file()}
assert seen==actual,(seen^actual)
cursor=0;total=0;ranges=0
for line in (BASE/'data/patch-map.txt').read_text().splitlines():
 off,size,name=line.split();off=int(off);size=int(size)
 assert off>=cursor and size>0 and off+size<=m['result_size']
 assert name in seen and len((BASE/name).read_bytes())==size
 cursor=off+size;total+=size;ranges+=1
assert (total,ranges)==(89,13)==(m['delta_bytes'],m['delta_ranges'])
layouts=list((BASE/'keys_').glob('*/keyboard_layout.json'));assert len(layouts)==19
for p in layouts:
 data=json.loads(p.read_text());seen_parents={p.parent.name}
 while 'inherits' in data:
  parent=data['inherits'];assert parent not in seen_parents;seen_parents.add(parent)
  data=json.loads((BASE/'keys_'/parent/'keyboard_layout.json').read_text())
ru=json.loads((BASE/'keys_/ru_RU/keyboard_layout.json').read_text())
letters=set()
for row in ru['alphabetic']:
 assert sum(k.get('width',1) for k in row)==12
 for k in row:
  if 'special' not in k:
   assert [c.upper() for c in k['default']]==k['shifted'];letters.update(k['default'])
assert letters==set('абвгдеёжзийклмнопрстуфхцчшщъыьэюя') and len(letters)==33
assert (BASE/'data/reMarkable_ru.qm').read_bytes()[:16].hex()=='3cb86418caef9c95cd211cbf60a1bddd'
assert m['stock_sha256'] in (BASE/'runtime.sh').read_text() and m['result_sha256'] in (BASE/'runtime.sh').read_text()
# Do not permit a personal development path or full firmware to enter the publication.
for p in BASE.rglob('*'):
 if not p.is_file() or '.git' in p.parts or 'dist' in p.parts or '__pycache__' in p.parts:continue
 data=p.read_bytes();assert not data.startswith(b'\x7fELF'),p
 assert len(data)<1_000_000,p
 if p.suffix in ('.md','.py','.sh','.json','.yml'):
  text=data.decode('utf-8');assert not re.search(r'/Users/[A-Za-z0-9_-]+/',text),p
for p in list(BASE.glob('*.sh'))+[BASE/'Install.command']:
 subprocess.run(['sh','-n',str(p)],check=True)
print('PASS: hashes; 89-byte patch; 19 layouts / 33 Russian letters; QM magic; shell syntax; publication allowlist checks.')
