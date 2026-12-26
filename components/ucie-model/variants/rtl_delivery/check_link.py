"""Check the delivery UCIe endpoint with external AoU payloads, with and without replay."""

import csv
from pathlib import Path
import subprocess
import sys
import tempfile


def main(sim, output):
    output.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(dir=output, prefix="roundtrip-"))
    print(f"UCIe traces: {run.resolve()}", flush=True)
    count, size = 1024, 250
    # Include the full index in every payload to detect errors across sequence wraps.
    requests = run / "requests.csv"
    with requests.open("w") as stream:
        for i in range(count):
            data = i.to_bytes(2, "little") + bytes((i + j) % 256 for j in range(size - 2))
            stream.write(f"{1000 + i},{i % 4},{data.hex()}\n")

    for name, sigma in (("clean", "0"), ("replay", "0.20")):
        responses = run / f"{name}-responses.csv"
        metrics = run / f"{name}-metrics.csv"
        subprocess.run([sim, "--format", "aou256", "--seed", "7", "--sigma", sigma,
                        "--payload-file", requests, "--response-file", responses,
                        "--csv", metrics], check=True)
        if responses.read_bytes() != requests.read_bytes():
            raise ValueError(f"{name}: response order, ID, VC or payload mismatch")
        with metrics.open() as stream:
            values = dict(csv.reader(stream))
        expected = dict(flits_requested=count, requests_delivered=count, responses_generated=count,
                        delivered_flits=count, completed_payload_bytes=count * size,
                        forward_integrity_errors=0, reverse_integrity_errors=0, watchdog_fired=0)
        for key, value in expected.items():
            if int(values[key]) != value:
                raise ValueError(f"{name}: {key}={values[key]}, expected {value}")
        for direction in ("forward", "reverse"):
            replays = int(values[f"{direction}_tx_replay_flits"])
            if (replays > 0) != (name == "replay"):
                raise ValueError(f"{name}: unexpected {direction} replay count {replays}")
        print(f"[PASS] {name}: {count} responses, {count * size} bytes, "
              f"{values['tx_replay_flits']} replays", flush=True)


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve(), Path(sys.argv[2]))
