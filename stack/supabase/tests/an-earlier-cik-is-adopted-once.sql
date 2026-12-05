-- AN EARLIER CIK IS ADOPTED ONCE, AND ONLY WHEN ITS FIGURES VERIFY IT.
--
-- WHY THIS IS A TEST. The SEC filer lane reads an adopted predecessor's company facts into its
-- successor's history. Two adopted predecessors for one successor would state one period twice;
-- one predecessor adopted by two successors would put one company's history under two; and an
-- adopted row that is not verified is a history adopted on a name match alone, which on
-- 2026-12-05 would have read Norbord's figures into West Fraser (3 of 102 values equal).

\set ON_ERROR_STOP on

begin;

insert into market.sec_predecessor
  (successor_cik, predecessor_cik, succession_date, succession_form, succession_accession,
   shared, agreeing, verified, adopted, source_code)
values
  (2115436, 34088, '2026-07-01', '8-K12B', 'a1', 230, 230, true, true, 'sec-fts'),
  (2115436, 99001, '2026-07-01', '8-K12B', 'a1', 102, 3, false, false, 'sec-fts');

do $$
declare ok boolean;
begin
  -- 1. A second adopted predecessor for the same successor is refused.
  begin
    insert into market.sec_predecessor
      (successor_cik, predecessor_cik, succession_date, succession_form, succession_accession,
       shared, agreeing, verified, adopted, source_code)
    values (2115436, 99002, '2026-07-01', '8-K12B', 'a1', 50, 40, true, true, 'sec-fts');
    raise exception 'a successor took two adopted predecessors: one period would be stated twice';
  exception when unique_violation then null;
  end;

  -- 2. One predecessor adopted by two successors is refused.
  begin
    insert into market.sec_predecessor
      (successor_cik, predecessor_cik, succession_date, succession_form, succession_accession,
       shared, agreeing, verified, adopted, source_code)
    values (99003, 34088, '2026-07-01', '8-K12B', 'a2', 50, 40, true, true, 'sec-fts');
    raise exception 'a predecessor was adopted by two successors: one history under two companies';
  exception when unique_violation then null;
  end;

  -- 3. An adopted row must be verified.
  begin
    insert into market.sec_predecessor
      (successor_cik, predecessor_cik, succession_date, succession_form, succession_accession,
       shared, agreeing, verified, adopted, source_code)
    values (99004, 99005, '2026-07-01', '8-K12B', 'a3', 102, 3, false, true, 'sec-fts');
    raise exception 'an unverified candidate was adopted: a history taken on a name match alone';
  exception when check_violation then null;
  end;

  -- 4. More agreeing values than shared ones is a counting defect, not a measurement.
  begin
    insert into market.sec_predecessor
      (successor_cik, predecessor_cik, succession_date, succession_form, succession_accession,
       shared, agreeing, verified, adopted, source_code)
    values (99006, 99007, '2026-07-01', '8-K12B', 'a4', 10, 11, false, false, 'sec-fts');
    raise exception 'agreeing exceeded shared';
  exception when check_violation then null;
  end;

  -- 5. The rejected candidate stays beside the adopted one, so its numbers stay visible.
  select count(*) = 2 into ok from market.sec_predecessor where successor_cik = 2115436;
  if not ok then raise exception 'a rejected candidate was not kept beside the adopted one'; end if;

  -- 6. The lane's role can write it, and Grafana's can read it.
  if not has_table_privilege('ingest_rw', 'market.sec_predecessor', 'insert,update,delete') then
    raise exception 'ingest_rw cannot write market.sec_predecessor';
  end if;
  if not has_table_privilege('metrics_ro', 'market.sec_predecessor', 'select') then
    raise exception 'metrics_ro cannot read market.sec_predecessor';
  end if;
end $$;

rollback;

\echo 'ok: an earlier CIK is adopted once, by one successor, and only when verified'
