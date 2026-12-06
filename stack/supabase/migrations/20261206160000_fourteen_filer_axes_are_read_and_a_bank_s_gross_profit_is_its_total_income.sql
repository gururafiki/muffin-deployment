-- FOURTEEN FILER-DEFINED AXES ARE READ, AND A BANK'S SEGMENT GROSS PROFIT IS ITS TOTAL INCOME.
-- Step 2 of the umbrella's docs/specs/2026-12-06-every-segment-figure-is-kept.md, decided by the user
-- 2026-12-06 (docs/deferred/2026-12-06-filer-defined-segment-axes.md): curate the family axis by
-- axis, adopt all 14 measured rows, on the reported basis where a filer tags several.
--
-- WHY THESE SHIP AFTER THE LIBRARY. The segment library reads `segment_axis` whole and, before
-- muffin-ingest#237, read `segment_total_concept` without the industry scope, so the GrossProfit row
-- would have been applied to every SEC filer as a total-income total. #237 reads the scope and is
-- rolled first.
--
-- MEASURED in the gate over every instance raw holds (44,837 SEC, 11,430 DART, 10 NSE; 2026-12-06),
-- with these rows against without them: 91 documents move, all of them the 14 filers', placing
-- 3,310 more rows and losing none. Wipro's two operating-income lines keep their values and now
-- reconcile to the reported-basis total (123,956 m against 123,053 m). Of the banks stating segment
-- GrossProfit, only Santander gains a split. The spec's As built has the per-filer figures.

-- A QUALIFIER PINNED TO ONE MEMBER reads the basis the filer reports and leaves the rest of the axis
-- to be KEPT as qualified figures (muffin-ingest#237): SAP's constant-currency figures, BAT's
-- adjusted ones and Hexcel's sales by the place a product is made are all stored, beside the split.
insert into market.segment_axis (taxonomy, axis, kind, priority, required_member) values
  ('ifrs-full', 'san:SegmentItemsAxis',                       'qualifier', 0, 'san:UnderlyingProfitItemsMember'),
  ('ifrs-full', 'sap:IfrsScenarioAxis',                       'qualifier', 0, 'sap:ActualCurrencyMember'),
  ('ifrs-full', 'pso:ContinuingAndDiscontinuedOperationAxis', 'qualifier', 0, 'pso:ContinuingOperationMember'),
  ('ifrs-full', 'bak:SegmentConsolidationItemAxis',           'qualifier', 0, 'bak:ReportingSegmentsMember'),
  ('ifrs-full', 'bti:OperatingSegmentBreakdownAxis',          'qualifier', 0, 'bti:ReportedMember'),
  ('ifrs-full', 'wit:SegmentConsolidationAxis',               'qualifier', 0, 'ifrs-full:OperatingSegmentsMember'),
  ('us-gaap',   'hxl:NetSalesAxis',                           'qualifier', 0, 'hxl:SalesByPlaceProductDeliveredMember'),
  -- A SEGMENTING AXIS, at a priority below the standard axes, so a cell tagged with both nests
  -- under the standard segment (finer axis first) as the trials measured it.
  ('us-gaap',   'bdx:OrganizationalUnitAxis',                 'business',  50, null),
  ('us-gaap',   'tel:IndustryEndMarketAxis',                  'product',   50, null),
  ('us-gaap',   'hii:MajorProgramsAxis',                      'product',   50, null),
  -- Never pinned: pinning one metal reads gold alone as the company.
  ('ifrs-full', 'wpm:MineralStreamInterestsAxis',             'product',   50, null),
  ('us-gaap',   'efr:RevenueTypeAxis',                        'product',   50, null),
  ('ifrs-full', 'or:CategoriesOfRoyaltyStreamsAndInterestsAxis', 'product', 50, null),
  ('us-gaap',   'bgne:ProductNameAxis',                       'product',   50, null)
on conflict (taxonomy, axis) do update
   set kind = excluded.kind, priority = excluded.priority, required_member = excluded.required_member;

-- A BANK'S BUSINESS LINES ARE ITS TOTAL INCOME (the user's decision, 2026-11-27). Santander tags them
-- as segment `GrossProfit`, which for any other company is gross profit, not a total of the company:
-- scoped to SEC's commercial-bank industries, and a fallback, so a bank that places a revenue split
-- keeps it. Measured 2026-12-06: no other SEC bank gains a split from it.
insert into market.segment_total_concept
  (regulator, metric_code, concept, priority, fallback, sic_from, sic_to, note) values
  ('sec', 'total_income', 'GrossProfit', 61, true, 6000, 6099,
   'A bank''s segment GrossProfit is its total income (Santander). Banks only: for any other company '
   'it is gross profit, not a total of the company.')
