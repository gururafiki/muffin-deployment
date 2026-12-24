-- Taiwan's regulator is enabled, and 16 of its reports are read again (Phase 6c step 9).
--
-- THE LANE IS LIVE: every filer's consolidated reports of FY2020 to FY2025 and the older ones held
-- (5,996 filings of 490 companies) read at parser version 3 on 2026-12-21 and 22. Over the 4,346
-- reports held, 4,785 splits of 432 companies are placed and none exceeds the total it adds up to;
-- of the years two reports both state, 557 agree and none is far apart. Coverage counts a source only
-- once it is enabled (`security_disclosure`), so Taiwan moves from `none` to `resolvable` or `held`.
--
-- AND A UNIT PER SHARE SCALED THE TABLES AFTER IT (muffin-ingest#292): `每股盈餘（單位：元）` made the
-- segment note after it full amounts where it is in thousands. Eight reports were stored 1,000 times
-- too small, which still added up, and eight more read no table. Read over all 4,346, the new
-- reader differs in these 16 and no other, so they are named rather than the version raised: a bump
-- would read every report again, and ask for the ones not held. APPLIED AFTER THE ROLL.

update market.disclosure_source
   set enabled = true,
       note = 'Enabled 2026-12-24. Read through the annual report, not the XBRL: the XBRL report '
              'carries no segment note, while the Chinese consolidated report (AI1) on '
              'doc.twse.com.tw prints the IFRS 8 note as text, read from its positions against each '
              'table''s own total. Reports before FY2020 are mostly scans with no text, kept whole '
              'for a reader of images.'
 where code = 'mops';

do $$
declare n int;
begin
  if exists (select 1 from market.one_shot where key = 'mops-requeue-units-2026-12-24') then
    raise notice 'mops-requeue-units: already applied';
    return;
  end if;

  update market.security_filing f
     set segments_parser_version = 0
   where f.source_code = 'mops'
     and coalesce(f.segments_parser_version, 0) <> 0
     and f.accession_number in (
           '201804_8044_AI1.pdf', '202104_8044_AI1.pdf', '202204_8044_AI1.pdf',
           '202004_6669_AI1.pdf', '202104_6669_AI1.pdf', '202204_6669_AI1.pdf', '202304_6669_AI1.pdf',
           '202204_1909_AI1.pdf', '202304_3015_AI1.pdf', '202304_1210_AI1.pdf',
           '202004_2520_AI1.pdf', '202504_2520_AI1.pdf', '202004_4966_AI1.pdf',
           '202104_6206_AI1.pdf', '202204_6206_AI1.pdf', '202504_6206_AI1.pdf');
  get diagnostics n = row_count;

  insert into market.one_shot (key, reason) values (
    'mops-requeue-units-2026-12-24',
    format('re-queued %s Taiwanese reports whose segment note took a unit per share', n));
  raise notice 'mops-requeue-units: re-queued % rows', n;
end $$;
