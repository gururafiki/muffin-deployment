-- A Nordic total, subtotal or group item is no segment (migration 20261212170000).
--
-- The vocabulary is proven in muffin-ingest against the mirror these rows come from
-- (`tests/unit/esef_rules.py`, every alternative mutation-proven). Here: the rows exist where the
-- lane reads them, with the role each measured name needs. Only alternatives free of `\b` are
-- checked: Postgres reads `\b` as a backspace, and the lane matches with Python.

\set ON_ERROR_STOP on

begin;

do $$
declare
  label text;
  role_wanted text;
begin
  for label, role_wanted in values
    ('Koncernen totalt', 'total'),         -- Embracer, Vimian: served as one-member splits
    ('Yhteensä', 'total'),                 -- Kalmar
    ('Segmentit yhteensä', 'subtotal'),    -- Kalmar, Terveystalo
    ('Sub Total', 'subtotal'),
    ('Koncernen Segment', 'subtotal'),     -- NCC
    ('Justerad total', 'subtotal'),        -- EQT, the segments before its adjustments
    ('Jämförelsestörande poster', 'adjustment'),  -- EQT, items affecting comparability
    ('Skillnad redovisningsprinciper', 'adjustment'),  -- Skanska, inside its split
    ('Unallocated items', 'adjustment'),
    ('Konsernihallinto', 'adjustment')
  loop
    if not exists (select 1 from market.segment_note_rule
                    where regulator = 'esef' and rule = 'label' and role = role_wanted
                      and label ~ pattern) then
      raise exception 'the esef label % must read as %', label, role_wanted;
    end if;
  end loop;
  if not exists (select 1 from market.segment_note_rule
                  where regulator = 'edinet' and rule = 'label' and role = 'capital_expenditure'
                    and '有形固定資産の増加額' ~ pattern) then
    raise exception 'E05045''s 有形固定資産の増加額 must read as capital expenditure';
  end if;
  -- A place naming the group is a member, never a group item.
  if exists (select 1 from market.segment_note_rule
              where regulator = 'esef' and rule = 'label' and role in ('total', 'subtotal', 'adjustment')
                and 'Sverige (koncernens hemland)' ~ pattern) then
    raise exception 'Sverige (koncernens hemland) is a country, not a group item';
  end if;
end $$;

\echo ok: a Nordic total, subtotal or group item is no segment

rollback;
