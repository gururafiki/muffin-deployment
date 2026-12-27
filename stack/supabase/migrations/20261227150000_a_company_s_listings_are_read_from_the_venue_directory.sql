-- `market.listing` WAS LAST WRITTEN BY AN EDGE FUNCTION IN SEPTEMBER, and it still decides three
-- things: the symbol a company is shown under, where an old link leads, and which codes the China,
-- Hong Kong, Japan and Korea lanes ask their regulator about. A company added since then has no row
-- in it. `security_listing` holds every venue's line of each company's share class and is kept up
-- to date by its Dagster asset, so `market.listing` becomes a view over it. Its readers do not change.
--
-- MEASURED ON PRODUCTION (2026-12-27), old table against the view:
--   * companies that lose their symbol, their currency or a regulator's code: none;
--   * companies found at Hong Kong's exchange: 13 more (HSBC, Prudential, Manulife), at mainland
--     China's: 1 more (Hua Hong Semiconductor);
--   * old or foreign symbols that lead to the company's page: 4,973 before, about 21,800 after;
--   * shown symbols that change: Storage King (`ABSKF`, which Yahoo no longer carries, to `SKG.AX`),
--     and three companies that had none get one (`AMS.L`, `PUBLI.OL`, `CYV.AX`).
-- Two more would have moved from the US line we price to one abroad (INNIO, Waldencast), so step 1
-- records the symbol we price.
--
-- THE OLD TABLE STAYS as `listing_legacy` until the retired families' data is dropped
-- (docs/specs/2026-12-27-finishing-the-ingestion-move.md, step 7). Nothing reads it.

-- ── 1. What only the old table knew ────────────────────────────────────────────────────────────

insert into market.security_provider_symbol (security_id, provider_code, symbol)
select i.security_id, 'yfinance', i.value
  from market.security_identifier i
 where i.kind_code = 'ticker' and i.value in ('INIO', 'WALD')
on conflict do nothing;

-- A symbol the company was once listed under, and that no line of it carries now (`THCOM/F.BK`, and
-- Taipei lines first spelled `.TW`). One company claims it, or the link would lead to either.
insert into market.security_identifier (kind_code, value, security_id, source_code)
select 'former_ticker', l.provider_symbol, min(l.security_id::text)::uuid, 'openfigi'
  from market.listing l
 where l.provider_symbol is not null
   and not exists (select 1
                     from market.security_listing sl
                     join market.venue_listing v using (figi)
                    where sl.security_id = l.security_id and v.provider_symbol = l.provider_symbol)
   and not exists (select 1 from market.security_symbol s
                    where s.security_id = l.security_id and s.symbol = l.provider_symbol)
 group by l.provider_symbol
having count(distinct l.security_id) = 1
on conflict (kind_code, value) do nothing;

-- ── 2. The table steps aside for the view ──────────────────────────────────────────────────────

alter table market.listing rename to listing_legacy;
revoke all on market.listing_legacy from anon, authenticated;
comment on table market.listing_legacy is
  'The edge functions'' listings, last written 2026-09. Kept as a backup; nothing reads it.';

-- The redirect of one symbol reads one line of the directory.
create index if not exists venue_listing_provider_symbol_idx
  on market.venue_listing (provider_symbol) where provider_symbol is not null;

create view market.listing as
select sl.security_id,
       v.exch_code,
       v.ticker as symbol,
       v.provider_symbol,
       sl.figi,
       sl.is_primary,
       sl.currency_code,
       sl.first_seen_at,
       sl.last_seen_at
  from market.security_listing sl
  join market.venue_listing v on v.figi = sl.figi;

comment on view market.listing is
  'Every venue''s line of each company we hold. One line per company is primary.';
grant select on market.listing to anon, authenticated, service_role, ingest_rw;

-- ── 3. The three views that read it by name follow the rename, so they are pointed back ─────────

create or replace view market.security_symbol as
SELECT s.security_id,
    COALESCE(ps.symbol, ( SELECT l.provider_symbol
           FROM market.listing l
          WHERE l.security_id = s.security_id AND l.is_primary
         LIMIT 1), t.value) AS symbol
   FROM market.security s
     LEFT JOIN LATERAL ( SELECT i.value
           FROM market.security_identifier i
          WHERE i.security_id = s.security_id AND i.kind_code = 'ticker'::text
          ORDER BY i.value
         LIMIT 1) t ON true
     LEFT JOIN market.security_provider_symbol ps ON ps.security_id = s.security_id AND ps.provider_code = 'yfinance'::text
  WHERE COALESCE(ps.symbol, ( SELECT l.provider_symbol
           FROM market.listing l
          WHERE l.security_id = s.security_id AND l.is_primary
         LIMIT 1), t.value) IS NOT NULL;

