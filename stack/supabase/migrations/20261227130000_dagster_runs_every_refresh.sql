-- Dagster runs every refresh, and the database's timer keeps only what watches the pipeline.
--
-- WHY. muffin-ingest's `serving_tables` job updates the business-lines table and refreshes the
-- screener's every hour, and its `wikidata_industries` job asks for industry labels, the edge
-- function's last provider (docs/specs/2026-12-27-finishing-the-ingestion-move.md, steps 1 and 2).
-- What is left on pg_cron for them would do each twice.
--
-- WHAT.
--   * Four jobs are unscheduled: `muffin-segment-spine`, `muffin-facets`, `muffin-rotation` (it
--     called the edge function every five minutes) and `muffin-observability` (it had the function
--     count four queues). The three samples and the timer's own clean-up stay: a monitor should not
--     depend on what it monitors.
--   * Nothing is dropped. The edge function answers as before, uncalled; it goes after a week in
--     which nothing asked for it. Rollback is `cron.schedule` with the commands in this repo's
--     earlier migrations.
--   * `pending_segment_alias`, the list of business lines nobody has mapped, reads each company's
--     fund weight once. It looked the weight up again for each of 76,000 lines and took over 60 s
--     on production (2026-12-27), so the dashboard panel that lists it had been failing at its
--     10-second limit. Now 1.0 s, for the same 33,517 lines.

-- MATERIALIZED, so it is read once whatever the planner makes of the join.
create or replace view market.pending_segment_alias as
WITH held AS MATERIALIZED (
         SELECT fh.security_id,
            max(fh.weight) AS best_weight
           FROM market.fund_holding_current fh
          GROUP BY fh.security_id
        )
 SELECT c.member_code,
    min(c.kind) AS kind,
    count(DISTINCT s.issuer_id) AS issuers,
    count(DISTINCT c.security_id) AS securities,
    max(COALESCE(h.best_weight, 0::numeric)) AS best_weight,
    max(c.revenue_share_pct) AS largest_share_pct,
    max(c.revenue) AS largest_revenue,
    max(c.currency_code) AS a_currency_code,
    min(c.axis) AS an_axis,
    bool_or(c.member_code ~* '(AllOther|CorporateAndOther|OtherSegment|:Other[A-Z]|:OthersMember|Unallocated|Reconcil|Elimination|Intersegment)'::text) AS is_catch_all
   FROM market.security_segment_spine c
     JOIN market.security s ON s.security_id = c.security_id
     LEFT JOIN held h ON h.security_id = c.security_id
  WHERE c.concept_code IS NULL AND (c.kind = ANY (ARRAY['product'::text, 'business'::text]))
  GROUP BY c.member_code
  ORDER BY (bool_or(c.member_code ~* '(AllOther|CorporateAndOther|OtherSegment|:Other[A-Z]|:OthersMember|Unallocated|Reconcil|Elimination|Intersegment)'::text)), (max(COALESCE(h.best_weight, 0::numeric))) DESC NULLS LAST, (max(c.revenue_share_pct)) DESC NULLS LAST, c.member_code;

do $$
declare
  j record;
begin
  -- The migration tests run on plain Postgres, which has no pg_cron.
  if to_regclass('cron.job') is null then
    raise notice '  --  no pg_cron here (the migration tests): nothing to unschedule';
    return;
  end if;
  for j in execute $q$
    select jobid from cron.job
     where jobname in ('muffin-segment-spine', 'muffin-facets', 'muffin-rotation', 'muffin-observability')
  $q$ loop
    execute format('select cron.unschedule(%s::bigint)', j.jobid);
  end loop;
end $$;
