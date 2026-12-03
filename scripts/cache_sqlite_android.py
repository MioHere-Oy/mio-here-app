"""Prefetch pinned SQLite hook assets with package-provided SHA-256 checks."""
import concurrent.futures
import hashlib
from pathlib import Path
import re
import urllib.request
from urllib.parse import urlparse
import json

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / '.dart_tool/package_config.json'
package = next(item for item in json.loads(CONFIG.read_text(encoding='utf-8'))['packages'] if item['name']=='sqlite3')
uri = urlparse(package['rootUri'])
PACKAGE = (Path(urllib.request.url2pathname(uri.path)) if uri.scheme=='file'
           else (CONFIG.parent/package['rootUri']).resolve())
HASHES = dict(re.findall(r"'([^']+)': '([0-9a-f]{64})'", (PACKAGE / 'lib/src/hook/asset_hashes.dart').read_text()))
def fetch(arch):
    name = f'libsqlite3.{arch}.android.so'
    expected = HASHES[name]
    destination = ROOT / f'.dart_tool/hooks_runner/shared/sqlite3/build/download-{expected[:8]}/libsqlite3.so'
    if destination.exists() and hashlib.sha256(destination.read_bytes()).hexdigest() == expected:
        return str(destination)
    url = f'https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.5.2/{name}'
    with urllib.request.urlopen(url, timeout=40) as response:
        binary = response.read()
    if hashlib.sha256(binary).hexdigest() != expected:
        raise ValueError(f'SHA-256 mismatch: {name}')
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(binary)
    return f'{name}: {len(binary)} bytes, verified'

if __name__ == '__main__':
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        for result in pool.map(fetch,['arm','arm64','x64']):
            print(result, flush=True)
