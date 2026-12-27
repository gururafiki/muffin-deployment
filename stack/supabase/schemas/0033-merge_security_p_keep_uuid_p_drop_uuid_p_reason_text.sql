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
