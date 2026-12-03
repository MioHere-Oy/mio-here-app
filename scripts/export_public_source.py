"""Export only the checked Git-visible source surface; never zip the work folder."""
import argparse
import hashlib
import json
from pathlib import Path
import zipfile
from check_public_tree import inspect


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    target = args.output.expanduser().resolve()
    if target.is_relative_to(root) or target.exists():
        parser.error('Choose a new output file outside the checkout')
    paths, failures = inspect(root)
    if failures:
        for path, reason in failures:
            print(f'REJECT {path}: {reason}')
        raise SystemExit('Public-tree check failed; no archive created')
    manifest = {}
    target.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for name in paths:
            path = root / name
            if path.is_file():
                data = path.read_bytes()
                manifest[name] = hashlib.sha256(data).hexdigest()
                info = zipfile.ZipInfo(name)
                info.create_system = 3
                mode = 0o100755 if name in {'.githooks/pre-commit', 'android/gradlew'} else 0o100644
                info.external_attr = mode << 16
                info.compress_type = zipfile.ZIP_DEFLATED
                archive.writestr(info, data)
    with zipfile.ZipFile(target) as archive:
        assert archive.testzip() is None
        assert set(archive.namelist()) == set(manifest)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    target.with_suffix('.zip.manifest.json').write_text(json.dumps(manifest, indent=2)+'\n', encoding='utf-8')
    target.with_suffix('.zip.sha256').write_text(digest+'  '+target.name+'\n', encoding='ascii')
    print(f'Exported {len(manifest)} checked public files; SHA256 {digest}')


if __name__ == '__main__':
    main()
