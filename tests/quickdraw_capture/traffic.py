"""Delivered UDP payload bytes per second in seconds 10–20 of each player link."""

import json


def in_play_traffic(path):
    rates = {name: [0] * 10 for name in ("up", "down")}
    first = last = None
    with path.open() as stream:
        for line in stream:
            row = json.loads(line)
            if first is None:
                first = row["at_ns"]
            last = row["at_ns"]
            bucket = (last - first) // 1_000_000_000 - 10
            if 0 <= bucket < 10 and row["event"] == "forward":
                rates[row["direction"]][bucket] += row["bytes"]
    if first is None or last - first < 20_000_000_000:
        raise ValueError(f"link lacks a complete measurement window: {path}")
    return rates
