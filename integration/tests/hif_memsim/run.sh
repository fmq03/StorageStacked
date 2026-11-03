#!/usr/bin/env bash
set -euo pipefail
entry=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$entry/../../.." && pwd)
action=${1:-test}
[[ $# == 0 ]] || shift
if [[ $action == help || $action == --help ]]; then
    echo 'Usage: run.sh {build|test|run|verilator} [arguments]'
    exit 0
fi
source "$repo/common/toolchain/env.sh"
build=${HIF2MC_BUILD_DIR:-$entry/build}
case "$action" in
    build|test|run|verilator) ;;
    *) echo "Unknown action: $action" >&2; exit 2 ;;
esac
if [[ $action == verilator ]]; then HIF2MC_VERILATOR_DEMO=ON; fi
cmake -S "$entry" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Debug \
    -DCMAKE_CXX_COMPILER="$CXX" -DHIF2MC_VERILATOR_DEMO="${HIF2MC_VERILATOR_DEMO:-OFF}" \
    -DHIF2MC_SANITIZE="${HIF2MC_SANITIZE:-OFF}"
cmake --build "$build" --parallel "${BUILD_JOBS:-4}"
case "$action" in
    test) ctest --test-dir "$build" -R '^hif2mc_' --output-on-failure "$@" ;;
    run) exec "$build/hif2mc_example" "$@" ;;
    verilator) exec "$build/hif2mc_verilator_demo" "$@" ;;
esac
