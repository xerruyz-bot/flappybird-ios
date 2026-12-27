#!/usr/bin/env python3
"""Push the tweak, trigger the build workflow, and print the dylib URL."""

import argparse
import json
import subprocess
import sys
import time


def run(*args, check=True):
    return subprocess.run(args, check=check, capture_output=True, text=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default="xerruyz-bot/flappybird-ios")
    ap.add_argument("--ref", default="main")
    ap.add_argument("--workflow", default="build-dylib.yml")
    ap.add_argument("--wait", type=int, default=600)
    args = ap.parse_args()

    run("git", "add", "-A")
    diff = run("git", "diff", "--cached", "--quiet", check=False)
    if diff.returncode != 0:
        run("git", "commit", "-m", "Update tweak")
    run("git", "push", "origin", args.ref)

    run("gh", "workflow", "run", args.workflow, "--ref", args.ref)
    print("workflow dispatched", file=sys.stderr)

    deadline = time.time() + args.wait
    run_url = None
    conclusion = None
    while time.time() < deadline:
        listed = run("gh", "run", "list", "--workflow", args.workflow,
                    "--branch", args.ref, "--limit", "1", "--json",
                    "databaseId,url,conclusion")
        runs = json.loads(listed.stdout or "[]")
        if runs:
            run_url = runs[0]["url"]
            conclusion = runs[0].get("conclusion")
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

    assets = run("gh", "release", "view", "fbios-latest", "--json",
                 "assets").stdout
    data = json.loads(assets or '{"assets":[]}')
    for asset in data.get("assets", []):
        if asset["name"].endswith(".dylib"):
            print(asset["url"])
            return 0
    print("release has no dylib asset", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())