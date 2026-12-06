-- A FILER'S OWN QUALIFIER AXIS READS ONE BASIS, AND SEGMENT GROSS PROFIT IS A TOTAL ONLY FOR A BANK.
--
-- WHY. A qualifier axis narrows a fact to one of several bases the filer states side by side: SAP's
-- `IfrsScenarioAxis` carries actual and constant currency, BAT's carries reported and adjusted,
-- Hexcel's carries sales by the place a product is made and by where the customer is. Left open,
-- the segment parser reads every basis at once and reconciles one against another, so a filer's
-- own qualifier axis must be pinned to the basis the filer REPORTS (the user's decision,
-- 2026-12-06). The standard taxonomies' qualifier axes are deliberately open where their members
-- measure the same thing, and are out of scope here.
--
-- And `GrossProfit` is a bank's total income (Santander) and any other company's gross profit,
-- which is not a total of the company: a row reading it as a segment total must be scoped to SEC's
-- bank industries and must be a fallback, so a bank that places a revenue split keeps it.

\set ON_ERROR_STOP on

do $$
declare
  open_axes text;
  bad_gp    text;
  floor_n   int;
begin
  select count(*) into floor_n from market.segment_axis
   where kind = 'qualifier' and split_part(axis, ':', 1) not in ('us-gaap', 'srt', 'ifrs-full', 'dei');
  if floor_n < 7 then
    raise exception 'fixture: expected the seven adopted filer qualifier axes, found %', floor_n;
  end if;
  select string_agg(axis, ', ' order by axis) into open_axes from market.segment_axis
   where kind = 'qualifier' and split_part(axis, ':', 1) not in ('us-gaap', 'srt', 'ifrs-full', 'dei')
     and required_member is null;
  if open_axes is not null then
    raise exception 'filer qualifier axes left open read every basis at once: %', open_axes;
  end if;

  select count(*) into floor_n from market.segment_total_concept
   where concept = 'GrossProfit' and metric_code = 'total_income';
  if floor_n < 1 then
    raise exception 'fixture: Santander''s GrossProfit total-income row is missing';
  end if;
  select string_agg(regulator || ' ' || coalesce(sic_from::text, 'any') || '-' || coalesce(sic_to::text, 'any')
                    || case when fallback then '' else ' (not a fallback)' end, ', ')
    into bad_gp
    from market.segment_total_concept
   where concept = 'GrossProfit'
     and (sic_from is null or sic_to is null or sic_from < 6000 or sic_to > 6299 or not fallback);
  if bad_gp is not null then
    raise exception 'GrossProfit is read as a segment total outside the banks, or ahead of revenue: %', bad_gp;
  end if;
end $$;
