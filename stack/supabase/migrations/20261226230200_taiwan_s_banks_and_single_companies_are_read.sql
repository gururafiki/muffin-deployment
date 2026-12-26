-- Taiwan's financial holding companies and its companies with no subsidiaries are read (Phase 6c).
--
-- FOURTEEN OF THE LARGEST COMPANIES HAD NOTHING AT ALL. MOPS answers a financial holding company's code
-- (2880 to 2892, 5880; about 290 billion US dollars together) with a menu of its group instead of
-- a list of reports, so none was ever filed. The lane now asks for the list (muffin-ingest).
--
-- THEIR SEGMENTS ARE STATED IN NET REVENUE, `淨收益`, what a bank earns after paying for its deposits:
-- the total income Japan's and Korea's banks are read by, and stored as that, never as revenue.
-- SinoPac's operating segments have a subtotal of their own (`營運部門合計`) before the holding's
-- column, and its total is called `金控合併`.
--
-- AND A COMPANY WITH NO SUBSIDIARY FILES NO CONSOLIDATED REPORT. Its individual one (`AI2`) states the
-- same note: 46 companies, 329 reports. Where a company files both, the consolidated one is read.
--
-- `(調整|調節)(及|與)` alone is the first half of `調整及銷除` set over two lines (Air Asia, FY2022).
--
-- THE REPORTS THE NEW READER CHANGES ARE READ AGAIN, from the copies we hold. Every stored report
-- (5,864) was read by both versions on 2026-12-26 and 758 differ, of 159 companies: names cut
-- short, splits gained, and segments that are regions back among the segments where the note also
-- splits its sales by country. ALL of those companies' reports are read again, not the 758 alone: a
-- report also states the year before, so one that moves a table takes the place of last year's.
--
-- The rules are the ones muffin-ingest's `tests/unit/mops_note_rules.py` mirrors. Idempotent. Guarded by
-- tests/a-taiwanese-bank-s-net-revenue-is-its-total-income.sql.

insert into market.filing_form (source_code, form_code, is_annual, carries_segments, kind)
values ('mops', 'AI2', true, true, 'accounts')
on conflict (source_code, form_code) do nothing;

delete from market.segment_note_rule
 where regulator = 'mops'
   and (rule, pattern) in (
     ('heading', '部門資訊|營運部門|應報導部門'),
     ('label', '小計$'),
     ('label', '^(合計|合併|總計|合併總計|合計數)$'),
     ('label', '^(調整|調節)?(及|與)?(沖銷|銷除|調整|調節)數?$'));

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('mops', 'heading', '部門(別)?(財務)?資訊|營運部門|應報導部門', 'business', 30, null),
  ('mops', 'label', '小計$|部門合計$', 'subtotal', 115, 'SinoPac''s operating segments before the holding''s own'),
  ('mops', 'label', '^(合計|合併|總計|合併總計|合計數|金控合併)$', 'total', 110, null),
  ('mops', 'label', '^(調整|調節)?(及|與)?(沖銷|銷除|調整|調節)數?$|^(調整|調節)(及|與)$', 'adjustment', 105, null),
  ('mops', 'label', '^(合併)?(淨收益|收益淨額)(合計|淨額)?(\(損失?\))?$', 'total_income', 85,
   'a bank''s or a financial holding''s net revenue')
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

do $$
declare
  requeued bigint;
begin
  if exists (select 1 from market.one_shot where key = 'mops-names-and-regions-2026-12-26') then
    raise notice 'mops-names-and-regions: already applied';
    return;
  end if;
  update market.security_filing f
     set segments_parser_version = 0
   where coalesce(f.segments_parser_version, 0) <> 0
     and f.report_type in ('AI1', 'AI2')
     and split_part(f.accession_number, '_', 2) = any (array[
    '1210', '1215', '1227', '1229', '1304', '1310', '1312', '1314', '1326', '1434', '1440', '1444',
    '1476', '1515', '1537', '1565', '1605', '1609', '1722', '1723', '1760', '1773', '1795', '1904',
    '1907', '2002', '2014', '2023', '2027', '2059', '2102', '2103', '2105', '2106', '2107', '2204',
    '2206', '2208', '2228', '2231', '2312', '2316', '2317', '2323', '2324', '2328', '2347', '2352',
    '2353', '2355', '2356', '2359', '2360', '2362', '2367', '2375', '2382', '2383', '2385', '2406',
    '2412', '2421', '2428', '2439', '2458', '2489', '2495', '2530', '2540', '2542', '2547', '2548',
    '2597', '2610', '2618', '2707', '2812', '2836', '2838', '2845', '2897', '2915', '3005', '3010',
    '3022', '3026', '3037', '3045', '3105', '3131', '3218', '3264', '3362', '3483', '3563', '3576',
    '3673', '3680', '3702', '3703', '3704', '3705', '3706', '3714', '3716', '4105', '4123', '4142',
    '4526', '4766', '4770', '4927', '4938', '5269', '5388', '5425', '5434', '5469', '5478', '5512',
    '5522', '5530', '5536', '5871', '5876', '6120', '6176', '6180', '6188', '6189', '6191', '6213',
    '6214', '6244', '6269', '6282', '6412', '6462', '6472', '6548', '6592', '6944', '8028', '8039',
    '8044', '8046', '8070', '8076', '8213', '8341', '8415', '8422', '8936', '9907', '9914', '9933',
    '9939', '9940', '9945'
     ]);
  get diagnostics requeued = row_count;
  insert into market.one_shot (key, reason)
  values ('mops-names-and-regions-2026-12-26',
          format('re-queued %s reports of the companies whose reading changed', requeued));
end $$;
