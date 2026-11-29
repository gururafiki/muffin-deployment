-- Japan's regulator is enabled (Phase 6c step 5).
--
-- The lane is live: a tiny subset read on 2026-11-27, the whole grid's ten years fetched (2,349 of
-- 2,349 filers, 21,348 annual reports filed 2016-11-28 to 2026-11-26) and read at parser version 3
-- on 2026-11-29: 21,267 reports read, 0 failed, 521,173 segment facts placed. The served layer
-- holds 27,447 revenue splits and none exceeds or falls short of the figure it reconciles to.
-- Parity against SEC's 20-F splits, read in a gate: Sony's regions equal its 20-F's to the yen, and
-- Honda's products to the billion. Coverage counts a source only once it is enabled
-- (`security_disclosure`), so Japan moves from `none` to `resolvable` or `held`.

update market.disclosure_source
   set enabled = true,
       note = 'Enabled 2026-11-29. Read through the segment note: an annual report files the note '
              '(セグメント情報等) as a text block of HTML, whose tables are read against the report''s '
              'own tagged totals. The list of a day is the only discovery (no per-company listing). '
              'SEC 20-F filers are skipped (decision 2); banks'' 業務粗利益 is not revenue.'
 where code = 'edinet';
