#!/usr/bin/env bash
# Kept as a compatibility entry; use the existing repository sources directly.
set -euo pipefail
entry=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
storage=${STORAGE_STACK_ROOT:-$(cd "$entry/../.." && pwd)}
python3 "$storage/scripts/storage_manifest.py" --include-flags
python3 "$storage/scripts/storage_manifest.py" --field bridge_source
echo '依赖检查通过；使用当前公共接口与集成源码，无需复制 vendor 或应用旧补丁。'
