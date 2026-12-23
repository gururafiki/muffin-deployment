# Sum one asset's integer materialization counters per day, across every run that wrote it (a
# floor, a schedule, a sensor's waves), counting each run once: a range run reports one
# materialization per partition carrying the run's sums. backfill_counters.py does the same for
# one backfill.
#
# Usage, from the umbrella root (prepend the two variables):
#   { echo 'ASSET=raw_dart_filings DAYS=6'; cat .agents/skills/muffin-dagster-operations/scripts/asset_day_counters.sh; } \
#     | ssh muffin 'bash -s'
docker exec -i $(docker ps -qf name=muffin_supabase-db) psql -U supabase_admin -d dagster -tA -v asset="[\"$ASSET\"]" -v days="$DAYS" > /tmp/claude-mat.txt <<'SQL'
set statement_timeout = 60000;
select to_char(timestamp, 'MM-DD'), run_id, event from event_logs
 where asset_key = :'asset' and dagster_event_type = 'ASSET_MATERIALIZATION'
   and timestamp > now() at time zone 'utc' - make_interval(days => :days);
SQL
python3 - <<'PY'
import json, collections
by = collections.defaultdict(collections.Counter); runs = collections.defaultdict(set)
for line in open("/tmp/claude-mat.txt"):
    line = line.rstrip("\n")
    if line.count("|") < 2: continue
    day, run, ev = line.split("|", 2)
    try: d = json.loads(ev)
    except Exception: continue
    m = d["dagster_event"]["event_specific_data"]["materialization"]
    md = {e["label"]: e["entry_data"] for e in (m.get("metadata_entries") or [])}
    if run in runs[day]: continue
    runs[day].add(run)
    for k, v in md.items():
        if isinstance(v, dict) and v.get("__class__") == "IntMetadataEntryData": by[day][k] += v["value"]
for day in sorted(by):
    print(day, "runs=%d" % len(runs[day]), " ".join(f"{k}={v}" for k, v in sorted(by[day].items()) if v))
PY
rm -f /tmp/claude-mat.txt
