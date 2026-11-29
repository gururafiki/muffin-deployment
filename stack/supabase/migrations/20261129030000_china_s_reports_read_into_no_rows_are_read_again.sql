-- CHINA'S REPORTS READ INTO NO ROWS ARE READ AGAIN (one-shot, decided by the user 2026-11-29:
-- "re-read all and figure out why rows are missing, make sure we parse everything correctly").
--
-- MEASURED 2026-11-29 on production: 41,215 CNINFO full PDF reports are read at parser 20, and
-- 13,288 of them own no segment row. Most were read by the history walk (passes 7-11) before the
-- older-form fixes of muffin-ingest#203 and later, and nothing re-queued them: the re-queue of
-- 2026-11-26 deliberately left them out because the PDFs had been pruned and re-fetching them was
-- the user's call.
--
-- A sample of 240 of them (stratified by filing year), read with the reader production runs
-- today, in the umbrella's docs/deferred/2026-11-29-why-china-s-reports-read-into-no-rows.md:
--   78 now read into placed splits (67 of the 120 filed since 2016);
--   89 state a split under a heading the reader does not know yet (mostly FY2007-2014);
--   29 carry no split keyword in their first 90 pages (20 of them before 2007);
--   the rest: a table page with no rows (13), no period on the cover (9: traditional-character
--   H-share editions, a cover drawn as an image, and two supplements filed as annual reports),
--   summaries filed as full reports (4), segment-note keywords only (4).
-- So this re-read recovers about a third now, and leaves every PDF held in raw (retention is
-- stopped, Phase 6c step 4). The reader fixes for the rest are then gated over all of them and
-- re-read with no new fetch.
--
-- COST: most of these PDFs were pruned before retention stopped, so the drain fetches them again,
-- ~20-28 GB by the sizes raw holds per year (0.3 MB a report before 2007, 5.5 MB since 2021),
-- against 61 GB free on /mnt/data on 2026-11-29.
--
-- THE RULE is 2026-11-16's (migration 20261116150000), applied again under its own key: a full
-- PDF report read at a version other than 0, with no segment row for that security and
-- accession, goes to parser version 0 ("behind the parser"). `segments_parsed_at` stays, so
-- `every_cninfo_report_was_read` reports a re-read in progress. The `.html` web editions and
-- `.js` data files filed under the same type (17,462 rows, never read) are not PDFs and stay out.

do $$
declare n int;
begin
  if exists (select 1 from market.one_shot where key = 'cninfo-requeue-no-rows-2026-11-29') then
    raise notice 'cninfo-requeue-no-rows: already applied';
    return;
  end if;

  update market.security_filing f
     set segments_parser_version = 0
   where f.source_code = 'cninfo'
     and f.report_type = '年度报告'
     and lower(f.accession_number) like '%.pdf'
     and coalesce(f.segments_parser_version, 0) <> 0  -- read, and not already behind the parser
     and not exists (
           select 1 from market.security_segment g
            where g.security_id = f.security_id and g.accession_number = f.accession_number);
  get diagnostics n = row_count;

  insert into market.one_shot (key, reason) values (
    'cninfo-requeue-no-rows-2026-11-29',
    format('re-queued %s CNINFO full reports read into no rows, to be read again and classified', n));
  raise notice 'cninfo-requeue-no-rows: re-queued % rows', n;
end $$;
