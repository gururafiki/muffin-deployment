-- A QUALIFIED SEGMENT FIGURE IS KEPT, SHOWN APART, AND NEVER SERVED AS PART OF A SPLIT.
--
-- WHY. From 2026-12-06 `security_segment` keeps every dimensioned figure of a segment metric (the
-- user's rule: a rule may decide the split, never what is kept). A figure with dimensions beyond
-- its axis and parent carries them in `qualifiers`. Toyota's intersegment revenue, Santander's
-- countries and a major customer's revenue are not lines of a split, and adding them to one is the
-- double count the partition design exists to prevent. So:
--   1. every served view reads exactly what it read before a qualified figure arrived;
--   2. a qualified figure can never be placed (the table refuses it);
--   3. `security_segment_other` shows them, with the unplaced figures, from each period's newest
--      filing, for the newest three fiscal years;
--   4. the company count Grafana and `sample_universe` report keeps its meaning.
--
-- THE FIXTURE MAKES THE CANDIDATE RULES DISAGREE.
--   * An AMENDMENT filed after the FY2025 report carries ONLY qualified figures for FY2025. A
--     served view that filters qualified rows AFTER ranking filings lets it take the period's rank
--     and drops the split; filtering before ranking leaves the split alone.
--   * The FY2024 report left `x:EMember` unplaced; the FY2025 report restated FY2024 without it.
--     Ranking only the unplaced rows surfaces the superseded 9; ranking every row of the period
--     does not.
--   * The major customer's FY2025 revenue is stated by both FY2025 filings: the report gives
--     A's and B's lines, the amendment restates A's (20). A group is one filing's statement,
--     as a split is: only the amendment's line is shown, never B's 12 from the older one.
--   * A qualified FY2022 figure lies outside the newest three years (FY2023..FY2025).
--   * An instant at a quarter end is a 10-Q's, and the table is per fiscal year: only the instant on
--     a year end shows. A 52/53-week filer's year end drifts, and `> newest - 3 years` showed a
--     fourth year (Apple FY2023 beside FY2026); three years is 35 months.
--   * A company whose only figures are qualified must not be counted as a company with segments.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZW','Periodia','ZW',false)
  on conflict (iso2) do nothing;
insert into market.currency (code) values ('USD') on conflict do nothing;

insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000000020601','T206 Splitter Inc','equity','ZW'),
  ('00000000-0000-0000-0000-000000020602','T206 Customers Only Inc','equity','ZW'),
  ('00000000-0000-0000-0000-000000020603','T206 Drifting Year Inc','equity','ZW')
on conflict do nothing;

insert into market.security_filing
  (security_id, accession_number, report_type, filing_date, source_code) values
  ('00000000-0000-0000-0000-000000020601','0000000206-25-000001','10-K',  date '2025-02-01','sec-segments'),
  ('00000000-0000-0000-0000-000000020601','0000000206-26-000001','10-K',  date '2026-02-01','sec-segments'),
  ('00000000-0000-0000-0000-000000020601','0000000206-26-000002','10-K/A',date '2026-03-01','sec-segments'),
  ('00000000-0000-0000-0000-000000020602','0000000206-26-000003','10-K',  date '2026-02-01','sec-segments')
on conflict do nothing;

-- THE SPLITS, as stored before 2026-12-06: nothing here is qualified.
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value,
   currency_code, partition_id, source_code, accession_number, reconciled_to) values
  -- FY2025, from the FY2025 report: A 60 + B 40 = 100; C unplaced; D an alternative split.
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:AMember','revenue','annual',date '2025-12-31',60,'USD',1,'sec-segments','0000000206-26-000001',100),
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:BMember','revenue','annual',date '2025-12-31',40,'USD',1,'sec-segments','0000000206-26-000001',100),
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:CMember','revenue','annual',date '2025-12-31',5,'USD',0,'sec-segments','0000000206-26-000001',null),
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:DMember','revenue','annual',date '2025-12-31',100,'USD',2,'sec-segments','0000000206-26-000001',100),
  -- FY2024: the FY2024 report stated A 50 + B 30 and left E unplaced at 9. The FY2025 report
  -- restated FY2024 as A 50 + B 30 and no E, so it owns A's and B's keys (the writer's
  -- `HELD_BY_NEWER`) and E is left as the older filing wrote it.
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:AMember','revenue','annual',date '2024-12-31',50,'USD',1,'sec-segments','0000000206-26-000001',80),
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:BMember','revenue','annual',date '2024-12-31',30,'USD',1,'sec-segments','0000000206-26-000001',80),
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:EMember','revenue','annual',date '2024-12-31',9,'USD',0,'sec-segments','0000000206-25-000001',null)
on conflict do nothing;
-- The cross-tab: A's two lines, which reconcile to A.
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value, currency_code,
   partition_id, source_code, accession_number, reconciled_to, parent_axis, parent_member) values
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:A1Member','revenue','annual',date '2025-12-31',35,'USD',1,'sec-segments','0000000206-26-000001',60,'srt:ProductOrServiceAxis','x:AMember'),
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:A2Member','revenue','annual',date '2025-12-31',25,'USD',1,'sec-segments','0000000206-26-000001',60,'srt:ProductOrServiceAxis','x:AMember');

