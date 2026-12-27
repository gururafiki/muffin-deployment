#!/usr/bin/env python3
"""A company whose business lines changed must not wait hours for its row in the served table.

`security_segment_spine` is what the Business lines dashboard, the coverage counts and
`derive_segment_classification` read. Triggers on the segment figures list each changed company in
`segment_spine_due`, and Dagster's hourly `serving_tables` job updates those companies and clears them
(muffin-deployment 20261227120000). If that job stops, the list only grows, and the table keeps serving
what it held: this check is what says so. The table was once frozen for ten days (2026-09-23 to 10-03)
while every run around it reported success.

It asserts the AGE of the oldest waiting company, not their number: a large re-read queues thousands at
once and the job works through them.

What it cannot see is a change that never reached the list. The daily `segment_spine_rebuild` job
computes the whole table and compares, and its Dagster check fails on a difference.
"""
import contextlib
import io
import json
import os
import sys
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone

# Read lazily, not at import: `--self-test` needs no database.
BASE = os.environ.get("BASE", "").rstrip("/")
SRV = os.environ.get("SRV", "")
UA = "muffin-market-verify/1.0"

# The job runs hourly. Three hours is two missed runs plus the time a large batch takes.
STALE_AFTER_HOURS = 3


def get(path):
    req = urllib.request.Request(
        f"{BASE}/rest/v1/{path}",
        headers={"apikey": SRV, "Authorization": f"Bearer {SRV}",
                 "Accept-Profile": "market", "User-Agent": UA},
    )
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode())


def main():
    if not BASE or not SRV:
        print("::error::BASE and SRV must be set for the live check (use --self-test offline)")
        return 1
    try:
        served = get("security_segment_spine?select=security_id&limit=1")
        waiting = get("segment_spine_due?select=security_id,changed_at&order=changed_at&limit=1")
    except urllib.error.HTTPError as e:
        # PostgREST names the cause in the body.
        print(f"::error::business lines — HTTP {e.code}: {e.read().decode(errors='replace')[:300]}")
        return 1
    except urllib.error.URLError as e:
        print(f"::error::business lines — could not read the list of waiting companies: {e}")
        return 1

    # An empty table with nothing waiting is not "up to date".
    if not served:
        print("::error::business lines — the served table is empty")
        return 1
    if not waiting:
        print("  ok  business lines: no company is waiting for its update")
        return 0
    at = datetime.fromisoformat(waiting[0]["changed_at"].replace("Z", "+00:00"))
    hours = (datetime.now(timezone.utc) - at).total_seconds() / 3600
    if hours > STALE_AFTER_HOURS:
        print(
            f"::error::business lines — {waiting[0]['security_id']} has waited {hours:.1f}h for its update, "
            f"threshold {STALE_AFTER_HOURS}h. Dagster's `serving_tables` job is not keeping up or not running"
        )
        return 1
    print(f"  ok  business lines: the longest wait is {hours:.1f}h (threshold {STALE_AFTER_HOURS}h)")
    return 0


def self_test() -> int:
    """Drive the real decision over synthetic answers, with no database. Runs in quality.yml."""
    now = datetime.now(timezone.utc)
    row = [{"security_id": "a"}]

    def due(hours):
        return [{"security_id": "a", "changed_at": (now - timedelta(hours=hours)).isoformat()}]

    cases = [
        ("nothing waiting", row, [], 0),
        ("changed an hour ago", row, due(1), 0),
        ("waiting four hours: the job stopped", row, due(4), 1),
        ("waiting for ten days, the incident of September", row, due(240), 1),
        ("an empty table with nothing waiting", [], [], 1),
    ]
    global get, BASE, SRV
    kept, failures = (get, BASE, SRV), 0
    BASE, SRV = BASE or "http://self-test", SRV or "self-test"
    try:
        for name, served, waiting, want in cases:
            get = lambda path, s=served, w=waiting: s if path.startswith("security_segment_spine") else w
            with contextlib.redirect_stdout(io.StringIO()):
                rc = main()
            failures += rc != want
            print(f"  {'ok  ' if rc == want else 'FAIL'} {name} -> rc={rc}, wanted {want}")
    finally:
        get, BASE, SRV = kept
    print("  self-test passed" if not failures else f"  {failures} self-test failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(self_test() if "--self-test" in sys.argv else main())
