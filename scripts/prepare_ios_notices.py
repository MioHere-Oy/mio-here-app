"""Preserve CocoaPods acknowledgements for the offline iOS notices page."""
import argparse
import hashlib
import json
import plistlib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def prepare(acknowledgements: Path, lock: Path, flutter_license: Path, output: Path):
    raw = acknowledgements.read_bytes()
    lock_bytes = lock.read_bytes()
    flutter_text = flutter_license.read_text(encoding="utf-8")
    if "Copyright 2014 The Flutter Authors" not in flutter_text:
        raise ValueError("Supply the complete official Flutter SDK license")
    section = lock_bytes.decode("utf-8").split("DEPENDENCIES:", 1)[0]
    versions = {}
    for name, version in re.findall(r"^  - ([^\s(]+) \(([^)]+)\)", section, re.M):
        root = name.split("/")[0]
        if root in versions and versions[root] != version:
            raise ValueError("Conflicting Pod versions: " + root)
        versions[root] = version
    if not versions:
        raise ValueError("No resolved Pods in lock file")
    entries = []
    covered = set()
    for item in plistlib.loads(raw)["PreferenceSpecifiers"]:
        title = item.get("Title", "")
        if not title or title == "Acknowledgements":
            continue
        text = item.get("FooterText", "")
        if not text or title not in versions or title in covered:
            raise ValueError("Missing or ambiguous native notice: " + title)
        covered.add(title)
        # This Pod has only a reference to Flutter's BSD license, not its text.
        if title == "integration_test":
            text += "\n\n" + flutter_text
        entries.append({"name": f"iOS — {title} {versions[title]}", "text": text})
    if "Flutter" in versions and "Flutter" not in covered:
        covered.add("Flutter")
        entries.append({"name": "iOS — Flutter engine", "text": flutter_text})
    if set(versions) != covered:
        raise ValueError("Uncovered Pods: " + repr(sorted(set(versions) - covered)))
    entries.sort(key=lambda row: row["name"].lower())
    output.parent.mkdir(parents=True, exist_ok=True)
    encoded = (json.dumps(entries, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    output.write_bytes(encoded)
    metadata = {
        "source": "CocoaPods generated Pods-Runner acknowledgements, all resolved Pods covered",
        "acknowledgements_sha256": hashlib.sha256(raw).hexdigest(),
        "podfile_lock_sha256": hashlib.sha256(lock_bytes).hexdigest(),
        "flutter_license_source": "https://github.com/flutter/flutter/blob/3.41.2/LICENSE",
        "flutter_license_sha256": hashlib.sha256(flutter_text.encode("utf-8")).hexdigest(),
        "output_sha256": hashlib.sha256(encoded).hexdigest(),
        "components": len(entries),
        "pod_versions": versions,
    }
    output.with_suffix(".SOURCE.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    return len(entries)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--acknowledgements", type=Path, required=True)
    parser.add_argument("--lock", type=Path, required=True)
    parser.add_argument("--flutter-license", type=Path, required=True)
    parser.add_argument("--output", type=Path, default=ROOT / "assets/legal/ios-notices.json")
    args = parser.parse_args()
    print("Preserved iOS native notices:", prepare(
        args.acknowledgements, args.lock, args.flutter_license, args.output
    ))
