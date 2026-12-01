#!/usr/bin/env python3
"""Build a reproducible installer ZIP from an explicit allowlist."""
from pathlib import Path
import hashlib,stat,zipfile
BASE=Path(__file__).resolve().parents[1]
version=(BASE/'VERSION').read_text().strip()
assert version and all(c in '0123456789.' for c in version)
name=f'remarkable2-ru-v{version}'
fixed=['install.sh','runtime.sh','install-from-computer.sh','Install.command','uninstall.sh','VERSION','README.md','CHANGELOG.md','NOTICE.md','manifest.json','verification.json','data.sha256']
files=[BASE/p for p in fixed]+[p for d in ['data','keys_','docs'] for p in (BASE/d).rglob('*') if p.is_file()]
files=sorted(set(files))
for p in files:
 assert p.is_file() and not p.is_symlink(),p
 assert not p.read_bytes().startswith(b'\x7fELF'),f'Full ELF must not ship: {p}'
 assert p.stat().st_size<1_000_000,f'Unexpectedly large file: {p}'
checks=''.join(f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(BASE)}\n' for p in files)
output=BASE/'dist';output.mkdir(exist_ok=True)
archive=output/(name+'.zip')
def add(z,path,data,mode):
 info=zipfile.ZipInfo('remarkable2-ru/'+path,date_time=(2026,12,1,0,0,0))
 info.create_system=3;info.external_attr=(stat.S_IFREG|mode)<<16
 info.compress_type=zipfile.ZIP_DEFLATED
 z.writestr(info,data)
with zipfile.ZipFile(archive,'w') as z:
 for p in files:
  mode=0o755 if p.suffix in ('.sh','.command') else 0o644
  add(z,p.relative_to(BASE).as_posix(),p.read_bytes(),mode)
 add(z,'SHA256SUMS',checks.encode(),0o644)
(output/'SHA256SUMS').write_text(hashlib.sha256(archive.read_bytes()).hexdigest()+'  '+archive.name+'\n')
print(f'{archive.name}: {archive.stat().st_size} bytes, {len(files)} files + SHA256SUMS')
