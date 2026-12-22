-- EARNINGS ARE CHOSEN PER QUARTER, AND YAHOO'S FROZEN HISTORY GETS A SOURCE OF ITS OWN
-- (umbrella docs/specs/2026-12-22-us-earnings-after-nasdaq.md, decisions 4 and 5).
--
-- WHY. `security_earnings_history` served each company from ONE source (20261122100000): the
-- current source holding the most quarters. Nasdaq's lane stopped on 2026-12-18 (its Akamai front
-- refuses non-browser TLS fingerprints), so its newest quarter is frozen at calendar Q3 2026, and
-- once Yahoo's quarters run more than 100 days ahead of it the rule switches a US company to
-- Yahoo's series. Yahoo's starts at the company lane's first visit (late 2025): about 6 quarters
-- shown where ~45 are stored. And Yahoo's per-ticker history, loaded once (decision 4), stops in
-- mid-2025, so that rule would never have served it at all.
--
-- The user chose (2026-12-22) to merge per quarter, each quarter as its provider states it: Yahoo's
-- current figures first, then nasdaq's, then Yahoo's frozen history. Each row stays self-consistent
-- (its actual and its estimate come from one provider, so the surprise and the beat are right),
-- and every row names its provider, which the stock page's footer already lists. The bases still
-- differ between rows of different providers (measured 2026-12-22 on 1,212 quarters both nasdaq
-- and Yahoo state: 682 equal, 75 an exact split ratio because nasdaq keeps EPS as reported), which
-- is the cost the user accepted over the alternatives.
--
-- WHY A TABLE AND NOT `data_source.priority`. That priority orders statements everywhere, and it
-- ranks `alpha-vantage` (90) above `nasdaq` (60): AAPL holds 81 alpha-vantage quarters ending in
-- 2016 from the edge's retired `security-eps-history`, which by that priority would displace
-- nasdaq's quarters for the same years. Re-ranking `data_source` for earnings would reorder
-- statements too. So the earnings order is its own control row per source. A source with no row
-- ranks LAST rather than vanishing, so a new provider is served where nothing else states the
-- quarter and never hides one.
--
-- QUARTER KEYS ALIGN ACROSS PROVIDERS, which is what makes a per-quarter choice safe. Measured
-- 2026-12-22: of 12,377 Yahoo quarters inside nasdaq's span, 11,976 sit on the same
-- `period_ending` as nasdaq's, none on a nearby but different date. Both date a quarter by the
-- last day of the month it ends in.
--
-- WHAT.
--   1. `yfinance-history`: Yahoo's per-ticker earnings history (`v1/finance/visualization`),
--      1993 to mid-2025, loaded once by muffin-ingest. Priority 55, below nasdaq.
--   2. `market.eps_history_precedence`: the earnings order, one row per source.
--   3. `security_earnings_history`: per (security, quarter), the row of the first-ranked source
--      holding an actual; the report date falls back to another source's for the same quarter
--      (Yahoo's `earningsHistory` carries none). Same columns, same order.

insert into market.data_source (code, name, priority)
values ('yfinance-history', 'Yahoo Finance earnings history (frozen 2025)', 55)
on conflict (code) do nothing;

create table if not exists market.eps_history_precedence (
  source_code text primary key references market.data_source (code),
  rank        integer not null unique,
  notes       text not null,
  constraint eps_history_precedence_rank_positive check (rank > 0)
);

comment on table market.eps_history_precedence is
  'The order security_earnings_history chooses a quarter''s row in: rank 1 first. A source with no '
  'row ranks last. Separate from data_source.priority, which orders statements.';

-- DO UPDATE: the order is this migration's statement, re-asserted on every deploy.
insert into market.eps_history_precedence (source_code, rank, notes) values
  ('yfinance', 1, 'Yahoo''s earningsHistory: the last four quarters, re-read at every company visit and after each report.'),
  ('nasdaq', 2, 'Nasdaq''s daily calendar, 2012 to 2026-12-17; frozen since its front refused us.'),
  ('alpha-vantage', 3, 'The edge''s retired security-eps-history: 79 US companies, mostly to 2016.'),
  ('yfinance-history', 4, 'Yahoo''s per-ticker history, 1993 to mid-2025, loaded once.')
on conflict (source_code) do update set rank = excluded.rank, notes = excluded.notes;

grant select, insert, update, delete on market.eps_history_precedence to service_role;
grant select on market.eps_history_precedence to ingest_rw, anon, authenticated;
revoke insert, update, delete, truncate, references, trigger
  on market.eps_history_precedence from ingest_rw, anon, authenticated;
alter table market.eps_history_precedence enable row level security;
drop policy if exists eps_history_precedence_public_read on market.eps_history_precedence;
create policy eps_history_precedence_public_read on market.eps_history_precedence
  for select using (true);

drop view if exists market.security_earnings_history;
create view market.security_earnings_history as
with ranked as (
  select h.security_id,
         h.period_ending,
         h.reported_date,
         h.eps_actual,
         h.eps_estimated,
         h.source_code,
         h.as_of,
         coalesce(p.rank, 2147483647) as rank,
         -- THE REPORT DATE OF THE QUARTER, from whichever source states one, in the same order.
         first_value(h.reported_date) over (
           partition by h.security_id, h.period_ending
           order by h.reported_date is null, coalesce(p.rank, 2147483647), h.source_code
         ) as quarter_reported
    from market.security_eps_history h
    left join market.eps_history_precedence p on p.source_code = h.source_code
)
select distinct on (r.security_id, r.period_ending)
       r.security_id,
       r.period_ending,
       coalesce(r.reported_date, r.quarter_reported) as reported_date,
       r.eps_actual as actual,
       r.eps_estimated as estimate,
       r.eps_actual - r.eps_estimated as surprise,
       case when r.eps_estimated <> 0
            then round((r.eps_actual - r.eps_estimated) / abs(r.eps_estimated) * 100, 2)
       end as surprise_pct,
       r.eps_actual >= r.eps_estimated as beat,
       r.source_code,
       r.as_of
  from ranked r
 -- A ROW WITH AN ACTUAL BEATS ONE WITHOUT, whatever its rank: a quarter is a reported figure.
 order by r.security_id, r.period_ending, r.eps_actual is null, r.rank, r.source_code;

grant select on market.security_earnings_history to anon, authenticated, ingest_rw, service_role;
