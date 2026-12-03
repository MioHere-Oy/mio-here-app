"""Release guard must reject force-added hardware/private files, not only ignore them."""
import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('guard', Path(__file__).with_name('check_public_tree.py'))
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)


class PublicTreeTest(unittest.TestCase):
    def test_forced_private_paths_are_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            subprocess.run(['git', 'init', '-q'], cwd=root, check=True)
            (root / '.gitignore').write_text('/hardware/\n/private/\n', encoding='utf-8')
            (root / 'README.md').write_text('Public source\n', encoding='utf-8')
            prohibited = ['hardware/enclosure.step', 'private/issuer.key', 'docs/screenshot.png',
                          'docs/AGENTS.md', 'docs/agent.local.md', '.github/check.instructions.md']
            for name in prohibited:
                path = root / name
                path.parent.mkdir(exist_ok=True)
                path.write_text('SYNTHETIC TEST ONLY\n', encoding='utf-8')
                subprocess.run(['git', 'add', '-f', name], cwd=root, check=True, capture_output=True)
            _, failures = guard.inspect(root)
            self.assertEqual({name for name, _ in failures}, set(prohibited))

    def test_clean_source_passes_and_realistic_key_header_is_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            subprocess.run(['git', 'init', '-q'], cwd=root, check=True)
            (root / 'README.md').write_text('Public source\n', encoding='utf-8')
            self.assertFalse(guard.inspect(root)[1])
            (root / 'config').mkdir()
            marker = '-' * 5 + 'BEGIN PRIVATE KEY' + '-' * 5
            (root / 'config/accidental.txt').write_text(marker + '\nSYNTHETIC\n', encoding='utf-8')
            self.assertEqual(guard.inspect(root)[1][0][1], 'private-key PEM')


if __name__ == '__main__':
    unittest.main()
