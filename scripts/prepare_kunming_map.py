"""Prepare a bounded OSM vector extract; no tile-server bulk downloads."""
import json
from pathlib import Path
import urllib.request
import urllib.parse

ROOT = Path(__file__).resolve().parents[1]
BOUNDS = [102.40, 24.70, 103.10, 25.35]
QUERY = '''[out:json][timeout:45];(
way["highway"~"^(motorway|trunk|primary|secondary|tertiary|residential|unclassified|living_street|service|pedestrian)$"](24.70,102.40,25.35,103.10);
way["natural"="water"](24.70,102.40,25.35,103.10);
way["leisure"="park"](24.70,102.40,25.35,103.10);
node["place"~"^(city|town|suburb)$"](24.70,102.40,25.35,103.10);
);out geom;'''

def main():
    cache = ROOT / '.dart_tool/kunming-osm.json'
    if not cache.exists():
        failure = None
        for endpoint in ['https://overpass.private.coffee/api/interpreter',
                         'https://overpass-api.de/api/interpreter']:
            try:
                request = urllib.request.Request(endpoint + '?' + urllib.parse.urlencode({'data': QUERY}),
                    headers={'User-Agent': 'MioHere-offline-map-preparation/0.3'})
                with urllib.request.urlopen(request, timeout=60) as response:
                    content = response.read(64 * 1024 * 1024)
                data = json.loads(content)
                if data.get('remark') or not data.get('elements'):
                    raise ValueError('Incomplete Overpass response')
                cache.write_bytes(content)
                break
            except Exception as error:
                failure = error
        else:
            raise RuntimeError(f'Could not fetch map: {failure}')
    raw = json.loads(cache.read_bytes())
    features = []
    for item in raw['elements']:
        tags = item.get('tags', {})
        name = tags.get('name', '')
        if item['type'] == 'node':
            features.append({'kind': 'place', 'name': name,
                             'points': [[item['lat'], item['lon']]]})
            continue
        points = [[round(p['lat'], 5), round(p['lon'], 5)]
                  for p in item.get('geometry', []) if 'lat' in p and 'lon' in p]
        if len(points) < 2:
            continue
        kind = tags.get('highway') or ('water' if tags.get('natural') == 'water' else 'park')
        features.append({'kind': kind, 'name': name, 'points': points})
    output = {'schema': 1, 'name': '昆明主城区 · Kunming', 'bounds': BOUNDS,
              'attribution': '© OpenStreetMap contributors · ODbL 1.0',
              'source': 'https://www.openstreetmap.org/copyright',
              'timestamp': raw.get('osm3s', {}).get('timestamp_osm_base', ''),
              'features': features}
    target = ROOT / 'assets/maps/kunming.json'
    target.write_text(json.dumps(output, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
    print(f'{target}: {len(features)} features, {target.stat().st_size} bytes', flush=True)

if __name__ == '__main__':
    main()
