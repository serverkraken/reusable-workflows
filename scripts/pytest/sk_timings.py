"""Optional controller-side timings. Never change selection or coverage options."""
import heapq
import html
import os
from collections import Counter

import pytest


class Timings:
    def __init__(self):
        self.workers = set()
        self.calls = 0
        self.totals = Counter()
        self.slowest = []

    def pytest_runtest_logreport(self, report):
        self.workers.add(getattr(report, "worker_id", "local"))
        self.calls += int(report.when == "call")
        self.totals[report.when] += report.duration
        heapq.heappush(self.slowest, (report.duration, report.when, report.nodeid))
        if len(self.slowest) > 15:
            heapq.heappop(self.slowest)

    def pytest_terminal_summary(self, terminalreporter):
        target = os.environ.get("GITHUB_STEP_SUMMARY")
        if not target:
            return
        with open(target, "a", encoding="utf-8") as out:
            print("### pytest timings", file=out)
            print(f"{self.calls} calls · {len(self.workers)} reporting workers", file=out)
            print(" · ".join(f"{key} {self.totals[key]:.2f}s"
                             for key in ("setup", "call", "teardown")), file=out)
            print("\nSlowest phases (summed worker time)\n<pre>", file=out)
            for duration, phase, name in sorted(self.slowest, reverse=True):
                # Parameter values may contain private data.
                identifier = html.escape(name.split("[", 1)[0][:180])
                print(f"{duration:8.2f}s  {phase:9s} {identifier}", file=out)
            print("</pre>", file=out)


@pytest.hookimpl(trylast=True)
def pytest_configure(config):
    if not hasattr(config, "workerinput"):
        config.pluginmanager.register(Timings())
