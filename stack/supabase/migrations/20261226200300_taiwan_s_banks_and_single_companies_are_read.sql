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
