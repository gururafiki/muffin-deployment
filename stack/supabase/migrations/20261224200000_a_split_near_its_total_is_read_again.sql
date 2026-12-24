-- Filings whose stored revenue split comes near its total and does not reach it are read again
-- (one-shot), with the parser that prefers a split that adds up exactly (muffin-ingest#297).
--
-- HALF A PERCENT OF A LARGE TOTAL IS A WHOLE LINE OF IT. The parser took the largest set of lines
-- within half a percent of the filing's total, and among equal sets the first. Tesla's 2025 revenue
-- was served without `Services and other` (12,530 m), a second count of its energy sales in its
-- place, 0.25% off; HP's regions held the US in place of EMEA.
--
-- MEASURED 2026-12-24 over 3,598 SEC filings, 1,955 of them with such a split: 3,261 revenue splits
-- add up exactly that did not, over about 500 companies, and no filing loses its split.
--
-- THE FILINGS ARE CHOSEN HERE, NOT LISTED: every SEC, DART and NSE filing with a revenue (or, for a
-- bank, total income) split more than 1 off its total and within half a percent of it. That was
-- 10,984, 767 and 5 on 2026-12-24, in 8 seconds. Some of them are only rounded and will be read the
-- same; the writer changes no row that is equal. A split further off is another matter (a filer
-- disclosing part of itself) and is left alone. The note readers' tables are rounded as printed, so
-- their 44 filings are named: a replay of the new rule over every stored split changed only those.
--
-- ORDER: after muffin-ingest#297 is rolled. Code before it re-reads these filings the old way and
-- marks them current, and the one-shot does not run twice.

do $$
declare
  requeued bigint;
begin
  if exists (select 1 from market.one_shot where key = 'segment-exact-splits-2026-12-24') then
    raise notice 'segment-exact-splits: already applied';
    return;
  end if;

  with near as (
    select distinct security_id, accession_number
      from (
        select security_id, accession_number
          from market.security_segment
         where partition_id = 1
           and metric_code in ('revenue', 'total_income')
           and source_code in ('sec-segments', 'dart', 'nse')
         group by security_id, accession_number, source_code, axis, parent_key, metric_code,
                  period_type, period_ending
        having abs(sum(value) - max(reconciled_to)) > 1
           and abs(sum(value) - max(reconciled_to)) <= 0.005 * abs(max(reconciled_to))
      ) split
  )
  update market.security_filing f
     set segments_parser_version = 0
   where coalesce(f.segments_parser_version, 0) <> 0
     and (f.accession_number in (select accession_number from near)
          or f.accession_number = any (array[
    '213800EJP14A79ZG1X44-2025-03-29-ESEF-GB-0',
    '213800EJP14A79ZG1X44-2026-03-28-ESEF-GB-0',
    '549300NBN0URT3RA3Y54-2025-12-31-ESEF-NO-0',
    '549300WJFW6ILNI4TA80-2024-12-31-ESEF-SE-0',
    '969500TPU5T3HA5D1F11-2025-12-31-ESEF-FR-0',
    'S100CNGE',
    'S100G1U6',
    'S100G299',
    'S100GCYR',
    'S100LNJV',
    'S100MI5C',
    'S100OFZ2',
    'S100QHRO',
    'S100QZT0',
    'S100R248',
    'S100TM28',
    'S100TRUU',
    'S100VGBM',
    'S100VIFG',
    'https://static.cninfo.com.cn/finalpage/2005-01-28/14978976.PDF',
    'https://static.cninfo.com.cn/finalpage/2005-04-15/15227824.PDF',
    'https://static.cninfo.com.cn/finalpage/2006-04-12/16882983.PDF',
    'https://static.cninfo.com.cn/finalpage/2006-04-12/16883027.PDF',
    'https://static.cninfo.com.cn/finalpage/2006-04-20/16934789.PDF',
    'https://static.cninfo.com.cn/finalpage/2008-03-22/38189402.PDF',
    'https://static.cninfo.com.cn/finalpage/2008-03-29/38389474.PDF',
    'https://static.cninfo.com.cn/finalpage/2009-02-21/49433647.PDF',
    'https://static.cninfo.com.cn/finalpage/2011-04-01/59215276.PDF',
    'https://static.cninfo.com.cn/finalpage/2012-03-24/60718099.PDF',
    'https://static.cninfo.com.cn/finalpage/2012-03-24/60719280.PDF',
    'https://static.cninfo.com.cn/finalpage/2012-03-30/60761325.PDF',
    'https://static.cninfo.com.cn/finalpage/2012-04-19/60855264.PDF',
    'https://static.cninfo.com.cn/finalpage/2014-03-26/63725220.PDF',
    'https://static.cninfo.com.cn/finalpage/2014-04-16/63848089.PDF',
    'https://static.cninfo.com.cn/finalpage/2015-03-31/1200764277.PDF',
    'https://static.cninfo.com.cn/finalpage/2018-02-28/1204434764.PDF',
    'https://static.cninfo.com.cn/finalpage/2018-03-29/1204535545.PDF',
    'https://static.cninfo.com.cn/finalpage/2019-03-29/1205957067.PDF',
    'https://static.cninfo.com.cn/finalpage/2020-03-31/1207432697.PDF',
    'https://static.cninfo.com.cn/finalpage/2020-04-01/1207441457.PDF',
    'https://static.cninfo.com.cn/finalpage/2020-04-28/1207641522.PDF',
    'https://static.cninfo.com.cn/finalpage/2020-04-30/1207680563.PDF',
    'https://static.cninfo.com.cn/finalpage/2021-03-31/1209485861.PDF',
    'https://static.cninfo.com.cn/finalpage/2021-03-31/1209489631.PDF'
          ]));
  get diagnostics requeued = row_count;

  insert into market.one_shot (key, reason)
  values ('segment-exact-splits-2026-12-24',
          format('re-queued %s filings whose split came near its total', requeued));
end $$;
