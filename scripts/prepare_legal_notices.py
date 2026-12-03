"""Generate offline notices from the resolved Android runtime inventory.
Input: .dart_tool/legal-android.json, produced by scripts/legal_inventory.gradle.
POM metadata is cached privately; upstream license/notice text is preserved.
"""
from pathlib import Path
import json, zipfile, xml.etree.ElementTree as ET, urllib.request
ROOT=Path(__file__).resolve().parents[1]
CACHE=Path.home()/'.gradle/caches/modules-2/files-2.1'
POMS=ROOT/'.dart_tool/legal-poms'
OUT=ROOT/'assets/legal'

def declared(g,n,v,seen=None):
 seen=set() if seen is None else seen
 key=(g,n,v)
 if key in seen: raise ValueError('POM parent cycle')
 seen.add(key)
 path=POMS/(g+'__'+n+'__'+v+'.pom')
 if not path.exists():
  base='https://dl.google.com/dl/android/maven2/' if g.startswith(('androidx.','com.google.android.gms')) else 'https://repo.maven.apache.org/maven2/'
  url=base+g.replace('.','/')+'/'+n+'/'+v+'/'+n+'-'+v+'.pom'
  req=urllib.request.Request(url,headers={'User-Agent':'Mozilla/5.0'})
  path.write_bytes(urllib.request.urlopen(req,timeout=20).read())
 root=ET.parse(path).getroot()
 licenses=[(e.findtext('{*}name') or '',e.findtext('{*}url') or '') for e in root.findall('{*}licenses/{*}license')]
 if licenses:return licenses
 parent=root.find('{*}parent')
 if parent is None:raise ValueError('No declared license for '+str(key))
 return declared(*[parent.findtext('{*}'+k) for k in ['groupId','artifactId','version']],seen)

def archives(g,n,v):
 return sorted(p for p in (CACHE/g/n/v).rglob('*') if p.suffix in ['.aar','.jar'])

def main():
 POMS.mkdir(exist_ok=True)
 rows=json.loads((ROOT/'.dart_tool/legal-android.json').read_text())
 coords=sorted({(r['group'],r['name'],r['version']) for r in rows if r['group']!='io.flutter'})
 # Flutter's native engine is covered by sky_engine's generated Flutter notices.
 bundled={};entries=[]
 for g,n,v in coords:
  for archive in archives(g,n,v):
   with zipfile.ZipFile(archive) as z:
    if 'third_party_licenses.json' in z.namelist():
     info=json.loads(z.read('third_party_licenses.json'));raw=z.read('third_party_licenses.txt')
     for title,span in info.items():
      text=raw[span['start']:span['start']+span['length']].decode('utf-8')
      bundled.setdefault(title,set()).add(text)
 apache=(OUT/'Apache-2.0.txt').read_text(encoding='utf-8')
 for g,n,v in coords:
  licenses=declared(g,n,v);texts=[]
  for archive in archives(g,n,v):
   with zipfile.ZipFile(archive) as z:
    for member in z.namelist():
     low=member.lower()
     if not member.endswith('/') and not low.endswith('.class') and ('license' in low or 'notice' in low) and not low.startswith('third_party_licenses'):
      texts.append(z.read(member).decode('utf-8',errors='replace'))
  family=' '.join(name.lower() for name,url in licenses)
  resource=None
  if 'apache' in family: texts.append(apache)
  elif 'android software' in family:resource='Android-SDK.txt'
  elif g=='no.nordicsemi.android':resource='Nordic-DFU-BSD.txt'
  elif 'external-protobuf' in n:resource='Protobuf-BSD.txt'
  elif n=='kxml2':resource='KXML.txt'
  elif g=='org.checkerframework':texts.extend(bundled['Checker Framework Annotations'])
  elif 'animal-sniffer' in n:texts.extend(bundled['Animal Sniffer'])
  if resource:texts.append((OUT/resource).read_text(encoding='utf-8'))
  if not texts:raise ValueError('Missing full notice for '+g+':'+n)
  header='Component: '+g+':'+n+'\nVersion: '+v+'\n\nDeclared license(s):\n'+'\n'.join(name+'\n'+url for name,url in licenses)
  entries.append({'name':'Android · '+g+':'+n+' '+v,'text':header+'\n\n'+'\n\n'.join(dict.fromkeys(texts))})
 for name,texts in sorted(bundled.items()):entries.append({'name':'Android bundled · '+name,'text':'Notices bundled by Google Play services artifacts.\n\n'+'\n\n'.join(sorted(texts))})
 (OUT/'android-notices.json').write_text(json.dumps(entries,ensure_ascii=False,indent=2),encoding='utf-8')
 print('Native runtime modules:',len(coords),'bundled notice groups:',len(bundled),'total entries:',len(entries))
if __name__=='__main__':main()
