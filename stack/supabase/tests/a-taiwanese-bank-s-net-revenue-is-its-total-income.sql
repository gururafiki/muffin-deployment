-- A Taiwanese bank's net revenue is its total income, and a single company's report is read
-- (migration 20261226200300). The tables themselves are proven in muffin-ingest, against the mirror of
-- these rows and seven captured reports. Here: how each label reads, and that nothing else changed.

\set ON_ERROR_STOP on

begin;

do $$
declare
  t record;
  got text;
begin
  for t in
    select * from (values
      ('淨收益', 'total_income'), ('淨收益(損失)', 'total_income'), ('淨收益(損)', 'total_income'),
      ('合併淨收益', 'total_income'), ('收益淨額', 'total_income'),
      -- Parts of it, and what is left after costs, are not the total.
      ('利息淨收益', null), ('利息以外淨收益', null), ('手續費淨收益', null), ('稅後淨利', null),
      ('來自外部客戶收入', 'revenue'), ('營業收入', 'revenue'), ('部門損益', 'operating_income'),
      ('營運部門合計', 'subtotal'), ('小計', 'subtotal'),
      ('合計', 'total'), ('合計數', 'total'), ('金控合併', 'total'),
      ('調整及銷除', 'adjustment'), ('調整及', 'adjustment'), ('沖銷數', 'adjustment'),
      -- A company's own `調整後…` is a member's name or a metric, never the adjustment column.
      ('調整後營業利益', null)
    ) as x(label, role)
  loop
    select role into got from market.segment_note_rule
     where regulator = 'mops' and rule = 'label' and t.label ~ pattern
     order by priority desc limit 1;
    if got is distinct from t.role then
      raise exception 'the mops label % reads as %, not %', t.label, coalesce(got, 'nothing'), coalesce(t.role, 'nothing');
    end if;
    got := null;
  end loop;

  foreach got in array array['十四、部門資訊', '(一)部門別資訊:', '十四、部門別財務資訊', '營運部門別'] loop
    if not exists (select 1 from market.segment_note_rule where regulator = 'mops' and rule = 'heading'
                      and role = 'business' and got ~ pattern) then
      raise exception 'the heading % must open a table of segments', got;
    end if;
  end loop;

  if (select count(*) from market.filing_form where source_code = 'mops' and is_annual and carries_segments
         and form_code in ('AI1', 'AI2')) <> 2 then
    raise exception 'both of a Taiwanese company''s annual reports carry the note';
  end if;
  -- One pattern a rule: the ones replaced are gone, or two would compete at one priority.
  if exists (select 1 from market.segment_note_rule where regulator = 'mops' and rule = 'label'
              group by priority having count(*) > 1) then
    raise exception 'two mops label patterns share a priority';
  end if;
end $$;

rollback;
