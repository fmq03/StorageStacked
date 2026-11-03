#!/usr/bin/env bash
set -euo pipefail
entry=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
storage=$(cd "$entry/../.." && pwd)
repo=$(cd "$storage/.." && pwd)
action=${1:-test}
[[ $# == 0 ]] || shift
if [[ $action == --help || $action == help ]]; then
    echo 'Usage: run.sh {test|rtl-test|rtl-memsim-test|full-link|rtl-full-link|mock-chain|...} [make arguments]'
    exit 0
fi
source "$repo/common/toolchain/env.sh"
case "$action" in
    rtl-lint|rtl-test|rtl-model-src|rtl-model-lib|rtl-memsim-test|mem-sim|vendor|build/tb_backend_selftest|build/tb_socket_loopback) ;;
    *)
        export SYSTEMC_HOME=${SYSTEMC_HOME:-$(bash "$repo/common/toolchain/systemc-prefix.sh")}
        export SYSTEMC_CXX_STANDARD=${SYSTEMC_CXX_STANDARD:-${STORAGE_CXX_STANDARD:-17}}
        ;;
esac
exec make -C "$entry" STORAGE_ROOT="$storage" CXX="$CXX" "$action" "$@"
