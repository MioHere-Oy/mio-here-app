"""Publish a built application OTA package into the existing local HTTPS lab.
Does not create or replace TLS certificates, issuer keys, or subscription data.
"""
import argparse,hashlib,json,os,re,shutil,zipfile,runpy
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
BOARDS={'miohere_t9':'MioHere T9','lilygo_t_echo':'LilyGo T-Echo','miohere_card':'MioHere Card'}
def publish(package, notes, notes_fi=None, recovery_uf2=None):
    data=package.read_bytes()
    if len(data)>2*1024*1024:raise ValueError('Package exceeds 2 MiB')
    with zipfile.ZipFile(package) as archive:
        metadata_name='miohere.json'
        if sorted(archive.namelist())!=sorted(['firmware.bin','firmware.dat',metadata_name,'manifest.json']):
            raise ValueError('Expected application-only MioHere package')
        meta=json.loads(archive.read(metadata_name))
        binary=archive.read('firmware.bin')
        manifest=json.loads(archive.read('manifest.json'))['manifest']
        if set(manifest)!={'application','dfu_version'}:raise ValueError('System updates are forbidden')
    board,version=meta['board'],meta['version']
    if BOARDS.get(board)!=meta['hardware'] or not re.fullmatch(r'MioHere-\d+\.\d+\.\d+',version):
        raise ValueError('Invalid board/version')
    if meta['sha256']!=hashlib.sha256(binary).hexdigest() or meta['application_size']!=len(binary):
        raise ValueError('Binary checksum/size mismatch')
    if not binary or 0x26000+len(binary)>0xCC000:
        raise ValueError('Application overlaps the protected issuance partition')
    public=Path(os.environ.get('MIOHERE_LAB_DIR',ROOT/'.dart_tool/subscriptions-lab'))/'public/firmware';public.mkdir(parents=True,exist_ok=True)
    name=f'{board}-{version}.zip'
    shutil.copyfile(package,public/name)
    catalog=public/'catalog.json'
    entries=json.loads(catalog.read_text(encoding='utf-8'))['releases'] if catalog.exists() else []
    entries=[e for e in entries if e['board']!=board]
    entry={'board':board,'version':version,'url':name,'size':len(data),'sha256':hashlib.sha256(data).hexdigest(),'notes':({'en':notes,'fi':notes_fi} if notes_fi else notes)}
    if recovery_uf2:
        families={'miohere_t9':(0x239a0029,'GAT562-BOOT')}
        if board not in families:raise ValueError('Unknown factory recovery family')
        family,label=families[board]
        raw=recovery_uf2.read_bytes()
        verify=runpy.run_path(str(ROOT.parent/'mio-here-firmware/scripts/build_firmware.py'))['verify_uf2']
        verify(raw,binary,family,0x26000,0xCC000)
        recovery_name=f'{board}-{version}-recovery.uf2'
        shutil.copyfile(recovery_uf2,public/recovery_name)
        entry['recovery']={'url':recovery_name,'size':len(raw),'sha256':hashlib.sha256(raw).hexdigest(),'drive_label':label}
    entries.append(entry)
    temporary=catalog.with_suffix('.json.tmp')
    temporary.write_text(json.dumps({'type':'miohere.firmware-catalog','schema':1,'releases':entries},indent=2)+'\n',encoding='utf-8')
    temporary.replace(catalog)
    print(f'Published {board} {version}: {len(data)} bytes')
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('package',type=Path);p.add_argument('--notes',required=True);p.add_argument('--notes-fi');p.add_argument('--recovery-uf2',type=Path)
    a=p.parse_args();publish(a.package,a.notes,a.notes_fi,a.recovery_uf2)
