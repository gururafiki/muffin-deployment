-- A COMPANY WITH NO FULL YEAR OF BUSINESS LINES SHOWS ITS NEWEST QUARTER (migration 20261230120500).
--
-- THE FIXTURE MAKES THE CANDIDATE RULES DISAGREE.
--   * New Co has two quarters under different names, so mixing them shows four lines; a nested cell,
--     an unplaced figure and a second list, none of which is part of the split; and a region list of
--     one line, which says nothing.
--   * Old Co has the same newest quarter and a year beside it: nothing may be served for it.
--   * Two regulators state Twin Co's quarter: the higher-ranked one alone is served.
--   * Insurer has a year of PREMIUMS and none of revenue, so its quarter of revenue is still served.

\set ON_ERROR_STOP on

begin;

insert into market.security_type (code, name) values ('equity','Equity') on conflict do nothing;
insert into market.countries (iso2, name, flag, drillable) values ('ZQ','Quarterland','ZQ',false)
  on conflict (iso2) do nothing;
insert into market.currency (code) values ('USD') on conflict do nothing;
insert into market.security (security_id, name, security_type_code, country_iso2) values
  ('00000000-0000-0000-0000-000012300001','T1230 New Co','equity','ZQ'),
  ('00000000-0000-0000-0000-000012300002','T1230 Old Co','equity','ZQ'),
  ('00000000-0000-0000-0000-000012300003','T1230 Twin Co','equity','ZQ'),
  ('00000000-0000-0000-0000-000012300004','T1230 Insurer','equity','ZQ')
on conflict (security_id) do nothing;

insert into market.data_source (code, name, priority) values
  ('t1230-b','High',900), ('t1230-a','Low',1) on conflict (code) do nothing;

