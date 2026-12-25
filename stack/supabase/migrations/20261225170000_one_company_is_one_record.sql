-- ONE COMPANY IS ONE RECORD, and a second record of it is merged into the first.
--
-- 31 companies were held twice on 2026-12-25, each fetched, priced and listed twice (umbrella
-- docs/deferred/2026-12-25-some-companies-are-held-twice.md). Two causes:
--
--   * a company changed its ISIN (a split, a move, a reorganisation), and the next fund filing
--     named an ISIN nobody held: a new record, beside the old one with its history;
--   * a company added from an exchange directory carries a share class and no ISIN, so the first
--     fund that bought it created a second record.
--
-- OpenFIGI names the same SHARE CLASS for both records, which is this schema's identity for an
-- equity (decided 2026-09-26). The second record was refused the class and stayed, with a WARN.
-- Decided by the user 2026-12-25: merge them, and merge a new one of the same class by itself.
--
-- WHAT A MERGE KEEPS (`market.security_merge_rules` names every table, and a test compares the list
-- with the foreign keys, so a new table cannot be lost to the cascade unnoticed):
--
--   * the record whose PRICE LINE is right survives (`market.duplicate_security`), because raw
--     price files and the nightly sweep are keyed by it;
--   * everything about the COMPANY moves to it where it has no row of its own: statements,
--     metrics, filings, segments, insiders, news, analyst actions, fund holdings;
--   * figures about the OTHER LINE (its bars, returns, share statistics) move only when both
--     records price the same symbol. Two lines' bars are not one history. The raw files stay on
--     disk, and `security_merge.other_line` counts what was not carried over;
--   * an identifier the survivor has another of is kept as `former_<kind>`. Every reader of an
--     ISIN joins one row per company, and a fund still filing the old ISIN must still resolve.

insert into market.identifier_kind (code, name, is_global_unique)
values ('former_isin', 'An ISIN the company had before', true),
       ('former_cusip', 'A CUSIP the company had before', true),
       ('former_figi', 'A FIGI the company had before', true),
       ('former_share_class_figi', 'A share-class FIGI the company had before', true),
       ('former_ticker', 'A US ticker of a record merged into this one', false)
on conflict (code) do nothing;

create table if not exists market.security_merge (
  dropped_id     uuid primary key,
  kept_id        uuid not null,
  reason         text not null check (reason in ('share_class', 'same_symbol')),
  dropped_name   text,
  dropped_symbol text,
  moved          jsonb not null,
  already_held   jsonb not null,
  other_line     jsonb not null,
  merged_at      timestamptz not null default now()
);

comment on table market.security_merge is
  'Every record merged into another. By table: rows that moved; rows whose fact the survivor already '
  'held; and rows about another price line, which are not carried over. `market.symbol_alias` reads '
  'it, so the old symbol still opens the company.';

grant select, insert, update, delete on market.security_merge to service_role;
grant select on market.security_merge to ingest_rw, anon, authenticated, metrics_ro;
alter table market.security_merge enable row level security;
drop policy if exists security_merge_public_read on market.security_merge;
create policy security_merge_public_read on market.security_merge for select using (true);

-- ------------------------------------------------------------------------------------------------
-- What happens to each table's rows.
--
--   all      every row moves (its key does not name the company)
--   union    a row moves where the survivor holds none under the same keys
--   whole    the rows move only when the survivor holds none at all
--   line     like union, and only when both records price the same symbol
--   own      handled by name in `market.merge_security`
create or replace function market.security_merge_rules()
returns table (table_name text, treatment text, keys text[])
language sql immutable
set search_path to 'market', 'pg_catalog'
as $function$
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
    ('listing',                   'union', array['exch_code']),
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
    ('ttm_derivation',            'own',   array[]::text[])
$function$;

