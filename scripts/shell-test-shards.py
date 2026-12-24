#!/usr/bin/env python3
"""Assign complete Bats files to separate jobs, longest estimated files first."""
import argparse
from pathlib import Path


def shards(files, count):
    # Rendering, drift and detection run a complete engine in each case.
    def weight(file):
        cases = sum(line.startswith("@test ") for line in file.read_text().splitlines())
        multiplier = {"onboard-render": 4, "onboard-detect": 2, "onboard-drift": 5}
        return max(1, cases) * multiplier.get(file.stem, 1)

    groups = [[] for _ in range(count)]
    totals = [0] * count
    for cost, file in sorted(((weight(f), f) for f in files), reverse=True):
        index = min(range(count), key=totals.__getitem__)
        groups[index].append(file)
        totals[index] += cost
    return groups


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("index", type=int, choices=range(3))
    options = parser.parse_args()
    group = shards(Path("tests/shell").rglob("*.bats"), 3)[options.index]
    if not group:
        parser.error("empty shell test group")
    for item in group:
        print(item)
