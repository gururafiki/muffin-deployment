-- TAIWAN'S SEGMENT NOTE IS READ BY RULE (Phase 6c step 8b).
--
-- WHY. On 2026-12-13, 156 of the 163 Taiwanese equities over $2 bn held no placed revenue split for
-- FY2023 or later ($2.03 T). Taiwan's XBRL report carries no segment note (measured 2026-09-06 and
-- 2026-11-28), but the Chinese consolidated annual report on MOPS's document service
-- (`doc.twse.com.tw`, `<yyyy>04_<code>_AI1.pdf`) prints the IFRS 8 note as text, and its tables
-- add up: Formosa Plastics' six segments to 175,411,403 thousand, Hon Hai's products to its
-- 8,103,105 million, Delta's regions to its 554,885,168 thousand (FY2025). muffin-ingest's
-- `mops_note` reads them from the PDF's text positions with `segment_note`, anchored on each
-- table's own total. Spec: umbrella docs/specs/2026-12-13-taiwan-segments.md.
--
-- WHAT THIS ADDS, none of it enabled:
--   - `data_source` `mops`, the provider every filing and segment row of the lane names;
--   - `filing_form` (`mops`, `AI1`): the annual consolidated report, Chinese edition;
--   - an axis of each kind under taxonomy `mops`, or `security_segment_current` drops the rows;
--   - `segment_parser` (`mops`, 1) and `disclosure_coverage` (`mops`, `TW`);
--   - the reader's vocabulary (muffin-ingest `tests/unit/mops_note_rules.py` mirrors these rows);
--   - Taiwan's place names as geography members, with their countries.
-- `disclosure_source.mops` stays disabled until the lane has read a tiny subset live: coverage
-- counts only an enabled source. Idempotent. Guarded by
-- tests/taiwan-s-segment-note-is-read-by-rule.sql.

insert into market.data_source (code, name, priority)
values ('mops', 'MOPS (Taiwan) — TWSE Market Observation Post System', 220)
on conflict (code) do nothing;

insert into market.filing_form (source_code, form_code, is_annual, carries_segments, kind)
values ('mops', 'AI1', true, true, 'accounts')
on conflict (source_code, form_code) do nothing;

insert into market.segment_axis (taxonomy, axis, kind, priority)
values ('mops', 'mops:部門', 'business', 90),
       ('mops', 'mops:產品別', 'product', 100),
       ('mops', 'mops:地區別', 'geography', 50)
on conflict do nothing;

insert into market.segment_parser (regulator, version)
values ('mops', 1)
on conflict (regulator) do nothing;

insert into market.disclosure_coverage (source_code, country_iso2)
values ('mops', 'TW')
on conflict do nothing;

update market.disclosure_source
   set note = 'Measured VIABLE 2026-12-13 through the annual report, not the XBRL: the XBRL report '
              'carries no segment note, while the Chinese consolidated report (AI1) on '
              'doc.twse.com.tw prints the IFRS 8 note as text, read from its positions against each '
              'table''s own total. One list request per company names every report since FY2013; '
              'MOPS refuses above ~15 requests a minute. Financial holding companies are not listed '
              'there. Enabled once the lane is live.'
 where code = 'mops';

-- The vocabulary (muffin-ingest `tests/unit/mops_note_rules.py` mirrors these rows). `調節` is
-- NOT a skip: Formosa introduces its segment table with 「營運部門資訊及調節如下」.
insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('mops', 'heading', '重要客戶|主要客戶|減損|商譽', 'skip', 60, 'major customers, impairment'),
  ('mops', 'heading', '部門資訊|營運部門|應報導部門', 'business', 30, null),
  ('mops', 'heading', '產品別|產品及勞務別|勞務別', 'product', 20, null),
  ('mops', 'heading', '地區別|地理區域', 'geography', 10, null),
  ('mops', 'label', '^其中', 'subset', 130, 'an "of which" row'),
  ('mops', 'label', '部門間|內部收入|^內部', 'skip', 120, 'intersegment rows'),
  ('mops', 'label', '小計$', 'subtotal', 115, null),
  ('mops', 'label', '^(合計|合併|總計|合併總計|合計數)$', 'total', 110, null),
  ('mops', 'label', '^(調整及銷除|調整及沖銷|調整與沖銷|調節及沖銷|沖銷數|沖銷|銷除|調整|調整數)$',
   'adjustment', 105, null),
  ('mops', 'label',
   '^(來自外部客戶(之)?收入|外部(客戶)?收入|對外(營業)?收入|收入|營業收入|收入總計|部門收入|收入合計|營業收入淨額|營業收入合計)$',
   'revenue', 100,
   'external revenue is anchored where a table states it; 收入總計 (with intersegment sales) is kept beside it'),
  ('mops', 'label',
   '^(應報導部門損益|應報導營運部門損益|部門損益|部門營業利益|部門營業\(損\)益|部門利益|部門營業損益|營業利益|營業\(損\)益)',
   'operating_income', 90, null),
  ('mops', 'label', '^折舊', 'depreciation', 80, null),
  ('mops', 'member',
   '台灣|臺灣|中國|大陸|香港|澳門|美國|美洲|北美|南美|中南美|亞洲|亞太|歐洲|歐美|日本|韓國|印度|越南|泰國|新加坡|馬來西亞|印尼|菲律賓|墨西哥|巴西|加拿大|德國|英國|法國|荷蘭|愛爾蘭|澳洲|紐西蘭|中東|非洲|其他國家|其他地區|^國內$|^國外$|內銷|外銷',
   'geography', 10, 'places: a geography table with none among its members is not read')
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

-- Place names as Taiwanese notes write them, as geography members with their countries.
insert into market.segment_member (member_code, kind, country_iso2, label) values
  ('mops:台灣', 'geography', 'TW', 'Taiwan'),
  ('mops:臺灣', 'geography', 'TW', 'Taiwan'),
  ('mops:國內', 'geography', 'TW', 'Taiwan (domestic)'),
  ('mops:中國', 'geography', 'CN', 'China'),
  ('mops:中國大陸', 'geography', 'CN', 'China'),
  ('mops:大陸', 'geography', 'CN', 'China'),
  ('mops:美國', 'geography', 'US', 'United States'),
  ('mops:日本', 'geography', 'JP', 'Japan'),
  ('mops:香港', 'geography', 'HK', 'Hong Kong'),
  ('mops:韓國', 'geography', 'KR', 'South Korea'),
  ('mops:印度', 'geography', 'IN', 'India'),
  ('mops:越南', 'geography', 'VN', 'Vietnam'),
  ('mops:泰國', 'geography', 'TH', 'Thailand'),
  ('mops:新加坡', 'geography', 'SG', 'Singapore'),
  ('mops:馬來西亞', 'geography', 'MY', 'Malaysia'),
  ('mops:印尼', 'geography', 'ID', 'Indonesia'),
  ('mops:菲律賓', 'geography', 'PH', 'Philippines'),
  ('mops:墨西哥', 'geography', 'MX', 'Mexico'),
  ('mops:巴西', 'geography', 'BR', 'Brazil'),
  ('mops:加拿大', 'geography', 'CA', 'Canada'),
  ('mops:德國', 'geography', 'DE', 'Germany'),
  ('mops:英國', 'geography', 'GB', 'United Kingdom'),
  ('mops:法國', 'geography', 'FR', 'France'),
  ('mops:荷蘭', 'geography', 'NL', 'Netherlands'),
  ('mops:愛爾蘭', 'geography', 'IE', 'Ireland'),
  ('mops:澳洲', 'geography', 'AU', 'Australia')
on conflict (member_code) do nothing;
