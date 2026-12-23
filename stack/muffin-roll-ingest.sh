#!/usr/bin/env bash
# Roll the three Dagster services onto the newest build of the image their spec already names.
#
# WHY THIS EXISTS. `muffin-ingest`'s `quality.yml` already builds and pushes an arm64 image on every
# push to main (`:latest` and `:<sha>`), and every service that runs it renders `:latest`. What was
# missing is the step that tells the node to pull it — so an asset change either waited for an
# unrelated deploy or was applied by hand. This is that step, in the repo, reviewed, and reachable
# only through the same trusted path as every other node action.
#
# It is deliberately NOT a deploy: no terraform, no ansible, no migrations re-applied, no config
# restaged. If a change touches `dagster.yaml`, the workspace, the compose file or the schema, this
# script is the wrong tool and a deploy is the right one.
#
# THE ONE DETAIL THAT MAKES OR BREAKS IT: the running spec carries the tag AND a digest —
#
#     ghcr.io/gururafiki/muffin-ingest:latest@sha256:31720d44042bb0...
#
# Passing that back to `docker service update --image` re-pins the OLD digest, so the command
# succeeds, the tasks restart, and the node keeps running exactly the image it was already running.
# A silent no-op that reads as a successful roll. So the old digest is stripped, the tag is pulled,
# and the digest THE PULL resolved is pinned in its place. The before and after images are printed
# so the roll can be seen to have done something.
#
# AND THE ROLL IS THE ONLY THING THAT MOVES THIS IMAGE (Phase 4 decision 19). It writes the same
# `<tag>@sha256:<digest>` string `docker stack deploy` writes, and the deploy renders the string the
# code location's spec holds, so a deploy finds nothing to change and never restarts Dagster. Until
# 2026-10-11 the roll wrote the BARE tag, so the first deploy after any roll replaced all three
# services (measured with a throwaway stack: a bare-tag roll then a deploy created a task, a pinned
# roll then a deploy of the same string created none). See muffin-umbrella
# docs/deferred/2026-09-26-a-deploy-rolls-the-ingest-image.md.
set -euo pipefail

SERVICES=(muffin_muffin-ingest muffin_dagster-daemon muffin_dagster-webserver)
CODE_LOCATION_HOST=muffin-ingest
CODE_LOCATION_PORT=4000

log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*"; }

# A roll restarts the code location, and a run executes as a subprocess OF the code location — so
# anything in flight dies with it. Report rather than refuse: the count is what tells you whether to
# care, and blocking on it would make the roll unusable exactly when a bad build needs replacing.
#
# THE IDS, NOT A COUNT, because what the roll kills it must also FAIL. A killed run's row stays
# `STARTED`, and with `granularity: run` it keeps its pool slot for ever, so every later run in that
# pool queues behind a process that no longer exists. Dagster's run monitoring cannot notice:
# `DefaultRunLauncher` does not support worker health checks (`supports_check_run_worker_health` is
# the base class's False). Measured 2026-09-24: after the muffin-ingest#75 roll, `6c99d13c` held the
# `sql` slot, with the symbology backfill's runs queued behind it, until it was failed by hand.
#
# QUEUED runs are not at risk: a run the daemon dequeues while the code server restarts goes back in
# the queue (`max_user_code_failure_retries` in dagster.yaml). Before that setting, the 2026-12-23
# roll failed four queued runs at launch.
inflight_ids() {
  docker exec "$(docker ps -qf name=muffin_supabase-db | head -1)" \
    psql -U postgres -d dagster -tAc \
    "select run_id from runs where status in ('STARTED','STARTING','CANCELING')" </dev/null 2>/dev/null
}

if ids="$(inflight_ids)"; then
  running="$(printf '%s' "$ids" | grep -c . || true)"
  if [ "$running" != "0" ]; then
    echo "::warning::${running} run(s) in flight; the roll interrupts them, then reports them failed"
  fi
fi

# THE RUNNING CONTAINER'S IMAGE, NOT THE SPEC'S — and the first version of this script got it
# wrong in the direction that matters. After `docker service update --image <tag>` the spec carries
# the tag with NO digest at all, so `${ref##*@}` returns the whole tag and a no-op roll printed
# exactly what a successful one printed. A report that cannot distinguish the two certifies
# everything, which is the failure this whole codebase keeps recording.
running_image() {
  local cid
  cid="$(docker ps -qf "name=$1" | head -1)"
  [ -n "$cid" ] || { echo ""; return; }
  docker inspect "$cid" --format '{{.Image}}' 2>/dev/null || echo ""
}

