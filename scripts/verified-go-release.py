"""Plan and complete a four-platform GitHub CLI release without moving its tag."""

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def run(*args):
    return subprocess.check_output(args)


def output(name, value):
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        print(f"{name}={value}", file=out)


def stop(reason):
    sys.exit(f"::error::{reason}")


def version(commit):
    path = ".release-please-manifest.json"
    if not run("git", "ls-tree", commit, "--", path):
        return None
    return json.loads(run("git", "show", f"{commit}:{path}"))["."]


def target():
    if event == "workflow_dispatch":
        if not ref:
            stop("Manual recovery needs an existing tag")
        return ref
    if event == "workflow_run":
        trigger = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())["workflow_run"]
        sha = trigger["head_sha"]
        if (trigger["event"] != "push" or trigger["head_branch"] != "main"
                or trigger["head_repository"]["full_name"] != repo
                or trigger["conclusion"] != "success" or trigger["status"] != "completed"
                or not re.fullmatch("[0-9a-f]{40}", sha)):
            stop("Unverified workflow run")
        if not ref and version(sha) == version(sha + "^"):
            return ""
        if run("git", "rev-parse", "HEAD").decode().strip() != sha:
            stop("The checked out revision differs from the verified push")
        if ref and ref != "v" + version(sha):
            stop("Tag differs from the verified manifest")
        return ref or "v" + version(sha)
    if event != "push":
        stop("Verified releases require push or workflow_dispatch")
    before = os.environ["BEFORE"]
    previous = None if before == "0" * 40 else version(before)
    current = version(os.environ["GITHUB_SHA"])
    if not current:
        stop("Missing root version in the release-please manifest")
    if previous != current:
        expected = f"v{current}"
        if run("git", "rev-parse", "HEAD").decode().strip() != os.environ["GITHUB_SHA"]:
            stop("The tag is not on the manifest change")
        if ref and ref != expected:
            stop("Release Please tag differs from the changed manifest")
        return expected
    return ref


def assets():
    result = subprocess.run(["gh", "api", f"repos/{repo}/releases/tags/{tag}"],
                            stdout=subprocess.PIPE)
    release = json.loads(result.stdout or b"{}")
    if result.returncode:
        if event == "workflow_dispatch" and str(release.get("status")) == "404":
            return None
        stop(f"Cannot read release {tag}. Check Release Please and the tag.")
    if release["draft"] or release["tag_name"] != tag:
        stop(f"Expected a published release for {tag}")
    return {a["name"]: a for a in release["assets"]}


def download(asset):
    return run("gh", "api", f"repos/{repo}/releases/assets/{asset['id']}",
               "-H", "Accept: application/octet-stream")


def digest(asset):
    value = asset.get("digest") or ""
    if re.fullmatch("sha256:[a-f0-9]{64}", value):
        return value[7:]
    return hashlib.sha256(download(asset)).hexdigest()


def verify(remote):
    if not remote or not required.issubset(remote):
        stop(f"Missing assets for {tag}. Rerun with the existing tag.")
    for name in required:
        if remote[name]["state"] != "uploaded" or remote[name]["size"] <= 0:
            stop(f"Invalid upload for {name}")
    actual = download(remote[checksums]).decode().splitlines()
    expected = [f"{digest(remote[name])}  {name}" for name in archives]
    if sorted(actual) != sorted(expected):
        stop(f"Published checksums do not match {tag}")


def publish(remote):
    # Never overwrite an archive or move a tag. Preserve the digest of each
    # already uploaded archive even if rebuilding produces different bytes.
    files = []
    lines = []
    for name in archives:
        if remote and name in remote:
            sha = digest(remote[name])
        else:
            path = Path("dist", name)
            if not path.is_file() or path.is_symlink() or path.stat().st_size == 0:
                stop(f"Missing build output {name}")
            files.append(str(path))
            sha = hashlib.sha256(path.read_bytes()).hexdigest()
        lines.append(f"{sha}  {name}\n")
    sums = Path(os.environ["RUNNER_TEMP"], checksums)
    sums.write_text("".join(lines))
    live = run("git", "ls-remote", "--tags", "origin", f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}").splitlines()
    if not live or live[-1].split()[0].decode() != head:
        stop("The release tag changed before upload")
    if remote is None:
        run("gh", "release", "create", tag, "--repo", repo, "--verify-tag",
            "--generate-notes", *files, str(sums))
    else:
        if files:
            run("gh", "release", "upload", tag, "--repo", repo, *files)
        if checksums not in remote or download(remote[checksums]) != sums.read_bytes():
            run("gh", "release", "upload", tag, "--repo", repo, str(sums), "--clobber")
    verify(assets())


project = os.environ["PROJECT"]
repo = os.environ["GITHUB_REPOSITORY"]
event = os.environ["GITHUB_EVENT_NAME"]
ref = os.environ["RELEASE_REF"]
if run("git", "rev-parse", "--show-prefix").strip():
    stop("Verified releases require working_directory at repository root")
if os.environ["SNAPSHOT"] != "false" or not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]*", project):
    stop("Verified publication needs a project name and snapshot=false")
tag = target()
if not tag:
    output("plan", "skip")
    sys.exit()
if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
    stop("Expected a stable vX.Y.Z tag")
head = run("git", "rev-parse", "HEAD").decode().strip()
try:
    tag_commit = run("git", "rev-parse", "--verify", f"refs/tags/{tag}^{{commit}}").decode().strip()
except subprocess.CalledProcessError:
    stop(f"Missing release tag {tag}. Check Release Please before attempting recovery.")
if tag_commit != head:
    stop(f"Checkout does not match release tag {tag}")
output("tag", tag)
archives = [f"{project}_{tag[1:]}_{system}_{arch}.tar.gz"
            for system in ("darwin", "linux") for arch in ("amd64", "arm64")]
checksums = "checksums.txt"
required = set(archives + [checksums])
remote = assets()
if remote and required.issubset(remote):
    verify(remote)
    output("plan", "complete")
elif not ref:
    stop(f"Release Please returned no tag but {tag} is incomplete. Recover with workflow_dispatch.")
elif sys.argv[1] == "plan":
    output("plan", "build")
elif sys.argv[1] == "publish":
    publish(remote)
else:
    stop("Unknown release phase")