-- Unplaced figures, unqualified and stored as before 2026-12-06: segment assets at the year end
-- (shown) and at a quarter end (a 10-Q's, not shown); and a 52/53-week filer with four year ends,
-- of which three are shown.
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value, currency_code,
   partition_id, source_code, accession_number) values
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:AssetsMember','total_assets','instant',date '2025-12-31',500,'USD',0,'sec-segments','0000000206-26-000001'),
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:AssetsMember','total_assets','instant',date '2025-06-30',450,'USD',0,'sec-segments','0000000206-26-000001'),
  ('00000000-0000-0000-0000-000000020603','srt:ProductOrServiceAxis','x:OtherMember','revenue','annual',date '2026-09-26',4,'USD',0,'sec-segments','0000000206-26-000003'),
  ('00000000-0000-0000-0000-000000020603','srt:ProductOrServiceAxis','x:OtherMember','revenue','annual',date '2025-09-27',3,'USD',0,'sec-segments','0000000206-26-000003'),
  ('00000000-0000-0000-0000-000000020603','srt:ProductOrServiceAxis','x:OtherMember','revenue','annual',date '2024-09-28',2,'USD',0,'sec-segments','0000000206-26-000003'),
  ('00000000-0000-0000-0000-000000020603','srt:ProductOrServiceAxis','x:OtherMember','revenue','annual',date '2023-09-30',1,'USD',0,'sec-segments','0000000206-26-000003');

refresh materialized view market.security_segment_spine;
create temp table before_latest  as select * from market.security_segment_latest  where security_id::text like '00000000-0000-0000-0000-0000000206%';
create temp table before_current as select * from market.security_segment_current where security_id::text like '00000000-0000-0000-0000-0000000206%';
create temp table before_detail  as select * from market.security_segment_detail  where security_id::text like '00000000-0000-0000-0000-0000000206%';
create temp table before_spine   as select * from market.security_segment_spine   where security_id::text like '00000000-0000-0000-0000-0000000206%';

