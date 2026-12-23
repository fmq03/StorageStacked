#!/usr/bin/env python3
"""对照项目更新说明中列出的两个旧版本与当前工作区，并实测旧配置的兼容性。"""
from copy import deepcopy
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
# 版本取自 doc/coralnpu_StorageStacked/07-项目更新说明.md 第 1.1 节。
PROJECTS = (
    ("vortex", "977cfe8acb73", "third_party/gem5/runtime", ("smoke", "llm")),
    ("coralnpu", "b90c7140d271", "coralnpu/runtime", ("smoke", "llm", "burst")),
)

def fields(obj, prefix=""):
    if isinstance(obj, dict) and obj:
        return {k: value for name, item in obj.items()
                for k, value in fields(item, prefix + name + ".").items()}
    return {prefix[:-1]: json.dumps(obj, sort_keys=True)}

def get_config(repo, revision, relative_path):
    # 源码分支合并了三个仓库。这里保留两个上游版本的原始 JSON 内容。
    baseline = Path(__file__).with_name("phase1.json")
    return json.loads(baseline.read_text(encoding="utf-8"))[revision][relative_path]

def validate(project, revision, runtime, workloads):
    # 两套解析器都会导入名为 paths 的模块，因此需要按项目隔离。
    repo = ROOT / (project + "_StorageStacked")
    sys.path.insert(0, str(repo / runtime))
    import configure
    for name in workloads:
        relative = f"user/{name}/config.json"
        old = get_config(repo, revision, relative)
        new = json.loads((repo / relative).read_text())
        before, after = fields(old), fields(new)
        added = sorted(after.keys() - before.keys())
        removed = sorted(before.keys() - after.keys())
        changed = sorted(k for k in before.keys() & after.keys() if before[k] != after[k])
        normalized = configure.validate(deepcopy(old))
        compatible = fields(normalized) == fields(configure.load_config(repo / relative))
        print(json.dumps([project, name, added, removed, changed, compatible]))

def main():
    names = set()
    passed = True
    print("项目       负载       新增    删除    原值变化    旧配置补默认值后与当前配置相同")
    for project, rev, runtime, tasks in PROJECTS:
        out = subprocess.check_output([sys.executable, "-B", __file__, project],
                                      text=True, timeout=30)
        for line in out.splitlines():
            device, task, new, removed, changes, ok = json.loads(line)
            names.update(new)
            passed &= ok and not changes and not removed
            print(f"{device:11}{task:10}{len(new):4}    {len(removed):4}    "
                  f"{len(changes):6}            {ok}")
            if removed or changes:
                print("  删除", removed, "  变化", changes)
    print("\n新增字段按完整路径去重", len(names))
    for prefix in ("host", "gpu", "npu"):
        keys = [k for k in names if k.startswith(prefix + ".")]
        print(f"{prefix:8} +{len(keys)}")
    return 0 if passed else 1

if __name__ == "__main__":
    if len(sys.argv) == 1:
        sys.exit(main())
    validate(*next(row for row in PROJECTS if row[0] == sys.argv[1]))
