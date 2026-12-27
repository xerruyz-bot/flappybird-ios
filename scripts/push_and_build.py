#!/usr/bin/env python3
"""Commit/push the tweak, trigger one build, and print the dylib URL.

Before dispatching it cancels queued/running runs for the workflow so a push
never produces two builds, then polls the new run and prints its asset URL.
"""

import argparse
import json
import subprocess
import sys
import time


def run(*args, check=True):
    return subprocess.run(args, check=check, capture_output=True, text=True)


def newest_run_id(workflow, ref):
    out = run("gh", "run", "list", "--workflow", workflow, "--branch", ref,
              "--limit", "1", "--json", "databaseId", check=False).stdout
    runs = json.loads(out or "[]")
    return runs[0]["databaseId"] if runs else 0


def cancel_pending(workflow, ref):
    out = run("gh", "run", "list", "--workflow", workflow, "--branch", ref,
              "--limit", "50", "--json", "databaseId,status", check=False).stdout
    runs = json.loads(out or "[]")
    for r in runs:
        if r.get("status") in ("queued", "in_progress"):
            print(f"canceling run {r['databaseId']} ({r['status']})", file=sys.stderr)
            run("gh", "run", "cancel", str(r["databaseId"]), check=False)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default="xerruyz-bot/flappybird-ios")
    ap.add_argument("--ref", default="main")
    ap.add_argument("--workflow", default="build.yml")
    ap.add_argument("--wait", type=int, default=600)
    args = ap.parse_args()

    run("git", "add", "-A")
    diff = run("git", "diff", "--cached", "--quiet", check=False)
    if diff.returncode != 0:
        run("git", "commit", "-m", "Update tweak")
    run("git", "push", "origin", args.ref)

    # Only one build at a time: kill anything still queued/running first.
    cancel_pending(args.workflow, args.ref)

    previous = newest_run_id(args.workflow, args.ref)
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
            run_id = runs[0]["databaseId"]
            run_url = runs[0]["url"]
            conclusion = runs[0].get("conclusion")
            # Ignore stale runs from before this dispatch.
            if conclusion and run_id != previous:
                break
            if conclusion and run_id == previous and previous != 0:
                # The dispatch may not have registered yet; wait briefly.
                time.sleep(5)
                continue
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