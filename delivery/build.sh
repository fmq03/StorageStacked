#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
context=$root/delivery/.build/context
image=${STORAGE_IMAGE:-zhongxing-storagestacked:offline-20261022}
base=${STORAGE_BASE_IMAGE:-ubuntu:20.04}
docker image inspect "$base" >/dev/null
mkdir -p "$context/workspace"
# Keep sources, installed tools and reusable build caches. Drop historical runs,
# repository metadata, the obsolete Bazel workspace and transient server state.
for project in axi_StorageStacked vortex_StorageStacked coralnpu_StorageStacked common integration docs components tools; do
  project_excludes=()
  if [[ $project == integration ]]; then
    project_excludes+=(--exclude='/tests/*/sim/' --exclude='/tests/*/build/' --exclude='/results/')
  fi
  rsync -aH --delete --delete-excluded --link-dest="$root/$project" \
    --exclude='.git' --exclude='__pycache__' --exclude='*.pyc' \
    --exclude='/build/Testing/' --exclude='/results/' --exclude='/validation/' \
    --exclude='/user/*/result/' --exclude='/.cache/' \
    --exclude='/third_party/.cache/tutorial*/' --exclude='/third_party/.cache/validation/' \
    --exclude='/coralnpu/.cache/validation/' \
    --exclude='/coralnpu/.cache/tools/bazel/e6929e4aa2b760202f0ef14aa832744d/' \
    --exclude='/coralnpu/.cache/tools/llm-training/' \
    --exclude='**/tools/tmp/' --exclude='**/tools/cache/' \
    --exclude='**/bazel/*/server/' --exclude='**/bazel/*/sandbox/' \
    "${project_excludes[@]}" "$root/$project/" "$context/workspace/$project/"
done
cp "$root/README.md" "$root/accept.sh" "$context/workspace/"
mkdir -p "$context/workspace/delivery"
cp "$root/delivery/README.md" "$context/workspace/delivery/README.md"
python3 - "$root" "$context/workspace/SOURCE_VERSIONS.json" <<'PY'
import datetime,json,subprocess,sys
from pathlib import Path
root=Path(sys.argv[1]); projects={}
for p in ('axi_StorageStacked','vortex_StorageStacked','coralnpu_StorageStacked'):
    commit=subprocess.check_output(['git','-C',str(root/p),'rev-parse','HEAD'],text=True).strip()
    status=subprocess.check_output(['git','-C',str(root/p),'status','--porcelain'],text=True)
    projects[p]={'commit':commit,'working_tree_changes':status.splitlines()}
workspace_commit=subprocess.check_output(['git','-C',str(root),'rev-parse','HEAD'],text=True).strip()
workspace_changes=subprocess.check_output(['git','-C',str(root),'status','--porcelain'],text=True).splitlines()
Path(sys.argv[2]).write_text(json.dumps({'created_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'workspace_root':str(root),'repository':'https://github.com/fmq03/StorageStacked','workspace_commit':workspace_commit,'workspace_changes':workspace_changes,'projects':projects},ensure_ascii=False,indent=2)+'\n')
PY
cp "$root/delivery/Dockerfile" "$root/delivery/entrypoint.py" "$root/delivery/docker-compat-entrypoint.py" "$root/delivery/prepare.sh" "$root/delivery/fix-native-cache.sh" "$root/delivery/clean-runtime-state.sh" "$context/"
mkdir -p "$context/system-tools"
cp "$root"/delivery/system-tools/*.deb "$context/system-tools/"
# One archive avoids the legacy builder's quadratic per-file COPY lookup.
tar --owner=0 --group=0 -C "$context/workspace" -cf "$context/workspace.tar.part" .
mv "$context/workspace.tar.part" "$context/workspace.tar"
printf 'workspace/\n*.part\n' > "$context/.dockerignore"
docker build --pull=false --network=none --build-arg "BASE_IMAGE=$base" --build-arg "WORKSPACE_ROOT=$root" -t "$image" "$context"
bash "$root/delivery/finalize-image.sh" "$image"
printf '镜像完成：%s\n' "$image"
