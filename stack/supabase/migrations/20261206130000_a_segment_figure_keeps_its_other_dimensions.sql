-- A SEGMENT FIGURE KEEPS ITS OTHER DIMENSIONS: the column, and the rule that such a figure is never
-- part of a served split. Step 1 of the umbrella's docs/specs/2026-12-06-every-segment-figure-is-kept.md.
--
-- WHY. The segment readers decide what a served split is, and until now they also decided what is
-- KEPT: a fact carrying any dimension beyond its segment axis and parent was dropped at parse time.
-- Measured 2026-12-06 over each SEC filer's newest held annual instance (2,385 filers), about
-- 66,000 dimensioned figures of a segment metric were never stored, against ~96,500 that were:
--   15,804 a segment axis plus an unknown standard axis       (642 filers)
--    2,264 a segment axis plus a filer-defined axis            (61)
--      705 a pinned qualifier on another member                (46)
--      769 three or more segment axes                          (22)
--   28,018 no segment axis at all (major customers, acquisitions, legal entities…)  (1,853)
--    8,759 qualifier-only totals (eliminations and the like)  (830)
-- The user's rule (2026-12-06): every figure that may carry relevant information is stored and
-- shown, even when it does not add up. A rule may decide the split; it never decides what is kept.
--
-- `qualifiers` holds those other dimensions as sorted `axis=member` pairs joined by `;`. `''` is
-- every row stored before today, and the only value a served split ever reads.
--
-- A QUALIFIED FIGURE IS NEVER PLACED. Every served reader selects `partition_id = 1` (and the
-- reconciliation reads `reconciled_to`), so this check makes them correct by construction rather
-- than by each remembering a filter. `not valid` here, validated in the next file, which already
-- holds a SHARE lock for the key build: this file only takes the brief ACCESS EXCLUSIVE that adding
-- a column with a constant default needs (0.38 s measured on production, rolled back).

alter table market.security_segment add column if not exists qualifiers text not null default '';

comment on column market.security_segment.qualifiers is
  'The figure''s dimensions beyond its axis and parent, as sorted `axis=member` pairs joined by '
  '`;`. Empty for a figure of a split. A qualified figure is never placed (partition 0, no '
  'reconciliation target) and is served only by `security_segment_other`.';

do $$
begin
  if not exists (select 1 from pg_constraint
                  where conrelid = 'market.security_segment'::regclass
                    and conname = 'security_segment_qualified_is_never_placed') then
    alter table market.security_segment
      add constraint security_segment_qualified_is_never_placed
      check (qualifiers = '' or (partition_id = 0 and reconciled_to is null)) not valid;
  end if;
end $$;

-- A FALLBACK TOTAL CAN BE SCOPED TO AN INDUSTRY. Santander states its business lines as segment
-- `GrossProfit`, which for a bank is its total income (the bank note, 2026-11-28) and for any
-- other company is gross profit, which is not a total of the company. Null on both means every
-- filer. Read by the segment library from step 2; the scoped row lands with the filer axes.
alter table market.segment_total_concept add column if not exists sic_from integer;
alter table market.segment_total_concept add column if not exists sic_to integer;

do $$
begin
  if not exists (select 1 from pg_constraint
                  where conrelid = 'market.segment_total_concept'::regclass
                    and conname = 'segment_total_concept_sic_range') then
    alter table market.segment_total_concept
      add constraint segment_total_concept_sic_range
      check ((sic_from is null) = (sic_to is null) and (sic_from is null or sic_from <= sic_to));
  end if;
end $$;

comment on column market.segment_total_concept.sic_from is
  'With `sic_to`, the SEC SIC range a row applies to (inclusive). Null on both: every filer.';
