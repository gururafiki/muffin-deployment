-- Eighteen SEC filings whose lines add up to the segments' own total are read again (one-shot), with
-- the parser that accepts it (muffin-ingest#315).
--
-- Nu Holdings splits 12,084 m of FY2025 by country and states that as the total of all its reportable
-- segments; its revenue, 15,775 m, also counts what no segment is given. The parser held the countries
-- against the revenue alone, so the page showed no split. JBS, Birkenstock and Weyco have the same shape.
--
-- THE FILINGS ARE LISTED: all 1,178 held filings of the 32 companies whose stored figures have this
-- shape were read by both versions on 2026-12-27, and these are the ones that differ. Each gains a
-- split and loses nothing. Their documents are held, so SEC is not asked.
--
-- ORDER: after muffin-ingest#315 is rolled. Guarded by
-- tests/the-segments-own-total-s-filings-are-read-again.sql.

do $$
declare
  requeued bigint;
begin
  if exists (select 1 from market.one_shot where key = 'segments-own-total-2026-12-27') then
    raise notice 'segments-own-total: already applied';
    return;
  end if;

  update market.security_filing f
     set segments_parser_version = 0
   where coalesce(f.segments_parser_version, 0) <> 0
     and f.report_type in (select form_code from market.filing_form
                            where source_code = 'sec' and carries_segments)
     and f.accession_number = any (array[
    '0000950170-24-022619', '0000950170-25-023706', '0001104659-25-108344', '0001104659-26-057266',
    '0001104659-26-092615', '0001104659-26-123746', '0001193125-26-047520', '0001193125-26-220438',
    '0001193125-26-347699', '0001292814-22-001705', '0001292814-23-001671', '0001292814-24-001464',
    '0001292814-25-001517', '0001292814-26-002166', '0001558370-25-007097', '0001558370-25-010741',
    '0001791942-26-000004', '0001791942-26-000011'
    ]);
  get diagnostics requeued = row_count;

  insert into market.one_shot (key, reason)
  values ('segments-own-total-2026-12-27',
          format('re-queued %s filings whose lines add up to the segments'' own total', requeued));
end $$;
