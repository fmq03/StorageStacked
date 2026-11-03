"""Resolve the storage project's shared source and checker path manifest."""
from collections.abc import Mapping
import argparse
import json
import os
from pathlib import Path
import shlex

class _Paths(Mapping):
    """Resolve and validate only the fields a selected target actually requests."""
    def __init__(self, root, raw):
        self.root, self.raw, self.cache = root, raw, {}

    def __iter__(self):
        return iter(self.raw)

    def __len__(self):
        return len(self.raw)

    def __getitem__(self, key):
        if key not in self.cache:
            value = self.raw[key]
            if isinstance(value, dict):
                resolved = _Paths(self.root, value)
            elif isinstance(value, list):
                resolved = [self.path(p) for p in value]
            elif key == 'version':
                resolved = value
            else:
                resolved = self.path(value)
            self.cache[key] = resolved
        return self.cache[key]

    def path(self, value):
        path = (self.root / value).resolve()
        if not path.exists():
            raise ValueError('Missing storage path: ' + str(path))
        return path


def load(root=None):
    root = Path(root or Path(__file__).resolve().parents[1]).resolve()
    raw = json.loads((root / 'storage_manifest.json').read_text())
    if raw.get('version') != 1:
        raise ValueError('Unsupported storage manifest version')
    return _Paths(root, raw)

if __name__=='__main__':
    p=argparse.ArgumentParser();group=p.add_mutually_exclusive_group(required=True)
    group.add_argument('--field');group.add_argument('--pythonpath',action='store_true')
    group.add_argument('--include-flags',action='store_true');group.add_argument('--sources')
    a=p.parse_args();data=load()
    if a.field:print(data[a.field])
    elif a.pythonpath:print(os.pathsep.join(map(str,data['python_path'])))
    elif a.include_flags:print(' '.join('-I'+shlex.quote(str(p)) for p in data['include_dirs']))
    else:print(' '.join(shlex.quote(str(p)) for p in data['sources'][a.sources]))
