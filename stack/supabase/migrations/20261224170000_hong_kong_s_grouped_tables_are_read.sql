-- Hong Kong's grouped tables are read, and its reports are read again (muffin-ingest#293).
--
-- The first reader placed a split in 93 of 243 reports of the 69 companies with at least one miss;
-- the one these rows go with places 170 (2026-12-24), Sun Hung Kai, Hang Lung, Hong Kong and China
-- Gas, Prada, Budweiser APAC and Wynn Macau among the new ones. Most of it is layout and lives in
-- the reader. Four rows of the vocabulary were in the way:
--   - `Other segments` was skipped as if it were sales TO other segments, so the split it belongs to
--     never added up (Hong Kong and China Gas, HK$867 m of 54,326 m);
--   - `Results`, and a profit from operations `before changes in fair value of properties`, are how
--     property groups head a segment's result;
--   - `Types of revenue` heads a list of products and services;
--   - `Main businesses` and `Other businesses`, a mainland statement's two parts of its operating
--     revenue, say nothing of what a company does: `Main businesses` is no member.
--
-- Python reads these patterns (muffin-ingest `tests/unit/hkex_note_rules.py` mirrors them).
-- APPLIED AFTER THE ROLL of the reader, as every version is. Few reports are stored: stage 2 has read
-- three companies. Idempotent. Guarded by tests/hong-kong-s-segment-note-is-read-by-rule.sql.

delete from market.segment_note_rule
 where regulator = 'hkex'
   and (   (rule = 'label' and role = 'skip' and pattern like '%|between segments|other segments|to other segments')
        or (rule = 'label' and role = 'operating_income')
        or (rule = 'heading' and role = 'product'));

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('hkex', 'label', '(?i)\b(?:inter|intra)-?\s?(?:segment|group|company|division)\b(?!.*eliminat)|between segments|\b(?:to|from|with|by) (?:the )?other segments\b', 'skip', 110, 'not a member and not a line of revenue'),
  ('hkex', 'label', '(?i)^(?:primary|main|principal|core) (?:business(?:es)?|operations?|operating activities)$', 'skip', 115, 'one of the two parts of a mainland statement''s operating revenue'),
  ('hkex', 'label', '(?i)^(?:results?|(?:reportable |adjusted )?segment (?:results?|profits?|loss|operating profit)(?:\s*/\s*\(?loss(?:es)?\)?|\s*\(?/?\(?loss(?:es)?\)?\)?)?|(?:adjusted )?operating (?:profit|loss|results?)(?:\s*/?\s*\(loss(?:es)?\))?|(?:profit|loss)(?:\s*/?\s*\(loss(?:es)?\))? from operations?(?: before (?:changes?|fair value|revaluation)\b.*)?)$', 'operating_income', 50, null),
  ('hkex', 'heading', '(?i)by (?:major )?(?:product|service|categor|nature|type)|major products?|products? (?:and|or) services?|disaggregat|categories of revenue|service lines?|types? of (?:goods|revenue|customers?|services?|contracts?|products?)', 'product', 20, null)
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

update market.segment_parser set version = 3 where regulator = 'hkex' and version < 3;
