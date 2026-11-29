-- The retired task ledger's schema stays gone (20261129010000). A migration that recreates
-- `ingest` would bring back a write path the price lane no longer reads.
begin;
do $$
begin
  if to_regnamespace('ingest') is not null then
    raise exception 'the ingest schema exists again: the retired ledger has a write path back';
  end if;
  raise notice 'ok: the ingest schema is gone';
end $$;
rollback;
