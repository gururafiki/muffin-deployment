-- BRAZIL'S SEGMENT NOTE IS READ BY RULE (Phase 6c, chosen by the user on 2026-12-25).
--
-- WHY. On 2026-12-25, 127 of the 143 Brazilian lines held (`.SA`) had no regulator that gives their
-- segments: only 16 also file with the SEC. CVM, the securities regulator, publishes every listed
-- company's yearly statements (DFP) as open data, with no key, under the Open Database License. One
-- file holds the accounts under a fixed chart of accounts, in XML, and the notes as PDFs. So the
-- company's revenue is the filing's own tagged figure, and only the segment tables are read from the
-- PDF: muffin-ingest's `br_note` rebuilds them from the positions of their words and holds each one to
-- that figure. Spec: umbrella docs/specs/2026-12-25-brazil-segments.md.
--
-- WHAT THIS ADDS, none of it enabled:
--   - `data_source` `cvm`, the provider every filing and segment row of the lane names;
--   - `disclosure_source` `cvm`, keyed by CVM's six-digit company code, DISABLED: coverage counts only
--     an enabled source, and the lane reads a tiny subset live first;
--   - `filing_form` (`cvm`, `DFP`), an axis of each kind under taxonomy `cvm`, `segment_parser`
--     (`cvm`, 1) and `disclosure_coverage` (`cvm`, `BR`);
--   - the reader's vocabulary (muffin-ingest `tests/unit/cvm_note_rules.py` mirrors these rows);
--   - place names as geography members, with their countries;
--   - `filer_ticker`, for the companies whose ticker the regulator's own register does not state.
--     CVM's register (FCA) names the company of 122 of the 126 lines that are companies. The other
--     four wrote something else in its ticker field (`ADR`, `000000`, `4030`, `25585`). A match on the
--     name would be a guess, so each is a row, entered by hand.
-- Idempotent. Guarded by tests/brazil-s-segment-note-is-read-by-rule.sql.

insert into market.data_source (code, name, priority)
values ('cvm', 'CVM (Brazil) — yearly statements (DFP), Open Database License', 200)
on conflict (code) do nothing;

insert into market.disclosure_source (code, name, identifier_label, enabled, priority, note)
values ('cvm', 'CVM (Brazil)', 'cvm_code', false, 50,
        'Measured VIABLE 2026-12-25 through the yearly statements (DFP): the accounts are XML under a '
        'fixed chart of accounts, and the segment note is a table in the PDF beside them. Two open lists, '
        'one of companies and one of filings, both a file a year from 2010. The licence is ODbL: the '
        'source is named wherever its data is shown, and a published database derived from it carries '
        'the same licence. Tables set as pictures are not read. Enabled once the lane is live.')
on conflict (code) do nothing;

insert into market.filing_form (source_code, form_code, is_annual, carries_segments, kind)
values ('cvm', 'DFP', true, true, 'accounts')
on conflict (source_code, form_code) do nothing;

insert into market.segment_axis (taxonomy, axis, kind, priority)
values ('cvm', 'cvm:segments', 'business', 90),
       ('cvm', 'cvm:products', 'product', 100),
       ('cvm', 'cvm:geography', 'geography', 50)
on conflict do nothing;

insert into market.segment_parser (regulator, version)
values ('cvm', 1)
on conflict (regulator) do nothing;

insert into market.disclosure_coverage (source_code, country_iso2)
values ('cvm', 'BR')
on conflict do nothing;

