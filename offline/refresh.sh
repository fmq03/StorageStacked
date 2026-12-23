#!/usr/bin/env bash
# Rebuild the phase-II delivery from the previous offline image and this checkout.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
base=zhongxing-storagestacked:offline-20261022
image=zhongxing-storagestacked:offline-20261223
root=/home/hy258/hy/zhongxing
build="ss-prepare-$$"
clean="ss-flatten-$$"
staging="$image-build-$$"
if docker image inspect "$image" >/dev/null 2>&1; then
    echo "已存在 $image，请保留原有版本并改用新的镜像标签。" >&2
    exit 1
fi
mkdir -p offline/.build
work=$(mktemp -d "$PWD/offline/.build/refresh.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
# Paths are relative to this repository. Avoid passing ignored host files to Docker.
git diff --quiet HEAD -- '*StorageStacked/*' offline/entrypoint.py offline/docker-compat-entrypoint.py
git -c core.quotepath=false diff --name-only --no-renames fea18107 HEAD -- '*StorageStacked/*' |
    grep -vE '\.md$' >"$work/runtime.list"
[[ $(wc -l <"$work/runtime.list") == 20 ]]
while IFS= read -r name; do
    [[ $name == coralnpu_StorageStacked/* && -f $name ]]
    cp -p --parents -- "$name" "$work"
done <"$work/runtime.list"
cp offline/refresh-runtime.sh "$work/"
if [[ -n ${STORAGE_BUILT_CONTAINER:-} ]]; then
    # Resume a successful compile. Check the actual runtime sources below.
    build=$STORAGE_BUILT_CONTAINER
else
    timeout -k 30 10800 docker run --name "$build" --network=none --pull=never \
        --memory=108g --memory-swap=108g --cpus=25 --entrypoint bash \
        --mount "type=bind,source=$work,target=/update,readonly" \
        "$base" /update/refresh-runtime.sh </dev/null
fi
[[ $(docker inspect -f '{{.State.Status}} {{.State.ExitCode}} {{.Config.Image}}' "$build") == "exited 0 $base" ]]
git -c core.quotepath=false diff --no-renames --diff-filter=D --name-only fea18107 HEAD \
    -- '*StorageStacked/*.md' >"$work/removed.list"
mkdir -p "$work/docs"
git archive HEAD -- README.md doc accept.sh '*StorageStacked/*.md' | tar -x -C "$work/docs"
cp offline/{entrypoint.py,docker-compat-entrypoint.py} "$work/"
python3 - "$work/SOURCE_VERSIONS.json" <<'PY'
import json, subprocess, sys
from pathlib import Path
commit = subprocess.check_output(['git','rev-parse','--short=12','HEAD'],text=True).strip()
Path(sys.argv[1]).write_text(json.dumps(dict(repository='https://github.com/fmq03/StorageStacked',
    workspace_commit=commit, base_image='offline-20261022', release='offline-20261223',
    offline=True, coralnpu_variants=15),indent=2)+'\n')
PY
docker commit "$build" "$staging" >/dev/null
timeout -k 15 1200 docker run --network=none --pull=never --name "$clean" --memory=8g \
    --mount "type=bind,source=$work,target=/update,readonly" --entrypoint bash "$staging" -euc '
test "$PWD" = "$STORAGE_WORKSPACE"
while IFS= read -r name; do cmp -- "$name" "/update/$name"; done </update/runtime.list
test "$(find coralnpu_StorageStacked/coralnpu/.cache/build/rtl -name "libcoralnpu-*.so" | wc -l)" = 15
bash /opt/storagestacked/clean-runtime-state.sh
rm -rf markdown offline doc /var/lib/apt/lists/* /var/cache/apt/archives/*.deb
rm -f /root/.bash_history /root/.viminfo /root/.wget-hsts /var/log/{dpkg,alternatives}.log
rm -rf /var/log/apt/* /opt/storagestacked/system-tools /tmp/* /tmp/.[!.]*
for cache in vortex_StorageStacked/third_party/.cache coralnpu_StorageStacked/coralnpu/.cache; do
    rm -rf "$cache"/tools/{mamba/pkgs,tmp/*,cache/*} "$cache/validation"
done
rm -rf coralnpu_StorageStacked/coralnpu/.cache/build/{link-16-24-1-40,link-8-24-1-40}
rm -rf {vortex,coralnpu}_StorageStacked/user/*/result axi_StorageStacked/results
while IFS= read -r name; do
    [[ $name == *_StorageStacked/*.md && $name != *..* ]]
    rm -f -- "$name"
done </update/removed.list
cp -r /update/docs/. .
cp /update/SOURCE_VERSIONS.json .
cp /update/{entrypoint.py,docker-compat-entrypoint.py} /opt/storagestacked/
test -x /usr/local/bin/python3
test -x /usr/bin/timeout
test -d /results
' </dev/null
# Keep the installed toolchains and compiled models in a single layer.
timeout 2400 docker export "$clean" | timeout 2500 docker import \
    --change "ENV STORAGE_WORKSPACE=$root SS_OFFLINE=1 PYTHONDONTWRITEBYTECODE=1 LANG=C.UTF-8 LC_ALL=C.UTF-8" \
    --change "WORKDIR $root" \
    --change 'ENTRYPOINT ["/usr/local/bin/python3","/opt/storagestacked/docker-compat-entrypoint.py"]' \
    --change 'CMD ["all"]' - "$image" >/dev/null
docker rm "$clean" >/dev/null
docker image rm "$staging" >/dev/null
if [[ -z ${STORAGE_BUILT_CONTAINER:-} ]]; then docker rm "$build" >/dev/null; fi
docker image inspect "$image" --format 'Architecture {{.Architecture}} · {{.Size}} bytes'
