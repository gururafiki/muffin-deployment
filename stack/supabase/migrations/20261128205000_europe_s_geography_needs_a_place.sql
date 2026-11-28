-- Europe's reader refuses a geography table with not one place in it (Phase 6c step 7).
--
-- After version 4's re-read, Lagercrantz's served geography held its five divisions. The prose
-- describing them mentions their geographic markets, every table under it took the geography
-- kind, and with no reading of places the reader fell back to the divisions. Over the version-4
-- gate, 66 of 1,231 FY2022+ geography splits held not one place: about 50 are business divisions
-- (SSAB, Saab, Addtech, AFRY, Essity, HEXPOL, Centrica, Boliden, Edenred, Thales), the rest real
-- regions the vocabulary did not name or junk.
--
-- Version 5 (muffin-ingest#218) refuses such a table and counts it as a kind not established. Place
-- matching also ignores a footnote marker glued to a name (`EMEA1`, `Asien3`). The row below adds
-- the place names the gate found missing: DCC's `Ireland, UK, Southern Europe` and a Swedish
-- filer's `Amerika2`.
--
-- Gate over the 3,681 held reports, against version 4: 41 mislabelled splits removed, 24 replaced
-- by the filing's real geography, 19 gained, 41 regional operating segments moved to geography (the
-- reader's existing rule for a table of places); FY2022+ reports placing a split 1,249 -> 1,242.
--
-- The version goes to 5 so every European report is read again, from raw already held.

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('esef', 'member', '(?i)^(uk|ireland|southern europe|amerika)\b', 'geography', 100,
   'Read in the gate of 2026-11-28 over every held report: DCC''s regions, a Swedish filer''s Amerika2.')
on conflict (regulator, rule, pattern) do update
  set role = excluded.role, priority = excluded.priority, note = excluded.note;

update market.segment_parser set version = 5 where regulator = 'esef' and version < 5;