-- ------------------------------------------------------------------------------------------------
-- Which companies are held twice under one share class, and which record survives.
--
-- THE SURVIVOR IS THE ONE WHOSE SYMBOL IS THE COMPANY'S LINE, in this order:
--   1. its symbol is one the promotion probe saw Yahoo price (a KOSDAQ company asked as `.KS` gets
--      a copy of the right line's bars, so a history proves nothing there);
--   2. its symbol is the home line OpenFIGI names for either record;
--   3. more bars, unless both price the same symbol;
--   4. more statements, then the older record.
create or replace view market.duplicate_security as
with pair as materialized (
  select distinct least(q.security_id, i.security_id) as a,
         greatest(q.security_id, i.security_id) as b, i.value as share_class_figi
    from market.identifier_probe q
    join market.security_identifier i
      on i.kind_code = 'share_class_figi' and i.value = q.value and i.security_id <> q.security_id
    join market.security s on s.security_id = q.security_id and s.security_type_code = 'equity'
    join market.security h on h.security_id = i.security_id and h.security_type_code = 'equity'
   where q.scheme = 'share_class_figi' and q.outcome = 'hit'
     and not exists (select 1 from market.security_identifier o
                      where o.security_id = q.security_id and o.kind_code = 'share_class_figi')
), side as materialized (
  select p.a, p.b, p.share_class_figi, x.security_id, s.name, s.first_seen_at,
         (select y.symbol from market.security_symbol y where y.security_id = x.security_id) as symbol
    from pair p
   cross join lateral (values (p.a), (p.b)) x (security_id)
    join market.security s on s.security_id = x.security_id
), judged as (
  select d.*,
         exists (select 1 from market.promotion_probe pp
                  where pp.outcome = 'priced' and upper(pp.symbol) = upper(d.symbol)) as priced,
         exists (select 1 from market.identifier_probe h
                  where h.security_id in (d.a, d.b) and h.scheme = 'symbol'
                    and h.provider = 'openfigi' and h.outcome = 'hit'
                    and upper(h.value) = upper(d.symbol)) as home,
         case when count(d.symbol) over w = 2 and min(d.symbol) over w = max(d.symbol) over w then 0
              else (select count(*) from market.price_bar b where b.security_id = d.security_id)
          end as bars,
         (select count(*) from market.security_statement st
           where st.security_id = d.security_id) as statements
    from side d
  window w as (partition by d.a, d.b)
), ranked as (
  select j.*, row_number() over (partition by j.a, j.b
                                 order by j.priced desc, j.home desc, j.bars desc,
                                          j.statements desc, j.first_seen_at, j.security_id) as place
    from judged j
)
select k.security_id as kept_id, d.security_id as dropped_id, k.share_class_figi,
       k.symbol as kept_symbol, d.symbol as dropped_symbol,
       k.name as kept_name, d.name as dropped_name,
       case when k.priced then 'priced by the promotion probe'
            when k.home then 'the home line'
            when k.bars > d.bars then 'the longer price history'
            when k.statements > d.statements then 'more statements'
            else 'the older record' end as chosen_by
  from ranked k
  join ranked d on d.a = k.a and d.b = k.b and d.place = 2
 where k.place = 1;

grant select on market.duplicate_security to service_role, ingest_rw, anon, authenticated, metrics_ro;

-- ------------------------------------------------------------------------------------------------
-- Merge one record into another. NOT GRANTED TO THE WORKER: it may merge only the pairs
-- `market.duplicate_security` names, through `market.merge_duplicate_securities` below.
create or replace function market.merge_security(p_keep uuid, p_drop uuid, p_reason text)
returns jsonb
language plpgsql
set search_path to 'market', 'pg_catalog'
as $function$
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
      if v_rule.table_name in ('listing', 'security_listing') then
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

revoke execute on function market.merge_security(uuid, uuid, text) from public;
grant execute on function market.merge_security(uuid, uuid, text) to service_role;

-- The pairs the share class names, merged, at most `p_limit` in one call. The bound is what a
-- wrong evidence row could cost before someone reads the log.
create or replace function market.merge_duplicate_securities(p_limit integer)
returns jsonb
language plpgsql security definer
set search_path to 'market', 'pg_catalog'
as $function$
declare
  v_pair   record;
  v_used   uuid[] := '{}';
  v_merged jsonb := '[]';
  v_found  integer;
begin
  select count(*) into v_found from market.duplicate_security;
  for v_pair in select * from market.duplicate_security order by kept_symbol, dropped_id loop
    exit when jsonb_array_length(v_merged) >= greatest(0, coalesce(p_limit, 0));
    -- Three records of one class are two pairs sharing a member: the second waits for the next call.
    continue when v_pair.kept_id = any (v_used) or v_pair.dropped_id = any (v_used);
    v_merged := v_merged || (market.merge_security(v_pair.kept_id, v_pair.dropped_id, 'share_class')
                             || jsonb_build_object('chosen_by', v_pair.chosen_by));
    v_used := v_used || v_pair.kept_id || v_pair.dropped_id;
  end loop;
  if jsonb_array_length(v_merged) > 0 then perform market.refresh_symbol_map(); end if;
  return jsonb_build_object('found', v_found, 'merged', v_merged);
end;
$function$;

revoke execute on function market.merge_duplicate_securities(integer) from public;
grant execute on function market.merge_duplicate_securities(integer) to ingest_rw, service_role;

-- ------------------------------------------------------------------------------------------------
-- A merged record's symbol still opens the company.
create or replace view market.symbol_alias as
with named as (
  select l.provider_symbol as symbol, l.security_id
    from market.listing l where l.provider_symbol is not null
  union
  select i.value, i.security_id
    from market.security_identifier i where i.kind_code in ('ticker', 'former_ticker')
  union
  select m.dropped_symbol, m.kept_id
    from market.security_merge m where m.dropped_symbol is not null
)
select n.symbol, min(n.security_id::text)::uuid as security_id, min(c.symbol) as current_symbol
  from named n
  join market.symbol_security c on c.security_id = n.security_id
 where n.symbol <> c.symbol
   and not exists (select 1 from market.symbol_security x where x.symbol = n.symbol)
 group by n.symbol
having count(distinct n.security_id) = 1;

-- Tracking a line by hand checks the share class, and stores it.
CREATE OR REPLACE FUNCTION market.promote_listing(p_figi text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'public'
AS $function$
declare
  v_claims jsonb;
  v_role text;
  v_listing record;
  v_security_id uuid;
  v_symbol text := null;
begin
  -- THE JWT CLAIMS COME FROM PostgREST's GUC, read directly rather than through auth.jwt() so the
  -- function does not depend on the Supabase auth schema (which a migration harness may lack).
  -- `app_metadata.role` is the ONE place a role cannot be self-assigned (user_metadata is writable
  -- through the ordinary auth API); the edge function enforces the same check on the same field.
  v_claims := coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
  v_role := v_claims #>> '{app_metadata,role}';
  -- WRITTEN POSITIVELY AND COALESCED, the falsy-NULL gate this schema has paid for once: with no
  -- JWT at all, `v_role` is NULL and `NULL <> 'admin'` is NULL, so the obvious negation lets the
  -- gate FAIL OPEN — an unauthenticated caller would promote anything.
  if not coalesce(v_role = 'admin' or (v_claims #> '{app_metadata,roles}' ? 'admin'), false) then
    return jsonb_build_object('promoted', false, 'reason', 'admins only');
  end if;

  if p_figi is null or length(trim(p_figi)) = 0 then
    return jsonb_build_object('promoted', false, 'reason', 'a figi is required');
  end if;

  -- Already ours is a SUCCESS (a no-op), not an error — two people tapping the same row must not
  -- fail for the second one.
  if exists (select 1 from market.security_identifier
              where kind_code = 'figi' and value = p_figi) then
    return jsonb_build_object('figi', p_figi, 'promoted', false, 'reason', 'already tracked');
  end if;

  select * into v_listing from market.venue_listing where figi = p_figi;
  -- THE COMPANY MAY BE TRACKED UNDER ANOTHER LINE. The share class is the same on every venue, so
  -- holding it means holding the company; tracking it again would make a second record of it.
  if exists (select 1 from market.security_identifier
              where kind_code = 'share_class_figi' and value = v_listing.share_class_figi) then
    return jsonb_build_object('figi', p_figi, 'promoted', false, 'reason', 'already tracked');
  end if;
  if v_listing.figi is null then
    -- NOT IN THE DIRECTORY, AND THERE IS NO FALLBACK ANY MORE. The discovery sweep must have
    -- reached the listing first; telling the caller honestly beats inventing a security from a
    -- ticker that might mean a different company in a different venue.
    return jsonb_build_object('figi', p_figi, 'promoted', false,
                              'reason', 'unknown figi — the venue sweep has not catalogued it');
  end if;

  -- A LINE THE DIRECTORY STOPPED RETURNING IS NOT OFFERED, so it cannot be tracked by hand either:
  -- minting a security for a delisted company spends a month of provider calls on nothing.
  if v_listing.absent_since is not null then
    return jsonb_build_object('figi', p_figi, 'promoted', false,
                              'reason', 'the venue directory has not returned this listing since '
                                        || to_char(v_listing.absent_since, 'YYYY-MM-DD'));
  end if;

  v_security_id := gen_random_uuid();

  insert into market.security (security_id, name, security_type_code, country_iso2, is_tradeable)
  values (v_security_id, v_listing.name, 'equity', v_listing.country_iso2, true);

  -- FIGI first, because it is what stops this listing being offered as untracked again. A row's
  -- `composite_figi` can be NULL (a listing with no composite), in which case its own FIGI holds —
  -- the edge handler coalesced the same way.
  insert into market.security_identifier (kind_code, value, security_id, source_code)
  select v.kind_code, v.value, v_security_id, 'openfigi'
    from (values ('figi', coalesce(v_listing.composite_figi, p_figi)),
                 ('share_class_figi', v_listing.share_class_figi),
                 -- Only a US line's ticker is a `ticker` (see `promote_share_classes`).
                 ('ticker', case when v_listing.country_iso2 = 'US' then upper(v_listing.ticker) end)
         ) v (kind_code, value)
   where v.value is not null
  on conflict (kind_code, value) do nothing;

  if v_listing.provider_symbol is not null then
    insert into market.security_provider_symbol (security_id, provider_code, symbol)
    values (v_security_id, 'yfinance', v_listing.provider_symbol)
    on conflict (security_id, provider_code) do nothing;
    v_symbol := v_listing.provider_symbol;
  else
    v_symbol := v_listing.ticker;
  end if;

  -- THE ONE WRITER OF THE SYMBOL MAP'S INPUTS OUTSIDE DAGSTER refreshes it itself, so the security
  -- a person just tracked resolves on its own page at once rather than at the next tick.
  perform market.refresh_symbol_map();

  return jsonb_build_object(
    'figi', p_figi,
    'promoted', true,
    'securityId', v_security_id,
    'symbol', v_symbol,
    'note', 'the sector arrives on the next security-profiles run; prices and returns on the price lane''s history pass'
  );
end;
$function$;
