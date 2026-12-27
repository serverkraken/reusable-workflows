#!/usr/bin/env python3
"""Extract a minimum, explicitly public subset of platform build evidence."""
import json
import os
import re
import sys


def evidence(env):
    source = env["SOURCE"]
    if not re.fullmatch("[a-f0-9]{40}", source):
        raise ValueError
    args = {}
    for line in env["PUBLIC_ARGS"].splitlines():
        if not line.strip():
            continue
        name, sep, value = line.partition("=")
        if not sep or name in args:
            raise ValueError
        if name == "GIT_SHA" and value == source:
            args[name] = value
        elif name == "APT_REFRESH" and (re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value)
                                        or re.fullmatch(re.escape(env["GITHUB_RUN_ID"]) + r"-[1-9][0-9]*", value)):
            args[name] = value
        else:
            raise ValueError
    metadata = json.loads(env["BUILD_METADATA"])
    if metadata["containerimage.digest"] != env["INDEX"]:
        raise ValueError
    provenance = metadata["buildx.build.provenance"]
    materials = (provenance["buildDefinition"]["resolvedDependencies"]
                 if "buildDefinition" in provenance else provenance["materials"])
    if not isinstance(materials, list) or not materials:
        raise ValueError
    bases = []
    for material in materials:
        uri = material["uri"]
        digest = material["digest"]["sha256"]
        if not re.fullmatch("[a-f0-9]{64}", digest) or not uri.startswith("pkg:docker/"):
            raise ValueError
        # Record the resolved content identifier only. Never copy registry
        # credentials, build metadata, query parameters or arbitrary locations.
        bases.append("sha256:" + digest)
    checksum = env["SBOM_CHECKSUM"].removeprefix("sha256:")
    if not re.fullmatch("[a-f0-9]{64}", checksum) or not re.fullmatch(r"[1-9][0-9]*", env["RECEIPT"]):
        raise ValueError
    return dict(bases=sorted(set(bases)), arguments=args, target="default",
                spdx=dict(id=env["RECEIPT"], sha256=checksum), attempt=int(env["GITHUB_RUN_ATTEMPT"]))


if __name__ == "__main__":
    try:
        print(json.dumps(evidence(os.environ), separators=(",", ":"), sort_keys=True))
    except (ValueError, KeyError, TypeError, AttributeError):
        sys.exit("Missing or unsupported release evidence. Inspect build inputs and platform metadata.")
