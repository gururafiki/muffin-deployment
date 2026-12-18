-- Taiwan's revenue note and its other spellings are read (migration 20261214130000).
--
-- The rules themselves are proven in muffin-ingest against the mirror these rows copy. Here: each
-- label and heading the first gate needed reads as it must, and no replaced pattern is left beside
-- its replacement, where it could still decide. No pattern here uses `\b`.

\set ON_ERROR_STOP on

begin;

do $$
declare
  label text;
begin
  -- The mirror holds 4 headings, 8 labels and 1 member rule: a stale pattern left beside its
  -- replacement makes 14 or more.
  if (select count(*) from market.segment_note_rule where regulator = 'mops') <> 13 then
    raise exception 'mops must hold the 13 rules its mirror holds, not %',
      (select count(*) from market.segment_note_rule where regulator = 'mops');
  end if;

  foreach label in array array['主要產品', '(二)主要產品及勞務收入:', '(二)主要產品收入'] loop
    if not exists (select 1 from market.segment_note_rule
                    where regulator = 'mops' and rule = 'heading' and role = 'product'
                      and label ~ pattern) then
      raise exception 'the heading % must name products', label;
    end if;
  end loop;
  foreach label in array array['主要地區市場', '(四)地區資訊', '(三)地區別財務資訊:'] loop
    if not exists (select 1 from market.segment_note_rule
                    where regulator = 'mops' and rule = 'heading' and role = 'geography'
                      and label ~ pattern) then
      raise exception 'the heading % must name regions', label;
    end if;
  end loop;

  foreach label in array array['調節及銷除', '調節沖銷', '調整及沖銷', '調整與沖銷', '沖銷數', '調整'] loop
    if (select role from market.segment_note_rule
         where regulator = 'mops' and rule = 'label' and label ~ pattern
         order by priority desc limit 1) is distinct from 'adjustment' then
      raise exception 'the mops label % must read as an adjustment', label;
    end if;
  end loop;
  -- 小計 is the segments' subtotal, never an adjustment: its rule outranks the new one.
  if (select role from market.segment_note_rule
       where regulator = 'mops' and rule = 'label' and '小計' ~ pattern
       order by priority desc limit 1) is distinct from 'subtotal' then
    raise exception '小計 must read as a subtotal';
  end if;
  -- The adjustment rule is anchored: a segment named for what it adjusts is no elimination.
  if exists (select 1 from market.segment_note_rule
              where regulator = 'mops' and rule = 'label' and role = 'adjustment'
                and '調節器事業部' ~ pattern) then
    raise exception 'the adjustment rule must match a whole label';
  end if;

  if not exists (select 1 from market.segment_note_rule
                  where regulator = 'mops' and rule = 'member' and '澳大利亞' ~ pattern) then
    raise exception '澳大利亞 must read as a place';
  end if;
  if (select country_iso2 from market.segment_member where member_code = 'mops:澳大利亞')
     is distinct from 'AU' then
    raise exception 'mops:澳大利亞 must be Australia';
  end if;
end $$;

rollback;
