-- AN EARLIER CIK IS RECORDED WITH THE FIGURES THAT VERIFY IT.
--
-- WHY. A company that re-registers files under a new CIK from then on, and its history stays under
-- the old one. Measured 2026-12-05: 250 of the SEC grid's filers have filed a successor-issuer form
-- (8-K12B or 8-K12G3), and 130 of them had no annual report under their own CIK before it, 90 since
-- XBRL began in 2010. ExxonMobil's new holding company (2115436) has filed one 10-Q, so the lane
-- holds no SEC statement for Exxon at all, while the old CIK (34088) holds 2006 to 2026-Q1.
-- Alphabet, Disney, BlackRock, Broadcom, Medtronic and Eaton are in the same position.
--
-- HOW AN EARLIER CIK IS FOUND (the user's decision, 2026-12-05). The successor files its 8-K12B
-- alone and names the predecessor only by a defined term ("successor issuer to Old Disney"); the
-- predecessor's own deregistration (Form 15 or 25, within a month) names it by CIK, and SEC's
-- full-text search lists those by form and date. A candidate is VERIFIED by figures: of the values
-- both CIKs' company facts state for periods ending before the succession, at least 20 are shared
-- and at least 30% are equal. Wrong candidates measured 0.00 to 0.07; genuine ones 0.32 to 1.00,
-- mostly above 0.81 (Disney 1,159 of 1,179, ExxonMobil 230 of 230). Where two verify, the one with
-- more equal values is ADOPTED and the other stays here, verified and unused.
--
-- A ROW PER CANDIDATE CHECKED, rejected ones included, so a refusal and its numbers stay visible
-- and a re-check can be compared with the last. Written by the SEC filer lane (`sec_predecessor`);
-- the filer lane then reads an adopted predecessor's documents into its successor's history.

insert into market.data_source (code, name)
values ('sec-fts', 'SEC EDGAR full-text search')
on conflict (code) do nothing;

create table if not exists market.sec_predecessor (
    successor_cik        bigint not null,
    predecessor_cik      bigint not null check (predecessor_cik <> successor_cik),
    -- The successor's first successor-issuer filing: the date the predecessor's history ends.
    succession_date      date not null,
    succession_form      text not null,
    succession_accession text not null,
    predecessor_name     text,
    -- Values both CIKs state (concept, unit, start, end) for periods ending before the succession.
    shared               integer not null check (shared >= 0),
    agreeing             integer not null check (agreeing >= 0 and agreeing <= shared),
    verified             boolean not null,
    adopted              boolean not null,
    source_code          text not null references market.data_source (code),
    checked_at           timestamptz not null default now(),
    primary key (successor_cik, predecessor_cik),
    check (verified or not adopted)
);

comment on table market.sec_predecessor is
  'Each candidate earlier CIK checked for a successor issuer, with the figures that decided it. '
  'adopted = the verified candidate with the most equal values; the filer lane reads its documents '
  'into the successor''s history for periods ending before succession_date.';

-- ONE PREDECESSOR PER SUCCESSOR, AND ONE SUCCESSOR PER PREDECESSOR. A history read into two
-- companies, or two histories read into one, would state one period twice.
create unique index if not exists sec_predecessor_one_adopted_per_successor
    on market.sec_predecessor (successor_cik) where adopted;
create unique index if not exists sec_predecessor_adopted_once
    on market.sec_predecessor (predecessor_cik) where adopted;

-- Reachability, the convention every `market` table follows.
grant select, insert, update, delete on market.sec_predecessor to service_role, ingest_rw;
grant select on market.sec_predecessor to anon, authenticated, metrics_ro;

alter table market.sec_predecessor enable row level security;
drop policy if exists sec_predecessor_public_read on market.sec_predecessor;
create policy sec_predecessor_public_read on market.sec_predecessor for select using (true);
