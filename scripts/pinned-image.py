#!/usr/bin/env python3
"""Read one immutable GHCR pin from a tracked deployment or Dockerfile."""
import re
import sys


def resolve(image, text):
    if not re.fullmatch(r"ghcr\.io/[a-z0-9][a-z0-9_.-]*(?:/[a-z0-9][a-z0-9_.-]*)+", image):
        raise ValueError("Invalid image repository")
    pattern = re.compile(r"""^\s*(?:image:\s*|ARG\s+[A-Za-z_]\w*=|FROM\s+(?:--platform=\S+\s+)?)["']?"""
                         + re.escape(image) + r"""(?=[:@\s"']|$)([^"'\s]*)""", re.I)
    refs = {hit[1] for line in text.splitlines() if (hit := pattern.match(line))}
    if len(refs) != 1:
        raise ValueError("Expected exactly one distinct image pin")
    suffix = refs.pop()
    if not re.fullmatch(r"(?::[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127})?@sha256:[0-9a-f]{64}", suffix):
        raise ValueError("Missing or invalid image digest")
    return image + "@" + suffix.split("@")[1]


if __name__ == "__main__":
    print(resolve(sys.argv[1], sys.stdin.read()))
