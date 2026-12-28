#!/usr/bin/env python3
"""Commit/push the tweak, clean old workflow runs, build once, print dylib URL.

Order: delete/cancel previous runs for the workflow, commit/push (unless
--no-commit), dispatch a single build, then poll that build and print its
dylib asset URL. Run from the repo clone; --repo is passed to gh commands.

Authentication: set GH_TOKEN/GITHUB_TOKEN, set GH_TOKEN_FILE to a local
token file, or run `gh auth login`. Do not commit a token or put it in this
file. Prefer `gh auth login` so the token stays in the OS credential store.
"""

import argparse
import json
import os
import subprocess
import sys
import time


def gh_env():
    """Pass a token to gh without hardcoding it in this file.

    Use GH_TOKEN/GITHUB_TOKEN, or GH_TOKEN_FILE pointing to a local file.
    Prefer `gh auth login` so the token stays in the OS credential store.
    """
    env = os.environ.copy()
    token = env.get("GH_TOKEN") or env.get("GITHUB_TOKEN")
    if not token:
        token_file = env.get("GH_TOKEN_FILE")
        if token_file:
            try:
                with open(token_file, "r", encoding="utf-8") as f:
                    token = f.read().strip()
            except OSError as exc:
                print(f"error: cannot read GH_TOKEN_FILE {token_file}: {exc}",
                      file=sys.stderr)
    if token:
        env["GH_TOKEN"] = token
    return env


def run(*args, check=True, env=None):
    return subprocess.run(args, check=check, capture_output=True, text=True,
                         env=env or gh_env())


def require_gh_auth():
    try:
        p = subprocess.run(["gh", "auth", "status"], capture_output=True, text=True,
                           env=gh_env())
    except FileNotFoundError:
        print("error: gh not found; install GitHub CLI", file=sys.stderr)
        return False
    if p.returncode != 0:
        print("error: gh is not authenticated.", file=sys.stderr)
        print("Set GH_TOKEN/GITHUB_TOKEN in the environment or run `gh auth login`.",
              file=sys.stderr)
        return False
    return True


def clean_runs(workflow, ref, repo, limit=100):
    """Cancel pending builds and delete finished ones so only the new build runs."""
    out = run("gh", "run", "list", "--repo", repo, "--workflow", workflow,
              "--branch", ref, "--limit", str(limit),
              "--json", "databaseId,status", check=False).stdout
    runs = json.loads(out or "[]")
    for r in runs:
        rid = str(r["databaseId"])
        if r.get("status") in ("queued", "in_progress"):
            print(f"canceling run {rid} ({r['status']})", file=sys.stderr)
            run("gh", "run", "cancel", rid, "--repo", repo, check=False)
        else:
            run("gh", "run", "delete", rid, "--repo", repo, check=False)
    print(f"cleaned {len(runs)} old run(s)", file=sys.stderr)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default="xerruyz-bot/flappybird-ios")
    ap.add_argument("--ref", default="main")
    ap.add_argument("--workflow", default="build.yml")
    ap.add_argument("--wait", type=int, default=600)
    ap.add_argument("--commit-message", default="Update tweak")
    ap.add_argument("--no-commit", action="store_true",
                    help="push the current tree without committing (must be clean)")
    args = ap.parse_args()

    if not require_gh_auth():
        return 2

    clean_runs(args.workflow, args.ref, args.repo)

    if args.no_commit:
        dirty = run("git", "status", "--porcelain", check=False).stdout.strip()
        if dirty:
            print("error: --no-commit but the working tree is dirty; "
                  "commit/stash first", file=sys.stderr)
            return 2
    else:
        run("git", "add", "-A")
        diff = run("git", "diff", "--cached", "--quiet", check=False)
        if diff.returncode != 0:
            run("git", "commit", "-m", args.commit_message)
    run("git", "push", "origin", args.ref)

    known = set()
    out = run("gh", "run", "list", "--repo", args.repo,
              "--workflow", args.workflow, "--branch", args.ref,
              "--limit", "100", "--json", "databaseId", check=False).stdout
    known = {r["databaseId"] for r in json.loads(out or "[]")}

    run("gh", "workflow", "run", args.workflow, "--repo", args.repo,
        "--ref", args.ref)
    print("workflow dispatched", file=sys.stderr)

    deadline = time.time() + args.wait
    run_url = None
    conclusion = None
    while time.time() < deadline:
        listed = run("gh", "run", "list", "--repo", args.repo,
                    "--workflow", args.workflow,
                    "--branch", args.ref, "--limit", "20", "--json",
                    "databaseId,url,conclusion")
        runs = json.loads(listed.stdout or "[]")
        fresh = [r for r in runs if r["databaseId"] not in known]
        if fresh:
            run_url = fresh[0]["url"]
            conclusion = fresh[0].get("conclusion")
            if conclusion:
                break
        time.sleep(10)

    if not conclusion:
        print(f"no conclusion in time; run: {run_url}", file=sys.stderr)
        return 1

    print(f"build conclusion: {conclusion}")
    print(f"run: {run_url}")
    if conclusion != "success":
        return 1

    assets = run("gh", "release", "view", "fbios-latest", "--repo", args.repo,
                 "--json", "assets").stdout
    data = json.loads(assets or '{"assets":[]}')
    for asset in data.get("assets", []):
        if asset["name"].endswith(".dylib"):
            print(asset["url"])
            return 0
    print("release has no dylib asset", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())