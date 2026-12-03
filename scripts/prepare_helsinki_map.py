"""Build real Helsinki OSM raster/POI inputs for the native TMAP producer.

Downloads bounded OSM geometry, never tile-server images. Requires Pillow,
numpy and shapely. Outputs are ignored until the final attributed map is built.
"""
from concurrent.futures import ThreadPoolExecutor
from collections import defaultdict
import argparse
import json
import math
from pathlib import Path
import urllib.parse
import urllib.request

import numpy as np
from PIL import Image, ImageDraw
from shapely.geometry import LineString, Point, box
from shapely.ops import polygonize, unary_union

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / '.dart_tool/helsinki-tmap'
BOUNDS = [24.82, 60.10, 25.10, 60.27]
DETAIL = [24.91, 60.145, 25.015, 60.205]
BBOX = ','.join(str(v) for v in [BOUNDS[1], BOUNDS[0], BOUNDS[3], BOUNDS[2]])


def fetch(name, query):
    target = OUT / name
    if target.exists():
        return json.loads(target.read_bytes())
    failures = []
    for host in ['https://overpass.private.coffee/api/interpreter',
                 'https://overpass-api.de/api/interpreter']:
        try:
            request = urllib.request.Request(host + '?' + urllib.parse.urlencode({'data': query}),
                headers={'User-Agent': 'MioHere-offline-map-preparation/0.15.1'})
            with urllib.request.urlopen(request, timeout=110) as response:
                data = response.read(96 * 1024 * 1024)
            decoded = json.loads(data)
            if decoded.get('remark') or not decoded.get('elements'):
                raise ValueError('Incomplete OSM response')
            target.write_bytes(data)
            print(name, len(decoded['elements']), 'OSM objects', flush=True)
            return decoded
        except Exception as error:
            failures.append(type(error).__name__ + ': ' + str(error))
    raise RuntimeError('OSM fetch failed: ' + '; '.join(failures))