# PULL FIRST, AND FAIL IF IT FAILS — because `docker service update` DOES NOT TELL YOU.
#
# On 2026-09-11 eight rolls in an afternoon filled `/` (containerd's root has no `data-root`
# override and lives on the 45 GB boot volume, not on /mnt/data). The ninth pull died with
#
#     failed to copy: ... no space left on device
#
# and `docker service update --force --image :latest` then resolved the tag to the digest the node
# ALREADY HAD, recreated the tasks, and succeeded. This script reported
# `muffin_muffin-ingest unchanged sha256:99b71a…` — indistinguishable from a roll that was already
# current. Three rolls were reported as successful while the node kept running old code, and it was
# only caught because an asset that should have existed could not be imported.
#
# A report that cannot tell "already current" from "could not pull" certifies everything. The pull
# is therefore explicit, its failure is fatal, and the headroom is printed either way.
log "disk before pull: $(df -h / | awk 'NR==2 {print $4" free ("$5" used)"}')"
IMAGE_TAG=""
for svc in "${SERVICES[@]}"; do
  ref="$(docker service inspect "$svc" --format '{{.Spec.TaskTemplate.ContainerSpec.Image}}')"
  IMAGE_TAG="${ref%%@*}"
done
if ! pull_output="$(docker pull "$IMAGE_TAG" 2>&1)"; then
  echo "::error::pull of $IMAGE_TAG failed — the roll would have silently kept the old image"
  printf '%s\n' "$pull_output" | tail -5
  df -h / | tail -1
  exit 1
fi
log "pulled $IMAGE_TAG"

# THE DIGEST THE PULL RESOLVED, from the image the tag now names. Refuse rather than fall back to
# the bare tag: a bare tag is exactly the string the next deploy would rewrite, which is a restart of
# Dagster nobody asked for.
REPO="${IMAGE_TAG%:*}"
PULLED="$(docker image inspect "$IMAGE_TAG" --format '{{range .RepoDigests}}{{println .}}{{end}}' \
          | grep -F "${REPO}@sha256:" | head -1 || true)"
if [ -z "$PULLED" ]; then
  echo "::error::cannot read the digest $IMAGE_TAG was pulled at; refusing to roll onto a bare tag"
  exit 1
fi
PINNED="${IMAGE_TAG}@${PULLED#*@}"
log "pinning $PINNED"

# WHICH RUNS THIS ROLL IS ABOUT TO KILL — read as late as possible, after the pull, so a run started
# in between is a matter of seconds rather than of however long the pull took.
if ! interrupted="$(inflight_ids)"; then
  interrupted=""
  echo "::warning::could not list the runs in flight; any this roll interrupts must be failed by hand"
fi
# Said on every exit after this point, including the failures below: the runs are dead whether or
# not the new build loads, and the operator dealing with a broken build should not also have to
# discover that the queue is stuck.
still_held() {
  [ -z "$interrupted" ] || echo "::error::interrupted and still holding their pool slots: $(printf '%s' "$interrupted" | tr '\n' ' ')"
}

declare -A BEFORE
for svc in "${SERVICES[@]}"; do
  ref="$(docker service inspect "$svc" --format '{{.Spec.TaskTemplate.ContainerSpec.Image}}')"
  BEFORE["$svc"]="$(running_image "$svc")"
  tag="${ref%%@*}"
  log "rolling $svc  (tag $tag, running ${BEFORE[$svc]:-unknown})"
  # --force so the tasks are recreated even when the digest is unchanged; --image PINNED to what the
  # pull just resolved, never the old digest and never the bare tag.
  docker service update --quiet --force --image "$PINNED" "$svc" >/dev/null
done

log "waiting for the code location to serve"
# NOT a replica count. Every one of these services reported 1/1 at some point while crash-looping
# during Phase 1, which is why the check drives the thing rather than watching it.
deadline=$((SECONDS + 180))
until docker exec "$(docker ps -qf name=muffin_dagster-daemon | head -1)" \
        dagster api grpc-health-check -h "$CODE_LOCATION_HOST" -p "$CODE_LOCATION_PORT" </dev/null >/dev/null 2>&1; do
  [ "$SECONDS" -lt "$deadline" ] || { echo "::error::gRPC server never reported SERVING"; still_held; exit 1; }
  sleep 5
done
log "gRPC SERVING"

# SERVING IS NOT LOADED. `dagster api grpc` answers the health check while its definitions are in
# error — that separation is the whole point of running the code location out of process, so the UI
# can report a broken build instead of disappearing with it. The only honest question is what the
# webserver says the location's load status is.
log "asking the webserver whether the definitions loaded"
deadline=$((SECONDS + 180))
while :; do
  if docker exec -i "$(docker ps -qf name=muffin_dagster-webserver | head -1)" python - <<'PY'