create or replace view market.symbol_alias as
WITH named AS (
         SELECT l.provider_symbol AS symbol,
            l.security_id
           FROM market.listing l
          WHERE l.provider_symbol IS NOT NULL
        UNION
         SELECT i.value,
            i.security_id
           FROM market.security_identifier i
          WHERE i.kind_code = ANY (ARRAY['ticker'::text, 'former_ticker'::text])
        UNION
         SELECT m.dropped_symbol,
            m.kept_id
           FROM market.security_merge m
          WHERE m.dropped_symbol IS NOT NULL
        )
 SELECT n.symbol,
    min(n.security_id::text)::uuid AS security_id,
    min(c.symbol) AS current_symbol
   FROM named n
     JOIN market.symbol_security c ON c.security_id = n.security_id
  WHERE n.symbol <> c.symbol AND NOT (EXISTS ( SELECT 1
           FROM market.symbol_security x
          WHERE x.symbol = n.symbol))
  GROUP BY n.symbol
 HAVING count(DISTINCT n.security_id) = 1;

create or replace view market.security_currency as
SELECT s.security_id,
    COALESCE(ps.quote_currency, pl.currency_code, s.currency_code) AS currency_code,
        CASE
            WHEN ps.quote_currency IS NOT NULL THEN 'price'::text
            WHEN pl.currency_code IS NOT NULL THEN 'listing'::text
            WHEN s.currency_code IS NOT NULL THEN 'security'::text
            ELSE NULL::text
        END AS source,
    pl.exch_code AS venue
   FROM market.security s
     LEFT JOIN market.listing pl ON pl.security_id = s.security_id AND pl.is_primary
     LEFT JOIN market.security_price_span ps ON ps.security_id = s.security_id;

-- ── 4. The derivation no longer asks the old table ─────────────────────────────────────────────

CREATE OR REPLACE FUNCTION market.derive_security_listing()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'market', 'pg_catalog', 'pg_temp'
AS $function$
declare
  v_lines      integer;
  v_securities integer;
  v_inserted   integer;
  v_changed    integer;
  v_retracted  integer;
  v_demoted    integer;
  v_promoted   integer;
  v_by_symbol  integer;
  v_by_kept    integer;
  v_by_home    integer;
  v_currency   integer;
