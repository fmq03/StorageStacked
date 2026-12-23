#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
image=${STORAGE_IMAGE:-zhongxing-storagestacked:offline-20261223}
archive=${STORAGE_ARCHIVE:-$here/zhongxing-storagestacked-offline.tar.gz}
memory=${STORAGE_MEMORY:-12g}
cpus=${STORAGE_CPUS:-6}
seconds=${STORAGE_TIMEOUT:-3600}
[[ $seconds =~ ^[1-9][0-9]*$ ]] || { echo 'STORAGE_TIMEOUT 必须为正整数秒。' >&2; exit 2; }
[[ $memory =~ ^[1-9][0-9]*([bBkKmMgG][bB]?)?$ ]] || { echo 'STORAGE_MEMORY 例如 12g、8192m。' >&2; exit 2; }
[[ $cpus =~ ^[0-9]+([.][0-9]+)?$ && $cpus =~ [1-9] ]] || { echo 'STORAGE_CPUS 必须大于零。' >&2; exit 2; }
if ! command -v docker >/dev/null; then
    echo '需要宿主机已安装并启动 Docker；无需安装项目依赖。' >&2; exit 1
fi
if ! docker info >/dev/null 2>&1; then echo '无法访问 Docker 服务。' >&2; exit 1; fi
if ! docker image inspect "$image" >/dev/null 2>&1; then
    if [[ ! -f $archive ]]; then echo "缺少镜像归档 $archive，请先在克隆目录执行 bash download.sh。" >&2; exit 1; fi
    docker load --input "$archive"
    docker image inspect "$image" >/dev/null 2>&1 || { echo "导入后未找到指定版本 $image。" >&2; exit 1; }
fi
[[ $(docker image inspect "$image" --format '{{.Architecture}}') == amd64 ]] || { echo '镜像架构必须为 amd64。' >&2; exit 1; }
results=${STORAGE_RESULTS_DIR:-$here/results}
mkdir -p "$results"
results=$(cd -- "$results" && pwd)
args=("${@:-all}")
options=(--rm --init --pull=never --network=none --memory="$memory" --cpus="$cpus"
         --mount "type=bind,source=$results,target=/results" --entrypoint /usr/bin/timeout)
case ${STORAGE_SECCOMP_MODE:-fallback} in
    fallback)
        helper=$here/docker-compat-entrypoint.py
        [[ -f $helper ]] || { echo "缺少兼容入口：$helper；请下载完整的启动补丁。" >&2; exit 1; }
        options+=(--mount "type=bind,source=$helper,target=/opt/storagestacked/docker-compat-entrypoint.py,readonly")
        entry=/opt/storagestacked/docker-compat-entrypoint.py
        ;;
    unconfined)
        echo '临时诊断模式：本次容器关闭 seccomp；仍使用断网运行。' >&2
        options+=(--security-opt seccomp=unconfined)
        entry=/opt/storagestacked/entrypoint.py
        ;;
    *) echo 'STORAGE_SECCOMP_MODE 必须为 fallback 或 unconfined。' >&2; exit 2 ;;
esac
if [[ ${1:-all} == shell && -t 0 && -t 1 ]]; then options+=(-it); fi
# Optional host inputs are mounted read-only and snapshotted by the project.
for ((i=0; i<${#args[@]}; i++)); do
    mount_name=
    flag=${args[i]%%=*}
    if [[ $flag == --config && ( ${args[0]} == vortex || ${args[0]} == coralnpu ) ]]; then
        mount_name=config.json
    elif [[ $flag == --input && ${args[0]} == axi ]]; then
        mount_name=transactions.json
    fi
    if [[ -n $mount_name ]]; then
        if [[ ${args[i]} == *=* ]]; then
            input_path=${args[i]#*=}
            args[i]=$flag=/input/$mount_name
        else
            ((i+1<${#args[@]})) || { echo "$flag 缺少文件路径" >&2; exit 2; }
            i=$((i+1))
            input_path=${args[i]}
            args[i]=/input/$mount_name
        fi
        [[ -f $input_path ]] || { echo "输入文件不存在：$input_path" >&2; exit 2; }
        input_path=$(realpath -- "$input_path")
        options+=(--mount "type=bind,source=$input_path,target=/input/$mount_name,readonly")
    fi
done
# Bind mount ownership is handled in the container, including failed runs.
options+=(-e "DELIVERY_UID=$(id -u)" -e "DELIVERY_GID=$(id -g)")
# Run the deadline inside the container so it also stops the simulation when
# the host Docker client is detached. Preserve the terminal for shell mode.
exec docker run "${options[@]}" "$image" --foreground --kill-after=15s "$seconds" \
    /usr/local/bin/python3 "$entry" "${args[@]}"
