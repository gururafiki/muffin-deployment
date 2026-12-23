-- The hourly universe sample gets 600 seconds.
--
-- `muffin-universe` ran under a 300 s bound and timed out once, on 2026-12-21 03:05 (300 s), losing
-- that hour's sample. Its median over the three days to 2026-12-23 is 86 s; the runs over 150 s
-- (12-20 12:05, 13:05; 12-23 12:05, 15:05, 18:05, 242 s at most) all fall in hours when the node
-- was loaded by a drain or a reader gate. The sample reads whole tables, so contention, not a
-- slower query, is what it needs room for. `market.cron_job_headroom()` reads the bound from the
-- command, so the alert's line moves to 400 s with it.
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
      'muffin-universe',
      '5 * * * *',
      $c$set statement_timeout = '600s'; select market.sample_universe()$c$)
  $q$;
end $$;
