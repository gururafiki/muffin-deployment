-- European segment notes printed as running text, or set beside other text, are read (Phase 6c step 7),
-- and Finnish ones name their places.
--
-- A report converted from PDF may keep no mark of where a line ends, or place each word on the page by its
-- distance alone. The reader (version 16, muffin-ingest) counts such a run of text out into rows, parts
-- tables from the text standing beside them, begins a new table where a header is printed again, and
-- leaves a table unread where the names cannot be matched to their figures.
--
-- COMPARED OVER THE 3,697 REPORTS ON DISK ON 2026-12-30, old reader against new: 546 splits gained, 42
-- changed and 22 no longer shown, each of those read by name. Of 817 companies, 679 have a split in their
-- newest report (652 before).
--
-- FINNISH HEADINGS AND PLACES, and `Nordic countries` in English: Harvia's `Liikevaihto
-- maantieteellisesti`, Tokmanni's and Wärtsilä's countries. Without them a list of countries was taken for
-- the company's businesses.
--
-- THE VERSION RE-READS EVERY HELD REPORT, stage 2 alone: the index is asked for nothing.
-- APPLIED AFTER THE ROLL of the reader, as every version is. Idempotent. Guarded by
-- tests/europe-s-segment-notes-are-read-by-rule.sql.

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('esef', 'heading', '(?i)maantieteelli|(?<!liiketoiminta-)(?<!liiketoiminta)(?<!liikenne)alueittain|maittain', 'geography', 26, 'Finnish'),
  ('esef', 'heading', '(?i)liiketoimintalinjoittain|tuotelinjoittain|tuotteittain', 'product', 25, 'Finnish: Valmet'),
  ('esef', 'heading', '(?i)liiketoiminta-?alueittain|liiketoiminnoittain', 'business', 24, 'Finnish'),
  ('esef', 'member', '(?i)^(muut? )?(suomi|eurooppa|euroopan|aasia|amerikka|afrikka|pohjoismaat|itämeren alue|pohjois-amerikka|etelä-amerikka|ruotsi|norja|tanska|saksa|puola|kiina|japani|yhdysvallat|viro|venäjä|ranska|maat)\b', 'geography', 90, 'Finnish'),
  ('esef', 'member', '(?i)^(other )?(nordic|baltic|european|asian|african|american) (countries|rim|region)\b', 'geography', 89, 'Neste, in English')
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

update market.segment_parser set version = 16 where regulator = 'esef' and version < 16;
