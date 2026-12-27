#!/usr/bin/env python3
"""Compare two JSON lists of Kubernetes resources without emitting any input text."""
from collections import Counter, defaultdict
import json
from pathlib import Path
import sys


KINDS = frozenset("""
    ClusterRole ClusterRoleBinding ConfigMap CronJob CustomResourceDefinition
    DaemonSet Deployment HorizontalPodAutoscaler HTTPRoute Ingress Job
    Namespace NetworkPolicy PersistentVolumeClaim Pod PodDisruptionBudget
    PrometheusRule Role RoleBinding Secret Service ServiceAccount ServiceMonitor
    StatefulSet
""".split())
FIELDS = frozenset("metadata spec data binaryData stringData rules subjects roleRef type".split())


def index(docs):
    if not isinstance(docs, list):
        raise ValueError
    resources = defaultdict(Counter)
    for doc in docs:
        meta = doc["metadata"]
        key = (doc["apiVersion"], doc["kind"], meta.get("namespace", ""), meta["name"])
        if not all(isinstance(s, str) for s in key) or not all((key[0], key[1], key[3])):
            raise ValueError
        # Treat duplicate identities as a multiset. Never drop an object.
        resources[key][json.dumps(doc, sort_keys=True, allow_nan=False)] += 1
    return resources


def describe(before, after):
    old, new = index(before), index(after)
    rows = Counter()
    for key in old.keys() | new.keys():
        kind = key[1] if key[1] in KINDS else "Other"
        left, right = old[key] - new[key], new[key] - old[key]
        if sum(left.values()) == sum(right.values()) == 1:
            a, b = json.loads(next(iter(left))), json.loads(next(iter(right)))
            fields = {k if k in FIELDS else "other" for k in a.keys() | b.keys()
                      if k not in a or k not in b or json.dumps(a[k]) != json.dumps(b[k])}
            rows[kind, "changed", ", ".join(sorted(fields))] += 1
        else:
            for action, changes in (("removed", left), ("added", right)):
                if changes:
                    rows[kind, action, ""] += sum(changes.values())
    for (kind, action, fields), count in sorted(rows.items()):
        yield f"{count} {kind} {action}" + (f" ({fields})" if fields else "")


def main():
    try:
        _, base, head = sys.argv
        rows = list(describe(json.loads(Path(base).read_bytes()), json.loads(Path(head).read_bytes())))
    except (ValueError, KeyError, TypeError, AttributeError, OSError, RecursionError):
        sys.exit("Unable to compare rendered Kubernetes resources. Check both JSON arrays locally.")
    if rows:
        print("\n".join(rows))


if __name__ == "__main__":
    main()
