-- The segment spine's pg_cron refresh gets 600 seconds (decided by the user, 2026-11-29).
--
-- `muffin-segment-spine` ran under a 300 s bound. Over the seven days to 2026-11-29
-- (`cron.job_run_details`) it timed out once (11-23 21:16, 300.0 s) and ran over the two-thirds
-- alert line on 11-23 (242 s), 11-26 (209 s) and 11-27 (223 s). Japan's ten-year read is about to
-- add EDINET's segment rows. A timed-out refresh leaves the spine on its last snapshot, so the
-- Business lines dashboard, the coverage segment facets and `derive_segment_classification` read
-- stale rows while nothing in the app says so.
--
-- The bound is ours: a pg_cron job has no PostgREST ceiling, and `refresh … concurrently` does not
-- block readers while it runs. `market.cron_job_headroom()` reads the bound from the command, so
-- the alert's line moves to 400 s with it. A redesign (an incremental spine, or one per regulator)
-- is only worth it if the seven-day peak keeps climbing after Japan:
-- docs/deferred/2026-11-28-the-segment-spine-refresh-nears-its-bound.md in the umbrella.
--
-- Guarded on the relation: the migration tests run on plain Postgres with no pg_cron.
-- `cron.schedule` with an existing job name updates that job, so re-applying is safe.
do $$
begin
  if to_regclass('cron.job') is null then
    raise notice '  --  no pg_cron here (the migration tests): nothing to schedule';
    return;
  end if;
  execute $q$
    select cron.schedule(
      'muffin-segment-spine',
      '16 * * * *',
      $c$set statement_timeout = '600s'; select market.refresh_segment_spine()$c$)
  $q$;
end $$;