begin
  -- 1. Every line of every tracked share class.
  -- A second call in one transaction finds the first call's tables; `drop ... if exists` would
  -- say so as a NOTICE on every ordinary call.
  if to_regclass('pg_temp.derived_line') is not null then drop table pg_temp.derived_line; end if;
  create temp table derived_line on commit drop as
  select v.figi, i.security_id, v.exch_code, v.ticker, v.provider_symbol, v.last_seen_at
    from market.venue_listing v
    join market.security_identifier i
      on i.kind_code = 'share_class_figi' and i.value = v.share_class_figi
   -- A LINE THE DIRECTORY NO LONGER RETURNS IS NOT A LISTING. Step 3 then retracts it.
   where v.absent_since is null;
  get diagnostics v_lines = row_count;
  select count(distinct security_id) into v_securities from derived_line;

  -- 2. Store them. A line whose class moved to another security arrives there NOT primary: that
  --    security may already have one, and the partial unique index would refuse the move.
  with written as (
    insert into market.security_listing as sl
           (figi, security_id, first_seen_at, last_seen_at)
    select l.figi, l.security_id, now(), coalesce(l.last_seen_at, now())
      from derived_line l
    on conflict (figi) do update
       set security_id   = excluded.security_id,
           is_primary    = sl.is_primary and sl.security_id = excluded.security_id,
           last_seen_at  = excluded.last_seen_at
     where sl.security_id is distinct from excluded.security_id
        or sl.last_seen_at is distinct from excluded.last_seen_at
    returning (xmax = 0) as inserted
  )
  select count(*) filter (where inserted), count(*) filter (where not inserted)
    into v_inserted, v_changed
    from written;

  -- 3. Retract what the directory no longer says: a line gone from the sweep, or a class no
  --    longer tracked.
  delete from market.security_listing sl
   where not exists (select 1 from derived_line l
                      where l.figi = sl.figi and l.security_id = sl.security_id);
  get diagnostics v_retracted = row_count;

  -- 4. Choose one primary per security: the line whose symbol we hold, else the one it already
  --    has, else its home venue's. A company nothing new is said about keeps its line.
  if to_regclass('pg_temp.derived_primary') is not null then drop table pg_temp.derived_primary; end if;
  create temp table derived_primary on commit drop as
  select distinct on (l.security_id) l.security_id, l.figi,
         case when m.held > 0 then 'held symbol'
              when k.figi is not null then 'already primary'
              else 'home venue' end as reason
    from derived_line l
    join market.security s on s.security_id = l.security_id
    left join market.security_provider_symbol p
           on p.security_id = l.security_id and p.provider_code = 'yfinance'
    cross join lateral (
      select case when p.symbol = l.provider_symbol then 2
                  when market.symbol_match_key(p.symbol)
                       = market.symbol_match_key(l.provider_symbol) then 1
                  else 0 end as held) m
    left join market.security_listing k
           on k.figi = l.figi and k.security_id = l.security_id and k.is_primary
    left join market.exchange e
           on e.exch_code = l.exch_code
          and e.country_iso2 = coalesce(s.provider_country_iso2, s.country_iso2)
   where m.held > 0 or k.figi is not null or e.exch_code is not null
   order by l.security_id, m.held desc, (k.figi is not null) desc,
            e.preference nulls last, length(l.ticker), l.figi;

  select count(*) filter (where reason = 'held symbol'),
         count(*) filter (where reason = 'already primary'),
         count(*) filter (where reason = 'home venue')
    into v_by_symbol, v_by_kept, v_by_home
    from derived_primary;

  -- 5. Move the flag in TWO statements, demote first. The unique index on (security_id) where
  --    is_primary is checked row by row, so one statement flipping two rows can fail on whichever
  --    it visits first.
  update market.security_listing sl
     set is_primary = false
   where sl.is_primary
     and not exists (select 1 from derived_primary c where c.figi = sl.figi);
  get diagnostics v_demoted = row_count;

  update market.security_listing sl
     set is_primary = true
    from derived_primary c
   where c.figi = sl.figi
     and not sl.is_primary;
  get diagnostics v_promoted = row_count;

  select count(*) into v_currency from market.security_listing where currency_code is not null;

  return jsonb_build_object(
    'lines', v_lines,
    'securities', v_securities,
    'inserted', v_inserted,
    'changed', v_changed,
    'retracted', v_retracted,
    'primary_by_symbol', v_by_symbol,
    'primary_kept', v_by_kept,
    'primary_by_home_venue', v_by_home,
    'without_primary', v_securities - v_by_symbol - v_by_kept - v_by_home,
    'primaries_demoted', v_demoted,
    'primaries_promoted', v_promoted,
    'with_currency', v_currency);
end;
$function$;

-- ── 5. A merge moves the backup's rows as it did ───────────────────────────────────────────────

