-- Europe's regulator is enabled (Phase 6c step 7).
--
-- The lane is live: a tiny subset read on 2026-11-28 (L'Oréal, Inditex, Schneider), then the whole
-- grid drained (858 lists, 3,664 annual reports, no refusal at 8 s a request) and read at parser
-- version 3. Read over every report held, 1,249 of 2,983 reports since FY2022 place a split that
-- adds up to the report's tagged revenue; Shell's and TotalEnergies' segments and regions equal
-- their SEC 20-F splits to the million. Coverage counts a source only once it is enabled
-- (`security_disclosure`), so the ten covered countries move from `none` to `resolvable` or `held`.

update market.disclosure_source
   set enabled = true,
       note = 'Enabled 2026-11-28. Read through the segment note: ESEF tags the primary statements '
              'only and block-tags the IFRS 8 note, whose HTML tables (or, in about one report in '
              'eleven, positioned spans rebuilt as tables) filings.xbrl.org serves inside each '
              'report''s xBRL-JSON, read against the report''s own tagged revenue. Germany and '
              'Switzerland are not indexed.'
 where code = 'esef';
