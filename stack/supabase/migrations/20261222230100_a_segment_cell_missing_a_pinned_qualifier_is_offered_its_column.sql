-- A SEGMENT CELL MISSING A PINNED QUALIFIER IS OFFERED THE COLUMN THAT CARRIES IT, AND THE SEC
-- FILINGS THAT CHANGES ARE READ AGAIN (Phase 6c's reader gaps; muffin-ingest#279, rolled before
-- this deploys).
--
-- WHY. Woori tags its FY2025 segment cells without `SegmentConsolidationItemsAxis` and its segment
-- total on it, at `OperatingSegmentsMember`: seven segments summing to that 12.67 T won column were
-- offered only the consolidated 10.96 T and placed nothing. The reader now offers that column LAST,
-- so a split that reconciled before keeps its target.
--
-- GATED over every held instance naming a pinned axis (SEC 40,770, DART 22,186, NSE none): 22
-- documents differ and no placed row is lost. DART's are read again by parser 23 (the migration
-- before this one). SEC's parser version cannot rise, since most of its history is not in raw, so
-- its 11 filings are re-queued by accession, with every SEC filing read since the gate began
-- (2026-12-23 01:20 UTC): those were read by the code before the change and are not in the gate.
do $$
declare
  n int;
begin
  if exists (select 1 from market.one_shot where key = 'pinned-column-2026-12-23') then
    raise notice 'pinned-column: already applied';
    return;
  end if;

  update market.security_filing f
     set segments_parser_version = 0
   where coalesce(f.segments_parser_version, 0) <> 0
     and f.report_type in (select form_code from market.filing_form where source_code = 'sec')
     and (f.segments_parsed_at >= timestamptz '2026-12-23 01:20:00+00'
          or f.accession_number = any (array[
    '0000891478-20-000017', '0001558370-19-002417', '0001558370-22-010932', '0001193125-18-107544',
    '0001161611-19-000052', '0001104659-22-029675', '0001047469-19-000562', '0001104659-26-016748',
    '0001001085-23-000007', '0001144204-18-021258', '0001193125-20-157452'
          ]));
  get diagnostics n = row_count;

  insert into market.one_shot (key, reason)
  values ('pinned-column-2026-12-23',
          format('re-queued %s SEC filings: the pinned-column gate''s 11 and every filing read since its base', n));
end $$;