-- THE QUALIFIED FIGURES.
insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value, currency_code,
   partition_id, source_code, accession_number, qualifiers, parent_axis, parent_member) values
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:AMember','revenue','annual',date '2025-12-31',-3,'USD',0,'sec-segments','0000000206-26-000001','srt:ConsolidationItemsAxis=srt:IntersegmentEliminationMember',null,null),
  -- The FY2025 report's statement of the major customer, line by line. The amendment below
  -- restates A's line, and takes A's key over (the key omits the accession), so B's is the one
  -- left from the older statement of the same group.
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:BMember','revenue','annual',date '2025-12-31',12,'USD',0,'sec-segments','0000000206-26-000001','srt:MajorCustomersAxis=x:CustomerOneMember',null,null),
  -- The amendment: newer, and nothing but qualified figures for FY2025.
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:AMember','revenue','annual',date '2025-12-31',20,'USD',0,'sec-segments','0000000206-26-000002','srt:MajorCustomersAxis=x:CustomerOneMember',null,null),
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:BMember','revenue','annual',date '2025-12-31',41,'USD',0,'sec-segments','0000000206-26-000002','x:BasisAxis=x:ConstantCurrencyMember',null,null),
  -- A qualified cross-tab cell.
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:A1Member','revenue','annual',date '2025-12-31',4,'USD',0,'sec-segments','0000000206-26-000001','srt:ConsolidationItemsAxis=srt:IntersegmentEliminationMember','srt:ProductOrServiceAxis','x:AMember'),
  -- Older than the newest three fiscal years (FY2023..FY2025).
  ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:AMember','revenue','annual',date '2022-12-31',7,'USD',0,'sec-segments','0000000206-25-000001','srt:MajorCustomersAxis=x:CustomerOneMember',null,null),
  -- A company whose only figure is a major customer's: no segment axis, so its first dimension is
  -- the row's axis and the rest its qualifiers, as the reader files it.
  ('00000000-0000-0000-0000-000000020602','srt:MajorCustomersAxis','x:CustomerTwoMember','revenue','annual',date '2025-12-31',11,'USD',0,'sec-segments','0000000206-26-000003','x:EntityAxis=x:SubsidiaryMember',null,null);

refresh materialized view market.security_segment_spine;

do $$
declare
  diff   int;
  floor  int;
  shown  text;
  wanted text := 'x:A1Member|srt:ConsolidationItemsAxis=srt:IntersegmentEliminationMember|4, '
                 'x:AMember|srt:ConsolidationItemsAxis=srt:IntersegmentEliminationMember|-3, '
                 'x:AMember|srt:MajorCustomersAxis=x:CustomerOneMember|20, '
                 'x:AssetsMember||500, '
                 'x:BMember|x:BasisAxis=x:ConstantCurrencyMember|41, '
                 'x:CMember||5, '
                 'x:DMember||100';
  sampled numeric;
  companies numeric;
