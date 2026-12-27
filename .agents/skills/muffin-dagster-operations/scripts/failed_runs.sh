#!/usr/bin/env bash
# failed_runs.sh [hours, default 12]: every failed run, grouped by what it ran and the error that ended it.
# A run a restart stopped has NO step error, so real faults stand apart from the runs a roll killed.
# "restarted" counts how many have a re-execution.
timeout 50 ssh -o ServerAliveInterval=10 muffin 'docker exec -i $(docker ps -qf name=muffin_supabase-db) psql -U postgres -d dagster -tA' <<Q | python3 -c "
import sys,json,collections
C=collections.OrderedDict()
for l in sys.stdin:
    p=l.rstrip('\n').split('|',4)
    if len(p)<5: continue
    rid,end,what,re_,ev=p; e=''
    if ev:
        d=((json.loads(ev)['dagster_event'].get('event_specific_data') or {}).get('error') or {})
        while d: e=(d.get('cls_name') or '')+': '+(d.get('message') or '').strip().split(chr(10))[0][:110]; d=d.get('cause')
    k=(what[:60],e or 'no step error (restarted or never started)'); C.setdefault(k,[0,end,end,0]); c=C[k]; c[0]+=1; c[2]=end; c[3]+=int(re_)
for (w,e),(n,a,b,r) in C.items(): print(f'{n:3} {a[5:16]}..{b[11:16]}  restarted {r}  {w}  | {e}')
"
select r.run_id, to_timestamp(r.end_time) at time zone 'utc', coalesce((select string_agg(distinct a.asset_key,',') from event_logs a where a.run_id=r.run_id and a.dagster_event_type='ASSET_MATERIALIZATION_PLANNED'), r.pipeline_name), (select count(*) from run_tags c where c.key='dagster/parent_run_id' and c.value=r.run_id), (select replace(event,'|','/') from event_logs e where e.run_id=r.run_id and e.dagster_event_type='STEP_FAILURE' order by id limit 1)
from runs r where r.status='FAILURE' and r.end_time > extract(epoch from now()-interval '${1:-12} hours') order by r.end_time;
Q
