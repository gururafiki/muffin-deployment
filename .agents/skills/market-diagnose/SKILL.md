---
name: market-diagnose
description:
  Work out why a market-data resource is failing or a backlog is stuck. Use when a
  refresh returns an error, a backlog will not shrink, a page shows no numbers, or
  market-verify fails. Starts from the failure modes this pipeline has actually
  had, in the order they are worth checking.
license: GPL-3.0
metadata:
  author: muffin
  version: '1.0.0'
---

# Diagnose a market-data failure

Check these in order. Each one has actually happened, and the earlier ones are cheaper.

**If a Grafana alert named the backlog, start from it.** Replay the rule's own query
(`muffin-grafana-dashboards` § Which alerts are firing) before reading anything else. Of the three
alerts firing on 2026-10-20, two were real stalls weeks old, and the third was a rule I had shipped
that cried wolf.

## 0. Is a deploy running?

Migrations drop and recreate the serving views. A read taken in that window fails with
`42P01 relation does not exist`, a missing column, or a statement timeout — and looks exactly like a
bug. **Three separate failures were diagnosed as bugs before this was recognised.**

```bash
gh run list --workflow="Deploy to Oracle Cloud" --limit 1 --json status
```

If one is in progress, wait and re-check before investigating anything.

## 1. Read the error — the resource now tells you

A failed resource answers **HTTP 200 with `"ok": false`** and the reason.

```bash
curl -sS -X POST "$BASE/functions/v1/market-refresh" \
  -H "apikey: $SRV" -H "Authorization: Bearer $SRV" -H 'Content-Type: application/json' \
  -d '{"resource":"security-wikidata-industries","force":true}'
```

**A 410 names the lane that replaced the resource.** The Yahoo company family (profiles,
industries, fundamentals, share stats, officers, quarters, dividends, metrics) left the edge on
2026-10-18, after prices (2026-09-12) and the universe (2026-09-26); SEC's facts, filings and
insider trades left on 2026-11-07, and the segment parsers and filing walkers of all four
regulators (SEC, CNINFO, DART, NSE) by 2026-11-16, and company news, the earnings calendar and
history, and macro on 2026-11-21/22. Diagnose those in Dagster (`muffin-dagster-operations`), not
here. Only `security-wikidata-industries` and the observability resources remain.

**A bare `error code: 502` with no body means the WORKER DIED** — look at memory or a runaway loop,
not at your error handling. Application failures do not look like that any more.

**Then ask whether the same report repeats.** A resource that fails on the same subject every run
still reports `ok: true`, so the stalled-resource alert counts it as working. And a queue stuck on
its last item sits under the backlog alerts' floors. This sweep lists every resource whose last
eight `ok` runs carry an identical report that failed, or wrote nothing while work remained:

```bash
ssh muffin 'docker exec -i $(docker ps -qf name=muffin_supabase-db) psql -U postgres -d postgres -At -F " | "' <<'SQL'
set statement_timeout = '30s';
with r as (
  select resource, written, failed, remaining,
         left(coalesce(report->>'lastError', error, ''), 60) as last_error,
         row_number() over (partition by resource order by started_at desc) as rn
  from market.refresh_run
  where started_at > now() - interval '3 days' and ok and not coalesce(skipped, false)
)
select resource, count(*) as runs, max(failed) as failed, max(written) as written,
       max(remaining) as remaining, max(last_error) as last_error
from r where rn <= 8
group by resource
having count(*) >= 6
   and count(distinct (coalesce(written, -1), coalesce(failed, -1), coalesce(remaining, -1), last_error)) = 1
   and (coalesce(max(failed), 0) > 0 or (coalesce(max(written), 0) = 0 and coalesce(max(remaining), 0) > 0));
SQL
```

On 2026-10-20 it named exactly two resources, both invisible to every alert:
- `earnings-history`, asking for the window ending 2016-06-30 every hour since 2026-09-06 (retired
  2026-11-21: Nasdaq answers `data: null` for those days, and the Dagster lane records that as an
  empty day instead of retrying it);
