CREATE OR REPLACE FUNCTION market.worker_writes()
 RETURNS SETOF text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  values
    -- Prices, FX, indices and returns.
    ('price_bar'), ('security_return'), ('security_price_span'), ('fx_rate'), ('index_return'),
    -- The universe: discovery, listings, symbology and promotion.
    ('venue_listing'), ('security_listing'), ('security'), ('security_identifier'),
    ('security_provider_symbol'), ('identifier_probe'), ('promotion_probe'), ('issuer'),
    ('fund_holding'),
    -- N-PORT's lookups, learned from filings.
    ('currency'), ('asset_category'), ('issuer_category'), ('coupon_kind'),
    -- Yahoo company data.
    ('security_profile'), ('security_officer'), ('security_fundamentals'), ('security_share_stats'),
    ('security_estimate'), ('security_taxonomy'), ('taxonomy_node'), ('security_corporate_action'),
    ('security_price_target'),
    -- Earnings, news, macro.
    ('earnings_calendar'), ('security_eps_history'), ('news_article'), ('news_security'),
    ('macro_observation'),
    -- SEC: filings, filers, facts, fiscal periods, insiders.
    ('security_filer'), ('security_filing'), ('filer_profile'), ('security_former_name'),
    ('sec_predecessor'), ('fiscal_calendar'), ('fiscal_period'), ('security_statement'),
    ('insider_trade'),
    -- Derived metrics.
    ('security_metric'), ('ttm_derivation'), ('derivation_failure'),
    -- Segments.
    ('security_segment'), ('segment_note_table'), ('edinet_document')
$function$;
