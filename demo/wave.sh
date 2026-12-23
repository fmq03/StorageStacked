#!/usr/bin/env bash
# bash demo/wave.sh 结果目录 [npu-read|npu-write|gpu-write|cp-read] [--prepare] [--out 目录]
set -euo pipefail
if (( $# == 0 )); then
    echo '用法  bash demo/wave.sh 结果目录 [视图名] [--prepare] [--out 目录]' >&2
    exit 2
fi
result=$1
shift
exec python3 -B "$(dirname "$0")/inspect_run.py" "$result" --wave "$@"
