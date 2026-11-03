"""Optional targets must not become dependencies of unrelated path queries."""
import json
from pathlib import Path
import tempfile
import unittest
from storage_manifest import load


class ManifestTest(unittest.TestCase):
    def test_selected_paths_fail_without_requiring_unselected_targets(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            (root / 'present').mkdir()
            (root / 'storage_manifest.json').write_text(json.dumps({
                'version': 1, 'memsim_source': 'present', 'bridge_source': 'absent',
                'python_path': ['present'],
                'sources': {'selected': ['present'], 'optional': ['absent']}}))
            paths = load(root)
            self.assertEqual(paths['memsim_source'], root / 'present')
            self.assertEqual(paths['python_path'], [root / 'present'])
            self.assertEqual(paths['sources']['selected'], [root / 'present'])
            with self.assertRaisesRegex(ValueError, 'Missing storage path'):
                paths['bridge_source']
            with self.assertRaisesRegex(ValueError, 'Missing storage path'):
                paths['sources']['optional']
