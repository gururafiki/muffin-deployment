-- European landlords, insurers and savings banks have their segments read, and a financial year over two
-- calendar ones is dated by the year it ends in (Phase 6c step 7).
--
-- A landlord tags its rents and an insurer its premiums, so a split of either had no revenue to be held to.
-- Norway's savings banks print interest, fees and trading for each division and never their sum. The reader
-- (version 17, muffin-ingest) holds each to the figure the report does tag. It also reads a revenue row
-- printed over its parts, two years set side by side under the same names, and a total that misses its parts
-- by what rounding explains.
--
-- WRONG IN PRODUCTION UNTIL THIS RE-READ: `2023/24` was taken for 2023, so Colruyt's 2023/24 figures stood
-- under the year before; and fourteen splits whose total is under a tenth of the company's top line, or a
-- million times it, were served as its revenue (PostNL's other income, one year of Aegon).
--
-- COMPARED OVER THE 3,829 REPORTS ON DISK ON 2026-12-30, old reader against new: 303 splits gained, 47
-- changed and 18 no longer shown, each of those read by name. Companies with no split in their two newest
-- reports: 115 before, 91 now, of 860.
--
-- THE VERSION RE-READS EVERY HELD REPORT, stage 2 alone: the index is asked for nothing.
-- APPLIED AFTER THE ROLL of the reader, as every version is. Idempotent. Guarded by
-- tests/europe-s-segment-notes-are-read-by-rule.sql.

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('esef', 'member', '(?i)^(inland|ausland)$', 'geography', 88, 'Verbund: its home market and the rest'),
  ('esef', 'member', '(?i)^region(en)? (europ|nord|syd|ameri|rest|asi|väst|öst|cent|mid|mitt|south|north|east|west)', 'geography', 87, 'Thule''s `Region Americas`, Billerud''s `Region Europa`'),
  ('esef', 'member', '(?i)^skandinavia\b', 'geography', 86, 'YIT')
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

update market.segment_parser set version = 17 where regulator = 'esef' and version < 17;