on conflict (regulator, metric_code, concept) do update
   set priority = excluded.priority, fallback = excluded.fallback,
       sic_from = excluded.sic_from, sic_to = excluded.sic_to, note = excluded.note;

-- "MORE FROM THE FILING" IS PER FISCAL YEAR, as decided, so the view carries annual figures and the
-- instants dated on one of the company's own year ends. Rendered against production 2026-12-06,
-- Chevron's 10-Q segment assets at every quarter end made one fiscal year four blocks. Quarterly
-- figures stay stored; no page shows quarterly splits. And THREE YEARS IS 35 MONTHS: a 52/53-week
-- year end drifts, and `> newest - 3 years` showed Apple FY2023 (2023-09-30) beside FY2026
-- (2026-09-26) as a fourth year.
create or replace view market.security_segment_other as
with newest as (
  select security_id, max(period_ending) as period_ending
    from market.security_segment
   where period_type = 'annual'
   group by security_id
), ranked as (
  select g.security_id, g.source_code, g.axis, g.member_code, g.parent_axis, g.parent_member,
         g.qualifiers, g.metric_code, g.period_type, g.period_ending, g.period_start, g.value,
         g.currency_code, g.partition_id, g.accession_number, f.filing_date,
         dense_rank() over (
           partition by g.security_id, g.axis, g.qualifiers, g.metric_code, g.period_type,
                        g.period_ending
           order by f.filing_date desc nulls last, g.accession_number desc) as filing_rank
    from market.security_segment g
    join newest n on n.security_id = g.security_id
    left join market.security_filing f
      on f.security_id = g.security_id and f.accession_number = g.accession_number
   where (g.period_type = 'annual'
          or (g.period_type = 'instant' and exists (
                select 1 from market.security_segment y
                 where y.security_id = g.security_id and y.period_type = 'annual'
                   and y.period_ending = g.period_ending)))
     and g.period_ending > n.period_ending - interval '35 months'
)
select r.security_id,
       r.source_code,
       r.axis,
       coalesce(sm.kind, a.kind) as kind,
       r.member_code,
       sm.label as member_label,
       sm.country_iso2,
       r.parent_axis,
       r.parent_member,
       r.qualifiers,
       r.metric_code,
       r.period_type,
       r.period_ending,
       r.period_start,
       r.value,
       r.currency_code,
       r.partition_id,
       r.accession_number,
       r.filing_date
  from ranked r
  left join lateral (
    select ax.kind from market.segment_axis ax
     where ax.axis = r.axis
     order by ax.priority desc, ax.taxonomy
     limit 1) a on true
  left join market.segment_member sm on sm.member_code = r.member_code
 where r.filing_rank = 1
   and (r.qualifiers <> '' or r.partition_id <> 1);

-- EVERY SEC FILING IS READ AGAIN, so it gains the figures muffin-ingest#237 keeps and the splits the
-- rows above place. Decided (the user, 2026-12-06): what raw holds is re-read at once, with no
-- request (a backfill whose stage 1 has a zero byte budget), and the rest of SEC's history is
-- fetched again as a paced, low-priority backfill. Above `MAX_DUE_PER_TICK` the instance sensor asks
-- only the filers with a filing from the last 14 days, so the daily filings are never held up.
update market.segment_parser set version = 21 where regulator = 'sec' and version < 21;
