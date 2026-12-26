-- Brazil's segment note is read by rule (migration 20261226100000).
--
-- The vocabulary itself is proven in muffin-ingest, against the mirror these rows copy
-- (`tests/unit/cvm_note_rules.py`, eighteen captured reports). Here: the rows exist where the lane reads
-- them, coverage is Brazil's alone, the hand-entered tickers are readable and not the worker's to
-- change, and the labels each a past misread keep their role. Python reads the patterns, so `\b` is
-- translated to Postgres's `\y` to test them.

\set ON_ERROR_STOP on

begin;

create function pg_temp.role_of(a_rule text, a_text text) returns text language sql as $$
  select role from market.segment_note_rule
   where regulator = 'cvm' and rule = a_rule and a_text ~ replace(pattern, '\b', '\y')
   order by priority desc limit 1
$$;

do $$
declare
  probe record;
begin
  if not exists (select 1 from market.data_source where code = 'cvm') then
    raise exception 'cvm must be a data_source: every CVM filing and segment row names it';
  end if;
  if not exists (select 1 from market.segment_parser where regulator = 'cvm') then
    raise exception 'cvm has no parser version: its queue would compare against NULL';
  end if;
  if not exists (select 1 from market.filing_form
                  where source_code = 'cvm' and form_code = 'DFP' and is_annual and carries_segments) then
    raise exception 'the DFP must be an annual form that carries segments';
  end if;
  if (select string_agg(kind, ',' order by kind) from market.segment_axis where taxonomy = 'cvm')
     is distinct from 'business,geography,product' then
    raise exception 'cvm needs one axis of each kind, or security_segment_current drops its rows';
  end if;
  if (select string_agg(country_iso2, ',') from market.disclosure_coverage where source_code = 'cvm')
     is distinct from 'BR' then
    raise exception 'cvm covers Brazil and nothing else';
  end if;
  if (select enabled from market.disclosure_source where code = 'cvm') is distinct from true then
    raise exception 'cvm is a live source since 2026-12-26 and must be enabled';
  end if;
  -- THE LICENCE IS PART OF THE DECISION: the source must be named wherever its data is shown.
  if (select note from market.disclosure_source where code = 'cvm') not like '%ODbL%' then
    raise exception 'the cvm source must state its licence';
  end if;
  -- Without a metric for the statement's own figures, no split has anything to add up to.
  if pg_temp.role_of('concept', 'Revenue') is distinct from 'revenue'
     or pg_temp.role_of('concept', 'TotalIncome') is distinct from 'total_income' then
    raise exception 'the income statement''s Revenue and TotalIncome must name their metrics';
  end if;

  for probe in
    select * from (values
      ('label', 'Receita líquida', 'revenue'),
      ('label', 'Receita operacional líquida', 'revenue'),
      ('label', 'Receita líquida de vendas', 'revenue'),
      -- Before taxes and returns: larger than the statement's revenue, and its lines add up too.
      ('label', 'Receita operacional bruta', 'skip'),
      ('label', 'Receitas entre segmentos', 'adjustment'),
      ('label', 'Intersegmentos', 'adjustment'),
      ('label', 'Eliminações', 'adjustment'),
      ('label', 'Corp/ Elim', 'adjustment'),
      ('label', 'Operações inter segmentos / combinação de negócios', 'adjustment'),
      -- Taxes on sales are no kind of sale, though a list of sales less them comes to the revenue.
      ('label', 'PIS e COFINS', 'skip'),
      ('label', '(-) ICMS', 'skip'),
      ('label', 'Encargos setoriais', 'skip'),
      -- Two columns of when a debt falls due are no split of a bank's income (Santander, 2017).
      ('label', 'Longo prazo', 'skip'),
      ('label', 'Consolidado', 'total'),
      ('label', 'Total dos segmentos', 'subtotal'),
      -- The company's own accounts, set beside the group's.
      ('label', 'Controladora: Energia', 'skip'),
      ('label', 'Resultado operacional', 'operating_income'),
      ('label', 'Lucro antes do resultado financeiro', 'operating_income'),
      ('label', 'Energia', null),
      ('label', 'Outros segmentos', null),
      ('heading', 'Informações por segmento', 'business'),
      ('heading', 'Informações geográficas', 'geography'),
      ('heading', 'Receita líquida por produto', 'product'),
      ('heading', 'Principais clientes', 'skip'),
      ('member', 'Mercado interno', 'geography'),
      ('member', 'América do Norte', 'geography'),
      ('member', 'Energia', null)
    ) as p (a_rule, a_text, expected)
  loop
    if pg_temp.role_of(probe.a_rule, probe.a_text) is distinct from probe.expected then
      raise exception 'the cvm % "%" reads as %, not %', probe.a_rule, probe.a_text,
        coalesce(pg_temp.role_of(probe.a_rule, probe.a_text), 'nothing'),
        coalesce(probe.expected, 'nothing');
    end if;
  end loop;

  if (select country_iso2 from market.segment_member where member_code = 'cvm:Mercado interno')
     is distinct from 'BR' then
    raise exception 'the home market of a Brazilian company is Brazil';
  end if;
  if exists (select 1 from market.segment_member
              where member_code in ('cvm:Exterior', 'cvm:Sul') and country_iso2 is not null) then
    raise exception '`Exterior` is everywhere else and `Sul` a region of Brazil: neither is a country';
  end if;

  if (select filer_id from market.filer_ticker where regulator = 'cvm' and ticker = 'CSNA3')
     is distinct from '004030' then
    raise exception 'CSNA3 is company 004030, and nothing but this row says so';
  end if;
  if exists (select 1 from market.filer_ticker where regulator = 'cvm' and filer_id !~ '^\d{6}$') then
    raise exception 'a CVM code has six digits, zeros included, or it matches no filing';
  end if;
  if not has_table_privilege('ingest_rw', 'market.filer_ticker', 'select')
     or has_table_privilege('ingest_rw', 'market.filer_ticker', 'insert')
     or has_table_privilege('ingest_rw', 'market.filer_ticker', 'update') then
    raise exception 'ingest_rw reads filer_ticker and may not write it';
  end if;
  -- The lane writes these four tables, and the worker holds no other write (2026-12-19).
  if exists (select 1 from unnest(array['security_filer', 'security_filing', 'security_segment',
                                        'segment_note_table']) t
              where not has_table_privilege('ingest_rw', 'market.' || t, 'insert')) then
    raise exception 'ingest_rw cannot write a table the cvm lane writes';
  end if;
end $$;

rollback;
