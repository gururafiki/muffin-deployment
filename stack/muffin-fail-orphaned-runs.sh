#!/usr/bin/env bash
# Fail the Dagster runs that a restart of the code location killed.
#
# A run executes as a child process of the code-location container (`DefaultRunLauncher` asks the
# code server to start it). When that container is replaced, every run it was executing dies, and
# its row stays STARTED. With `granularity: run` the dead run keeps its pool slot, so every later
# run in that pool queues behind a process that no longer exists. Dagster's run monitoring cannot
# notice: `DefaultRunLauncher` does not support worker health checks.
#
# The roll (`muffin-roll-ingest.sh`) fails the runs it interrupts. A DEPLOY restarts the same
# container whenever the Dagster config hash changes, and until 2026-12-23 it failed nothing. This
# script is the deploy's half, and its rule needs no list of interrupted runs: a run that started
# before the code-location container now running cannot be alive. When the deploy did not restart
# the container, every live run is newer than it and nothing is touched.
#
# Run on the node as root, after `docker stack deploy`.
set -euo pipefail

SERVICE=muffin_muffin-ingest
log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*"; }

# THE UPDATE MUST HAVE SETTLED, or the container read below is the one about to be replaced.
deadline=$((SECONDS + 300))
while :; do
  state="$(docker service inspect "$SERVICE" --format '{{if .UpdateStatus}}{{.UpdateStatus.State}}{{end}}')"
  case "$state" in
    updating | rollback_started) ;;
    *) break ;;
  esac
  [ "$SECONDS" -lt "$deadline" ] || { echo "$SERVICE is still updating after 300 s"; exit 1; }
  sleep 5
done

deadline=$((SECONDS + 300))
until cid="$(docker ps -qf "name=$SERVICE" | head -1)" && [ -n "$cid" ]; do
  [ "$SECONDS" -lt "$deadline" ] || { echo "no running $SERVICE container"; exit 1; }
  sleep 5
done
started="$(docker inspect "$cid" --format '{{.State.StartedAt}}')"
log "code location running since $started (update state: ${state:-none})"

deadline=$((SECONDS + 300))
until web="$(docker ps -qf name=muffin_dagster-webserver | head -1)" && [ -n "$web" ] \
      && docker exec "$web" python -c 'import dagster' </dev/null >/dev/null 2>&1; do
  [ "$SECONDS" -lt "$deadline" ] || { echo "the Dagster webserver never came up"; exit 1; }
  sleep 5
done

docker exec -i "$web" python - "$started" <<'PY'
import re
import sys
from datetime import datetime, timezone

from dagster import DagsterInstance, DagsterRunStatus, RunsFilter

# Docker states nanoseconds and a Z; datetime takes at most microseconds.
stamp = re.sub(r"(\.\d{6})\d*", r"\1", sys.argv[1]).replace("Z", "+00:00")
container_start = datetime.fromisoformat(stamp).timestamp()

WHY = (
    "interrupted by a restart of the code location: its process was a child of the container a"
    " deploy replaced"
)
LIVE = [DagsterRunStatus.STARTING, DagsterRunStatus.STARTED, DagsterRunStatus.CANCELING]

instance = DagsterInstance.get()
failed = 0
for record in instance.get_run_records(filters=RunsFilter(statuses=LIVE)):
    run = record.dagster_run
    # STARTED carries its start time; STARTING and CANCELING are dated by their last status change.
    if run.status == DagsterRunStatus.STARTED and record.start_time is not None:
        began = record.start_time
    else:
        updated = record.update_timestamp
        if updated.tzinfo is None:
            updated = updated.replace(tzinfo=timezone.utc)
        began = updated.timestamp()
    if began >= container_start:
        continue
    if run.status == DagsterRunStatus.CANCELING:
        instance.report_run_canceled(run, message=WHY)
        print(f"{run.run_id[:8]}  {run.job_name}: CANCELING -> CANCELED")
    else:
        instance.report_run_failed(run, message=WHY)
        print(f"{run.run_id[:8]}  {run.job_name}: {run.status.value} -> FAILURE")
    failed += 1
print(f"{failed} run(s) older than the code location failed")
PY
