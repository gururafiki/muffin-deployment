---
name: market-diagnose
description:
  Work out why market data is missing, stale or wrong. Use when an ingestion lane fails, a page shows
  no numbers, a Grafana alert fires, or market-verify fails. Starts from the failure modes this
  pipeline has actually had, in the order they are worth checking.
license: GPL-3.0
metadata:
  author: muffin
  version: '2.0.0'
---

# Diagnose a market-data failure

Everything that writes market data is a Dagster lane. Check these in order; each has happened, and the
earlier ones are cheaper.

## 0. Is a deploy or a backup running?

Migrations drop and recreate views, and a read in that window fails with `42P01`, a missing column or a
timeout. The nightly backup (03:00 to about 03:10 UTC) makes reads slow.

```bash
gh run list -R gururafiki/muffin-deployment --workflow deploy.yml --limit 1 --json status
```

## 1. Which lane, and what did it say?

Start from the alert if one fired: `muffin-grafana-dashboards` § *Which alerts are firing* reads them, and
each rule's own query names the rows it counts. Otherwise open the Pipeline dashboard's *Lanes against
their deadline*. Then, with `muffin-dagster-operations`:

- **A failed run**: the exception is in the event's `error`, not in `user_message`.
- **A run that succeeded and wrote nothing**: read its counters. Every lane counts what it asked, what
  answered, what was empty and what it never reached, and they add up to what it was asked for.
- **A lane that never ran**: its schedule or sensor's last tick. A tick that failed launches no run.

**A run that succeeded is not a run that is right.** Count the rows in the table, per date.

## 2. Is it the provider, the cache or our client?

A throttled provider may answer 200 with nothing in it. The lanes stop at the first refusal and leave the
rest unasked, so a short run is the system working. **Do not retry harder.**

Every provider except the ones openbb calls itself is asked through `http-cache`, whose log line starts
with its verdict (`HIT`, `MISS`, `STALE`, `BYPASS`):

```bash
ssh muffin 'docker service logs muffin_http-cache --since 2h 2>&1 | grep "<part of the url>" | tail -3'
```

- **`STALE … -> 200` while the provider is failing**: nginx serves an expired answer while its refresh
  fails, for as long as the provider fails. A health probe answered that way proves nothing.
- **`upstream sent too big header` beside a 502** is nginx's own buffer, not the provider.

Ask once past the cache, from inside the network; a fresh 200 replaces the stored one:

```bash
ssh muffin 'docker exec -i $(docker ps -qf name=muffin_muffin-ingest) python -' <<'PY'
import httpx
r = httpx.get("http://http-cache:8080/yahoo/v8/finance/chart/AAPL",
              params={"range": "5d", "interval": "1d"},
              headers={"X-Muffin-Cache-Bypass": "1"}, timeout=60)
print(r.status_code, r.text[:200])
PY
```

If the provider refuses, ask it from a second client on the same node before blaming the node: finviz
once refused an old client library for three weeks while a newer one, in the container beside it, was
answered.

## 3. Is it a grant, or the PostgREST schema cache?

A brand-new table is invisible over the API until PostgREST reloads, and `notify pgrst` is not
reliable. Symptom: `PGRST205`, or `permission denied for table X`.

**The migration tests run as superuser, so they prove nothing about grants.** Check as the role that
actually fails, and remember `anon` has a **3-second statement timeout** while `service_role` has
none — a view that answers service_role in 7s gives anon `57014 canceling statement due to statement
timeout`. That is a performance problem, not RLS.

## 4. Is the symbol simply wrong?

"The provider has no data for this security" is frequently "we asked using the wrong name".
OpenFIGI's `ticker` is the Bloomberg spelling: `BRK/B`, `WALMEX*.MX`, `6.HK` (should be `0006.HK`),
`ESSITYB.ST` (should be `ESSITY-B.ST`). The Dagster symbology ladder's Yahoo rung
(`raw_yahoo_symbol`) asks Yahoo for the ISIN's home listing: backfill the security's
`symbology_subject` partition rather than editing by hand.

