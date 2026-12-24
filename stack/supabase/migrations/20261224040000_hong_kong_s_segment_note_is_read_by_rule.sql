-- HONG KONG'S SEGMENT NOTE IS READ BY RULE (Phase 6c step 10).
--
-- WHY. On 2026-12-23, 453 Hong Kong companies had no regulator that gives their segments, 182 of
-- them over $2 bn: they file neither with the SEC nor on CNINFO. HKEXnews (`www1.hkexnews.hk`)
-- publishes every annual report since June 2007 as a PDF, in English, with no key: ~6,093 reports of
-- theirs. muffin-ingest's `en_note` rebuilds the note's tables from the positions of their words and
-- reads them with `segment_note`, held to the revenue of the audited income statement in the same PDF:
-- of 208 sampled reports it found the statement in 204 and placed a split in 184, most of the rest being
-- companies of one segment. Spec: umbrella docs/specs/2026-12-23-hong-kong-segments.md.
--
-- WHAT THIS ADDS, none of it enabled:
--   - `data_source` `hkex`, the provider every filing and segment row of the lane names;
--   - `disclosure_source` `hkex`, keyed by the five-digit stock code, DISABLED: coverage counts only
--     an enabled source, and the lane reads a tiny subset live first;
--   - `filing_form` (`hkex`, `AR`), an axis of each kind under taxonomy `hkex`, `segment_parser`
--     (`hkex`, 1) and `disclosure_coverage` (`hkex`, `HK`);
--   - the reader's vocabulary (muffin-ingest `tests/unit/hkex_note_rules.py` mirrors these rows);
--   - place names as geography members, with their countries.
-- Idempotent. Guarded by tests/hong-kong-s-segment-note-is-read-by-rule.sql.

insert into market.data_source (code, name, priority)
values ('hkex', 'HKEXnews (Hong Kong) — annual reports', 200)
on conflict (code) do nothing;

insert into market.disclosure_source (code, name, identifier_label, enabled, priority, note)
values ('hkex', 'HKEXnews (Hong Kong)', 'stock_code', false, 50,
        'Measured VIABLE 2026-12-23 through the annual report''s PDF: nothing in it is tagged, but it is '
        'in English with a text layer, and its segment tables add up to its own income statement. One '
        'request lists the whole market''s annual reports of a year, from 2007. Reports before about 2010 '
        'are sometimes several files behind an index page, which are not read. Enabled once the lane is live.')
on conflict (code) do nothing;

insert into market.filing_form (source_code, form_code, is_annual, carries_segments, kind)
values ('hkex', 'AR', true, true, 'accounts')
on conflict (source_code, form_code) do nothing;

insert into market.segment_axis (taxonomy, axis, kind, priority)
values ('hkex', 'hkex:segments', 'business', 90),
       ('hkex', 'hkex:products', 'product', 100),
       ('hkex', 'hkex:geography', 'geography', 50)
on conflict do nothing;

insert into market.segment_parser (regulator, version)
values ('hkex', 1)
on conflict (regulator) do nothing;

insert into market.disclosure_coverage (source_code, country_iso2)
values ('hkex', 'HK')
on conflict do nothing;

