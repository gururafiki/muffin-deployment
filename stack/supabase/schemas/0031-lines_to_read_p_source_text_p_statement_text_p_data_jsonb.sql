CREATE OR REPLACE FUNCTION market.lines_to_read(p_source text, p_statement text, p_data jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
AS $function$
  -- A statement's lines as the derivation reads them: Yahoo's own, and the two it leaves out where its
  -- other lines settle them. The stored statement is never changed.
  select case
    when p_source <> 'yfinance' then p_data
    -- NO TOTAL REVENUE: one company in nine, mostly small Japanese and Korean ones. Gross profit plus
    -- cost of revenue comes to the total in 99.9% of the statements that state it, operating
    -- revenue alone in 99.6%. A stated total always wins, zero included.
    when p_statement = 'income' and jsonb_typeof(p_data -> 'total_revenue') is distinct from 'number' then
      p_data || jsonb_build_object('total_revenue', coalesce(
        market.stated(p_data, 'gross_profit') + market.stated(p_data, 'cost_of_revenue'),
        market.stated(p_data, 'operating_revenue')))
    -- NO LONG-TERM DEBT LINE, and leases and current debt already account for all of the debt: there is
    -- none. Where something is left over it is not said what, so nothing is read.
    when p_statement = 'balance' and jsonb_typeof(p_data -> 'long_term_debt') is distinct from 'number'
         and abs(market.stated(p_data, 'total_debt') - coalesce(market.stated(p_data, 'capital_lease_obligations'), 0)
                 - coalesce(market.stated(p_data, 'current_debt'), 0)) <= 0.01 * market.stated(p_data, 'total_debt')
      then p_data || '{"long_term_debt": 0}'::jsonb
    else p_data end
$function$;