## 5. Is a segment split on the wrong axis, or over its target?

A reader change is gated by counting splits, and a count passes a split filed on the wrong axis
(GN Store Nord's divisions as regions, 2026-11-28). After any segment re-read, run the signatures
over the served rows, read-only, with a statement timeout. Each takes minutes on `security_segment`.

```sql
-- A. A member on a GEOGRAPHY axis and on another kind's axis in one filing and period, that is
--    neither a place nor a residual: a business name filed as a region. The same names under
--    分行业 and 分产品, and a company whose reportable segments ARE regions (日本, 欧州), are
--    normal; places and residuals are taken out with the readers' own vocabulary, translated to
--    Postgres (`\b` is a backspace there, `\y` the word boundary).
with regulator(source_code, regulator) as (
  values ('edinet', 'edinet'), ('xbrl-org', 'esef'), ('cninfo', 'cninfo'),
         ('sec-segments', 'sec'), ('dart', 'dart'), ('nse', 'nse')),
rules as (
  select regulator, regexp_replace(pattern, '\\b', '\\y', 'g') pattern
    from market.segment_note_rule
   where (rule = 'member' and role = 'geography')
      or (rule = 'label' and role in ('adjustment', 'total', 'subtotal'))),
placed as (
  select s.source_code, s.security_id, s.accession_number, s.period_ending, s.member_code, a.kind
    from market.security_segment s
    left join lateral (select kind from market.segment_axis x where x.axis = s.axis
                        order by x.priority desc limit 1) a on true
   where s.partition_id > 0 and s.metric_code = 'revenue' and s.parent_member is null),
hits as (
  select source_code, security_id, accession_number, period_ending, member_code
    from placed group by 1, 2, 3, 4, 5
   having bool_or(kind = 'geography') and bool_or(kind is distinct from 'geography'))
select h.source_code, count(distinct (h.security_id, h.accession_number)) filings,
       count(*) members, (array_agg(distinct h.member_code))[1:8] examples
  from hits h join regulator g using (source_code)
 where h.member_code not like 'country:%'
   and split_part(h.member_code, ':', 2) !~* '^(その他|其他|other|others|all other)'
   and not exists (select 1 from market.segment_member_class c where c.member_code = h.member_code)
   and not exists (select 1 from market.segment_member m
                    where m.member_code = h.member_code and m.kind = 'geography')
   and not exists (select 1 from rules r where r.regulator = g.regulator
                    and split_part(h.member_code, ':', 2) ~* r.pattern)
 group by 1 order by 2 desc;
-- B. A placed revenue split adding up to more than its own target.
select source_code, count(*) splits
  from (select source_code, security_id, accession_number, axis, period_ending, partition_id
          from market.security_segment
         where metric_code = 'revenue' and partition_id > 0 and parent_member is null
           and reconciled_to > 0
         group by 1, 2, 3, 4, 5, 6
        having sum(value) > max(reconciled_to) * 1.005) x
 group by 1 order by 2 desc;
```

Measured 2026-12-12 (A in 141 s, read-only): before places and residuals were taken out, A
listed 3,352 EDINET filings, nearly all `その他` and regional reportable segments. After it, EDINET
18 (`EMEA`, `アセアン`: places the vocabulary lacks), ESEF 17 (`Mine & Forêts`, `Holdings et Divers`:
read them), SEC 177 (regional segments such as `amt:PropertyAfricaMember`), CNINFO 363 (numbered
business lines such as `1、物业管理` on a 分地区 axis: a lead for the CNINFO reader). Read the rows
the query lists before calling any of them a defect, and add a place the vocabulary lacks as a
`member` rule, not as an exception here.

## The rule underneath all of this

**Read the whole error, not a truncated one.** `Error getting data for ITGR -> YFR…` reads as an ordinary
symbol failure; the full text was `YFRateLimitError`.