-- The vocabulary. Python reads these patterns, so `\b` is a word boundary here and `\u2019` an
-- apostrophe; Postgres reads neither the same way (its `\b` is a backspace).
insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('hkex', 'concept', '^Revenue$', 'revenue', 70, null),
  ('hkex', 'concept', '^TotalIncome$', 'total_income', 60, null),
  ('hkex', 'concept', '^SegmentResult$', 'operating_income', 50, null),
  ('hkex', 'concept', '^SegmentAssets$', 'total_assets', 40, null),
  ('hkex', 'concept', '^CapitalExpenditure$', 'capital_expenditure', 30, null),
  ('hkex', 'concept', '^Depreciation$', 'depreciation', 20, null),
  ('hkex', 'concept', '^NonCurrentAssets$', 'long_lived_assets', 10, null),
  ('hkex', 'heading', '(?i)major customers?|timing of (?:revenue )?recognition|performance obligations?|contract (?:liabilities|balances|assets)|other segment information', 'skip', 40, 'not a member and not a line of revenue'),
  ('hkex', 'heading', '(?i)geograph|by (?:region|location|country|territory)|location of (?:the )?(?:customers|assets|operations)|place of domicile', 'geography', 30, null),
  ('hkex', 'heading', '(?i)by (?:major )?(?:product|service|categor|nature|type)|major products?|products? (?:and|or) services?|disaggregat|categories of revenue|service lines?|types? of (?:goods|customers?|services?|contracts?|products?)', 'product', 20, null),
  ('hkex', 'heading', '(?i)segment|division|business (?:line|unit)|principal activit|(?:turnover|revenue).{0,40}by operating activit', 'business', 10, null),
  ('hkex', 'label', '(?i)^[\u2013\u2014-]?\s*(?:of which|including|representing)\b', 'subset', 130, 'an "of which" row'),
  ('hkex', 'label', '(?i)^(?:\([a-z]+\)\s*)?(?:dis)?continu(?:ing|ed)(?: operations?)?$', 'skip', 120, 'not a member and not a line of revenue'),
  ('hkex', 'label', '(?i)\b(?:inter|intra)-?\s?(?:segment|group|company|division)\b(?!.*eliminat)|between segments|other segments|to other segments', 'skip', 110, 'not a member and not a line of revenue'),
  ('hkex', 'label', '(?i)^(?:total (?:reportable |operating )?segments?|(?:reportable |operating )?segments?[\u2019'' ]*(?:sub-?)?total|sub-?total)$|^total (?:for )?(?:reportable|operating) segments?', 'subtotal', 100, null),
  ('hkex', 'label', '(?i)^(?:(?:the )?(?:consolidated|group)(?: total)?|(?:grand |group |consolidated )?totals?(?: consolidated)?)$', 'total', 90, null),
  ('hkex', 'label', '(?i)eliminations?|^less\b|^(?:unallocated|un-allocated|not allocated|corporate (?:and|&|/) unallocated|adjustments?|reconcil\w+|reclassifications?|consolidation)\b|\bunallocated\b', 'adjustment', 80, null),
  ('hkex', 'label', '(?i)^(?:(?:total|reportable|segment|external|group|consolidated|net|gross)\s+)*(?:segment )?(?:revenues?|turnover|sales)(?: from external (?:customers?|parties|sales)| to external (?:customers?|parties)|\s*[\u2013\u2014-]\s*external(?: (?:customers?|sales))?| \(?external\)?| from (?:contracts with )?customers| from third parties| from (?:principal|main) (?:business|operations))?(?: \(?(?:note|notes)\b.*)?$|^external (?:customers?|revenues?|sales|turnover)$|^(?:revenues?|sales|turnover) from external .{0,30}$|^company and subsidiaries$|^insurance (?:service )?revenue$', 'revenue', 70, null),
  ('hkex', 'label', '(?i)^(?:total (?:net )?(?:operating )?income|net operating income(?: before .*)?|total operating income)$', 'total_income', 60, null),
  ('hkex', 'label', '(?i)^(?:(?:reportable |adjusted )?segment (?:results?|profits?|loss|operating profit)(?:\s*/\s*\(?loss(?:es)?\)?|\s*\(?/?\(?loss(?:es)?\)?\)?)?|(?:adjusted )?operating (?:profit|loss|results?)(?:\s*/?\s*\(loss(?:es)?\))?|(?:profit|loss)(?:\s*/?\s*\(loss(?:es)?\))? from operations?)$', 'operating_income', 50, null),
  ('hkex', 'label', '(?i)^(?:(?:total |reportable |consolidated )*(?:segment )?assets|total assets)$', 'total_assets', 40, null),
  ('hkex', 'label', '(?i)^(?:additions? to (?:non-current (?:segment )?assets|property, plant and equipment.*|.*non-current assets.*)|capital (?:expenditures?|additions?)(?: incurred.*| during.*)?)$', 'capital_expenditure', 30, null),
  ('hkex', 'label', '(?i)^depreciation(?: (?:and|&) amorti[sz]ation)?(?: (?:for the year|charges?|expenses?))?$', 'depreciation', 20, null),
  ('hkex', 'label', '(?i)^(?:specified )?non-current assets$', 'long_lived_assets', 10, null),
  ('hkex', 'member', '(?i)^(?:the )?(?:prc|p\.r\.c\.|hong kong|macau|macao|mainland china|chinese mainland|china|greater china|people[\u2019'']s republic of china|taiwan)\b', 'geography', 30, null),
  ('hkex', 'member', '(?i)^(?:overseas|other (?:countries|regions?|locations?|areas?|asian?\b.*|parts? of .*)|elsewhere|outside (?:the )?(?:prc|hong kong|china)|domestic|(?:north|south|east|west|central|latin|southeast|south-?east|eastern|western|northern|southern)\s*-?(?:east)?\s*(?:asia|america|europe|africa|china)|asia(?: pacific)?|asia-pacific|europe|(?:the )?(?:united (?:states|kingdom)|americas?|usa?|uk|u\.s\.a?\.?)|africa|oceania|middle east|emea|apac)\b', 'geography', 20, null),
  ('hkex', 'member', '(?i)^(?:japan|(?:south |republic of )?korea|singapore|malaysia|thailand|vietnam|indonesia|philippines|india|australia|new zealand|canada|germany|france|italy|spain|netherlands|switzerland|sweden|norway|denmark|finland|poland|russia|turkey|brazil|mexico|argentina|chile|peru|south africa|nigeria|egypt|israel|saudi arabia|u\.?a\.?e\.?|cambodia|myanmar|laos|pakistan|bangladesh|sri lanka|kazakhstan|mongolia|ireland|belgium|austria|portugal|greece|czech\w*|hungary|romania|ukraine)\b', 'geography', 10, null)
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

