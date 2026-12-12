-- CAPEX IS READ WHICHEVER WAY 「及び」 IS SPELT. EDINET filers write the line both
-- 「有形固定資産及び無形固定資産の増加額」 and 「有形固定資産および無形固定資産の増加額」, and the rule
-- matched only the first, so the second fell to the bare 有形固定資産 rule below it and the year's
-- capital expenditure was stored as long-lived assets. Found in the gate of 2026-12-12 (E00805's
-- FY2024 report: 5,057 and 649 百万円 stored as assets). The rule keeps its priority, above the
-- bare 有形固定資産. muffin-ingest's `tests/unit/edinet_rules.py` mirrors it.
update market.segment_note_rule
   set pattern = '有形固定資産(及び|および)無形固定資産の増加額|^資本的支出$'
 where regulator = 'edinet' and rule = 'label'
   and pattern = '有形固定資産及び無形固定資産の増加額|^資本的支出$';
