-- A segment figure says whether the reader COMPUTED it (2026-12-20).
--
-- Agricultural Bank, Postal Savings and Bank of Chongqing print their segment revenue in parts: net
-- interest income, net fee and commission income, investment income, by segment, and no 营业收入
-- row. The user's decision (2026-12-20): sum the parts into segment revenue, keep the sum only
-- where it is the bank's stated revenue (the lane checks it against `security_metric`), and MARK
-- it computed. Agricultural Bank FY2025: 263,574 + 383,297 + 52,055 + 26,380 = 725,306 m CNY.
--
-- The mark is a column, not a provider: `security_segment_current` serves ONE source per company
-- (`source_rank`), so a `cninfo-computed` source on the revenue rows would have split one bank
-- into two sources and served only half of it. The provider stays `cninfo`, which printed every
-- part; the parts stay printed in `security_segment_note_table`.
--
-- A constant default is a catalogue change on PostgreSQL 11+, so 2.2 M rows are not rewritten.
-- The lane writes the column from the image that reads the parts, so this deploys BEFORE that
-- roll: the writer names every column it sends.

alter table market.security_segment
  add column if not exists computed boolean not null default false;

comment on column market.security_segment.computed is
  'True where the reader summed the figure from parts the filing prints (a Chinese bank''s segment revenue from its components), false where it is printed. The provider is still the filing''s.';