-- Place names as Hong Kong's reports write them. LITERAL ROWS, not a match on `market.countries`: a
-- member that names a place on a business axis takes the place's kind, so each spelling is one seen.
insert into market.segment_member (member_code, kind, country_iso2, label) values
  ('hkex:Hong Kong', 'geography', 'HK', 'Hong Kong'),
  ('hkex:Hong Kong, place of domicile', 'geography', 'HK', 'Hong Kong'),
  ('hkex:Hong Kong (place of domicile)', 'geography', 'HK', 'Hong Kong'),
  ('hkex:Hong Kong (country of domicile)', 'geography', 'HK', 'Hong Kong'),
  ('hkex:China', 'geography', 'CN', 'China'),
  ('hkex:Mainland China', 'geography', 'CN', 'China'),
  ('hkex:Chinese Mainland', 'geography', 'CN', 'China'),
  ('hkex:Chinese mainland', 'geography', 'CN', 'China'),
  ('hkex:PRC', 'geography', 'CN', 'China'),
  ('hkex:The PRC', 'geography', 'CN', 'China'),
  ('hkex:PRC (country of domicile)', 'geography', 'CN', 'China'),
  ('hkex:PRC (place of domicile)', 'geography', 'CN', 'China'),
  ('hkex:People’s Republic of China', 'geography', 'CN', 'China'),
  ('hkex:The People’s Republic of China', 'geography', 'CN', 'China'),
  ('hkex:Mainland China (including Macau)', 'geography', 'CN', 'China'),
  ('hkex:Macau', 'geography', 'MO', 'Macau'),
  ('hkex:Macao', 'geography', 'MO', 'Macau'),
  ('hkex:Taiwan', 'geography', 'TW', 'Taiwan'),
  ('hkex:Japan', 'geography', 'JP', 'Japan'),
  ('hkex:South Korea', 'geography', 'KR', 'South Korea'),
  ('hkex:Korea', 'geography', 'KR', 'South Korea'),
  ('hkex:Republic of Korea', 'geography', 'KR', 'South Korea'),
  ('hkex:Singapore', 'geography', 'SG', 'Singapore'),
  ('hkex:Malaysia', 'geography', 'MY', 'Malaysia'),
  ('hkex:Thailand', 'geography', 'TH', 'Thailand'),
  ('hkex:Vietnam', 'geography', 'VN', 'Vietnam'),
  ('hkex:Indonesia', 'geography', 'ID', 'Indonesia'),
  ('hkex:Philippines', 'geography', 'PH', 'Philippines'),
  ('hkex:The Philippines', 'geography', 'PH', 'Philippines'),
  ('hkex:Cambodia', 'geography', 'KH', 'Cambodia'),
  ('hkex:Myanmar', 'geography', 'MM', 'Myanmar'),
  ('hkex:India', 'geography', 'IN', 'India'),
  ('hkex:Bangladesh', 'geography', 'BD', 'Bangladesh'),
  ('hkex:Australia', 'geography', 'AU', 'Australia'),
  ('hkex:New Zealand', 'geography', 'NZ', 'New Zealand'),
  ('hkex:Kazakhstan', 'geography', 'KZ', 'Kazakhstan'),
  ('hkex:Mongolia', 'geography', 'MN', 'Mongolia'),
  ('hkex:Russia', 'geography', 'RU', 'Russia'),
  ('hkex:United States', 'geography', 'US', 'United States'),
  ('hkex:United States of America', 'geography', 'US', 'United States'),
  ('hkex:The United States of America', 'geography', 'US', 'United States'),
  ('hkex:The United States', 'geography', 'US', 'United States'),
  ('hkex:US', 'geography', 'US', 'United States'),
  ('hkex:U.S.', 'geography', 'US', 'United States'),
  ('hkex:USA', 'geography', 'US', 'United States'),
  ('hkex:Canada', 'geography', 'CA', 'Canada'),
  ('hkex:Mexico', 'geography', 'MX', 'Mexico'),
  ('hkex:Brazil', 'geography', 'BR', 'Brazil'),
  ('hkex:United Kingdom', 'geography', 'GB', 'United Kingdom'),
  ('hkex:The United Kingdom', 'geography', 'GB', 'United Kingdom'),
  ('hkex:UK', 'geography', 'GB', 'United Kingdom'),
  ('hkex:Germany', 'geography', 'DE', 'Germany'),
  ('hkex:France', 'geography', 'FR', 'France'),
  ('hkex:Italy', 'geography', 'IT', 'Italy'),
  ('hkex:Spain', 'geography', 'ES', 'Spain'),
  ('hkex:Switzerland', 'geography', 'CH', 'Switzerland'),
  ('hkex:Poland', 'geography', 'PL', 'Poland'),
  ('hkex:Greece', 'geography', 'GR', 'Greece'),
  ('hkex:Saudi Arabia', 'geography', 'SA', 'Saudi Arabia'),
  ('hkex:United Arab Emirates', 'geography', 'AE', 'United Arab Emirates'),
  ('hkex:The United Arab Emirates', 'geography', 'AE', 'United Arab Emirates'),
  ('hkex:Europe', 'geography', null, 'Europe'),
  ('hkex:Eastern Europe', 'geography', null, 'Eastern Europe'),
  ('hkex:Northern Europe', 'geography', null, 'Northern Europe'),
  ('hkex:European Union', 'geography', null, 'European Union'),
  ('hkex:North America', 'geography', null, 'North America'),
  ('hkex:South America', 'geography', null, 'South America'),
  ('hkex:Latin America', 'geography', null, 'Latin America'),
  ('hkex:Central and South America', 'geography', null, 'Central and South America'),
  ('hkex:America', 'geography', null, 'America'),
  ('hkex:Americas', 'geography', null, 'Americas'),
  ('hkex:Asia', 'geography', null, 'Asia'),
  ('hkex:Asia Pacific', 'geography', null, 'Asia Pacific'),
  ('hkex:Southeast Asia', 'geography', null, 'Southeast Asia'),
  ('hkex:Middle East', 'geography', null, 'Middle East'),
  ('hkex:Africa', 'geography', null, 'Africa'),
  ('hkex:Oceania', 'geography', null, 'Oceania'),
  ('hkex:Overseas', 'geography', null, 'Overseas'),
  ('hkex:Hong Kong and Macau', 'geography', null, 'Hong Kong and Macau'),
  ('hkex:Other regions', 'geography', null, 'Other regions'),
  ('hkex:Other countries', 'geography', null, 'Other countries'),
  ('hkex:Other countries/regions', 'geography', null, 'Other countries/regions'),
  ('hkex:Other Asian regions', 'geography', null, 'Other Asian regions'),
  ('hkex:Other Asian countries', 'geography', null, 'Other Asian countries'),
  ('hkex:Other areas', 'geography', null, 'Other areas'),
  ('hkex:Other locations', 'geography', null, 'Other locations'),
  ('hkex:Rest of the world', 'geography', null, 'Rest of the world'),
  ('hkex:Rest of the World', 'geography', null, 'Rest of the World'),
  ('hkex:Elsewhere', 'geography', null, 'Elsewhere')
on conflict (member_code) do nothing;
