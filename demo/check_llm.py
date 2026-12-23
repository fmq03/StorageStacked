#!/usr/bin/env python3
"""在项目根目录传入一次 TinyLLM 的 llm 结果目录，读原始记录并重新调用项目校验器。"""
import argparse
import csv
import json
from pathlib import Path
import struct
import sys

ROOT = Path(__file__).resolve().parents[1]
REPORT = 0x90050000
FIRST_ID = REPORT + 16 * 4

def load(path):
    return json.loads(path.read_text(encoding="utf-8"))

def ensure(condition, msg):
    if not condition:
        raise ValueError(msg)

def check_npu(path, raw):
    sys.path.insert(0, str(ROOT / "coralnpu_StorageStacked/coralnpu/runtime"))
    from verify_llm import check_observations
    cfg = load(path / "config/resolved.json")
    with (path / "traces/npu_requests.csv").open(newline="") as f:
        rows = list(csv.DictReader(f))
    count = cfg["benchmark"]["generated_tokens"]
    ensure(1 <= count <= 4, "本示例用一个 16 字节读响应容纳生成结果")
    ids = []
    if raw:
        print("NPU read response     sequence    AXI ID     token IDs        text")
    for r in rows:
        if r["event"] != "response" or r["command"] != "R" or int(r["address"]) != FIRST_ID:
            continue
        words = struct.unpack("<4I", bytes.fromhex(r["data"]))
        ensure(int(r["response"]) == 0 and list(words[:len(ids)]) == ids, "NPU 读响应不一致")
        ensure(len(ids) < count, "NPU 额外读回")
        ids.append(words[len(ids)])
        text = "".join(cfg["llm_model"]["vocabulary"][j] for j in ids)
        if raw:
            print(f"{FIRST_ID:#010x} {int(r['tick']) / 1e6:7g} ns    {r['sequence']:>6}      "
                  f"{r['wire_id']:>4}     {str(ids):16} {text}")
    ensure(len(ids) == count, "NPU 结果读回次数不足")
    if raw:
        return
    result = check_observations(cfg, rows)
    ensure(result["generated_token_ids"] == ids, "NPU 读回与独立参考不一致")
    print("CoralNPU     verify_llm.check_observations")
    print("FP32 writes checked  ", result["verified_float_writes"])
    print("forward calls        ", result["forward_calls"])
    print("RVV linear calls     ", result["execution"]["rvv_linear_calls"])
    return result

def check_gpu(path):
    sys.path.insert(0, str(ROOT / "vortex_StorageStacked/third_party/gem5/runtime"))
    from verify_compute import readback, check_outputs
    cfg = load(path / "resolved.json")
    memory = readback(path)
    def word(index):
        base = REPORT + 4 * index
        return int.from_bytes(bytes(memory[base + i] for i in range(4)), "little")
    result = check_outputs(cfg, memory)["llm"]
    ids = [word(16 + i) for i in range(cfg["benchmark"]["generated_tokens"])]
    ensure(result["generated_token_ids"] == ids, "GPU 读回与独立参考不一致")
    print("Vortex       verify_compute.readback + check_outputs")
    print("Host readback matches online memory")
    print("FP32 values checked  ", result["verified_float_values"])
    print("forward calls        ", result["forward_calls"])
    print("SIMT linear calls    ", word(9))
    print("columns per thread   ", [word(128 + t) for t in range(word(10))])
    return result

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("result_dir", type=Path)
    ap.add_argument("--reads", action="store_true", help="单独列出 NPU 原始读响应")
    args = ap.parse_args()
    if not __debug__:
        ap.error("项目检查包含 assert，不能启用优化模式")
    p = args.result_dir
    if (p / "traces/npu_requests.csv").is_file():
        result = check_npu(p, args.reads)
        if args.reads:
            return
    elif (p / "build/readback.json").is_file() and not args.reads:
        result = check_gpu(p)
    else:
        ap.error("请传入对应的 llm 结果目录")
    ensure(result["passed"] is True, "项目校验未通过")
    print("token IDs            ", result["generated_token_ids"])
    print("generated text       ", result["generated_text"])
    print("Reference check       PASS")

if __name__ == "__main__":
    main()
