#!/usr/bin/env python3
"""核对单次 SMOKE 或 TinyLLM 的输入、输出和 AXI256 握手，定位结果波形。"""
import argparse
from collections import defaultdict, deque
import csv
import json
import os
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True


def check(ok, message):
    if not ok:
        raise ValueError(message)


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def rows(path):
    with path.open(newline="") as f:
        yield from csv.DictReader(f)


def expected(summary, config, resolved):
    program = config["program"]
    name = program["type"]
    check(name in ("smoke", "tiny_llm"), "请选择 SMOKE 或 TinyLLM")
    benchmark = dict(program)
    benchmark["name"] = benchmark.pop("type")
    check(summary["benchmark"] == benchmark,
          "input.json 与 summary.json 的任务不一致")
    if name == "smoke":
        result = summary["smoke"]
        x, y = program["input"], result["output"]
        check(result["passed"] and result["input"] == x and y == (x + 1) % 2**32, "加一结果有误")
        print(f"SMOKE    input = {x}   output = {y} (0x{y:X})")
        return 0x90010000, [y] * program.get("workers", 1)
    result = summary["llm"]
    ids = result["generated_token_ids"]
    vocab = resolved["llm_model"]["vocabulary"]
    check(result["passed"] and result["prompt"] == program["prompt"]
          and result["kv_cache"] == program["kv_cache"] and len(ids) == program["generated_tokens"]
          and all(0 <= i < len(vocab) for i in ids)
          and "".join(vocab[i] for i in ids) == result["generated_text"], "生成序列与模型词表不符")
    print(f"TinyLLM  prompt = {program['prompt']!r}   token IDs = {ids}   text = {result['generated_text']!r}")
    # kernel.cpp / tinyllm.cpp 将生成序列写到 report[16 + step]。
    return 0x90050000 + 16 * 4, ids


def cp_reads(trace, address):
    """用 Vortex 原生 DMA 标志识别 CP，时间和 ID 仍取自实际握手。"""
    sys.path.insert(0, str(ROOT / "vortex_StorageStacked/third_party/gem5/runtime"))
    from hettrace.reader import read_records, CHAN_AR, CHAN_R, FLAG_DMA, FLAG_LAST
    starts, done = set(), set()
    for rec in read_records(str(trace / "hettrace/vortex.hettrace")):
        if rec.chan == CHAN_AR and rec.addr == address and rec.flags & FLAG_DMA:
            starts.add(rec.txn)
        if rec.chan == CHAN_R and rec.flags & FLAG_LAST and rec.txn in starts:
            starts.remove(rec.txn)
            done.add(rec.tick)
    return done


def bursts(trace, address):
    """AXI4 写拍跟随 AW 顺序，读拍按 RID 分组。用结束时刻区分回绕的 ID。"""
    pending, writes = defaultdict(deque), deque()
    for row in rows(trace / "axi256_handshakes.csv"):
        ch = row["channel"]
        ident = int(row["axi_id"] or 0)
        if ch in ("AW", "AR"):
            event = [row]
            pending[ch[1], ident].append(event)
            if ch == "AW":
                writes.append(event)
            continue
        op = "R" if ch == "R" else "W"
        event = writes[0] if ch == "W" else pending[op, ident][0]
        event.append(row)
        if ch in ("B", "R"):
            check(int(row["resp"]) == 0, "AXI 响应非 OKAY")
        if ch in ("R", "W"):
            last = row["last"] == "1"
            check(last == (len(event) == 2 + int(event[0]["length"])), "LAST 与突发长度不符")
            if ch == "W" and last:
                writes.popleft()
            if ch == "W" or not last:
                continue
        if ch == "B":
            check(event[-2]["channel"] == "W" and event[-2]["last"] == "1", "B 早于最后一拍 W")
        pending[op, ident].popleft()
        if int(event[0]["address"]) == address:
            yield event
    check(not any(pending.values()), "AXI 记录不完整")


