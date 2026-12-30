---
name: market-health
description:
  Check whether the market data is actually healthy — coverage, the lanes, and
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

Assertions as `anon`: floors on the universe, zero-CUSIP and zero-ISIN checks, duplicates,
fabricated returns, per-country symbol coverage, the segment splits against their totals, and the time
each read of the app takes. It is scheduled for 03:30 UTC and GitHub often starts it hours later.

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

**1. `security_statement_current` returns ROWS, not securities**, about twelve per security. Count
distinct securities instead, from `coverage_current.with_statements`.

**2. The TOTAL security count is not the equity universe.** Bonds outnumber equities (15,159 vs
12,348) since the fixed-income funds were added. Every serving view filters
`security_type_code = 'equity'`, so a bug that retyped equities would empty the app while leaving
the total untouched. `market-verify` has a separate equity floor for exactly this.

## Is every lane still running?

The Pipeline dashboard's *Lanes against their deadline*, or its query on the node
(`muffin-dagster-operations`). Each asset declares how old it may get, and Dagster records when one passes
that. How much is left to read is each lane's own check: `every_sec_filing_was_read`,
`every_cninfo_report_was_read` and so on for the regulators, `no_company_is_far_behind_the_rotation` for
Yahoo's company data, `no_security_is_far_behind_the_sweep` for prices.

## What "healthy but incomplete" looks like right now

Genuinely blocked, and not by engineering:

- **GICS proper** — needs a licence. yfinance/finviz taxonomies are the proxy.
- **Index membership** — FMP premium, partially substitutable by fund holdings.
- **FMP entirely** — openbb calls its v3 API, which now 403s for anyone without a pre-August-2025
  subscription. No key fixes this.

Structurally impossible: non-US UCITS funds, commodity trusts and pools (SLV, USO, DBC), unit
investment trusts (MDY) — none files N-PORT.
