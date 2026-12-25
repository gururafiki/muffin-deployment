-- A COMPANY WITH NO LINE AT HOME IS PRICED WHERE IT TRADES. Decided by the user 2026-10-25 (umbrella
-- docs/deferred/2026-10-05-what-the-dead-symbol-repair-cannot-reach.md, option 3).
--
-- WHY. The symbology ladder takes a company's line on its own country's venues, and nothing else. A
-- company with no line there falls back to its US ticker, which for one that is not listed in the US
-- is an over-the-counter line that hardly trades. Measured 2026-12-25: 109 companies worth $4.3tn
-- are shown and priced that way, and OpenFIGI's stored answers name a real line for 102 of them.
--   - 68 are the Hong Kong shares of Chinese companies, ICBC and PetroChina among them. China's
--     venues are Shanghai and Shenzhen, and an H-share trades in neither. Average daily value in
--     Hong Kong over the last month: $316 m for China Construction Bank, $20 m and up for the rest
--     of the large ones.
--   - Airbus is Dutch and trades in Paris ($214 m a day); argenx in Brussels, Campari in Milan.
--   - Four countries had no venue at all, so none of their 37 companies was ever priced at home:
--     Czechia, Hungary, Iceland and Romania.
--
-- WHAT.
--   1. `market.abroad_venue`: the venues a company with no line at home is priced on, best first. The
--      ladder reads it (muffin-ingest, `symbology.pick_line_abroad`) after the home venues. `foreign_
--      lines` is the pattern of tickers that are only the venue's own copies of foreign companies'
--      lines: London's `0QLD` is Swissquote, Milan's `1FRE` is Fresenius, and neither trades there.
--   2. Prague, Budapest, Iceland and Bucharest become venues, under the code OpenFIGI gives the
--      country's own market. Adding a venue is a row: the directory sweeps it by itself.
--   3. The Icelandic krona and the Romanian leu become currencies, so their bars can be labelled and
--      their exchange rates fetched.
--
-- Zurich is left out on purpose. It copies foreign lines under their own tickers, and OpenFIGI's
-- answer for Teva names only the Swiss copy of a company that trades in New York.
--
-- Nothing is re-priced by this file. The ladder's stage 2 re-reads its stored answers, and a live
-- home symbol is never replaced.
--
-- Guard: tests/a-company-with-no-line-at-home-is-priced-abroad.sql.

insert into market.exchange (exch_code, country_iso2, suffix, preference, enabled, notes, promotion_tier)
select v.exch_code, v.country, v.suffix, 1, true, v.notes, 3
  from (values
    ('CP', 'CZ', '.PR', 'Prague Stock Exchange'),
    ('HB', 'HU', '.BD', 'Budapest Stock Exchange'),
    ('IR', 'IS', '.IC', 'Nasdaq Iceland'),
    ('RO', 'RO', '.RO', 'Bucharest Stock Exchange')
  ) v(exch_code, country, suffix, notes)
 -- A rebuilt database learns its countries from a file; without the country there is no venue.
 where exists (select 1 from market.countries c where c.iso2 = v.country)
on conflict (exch_code) do nothing;

insert into market.currency (code, name)
values ('ISK', 'Icelandic Krona'), ('RON', 'Romanian Leu')
on conflict (code) do nothing;

create table if not exists market.abroad_venue (
  exch_code     text primary key references market.exchange (exch_code),
  preference    smallint not null unique check (preference > 0),
  foreign_lines text check (foreign_lines <> ''),
  reason        text not null
);

comment on table market.abroad_venue is
  'Where a company with no line on its own country''s venues is priced, best first. Read by the '
  'symbology ladder after market.exchange. foreign_lines matches the tickers a venue gives to its '
  'own copies of foreign lines, which are never taken. Decided 2026-10-25.';

insert into market.abroad_venue (exch_code, preference, foreign_lines, reason)
select v.exch_code, v.preference, v.foreign_lines, v.reason
  from (values
    ('HK', 1,  null,               'H-shares, and companies incorporated offshore.'),
    ('FP', 2,  null,               'Dutch and Luxembourg holding companies: Airbus, STMicroelectronics.'),
    ('BB', 3,  null,               'argenx.'),
    ('PL', 4,  null,               'EDP Renovaveis.'),
    ('IM', 5,  '^1[A-Z]',          'Campari, Iveco, Brembo. `1AIR` is Milan''s copy of Airbus.'),
    ('SM', 6,  null,               'Madrid.'),
    ('LN', 7,  '^0[0-9A-Z]{3}$',   'Irish and other foreign companies: DCC, Plus500, Coca-Cola HBC. `0QLD` is London''s copy of Swissquote.'),
    ('SJ', 8,  null,               'Reinet.'),
    ('NA', 9,  null,               'Allfunds, Ferrari Group.'),
    ('AT', 10, null,               'Xero.'),
    ('SS', 11, null,               'Verisure.'),
    ('GY', 12, null,               'Redcare Pharmacy, Kontron. Last: Frankfurt copies most of Europe''s lines.')
  ) v(exch_code, preference, foreign_lines, reason)
 where exists (select 1 from market.exchange e where e.exch_code = v.exch_code)
on conflict (exch_code) do nothing;

grant select, insert, update, delete on market.abroad_venue to service_role;
grant select on market.abroad_venue to ingest_rw, anon, authenticated;

alter table market.abroad_venue enable row level security;
drop policy if exists abroad_venue_public_read on market.abroad_venue;
create policy abroad_venue_public_read on market.abroad_venue for select using (true);
