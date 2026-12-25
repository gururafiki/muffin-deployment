-- SIX REORGANISED COMPANIES ARE ONE RECORD EACH, and three more share-buyback lines are not companies.
-- Decided by the user 2026-12-25, having seen what each merge moves.
--
-- 1. A company that reorganises gets a new share class with its new ISIN, so its two records share a
--    ticker and nothing `market.duplicate_security` can compare. A ticker is also reused by a different
--    company, so these are never merged by a rule: each pair below was read. The record with SEC's
--    history and the present company's number survives.
--
-- 2. HOLNE (Holcim), VATNE (Valiant) and CALNE (Calida) were not among the thirteen lines removed by
--    20261225160100, whose list was read by eye; `market.second_line` found them. Holcim and Valiant are
--    held themselves. Calida is not, so its own line is tracked instead: Yahoo prices CALN.SW (13.66 CHF
--    on 2026-12-23).

do $$
declare
  v_pair record;
begin
  for v_pair in
    select * from (values
      -- kept                                     merged away
      ('bdf8acc3-0851-4c8e-a5e6-ffb76d9ddc0f'::uuid, 'aca4cc9b-cc9d-4ab4-8a80-12a17b7d348f'::uuid),  -- CLBK, the holding company of 2026
      ('1aba640f-748c-4bef-8448-99a1310278f7',       'b176c4f5-dbbd-44c0-b4ca-0cbb99da1141'),        -- DMRA, redomiciled to Cayman
      ('19cdbd1e-3ee7-4fb8-90ba-d95fae2264cd',       '6b666f03-93a9-4bee-9e2b-3a896ab788ab'),        -- XOM, ExxonMobil Holdings
      ('66ed4732-5096-49bf-8931-c5951f9a3bd3',       'ec8c643b-6466-44fd-aeae-6747fd8f2fe9'),        -- OKE
      ('779c882b-ecfa-4a15-bb1e-66de6db67744',       '8e574c3d-1c83-4174-947c-26cdf8d428e5'),        -- REAX, now Real REMAX Group
      ('27c1b0f3-bbcc-41c0-bd73-c813880a1573',       '3c59508e-8e0a-4039-8c83-44b060ec3a9e')         -- RBKB
    ) v (kept_id, dropped_id)
     -- A rebuilt database holds neither, and a pair merged since is done.
     where exists (select 1 from market.security s where s.security_id = v.kept_id)
       and exists (select 1 from market.security s where s.security_id = v.dropped_id)
  loop
    perform market.merge_security(v_pair.kept_id, v_pair.dropped_id, 'same_symbol');
  end loop;
end $$;

create temp table second_line_held as
select distinct p.security_id
  from market.security_provider_symbol p
  join market.security_identifier c on c.security_id = p.security_id and c.kind_code = 'share_class_figi'
  join market.second_line l on l.share_class_figi = c.value
 where p.provider_code = 'yfinance' and p.symbol in ('HOLNE.SW', 'VATNE.SW', 'CALNE.SW');

delete from market.earnings_calendar where security_id in (select security_id from second_line_held);
delete from market.security where security_id in (select security_id from second_line_held);
drop table second_line_held;

with line as (
  select gen_random_uuid() as security_id, v.*
    from market.venue_listing v
   where v.exch_code = 'SW' and v.ticker = 'CALN' and v.share_class_figi = 'BBG001S6L8J2'
     and v.absent_since is null
     and not exists (select 1 from market.security_identifier i
                      where i.kind_code = 'share_class_figi' and i.value = v.share_class_figi)
), company as (
  insert into market.security (security_id, name, security_type_code, country_iso2, is_tradeable)
  select security_id, 'Calida Holding AG', 'equity', 'CH', true from line
  returning security_id
), named as (
  insert into market.security_identifier (kind_code, value, security_id, source_code)
  select 'share_class_figi', share_class_figi, security_id, 'openfigi' from line
  union all
  select 'figi', coalesce(composite_figi, figi), security_id, 'openfigi' from line
  on conflict (kind_code, value) do nothing
  returning 1
)
insert into market.security_provider_symbol (security_id, provider_code, symbol)
select security_id, 'yfinance', provider_symbol from line
on conflict (security_id, provider_code) do nothing;

refresh materialized view market.symbol_security;
