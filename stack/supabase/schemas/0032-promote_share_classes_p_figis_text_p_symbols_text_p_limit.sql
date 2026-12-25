CREATE OR REPLACE FUNCTION market.promote_share_classes(p_figis text[], p_symbols text[], p_limit integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'market', 'pg_catalog'
AS $function$
declare
  v_policy  market.promotion_policy;
  v_limit   integer;
  v_done    integer;
  v_held    integer;
  v_venues  jsonb;
begin
  select * into v_policy from market.promotion_policy where id;
  if v_policy.id is null then
    return jsonb_build_object('promoted', 0, 'reason', 'no promotion policy');
  end if;
  if v_policy.paused then
    return jsonb_build_object('promoted', 0, 'reason', 'paused');
  end if;
  if coalesce(cardinality(p_figis), 0) <> coalesce(cardinality(p_symbols), 0) then
    raise exception 'promote_share_classes: % lines and % symbols; each line needs the spelling Yahoo priced',
      coalesce(cardinality(p_figis), 0), coalesce(cardinality(p_symbols), 0);
  end if;
  v_limit := greatest(0, least(coalesce(p_limit, 0), v_policy.wave_size));
  if v_limit = 0 then
    return jsonb_build_object('promoted', 0, 'reason', 'no capacity', 'asked', p_limit);
  end if;

  -- A SPELLING ANOTHER SECURITY ALREADY HOLDS is skipped and counted: the directory can offer a
  -- class whose tracked twin predates its share-class identifier, and its verified spelling is the
  -- twin's symbol. Minting it would fail the whole wave on the unique key.
  select count(*) into v_held
    from unnest(p_figis, p_symbols) as h (figi, symbol)
   where exists (select 1 from market.security_provider_symbol ps where upper(ps.symbol) = upper(h.symbol));

  -- THE LINES HANDED IN ARE STILL CHECKED AGAINST THE CANDIDATES, so a class promoted since the
  -- caller chose them, or a line the directory has stopped returning, is skipped rather than
  -- minted twice. THEIR ORDER IS THE WAVE'S: the caller asked the provider in candidate order, and
  -- a line it could not verify is simply absent from the arrays.
  --
  -- ONE STATEMENT, NO TEMP TABLE. A temp table belongs to whichever role created it, so a second
  -- wave in one session, as another role, cannot drop it (measured in the guard: "must be owner of
  -- table wave"). Data-modifying CTEs run to completion whether or not the outer query reads them,
  -- and the foreign keys are checked at the end of the statement, when every security exists.
  --
  -- ONE CANDIDATE PER PRICE SYMBOL: `security_provider_symbol` is unique on (provider, symbol), and
  -- two rows of one statement claiming one symbol would fail the whole wave.
  with handed as (
    select h.figi, h.symbol, h.position
      from unnest(p_figis, p_symbols) with ordinality as h (figi, symbol, position)
     where h.symbol is not null
       and not exists (select 1 from market.security_provider_symbol ps
                        where upper(ps.symbol) = upper(h.symbol))
  ),
  wave as materialized (
    select gen_random_uuid() as security_id, c.*
      from (select distinct on (upper(h.symbol)) pc.*, h.symbol as yahoo_symbol, h.position
              from market.promotion_candidate pc
              join handed h on h.figi = pc.figi
             order by upper(h.symbol), h.position) c
     order by c.position
     limit v_limit
  ),
  securities as (
    insert into market.security (security_id, name, security_type_code, country_iso2, is_tradeable)
    select w.security_id, w.name, 'equity', w.country_iso2, true from wave w
    returning security_id
  ),
  identifiers as (
    insert into market.security_identifier (kind_code, value, security_id, source_code)
    select 'share_class_figi', w.share_class_figi, w.security_id, 'openfigi' from wave w
    union all
    select 'figi', coalesce(w.composite_figi, w.figi), w.security_id, 'openfigi' from wave w
    union all
    -- ONLY A US LINE'S TICKER IS A `ticker`: it is OpenFIGI's US answer everywhere else, and SEC's map
    -- joins on it. Until 2026-12-25 a London `API` was stored so and got Agora's SEC number.
    select 'ticker', upper(w.ticker), w.security_id, 'openfigi' from wave w
     where w.ticker is not null and w.country_iso2 = 'US'
    on conflict (kind_code, value) do nothing
    returning 1
  ),
  symbols as (
    insert into market.security_provider_symbol (security_id, provider_code, symbol)
    select w.security_id, 'yfinance', w.yahoo_symbol from wave w
    on conflict (security_id, provider_code) do nothing
    returning 1
  )
  select (select count(*) from securities),
         coalesce((select jsonb_object_agg(exch_code, n)
                     from (select exch_code, count(*) as n from wave group by exch_code) x), '{}')
    into v_done, v_venues;

  return jsonb_build_object(
    'promoted', v_done,
    'handed', coalesce(cardinality(p_figis), 0),
    'symbol_held', v_held,
    'asked', p_limit,
    'wave_size', v_policy.wave_size,
    'by_venue', v_venues,
    'candidates_left', (select count(*) from market.promotion_candidate));
end;
$function$;
