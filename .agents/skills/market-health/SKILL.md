---
name: market-health
description:
  Check whether the market data is actually healthy — coverage, backlog depth, and
  the shape assertions. Use when someone asks "how complete is the data", "is the
  ingestion working", before or after a big change, or to answer what is left.
  Reports what is real rather than what looks plausible.
license: GPL-3.0
metadata:
  author: muffin
  version: '1.0.0'
---

# Is the market data healthy?

## The quick answer: run the real verifier

```bash
gh workflow run market-verify.yml --ref main
```

39 assertions as `anon` — floors on the universe, zero-CUSIP and zero-ISIN checks, duplicate
detection, backlog satisfiability, fabricated-return tripwires, the mega-cap canary, per-country
symbol coverage, and resource health. It runs daily at 03:00 UTC anyway.

**It asserts SHAPE, not exceptions**, because every defect it was written for returned HTTP 200.

## Coverage, measured

```bash
BASE=https://supabase.rafiki.guru
ANON=<SUPABASE_ANON_KEY>
cnt() { curl -sS -o /dev/null -D - "$BASE/rest/v1/$1" \
  -H "apikey: $ANON" -H "Authorization: Bearer $ANON" \
  -H 'Accept-Profile: market' -H 'Prefer: count=exact' \
  | sed -n 's/.*content-range: [0-9*-]*\///Ip' | tr -d '\r'; }

E='security?security_type_code=eq.equity'
echo "equities:        $(cnt "$E&select=security_id")"
echo "  with a sector: $(cnt 'security_current?security_type_code=eq.equity&sector_id=not.is.null&select=security_id')"
echo "  with industry: $(cnt 'security_current?security_type_code=eq.equity&industry=not.is.null&select=security_id')"
echo "  with mkt cap:  $(cnt "$E&market_cap=not.is.null&select=security_id")"
echo "  fundamentals:  $(cnt 'security_fundamentals_current?select=security_id')"
```

Reference figures, 2026-08-13: 12,348 equities — fundamentals 92%, sector 89%, market cap 66%,
industry 61%, statements ~12.5%.


## Segment yield: which large companies have no business split

The Phase 6c measure, recorded on 2026-12-13 so readings compare (the earlier ones used a query
nobody kept). Run it on the node, read-only, as `supabase_admin` (about a minute).

```sql
set statement_timeout = '300s';
set default_transaction_read_only = on;
with large as (
  select s.security_id, coalesce(s.provider_country_iso2, s.country_iso2) country, c.market_cap_usd cap
    from market.security s
    join market.security_market_cap_usd c using (security_id)
   where s.security_type_code = 'equity' and c.market_cap_usd > 2e9),
missing as (
  select * from large l
   where not exists (select 1 from market.security_segment g
                      where g.security_id = l.security_id and g.metric_code = 'revenue'
                        and g.partition_id > 0 and g.parent_member is null
                        and g.period_ending >= date '2023-01-01'))
select (select count(*) from large) large, count(*) no_split, round(sum(cap) / 1e12, 2) cap_tn
  from missing;
-- By country: the same `missing`, then `group by country order by count(*) desc`.
```

2026-12-13: **2,105 of 5,891** large equities ($31.56 T) had no split. The largest gaps: India 183,
the US 170, China 167 ($4.61 T), Taiwan 156, Australia 109, Canada 107, Germany 98 and Switzerland
94. The last two are not indexed by filings.xbrl.org.

## Two traps when reading coverage

**1. `security_statement_current` returns ROWS, not securities** — about twelve per security
(3 statements x 4 periods). A row count reads as ~12x the real coverage; it once produced a "104%
coverage" figure, which is the kind of impossible number that means the metric is wrong rather than
the data. Count distinct securities instead, from `market.security_metric` (one probe per
security) or `coverage_current.with_statements`. The old backlog arithmetic
(`equities − pending_statements − statements_missing_at`) stopped meaning anything on 2026-10-18,
when `pending_statements` became SEC-only and Yahoo's statements moved to the company lane, and the
view itself was dropped on 2026-10-25 when `security-statements` retired (Phase 5 step 2b).

**2. The TOTAL security count is not the equity universe.** Bonds outnumber equities (15,159 vs
12,348) since the fixed-income funds were added. Every serving view and backlog filters
`security_type_code = 'equity'`, so a bug that retyped equities would empty the app while leaving
the total untouched. `market-verify` has a separate equity floor for exactly this.

## Backlog depth

```bash
for v in pending_wikidata pending_metrics pending_ttm; do
  printf '%-24s %s\n' "$v" "$(cnt "$v?select=security_id&limit=1")"   # needs SERVICE_ROLE, not anon
done
```

Symbols, prices, returns and the Yahoo company family have no `pending_*` view any more: the Dagster
lanes own them, and their state is partitions and asset checks (`muffin-dagster-operations`). The
company family's eight views left on 2026-10-24, and the SEC family's five (`pending_xbrl`,
`pending_filings`, `pending_filing_history`, `pending_insider`, `pending_eps_history`) on 2026-11-07.
The seven segment and filing-walker views (`pending_segments`, `pending_{kr,in,cn}_segments`,
`pending_{kr,in}_history`, `pending_cn_filings`) left on 2026-11-20; each regulator's segment lane
reports its queue as an asset check (`every_sec_filing_was_read`, `every_cninfo_report_was_read`,
`every_dart_filing_was_read`, `every_nse_filing_was_read`: never read, behind the parser).
`pending_news` left on 2026-11-25 (Phase 6b's contract): company news is the Dagster company lane's
since 2026-11-21, and `news_is_current` plus market-verify's 3-day count report it.

**Zero is only good news if it got there by working.** A backlog empties either by fetching the data
or by marking securities unanswerable, and the counts look identical. Cross-check:

```bash
# should be ~0 of ~213. The 2026-08-13 incident read 109 on industry_missing_at, which was
# dropped on 2026-11-22. statement_currency_missing_at is SEC's "asked, got no statements", which
# a US mega-cap cannot honestly earn.
cnt 'security?select=security_id&country_iso2=eq.US&market_cap=gt.50000000000&statement_currency_missing_at=not.is.null'
```

## Is every resource still running?

```bash
curl -sS "$BASE/rest/v1/refresh_log?select=resource,finished_at,ok,error&order=resource" \
  -H "apikey: $SRV" -H "Authorization: Bearer $SRV" -H 'Accept-Profile: market'
```

One row per resource, holding its LAST run. `ok: false` with an `error` is a resource telling you
what went wrong. A row with `finished_at: null` older than an hour is a worker that died mid-run —
the in-flight TTL is 2 minutes, so it is not blocking anything; it clears on the next successful run.

## What "healthy but incomplete" looks like right now

Genuinely blocked, and not by engineering:

- **GICS proper** — needs a licence. yfinance/finviz taxonomies are the proxy.
- **Total return / dividends** — everything is a *price* return, which understates high-yield markets.
- **Index membership** — FMP premium, partially substitutable by fund holdings.
- **FMP entirely** — openbb calls its v3 API, which now 403s for anyone without a pre-August-2025
  subscription. No key fixes this.

Structurally impossible: non-US UCITS funds, commodity trusts and pools (SLV, USO, DBC), unit
investment trusts (MDY) — none files N-PORT.
