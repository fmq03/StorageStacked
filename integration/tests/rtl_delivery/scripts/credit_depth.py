#!/usr/bin/env python3
"""按单类消息的 credit 往返时间与目标速率估算接收条数。"""
import argparse
from fractions import Fraction
from math import ceil


def positive(text):
    try:
        value = Fraction(text)
    except (ValueError, ZeroDivisionError):
        raise argparse.ArgumentTypeError("请输入正数") from None
    if value <= 0:
        raise argparse.ArgumentTypeError("请输入正数")
    return value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--clk-mhz", type=positive, default=500, help="桥时钟频率，默认 500 MHz")
    parser.add_argument("--rtt-ns", type=positive, required=True, help="该类消息的 credit 往返时间")
    parser.add_argument("--cycles-per-msg", type=positive, default=1, help="每条消息平均占用的时钟周期")
    parser.add_argument("--msg-bytes", type=positive, required=True, help="每条消息对应的有效业务字节")
    parser.add_argument("--gbps", type=positive, required=True, help="该方向的目标有效带宽，单位 GB/s")
    parser.add_argument("--spare", type=int, default=0, help="额外预留的条数")
    args = parser.parse_args()
    if args.spare < 0:
        parser.error("--spare 必须大于等于 0")
    period = Fraction(1000, args.clk_mhz)
    interval = max(period * args.cycles_per_msg, args.msg_bytes / args.gbps)
    minimum = ceil(args.rtt_ns / interval)
    print(f"T_clk={float(period):.4g} ns  t_msg={float(interval):.4g} ns  "
          f"最小条数={minimum}  预留={args.spare}  推荐深度={minimum + args.spare}")


if __name__ == "__main__":
    main()
