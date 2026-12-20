-- A CHINESE BANK'S REGIONAL SEGMENTS ARE PLACES (the user's decision, 2026-12-20): filed on the
-- operating-segment axis, and read as geography through `segment_member`, so classification never
-- files a region as a business.
begin;
do $$
begin
  if exists (select 1 from market.segment_member
              where member_code in ('cninfo:长三角地区', 'cninfo:京津冀地区', 'cninfo:济南地区')
                and (kind <> 'geography' or country_iso2 is distinct from 'CN')) then
    raise exception 'a Chinese bank''s region is not a place in China';
  end if;
  if (select count(*) from market.segment_member
       where member_code in ('cninfo:长三角地区', 'cninfo:京津冀地区', 'cninfo:济南地区')) <> 3 then
    raise exception 'a Chinese bank''s region has no segment_member row';
  end if;
  if exists (select 1 from market.segment_member
              where member_code in ('cninfo:附属机构', 'cninfo:总行') and kind = 'geography') then
    raise exception 'subsidiaries and a head office are not places';
  end if;
  if (select version from market.segment_parser where regulator = 'cninfo') < 26 then
    raise exception 'China''s reports are not read again with the bank-note reader';
  end if;
end $$;
rollback;
