#!/usr/bin/env bash
set -euo pipefail
# This runs in a new container after the build container has exited.
# Its private Bazel processes are gone; keep compiled outputs and repositories.
[[ -f /.dockerenv && -n ${STORAGE_WORKSPACE:-} && $PWD == "$STORAGE_WORKSPACE" ]] || {
  echo '只能在制作容器的项目根目录清理运行状态。' >&2; exit 1;
}
cache=$STORAGE_WORKSPACE/coralnpu_StorageStacked/coralnpu/.cache/tools/bazel
find "$cache" -mindepth 2 -maxdepth 2 \
  -type d \( -name server -o -name bazel-workers -o -name sandbox \) -exec rm -rf {} +
rm -rf -- "$STORAGE_WORKSPACE"/{vortex,coralnpu}_StorageStacked/user/*/result
for state in "$STORAGE_WORKSPACE"/{vortex_StorageStacked/third_party,coralnpu_StorageStacked/coralnpu}/.cache; do
  rm -f -- "$state"/*.log
  rm -rf -- "$state"/tools/{tmp,cache,mamba/pkgs}
done
printf 'Bazel 临时服务、worker 和 sandbox 状态已清理。\n'