-- The vocabulary. Python reads these patterns, so `\b` is a word boundary here; Postgres reads it as
-- a backspace.
insert into market.segment_note_rule (regulator, rule, pattern, role, priority) values
  ('cvm', 'concept', '^Revenue$', 'revenue', 70),
  ('cvm', 'concept', '^TotalIncome$', 'total_income', 60),
  ('cvm', 'concept', '^SegmentResult$', 'operating_income', 50),
  ('cvm', 'concept', '^SegmentAssets$', 'total_assets', 40),
  ('cvm', 'concept', '^CapitalExpenditure$', 'capital_expenditure', 30),
  ('cvm', 'concept', '^Depreciation$', 'depreciation', 20),
  ('cvm', 'concept', '^NonCurrentAssets$', 'long_lived_assets', 10),
  ('cvm', 'heading', '(?i)^controladora$', 'skip', 50),
  ('cvm', 'heading', '(?i)principais\s+clientes|clientes?\s+(?:relevantes|individua)|concentra[çc][ãa]o\s+de\s+(?:clientes|receita|cr[ée]dito)|obriga[çc][õo]es\s+de\s+(?:desempenho|performance)|momento\s+do\s+reconhecimento', 'skip', 40),
  ('cvm', 'heading', '(?i)geogr[áa]fic|por\s+(?:regi[ãa]o|regi[õo]es|pa[íi]s|pa[íi]ses|localidade|localiza[çc][ãa]o|mercado)|mercados?\s+(?:interno|externo)', 'geography', 30),
  ('cvm', 'heading', '(?i)(?:por|tipos?\s+de|linhas?\s+de|principais)\s+(?:produtos?|servi[çc]os?|categorias?|natureza)|desagrega[çc][ãa]o|receita\s+(?:operacional\s+)?(?:l[íi]quida|bruta|de\s+vendas)|composi[çc][ãa]o\s+da\s+receita', 'product', 20),
  ('cvm', 'heading', '(?i)segment|unidades?\s+de\s+neg[óo]cio|[áa]reas?\s+de\s+neg[óo]cio|linhas?\s+de\s+neg[óo]cio|divis(?:[ãa]o|[õo]es)\s+(?:operaciona|de\s+neg)', 'business', 10),
  ('cvm', 'label', '(?i)^[\u2013\u2014-]?\s*(?:d[oa]s\s+quais|sendo|inclu(?:i|indo))\b', 'subset', 130),
  ('cvm', 'label', '(?i)^(?:controladora\b.*|(?:banco|companhia|empresa)\s+individual|individual|banco\s+m[úu]ltiplo)$', 'skip', 125),
  ('cvm', 'label', '(?i)^opera[çc][õo]es\s+(?:em\s+continuidade|continuadas)$|^receita\s+(?:operacional\s+)?bruta|^margem\b|%', 'skip', 120),
  ('cvm', 'label', '(?i)^(?:n[ãa]o\s+)?circulantes?$|^(?:curto|longo)\s+prazo$|^(?:at[ée]|acima\s+de|de)\s+\d+.*\b(?:dias|meses|anos?)$', 'skip', 118),
  ('cvm', 'label', '(?i)^(?:(?:transa[çc][õo]es|opera[çc][õo]es|vendas|receitas?)\s+)?(?:(?:entre|inter)[\s-]*segmentos)(?:\s*/.*)?$', 'adjustment', 115),
  ('cvm', 'label', '(?i)^(?!.*elimina).*(?:\b(?:inter|intra)-?\s?(?:segmentos?|companhias?|grupo|company)\b|\bentre\s+(?:os\s+)?segmentos\b)|^partes\s+relacionadas$', 'skip', 110),
  ('cvm', 'label', '(?i)^(?:total\s+(?:d[eo]s?\s+)?segmentos?(?:\s+(?:operacionais|report[áa]veis|divulg[áa]veis))?|sub-?\s?total(?:\s+(?:d[eo]s?\s+)?segmentos?)?|total\s+(?:report[áa]vel|gerencial|combinado)|(?:consolidado|dre|resultado)\s+gerencial|gerencial)$', 'subtotal', 100),
  ('cvm', 'label', '(?i)^(?:(?:total\s+)?(?:do\s+)?consolidado(?:\s+(?:ifrs|cont[áa]bil|total))?|total(?:\s+(?:geral|consolidado|do\s+grupo|cont[áa]bil))?|grupo|saldo\s+consolidado|(?:dre\s+)?cont[áa]bil(?:\s+(?:ifrs|consolidado))?|ifrs(?:\s+consolidado)?)$', 'total', 90),
  ('cvm', 'label', '(?i)^(?:\(\s*[-\u2013]\s*\)\s*)?(?:(?:pis|cofins|icms|iss(?:qn)?|ipi|inss|cprb|cde|proinfa)\b|(?:impostos?|tributos?|dedu[çc][õo]es|devolu[çc][õo]es|abatimentos|descontos)\b|encargos?\s+(?:setoriais|regulat\w+|do\s+consumidor)|(?:programa\s+de\s+)?pesquisa\s+e\s+desenvolvimento|quotas?\s+(?:para|de)\b|taxa\s+de\s+fiscaliza|conta\s+de\s+desenvolvimento\s+energ)', 'skip', 85),
  ('cvm', 'label', '(?i)\belim(?:inad[oa]s?|ina[çc]\w*)?\b|^desconsolida[çc]|^opera[çc][õo]es\s+descontinuadas|^empresas?\s+(?:proporciona|controladas?\s+em\s+conjunto)|^(?:ajustes?|reconcilia[çc][ãa]o|reclassifica[çc][õo]es|n[ãa]o\s+(?:alocad|distribu[íi])\w*|outros\s+ajustes)\b|\bn[ãa]o\s+alocad\w*', 'adjustment', 80),
  ('cvm', 'label', '(?i)^(?:(?:total\s+(?:d[ae]s?\s+)?)?receitas?(?:\s+(?:operacional|operacionais|l[íi]quidas?|consolidadas?|externas?))*(?:\s+(?:de|das|com|para|por)\s+(?:vendas?|clientes|bens|servi[çc]os?\b(?!\s+e\s+tarifas)|contratos?|terceiros|segmentos?)[^%]*)?|vendas(?:\s+(?:l[íi]quidas?|externas?|totais|a\s+terceiros))*|(?:receitas?\s+)?(?:de\s+)?clientes\s+externos|faturamento(?:\s+l[íi]quido)?|terceiros)$', 'revenue', 70),
  ('cvm', 'label', '(?i)^receitas?\s+d[ae]\s+intermedia[çc][ãa]o\s+financeira$', 'revenue', 65),
  ('cvm', 'label', '(?i)^(?:produto\s+banc[áa]rio|total\s+d(?:e|as)\s+receitas(?:\s+operacionais)?|receitas?\s+tota(?:l|is))$', 'total_income', 60),
  ('cvm', 'label', '(?i)^(?:(?:resultado|lucro)(?:\s*/?\s*\(?preju[íi]zo\)?)?\s+(?:operacional|antes\s+do\s+resultado\s+financeiro.*|antes\s+das\s+receitas.*)(?:\s+(?:antes|por|do)\s+.*)?|ebit)$', 'operating_income', 50),
  ('cvm', 'label', '(?i)^(?:(?:total\s+(?:d[eo]s?\s+)?)?ativos?(?:\s+(?:tota(?:l|is)|identific[áa]veis|consolidados?|operacionais|por\s+segmentos?|d[eo]s?\s+segmentos?.*))?)$', 'total_assets', 40),
  ('cvm', 'label', '(?i)^(?:capex|adi[çc][õo]es\s+(?:ao|de|em|no)\b.*(?:imobilizado|intang[íi]vel|n[ãa]o\s+circulante).*|investimentos?\s+(?:em|no|de)\s+(?:imobilizado|capital|ativo).*)$', 'capital_expenditure', 30),
  ('cvm', 'label', '(?i)^deprecia[çc][ãa]o(?:\s*[,/e]?\s*(?:e\s+)?amortiza[çc][ãa]o)?(?:\s*[,/]?\s*(?:e\s+)?exaust[ãa]o)?(?:\s+do\s+.*)?$|^deprecia[çc][õo]es\b.*$', 'depreciation', 20),
  ('cvm', 'label', '(?i)^ativos?\s+n[ãa]o\s+circulantes?.*$', 'long_lived_assets', 10),
  ('cvm', 'member', '(?i)^(?:(?:mercado\s+)?(?:brasil|brasileiro|exterior|interno|externo|dom[ée]stico|internacional)|no\s+(?:brasil|exterior|pa[íi]s))$', 'geography', 30),
  ('cvm', 'member', '(?i)^(?:(?:outros|demais)\s+pa[íi]ses|am[ée]rica(?:s|\s+(?:do\s+(?:norte|sul)|latina|central))?.*|europa.*|[áa]sia.*|[áa]frica.*|oceania.*|oriente\s+m[ée]dio.*|norte|nordeste|sul|sudeste|centro-?\s?oeste)$', 'geography', 20),
  ('cvm', 'member', '(?i)^(?:argentina|chile|m[ée]xico|col[ôo]mbia|peru|uruguai|paraguai|bol[íi]via|equador|venezuela|estados\s+unidos.*|eua|canad[áa]|china|jap[ãa]o|coreia.*|[íi]ndia|alemanha|fran[çc]a|it[áa]lia|espanha|portugal|holanda|pa[íi]ses\s+baixos|reino\s+unido|su[íi][çc]a|[áa]ustria|turquia|singapura|[áa]frica\s+do\s+sul|angola|panam[áa]|s[ãa]o\s+paulo|rio\s+de\s+janeiro|minas\s+gerais|paran[áa]|santa\s+catarina|rio\s+grande\s+do\s+sul|bahia|pernambuco|cear[áa])$', 'geography', 10)
