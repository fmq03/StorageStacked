#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$root/.." && pwd)
build=${STORAGE_BUILD_DIR:-$root/build}
command=${1:-run}
[[ $# == 0 ]] || shift
case "$command" in
    setup)
        bash "$repo/common/toolchain/setup.sh"
        source "$repo/common/toolchain/env.sh"
        if [[ -n ${STORAGE_SYSTEMC_PREFIX:-} ]]; then
            test -f "$STORAGE_SYSTEMC_PREFIX/include/systemc"
        else
            test -f "$repo/common/third_party/systemc/src/systemc"
        fi
        echo 'Source and build tools available; ./run.sh build compiles the project.' ;;
    build)
        source "$repo/common/toolchain/env.sh"
        options=("-DSTORAGE_SYSTEMC_PREFIX=${STORAGE_SYSTEMC_PREFIX:-}" "-DSTORAGE_SYSTEMC_TARGET=${STORAGE_SYSTEMC_TARGET:-}" "-DSTORAGE_CXX_STANDARD=${STORAGE_CXX_STANDARD:-17}")
        cmake -S "$root" -B "$build" -G 'Unix Makefiles' -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" -DCMAKE_ASM_COMPILER="$CC" "${options[@]}" "$@"
        cmake --build "$build" -j "${BUILD_JOBS:-12}" ;;
    systemc-prefix)
        exec bash "$repo/common/toolchain/systemc-prefix.sh" ;;
    link-test)
        exec bash "$repo/integration/run.sh" protocol "$@" ;;
    run|test|smoke)
        source "$repo/common/toolchain/env.sh"
        export PYTHONPATH="$("$SS_PYTHON" "$repo/integration/python/storage_manifest.py" --pythonpath)${PYTHONPATH:+:$PYTHONPATH}"
        if [[ $command == test ]]; then entry="$root/tests/test.py"; else entry="$root/scripts/$command.py"; fi
        export PYTHONPATH="$root/scripts:$PYTHONPATH"
        exec "$SS_PYTHON" "$entry" "$@" ;;
    *) echo 'Usage: ./run.sh {setup|build|systemc-prefix|run|test|smoke|link-test} [arguments]' >&2; exit 2 ;;
esac
