-- AN INSURER'S PREMIUMS ARE SERVED APART FROM REVENUE (migration 20261225120100).
--
-- THE FIXTURE MAKES THE CANDIDATE RULES DISAGREE. One insurer states revenue by product (two lines)
-- and premiums on the SAME axis for three others, and premiums alone by business. Served together, the
-- axis would hold five lines, three of them with no revenue. It also has last year's premiums under
-- another name, a nested cell, a quarter, and an unplaced figure, none of which is part of the split.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZI','Insuranceland','ZI',false)
  on conflict (iso2) do nothing;
insert into market.currency (code) values ('USD') on conflict do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2, sic) values
  ('00000000-0000-0000-0000-000012250001','T1225 Insurer','equity','ZI','6331'),
  ('00000000-0000-0000-0000-000012250002','T1225 Baker','equity','ZI','2050')
on conflict (security_id) do nothing;

insert into market.security_filing
  (security_id, accession_number, source_code, report_type, filing_date, is_xbrl,
   segments_parsed_at, segments_parser_version) values
  ('00000000-0000-0000-0000-000012250001','I-read','sec-submissions','10-K','2026-02-10',true,now(),24),
  ('00000000-0000-0000-0000-000012250001','I-home','edinet','10-K','2026-02-10',true,now(),24),
  ('00000000-0000-0000-0000-000012250002','B-read','sec-submissions','10-K','2026-02-10',true,now(),24)
on conflict do nothing;

-- The migration itself, over those rows.
\i stack/supabase/migrations/20261225120100_an_insurer_s_premiums_are_served_apart.sql

insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value, currency_code,
   partition_id, source_code, accession_number, reconciled_to, parent_axis, parent_member) values
  ('00000000-0000-0000-0000-000012250001','srt:ProductOrServiceAxis','x:FeesMember','revenue','annual','2025-12-31',60,'USD',1,'sec-xbrl','I-read',100,null,null),
  ('00000000-0000-0000-0000-000012250001','srt:ProductOrServiceAxis','x:ServicesMember','revenue','annual','2025-12-31',40,'USD',1,'sec-xbrl','I-read',100,null,null),
  ('00000000-0000-0000-0000-000012250001','srt:ProductOrServiceAxis','x:AutoMember','premiums','annual','2025-12-31',500,'USD',1,'sec-xbrl','I-read',800,null,null),
  ('00000000-0000-0000-0000-000012250001','srt:ProductOrServiceAxis','x:HomeMember','premiums','annual','2025-12-31',200,'USD',1,'sec-xbrl','I-read',800,null,null),
  ('00000000-0000-0000-0000-000012250001','srt:ProductOrServiceAxis','x:MarineMember','premiums','annual','2025-12-31',100,'USD',1,'sec-xbrl','I-read',800,null,null),
  ('00000000-0000-0000-0000-000012250001','us-gaap:StatementBusinessSegmentsAxis','x:InsuranceMember','premiums','annual','2025-12-31',600,'USD',1,'sec-xbrl','I-read',800,null,null),
  ('00000000-0000-0000-0000-000012250001','us-gaap:StatementBusinessSegmentsAxis','x:ReinsuranceMember','premiums','annual','2025-12-31',200,'USD',1,'sec-xbrl','I-read',800,null,null),
  ('00000000-0000-0000-0000-000012250001','us-gaap:StatementBusinessSegmentsAxis','x:OldNameMember','premiums','annual','2024-12-31',700,'USD',1,'sec-xbrl','I-read',700,null,null),
  ('00000000-0000-0000-0000-000012250001','us-gaap:StatementBusinessSegmentsAxis','x:UnplacedMember','premiums','annual','2025-12-31',9,'USD',0,'sec-xbrl','I-read',null,null,null),
  ('00000000-0000-0000-0000-000012250001','us-gaap:StatementBusinessSegmentsAxis','x:QuarterMember','premiums','quarter','2025-12-31',150,'USD',1,'sec-xbrl','I-read',150,null,null),
  ('00000000-0000-0000-0000-000012250001','srt:ProductOrServiceAxis','x:AutoMember','premiums','annual','2025-12-31',450,'USD',1,'sec-xbrl','I-read',600,'us-gaap:StatementBusinessSegmentsAxis','x:InsuranceMember')
on conflict do nothing;

do $$
declare got text;
begin
  select string_agg(axis || ' ' || member_code || '=' || coalesce(revenue::text, 'null'), ', ' order by member_code)
    into got from market.security_segment_current where security_id = '00000000-0000-0000-0000-000012250001';
  if got is distinct from 'srt:ProductOrServiceAxis x:FeesMember=60, srt:ProductOrServiceAxis x:ServicesMember=40' then
    raise exception 'the revenue split must hold its two lines alone, got %', got;
  end if;

  select string_agg(kind || ' ' || member_code || '=' || premiums || '/' || premiums_share_pct || ' of ' || reconciled_to, ', ' order by kind, member_code)
    into got from market.security_segment_premiums where security_id = '00000000-0000-0000-0000-000012250001';
  if got is distinct from 'business x:InsuranceMember=600/75.00 of 800, business x:ReinsuranceMember=200/25.00 of 800, '
       'product x:AutoMember=500/62.50 of 800, product x:HomeMember=200/25.00 of 800, product x:MarineMember=100/12.50 of 800' then
    raise exception 'the premiums must be this year''s flat split on each axis, got %', got;
  end if;

  if exists (select 1 from market.security_segment_detail where security_id = '00000000-0000-0000-0000-000012250001') then
    raise exception 'a nested premium is served as a line''s own breakdown, with no revenue in it';
  end if;

  if not has_table_privilege('anon', 'market.security_segment_premiums', 'select') then
    raise exception 'the app cannot read security_segment_premiums';
  end if;

  select string_agg(accession_number, ',' order by accession_number) into got
    from market.security_filing where accession_number in ('I-read','I-home','B-read')
     and segments_parser_version is null;
  if got is distinct from 'I-read' then
    raise exception 'only an insurer''s SEC filings are read again, got %', coalesce(got, 'none');
  end if;

  select string_agg(distinct sic_from || '-' || sic_to, ',') into got
    from market.segment_total_concept where metric_code = 'premiums';
  if got is distinct from '6300-6411' then
    raise exception 'premiums must be read for insurers alone, got %', coalesce(got, 'no scope');
  end if;
  raise notice 'ok  an insurer''s premiums are served apart from revenue';
end $$;

rollback;

\echo 'ok: premiums are a split of their own'
