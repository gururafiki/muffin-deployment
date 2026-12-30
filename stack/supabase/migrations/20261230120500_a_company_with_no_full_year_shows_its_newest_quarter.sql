-- A COMPANY WITH NO FULL YEAR OF BUSINESS LINES SHOWS ITS NEWEST QUARTER.
--
-- `security_segment_current` serves the newest YEAR, so a company that listed this year shows none
-- until its first annual report, although its quarterly ones are read and add up. Measured
-- 2026-12-30: 75 companies hold a placed quarter of revenue and no placed year, 60 of them for 2026.
-- SpaceX, worth $2.1 T, is one; Honeywell Aerospace, Quantinuum and Janus Living are others. The
-- prospectus is no way round it: in a first listing it carries no tagged figures.
--
-- A VIEW OF ITS OWN, as the insurers' premiums have. Everything that reads the year (the income
-- chart, the classification, the coverage counts) compares it with a year's revenue, and a quarter
-- there would read as a company that discloses a quarter of itself.
--
--   * Only a company with nothing in the yearly view has a row here, so the two are never beside
--     each other, and a quarter leaves by itself once the first year is read.
--   * One quarter and one regulator per company: the newest, then the regulator's rank.
--   * A split has at least two lines. One line that is the whole company says nothing.
create or replace view market.security_segment_quarter as
with stated as (
  select g.security_id, g.source_code, g.axis, g.member_code, g.metric_code, g.value,
         g.currency_code, g.period_ending, g.accession_number, g.reconciled_to,
         dense_rank() over (
           partition by g.security_id
           order by g.period_ending desc, ds.priority desc nulls last, g.source_code
         ) as nth
    from market.security_segment_latest g
    left join market.data_source ds on ds.code = g.source_code
   where g.partition_id = 1 and g.parent_member is null and g.period_type = 'quarter'
     and g.metric_code in ('revenue', 'operating_income')
     and not exists (
       select 1 from market.security_segment y
        where y.security_id = g.security_id and y.partition_id = 1 and y.parent_member is null
          and y.period_type = 'annual' and y.metric_code <> 'premiums'
     )
), pivoted as (
  select s.security_id, s.source_code, s.axis, s.member_code, s.period_ending,
         max(s.currency_code) as currency_code,
         max(s.accession_number) as accession_number,
         max(s.reconciled_to) filter (where s.metric_code = 'revenue') as reconciled_to,
         max(s.value) filter (where s.metric_code = 'revenue') as revenue,
         max(s.value) filter (where s.metric_code = 'operating_income') as operating_income
    from stated s
   where s.nth = 1
   group by s.security_id, s.source_code, s.axis, s.member_code, s.period_ending
), split as (
  select v.*, count(v.revenue) over (partition by v.security_id, v.axis) as lines
    from pivoted v
)
select p.security_id,
       p.axis,
       coalesce(sm.kind, a.kind) as kind,
       p.member_code,
       c.name as concept_name,
       sm.label as member_label,
       p.revenue,
       p.operating_income,
       case when p.revenue <> 0
            then round(100 * p.operating_income / p.revenue, 2) end as operating_margin_pct,
       p.reconciled_to,
       p.currency_code,
       p.period_ending,
       p.accession_number,
       p.source_code
  from split p
 cross join lateral (
         select ax.kind from market.segment_axis ax
          where ax.axis = p.axis order by ax.priority desc, ax.taxonomy limit 1) a
  left join market.segment_member sm on sm.member_code = p.member_code
  left join lateral (
         select al_1.concept_code from market.segment_alias al_1
          where al_1.member_code = p.member_code
            and (al_1.security_id = p.security_id or al_1.security_id is null)
          order by (al_1.security_id is not null) desc limit 1) al on true
  left join market.segment_concept c on c.code = al.concept_code
 where p.revenue is not null and p.lines > 1;

comment on view market.security_segment_quarter is
  'The newest quarter''s business lines of a company that has no full year of them.';
grant select on market.security_segment_quarter to anon, authenticated, service_role;
