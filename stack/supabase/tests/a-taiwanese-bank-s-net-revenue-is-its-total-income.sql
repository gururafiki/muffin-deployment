-- A Taiwanese bank's net revenue is its total income, and a single company's report is read
-- (migration 20261226230200). The tables themselves are proven in muffin-ingest, against the mirror of
-- these rows and seven captured reports. Here: how each label reads, that nothing else changed, and
-- that the companies whose reading changed are read again, once.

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

-- Three reports of a listed company, one never read and one filed elsewhere under the same name
-- pattern; and one of a company that reads the same.
insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.security (security_id, name, security_type_code) values
  ('00000000-0000-0000-0000-0000000ee001', 'EE01', 'equity') on conflict (security_id) do nothing;
insert into market.security_filing
  (security_id, accession_number, source_code, segments_parsed_at, segments_parser_version,
   report_type, report_date)
select '00000000-0000-0000-0000-0000000ee001', acc, 'sec-submissions', now(), version, form,
       '2025-12-31'::date
  from (values ('202504_1210_AI1.pdf', 3, 'AI1'), ('202404_1210_AI2.pdf', 3, 'AI2'),
               ('202304_1210_AI1.pdf', 0, 'AI1'), ('202504_1210_10K.pdf', 21, '10-K'),
               ('202504_0000_AI1.pdf', 3, 'AI1')) v(acc, version, form);
delete from market.one_shot where key = 'mops-names-and-regions-2026-12-26';
\i stack/supabase/migrations/20261226230200_taiwan_s_banks_and_single_companies_are_read.sql
do $$
declare
  got text;
begin
  select string_agg(accession_number, ',' order by accession_number collate "C") into got
    from market.security_filing
   where security_id = '00000000-0000-0000-0000-0000000ee001' and segments_parser_version = 0;
  if got is distinct from
     '202304_1210_AI1.pdf,202404_1210_AI2.pdf,202504_1210_AI1.pdf' then
    raise exception 'the wrong Taiwanese reports are read again: %', got;
  end if;
  if (select reason from market.one_shot where key = 'mops-names-and-regions-2026-12-26')
     is distinct from 're-queued 2 reports of the companies whose reading changed' then
    raise exception 'the re-queue counted wrongly';
  end if;
end $$;
update market.security_filing set segments_parser_version = 3
 where security_id = '00000000-0000-0000-0000-0000000ee001';
\i stack/supabase/migrations/20261226230200_taiwan_s_banks_and_single_companies_are_read.sql
do $$
begin
  if exists (select 1 from market.security_filing where segments_parser_version = 0
              and security_id = '00000000-0000-0000-0000-0000000ee001') then
    raise exception 'the reports were queued twice';
  end if;
end $$;

rollback;
