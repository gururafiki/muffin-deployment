-- A CHINESE BANK'S REGIONAL SEGMENTS ARE PLACES, AND CHINA'S REPORTS ARE READ AGAIN (Phase 6c's
-- reader gaps; decided by the user 2026-12-20).
--
-- WHY. 53 large Chinese equities were read into no rows, banks first. Their segment notes were
-- refused for a missing unit (China Construction Bank's `以人民币百万元列示`, Bank of Suzhou's
-- running header, Bank of Jiangsu's notes-wide unit), a unit caption read as a column name
-- (Agricultural Bank), a letter-spaced 合 计 (Bank of Changsha), `本期数`/`上年同期数` naming the
-- years, rule lines between sections (Bank of Shanghai), a table continued under its repeated
-- header, and a note whose one table names no year (Changshu). A bank whose note lists net interest
-- and net fee income and no 营业收入 row gets that row summed, marked `computed`, and kept only
-- within 0.5% of the year's stated revenue (Agricultural Bank, Postal Savings, Chongqing).
-- muffin-ingest#271, rolled before this deploys, reads every one. Gated over 832 held reports:
-- 113 gain a revenue split, none loses one.
--
-- REGIONAL OPERATING SEGMENTS ARE FILED AS THE NOTE FILES THEM (the user's decision, 2026-12-20):
-- Hua Xia, Qilu and most city banks manage by region and state no business split, so their regions
-- go on the operating-segment axis. Each region is a PLACE in `segment_member`, so it reads as
-- geography wherever it appears and classification never files where a bank earns as what it does.
-- Literal rows, the names measured in the gate: a pattern over place names is unsafe (this file's
-- predecessors record why). `附属机构` (subsidiaries) and `总行` (head office) are not places.
insert into market.segment_member (member_code, kind, country_iso2, label) values
  ('cninfo:京津冀地区',     'geography', 'CN', 'Beijing-Tianjin-Hebei'),
  ('cninfo:长三角地区',     'geography', 'CN', 'Yangtze River Delta'),
  ('cninfo:粤港澳大湾区',   'geography', 'CN', 'Guangdong-Hong Kong-Macao Greater Bay Area'),
  ('cninfo:中东部地区',     'geography', 'CN', 'Central and eastern China'),
  ('cninfo:西部地区',       'geography', 'CN', 'Western China'),
  ('cninfo:东北地区',       'geography', 'CN', 'Northeastern China'),
  ('cninfo:济南地区',       'geography', 'CN', 'Jinan'),
  ('cninfo:济南以外地区',   'geography', 'CN', 'Outside Jinan'),
  ('cninfo:西部',           'geography', 'CN', 'Western China'),
  ('cninfo:中部',           'geography', 'CN', 'Central China'),
  ('cninfo:东北部及其他',   'geography', 'CN', 'Northeastern China and other')
on conflict (member_code) do update
   set kind = excluded.kind, country_iso2 = excluded.country_iso2, label = excluded.label;

-- China's held reports are read again with the new reader: kept whole since 2026-11-26, so the
-- re-read fetches only what was pruned before then (the 2026-12-12 bump measured that set).
update market.segment_parser set version = 26 where regulator = 'cninfo' and version < 26;
