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