import json, sys, urllib.request

Q = """{ workspaceOrError { __typename
      ... on Workspace { locationEntries { name loadStatus
          locationOrLoadError { __typename ... on PythonError { message } } } }
      ... on PythonError { message } } }"""
req = urllib.request.Request(
    # 127.0.0.1, never localhost: the container resolves localhost to ::1 as well, and the server
    # binds IPv4 only, so the probe gets "connection refused" against a healthy process.
    "http://127.0.0.1:3000/graphql",
    data=json.dumps({"query": Q}).encode(),
    headers={"Content-Type": "application/json"},
)
body = json.load(urllib.request.urlopen(req, timeout=30))
ws = body["data"]["workspaceOrError"]
if ws["__typename"] != "Workspace":
    print("workspace error:", ws.get("message", ws)); sys.exit(1)

bad = 0
for e in ws["locationEntries"]:
    err = e["locationOrLoadError"] or {}
    if e["loadStatus"] != "LOADED" or err.get("__typename") == "PythonError":
        bad += 1
        print(f"{e['name']}: {e['loadStatus']} {err.get('message', '')[:800]}")
    else:
        print(f"{e['name']}: LOADED")
sys.exit(1 if bad else 0)
PY
  then
    break
  fi
  [ "$SECONDS" -lt "$deadline" ] || { echo "::error::code location did not load"; still_held; exit 1; }
  sleep 10
done

echo
echo "== images =="
unknown=0
for svc in "${SERVICES[@]}"; do
  after="$(running_image "$svc")"
  if [ -z "$after" ]; then
    printf '%-28s ::error::could not read the running image\n' "$svc"
    unknown=1
  elif [ "$after" = "${BEFORE[$svc]}" ]; then
    printf '%-28s unchanged %s\n' "$svc" "$after"
  else
    printf '%-28s %s -> %s\n' "$svc" "${BEFORE[$svc]:-unknown}" "$after"
  fi
done
# An unreadable image is a BROKEN REPORT, not a quiet one. "unchanged" is a legitimate outcome —
# rolling when nothing new has been pushed — but it has to be a thing this script observed rather
# than a thing it failed to observe.
[ "$unknown" -eq 0 ] || { echo "::error::the roll cannot say what is running"; exit 1; }

# THE SPEC IS WHAT THE NEXT DEPLOY READS, so it is checked too: a service left on any other string
# would be replaced by that deploy, which is the restart this roll exists to prevent.
echo
echo "== specs =="
unpinned=0
for svc in "${SERVICES[@]}"; do
  spec="$(docker service inspect "$svc" --format '{{.Spec.TaskTemplate.ContainerSpec.Image}}')"
  if [ "$spec" = "$PINNED" ]; then
    printf '%-28s pinned\n' "$svc"
  else
    printf '%-28s ::error::spec is %s, not %s\n' "$svc" "$spec" "$PINNED"
    unpinned=1
  fi
done
[ "$unpinned" -eq 0 ] || { echo "::error::a deploy would replace the services left unpinned"; still_held; exit 1; }

# FAIL WHAT THE ROLL KILLED. Only runs recorded before the update and still live now: a run that
# finished before the container went was never interrupted, and one started since belongs to the
# new code location, so neither is touched. CANCELING becomes CANCELED, since that is what was
# asked for. A failure here is an error, not a warning — the roll itself worked, but the queue
# behind these runs will not move until someone does this by hand.
if [ -n "$interrupted" ]; then
  echo
  echo "== interrupted runs =="
  # shellcheck disable=SC2086  # one argument per run id; they are UUIDs
  if ! docker exec -i "$(docker ps -qf name=muffin_dagster-webserver | head -1)" python - $interrupted <<'PY'
import sys

from dagster import DagsterInstance, DagsterRunStatus

WHY = "interrupted by an image roll: its process was a child of the code location the roll replaced"
instance = DagsterInstance.get()
for run_id in sys.argv[1:]:
    run = instance.get_run_by_id(run_id)
    if run is None:
        print(f"{run_id[:8]}  no longer exists")
    elif run.status in (DagsterRunStatus.STARTING, DagsterRunStatus.STARTED):
        instance.report_run_failed(run, message=WHY)
        print(f"{run_id[:8]}  {run.job_name}: {run.status.value} -> FAILURE")
    elif run.status == DagsterRunStatus.CANCELING:
        instance.report_run_canceled(run, message=WHY)
        print(f"{run_id[:8]}  {run.job_name}: CANCELING -> CANCELED")
    else:
        print(f"{run_id[:8]}  {run.job_name}: {run.status.value}, finished before the roll, left alone")
PY
  then
    still_held
    exit 1
  fi
fi
