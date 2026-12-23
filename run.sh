#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
tag=${STORAGE_RELEASE_TAG:-offline-20261223}
[[ $tag =~ ^offline-[0-9]{8}(-[A-Za-z0-9._-]+)?$ ]] || { echo '交付版本名称无效。' >&2; exit 2; }
bundle=$root/downloads/zhongxing-storagestacked-$tag
export STORAGE_IMAGE=${STORAGE_IMAGE:-zhongxing-storagestacked:$tag}
export STORAGE_ARCHIVE=${STORAGE_ARCHIVE:-$bundle/zhongxing-storagestacked-offline.tar.gz}
export STORAGE_RESULTS_DIR=${STORAGE_RESULTS_DIR:-$root/results}
exec bash "$root/offline/run.sh" "$@"