def locate(trace, gpu, address, words):
    end = cp_reads(trace, address) if gpu else set()
    transactions = {(r["command"], r["id"], r["axi_done_tick"]): r
                    for r in rows(trace / "transactions.csv") if int(r["address"]) == address}
    writes, reads = [], []
    for event in bursts(trace, address):
        a = event[0]
        op = a["channel"][1]
        tx = transactions[op, a["axi_id"], event[-1]["tick_fs"]]
        if op == "W" and (not gpu or int(tx["stream"]) > 0):
            writes.append(event)
        if op == "R" and (not gpu or (int(tx["stream"]) == 0 and int(tx["end_resp_tick"]) in end)):
            reads.append(event)
    check(writes and reads and int(writes[-1][-1]["tick_fs"]) < int(reads[-1][0]["tick_fs"]),
          "没有找到写完成后的结果读回")
    read = reads[-1]
    data = b"".join(i.to_bytes(4, "little") for i in words)
    # 对默认案例的首个结果区逐字节核对。WSTRB 为 0 的写拍不修改内存。
    check(0 < len(data) <= 16, "演示视图显示前四个 32 位字，请使用默认案例")
    written = {}
    for event in writes:
        size = 1 << int(event[0]["size"])
        for i, beat in enumerate(event[1:-1]):
            mask, value = int(beat["strb_hex"], 16), int(beat["data_hex"], 16)
            for lane in range(i*size, min((i+1)*size, len(data))):
                if mask & (1 << lane):
                    written[lane] = (value >> (lane * 8)) & 255
    check(all(written.get(k) == v for k, v in enumerate(data)), "有效写字节与结果不符")
    width = 1 << int(read[0]["size"])
    check(gpu or (len(read) == 5 and width == 4), "NPU 读回应为 4 拍，每拍 4 字节")
    raw = b"".join(int(b["data_hex"], 16).to_bytes(32, "little")[i*width:(i+1)*width]
                   for i, b in enumerate(read[1:]) if i*width < 32)
    check(raw[:len(data)] == data, "AXI 读回与写入不符")
    return writes, read, raw


def verify_vcd(path, events):
    """SystemC 的 VCD 记录更新后的状态。用 ACLK 上升沿之前的值核对握手。"""
    wanted = defaultdict(dict)
    for event in events:
        for r in event:
            ch = r["channel"].lower()
            fields = wanted[int(r["tick_fs"])]
            fields[ch+"valid"] = fields[ch+"ready"] = 1
            if ch in ("ar", "aw"):
                fields[ch+"burst"] = 1
            for key, suffix in (("axi_id", "id"), ("address", "addr"), ("length", "len"),
                                ("size", "size"), ("data_hex", "data"), ("strb_hex", "strb"),
                                ("last", "last"), ("resp", "resp")):
                if r[key]:
                    fields[ch+suffix] = int(r[key], 16 if key.endswith("_hex") else 10)
    with path.open("rb") as f:
        header, scopes, codes = [], [], {}
        for line in f:
            header.append(line)
            p = line.split()
            if line.startswith(b"$scope"):
                scopes.append(p[2].decode())
            elif line.startswith(b"$upscope"):
                scopes.pop()
            elif line.startswith(b"$var"):
                name = ".".join(scopes + [p[4].decode()])
                if name.startswith("SystemC.axi256.") or name in ("SystemC.ACLK", "SystemC.ARESETn"):
                    codes[p[3]] = name.split(".")[-1]
            elif line.startswith(b"$enddefinitions"):
                break
        check(re.search(rb"\$timescale\s+1\s*fs\s+\$end", b"".join(header)), "VCD 时基不是 1 fs")
        state, tick = {}, None
        for line in f:
            if line.startswith(b"#"):
                tick = int(line[1:])
                if tick in wanted:
                    check(state.get("ACLK") == b"0" and state.get("ARESETn") == b"1",
                          f"{tick} fs 时钟或复位异常")
                    for key, value in wanted[tick].items():
                        check(key in state and int(state[key], 2) == value, f"{tick} fs 的 {key} 不符")
            elif line[0] in b"01xXzZ":
                key = codes.get(line[1:].rstrip())
                if key:
                    state[key] = line[:1]
                    if key == "ACLK" and tick in wanted and line[:1] == b"1":
                        del wanted[tick]
                        if not wanted:
                            return
            elif line[0] in b"bB":
                value, code = line[1:].split()
                if code in codes:
                    state[codes[code]] = value
        raise ValueError("VCD 中缺少选定时刻的 ACLK 上升沿")