def project(lat, lon, z):
    scale = (1 << z) * 256
    return ((lon + 180) / 360 * scale,
            (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * scale)


def extract_pbf(path):
    import osmium
    roads = {'motorway','trunk','primary','secondary','tertiary','residential',
             'unclassified','living_street','service','pedestrian','footway','cycleway'}
    amenities = {'hospital','clinic','pharmacy','restaurant','cafe','library',
                 'university','school','theatre','cinema','townhall'}
    geometry, pois = [], []
    def inside(lat, lon):
        return BOUNDS[0] <= lon <= BOUNDS[2] and BOUNDS[1] <= lat <= BOUNDS[3]
    def is_poi(tags):
        return tags.get('name') and (tags.get('amenity') in amenities or
            tags.get('tourism') in {'museum','attraction','viewpoint','hotel'} or tags.get('railway') == 'station')
    class Extract(osmium.SimpleHandler):
        def node(self, node):
            if not node.location.valid() or not inside(node.location.lat, node.location.lon): return
            tags = dict(node.tags)
            if tags.get('place') in {'city','town','suburb','quarter'}:
                geometry.append({'type':'node','id':node.id,'lat':node.location.lat,'lon':node.location.lon,'tags':tags})
            if is_poi(tags):
                pois.append({'type':'node','id':node.id,'lat':node.location.lat,'lon':node.location.lon,'tags':tags})
        def way(self, way):
            tags = dict(way.tags)
            selected = tags.get('highway') in roads or tags.get('natural') in {'water','coastline'} or tags.get('leisure') == 'park'
            if not selected and not is_poi(tags): return
            try: points = [{'lat':node.lat,'lon':node.lon} for node in way.nodes]
            except osmium.InvalidLocationError: return
            if len(points)<2: return
            west,east=min(p['lon'] for p in points),max(p['lon'] for p in points)
            south,north=min(p['lat'] for p in points),max(p['lat'] for p in points)
            if east<BOUNDS[0] or west>BOUNDS[2] or north<BOUNDS[1] or south>BOUNDS[3]: return
            if selected: geometry.append({'type':'way','id':way.id,'geometry':points,'tags':tags})
            if is_poi(tags):
                lat,lon=(south+north)/2,(west+east)/2
                if inside(lat,lon):pois.append({'type':'way','id':way.id,'center':{'lat':lat,'lon':lon},'tags':tags})
    Extract().apply_file(str(path),locations=True,idx='flex_mem')
    with osmium.io.Reader(str(path)) as reader:
        timestamp=reader.header().get('osmosis_replication_timestamp')
    print('Extracted',len(geometry),'geometries and',len(pois),'named facilities',flush=True)
    return {'elements':geometry,'osm3s':{'timestamp_osm_base':timestamp}}, {'elements':pois}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pbf',type=Path,help='Use a verified local OSM PBF extract instead of Overpass')
    args=parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    geometry_query = f'''[out:json][timeout:90];(
way["highway"~"^(motorway|trunk|primary|secondary|tertiary|residential|unclassified|living_street|service|pedestrian|footway|cycleway)$"]({BBOX});
way["natural"~"^(water|coastline)$"]({BBOX});way["leisure"="park"]({BBOX});
node["place"~"^(city|town|suburb|quarter)$"]({BBOX}););out geom;'''
    poi_query = f'''[out:json][timeout:90];(
nwr["name"]["amenity"~"^(hospital|clinic|pharmacy|restaurant|cafe|library|university|school|theatre|cinema|townhall)$"]({BBOX});
nwr["name"]["tourism"~"^(museum|attraction|viewpoint|hotel)$"]({BBOX});
node["name"]["railway"="station"]({BBOX}););out center;'''
    if args.pbf:
        geometry, places = extract_pbf(args.pbf)
    else:
        with ThreadPoolExecutor(max_workers=2) as workers:
            a = workers.submit(fetch, 'geometry-osm.json', geometry_query)
            b = workers.submit(fetch, 'pois-osm.json', poi_query)
            geometry, places = a.result(), b.result()

    features, coast = [], []
    for item in geometry['elements']:
        tags = item.get('tags', {})
        if item['type'] == 'node':
            features.append({'kind': 'place', 'name': tags.get('name', ''),
                             'points': [[item['lat'], item['lon']]]})
            continue
        points = [[p['lat'], p['lon']] for p in item.get('geometry', []) if 'lat' in p]
        if len(points) < 2:
            continue
        if tags.get('natural') == 'coastline':
            coast.append(LineString([(lon, lat) for lat, lon in points]))
            continue
        kind = tags.get('highway') or ('water' if tags.get('natural') == 'water' else 'park')
        features.append({'kind': kind, 'name': tags.get('name', ''), 'points': points})

    # OSM coastlines have land on their left. Polygonize with the extract boundary
    # so mainland and islands are real land polygons, rather than painting over sea.
    bounds = box(*BOUNDS)
    clipped = [line.intersection(bounds) for line in coast if line.intersects(bounds)]
    faces = list(polygonize(unary_union(clipped + [bounds.boundary])))
    land = []
    for face in faces:
        point = face.representative_point()
        line = min(coast, key=lambda line: line.distance(point))
        coords = list(line.coords)
        segments = [(LineString([a, b]).distance(point), a, b)
                    for a, b in zip(coords, coords[1:]) if a != b]
        _, a, b = min(segments, key=lambda segment: segment[0])
        if (b[0]-a[0])*(point.y-a[1]) - (b[1]-a[1])*(point.x-a[0]) > 0:
            land.append(face)
    if not land or not any(p.covers(Point(24.9384, 60.1699)) for p in land):
        raise ValueError('Coastline reconstruction did not put central Helsinki on land')

    vector = {'schema': 1, 'name': 'Helsinki · Helsingfors', 'bounds': BOUNDS,
              'attribution': '© OpenStreetMap contributors · ODbL 1.0',
              'source': 'https://www.openstreetmap.org/copyright',
              'timestamp': geometry.get('osm3s', {}).get('timestamp_osm_base', ''),
              'features': [f for f in features if f['kind'] != 'footway' or f['name']]}
    (OUT/'helsinki.json').write_text(json.dumps(vector, ensure_ascii=False, separators=(',', ':')), encoding='utf8')
    manifest = {'name': 'Helsinki', 'country_code': 'FI', 'admin_code': 'FI-18',
                'package_key': 'miohere-helsinki-offline-v1', 'bounds': BOUNDS,
                'coverage': 'Real OSM Helsinki roads, coastline, parks and named facilities; regional z10-14, central Helsinki z15-16',
                'source_timestamp': vector['timestamp'], 'tiles': [], 'pois': []}
    for item in places['elements']:
        tags = item['tags']; point = item.get('center', item)
        manifest['pois'].append({'id': f"osm:{item['type']}:{item['id']}",
            'lat': point['lat'], 'lon': point['lon'], 'name': tags['name'],
            'names': list(dict.fromkeys([tags['name']] + [tags[k] for k in ['name:fi', 'name:sv', 'name:en', 'alt_name'] if k in tags])),
            'category': 'medical' if tags.get('amenity') in ['hospital','clinic','pharmacy'] else
                        'food' if tags.get('amenity') in ['restaurant','cafe'] else 'landmark'})
    for feature in features:
        if feature['kind'] == 'place' and feature['name']:
            manifest['pois'].append({'id': 'place:'+feature['name'],
                'lat': feature['points'][0][0], 'lon': feature['points'][0][1],
                'name': feature['name'], 'names': [feature['name']], 'category': 'settlement'})

    for z in range(10, 17):
        region = BOUNDS if z <= 14 else DETAIL
        left, top = project(region[3], region[0], z)
        right, bottom = project(region[1], region[2], z)
        x0,y0,x1,y1 = int(left//256),int(top//256),int(right//256),int(bottom//256)
        buckets = defaultdict(list)
        for feature in features:
            if feature['kind'] == 'place': continue
            points = [project(*p, z) for p in feature['points']]
            for x in range(max(x0,int(min(p[0] for p in points)//256)),min(x1,int(max(p[0] for p in points)//256))+1):
                for y in range(max(y0,int(min(p[1] for p in points)//256)),min(y1,int(max(p[1] for p in points)//256))+1):
                    buckets[x,y].append((feature['kind'], points))
        projected_land = [([project(lat,lon,z) for lon,lat in p.exterior.coords],
                           [[project(lat,lon,z) for lon,lat in ring.coords] for ring in p.interiors])
                          for p in sorted(land, key=lambda p: -p.area)]
        for x in range(x0,x1+1):
            for y in range(y0,y1+1):
                image = Image.new('RGB',(256,256),'#a9d5e2'); draw=ImageDraw.Draw(image)
                local=lambda points:[(a-x*256,b-y*256) for a,b in points]
                for exterior, holes in projected_land:
                    draw.polygon(local(exterior),fill='#f7f3df')
                    for hole in holes:draw.polygon(local(hole),fill='#a9d5e2')
                for kind,points in sorted(buckets[x,y],key=lambda row:0 if row[0] in ['water','park'] else 1):
                    if kind in ['water','park'] and len(points)>=4:
                        draw.polygon(local(points),fill='#a9d5e2' if kind=='water' else '#bed4ae')
                    else:
                        major=kind in ['motorway','trunk','primary','secondary']
                        width=max(1,z-11) if major else max(1,(z-12)//2)
                        draw.line(local(points),fill='#cbbd9a',width=width+2)
                        draw.line(local(points),fill='#edc87d' if major else '#fffdf7',width=width)
                array=np.asarray(image).astype(np.uint16)
                raw=((array[:,:,0]>>3)<<11)|((array[:,:,1]>>2)<<5)|(array[:,:,2]>>3)
                name=f'{z}-{x}-{y}.rgb565';(OUT/name).write_bytes(raw.astype('<u2').tobytes())
                manifest['tiles'].append({'z':z,'x':x,'y':y,'file':name})
        print('zoom',z,'tiles',(x1-x0+1)*(y1-y0+1),flush=True)
    (OUT/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False),encoding='utf8')
    print('Total',len(manifest['tiles']),'tiles',len(manifest['pois']),'POIs;',len(land),'coastal land faces',flush=True)


if __name__ == '__main__':
    main()
