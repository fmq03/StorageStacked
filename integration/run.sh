#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$root/.." && pwd)
action=${1:-help}
[[ $# == 0 ]] || shift
case "$action" in
    systemc-prefix) exec bash "$repo/common/toolchain/systemc-prefix.sh" "$@" ;;
    build)
        source "$repo/common/toolchain/env.sh"
        build=${STORAGE_INTEGRATION_BUILD_DIR:-$root/build}
        cmake -S "$root" -B "$build" -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" -DCMAKE_ASM_COMPILER="$CC" \
            -DSTORAGE_SYSTEMC_PREFIX="${STORAGE_SYSTEMC_PREFIX:-}" \
            -DSTORAGE_SYSTEMC_TARGET="${STORAGE_SYSTEMC_TARGET:-}" \
            -DSTORAGE_CXX_STANDARD="${STORAGE_CXX_STANDARD:-17}" "$@"
        exec cmake --build "$build" -j "${BUILD_JOBS:-4}" ;;
    protocol)
        source "$repo/common/toolchain/env.sh"
        systemc=$(bash "$repo/common/toolchain/systemc-prefix.sh")
        [[ $# -gt 0 ]] || set -- preflight
        exec make -C "$root/tests/protocol_link" CXX="$CXX" SYSTEMC_HOME="$systemc" \
            SYSTEMC_CXX_STANDARD="${SYSTEMC_CXX_STANDARD:-${STORAGE_CXX_STANDARD:-17}}" "$@" ;;
    bridge) exec bash "$root/tests/bridge_chain/run.sh" "$@" ;;
    hif) exec bash "$root/tests/hif_memsim/run.sh" "$@" ;;
    checkers)
        [[ $# == 1 ]] || { echo 'Usage: integration/run.sh checkers <completed-full-result>' >&2; exit 2; }
        source "$repo/common/toolchain/env.sh"
        export PYTHONPATH="$("$SS_PYTHON" "$root/python/storage_manifest.py" --pythonpath)${PYTHONPATH:+:$PYTHONPATH}"
        for check in "$root"/tests/checkers/*_negative.py; do "$SS_PYTHON" "$check" "$1"; done ;;
    help|--help|-h)
        echo 'Usage: integration/run.sh {build|systemc-prefix|protocol [make-target]|bridge [make-target]|hif [action]|checkers <result>}' ;;
    *) echo "Unknown integration action: $action" >&2; exit 2 ;;
esac
