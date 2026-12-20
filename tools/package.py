"""Build pure-data OpenWrt IPK or apk-tools v3 packages."""
import gzip, hashlib, io, os, pathlib, subprocess, sys, tarfile
from pathlib import Path
os.chdir(Path(__file__).resolve().parents[1])
name='luci-app-passwall-guardian'
version='0.4.1-r1'
deps='luci-base luci-compat lua libuci-lua luci-lib-nixio luci-lib-jsonc curl ca-bundle coreutils-timeout'
description='Endpoint monitoring and opt-in verified failover for PassWall'
dist=Path('dist')
dist.mkdir(exist_ok=True)
files=sorted(f for f in Path('root').rglob('*') if f.is_file())
assert files and all(not f.is_symlink() and f.name[0]!='.' for f in files)
def archive(entries):
    stream=io.BytesIO()
    with tarfile.open(mode='w',fileobj=stream,format=tarfile.GNU_FORMAT) as tar:
        dirs=sorted({str(p) for filename,_,_ in entries for p in Path(filename).parents if str(p)!='.'})
        for directory in dirs:
            item=tarfile.TarInfo('./'+directory+'/')
            item.type=tarfile.DIRTYPE
            item.mode=0o755
            tar.addfile(item)
        for path,blob,exe in entries:
            item=tarfile.TarInfo('./'+path)
            item.size=len(blob)
            item.mode=0o755 if exe else 0o644
            tar.addfile(item,io.BytesIO(blob))
    return gzip.compress(stream.getvalue(),mtime=0)
if 'apk' in sys.argv:
    path=dist/f'{name}-{version}.apk'
    args=['apk','mkpkg','--files','root','--output',str(path)]
    for key,val in dict(name=name,version=version,arch='noarch',license='MIT',
                        depends=deps,description=description,origin=name,maintainer='PassWall Guardian contributors').items():
        args+=['--info',key+':'+val]
    for k,v in [('post-install','postinst'),('post-upgrade','postinst'),('pre-deinstall','prerm'),('pre-upgrade','prerm')]:
        args+=['--script',k+':tools/'+v]
    subprocess.run(args,check=True)
else:
    path=dist/f'{name}_{version}_all.ipk'
    payload=[(f.relative_to('root').as_posix(),f.read_bytes(),f.parent.name in ('init.d','cgi-bin')) for f in files]
    data=archive(payload)
    control=f"""Package: {name}
Version: {version}
Architecture: all
Maintainer: PassWall Guardian contributors
Section: luci
License: MIT
Depends: {', '.join(deps.split())}
Installed-Size: {sum(len(b) for _,b,_ in payload)}
Description: {description}
"""
    meta=archive([('control',control.encode(),False)]+[(key,Path('tools',key).read_bytes(),True) for key in ('postinst','prerm')])
    path.write_bytes(archive([('debian-binary',b'2.0\n',False),('data.tar.gz',data,False),('control.tar.gz',meta,False)]))
    with tarfile.open(path) as outer:
        assert outer.extractfile('./debian-binary').read()==b'2.0\n'
        with tarfile.open(fileobj=outer.extractfile('./data.tar.gz'),mode='r:gz') as inner:
            for filename,blob,exe in payload:
                assert inner.extractfile('./'+filename).read()==blob
print(hashlib.sha256(path.read_bytes()).hexdigest(),path)
