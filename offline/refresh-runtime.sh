#!/usr/bin/env bash
# Runs only in the disposable container created by refresh.sh.
set -euo pipefail
test "$STORAGE_WORKSPACE" = "$PWD"
test -f /.dockerenv && test -r /update/runtime.list
while IFS= read -r name; do
    [[ $name == coralnpu_StorageStacked/* && $name != *..* ]]
    cp -p -- "/update/$name" "$name"
done </update/runtime.list
bash /opt/storagestacked/clean-runtime-state.sh
source coralnpu_StorageStacked/coralnpu/runtime/environment.sh
cd coralnpu_StorageStacked
"$AXI_PYTHON" -u - <<'PY'
import sys
sys.path.insert(0, 'coralnpu/runtime')
from paths import ROOT, SETTINGS
from native_build import bazel
from configure import load_config
from platform_build import build_platform, build_simulator
from rtl_build import variant_name
SETTINGS['jobs'] = 5
configs = []
for i, d in ((8,32),(512,512),(1024,1024)):
    for cap in (0,1,2,4,8):
        c = load_config(ROOT/'user/smoke/config.json')
        c['npu'].update(itcm_kib=i, dtcm_kib=d, fetch_l0_enabled=bool(cap), fetch_l0_kib=cap or 1)
        configs.append(c)
assert len(set(map(variant_name,configs))) == 15
# Limit simultaneous Chisel/FIRRTL elaborations independently of C++ translation units.
bazel('build',['//native:'+variant_name(c)+'_rtl_emit_verilog' for c in configs])
SETTINGS['jobs'] = 24
bazel('build',['//native:'+variant_name(c)+'.so' for c in configs])
SETTINGS['jobs'] = 12
build_platform()
for c in configs:
    assert build_simulator(c).is_file()
print("PASS: 15 RTL and simulator variants")
PY
"$SS_DEPS_ROOT/xpu-tools/bin/bazel" --output_user_root="$SS_DEPS_ROOT/bazel" shutdown
