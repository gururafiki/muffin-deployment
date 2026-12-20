-- India's integrated filings (taxonomy `in-capmkt`) are read on the same segment axes as the results
-- list's (`in-bse-fin`): every `in-bse-fin` axis has an `in-capmkt` twin of the same kind, priority
-- and pin, and nothing else carries the prefix. Without the twins, Reliance's FY2026 split, and every
-- Indian result since March 2025, places nothing.
begin;
do $$
declare
  missing int;
  extra int;
  bse int;
begin
  select count(*) into bse from market.segment_axis where taxonomy = 'in-bse-fin';
  if bse < 4 then
    raise exception 'the results list''s segment axes are gone: % in-bse-fin rows', bse;
  end if;
  select count(*) into missing
    from market.segment_axis b
   where b.taxonomy = 'in-bse-fin'
     and not exists (
       select 1 from market.segment_axis c
        where c.taxonomy = 'in-capmkt'
          and c.axis = replace(b.axis, 'in-bse-fin:', 'in-capmkt:')
          and c.kind = b.kind and c.priority = b.priority
          and c.required_member is not distinct from b.required_member);
  if missing > 0 then
    raise exception '% in-bse-fin segment axes have no in-capmkt twin: India''s integrated filings '
                    'would place nothing on them', missing;
  end if;
  select count(*) into extra
    from market.segment_axis c
   where c.taxonomy = 'in-capmkt'
     and not exists (select 1 from market.segment_axis b
                      where b.taxonomy = 'in-bse-fin'
                        and b.axis = replace(c.axis, 'in-capmkt:', 'in-bse-fin:'));
  if extra > 0 then
    raise exception '% in-capmkt axes have no in-bse-fin twin', extra;
  end if;
end $$;
rollback;
