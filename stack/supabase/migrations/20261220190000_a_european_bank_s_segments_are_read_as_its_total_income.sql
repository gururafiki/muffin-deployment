-- A EUROPEAN BANK'S SEGMENTS ARE READ AS ITS TOTAL INCOME (Phase 6c's reader gaps, decided by the
-- user 2026-12-20: "fix reader gaps … while backlog is draining"; the bank note of 2026-12-04 names
-- the metric: a bank's business lines are its total income, never revenue).
--
-- WHY. 177 large European equities' reports were read into no rows, banks first among them: their
-- segment note totals `Total operating income`, `Summa intäkter`, `Produit net bancaire`, `Margen
-- bruto` or `Margine di intermediazione`, which no rule named. muffin-ingest's ESEF reader
-- (branch esef-bank-total-income, rolled before this deploys) reads three new rule kinds below.
--
-- A LABEL IS AMBIGUOUS ACROSS INDUSTRIES, so a line's tag decides between revenue and total income
-- where the label names either: `Summa intäkter` is EQT's revenue and Handelsbanken's total income.
-- AND ONE TAG IS AMBIGUOUS TOO: `RevenueAndOperatingIncome` is DNB's total income and SCA's and
-- De'Longhi's revenue. Measured over seven reports 2026-12-20, only the banks tag their net interest
-- income (`InterestRevenueExpense`) or net fee income (`FeeAndCommissionIncomeExpense`)
-- undimensioned, so those concepts are a `bank_signal`, and the `bank_concept` rule applies only in
-- a report carrying one.
--
-- MEASURED in the gate over every ESEF report raw holds (3,697), these rows and muffin-ingest#270's
-- reader against the database's rows and the running reader: 35 revenue splits gained, 0 lost, no
-- key holding two values; 74 reports gain a total-income split; Husqvarna gains its product split.

alter table market.segment_note_rule drop constraint if exists segment_note_rule_rule;
alter table market.segment_note_rule add constraint segment_note_rule_rule
  check (rule in ('block', 'heading', 'label', 'concept', 'member', 'bank_concept', 'bank_signal'));
alter table market.segment_note_rule drop constraint if exists segment_note_rule_role;
alter table market.segment_note_rule add constraint segment_note_rule_role check (
  (rule = 'block' and role in ('consolidated', 'nonconsolidated'))
  or (rule in ('heading', 'member') and role in ('business', 'product', 'geography', 'skip'))
  or rule in ('label', 'concept', 'bank_concept')
  or (rule = 'bank_signal' and role = 'total_income')
);

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note) values
  ('esef', 'label',
   '(?i)^(margen bruto|produit net bancaire|summa intäkter|summa rörelseintäkter|total income|total operating income|net banking income|margine di intermediazione|gross income|net operating income|totale proventi operativi|proventi operativi netti|totale ricavi netti|samlede indtægter|indtægter i alt|totale inntekter|sum inntekter|sum driftsinntekter|tuotot yhteensä|totale baten|totaal baten|totale bedrijfsopbrengsten)$',
   'total_income', 97,
   'A bank''s total income in eleven languages; the line''s tag decides where it is revenue (2026-12-20)'),
  ('esef', 'concept', '^(NetBankingIncome|GrossIncome|MargineDiIntermediazione)$', 'total_income', 99,
   'Banks'' total-income extensions (2026-12-20)'),
  ('esef', 'concept', '^RevenueAndOperatingIncome$', 'revenue', 98,
   'Revenue and other operating income: an industrial''s top line (SCA, De''Longhi), revenue'),
  ('esef', 'bank_concept', '^RevenueAndOperatingIncome$', 'total_income', 99,
   'A bank''s total income, in a bank''s report only: SCA and De''Longhi tag their revenue with it'),
  ('esef', 'bank_signal', '^(InterestRevenueExpense|FeeAndCommissionIncomeExpense)$', 'total_income', 99,
   'Net interest or net fee income tagged undimensioned: the report is a bank''s (measured 2026-12-20)'),
  ('esef', 'heading', '(?i)(per|efter|fördelat på|fordelt på) produkt(grupp|kategori)|tuoteryhmittäin', 'product', 35,
   'A Nordic by-product-group heading: ASSA ABLOY''s Försäljning per produktgrupp sets its product '
   'groups down and its divisions across. Not the bare word: Husqvarna''s segment prose names its '
   'products (2026-12-21)')
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority, note = excluded.note;

-- Every ESEF report raw holds is read again with the new rules: kept whole, so no request.
update market.segment_parser set version = 12 where regulator = 'esef' and version < 12;
