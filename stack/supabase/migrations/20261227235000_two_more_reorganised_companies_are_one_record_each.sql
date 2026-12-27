-- TWO MORE COMPANIES HELD TWICE AFTER A REORGANISATION, both priced on one line (measured 2026-12-27).
--
-- Storage King changed its ISIN when its two stapled trusts became one group, and Public Property
-- Invest when it moved from Norway to Sweden. A fund filing then named the new ISIN, which no record
-- held, and a second record was made. OpenFIGI answers nothing for the old ISINs, so
-- `market.duplicate_security`, which pairs records by share class, cannot see either. The first
-- record of each has the price history and the statements, the second only today's identifiers.
--
-- Six companies were merged this way on 2026-12-25 (migration 20261225180000), whose test covers it.

do $$
declare
  v_pair record;
begin
  for v_pair in
    select * from (values
      ('78355a28-c1d1-4fea-beca-2f15e1960f39'::uuid, 'a3b8d8e4-06b2-4597-a324-a01ffab16f58'::uuid),  -- SKG.AX
      ('b65c5433-ac39-4a7c-9ec6-88c834a0ea0e',       '8930b866-6da3-4a7c-9810-74b688f28812')         -- PUBLI.OL
    ) v (kept_id, dropped_id)
     -- A rebuilt database holds neither, and a pair merged since is done.
     where exists (select 1 from market.security s where s.security_id = v.kept_id)
       and exists (select 1 from market.security s where s.security_id = v.dropped_id)
  loop
    perform market.merge_security(v_pair.kept_id, v_pair.dropped_id, 'same_symbol');
  end loop;
end $$;

refresh materialized view market.symbol_security;
