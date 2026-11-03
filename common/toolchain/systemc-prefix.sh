#!/usr/bin/env bash
set -euo pipefail
entry=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$entry/../.." && pwd)
source "$entry/env.sh"
if [[ -n ${STORAGE_SYSTEMC_TARGET:-} && -n ${STORAGE_SYSTEMC_PREFIX:-} ]]; then
    echo 'STORAGE_SYSTEMC_TARGET 与 STORAGE_SYSTEMC_PREFIX 互斥' >&2
    exit 2
fi
if [[ -n ${STORAGE_SYSTEMC_TARGET:-} ]]; then
    echo '宿主 CMake target 不能导出为独立 SystemC 安装；请显式指定匹配的 PREFIX' >&2
    exit 2
fi
if [[ -n ${SYSTEMC_HOME:-} && -n ${STORAGE_SYSTEMC_PREFIX:-} && $(realpath -m "$SYSTEMC_HOME") != $(realpath -m "$STORAGE_SYSTEMC_PREFIX") ]]; then
    echo 'SYSTEMC_HOME 与 STORAGE_SYSTEMC_PREFIX 指向不同安装' >&2
    exit 2
fi
selected=${SYSTEMC_HOME:-${STORAGE_SYSTEMC_PREFIX:-}}
if [[ -n $selected ]]; then
    [[ -f "$selected/include/systemc" ]] || { echo "SystemC 头文件缺失：$selected" >&2; exit 2; }
    library_found=0
    for library in "$selected"/{lib,lib64}/libsystemc.{a,so}; do
        [[ ! -f $library ]] || library_found=1
    done
    [[ $library_found == 1 ]] || { echo "SystemC 库缺失：$selected" >&2; exit 2; }
else
    standard=${SYSTEMC_CXX_STANDARD:-${STORAGE_CXX_STANDARD:-17}}
    compiler_key=$("$SS_PYTHON" -c 'import hashlib,sys; from pathlib import Path; print(hashlib.sha256(str(Path(sys.argv[1]).resolve()).encode()).hexdigest()[:12])' "$CXX")
    variant=cxx$standard-$compiler_key
    build=${STORAGE_SYSTEMC_BUILD_DIR:-$repo/.cache/systemc-provider/$variant}
    selected=${STORAGE_SYSTEMC_EXPORT_DIR:-$repo/.cache/systemc-debug/$variant}
    mkdir -p "$build"
    exec 9>"$build/provider.lock"
    flock -x 9
    cmake -S "$repo/common/cmake/systemc" -B "$build" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" -DCMAKE_ASM_COMPILER="$CC" \
        -DSTORAGE_SYSTEMC_PREFIX= -DSTORAGE_SYSTEMC_TARGET= \
        -DSTORAGE_CXX_STANDARD="$standard" >&2
    cmake --build "$build" -j "${BUILD_JOBS:-4}" >&2
    mkdir -p "$selected/lib"
    ln -sfn "$repo/common/third_party/systemc/src" "$selected/include"
    ln -sfn "$(realpath "$build/libstorage_systemc.a")" "$selected/lib/libsystemc.a"
fi
printf '%s\n' "$(cd "$selected" && pwd)"
