"""Layout instances do not affect each other and route conflicts are rejected."""
import unittest
from pathlib import Path
import tempfile
from result_core import Layout

class LayoutTest(unittest.TestCase):
    def test_caller_policy_roundtrips_custom_artifacts(self):
        layout = Layout({'samples.bin': 'traces/device/samples.bin'},
                        config_names=('device.cfg',), trace_layers=('device',),
                        view_names=('viewer_data',), check_names=('audit',))
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            original = {'samples.bin': b'\x00\xff\x10', 'device.cfg': b'original config',
                        'viewer_data/chunk.js': b'original view', 'audit/report.txt': b'original audit'}
            for artifact, data in original.items():
                target = root / artifact
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
            layout.organize(root)
            self.assertEqual(layout.artifact(root, 'samples.bin').read_bytes(), original['samples.bin'])
            self.assertTrue((root / 'config/device.cfg').is_file())
            self.assertTrue((root / 'views/viewer_data/chunk.js').is_file())
            self.assertTrue((root / 'checks/audit/report.txt').is_file())
            layout.unpack(root)
            for artifact, data in original.items():
                self.assertEqual((root / artifact).read_bytes(), data)

    def test_conflicting_routes_are_rejected(self):
        with self.assertRaisesRegex(ValueError, 'Conflicting result route'):
            Layout.merged({'config.ini': 'config/config.ini'},
                          {'config.ini': 'traces/vortex/config.ini'})

    def test_instance_routes_are_isolated(self):
        first = Layout({'requests.csv': 'traces/first/requests.csv'})
        second = Layout({'requests.csv': 'traces/second/requests.csv'})
        self.assertEqual(str(first.location('requests.csv')), 'traces/first/requests.csv')
        self.assertEqual(str(second.location('requests.csv')), 'traces/second/requests.csv')