insert into market.security_segment
  (security_id, axis, member_code, metric_code, period_type, period_ending, value, currency_code,
   partition_id, source_code, reconciled_to, parent_axis, parent_member) values
  ('00000000-0000-0000-0000-000012300001','us-gaap:StatementBusinessSegmentsAxis','x:RocketsMember','revenue','quarter','2026-09-30',60,'USD',1,'t1230-b',100,null,null),
  ('00000000-0000-0000-0000-000012300001','us-gaap:StatementBusinessSegmentsAxis','x:RocketsMember','operating_income','quarter','2026-09-30',15,'USD',1,'t1230-b',null,null,null),
  ('00000000-0000-0000-0000-000012300001','us-gaap:StatementBusinessSegmentsAxis','x:InternetMember','revenue','quarter','2026-09-30',40,'USD',1,'t1230-b',100,null,null),
  ('00000000-0000-0000-0000-000012300001','us-gaap:StatementBusinessSegmentsAxis','x:LaunchMember','revenue','quarter','2026-06-30',50,'USD',1,'t1230-b',90,null,null),
  ('00000000-0000-0000-0000-000012300001','us-gaap:StatementBusinessSegmentsAxis','x:SatelliteMember','revenue','quarter','2026-06-30',40,'USD',1,'t1230-b',90,null,null),
  ('00000000-0000-0000-0000-000012300001','us-gaap:StatementBusinessSegmentsAxis','x:UnplacedMember','revenue','quarter','2026-09-30',7,'USD',0,'t1230-b',null,null,null),
  ('00000000-0000-0000-0000-000012300001','us-gaap:StatementBusinessSegmentsAxis','x:OtherListMember','revenue','quarter','2026-09-30',100,'USD',2,'t1230-b',100,null,null),
  ('00000000-0000-0000-0000-000012300001','us-gaap:StatementBusinessSegmentsAxis','x:NestedMember','revenue','quarter','2026-09-30',11,'USD',1,'t1230-b',60,'srt:ProductOrServiceAxis','x:HeavyMember'),
  ('00000000-0000-0000-0000-000012300001','srt:StatementGeographicalAxis','x:EverywhereMember','revenue','quarter','2026-09-30',100,'USD',1,'t1230-b',100,null,null),
  ('00000000-0000-0000-0000-000012300002','us-gaap:StatementBusinessSegmentsAxis','x:RocketsMember','revenue','quarter','2026-09-30',60,'USD',1,'t1230-b',100,null,null),
  ('00000000-0000-0000-0000-000012300002','us-gaap:StatementBusinessSegmentsAxis','x:InternetMember','revenue','quarter','2026-09-30',40,'USD',1,'t1230-b',100,null,null),
  ('00000000-0000-0000-0000-000012300002','us-gaap:StatementBusinessSegmentsAxis','x:RocketsMember','revenue','annual','2025-12-31',200,'USD',1,'t1230-b',300,null,null),
  ('00000000-0000-0000-0000-000012300002','us-gaap:StatementBusinessSegmentsAxis','x:InternetMember','revenue','annual','2025-12-31',100,'USD',1,'t1230-b',300,null,null),
  ('00000000-0000-0000-0000-000012300003','us-gaap:StatementBusinessSegmentsAxis','x:HighAMember','revenue','quarter','2026-09-30',70,'USD',1,'t1230-b',100,null,null),
  ('00000000-0000-0000-0000-000012300003','us-gaap:StatementBusinessSegmentsAxis','x:HighBMember','revenue','quarter','2026-09-30',30,'USD',1,'t1230-b',100,null,null),
  ('00000000-0000-0000-0000-000012300003','srt:ProductOrServiceAxis','x:LowAMember','revenue','quarter','2026-09-30',55,'USD',1,'t1230-a',100,null,null),
  ('00000000-0000-0000-0000-000012300003','srt:ProductOrServiceAxis','x:LowBMember','revenue','quarter','2026-09-30',45,'USD',1,'t1230-a',100,null,null),
  ('00000000-0000-0000-0000-000012300004','us-gaap:StatementBusinessSegmentsAxis','x:AutoMember','premiums','annual','2025-12-31',500,'USD',1,'t1230-b',800,null,null),
  ('00000000-0000-0000-0000-000012300004','us-gaap:StatementBusinessSegmentsAxis','x:HomeMember','premiums','annual','2025-12-31',300,'USD',1,'t1230-b',800,null,null),
  ('00000000-0000-0000-0000-000012300004','us-gaap:StatementBusinessSegmentsAxis','x:FeesMember','revenue','quarter','2026-09-30',6,'USD',1,'t1230-b',10,null,null),
  ('00000000-0000-0000-0000-000012300004','us-gaap:StatementBusinessSegmentsAxis','x:RentMember','revenue','quarter','2026-09-30',4,'USD',1,'t1230-b',10,null,null)
on conflict do nothing;

do $$
declare
  got text;
  wanted constant text[] := array[
    'business x:InternetMember=40/- of 100 to 2026-09-30, business x:RocketsMember=60/25.00 of 100 to 2026-09-30',
    null,
    'business x:HighAMember=70/- of 100 to 2026-09-30, business x:HighBMember=30/- of 100 to 2026-09-30',
    'business x:FeesMember=6/- of 10 to 2026-09-30, business x:RentMember=4/- of 10 to 2026-09-30'];
begin
  for i in 1..4 loop
    select string_agg(kind || ' ' || member_code || '=' || revenue || '/'
             || coalesce(operating_margin_pct::text, '-') || ' of ' || coalesce(reconciled_to::text, 'nothing') || ' to ' || period_ending,
             ', ' order by kind, member_code)
      into got from market.security_segment_quarter
     where security_id = ('00000000-0000-0000-0000-00001230000' || i)::uuid;
    if got is distinct from wanted[i] then
      raise exception 'company %: wanted %, got %', i, coalesce(wanted[i], 'nothing'), coalesce(got, 'nothing');
    end if;
  end loop;

  if exists (select 1 from market.security_segment_quarter q
              join market.security_segment_current c using (security_id)) then
    raise exception 'a company is served by the year and by the quarter at once';
  end if;

  if not has_table_privilege('anon', 'market.security_segment_quarter', 'select') then
    raise exception 'the app cannot read security_segment_quarter';
  end if;
end $$;

rollback;