- `security-segments`, failing on one 2014 10-Q every five minutes since 2026-09-30.

Umbrella note: `docs/deferred/2026-10-20-a-resource-can-repeat-the-same-failure-for-weeks.md`.

## 2. Is the provider rate-limiting us?

The single most common cause. yfinance under throttle answers **200 with no rows** rather than
erroring, so every count stays plausible.

Signatures, any of which is decisive:

```
YFRateLimitError: Too Many Requests
(provider is RATE-LIMITING — no symbol blamed)
throttledOut: true
```

**Response: stop and wait.** Do not retry harder — every refused request pushes the limit further
out. The resources stop themselves on the first throttle now, so a short run is the system working.

## 3. Is it the cache, the proxy or our client, rather than the provider?

Every edge call reaches its provider through `http-cache`, and openbb calls also pass through a
client library inside `openbb-api`. Each of those layers has hidden a provider's real answer for
weeks.

**Read the cache's line for the URL first.** The log line starts with `$upstream_cache_status`
(`HIT`, `MISS`, `STALE`, `UPDATING`, `BYPASS`, `EXPIRED`):

```bash
ssh muffin 'docker service logs muffin_http-cache --since 2h 2>&1 | grep "price_target?symbol=AAPL" | tail -3'
```

- **`STALE … -> 200` while the provider is failing.** When an entry expires, nginx serves it and
  refreshes it in the background. A refresh answered with a status nginx does not store (400, 403,
  404) leaves the entry in place, so a URL asked regularly keeps its last 200 for as long as the
  provider fails that way. finviz refused openbb-api from about 2026-09-30, and AAPL's cached price
  targets "answered" every run for three weeks, so the resource reported the provider healthy.
  **A control or health probe answered by the cache proves nothing.** Send it with
  `X-Muffin-Cache-Bypass: 1`, which is what the edge's `{ uncached: true }` does.
- **`upstream sent too big header` beside a 502** is nginx's own buffer, not the provider. NSE sent
  4,226 bytes of response headers on 2026-10-03.

**Then ask once past the cache, from inside the overlay.** The header maps to
`proxy_cache_bypass`, so the provider answers this request and a fresh 200 replaces the stored
entry. The cache logs it as `BYPASS`:

```bash
ssh muffin 'docker exec -i $(docker ps -qf name=muffin_muffin-ingest) python -' <<'PY'
import httpx
r = httpx.get("http://http-cache:8080/openbb/api/v1/equity/estimates/price_target",
              params={"symbol": "AAPL", "provider": "finviz"},
              headers={"X-Muffin-Cache-Bypass": "1"}, timeout=60)
print(r.status_code, len(r.json().get("results", [])) if r.status_code == 200 else r.text[:300])
PY
```

**If the provider refuses, ask it from a second client on the same node before blaming the
node.** muffin-ingest imports openbb in-process, so it is the obvious second client. On 2026-10-20
it got 20 AAPL price targets from finviz in the same minute that openbb-api got 403s. openbb-api's
image (built 2026-08-10) carried finvizfinance 1.3.0, whose 2020 User-Agent finviz now refuses;
muffin-ingest carried 1.5.0. Compare the client library in both images:

```bash
ssh muffin 'for s in muffin_openbb-api muffin_muffin-ingest; do echo "$s $(docker exec $(docker ps -qf name=$s) python -c "import importlib.metadata as m; print(m.version(\"finvizfinance\"))" < /dev/null)"; done'
```

The fix for an outdated client is a rebuild that moves only that package (`muffin-deploy`,
§ Pick the path).

## 4. Is the backlog emptying by MARKING rather than by WORKING?

The nastiest failure this pipeline has had, because it reads as success.

