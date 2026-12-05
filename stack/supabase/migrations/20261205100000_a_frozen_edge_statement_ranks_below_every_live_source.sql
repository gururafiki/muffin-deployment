-- A FROZEN EDGE STATEMENT RANKS BELOW EVERY LIVE SOURCE.
--
-- Decided by the user on 2026-12-05. Source `sec` is openbb's SEC statements, written by the edge's
-- `security-statements` resource until Phase 5 retired it. Its rows no longer update, and at 250
-- they outranked Yahoo (100):
--   - SMFG (8316.T) served annual revenue of -2.30 T and -1.83 T yen: openbb's SEC
--     `total_revenue` for a bank, not a revenue figure.
--   - Measured 2026-12-05 over the 44,542 `sec` statement periods: 44,271 already lose to the live
--     SEC lane (`sec-xbrl`, 275). 60 compete with Yahoo alone, and 271 are held by no other source
--     (BlackRock's 2008-2021 is 42 of them).
--
-- So `sec` drops below every other source. A frozen row then serves only a period no live source
-- states, and BlackRock's history still shows. The rows themselves stay: the user's rule is that
-- nothing is deleted until a live lane reproduces it.
--
-- A RANK CHANGES WHAT IS SERVED AT ONCE, BUT NOT WHAT IS ALREADY DERIVED. `security_statement_current`
-- reads the priority directly. `security_metric` was written by `derive_security_metrics`, whose
-- upsert keeps the existing row unless the new one ranks at least as high; Yahoo lost those keys
-- to `sec` when it was derived, and nothing re-derives a statement that has not changed. So the
-- Yahoo statements at every key a `sec` metric holds are re-queued: the next derivation replaces
-- the `sec` metric wherever Yahoo states the same figure, and leaves it where nothing else does.
-- Only sources that ranked below `sec` until now are re-queued; every other source already won.

update market.data_source
   set priority = 10
 where code = 'sec';

update market.security_statement st
   set derived_at = null
 where st.derived_at is not null
   and st.source_code <> 'sec'
   and market.source_priority(st.source_code) < 250
   and exists (
     select 1
       from market.security_metric m
      where m.security_id = st.security_id
        and m.source_code = 'sec'
        and m.as_of = st.period_ending
        and m.period_type = case
              when lower(coalesce(st.period_type, 'annual')) in ('fy', 'annual') then 'annual'
              when lower(st.period_type) like 'q%' then 'quarter'
              else lower(st.period_type) end);
