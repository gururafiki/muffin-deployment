CREATE OR REPLACE FUNCTION market.write_segment_spine(p_companies uuid[])
 RETURNS TABLE(rows_changed integer, companies uuid[])
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'market', 'pg_catalog'
 SET max_parallel_workers_per_gather TO '0'
AS $function$
begin
  -- DYNAMIC, so each call is planned for the companies it names: `= any(array)` as a known value
  -- reaches below the view's windows, and a plan kept for every value would read all of them.
  return query execute $q$
    with fresh as materialized (
      select
        c.security_id, c.axis, c.kind, c.member_code, c.concept_code, c.concept_name, c.revenue,
        c.operating_income, c.capital_expenditure, c.depreciation, c.cost_of_revenue,
        c.total_assets, c.operating_margin_pct, c.gross_margin_pct, c.capex_to_depreciation,
        c.return_on_segment_assets_pct, c.revenue_share_pct, c.currency_code, c.period_ending,
        c.accession_number, c.reconciled_to, c.country_iso2, c.member_label,
        c.long_lived_assets, c.goodwill
        from market.security_segment_current c
       $q$ || case when p_companies is null then '' else 'where c.security_id = any ($1)' end || $q$
    ), gone as (
      delete from market.security_segment_spine s
       where $q$ || case when p_companies is null then '' else 's.security_id = any ($1) and ' end || $q$
             not exists (select 1 from fresh f
                          where f.security_id = s.security_id and f.axis = s.axis
                            and f.member_code = s.member_code)
      returning s.security_id
    ), put as (
      insert into market.security_segment_spine as s (
        security_id, axis, kind, member_code, concept_code, concept_name, revenue,
        operating_income, capital_expenditure, depreciation, cost_of_revenue, total_assets,
        operating_margin_pct, gross_margin_pct, capex_to_depreciation,
        return_on_segment_assets_pct, revenue_share_pct, currency_code, period_ending,
        accession_number, reconciled_to, country_iso2, member_label, long_lived_assets, goodwill)
      select
        f.security_id, f.axis, f.kind, f.member_code, f.concept_code, f.concept_name, f.revenue,
        f.operating_income, f.capital_expenditure, f.depreciation, f.cost_of_revenue,
        f.total_assets, f.operating_margin_pct, f.gross_margin_pct, f.capex_to_depreciation,
        f.return_on_segment_assets_pct, f.revenue_share_pct, f.currency_code, f.period_ending,
        f.accession_number, f.reconciled_to, f.country_iso2, f.member_label,
        f.long_lived_assets, f.goodwill
        from fresh f
      on conflict (security_id, axis, member_code) do update set
        kind = excluded.kind, concept_code = excluded.concept_code,
        concept_name = excluded.concept_name, revenue = excluded.revenue,
        operating_income = excluded.operating_income,
        capital_expenditure = excluded.capital_expenditure,
        depreciation = excluded.depreciation, cost_of_revenue = excluded.cost_of_revenue,
        total_assets = excluded.total_assets,
        operating_margin_pct = excluded.operating_margin_pct,
        gross_margin_pct = excluded.gross_margin_pct,
        capex_to_depreciation = excluded.capex_to_depreciation,
        return_on_segment_assets_pct = excluded.return_on_segment_assets_pct,
        revenue_share_pct = excluded.revenue_share_pct, currency_code = excluded.currency_code,
        period_ending = excluded.period_ending, accession_number = excluded.accession_number,
        reconciled_to = excluded.reconciled_to, country_iso2 = excluded.country_iso2,
        member_label = excluded.member_label, long_lived_assets = excluded.long_lived_assets,
        goodwill = excluded.goodwill
      where (
        s.kind, s.concept_code, s.concept_name, s.revenue, s.operating_income,
        s.capital_expenditure, s.depreciation, s.cost_of_revenue, s.total_assets,
        s.operating_margin_pct, s.gross_margin_pct, s.capex_to_depreciation,
        s.return_on_segment_assets_pct, s.revenue_share_pct, s.currency_code, s.period_ending,
        s.accession_number, s.reconciled_to, s.country_iso2, s.member_label,
        s.long_lived_assets, s.goodwill)
        is distinct from (
        excluded.kind, excluded.concept_code, excluded.concept_name, excluded.revenue,
        excluded.operating_income, excluded.capital_expenditure, excluded.depreciation,
        excluded.cost_of_revenue, excluded.total_assets, excluded.operating_margin_pct,
        excluded.gross_margin_pct, excluded.capex_to_depreciation,
        excluded.return_on_segment_assets_pct, excluded.revenue_share_pct,
        excluded.currency_code, excluded.period_ending, excluded.accession_number,
        excluded.reconciled_to, excluded.country_iso2, excluded.member_label,
        excluded.long_lived_assets, excluded.goodwill)
      returning s.security_id
    ), touched as (select security_id from gone union all select security_id from put)
    select count(*)::integer, coalesce(array_agg(distinct security_id), '{}') from touched
  $q$ using p_companies;
end;
$function$;