def ns(row):
    return f"{int(row['tick_fs']) / 1e6:.6f}".rstrip("0").rstrip(".")


def make_view(path, vcd, event, gpu):
    write = event[0]["channel"] == "AW"
    beats = event[1:-1] if write else event[1:]
    times = [int(b["tick_fs"]) for b in beats]
    focus = next(int(b["tick_fs"]) for b in beats if not write or int(b["strb_hex"], 16))
    if write:
        times.insert(0, int(event[0]["tick_fs"]))
    # 黄线为握手时刻，红线提前 100 ps 以显示上升沿采到的数据。
    markers = [focus-100000] + times + [-1]*(26-len(times))
    lines = [f'[dumpfile] "{vcd.resolve()}"', "[size] 1910 745", f"[timestart] {times[0]-5000000}",
             "*-21.650000 " + " ".join(map(str, markers)), "@28", "SystemC.ACLK"]
    if write:
        names = "awvalid awready awid awaddr awlen awsize wvalid wready wstrb wdata wlast bvalid bready bid bresp"
    else:
        names = "rvalid rready rid rdata rlast rresp"
        if gpu:
            # 地址与数据通道独立，CP 等待响应期间 ARADDR 可能已经属于下一条请求。
            a = event[0]
            lines += ["@200", f"-CP read  {int(a['address']):#x}  ID {int(a['axi_id']):#x}"]
        else:
            names = "arvalid arready arid araddr arlen arsize " + names
    widths = dict(addr=64, id=16, resp=8, data=256, strb=32, size=8, len=8)
    for name in names.split():
        signal = ("SystemC.axi256." if gpu else "SystemC.\\axi256.") + name
        bits = next((n for k, n in widths.items() if name.endswith(k) and not name.endswith("valid")), 1)
        if bits > 1:
            signal += f"[{bits-1}:0]"
        if bits == 256:
            for lo in range(0, 128, 32):
                part = " ".join(f"({255-i}){signal}" for i in range(lo+31, lo-1, -1))
                lines += ["@22", "#{" + name.upper() + f"[{lo+31}:{lo}]" + "} " + part]
        else:
            lines += ["@28" if bits == 1 else "@22", signal]
    path.write_text("\n".join(lines)+"\n", encoding="utf-8")


def launch(view, vcd, prepare):
    print(view if prepare else view.name, flush=True)
    if not prepare:
        os.execlp("gtkwave", "gtkwave", "-r", str(Path(__file__).with_name("wave.rc")), str(vcd), str(view))


