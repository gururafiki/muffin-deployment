-- A EUROPEAN BANK'S TOTAL INCOME IS READ IN A BANK'S REPORT ONLY.
-- `RevenueAndOperatingIncome` is DNB's total income and SCA's and De'Longhi's revenue (measured
-- 2026-12-20): as a plain concept rule it filed both industrials' revenue splits as total income.
-- It may only be a `bank_concept`, and a bank-only rule means nothing without a `bank_signal`.
begin;
do $$
begin
  if exists (select 1 from market.segment_note_rule
              where regulator = 'esef' and rule = 'concept' and role = 'total_income'
                and pattern ~ 'RevenueAndOperatingIncome') then
    raise exception 'RevenueAndOperatingIncome is a plain total-income concept: SCA''s and De''Longhi''s revenue would be filed as total income';
  end if;
  if not exists (select 1 from market.segment_note_rule
                  where regulator = 'esef' and rule = 'bank_concept'
                    and pattern ~ 'RevenueAndOperatingIncome' and role = 'total_income') then
    raise exception 'a bank''s RevenueAndOperatingIncome is not read as its total income';
  end if;
  if not exists (select 1 from market.segment_note_rule
                  where regulator = 'esef' and rule = 'concept' and role = 'revenue'
                    and 'RevenueAndOperatingIncome' ~ pattern) then
    raise exception 'an industrial''s RevenueAndOperatingIncome is not its revenue';
  end if;
  if exists (select 1 from market.segment_note_rule where rule = 'bank_concept')
     and not exists (select 1 from market.segment_note_rule where rule = 'bank_signal') then
    raise exception 'a bank_concept rule with no bank_signal can never apply';
  end if;
  if not exists (select 1 from market.segment_note_rule
                  where regulator = 'esef' and rule = 'bank_signal'
                    and 'InterestRevenueExpense' ~ pattern) then
    raise exception 'net interest income does not mark a bank''s report';
  end if;
  if (select version from market.segment_parser where regulator = 'esef') < 12 then
    raise exception 'ESEF''s reports are not read again with the bank rules';
  end if;
end $$;
rollback;
