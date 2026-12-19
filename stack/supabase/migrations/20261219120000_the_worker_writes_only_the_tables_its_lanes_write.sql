-- THE INGEST WORKER WRITES ONLY THE TABLES ITS LANES WRITE (deny by default).
--
-- WHY. Migration 207 revoked DML on `ingest`'s control tables from `ingest_rw` because "a guard the
-- guarded party can walk around is documentation". `market` never got the same treatment: legacy
-- 206 set a default privilege granting `ingest_rw` insert, update and delete on every new `market`
-- table, so on 2026-12-19 it could write 153 of the 163, among them `segment_parser` (a lane could
-- raise its own version and stamp old reads as current), the segment vocabulary (`segment_axis`,
-- `segment_member`, `segment_member_class`, `segment_concept`, `segment_alias`, `xbrl_concept`)
-- and the regulator rows (`disclosure_source`, `disclosure_coverage`). Only ten had been revoked by
-- hand, one migration at a time, which is the shape that rots.
-- [Note](docs/deferred/2026-12-13-segment-control-rows-and-checks-are-not-guarded.md).
--
-- THE USER'S DECISION (2026-12-19): deny by default. Every write is revoked, and so is the
-- default privilege, so a new table is not writable by the worker until a migration says so. A lane
-- that writes a table nobody granted fails loudly on its first write, in the tiny-subset run; a
-- control table can never be writable by omission.
--
-- THE LIST, `market.worker_writes()`, is the one place the worker's write targets are named. It was
-- enumerated on 2026-12-19 from:
--   - every call to a `writers` function in muffin-ingest, its table argument resolved through the
--     module constants (an AST pass), plus the Postgres I/O manager's per-asset `table`;
--   - every raw `insert`, `update` and `delete` in the code, and N-PORT's four learned lookups;
--   - every `market` function the worker calls that runs with its rights (SECURITY INVOKER), and
--     every invoker trigger on a table it writes (`security_statement_retract`);
--   - cross-checked against `pg_stat_statements` (15 tables named there, all listed) and against
--     production's per-table write counts: every table written and not listed is written by
--     pg_cron, the edge, a migration, or a refresh inside a SECURITY DEFINER function.
-- Selecting stays as it was; sequences keep their grants.

create or replace function market.worker_writes()
 returns setof text
 language sql
 immutable
as $$
  values
    -- Prices, FX, indices and returns.
    ('price_bar'), ('security_return'), ('security_price_span'), ('fx_rate'), ('index_return'),
    -- The universe: discovery, listings, symbology and promotion.
    ('venue_listing'), ('security_listing'), ('security'), ('security_identifier'),
    ('security_provider_symbol'), ('identifier_probe'), ('promotion_probe'), ('issuer'),
    ('fund_holding'),
    -- N-PORT's lookups, learned from filings.
    ('currency'), ('asset_category'), ('issuer_category'), ('coupon_kind'),
    -- Yahoo company data.
    ('security_profile'), ('security_officer'), ('security_fundamentals'), ('security_share_stats'),
    ('security_estimate'), ('security_taxonomy'), ('taxonomy_node'), ('security_corporate_action'),
    ('security_price_target'),
    -- Earnings, news, macro.
    ('earnings_calendar'), ('security_eps_history'), ('news_article'), ('news_security'),
    ('macro_observation'),
    -- SEC: filings, filers, facts, fiscal periods, insiders.
    ('security_filer'), ('security_filing'), ('filer_profile'), ('security_former_name'),
    ('sec_predecessor'), ('fiscal_calendar'), ('fiscal_period'), ('security_statement'),
    ('insider_trade'),
    -- Derived metrics.
    ('security_metric'), ('ttm_derivation'),
    -- Segments.
    ('security_segment'), ('segment_note_table'), ('edinet_document')
$$;

alter default privileges for role postgres in schema market
  revoke insert, update, delete, truncate on tables from ingest_rw;

revoke insert, update, delete, truncate on all tables in schema market from ingest_rw;

do $$
declare
  t text;
begin
  for t in select * from market.worker_writes() loop
    execute format('grant insert, update, delete on market.%I to ingest_rw', t);
  end loop;
end $$;
