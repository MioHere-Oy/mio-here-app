"""Render cached real OSM geometry and POIs for the official Center TmapBuilder.
No tile-server downloads. Requires Pillow/numpy; Center source path is explicit.
"""
import json, math
from pathlib import Path
from collections import defaultdict
import numpy as np
from PIL import Image,ImageDraw
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'.dart_tool/tmap-production'
OUT.mkdir(exist_ok=True)
data=json.loads((ROOT/'assets/maps/kunming.json').read_text(encoding='utf-8'))
pois=json.loads((ROOT/'assets/maps/kunming-pois.json').read_bytes())
manifest={'bounds':data['bounds'],'tiles':[],'pois':[],'source_timestamp':pois.get('osm3s',{}).get('timestamp_osm_base')}
for p in pois['elements']:
 tags=p.get('tags',{}); c=p.get('center',p)
 manifest['pois'].append({'id':f"osm:{p['type']}:{p['id']}",'lat':c['lat'],'lon':c['lon'],'name':tags['name'],'names':list(dict.fromkeys([tags['name']]+[tags[k] for k in ['name:en','name:zh','alt_name'] if k in tags])),'category':'medical' if tags.get('amenity') in ['hospital','clinic','pharmacy'] else 'food' if tags.get('amenity') in ['restaurant','cafe'] else 'landmark'})
for p in data['features']:
 if p['kind']=='place' and p['name']:
  manifest['pois'].append({'id':'place:'+p['name'],'lat':p['points'][0][0],'lon':p['points'][0][1],'name':p['name'],'names':[p['name']],'category':'settlement'})
for z in range(10,17):
 n=1<<z
 def project(lat,lon):return ((lon+180)/360*n*256,(1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*n*256)
 # Complete city at z10..14; downtown detail at z15..16, explicitly recorded.
 b=data['bounds'] if z<=14 else [102.67,24.98,102.76,25.08]
 left,top=project(b[3],b[0]);right,bottom=project(b[1],b[2]); x0,y0,x1,y1=int(left//256),int(top//256),int(right//256),int(bottom//256)
 buckets=defaultdict(list)
 for f in data['features']:
  if f['kind']=='place' or len(f['points'])<2:continue
  pts=[project(*p) for p in f['points']]
  fx0,fx1=max(x0,int(min(p[0] for p in pts)//256)),min(x1,int(max(p[0] for p in pts)//256))
  fy0,fy1=max(y0,int(min(p[1] for p in pts)//256)),min(y1,int(max(p[1] for p in pts)//256))
  for x in range(fx0,fx1+1):
   for y in range(fy0,fy1+1):buckets[x,y].append((f['kind'],pts))
 for x in range(x0,x1+1):
  for y in range(y0,y1+1):
   image=Image.new('RGB',(256,256),'#f7f3df');draw=ImageDraw.Draw(image)
   fs=buckets[x,y]
   for kind,points in sorted(fs,key=lambda f:0 if f[0] in ['water','park'] else 1):
    pts=[(px-x*256,py-y*256) for px,py in points]
    if kind in ['water','park'] and len(pts)>=4:draw.polygon(pts,fill='#a9d5e2' if kind=='water' else '#bed4ae')
    else:
     major=kind in ['motorway','trunk','primary','secondary'];width=max(1,z-11) if major else max(1,(z-12)//2)
     draw.line(pts,fill='#cbbd9a',width=width+2);draw.line(pts,fill='#edc87d' if major else '#fffdf7',width=width)
   a=np.asarray(image).astype(np.uint16);raw=((a[:,:,0]>>3)<<11)|((a[:,:,1]>>2)<<5)|(a[:,:,2]>>3)
   name=f'{z}-{x}-{y}.rgb565';(OUT/name).write_bytes(raw.astype('<u2').tobytes());manifest['tiles'].append({'z':z,'x':x,'y':y,'file':name})
 print('zoom',z,'tiles',(x1-x0+1)*(y1-y0+1),flush=True)
(OUT/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False),encoding='utf-8')
print('Total',len(manifest['tiles']),'tiles',len(manifest['pois']),'POIs',flush=True)