def inspect(args):
    root = args.result
    summary = load(root / "summary.json")
    check(summary["passed"] and summary["completion"]["passed"] and summary["axi_data_bits"] == 256,
          "汇总验收未通过或总线宽度不匹配")
    check(summary["device"] in ("vortex", "coralnpu"), "请指定单个设备的结果目录")
    gpu = summary["device"] == "vortex"
    folder = root if gpu else root / "config"
    trace = root if gpu else root / "traces"
    config, resolved = load(folder / "input.json"), load(folder / "resolved.json")
    vcd = trace / "axi_wave.vcd"
    out = args.out or root / "demo-waves"
    names = ("gpu-write", "cp-read") if gpu else ("npu-write", "npu-read")
    if args.wave is not None:
        default = names[0] if gpu and "llm" in summary else names[1]
        name = args.wave or default
        check(name in names, "本设备可用视图为 " + ", ".join(names))
        view = out / (name + ".gtkw")
        sources = [Path(__file__), root / "summary.json", folder / "input.json", folder / "resolved.json",
                   trace / "transactions.csv", trace / "axi256_handshakes.csv", vcd]
        if gpu:
            sources.append(trace / "hettrace/vortex.hettrace")
        if (view.is_file() and view.stat().st_mtime_ns > max(p.stat().st_mtime_ns for p in sources)
                and view.read_text().startswith(f'[dumpfile] "{vcd.resolve()}"\n')):
            return launch(view, vcd, args.prepare)
    address, words = expected(summary, config, resolved)
    if gpu:
        h, g = config["host"], config["gpu"]
        print(f"Vortex   host={h['isa']}   GPU L1I={g['l1i_ways']}-way   L1D={g['l1d_ways']}-way")
        regions = resolved["address_map"]["regions"]
        address += int(next(x["base"] for x in regions if x["name"] == "vortex_bar"), 0)
    else:
        requested, n = config["npu"], summary["npu_model"]
        for key in ("fetch_l0_enabled", "itcm_kib", "dtcm_kib", "itcm_latency_cycles", "dtcm_latency_cycles"):
            check(n[key] == requested[key], f"NPU 模型读回与输入的 {key} 不一致")
        size = requested["fetch_l0_kib"] if requested["fetch_l0_enabled"] else 0
        check(n["fetch_l0_kib"] == size, "NPU 模型读回的 L0 容量不符")
        l0 = "on" if n["fetch_l0_enabled"] else "off"
        print(f"CoralNPU  L0={l0}  configured={requested['fetch_l0_kib']} KiB  "
              f"effective={n['fetch_l0_kib']} KiB  ITCM/DTCM read = "
              f"{n['itcm_latency_cycles']}/{n['dtcm_latency_cycles']} cycles")
    writes, read, raw = locate(trace, gpu, address, words)
    write = writes[-1]
    valid = next(b for b in write[1:-1] if int(b["strb_hex"], 16))
    mask = int(valid["strb_hex"], 16)
    lane = (mask & -mask).bit_length()-1
    value = (int(valid["data_hex"], 16) >> (8*lane)) & 0xffffffff
    print(f"AXI256   result address = {address:#x}   AWID = {write[0]['axi_id']}   ARID = {read[0]['axi_id']}")
    print(f"Masked W {ns(valid)} ns   WSTRB=0x{mask:X}   WDATA[{8*lane+31}:{8*lane}]=0x{value:X}")
    label = "CP" if gpu else "NPU"
    print(f"{label} read  AR = {ns(read[0])} ns   RLAST = {ns(read[-1])} ns   beats = {len(read)-1}")
    count = len(words) if gpu else 4
    values = [int.from_bytes(raw[i:i+4], "little") for i in range(0, count*4, 4)]
    print("R beats  " + " / ".join(ns(b) for b in read[1:]) + " ns")
    print("RDATA    " + "  ".join(f"0x{v:X}" for v in values) + f"    valid words = {len(words)}")
    verify_vcd(vcd, [*writes, read])
    out.mkdir(parents=True, exist_ok=True)
    for tag, event in zip(names, (write, read)):
        make_view(out / (tag + ".gtkw"), vcd, event, gpu)
    print("PASS     input.json + summary.json + AXI handshakes + VCD")
    if args.wave is not None:
        launch(view, vcd, args.prepare)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("result", type=Path, help="设备单次结果目录")
    parser.add_argument("--wave", nargs="?", const="", help="按所选视图打开 GTKWave")
    parser.add_argument("--prepare", action="store_true", help="仅生成视图")
    parser.add_argument("--out", type=Path, help="视图输出目录")
    try:
        inspect(parser.parse_args())
    except (OSError, ValueError, IndexError, KeyError, StopIteration, ImportError) as e:
        parser.error(f"检查失败，{e or '缺少对应的结果或握手记录'}")