on conflict (regulator, rule, pattern) do update
   set role = excluded.role, priority = excluded.priority;

-- Place names as Brazil's reports write them. LITERAL ROWS, not a match on `market.countries`: a
-- member that names a place on a business axis takes the place's kind, so each spelling is meant.
insert into market.segment_member (member_code, kind, country_iso2, label) values
  ('cvm:Brasil', 'geography', 'BR', 'Brazil'),
  ('cvm:No Brasil', 'geography', 'BR', 'Brazil'),
  ('cvm:Mercado interno', 'geography', 'BR', 'Brazil'),
  ('cvm:Mercado Interno', 'geography', 'BR', 'Brazil'),
  ('cvm:Mercado brasileiro', 'geography', 'BR', 'Brazil'),
  ('cvm:Argentina', 'geography', 'AR', 'Argentina'),
  ('cvm:Chile', 'geography', 'CL', 'Chile'),
  ('cvm:México', 'geography', 'MX', 'Mexico'),
  ('cvm:Colômbia', 'geography', 'CO', 'Colombia'),
  ('cvm:Peru', 'geography', 'PE', 'Peru'),
  ('cvm:Uruguai', 'geography', 'UY', 'Uruguay'),
  ('cvm:Paraguai', 'geography', 'PY', 'Paraguay'),
  ('cvm:Bolívia', 'geography', 'BO', 'Bolivia'),
  ('cvm:Equador', 'geography', 'EC', 'Ecuador'),
  ('cvm:Venezuela', 'geography', 'VE', 'Venezuela'),
  ('cvm:Estados Unidos', 'geography', 'US', 'United States'),
  ('cvm:Estados Unidos da América', 'geography', 'US', 'United States'),
  ('cvm:EUA', 'geography', 'US', 'United States'),
  ('cvm:Canadá', 'geography', 'CA', 'Canada'),
  ('cvm:China', 'geography', 'CN', 'China'),
  ('cvm:Japão', 'geography', 'JP', 'Japan'),
  ('cvm:Coreia do Sul', 'geography', 'KR', 'South Korea'),
  ('cvm:Índia', 'geography', 'IN', 'India'),
  ('cvm:Alemanha', 'geography', 'DE', 'Germany'),
  ('cvm:França', 'geography', 'FR', 'France'),
  ('cvm:Itália', 'geography', 'IT', 'Italy'),
  ('cvm:Espanha', 'geography', 'ES', 'Spain'),
  ('cvm:Portugal', 'geography', 'PT', 'Portugal'),
  ('cvm:Holanda', 'geography', 'NL', 'Netherlands'),
  ('cvm:Países Baixos', 'geography', 'NL', 'Netherlands'),
  ('cvm:Reino Unido', 'geography', 'GB', 'United Kingdom'),
  ('cvm:Suíça', 'geography', 'CH', 'Switzerland'),
  ('cvm:Turquia', 'geography', 'TR', 'Turkey'),
  ('cvm:Rússia', 'geography', 'RU', 'Russia'),
  ('cvm:Austrália', 'geography', 'AU', 'Australia'),
  ('cvm:África do Sul', 'geography', 'ZA', 'South Africa'),
  ('cvm:Arábia Saudita', 'geography', 'SA', 'Saudi Arabia'),
  ('cvm:Emirados Árabes Unidos', 'geography', 'AE', 'United Arab Emirates'),
  ('cvm:Angola', 'geography', 'AO', 'Angola'),
  ('cvm:Moçambique', 'geography', 'MZ', 'Mozambique'),
  ('cvm:Mercado externo', 'geography', null, 'Outside Brazil'),
  ('cvm:Mercado Externo', 'geography', null, 'Outside Brazil'),
  ('cvm:Exterior', 'geography', null, 'Outside Brazil'),
  ('cvm:No exterior', 'geography', null, 'Outside Brazil'),
  ('cvm:América do Norte', 'geography', null, 'North America'),
  ('cvm:América do Sul', 'geography', null, 'South America'),
  ('cvm:América Latina', 'geography', null, 'Latin America'),
  ('cvm:América Central', 'geography', null, 'Central America'),
  ('cvm:Américas', 'geography', null, 'Americas'),
  ('cvm:Europa', 'geography', null, 'Europe'),
  ('cvm:Ásia', 'geography', null, 'Asia'),
  ('cvm:Ásia-Pacífico', 'geography', null, 'Asia Pacific'),
  ('cvm:África', 'geography', null, 'Africa'),
  ('cvm:Oceania', 'geography', null, 'Oceania'),
  ('cvm:Oriente Médio', 'geography', null, 'Middle East'),
  ('cvm:Outros países', 'geography', null, 'Other countries'),
  ('cvm:Demais países', 'geography', null, 'Other countries'),
  ('cvm:Norte', 'geography', null, 'North (Brazil)'),
  ('cvm:Nordeste', 'geography', null, 'Northeast (Brazil)'),
  ('cvm:Sul', 'geography', null, 'South (Brazil)'),
  ('cvm:Sudeste', 'geography', null, 'Southeast (Brazil)'),
  ('cvm:Centro-Oeste', 'geography', null, 'Central-West (Brazil)'),
  ('cvm:Centro Oeste', 'geography', null, 'Central-West (Brazil)')
