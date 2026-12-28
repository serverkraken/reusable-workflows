"""Select all images on main, or the complete set of affected PR images."""

from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import runpy
import subprocess


def changes(event, repo):
    """Treat a truncated, stale or ambiguous diff as unknown."""
    pr = event["pull_request"]
    api = f"repos/{repo}/pulls/{int(pr['number'])}"

    def read(path):
        return json.loads(subprocess.check_output(
            ["gh", "api", "--paginate", "--slurp", path], timeout=45))

    files = [item for page in read(api + "/files?per_page=100") for item in page]
    current, = read(api)
    if (len(files) != pr["changed_files"] or len(files) >= 3000
            or len(files) != current["changed_files"]
            or any(current[k]["sha"] != pr[k]["sha"] for k in ("head", "base"))
            or len({f["filename"] for f in files}) != len(files)):
        return None
    paths = {f["filename"] for f in files}
    paths.update(f["previous_filename"] for f in files if f["status"] == "renamed")
    return paths or None


def select(images, paths, draft):
    names = {i["name"] for i in images}
    if not names or len(names) != len(images):
        raise ValueError("Missing or repeated image name")
    result = {}
    if draft:
        return {name: "skip: draft" for name in names}
    if not paths or any(not i.get("paths") for i in images):
        return {name: "build: main, incomplete diff or unspecified inputs" for name in names}
    for path in sorted(paths):
        hits = [i["name"] for i in images if any(
            path == pattern or (pattern.endswith("/") and path.startswith(pattern))
            for pattern in i["paths"])]
        if not hits:
            return {name: "build: shared or unknown dependency" for name in names}
        for name in hits:
            result[name] = "build: changed input"
    return {name: result.get(name, "skip: only other inputs changed") for name in names}


def matrix(images, reasons, fork):
    jobs = []
    for image in images:
        name = image["name"]
        if not re.fullmatch(r"[a-zA-Z0-9_./-]+", name):
            raise ValueError("Invalid image name")
        if reasons[name].startswith("skip"):
            continue
        platforms = [p.strip().removesuffix("/v8") for p in
                     image.get("platforms", "linux/amd64,linux/arm64").split(",")]
        if not platforms or len(platforms) != len(set(platforms)):
            raise ValueError("Invalid platform list")
        for platform in platforms:
            if platform not in ("linux/amd64", "linux/arm64"):
                raise ValueError("Unsupported platform")
            arm = platform == "linux/arm64"
            labels = ["self-hosted", "Linux"] + (["ARM64"] if arm else ["X64", "performance"])
            if fork:
                labels = ["ubuntu-24.04-arm" if arm else "ubuntu-24.04"]
            args = image.get("build_args", "").splitlines()
            for key in image.get("arguments", []):
                if key == "VERSION":
                    value = "v0.0.0"
                elif key == "GIT_SHA":
                    value = os.environ["GITHUB_SHA"]
                elif key in ("APT_REFRESH", "APT_FRISCH", "APK_REFRESH"):
                    value = datetime.now(timezone.utc).date().isoformat()
                else:
                    raise ValueError("Unsupported build argument")
                args.append(f"{key}={value}")
            jobs.append(dict(name=name, platform=platform, labels=labels,
                             context=image.get("context", "."), file=image.get("dockerfile", "Dockerfile"),
                             args="\n".join(args)))
    return jobs


def main():
    images = json.loads(os.environ["IMAGES"])
    if platform := os.environ.get("DIRECT_PLATFORM"):
        if not isinstance(images, list) or len(images) != 1:
            raise ValueError("Direct builds require exactly one image")
        jobs = matrix(images, select(images, None, False), False)
        job, = [j for j in jobs if j["platform"] == platform]
        with open(os.environ["GITHUB_OUTPUT"], "a") as out:
            print("spec=" + json.dumps(job, separators=(",", ":")), file=out)
        return
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    repo = os.environ["GITHUB_REPOSITORY"]
    pr = event.get("pull_request")
    draft = bool(pr and pr["draft"])
    paths = None
    mode = os.environ.get("SCOPE_MODE")
    force = os.environ.get("FORCE_FULL") == "true"
    if not mode and not force and pr and not draft and all(i.get("paths") for i in images):
        try:
            paths = changes(event, repo)
        except (KeyError, ValueError, TypeError, OSError, subprocess.SubprocessError):
            print("::warning::Cannot prove diff completeness. Checking all images.")
    reasons = select(images, paths, draft)
    fork = bool(pr and (pr["head"]["repo"]["full_name"] != repo or
                        pr["user"]["login"] == "dependabot[bot]"))
    proof = {}
    if mode and not draft:
        scope = runpy.run_path(str(Path(__file__).with_name("verified-scope.py")))
        reasons, proof = scope["decide"](images, event, matrix(images, reasons, fork), mode)
    jobs = matrix(images, reasons, fork)
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        if proof:
            print("proof=" + json.dumps(proof, separators=(",", ":")), file=out)
        print("selected=" + json.dumps(sorted({job["name"] for job in jobs})), file=out)
        print("reasons=" + json.dumps(reasons, separators=(",", ":")), file=out)
        print("matrix=" + json.dumps({"include": jobs}, separators=(",", ":")), file=out)
    if mode and not draft:
        return
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        print("## Image selection", file=summary)
        for name, why in sorted(reasons.items()):
            print(f"- {name} · {why}", file=summary)


if __name__ == "__main__":
    main()
