-- Taiwan's segment note is read by rule (migration 20261213220000).
--
-- The vocabulary itself is proven in muffin-ingest, against the mirror these rows copy
-- (`tests/unit/mops_note_rules.py`, three captured reports). Here: the rows exist where the lane
-- reads them, coverage is Taiwan's alone, and the labels and headings the reader depends on read as
-- they must. No pattern here uses `\b`, which a Postgres regular expression reads as a backspace.

\set ON_ERROR_STOP on

begin;

do $$
declare
  label text;
begin
  if not exists (select 1 from market.data_source where code = 'mops') then
    raise exception 'mops must be a data_source: every MOPS filing and segment row names it';
  end if;
  if not exists (select 1 from market.segment_parser where regulator = 'mops') then
    raise exception 'mops has no parser version: its queue would compare against NULL';
  end if;
  if not exists (select 1 from market.filing_form
                  where source_code = 'mops' and form_code = 'AI1' and is_annual and carries_segments) then
    raise exception 'the AI1 report must be an annual form that carries segments';
  end if;
  if (select string_agg(kind, ',' order by kind) from market.segment_axis where taxonomy = 'mops')
     is distinct from 'business,geography,product' then
    raise exception 'mops needs one axis of each kind, or security_segment_current drops its rows';
  end if;
  if (select string_agg(country_iso2, ',') from market.disclosure_coverage where source_code = 'mops')
     is distinct from 'TW' then
    raise exception 'mops covers Taiwan and nothing else';
  end if;

  -- Headings. Formosa introduces its segment table with a sentence naming 調節 (reconciliation):
  -- were 調節 a skip, it would skip the table (a skip wins within one heading).
  if exists (select 1 from market.segment_note_rule
              where regulator = 'mops' and rule = 'heading' and role = 'skip'
                and '合併公司營運部門資訊及調節如下:' ~ pattern) then
    raise exception 'a sentence naming the segments and their reconciliation must not skip the table';
  end if;
  if not exists (select 1 from market.segment_note_rule
                  where regulator = 'mops' and rule = 'heading' and role = 'skip'
                    and '(六)重要客戶資訊' ~ pattern) then
    raise exception 'the major-customers table must be skipped';
  end if;

  -- Labels.
  foreach label in array array['來自外部客戶收入', '外部收入', '營業收入', '收入'] loop
    if (select role from market.segment_note_rule
         where regulator = 'mops' and rule = 'label' and label ~ pattern
         order by priority desc limit 1) is distinct from 'revenue' then
      raise exception 'the mops label % must read as revenue', label;
    end if;
  end loop;
  foreach label in array array['合計', '合併', '總計'] loop
    if (select role from market.segment_note_rule
         where regulator = 'mops' and rule = 'label' and label ~ pattern
         order by priority desc limit 1) is distinct from 'total' then
      raise exception 'the mops label % must read as the total', label;
    end if;
  end loop;
  foreach label in array array['調整及銷除', '沖銷數'] loop
    if (select role from market.segment_note_rule
         where regulator = 'mops' and rule = 'label' and label ~ pattern
         order by priority desc limit 1) is distinct from 'adjustment' then
      raise exception 'the mops label % must read as an adjustment', label;
    end if;
  end loop;
  -- Intersegment revenue is no revenue line: read as one, it adds a second split of the same year.
  if (select role from market.segment_note_rule
       where regulator = 'mops' and rule = 'label' and '部門間收入' ~ pattern
       order by priority desc limit 1) is distinct from 'skip' then
    raise exception '部門間收入 (intersegment revenue) must be skipped';
  end if;

  -- Enabled since the lane read its whole grid (20261224170100): coverage counts only an enabled
  -- source, and left disabled Taiwan would read as a market no regulator serves.
  if (select enabled from market.disclosure_source where code = 'mops') is distinct from true then
    raise exception 'mops must be enabled: its lane is live';
  end if;
  if (select country_iso2 from market.segment_member where member_code = 'mops:中國大陸')
     is distinct from 'CN' then
    raise exception 'mops:中國大陸 must be China';
  end if;
end $$;

rollback;
