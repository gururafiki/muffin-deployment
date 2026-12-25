-- A `ticker` IS A US TICKER. Everywhere else in this schema it is OpenFIGI's answer for the US line, and
-- SEC's ticker map joins on it to give a company its SEC number.
--
-- WHY. A company added from an exchange directory had its LOCAL ticker stored as one: 4,006 of them
-- (measured 2026-12-25). Three got another company's SEC number that way and would have been served its
-- filings: abrdn Property Income Trust (`API`, Agora), Arbuthnot Banking (`ARBB`, ARB IOT) and
-- Alternative Income REIT (`AIRE`, reAlpha). `(kind_code, value)` is unique, so each also keeps the real
-- owner of that US ticker from holding it. Found by comparing every company's name with SEC's.
--
-- WHAT.
--   1. Both promotion functions store the ticker of a US line only.
--   2. The local tickers go. They are the ones of a company with no ISIN (so nothing asked OpenFIGI for its
--      US line) whose Yahoo symbol carries a venue suffix. Nothing is lost: the directory holds the ticker
--      and the company its symbol. BABA, added from its US line, has no suffix and keeps its own.
--   3. An SEC number that came through one of them is cleared. The trigger on the table then withdraws the
--      registration. None of the three had collected a filing yet.
--
-- Guard: tests/a-ticker-is-a-us-ticker.sql.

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

create temp table local_ticker on commit drop as
select i.security_id, i.value
  from market.security_identifier i
  join market.security_provider_symbol p
    on p.security_id = i.security_id and p.provider_code = 'yfinance' and p.symbol like '%.%'
 where i.kind_code = 'ticker' and i.source_code = 'openfigi'
   and not exists (select 1 from market.security_identifier x
                    where x.security_id = i.security_id and x.kind_code = 'isin');

delete from market.security_identifier i using local_ticker t
 where i.kind_code = 'ticker' and i.value = t.value and i.security_id = t.security_id;

update market.security s set cik = null
  from local_ticker t
 where t.security_id = s.security_id and s.cik is not null;

drop table local_ticker;

refresh materialized view market.symbol_security;
