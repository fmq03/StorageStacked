#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
context=$root/offline/.build/context
image=${STORAGE_IMAGE:-zhongxing-storagestacked:offline-20261223}
base=${STORAGE_BASE_IMAGE:-ubuntu:20.04}
docker image inspect "$base" >/dev/null
coral="$root/coralnpu_StorageStacked/coralnpu"
if [[ ! -d $coral/bazel-bin || ! -x $root/vortex_StorageStacked/third_party/gem5/build/AXI/gem5.opt ||
      ! -x $root/vortex_StorageStacked/third_party/gem5/build/AXI_ARM/gem5.opt ]]; then
  echo '完整构建需要在本地预备两种 ISA 的 gem5 和 NPU 依赖缓存。使用上一版镜像更新请执行 bash offline/refresh.sh。' >&2
  exit 1
fi
# Reuse only the Bazel output base selected by this checkout and its shared repositories.
output=$(realpath -- "$coral/bazel-bin")
cache="$coral/.cache/tools/bazel"
[[ $output == "$cache/"*/execroot/* ]] || { echo 'bazel-bin 未指向本项目的本地缓存。' >&2; exit 1; }
active=${output#"$cache/"}
active=${active%%/*}
mkdir -p "$context/workspace"
# Keep sources, installed tools and reusable build caches. Drop historical runs,
# repository metadata, the obsolete Bazel workspace and transient server state.
for project in axi_StorageStacked vortex_StorageStacked coralnpu_StorageStacked doc; do
  rsync -aH --delete --delete-excluded --link-dest="$root/$project" \
    --exclude='.git' --exclude='/公共说明/阶段二演示/' --exclude='__pycache__' --exclude='*.pyc' \
    --exclude='/build/Testing/' --exclude='/results/' --exclude='/validation/' \
    --exclude='/user/*/result/' --exclude='/.cache/' \
    --exclude='/third_party/.cache/tutorial*/' --exclude='/third_party/.cache/validation/' \
    --exclude='/coralnpu/.cache/validation/' --exclude='/coralnpu/validation/' \
    --include="/coralnpu/.cache/tools/bazel/$active/" \
    --include='/coralnpu/.cache/tools/bazel/cache/' --include='/coralnpu/.cache/tools/bazel/install/' \
    --exclude='/coralnpu/.cache/tools/bazel/*/' \
    --exclude='/coralnpu/.cache/*.log' --exclude='/third_party/.cache/*.log' \
    --exclude='/coralnpu/replay_pid*.log' --exclude='/coralnpu/hs_err_pid*.log' \
    --exclude='/coralnpu/.cache/tools/llm-training/' \
    --exclude='**/tools/mamba/pkgs/' --exclude='**/tools/tmp/' --exclude='**/tools/cache/' \
    --exclude='**/bazel/*/server/' --exclude='**/bazel/*/sandbox/' --exclude='**/bazel/*/bazel-workers/' \
    "$root/$project/" "$context/workspace/$project/"
done
# The generated context may still contain documentation from the former layout.
rm -rf -- "$context/workspace/markdown"
cp "$root/README.md" "$root/accept.sh" "$context/workspace/"
mkdir -p "$context/workspace/offline"
cp "$root/offline/README.md" "$context/workspace/offline/README.md"
python3 - "$root" "$context/workspace/SOURCE_VERSIONS.json" <<'PY'
import datetime,json,subprocess,sys
from pathlib import Path
root=Path(sys.argv[1]); projects={}
for p in ('axi_StorageStacked','vortex_StorageStacked','coralnpu_StorageStacked'):
    commit=subprocess.check_output(['git','-C',str(root/p),'rev-parse','HEAD'],text=True).strip()
    status=subprocess.check_output(['git','-C',str(root/p),'status','--porcelain','--','.'],text=True)
    projects[p]={'commit':commit,'working_tree_changes':status.splitlines()}
workspace_commit=subprocess.check_output(['git','-C',str(root),'rev-parse','HEAD'],text=True).strip()
workspace_changes=subprocess.check_output(['git','-C',str(root),'status','--porcelain'],text=True).splitlines()
Path(sys.argv[2]).write_text(json.dumps({'created_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'repository':'https://github.com/fmq03/StorageStacked','workspace_commit':workspace_commit,'workspace_changes':workspace_changes,'projects':projects},ensure_ascii=False,indent=2)+'\n')
PY
cp "$root/offline/Dockerfile" "$root/offline/entrypoint.py" "$root/offline/docker-compat-entrypoint.py" "$root/offline/prepare.sh" "$root/offline/fix-native-cache.sh" "$root/offline/clean-runtime-state.sh" "$context/"
mkdir -p "$context/system-tools"
cp "$root"/offline/system-tools/*.deb "$context/system-tools/"
# One archive avoids the legacy builder's quadratic per-file COPY lookup.
tar --owner=0 --group=0 -C "$context/workspace" -cf "$context/workspace.tar.part" .
mv "$context/workspace.tar.part" "$context/workspace.tar"
printf 'workspace/\n*.part\n' > "$context/.dockerignore"
docker build --pull=false --network=none --build-arg "BASE_IMAGE=$base" --build-arg "WORKSPACE_ROOT=$root" -t "$image" "$context"
bash "$root/offline/finalize-image.sh" "$image"
printf '镜像完成：%s\n' "$image"
