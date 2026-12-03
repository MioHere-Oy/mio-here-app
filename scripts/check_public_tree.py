"""Reject private material in the Git-visible release surface, including forced adds."""
import argparse
import hashlib
from pathlib import Path, PurePosixPath
import re
import subprocess

BLOCKED_TOP = {'hardware', 'outputs', 'logs', 'private', '.private', '.dart_tool', '.build', '.pio', '.codex-build'}
BLOCKED_EXT = {'.sldprt', '.sldasm', '.step', '.stp', '.kicad_pcb', '.kicad_sch', '.dwg', '.dxf',
               '.miohere-recovery', '.ihmf', '.ihmr', '.sqlite', '.sqlite3', '.db', '.key', '.pem',
               '.pfx', '.p12', '.jks', '.keystore', '.log', '.apk', '.aab', '.zip', '.uf2', '.elf',
               '.docx', '.xlsx', '.o', '.obj', '.bin', '.stl', '.slddrw', '.iges', '.igs',
               '.3mf', '.f3d', '.gbr', '.drl', '.pcbdoc', '.schdoc', '.mp4', '.webm',
               '.dmp', '.dump', '.exe', '.dll', '.so', '.a'}
TEST_ONLY_PEM = {
    'test/fixtures/miohere-transport-TEST-ONLY-cert.pem': '5b52c7952e9ef9ebe9e58213e27cb0a77fa59941aab71c2528a2ce35eb7e0729',
    'test/fixtures/miohere-transport-TEST-ONLY-key.pem': 'acdc451b4769e8eac396d137140b8c99e3325d03ffb41d6bfe3b36f8e68be4c1',
}
ALLOWED_ROOT_FILES = {'README.md', 'README.zh-CN.md', 'LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES.md',
                      'CONTRIBUTING.md', 'SECURITY.md', 'CHANGELOG.md', '.gitignore', '.gitattributes',
                      '.editorconfig', '.clang-format', '.metadata', 'pubspec.yaml', 'pubspec.lock',
                      'analysis_options.yaml', 'platformio.ini'}
ALLOWED_DIRS = {'lib', 'android', 'ios', 'assets', 'third_party', 'scripts', 'test', 'tests', 'tool',
                'tools', 'integration_test', 'config', 'docs', '.github', '.githooks', 'licenses', 'boards', 'platform', 'firmware'}
PATTERNS = {
    'private-key PEM': re.compile(r'^-----BEGIN (?:RSA |EC |OPENSSH |ENCRYPTED )?PRIVATE KEY-----', re.M),
    'personal home path': re.compile(r'[A-Za-z]:[/\\]+Users[/\\]+[A-Za-z0-9_. -]+[/\\]'),
    'access token': re.compile(r'\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,}|AKIA[A-Z0-9]{16})\b'),
    'literal secret seed': re.compile(r'''(?i)["'](?:device_seed|network_seed|schedule_seed|signing_seed|private_key)["']\s*:\s*["'][0-9a-f]{64,}["']'''),
}
AGENT_DOCUMENT = re.compile(r'(?i)(?:agents?|claude|gemini|skill|copilot)(?:[._-].*)?\.md$')
AGENT_DIRECTORIES = {'.codex', '.claude', '.cursor', '.continue', '.agent', '.agents', '.gitnexus', '.codegraph'}


def inspect(root):
    names = subprocess.check_output(['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard'], cwd=root)
    paths = sorted(set(name.decode('utf-8') for name in names.split(b'\0') if name))
    failures = []
    for name in paths:
        relative = PurePosixPath(name)
        path = root / name
        if not path.exists():
            continue
        reason = None
        if (AGENT_DOCUMENT.fullmatch(relative.name) or relative.name.lower().endswith('.instructions.md')
                or relative.name.lower() in {'.mcp.json', 'mcp.json', 'claude_desktop_config.json'}
                or any(part.lower() in AGENT_DIRECTORIES for part in relative.parts)):
            reason = 'local agent instructions or configuration'
        elif relative.parts[0].lower() in BLOCKED_TOP:
            reason = 'private/generated directory'
        elif len(relative.parts) == 1 and name not in ALLOWED_ROOT_FILES:
            reason = 'unreviewed root file'
        elif len(relative.parts) > 1 and relative.parts[0] not in ALLOWED_DIRS:
            reason = 'unreviewed source directory'
        elif path.is_symlink():
            reason = 'symlink requires explicit release review'
        elif name in TEST_ONLY_PEM:
            if hashlib.sha256(path.read_bytes()).hexdigest() != TEST_ONLY_PEM[name]:
                reason = 'changed public TEST ONLY certificate/key'
            else:
                continue
        elif path.suffix.lower() in BLOCKED_EXT:
            reason = 'private/artifact file type'
        elif path.suffix.lower() in {'.png', '.jpg', '.jpeg', '.webp', '.gif', '.bmp'} and not name.startswith(
                ('assets/branding/', 'assets/icons/', 'android/app/src/main/res/', 'ios/Runner/Assets.xcassets/')):
            reason = 'unreviewed image or screenshot'
        elif path.suffix.lower() == '.pdf' and name != 'ios/Runner/Assets.xcassets/MioHereLaunch.imageset/miohere-launch.pdf':
            reason = 'unreviewed document or drawing'
        elif path.name == 'key.properties' or (path.name.startswith('.env') and path.name != '.env.example') or path.name.endswith('.local.json'):
            reason = 'local secret configuration'
        if reason:
            failures.append((name, reason))
            continue
        # Binary resources and upstream notices are reviewed separately. Do not
        # print matching contents: a scanner must not disclose a found secret.
        if path.stat().st_size > 2_000_000 or relative.parts[0] in {'licenses', 'third_party'}:
            continue
        try:
            text = path.read_text(encoding='utf-8')
        except UnicodeError:
            continue
        for label, pattern in PATTERNS.items():
            if pattern.search(text):
                failures.append((name, label))
    return paths, failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    paths, failures = inspect(args.root.resolve())
    for path, reason in failures:
        print(f'REJECT {path}: {reason}')
    print(f'Checked {len(paths)} Git-visible files; {len(failures)} prohibited entries.')
    return 1 if failures else 0


if __name__ == '__main__':
    raise SystemExit(main())
