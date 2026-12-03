"""Build a small raster MBTiles fixture from the real bundled OSM vector data."""
import io
import json
import math
from pathlib import Path
import sqlite3
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parents[1]
data = json.loads((root / 'assets/maps/kunming.json').read_text(encoding='utf-8'))
z = 12
count = 1 << z
def project(lat,lon):
    rad = math.radians(lat)
    return ((lon+180)/360*count*256,
            (1-math.asinh(math.tan(rad))/math.pi)/2*count*256)
cx,cy = project(24.99,102.71)
x,y = int(cx//256),int(cy//256)
image = Image.new('RGB',(256,256),'#e8ecdf')
draw = ImageDraw.Draw(image)
for feature in data['features']:
    if len(feature['points']) < 2 or feature['kind'] == 'place': continue
    points = [(px-x*256,py-y*256) for px,py in (project(*p) for p in feature['points'])]
    if max(p[0] for p in points)<0 or min(p[0] for p in points)>256 or max(p[1] for p in points)<0 or min(p[1] for p in points)>256: continue
    kind = feature['kind']
    if kind in ['water','park'] and len(points)>=4:
        draw.polygon(points,fill='#a9d5e2' if kind=='water' else '#bed4ae')
    else:
        major = kind in ['motorway','trunk','primary','secondary']
        draw.line(points,fill='#e2b568' if major else '#ffffff',width=3 if major else 1)
west,east = x/count*360-180,(x+1)/count*360-180
north = math.degrees(math.atan(math.sinh(math.pi*(1-2*y/count))))
south = math.degrees(math.atan(math.sinh(math.pi*(1-2*(y+1)/count))))
folder = root / '.dart_tool/test-artifacts/maps'
folder.mkdir(parents=True,exist_ok=True)
path = folder / 'kunming-raster-check.mbtiles'
db = sqlite3.connect(path)
db.execute('CREATE TABLE IF NOT EXISTS metadata(name TEXT PRIMARY KEY,value TEXT)')
db.execute('CREATE TABLE IF NOT EXISTS tiles(zoom_level INTEGER,tile_column INTEGER,tile_row INTEGER,tile_data BLOB,PRIMARY KEY(zoom_level,tile_column,tile_row))')
for key,value in {'name':'Kunming raster validation','format':'png','bounds':f'{west},{south},{east},{north}',
                  'attribution':'© OpenStreetMap contributors · ODbL 1.0'}.items():
    db.execute('INSERT OR REPLACE INTO metadata VALUES (?,?)',(key,value))
buffer = io.BytesIO()
image.save(buffer,format='PNG')
db.execute('INSERT OR REPLACE INTO tiles VALUES (?,?,?,?)',(z,x,count-1-y,buffer.getvalue()))
db.commit()
db.close()
print(path)
