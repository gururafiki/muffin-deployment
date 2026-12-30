"""The app's own reads must answer inside the anon statement timeout.

WHY THIS EXISTS. `anon` has a 3-second statement timeout and `service_role` has none, so a slow
view fails for the APP while every service-role probe reports it healthy. That has now happened
three times:

  * `fund_sector_weight` answered service_role in 7.2s and gave anon `57014`; the Markets donut had
    been failing in the deployed app while every probe said fine.
  * `security_facets` was fine filtered by country, by sector, or by tier — and timed out for tier
    AND sector together, because two filters collapse the row estimate and flip the plan.
  * `price_series` answered `symbol=eq.AAPL` in 696 ms and TIMED OUT for
    `symbol=eq.AAPL & grain=eq.daily` — broken by the filter it had just been given, one deploy
    after the column was added.

Every one was invisible to a functional check: the data was correct, the grants were right, and
the only symptom was a screen that did not load.

So this times the CONJUNCTIONS the app actually sends, as ANON, against the real ceiling. It is a
latency check on purpose — a correctness check cannot see any of the three.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request

BASE = os.environ["BASE"].rstrip("/")
ANON = os.environ["ANON"]
UA = "muffin-market-verify/1.0"

# The anon ceiling is 3s. Failing at 2.5s leaves no room to report a REGRESSION before it becomes
# an outage — a query that has crept to 2.9s is already broken for a user on a slow connection.
BUDGET_MS = 2000

# Each entry is a query some screen makes, with the filters it really applies. A single-filter
# probe would have passed every one of the three incidents above.
QUERIES = [
    ("stock chart, daily", "price_series?select=date,close&symbol=eq.AAPL&grain=eq.daily&order=date"),
    ("stock chart, weekly", "price_series?select=date,close&symbol=eq.AAPL&grain=eq.weekly&order=date"),
    ("stock chart, local listing", "price_series?select=date,close&symbol=eq.SAP.DE&grain=eq.daily&order=date"),
    ("stock statements", "security_statement_current?select=period_ending,reporting_currency,data&symbol=eq.AAPL&statement=eq.income&order=period_ending.desc&limit=4"),
    ("markets donut", "fund_sector_weight?select=sector_id,weight&limit=100"),
    # The sector page's stock list, exactly as `useSectorConstituents` sends it — and the drill-down
    # from a country, which adds the second filter. Missing from this list until 2026-09-25, when the
    # page had been answering 57014 for about two weeks: its weight was a lateral over
    # `fund_holding_current`, whose per-fund `max(as_of)` aggregate the planner re-ran per
    # constituent (14.2 s for Information Technology). Every probe here passed throughout, because
    # none of them was this query.
    ("sector page stocks", "sector_constituents?select=security_id,name,symbol,industry,country_iso2,weight,fund_symbol,market_cap,as_of&sector_id=eq.information-technology&order=weight.desc.nullslast,market_cap.desc.nullslast,name.asc&offset=0&limit=20"),
    ("sector page stocks, from a country", "sector_constituents?select=security_id,name,symbol,industry,country_iso2,weight,fund_symbol,market_cap,as_of&sector_id=eq.financials&country_iso2=eq.KR&order=weight.desc.nullslast,market_cap.desc.nullslast,name.asc&offset=0&limit=20"),
    ("screener, two filters", "security_facets?select=security_id&msci_tier=eq.developed&sector_id=eq.information-technology&limit=50"),
    # The ratio series range-joins 3.4M price bars to 2.1M metric rows, so it is the biggest join
    # the app sends and it carries the same two-filter shape that broke `price_series` — symbol
    # AND grain. Both grains are timed: weekly reaches back to 2006 and returns the most rows.
    ("stock P/E chart, daily", "security_ratio_series?select=date,close,pe_ratio&symbol=eq.AAPL&grain=eq.daily&order=date"),
    ("stock P/E chart, weekly", "security_ratio_series?select=date,close,pe_ratio&symbol=eq.AAPL&grain=eq.weekly&order=date"),
    # A non-USD filer, where the currency gate does the withholding — the branch a US-only probe
    # never reaches.
    ("stock P/E chart, local listing", "security_ratio_series?select=date,pe_ratio,currency_comparable&symbol=eq.SAP.DE&grain=eq.daily&order=date"),
    # A self-join over the sector's members. It was 0.89s built on `security_current` (whose sector
    # comes from a lateral, so the cost was paid per sector member) and moved to the materialised
    # spine for that reason — a sector grows with every promoted listing, and this is the fourth
    # view in this schema to be one filter away from the anon timeout.
    ("stock peers", "security_peers?select=peer_symbol,peer_market_cap_usd,size_distance&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834&order=size_distance&limit=8"),
    # Leadership joins `security_officer` to `security` for the pay currency, and the app sends it
    # with a security filter AND two orderings — the shape that has broken four views here. SK hynix
    # deliberately: it is the non-USD case the currency expression exists for, so a probe against a
    # US company would never evaluate the branch that does the work.
    #
    # ONE COMMA-JOINED `order`, NOT TWO PARAMETERS. Written as `&order=a&order=b` first, which is
    # what chaining two `.order()` calls LOOKS like it produces; PostgREST silently honours only one
    # of them. Measured — the two forms return different rows — so that probe was timing a query the
    # app never sends, which is precisely what this guard exists to prevent.
    ("stock leadership", "security_leadership?select=name,title,pay,pay_currency,is_ceo&security_id=eq.09a147af-5ec6-45f3-8db7-fe0f2403e6ed&order=is_ceo.desc,pay.desc.nullslast&limit=12"),
    # ── The insider card (`use-insider-activity.ts`). The summary reads `insider_trade`, which the
    # SEC lanes take from ~70,000 rows to ~8 million when every insider quarter since 2006 lands,
    # and since 2026-10-30 it also asks which days the lane has collected. Apple, ~1 ms in 2026-10.
    # ── The analyst-actions card (`use-analyst-actions.ts`), read through the view that serves each
    # action once by its best source (migration 20261108210000). Its anti-join pairs every row with
    # its own security's same-day rows, so it grows with Yahoo's history: ~100 actions a company,
    # AAPL 971. Apple, as the deepest.
    ("stock analyst actions", "security_analyst_action?select=published_at,published_date,analyst_company,target_from,target_to,currency_code,status,rating_change&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834&order=published_at.desc&limit=8"),
    # ── Phase 6b (2026-11-22): the news panel reads `security_news` by SYMBOL, which on
    # `security_symbol` resolved all 30,131 securities to find one (234-259 ms); and the earnings
    # card reads the next date and the recent quarters by security.
    ("stock news", "security_news?select=url,title,published_at,source,summary&symbol=eq.AAPL&order=published_at.desc&limit=10"),
    ("stock news, local listing", "security_news?select=url,title,published_at,source,summary&symbol=eq.7203.T&order=published_at.desc&limit=10"),
    ("stock next earnings", "security_next_earnings?select=report_date,eps_consensus,eps_previous,num_estimates,reporting_time,period_ending,upcoming&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834&limit=1"),
    ("stock earnings history", "security_earnings_history?select=period_ending,actual,estimate,surprise_pct,beat,source_code&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834&order=period_ending.desc&limit=8"),
    ("stock insider card", "security_insider_summary?select=buys,sells,buyers,sellers,net_shares,trades,latest&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834"),
    # ── The business-lines section (Sankey + donuts), added when the stock page first read the
    # segment views, and back since 2026-11-16, when every regulator's segments became Dagster
    # lanes. Apple, because it is the deepest filer here: three axes, a nested split, and eighteen
    # years of filings behind the one period the view must choose.
    #
    # `security_segment_current` is `security_segment_latest` twice over (a dense_rank across
    # filings, then a period choice across years), and BOTH views sit above a table that grows with
    # every filing parsed. It is exactly the shape that timed out for anon while answering
    # service_role fine in `fund_sector_weight`, `security_facets` and `price_series`.
    ("stock business lines", "security_segment_current?select=axis,kind,member_code,member_label,concept_name,revenue,operating_income,operating_margin_pct,revenue_share_pct,currency_code,period_ending&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834&order=revenue.desc.nullslast"),
    # An insurer's premiums, read for every company: Arch Capital has them, most answer nothing.
    ("stock premiums", "security_segment_premiums?select=axis,kind,member_code,concept_name,member_label,premiums,reconciled_to,currency_code,period_ending&security_id=eq.645ac755-c1ed-4472-96a7-dea3aff97861&order=premiums.desc.nullslast"),
    # The newest quarter of a company with no full year: SpaceX has one, and every page asks.
    ("stock business lines, quarter", "security_segment_quarter?select=axis,kind,member_code,concept_name,member_label,revenue,operating_income,operating_margin_pct,reconciled_to,currency_code,period_ending,source_code&security_id=eq.4ca9082d-3242-4900-aa11-ec1b698c46a8&order=revenue.desc.nullslast"),
    ("stock business lines, nested", "security_segment_detail?select=parent_axis,parent_member,member_code,concept_name,revenue,operating_income,share_of_parent_pct,currency_code&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834&order=revenue.desc.nullslast"),
    # "More from the filing" (2026-12-06): every figure a filing states that no served split shows.
    # Reads the raw table through a window per security, so it is timed like the split it sits under.
    ("stock business lines, other figures", "security_segment_other?select=axis,kind,member_code,member_label,parent_member,qualifiers,metric_code,period_type,period_ending,value,currency_code,partition_id&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834&order=period_ending.desc,axis,member_code"),
    # The segment note's tables as printed (2026-12-07): the newest report's tables not read into
    # facts. A `distinct on` over `security_filing` per security, then the note's rows. Japan
    # Tobacco (EDINET) and Orkla (ESEF), the two lanes that write it.
    ("stock segment note tables", "security_segment_note_table?select=position,heading,rows,kind,outcome,filing_date&security_id=eq.535d57ce-30a2-4d8a-b6e8-6c63cbaa228b&order=position"),
    ("stock segment note tables, Europe", "security_segment_note_table?select=position,heading,rows,kind,outcome,filing_date&security_id=eq.4997b25f-9c87-4177-ad7c-33c260099a7a&order=position"),
    # The macro probe left on 2026-11-08 with the edge's macro resource (Phase 6b).
    # The Sankey's right half. Six metric codes for one security across every annual period it has —
    # an `in.()` over a table of 3.29M rows, which is a different plan from the single-metric reads
    # already timed above.
    ("stock income flow", "security_metric_series?select=metric_code,value,as_of,currency_code&security_id=eq.1b68c902-a3dc-4cc9-8574-f431dacfd834&period_type=eq.annual&metric_code=in.(revenue,gross_profit,operating_income,pretax_income,income_tax,net_income)&order=as_of.desc&limit=18"),
    # BY SYMBOL, WHICH IS THE FILTER THAT WAS BROKEN AND THE ONE NOBODY TIMED.
    # `security_metric_series` answered `security_id=eq.<samsung>` in 0.086 s and `symbol=eq.
    # 005930.KS` with a 57014 statement timeout — because it joined `security_symbol`, a view of
    # per-security laterals, so filtering by symbol walked all 27,600. Every probe here was by
    # security_id, so the guard reported the view healthy while the deployed stock page's metric
    # and statement sections returned 500 for anon. The app sends BOTH filters; both are timed now.
    ("stock metrics catalogue", "security_metric_series?select=metric_code,metric_name,category,unit,is_derived&symbol=eq.AAPL&period_type=eq.annual"),
    ("stock statement table", "security_metric_series?select=metric_code,metric_name,unit,as_of,value,currency_code,is_derived&symbol=eq.AAPL&period_type=eq.annual&category=eq.income_statement&order=as_of.desc&limit=600"),
    ("stock statement table, local listing", "security_metric_series?select=metric_code,as_of,value,currency_code&symbol=eq.005930.KS&period_type=eq.annual&category=eq.income_statement&order=as_of.desc&limit=600"),
    # The Markets search, both halves exactly as `use-security-search.ts` sends them, on every
    # keystroke past two characters. Neither was probed until 2026-10-04, while the directory under
    # `untracked_listing` went from 0 rows to 99,459 and then gained four security types. A SHORT
    # query is not the worst case: two letters match 48 rows early in name order and stop, while a
    # selective name has to read most of the view to find its few. Measured as anon that day, best
    # of three: directory 125 ms for "ba" and 236 ms for "hollywood", tracked 223 ms for "ba".
    ("markets search, tracked", "security_current?select=security_id,name,symbol,sector_id,country_iso2&security_type_code=in.(equity,etf)&or=(symbol.ilike.ba*,name.ilike.*ba*)&order=name&limit=25"),
    # Another symbol a company is known by: what an old link and a typed US over-the-counter ticker read.
    ("stock page, an old ticker", "symbol_alias?select=symbol,current_symbol&symbol=eq.TCTZF&limit=1"),
    ("markets search, by another symbol", "symbol_alias?select=symbol,current_symbol,security_id&symbol=ilike.ba*&order=symbol&limit=5"),
    ("markets search, directory, broad", "untracked_listing?select=figi,composite_figi,ticker,name,exch_code,country_iso2,provider_symbol&or=(ticker.ilike.ba*,name.ilike.*ba*)&order=name&limit=48"),
    ("markets search, directory, selective", "untracked_listing?select=figi,composite_figi,ticker,name,exch_code,country_iso2,provider_symbol&or=(ticker.ilike.hollywood*,name.ilike.*hollywood*)&order=name&limit=48"),
]


def timed(path: str, attempts: int = 3):
    """Time a read, BEST OF `attempts`.

    A SINGLE READING IS A MEASUREMENT OF A MOMENT, NOT OF THE QUERY, and this check cried wolf twice
    in one day on the same one. `stock statements` reported 2,166 ms against a 2,000 ms budget on
    2026-09-02 and a hard `57014` statement timeout on 2026-09-04, both immediately after a deploy —
    and re-measured 0.34-0.65 s across five runs and three symbols each time. The node runs matview
    refreshes, a PostgREST reload and eight ingestion resources; contention is normal and is not
    what this guard is for.
    
    Best-of-three, because the failure this exists to catch is a query that is SLOW BY
    CONSTRUCTION — a plan flip, a lost index, a view that grew a lateral. That is slow every time,
    so the best of three is still over budget. A guard that fires on contention is one that gets
    ignored, and then the plan flip it exists for goes unnoticed.
    """
    best = None
    for attempt in range(attempts):
        ms, rows, err = _timed_once(path)
        if err is None and (best is None or ms < best[0]):
            best = (ms, rows, None)
        elif err is not None and best is None:
            best = (ms, rows, err)
        # A clean read under budget is the answer; no point paying for more.
        if err is None and ms <= BUDGET_MS:
            return ms, rows, None
        if attempt < attempts - 1:
            time.sleep(1.5)
    return best


def _timed_once(path: str):
    req = urllib.request.Request(
        f"{BASE}/rest/v1/{path}",
        headers={"apikey": ANON, "Authorization": f"Bearer {ANON}",
                 "Accept-Profile": "market", "User-Agent": UA},
    )
    t0 = time.monotonic()
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            body = r.read()
        ms = int((time.monotonic() - t0) * 1000)
        return ms, len(json.loads(body or b"[]")), None
    except urllib.error.HTTPError as e:
        ms = int((time.monotonic() - t0) * 1000)
        detail = e.read()[:200].decode("utf-8", "replace")
        return ms, 0, f"HTTP {e.code}: {detail}"
    except Exception as e:  # noqa: BLE001 — a timeout here is the finding, not an accident
        return int((time.monotonic() - t0) * 1000), 0, f"{type(e).__name__}: {e}"


def main() -> int:
    bad = 0
    for label, path in QUERIES:
        ms, n, err = timed(path)
        if err:
            # A statement timeout is the headline case and says so explicitly, because "HTTP 500"
            # reads as a server fault rather than as a query that is too slow for this role.
            hint = " — anon statement timeout" if "57014" in err else ""
            print(f"::error::{label}: {err[:160]}{hint}")
            bad = 1
        elif ms > BUDGET_MS:
            print(f"::error::{label} took {ms}ms against a {BUDGET_MS}ms budget "
                  f"(anon's hard ceiling is 3000ms) — {n} rows")
            bad = 1
        else:
            print(f"  ok   {label}: {ms}ms, {n} rows")
    return bad


if __name__ == "__main__":
    sys.exit(main())