begin
  -- 1. THE SERVED VIEWS ARE UNCHANGED, and not vacuously.
  select count(*) into floor from before_current;
  if floor <> 2 then
    raise exception 'fixture: expected the served FY2025 split of 2 lines before any qualified figure, got %', floor;
  end if;
  select count(*) into floor from before_detail;
  if floor <> 2 then
    raise exception 'fixture: expected the 2 cross-tab lines of x:AMember, got %', floor;
  end if;
  select count(*) into diff from (
    (select * from before_latest except all
     select * from market.security_segment_latest where security_id::text like '00000000-0000-0000-0000-0000000206%')
    union all
    (select * from market.security_segment_latest where security_id::text like '00000000-0000-0000-0000-0000000206%'
     except all select * from before_latest)) d;
  if diff <> 0 then
    raise exception 'security_segment_latest changed by % row(s) when qualified figures arrived: a qualified figure (or the amendment carrying only qualified figures) reached the served ranking', diff;
  end if;
  select count(*) into diff from (
    (select * from before_current except all
     select * from market.security_segment_current where security_id::text like '00000000-0000-0000-0000-0000000206%')
    union all
    (select * from market.security_segment_current where security_id::text like '00000000-0000-0000-0000-0000000206%'
     except all select * from before_current)) d;
  if diff <> 0 then
    raise exception 'security_segment_current changed by % row(s) when qualified figures arrived', diff;
  end if;
  select count(*) into diff from (
    (select * from before_detail except all
     select * from market.security_segment_detail where security_id::text like '00000000-0000-0000-0000-0000000206%')
    union all
    (select * from market.security_segment_detail where security_id::text like '00000000-0000-0000-0000-0000000206%'
     except all select * from before_detail)) d;
  if diff <> 0 then
    raise exception 'security_segment_detail changed by % row(s) when qualified figures arrived', diff;
  end if;
  select count(*) into diff from (
    (select * from before_spine except all
     select * from market.security_segment_spine where security_id::text like '00000000-0000-0000-0000-0000000206%')
    union all
    (select * from market.security_segment_spine where security_id::text like '00000000-0000-0000-0000-0000000206%'
     except all select * from before_spine)) d;
  if diff <> 0 then
    raise exception 'security_segment_spine changed by % row(s) when qualified figures arrived', diff;
  end if;

  -- 3. THE OTHER FIGURES: each from its newest filing, inside three years, never a placed one.
  select string_agg(member_code || '|' || qualifiers || '|' || value::text, ', '
                    order by member_code collate "C", qualifiers collate "C")
    into shown
    from market.security_segment_other
   where security_id = '00000000-0000-0000-0000-000000020601' and period_ending = date '2025-12-31';
  if shown is distinct from wanted then
    raise exception 'security_segment_other for FY2025 is [%], want [%]', shown, wanted;
  end if;
  select string_agg(member_code || '|' || qualifiers || '|' || value::text, ', ') into shown
    from market.security_segment_other
   where security_id = '00000000-0000-0000-0000-000000020601'
     and period_ending in (date '2024-12-31', date '2022-12-31');
  if shown is not null then
    raise exception 'security_segment_other shows [%]: a superseded unplaced figure (FY2024 E at 9) or one older than the newest three years (FY2022)', shown;
  end if;
  select string_agg(period_ending::text, ', ' order by period_ending) into shown
    from market.security_segment_other
   where security_id = '00000000-0000-0000-0000-000000020601' and period_type = 'instant';
  if shown is distinct from '2025-12-31' then
    raise exception 'security_segment_other shows instants at [%]: only one on a year end belongs in a table per fiscal year', shown;
  end if;
  select string_agg(period_ending::text, ', ' order by period_ending) into shown
    from market.security_segment_other
   where security_id = '00000000-0000-0000-0000-000000020603';
  if shown is distinct from '2024-09-28, 2025-09-27, 2026-09-26' then
    raise exception 'a 52/53-week filer shows years [%]: three fiscal years, however the year end drifts', shown;
  end if;
  select count(*) into floor from market.security_segment_other
   where security_id = '00000000-0000-0000-0000-000000020602';
  if floor <> 1 then
    raise exception 'security_segment_other: a company whose only figures are qualified shows % row(s), want 1', floor;
  end if;

  -- 4. A COMPANY WITH SEGMENTS STILL MEANS A COMPANY WITH A SPLIT.
  perform market.sample_universe();
  select value into sampled from market.universe_sample
   where metric = 'segments.companies' and sampled_at = now();
  select count(distinct security_id) into companies from market.security_segment where qualifiers = '';
  if sampled is null then
    raise exception 'sample_universe recorded no segments.companies sample';
  end if;
  if sampled <> companies then
    raise exception 'segments.companies sampled % against % companies with an unqualified figure: a company whose only figures are qualified was counted', sampled, companies;
  end if;
end $$;

-- 2. A QUALIFIED FIGURE CAN NEVER BE PLACED.
do $$
begin
  begin
    insert into market.security_segment
      (security_id, axis, member_code, metric_code, period_type, period_ending, value, currency_code,
       partition_id, source_code, accession_number, qualifiers) values
      ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:BMember','revenue','annual',date '2025-12-31',1,'USD',1,'sec-segments','0000000206-26-000001','x:QAxis=x:PlacedMember');
    raise exception 'a qualified figure was stored at partition 1';
  exception when check_violation then null;
  end;
  begin
    insert into market.security_segment
      (security_id, axis, member_code, metric_code, period_type, period_ending, value, currency_code,
       partition_id, source_code, accession_number, reconciled_to, qualifiers) values
      ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:BMember','revenue','annual',date '2025-12-31',1,'USD',0,'sec-segments','0000000206-26-000001',100,'x:QAxis=x:ReconciledMember');
    raise exception 'a qualified figure was stored with a reconciliation target';
  exception when check_violation then null;
  end;
  -- …while an unqualified figure keeps its old freedom, and two figures differing only in
  -- `qualifiers` coexist: the key includes it.
  insert into market.security_segment
    (security_id, axis, member_code, metric_code, period_type, period_ending, value, currency_code,
     partition_id, source_code, accession_number, qualifiers) values
    ('00000000-0000-0000-0000-000000020601','srt:ProductOrServiceAxis','x:BMember','revenue','annual',date '2025-12-31',2,'USD',0,'sec-segments','0000000206-26-000001','x:QAxis=x:AnotherMember');
end $$;

rollback;
