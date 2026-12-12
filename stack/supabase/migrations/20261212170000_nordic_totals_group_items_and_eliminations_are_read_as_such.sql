-- NORDIC TOTALS, GROUP ITEMS AND ELIMINATIONS ARE READ AS WHAT THEY ARE. Measured over every held
-- ESEF report on 2026-12-12, Swedish, Norwegian and Finnish segment notes name these lines in
-- words no rule knew, so the reader took them for segments:
--   - totals served as one-member splits: Embracer's and Vimian's `Koncernen totalt`, Kalmar's
--     `Yhteensä`, Terveystalo's and Kalmar's subtotal `Segmentit yhteensä`, and NCC's
--     `Koncernen Segment` (the group by segment reporting, beside the tagged `Koncernen IFRS`);
--   - group items and eliminations served inside the split: `Koncern- gemensamt` (28 figures in 5
--     filers), `Koncern- justeringar`, AQ Group's `Koncernintern försäljning, eliminering`,
--     Skanska's `Skillnad redovisningsprinciper`, `Unallocated`, `Eliminoinnit`.
--   - EQT sets `Justerad total` (its segments before adjustments) and `Jämförelsestörande poster`
--     (items affecting comparability) beside a revenue-adjustment column and the IFRS figure: read
--     as members, nothing reconciled once the revenue adjustment was one (the gate's two lost
--     splits).
-- An adjustment is kept as a figure beside the split since muffin-ingest#243, so classing these
-- moves them from inside the split to beside it, and the segments add up to the total less them.
--
-- Every alternative comes from a measured name, never a dictionary. Labels broken by a line
-- (`Elimine- ringar`) are judged rejoined by the reader (muffin-ingest, `segment_note._rejoined`),
-- which is why the patterns name whole words. `tests/unit/esef_rules.py` mirrors these rows, and
-- muffin-ingest's tests prove each alternative, with the members that must keep no role: a place
-- naming the group (`Sverige (koncernens hemland)`), a suspended compound (`Övriga Nord- och
-- Sydamerika`) and a residual (`Other countries and unallocated`).
--
-- Two more, measured the same day:
--   - an ELIMINATION COLUMN IS NEVER SKIPPED. The skip rule for intersegment revenue rows took
--     `Inter-segment eliminations` and dropped its figures; it now passes over any label naming
--     an elimination, anchored at the start so `Éliminations intra-groupe` is not matched by its
--     second word;
--   - CAPEX WITHOUT INTANGIBLES IS CAPEX (EDINET). E05045 prints 「有形固定資産の増加額」, which
--     missed the capex rule and fell to the bare 有形固定資産 rule: a year's spending stored as
--     long-lived assets.
--
-- `\b` here is Python's word boundary: the lane matches with Python, and Postgres would read it as
-- a backspace.

do $$
declare
  n integer;
begin
  update market.segment_note_rule
     set pattern = '(?i)^total (des |de los )?(divisions|secteurs|segments|segmentos|activités)|^total (reporting|reportable|operating) segments?|^sous-?total|^sub ?total|^summa segment|^segmentit yhteensä|^koncernen segment|^justerad total|^(operating )?segments? totals?$'
   where regulator = 'esef' and rule = 'label' and role = 'subtotal';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'esef has % subtotal label rows, not one', n;
  end if;

  update market.segment_note_rule
     set pattern = '(?i)^(total|totaux|totales|total general|total groupe|total du groupe|groupe|gruppen|koncernen|total grupo|totale|totale gruppo|gruppo|consolidated|group|total group|konsolideret|koncern|summa|total consolidado|consolidado|koncernen totalt|yhteensä|(.+ )?group,? total)$'
   where regulator = 'esef' and rule = 'label' and role = 'total';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'esef has % total label rows, not one', n;
  end if;
end $$;

insert into market.segment_note_rule (regulator, rule, pattern, role, priority, note)
values ('esef', 'label',
        '(?i)\b[ée]limin|^(koncern|konsern|konserni)[\s/–-]*(gemensam|gemen|justering|funktion|poster|kost|intern|eliminering|övrig|hallinto|toimin)|\bkoncern[\s-]*gemen|\bkoncernposter\b|justering|avstämning|jämförelse[\s-]*störande|^(unallocated|non-?allocated|ofördelade?|ej fördelade|corporate[ &/]+unallocated|others? \(unallocated\))|^skillnad(er)? (i )?redovisningsprincip|^omklassificering\b|^omräkning\b',
        'adjustment', 104,
        'Nordic group items, reconciliations and any elimination (measured 2026-12-12)')
on conflict (regulator, rule, pattern) do nothing;

do $$
declare
  n integer;
begin
  update market.segment_note_rule
     set pattern = '(?i)^(?!.*\b[ée]limin).*?(?:^(ventes|chiffre d.affaires|revenus?|ingresos|ventas|intäkter|ricavi|omsætning|omsättning) (internes?|intra|inter|interna|interni|intersegment|entre)|^(internal|intersegment|inter-segment|interne|interna|interni|interna intäkter) |intragroupe|intra-groupe|entre segments|entre secteurs|mellan segment|(transactions with|from) other segments|inter-?segment (revenue|sales))'
   where regulator = 'esef' and rule = 'label' and role = 'skip';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'esef has % skip label rows, not one', n;
  end if;

  update market.segment_note_rule
     set pattern = '有形固定資産((及び|および)無形固定資産)?の増加額|^資本的支出$'
   where regulator = 'edinet' and rule = 'label' and role = 'capital_expenditure'
     and pattern = '有形固定資産(及び|および)無形固定資産の増加額|^資本的支出$';
  get diagnostics n = row_count;
  if n <> 1 then
    raise exception 'edinet has % capex label rows of the expected pattern, not one', n;
  end if;
end $$;
