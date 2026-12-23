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
if [[ -n ${STORAGE_STAGING_IMAGE:-} ]]; then
    staging=$STORAGE_STAGING_IMAGE
    [[ $staging == "$image-build-"* ]]
else
    docker commit "$build" "$staging" >/dev/null
fi
timeout -k 15 1200 docker run --network=none --pull=never --name "$clean" --memory=8g \
    --mount "type=bind,source=$work,target=/update,readonly" --entrypoint bash "$staging" -euc '
test "$PWD" = "$STORAGE_WORKSPACE"
while IFS= read -r name; do cmp -- "$name" "/update/$name"; done </update/runtime.list
rtl=coralnpu_StorageStacked/coralnpu/.cache/build/rtl
# Remove obsolete copies from the old per-variant directories only.
rm -f "$rtl"/*/libcoralnpu-native.so "$rtl"/*/i*-d*-l0*.so
test "$(find "$rtl" -name "libcoralnpu-i*-d*-l0*.so" | wc -l)" = 15
for dir in "$rtl"/i*-d*-l0*; do
    test -s "$dir/libcoralnpu-${dir##*/}.so"
done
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
# Bazel copies the Verilator outputs into separate read-only input trees.
# Preserve both directory layouts while storing each identical source only once.
python3 - <<"PY"
import filecmp, os
from pathlib import Path
root = Path("coralnpu_StorageStacked/coralnpu/bazel-bin/native")
trees = sorted(root.glob("i*-d*-l0*_rtl_cc-gen"))
assert len(trees) == 15, len(trees)
count = saved = 0
for tree in trees:
    for suffix in ("_cpp", "_h"):
        copies = tree.with_name(tree.name[:-4] + suffix)
        for copy in copies.iterdir():
            original = tree / copy.name
            if copy.is_symlink() or not original.is_file() or original.is_symlink():
                continue
            a, b = copy.stat(), original.stat()
            if a.st_mode != b.st_mode or a.st_mode & 0o222 or a.st_size != b.st_size:
                continue
            if not copy.samefile(original) and filecmp.cmp(copy, original, shallow=False):
                link = copy.with_name(copy.name + ".alias")
                os.link(original, link)
                os.replace(link, copy)
                count += 1
                saved += b.st_size
print("Shared Verilator files:", count, "bytes:", saved)
PY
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
if [[ -z ${STORAGE_STAGING_IMAGE:-} ]]; then docker image rm "$staging" >/dev/null; fi
if [[ -z ${STORAGE_BUILT_CONTAINER:-} ]]; then docker rm "$build" >/dev/null; fi
docker image inspect "$image" --format 'Architecture {{.Architecture}} · {{.Size}} bytes'
