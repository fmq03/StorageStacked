"""Storage-chain artifact policy; platform wrappers add their own artifacts."""
import json
from storage_manifest import load


def policy(**extensions):
    values = json.loads(load()['result_policy'].read_text())
    for key, names in extensions.items():
        if key not in values:
            raise ValueError('Unknown result policy field: ' + key)
        values[key] = list(dict.fromkeys([*values[key], *names]))
    return values