on conflict (member_code) do nothing;

-- ── A ticker the regulator's register does not state ───────────────────────────────────────────

create table if not exists market.filer_ticker (
  regulator text not null references market.disclosure_source (code),
  ticker text not null,
  filer_id text not null,
  note text,
  as_of timestamptz not null default now(),
  primary key (regulator, ticker)
);

comment on table market.filer_ticker is
  'The regulator''s own company code for a ticker its register does not state, entered by hand. '
  'Read before the register, so a row here wins.';

grant select on market.filer_ticker to service_role, ingest_rw, anon, authenticated, metrics_ro;
grant insert, update, delete on market.filer_ticker to service_role;
-- A control table: the worker reads it, and by default may write no table (since 2026-12-19).
alter table market.filer_ticker enable row level security;
drop policy if exists filer_ticker_read on market.filer_ticker;
create policy filer_ticker_read on market.filer_ticker for select using (true);

insert into market.filer_ticker (regulator, ticker, filer_id, note) values
  ('cvm', 'BPAC11', '022616', 'Banco BTG Pactual: its register entry reads 000000'),
  ('cvm', 'CSNA3', '004030', 'Companhia Siderúrgica Nacional: its register entry reads 4030'),
  ('cvm', 'CMIN3', '025585', 'CSN Mineração: its register entry reads 25585'),
  ('cvm', 'MBRF3', '020788', 'MBRF (Marfrig, merged with BRF in 2025): its register entry reads ADR')
on conflict (regulator, ticker) do nothing;