```bash
# Marked as unanswerable today, versus classified today
curl -sS -o /dev/null -D - "$BASE/rest/v1/security?select=security_id&security_type_code=eq.equity&statement_currency_missing_at=gte.$(date -u +%F)" \
  -H "apikey: $SRV" -H "Authorization: Bearer $SRV" -H 'Accept-Profile: market' -H 'Prefer: count=exact'
```

**The decisive check is absurdity, not volume** — a legitimate drain does mark thousands:

```bash
# US mega-caps carrying a negative cache. Should be ~0. It read 109 of 213 during the incident,
# on industry_missing_at (dropped 2026-11-22). statement_currency_missing_at is SEC's mark.
curl -sS -o /dev/null -D - \
  "$BASE/rest/v1/security?select=security_id&country_iso2=eq.US&market_cap=gt.50000000000&statement_currency_missing_at=not.is.null" \
  -H "apikey: $SRV" -H "Authorization: Bearer $SRV" -H 'Accept-Profile: market' -H 'Prefer: count=exact'
```

If mega-caps are marked, use `market-repair-negative-cache`.

## 5. Is the backlog view even satisfiable?

A view can be valid SQL and express something that can never be satisfied, so the resource reports
progress forever while re-fetching the same rows.

The signature: a `where … is null` predicate on a **second** table reached through an *unrestricted*
first join. `pending_industry` had exactly this and re-fetched the same top-300 for weeks —
`classified: 282` every run, 345 securities with an industry against 8,412 with a sector.

Take the queue's head and check each subject against the state the handler writes when it is done.
Anything already done must NOT still be queued:

```bash
curl -sS "$BASE/rest/v1/pending_wikidata?select=security_id&limit=5" \
  -H "apikey: $SRV" -H "Authorization: Bearer $SRV" -H 'Accept-Profile: market'
# then check those ids for the rows or the stamp the handler writes
```

`pending_industry`, its offline test (`backlogs-are-satisfiable.sql`) and `market-verify` check 7b
left together on 2026-10-24. The drain-simulating tests (`a-page-must-advance.sql`,
`a-queue-must-reach-every-company.sql`) are the shape to copy for a new backlog.

**Does the handler's done-stamp land?** An UPDATE that matches no row is not an error, so a handler
that stamps its subject done reports success while the subject stays queued. `in-filings` stamped
`security_filer.history_walked_at`, a row it creates only when NSE lists something. Six companies
NSE lists nothing for therefore headed `pending_in_history` from about 2026-10-06 to 10-20, with
289 queued behind them (that view and the handler left with Phase 6, 2026-11-20). The signature is the same head in consecutive runs, `ok: true` and nothing
written. Take the queue's head and check that the row the handler updates exists for each. Since
muffin-deployment#453 that handler selects what its stamp matched.

## 6. Is it a grant, or the PostgREST schema cache?

A brand-new table is invisible over the API until PostgREST reloads, and `notify pgrst` is not
reliable. Symptom: `PGRST205`, or `permission denied for table X`.

**The migration tests run as superuser, so they prove nothing about grants.** Check as the role that
actually fails, and remember `anon` has a **3-second statement timeout** while `service_role` has
none — a view that answers service_role in 7s gives anon `57014 canceling statement due to statement
timeout`. That is a performance problem, not RLS.

## 7. Is the symbol simply wrong?

"The provider has no data for this security" is frequently "we asked using the wrong name".
OpenFIGI's `ticker` is the Bloomberg spelling: `BRK/B`, `WALMEX*.MX`, `6.HK` (should be `0006.HK`),
`ESSITYB.ST` (should be `ESSITY-B.ST`). The Dagster symbology ladder's Yahoo rung
(`raw_yahoo_symbol`) asks Yahoo for the ISIN's home listing: backfill the security's
`symbology_subject` partition rather than editing by hand.

## 8. Is a segment split on the wrong axis, or over its target?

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

**Read the whole error, not a truncated one.** `Error getting data for ITGR -> YFR…` reads as an
ordinary symbol failure; the full text was `YFRateLimitError`. A wrong rule was designed on that
misreading and would have negative-cached thousands of innocent securities.