CREATE OR REPLACE FUNCTION market.security_merge_rules()
 RETURNS TABLE(table_name text, treatment text, keys text[])
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'market', 'pg_catalog'
AS $function$
  values
    ('security_statement',        'union', array['source_code', 'statement', 'period_ending', 'period_type']),
    ('security_metric',           'union', array['metric_code', 'period_type', 'as_of']),
    ('security_filer',            'union', array['source_code']),
    ('security_filing',           'union', array['accession_number']),
    ('security_segment',          'union', array['axis', 'member_code', 'parent_key', 'metric_code',
                                                 'period_type', 'period_ending', 'qualifiers']),
    ('security_former_name',      'union', array['name']),
    ('security_price_target',     'union', array['source_code', 'published_at', 'analyst_company']),
    ('security_eps_history',      'union', array['source_code', 'period_ending']),
    -- One source's classification is one statement: two sectors from one source is a question.
    ('security_taxonomy',         'union', array['source_code']),
    ('news_security',             'union', array['url']),
    ('segment_alias',             'union', array['member_code', 'concept_code']),
    ('identifier_probe',          'union', array['scheme', 'provider']),
    ('listing_legacy',            'union', array['exch_code']),
    ('earnings_calendar',         'all',   array[]::text[]),
    ('instruments',               'all',   array[]::text[]),
    ('security_listing',          'all',   array[]::text[]),
    ('security_profile',          'whole', array[]::text[]),
    ('security_officer',          'whole', array[]::text[]),
    ('filer_profile',             'whole', array[]::text[]),
    ('price_bar',                 'line',  array['trade_date']),
    ('security_corporate_action', 'line',  array['ex_date', 'kind']),
    ('security_return',           'line',  array['period_code']),
    ('security_price_span',       'line',  array[]::text[]),
    ('security_fundamentals',     'line',  array[]::text[]),
    ('security_share_stats',      'line',  array['as_of']),
    ('security_estimate',         'line',  array['as_of']),
    ('currency_repair',           'line',  array['repaired_at']),
    ('security_identifier',       'own',   array[]::text[]),
    ('security_provider_symbol',  'own',   array[]::text[]),
    ('fund_holding',              'own',   array[]::text[]),
    ('insider_trade',             'own',   array[]::text[]),
    ('fiscal_calendar',           'own',   array[]::text[]),
    ('fiscal_period',             'own',   array[]::text[]),
    ('ttm_derivation',            'own',   array[]::text[]),
    ('security_segment_spine',    'own',   array[]::text[])
$function$;

