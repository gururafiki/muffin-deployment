-- Taiwan's segment note: the vocabulary its first gate needed (Phase 6c step 8b).
--
-- WHY. Over 30 large companies' FY2025 MOPS annual reports held on the node, the reader placed a
-- split for 9 (2026-12-14). Most of the rest set the same tables in other type, which is the
-- reader's business (muffin-ingest); three of the fixes are words, which are these rows:
--   - a one-segment company states its regions and products only in the revenue note, in
--     sections naming their kind: Wiwynn's `主要地區市場` and `主要產品`. And Largan heads its
--     region table `(四)地區資訊`, Accton `(三)地區別財務資訊`, Accton and Yageo their product
--     tables `主要產品及勞務收入` and `主要產品收入`: none matched a heading, so none had a kind;
--   - eliminations go by more names than the list held: Asia Vital's `調節及銷除` was read as a
--     segment, and its gross line (with -129 bn of eliminations in it) served as the split;
--     Unimicron's `調節沖銷` likewise. One rule now covers every pairing of 調整, 調節, 沖銷 and
--     銷除;
--   - FPCC's regions include `澳大利亞`, Yageo's `大中華地區`.
-- After the reader's fixes and these, 28 of the 30 place a split. The two left (Global Unichip,
-- HonPrecision) report one segment and print no split.
--
-- THE KEY IS (regulator, rule, pattern), so a changed pattern is a new row: the old one is deleted
-- first, or both would match and the stale one could still decide. KEEP IN STEP with
-- muffin-ingest's `tests/unit/mops_note_rules.py`, which its tests read.
--
-- No parser version bump: the lane has not read a report in production yet.

delete from market.segment_note_rule
 where regulator = 'mops'
   and (rule, pattern) in (
     ('heading', '產品別|產品及勞務別|勞務別'),
     ('heading', '地區別|地理區域'),
     ('label', '^(調整及銷除|調整及沖銷|調整與沖銷|調節及沖銷|沖銷數|沖銷|銷除|調整|調整數)$'),
     ('member', '台灣|臺灣|中國|大陸|香港|澳門|美國|美洲|北美|南美|中南美|亞洲|亞太|歐洲|歐美|日本|韓國|印度|越南|泰國|新加坡|馬來西亞|印尼|菲律賓|墨西哥|巴西|加拿大|德國|英國|法國|荷蘭|愛爾蘭|澳洲|紐西蘭|中東|非洲|其他國家|其他地區|^國內$|^國外$|內銷|外銷')
   );

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('mops', 'heading', '產品別|勞務別|主要產品|產品及勞務', 'product', 20,
   '主要產品 and 產品及勞務 head product tables (Yageo, Accton) and the revenue note''s sections (Wiwynn)'),
  ('mops', 'heading', '地區別|地理區域|地區資訊|地區財務資訊|地區市場', 'geography', 10,
   '地區資訊 (Largan), 地區財務資訊 (Accton), 主要地區市場 (the revenue note''s section, Wiwynn)'),
  ('mops', 'label', '^(調整|調節)?(及|與)?(沖銷|銷除|調整|調節)數?$', 'adjustment', 105,
   'every pairing of 調整, 調節, 沖銷 and 銷除: 調節及銷除 (Asia Vital), 調節沖銷 (Unimicron)'),
  ('mops', 'member',
   '台灣|臺灣|中國|大陸|香港|澳門|美國|美洲|北美|南美|中南美|亞洲|亞太|歐洲|歐美|日本|韓國|印度|越南|泰國|新加坡|馬來西亞|印尼|菲律賓|墨西哥|巴西|加拿大|德國|英國|法國|荷蘭|愛爾蘭|澳洲|澳大利亞|紐西蘭|中東|非洲|大中華|東南亞|其他國家|其他地區|^國內$|^國外$|內銷|外銷',
   'geography', 10, 'places: a geography table with none among its members is not read')
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

insert into market.segment_member (member_code, kind, country_iso2, label) values
  ('mops:澳大利亞', 'geography', 'AU', 'Australia')
on conflict (member_code) do nothing;
