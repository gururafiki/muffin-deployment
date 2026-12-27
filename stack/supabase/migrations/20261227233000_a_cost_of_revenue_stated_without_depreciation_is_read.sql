-- A cost of revenue stated without its depreciation is read, where no other is.
--
-- About 150 filers give their cost of revenue as "exclusive of depreciation and amortization" and under
-- that name alone: software, pipelines, services. Their pages showed no cost of revenue and no gross
-- profit. It ranks below the two names of the full cost.
--
-- MEASURED on 2,700 filers' stored answers: of the 363 yearly figures it would add that Yahoo also
-- states, 260 are Yahoo's. Most of the others are short of it by the depreciation Yahoo adds back.

insert into market.xbrl_fact_concept (metric_code, taxonomy, concept, priority, unit) values
  ('cost_of_revenue', 'us-gaap', 'CostOfGoodsAndServiceExcludingDepreciationDepletionAndAmortization', 80, 'USD')
on conflict (metric_code, taxonomy, concept) do update
  set priority = excluded.priority, unit = excluded.unit;