CREATE OR REPLACE FUNCTION market.merge_security(p_keep uuid, p_drop uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'market', 'pg_catalog'
AS $function$
declare
  v_keep        market.security;
  v_drop        market.security;
  v_keep_symbol text;
  v_drop_symbol text;
  v_same_line   boolean;
  v_keep_held   date;
  v_drop_held   date;
  v_newer       boolean;
  v_alike       boolean;
  v_rule        record;
  v_match       text;
  v_rows        bigint;
  v_moved       jsonb := '{}';
  v_held        jsonb := '{}';
  v_other       jsonb := '{}';
begin
  if p_keep is null or p_drop is null or p_keep = p_drop then
    raise exception 'merge_security: two different records are needed';
  end if;
  select * into v_keep from market.security where security_id = p_keep for update;
  select * into v_drop from market.security where security_id = p_drop for update;
  if v_keep.security_id is null or v_drop.security_id is null then
    raise exception 'merge_security: % or % is not held', p_keep, p_drop;
  end if;
  if v_keep.security_type_code <> 'equity' or v_drop.security_type_code <> 'equity'
     or exists (select 1 from market.fund_holding where fund_id in (p_keep, p_drop)) then
    raise exception 'merge_security: only two equities are merged';
  end if;

  select symbol into v_keep_symbol from market.security_symbol where security_id = p_keep;
  select symbol into v_drop_symbol from market.security_symbol where security_id = p_drop;
  v_same_line := v_keep_symbol is null or upper(v_keep_symbol) = upper(v_drop_symbol);
  select max(as_of) into v_keep_held from market.fund_holding where security_id = p_keep;
  select max(as_of) into v_drop_held from market.fund_holding where security_id = p_drop;
  -- THE RECORD THE NEWEST FUND FILING NAMED carries today's ISIN, issuer and name.
  v_newer := v_drop_held is not null and (v_keep_held is null or v_drop_held > v_keep_held);

  -- 1. The listed tables. A row that stays goes with the record, and is counted by why it stayed.
  for v_rule in select * from market.security_merge_rules() r where r.treatment <> 'own' loop
    v_match := case v_rule.treatment when 'all' then null else
      (select coalesce(string_agg(format(' and k.%1$I = t.%1$I', key), ''), '')
         from unnest(v_rule.keys) key) end;
    if v_rule.treatment <> 'line' or v_same_line then
      -- One primary line per company: the survivor's own stays.
      if v_rule.table_name in ('listing_legacy', 'security_listing') then
        execute format('update market.%1$I t set is_primary = false where t.security_id = $2 '
                       'and t.is_primary and exists (select 1 from market.%1$I k '
                       'where k.security_id = $1 and k.is_primary)', v_rule.table_name)
          using p_keep, p_drop;
      end if;
      execute format('update market.%1$I t set security_id = $1 where t.security_id = $2', v_rule.table_name)
           || case when v_match is null then ''
                   else format(' and not exists (select 1 from market.%I k where k.security_id = $1%s)',
                               v_rule.table_name, v_match) end
        using p_keep, p_drop;
      get diagnostics v_rows = row_count;
      if v_rows > 0 then v_moved := v_moved || jsonb_build_object(v_rule.table_name, v_rows); end if;
    end if;
    execute format('select count(*) from market.%I t where t.security_id = $1', v_rule.table_name)
      into v_rows using p_drop;
    if v_rows > 0 then
      if v_rule.treatment = 'line' and v_same_line is not true then
        v_other := v_other || jsonb_build_object(v_rule.table_name, v_rows);
      else
        v_held := v_held || jsonb_build_object(v_rule.table_name, v_rows);
      end if;
    end if;
  end loop;

  -- 2. Fund holdings. A fund holding both lines on one date holds the SUM of them.
  update market.fund_holding k
     set weight       = case when k.weight is null and t.weight is null then null
                             else coalesce(k.weight, 0) + coalesce(t.weight, 0) end,
         balance      = case when k.balance is null and t.balance is null then null
                             else coalesce(k.balance, 0) + coalesce(t.balance, 0) end,
         market_value = case when k.market_value is null and t.market_value is null then null
                             else coalesce(k.market_value, 0) + coalesce(t.market_value, 0) end
    from market.fund_holding t
   where t.security_id = p_drop and k.security_id = p_keep
     and k.fund_id = t.fund_id and k.as_of = t.as_of;
  get diagnostics v_rows = row_count;
  if v_rows > 0 then v_moved := v_moved || jsonb_build_object('fund_holding_summed', v_rows); end if;
  update market.fund_holding t set security_id = p_keep
   where t.security_id = p_drop
     and not exists (select 1 from market.fund_holding k
                      where k.security_id = p_keep and k.fund_id = t.fund_id and k.as_of = t.as_of);
  get diagnostics v_rows = row_count;
  if v_rows > 0 then v_moved := v_moved || jsonb_build_object('fund_holding', v_rows); end if;

  -- 3. Insider trades. The key of a Form 4 line is a hash of the record's id (`insider.trade_key`),
  --    so it is recomputed, or the lane would insert the line a second time.
  update market.insider_trade t
     set security_id = p_keep,
         trade_key = case when t.accession_number is null or t.line_key is null then t.trade_key
                          else encode(sha256(convert_to(p_keep::text || '|' || t.accession_number
                                                        || '|' || t.line_key, 'UTF8')), 'hex') end
   where t.security_id = p_drop
     and not exists (select 1 from market.insider_trade k
                      where k.security_id = p_keep and k.accession_number = t.accession_number
                        and k.line_key = t.line_key);
  get diagnostics v_rows = row_count;
  if v_rows > 0 then v_moved := v_moved || jsonb_build_object('insider_trade', v_rows); end if;
  select count(*) into v_rows from market.insider_trade where security_id = p_drop;
  if v_rows > 0 then v_held := v_held || jsonb_build_object('insider_trade', v_rows); end if;

  -- 4. The fiscal calendar comes WHOLE from one record: the better source's, else the survivor's.
  if (select coalesce(max(market.source_priority(source_code)), -1) from market.fiscal_calendar where security_id = p_drop)
       > (select coalesce(max(market.source_priority(source_code)), -1) from market.fiscal_calendar where security_id = p_keep)
  then
    delete from market.fiscal_calendar where security_id = p_keep;
    insert into market.fiscal_calendar
           (security_id, regime, source_code, year_end_month, year_end_day, is_52_53_week,
            week_end_isodow, first_year_end, last_year_end, change_kind, as_of)
    select p_keep, regime, source_code, year_end_month, year_end_day, is_52_53_week,
           week_end_isodow, first_year_end, last_year_end, change_kind, as_of
      from market.fiscal_calendar where security_id = p_drop;
    update market.fiscal_period set security_id = p_keep where security_id = p_drop;
    get diagnostics v_rows = row_count;
    v_moved := v_moved || jsonb_build_object('fiscal_period', v_rows);
  end if;

  -- 5. Identifiers. One of each kind is current; the other becomes `former_<kind>`.
  if v_newer then
    update market.security_identifier i set kind_code = 'former_' || i.kind_code
     where i.security_id = p_keep and i.kind_code in ('isin', 'cusip', 'figi', 'share_class_figi')
       and exists (select 1 from market.security_identifier d
                    where d.security_id = p_drop and d.kind_code = i.kind_code);
  end if;
  update market.security_identifier i
     set security_id = p_keep,
         kind_code = case when i.kind_code in ('isin', 'cusip', 'figi', 'share_class_figi', 'ticker')
                           and exists (select 1 from market.security_identifier k
                                        where k.security_id = p_keep and k.kind_code = i.kind_code)
                          then 'former_' || i.kind_code else i.kind_code end
   where i.security_id = p_drop;
  get diagnostics v_rows = row_count;
  if v_rows > 0 then v_moved := v_moved || jsonb_build_object('security_identifier', v_rows); end if;

  -- 6. A provider's spelling moves only where the survivor has none and prices the same symbol:
  --    CCL (New York) must not take its Mexican line's `CCL1N.MX`.
  update market.security_provider_symbol t set security_id = p_keep
   where t.security_id = p_drop
     and (t.provider_code <> 'yfinance' or v_keep_symbol is null or upper(t.symbol) = upper(v_keep_symbol))
     and not exists (select 1 from market.security_provider_symbol k
                      where k.security_id = p_keep and k.provider_code = t.provider_code);

  -- 7. The record itself. A directory writes names in capitals and a filing does not, so the
  --    filing's spelling of the SAME name wins; a different name wins only from a newer filing
  --    than one the survivor already had.
  v_alike := left(regexp_replace(lower(v_keep.name), '[^a-z0-9]', '', 'g'), 5)
           = left(regexp_replace(lower(v_drop.name), '[^a-z0-9]', '', 'g'), 5);
  update market.security s
     set name = case when v_newer and (v_alike or v_keep_held is not null) then v_drop.name else v_keep.name end,
         issuer_id     = case when v_newer then coalesce(v_drop.issuer_id, v_keep.issuer_id)
                              else coalesce(v_keep.issuer_id, v_drop.issuer_id) end,
         country_iso2  = case when v_newer then coalesce(v_drop.country_iso2, v_keep.country_iso2)
                              else coalesce(v_keep.country_iso2, v_drop.country_iso2) end,
         currency_code = coalesce(v_keep.currency_code, v_drop.currency_code),
         provider_country_iso2 = coalesce(v_keep.provider_country_iso2, v_drop.provider_country_iso2),
         reporting_currency = coalesce(v_keep.reporting_currency, v_drop.reporting_currency),
         sic = coalesce(v_keep.sic, v_drop.sic),
         sic_description = coalesce(v_keep.sic_description, v_drop.sic_description),
         is_tradeable  = v_keep.is_tradeable or v_drop.is_tradeable,
         first_seen_at = least(v_keep.first_seen_at, v_drop.first_seen_at),
         last_seen_at  = greatest(v_keep.last_seen_at, v_drop.last_seen_at)
   where s.security_id = p_keep;
  if v_keep.cik is null and v_drop.cik is not null then
    update market.security set cik = v_drop.cik where security_id = p_keep;
  end if;

  -- 8. The metrics are derived again from the joined statements, under one calendar.
  delete from market.ttm_derivation where security_id = p_keep;
  perform market.label_fiscal_periods(array[p_keep]);
  update market.security_statement set derived_at = null
   where security_id = p_keep and derived_at is not null;

  delete from market.identifier_probe where security_id = p_drop;
  delete from market.security where security_id = p_drop;

  insert into market.security_merge
         (dropped_id, kept_id, reason, dropped_name, dropped_symbol, moved, already_held, other_line)
  values (p_drop, p_keep, p_reason, v_drop.name, v_drop_symbol, v_moved, v_held, v_other);
  -- A record that had itself absorbed another passes its aliases on.
  update market.security_merge set kept_id = p_keep where kept_id = p_drop;

  return jsonb_build_object('kept_id', p_keep, 'dropped_id', p_drop, 'kept_symbol', v_keep_symbol,
                            'dropped_symbol', v_drop_symbol, 'name', v_drop.name,
                            'moved', v_moved, 'already_held', v_held, 'other_line', v_other);
end;
$function$;

-- The stored symbol map follows on its Dagster asset's next run.
notify pgrst, 'reload schema';
