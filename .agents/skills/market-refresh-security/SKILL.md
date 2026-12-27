---
name: market-refresh-security
description:
  Refresh ONE company now, by launching its Dagster company-lane run (profile, fundamentals,
  statements, news, estimates). Use when someone says a specific stock page looks stale, empty or
  wrong, or names a ticker to update. Costs a handful of requests.
license: GPL-3.0
metadata:
  author: muffin
  version: '2.0.0'
---

# Refresh one company

The company lane (`yahoo_companies`) visits each company once a week, a seventh of them a day from
03:30 UTC. To have one sooner, launch its partition by hand with everything asked again:

```bash
G='docker exec -i $(docker ps -qf name=muffin_dagster-webserver) python -'
S=.claude/skills/muffin-dagster-operations/scripts/dagster_gql.py      # from the umbrella
# 1. The partition is the company's id. Any symbol of any of its listings finds it:
ssh muffin "docker exec \$(docker ps -qf name=muffin_supabase-db) psql -U postgres -d postgres -tAc \
  \"select security_id, symbol from market.symbol_security where symbol = 'NESN.SW'
    union select security_id, current_symbol from market.symbol_alias where symbol = 'NESN.SW'\"" < /dev/null
# 2. The run:
ssh muffin "$G job --name yahoo_companies --partitions <security_id> --reason one-company \
  --max-runtime 600 --op-config raw_yahoo_company.force=true" < $S
```

Then read what it wrote (`muffin-dagster-operations`, `scripts/run_events.py` over the run id).

**Prices and returns are not part of it.** The price lane sweeps about 2,500 companies a night from
00:00 UTC. A company whose page shows no chart is a question about its symbol: see `market-diagnose` § 4.

A run by hand does not move the rotation, and it never marks a company as having no data.
