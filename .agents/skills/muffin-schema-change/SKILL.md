---
name: muffin-schema-change
description:
  Use when changing a view, function or table in muffin-deployment's market schema — writing the
  migration, regenerating the schemas/ bundle, proving the guard test by mutation, validating the
  new definition against production's rows in a rolled-back transaction, and re-measuring anon
  latency after the deploy. Also the way to replay quality.yml's migrations job on the node when
  Docker here is wedged.
---

# Change the market schema

Done this way four times on 2026-10-17 (muffin-deployment#437, #439, #440, #441) and twice on
2026-10-18 (#443, #446). Each step below caught something the step before it could not.

## 1. The migration

`stack/supabase/migrations/<yyyymmddhhmmss>_<a_sentence_saying_what_is_now_true>.sql`.

- **Start from the CURRENT definition**, which is `stack/supabase/schemas/<nnnn>-<object>.sql`
  (the last definer wins), never from the migration that introduced the object.
- **The header says why, with numbers measured on production**, then the fix and its guard.
- **`create or replace` keeps the grants only while the columns stay the same or are appended.** A
  function keeps its ACL always (so a grant in a re-run can only add). A view whose columns change
  must be dropped, which loses its ACL: re-issue the grants from `relacl`, never from a list.
- **A table a lane writes needs a row in `market.worker_writes()` and its grant, in the same
  migration.** The ingest worker is denied by default since 2026-12-19: `market` grants `ingest_rw`
  no write on a new table. Redefine the function from its current file
  (`schemas/<nnnn>-worker_writes.sql`) with the table added, then `grant insert, update, delete on
  market.<table> to ingest_rw`. A control table the lanes only read gets no row.
  `the-worker-writes-only-the-tables-its-lanes-write.sql` fails on a writable table missing from
  the list, and on a listed one the worker cannot write.
- **A data repair runs once:** post-baseline migrations are applied by version. Re-queue work
  explicitly (for example, delete the affected `ttm_derivation` rows) rather than relying on a
  backlog view to notice.

## 2. The guard test

`stack/supabase/tests/<a-sentence>.sql`, inside `begin; … rollback;`, raising with a message that
names the defect.

- **The fixture must make the candidate rules disagree.** Give the two sources different values, put
  the high-priority source's date before the other in one period and after it in another, and add
  the tie case. A fixture where the right rule and the wrong one give the same answer certifies
  nothing.
- **Assert a floor as well as the rule.** For example, "the read touched at least the target's own
  rows", so a walk that finds nothing cannot pass.
- **When timing cannot fail on a fixture, count the work.** Sum `Actual Rows × Loops` over the
  relation's nodes in `EXPLAIN (ANALYZE, FORMAT JSON)` (strict `$.**`). Sort the target's id last, so
  no plan can stop early and look narrow.
- **After inserting securities, `refresh materialized view market.symbol_security`.** `now()` is
  transaction time.

## 3. Replay on the node, with mutations

Local Docker has been wedged since 2026-10-04, so the replay runs on the node. It builds
`postgres:17-alpine` the way `quality.yml` does: legacy migrations twice, the migrations after the
baseline, extract the bundle and diff it, apply the bundle and re-extract, then every test. Then,
for each `/mut/*.sql`: apply it, print `SIG`, run `TEST` (it must be CAUGHT), and restore with `NEW`.

```bash
D=/tmp/claude-replay
timeout 60 ssh muffin "rm -rf $D && mkdir -p $D/repo/stack $D/repo/.github $D/mut"   # one level only
timeout 120 rsync -a --delete stack/supabase/ muffin:$D/repo/stack/supabase/
timeout 60 rsync -a .github/scripts/ muffin:$D/repo/.github/scripts/
timeout 60 rsync -a <dir of mutated copies of the migration>/ muffin:$D/mut/
{ echo "TEST=stack/supabase/tests/<test>.sql"
  echo "NEW=stack/supabase/migrations/<migration>.sql"
  echo "SIG=\"select md5(pg_get_viewdef('market.<view>'::regclass))\""   # or pg_get_functiondef
  cat .agents/skills/muffin-schema-change/scripts/replay.sh
} | timeout 1500 ssh -o ServerAliveInterval=30 muffin 'bash -s' 2>&1 \
  | grep -E '^ok|^tests|CAUGHT|MISSED|FAIL|DIFFERS|CHANGED'
```

**Both passes in one command:** `scripts/replay_two_pass.sh <test> <migration file> <fingerprint sql> <mutants dir>`
(2026-12-27, three migrations in an hour). It does the block above, copies the regenerated bundle between
the passes, and prints both results; about three minutes with seven mutations.

Run it in the background. **The `timeout` and
the keepalive are what make it fail rather than hang** if this machine sleeps: without them, a
replay and a rolled-back production check sat for five hours on 2026-10-18 with nothing running on
the node.

- **The first pass reports `BUNDLE DIFFERS`, and your test fails inside the full test loop.** The
  bundle step re-applied the stale `schemas/` file. Copy the regenerated file and run again:
  `scp muffin:$D/extracted/<nnnn>-<object>.sql stack/supabase/schemas/`. On the second pass,
  "bundle matches", "applying the bundle changes nothing" and every test passing are all required.
- **Every mutation must be CAUGHT with a different `SIG`.** An identical SIG means the mutation never
  applied, and its "caught" proves nothing. Make the mutations realistic: the old definition, the
  rule half-applied, the tie broken the other way.
- **Read the clean run before any mutation result.** If the guard fails on the unmutated migration,
  every mutant is "CAUGHT" by the same failure. On 2026-11-14 all seven mutants of the half-year
  one-shot read CAUGHT while the clean test failed on `boolean::text`, which renders `false`, not
  `f`.
- **A test that runs its migration with `\i` needs `scripts/replay_filemut.sh`.** `replay.sh`
  applies each mutant on its own and then runs the test, but the test re-reads the migration file
  from the repo, so the mutant never reaches it (a data repair guarded by `market.one_shot` is the
  usual case). The variant copies each mutant OVER the migration in a writable copy of the repo and
  prints its md5 as the SIG. Read the error each mutant was caught by: a mutant that fails for a
  reason of its own (a leftover temp table, a syntax error) proves nothing.

- **A migration that writes ROWS (a control table, a re-queue) is replayed with
  `scripts/replay_rows.sh`.** `replay.sh` runs every mutant in one database, and a row a mutant
  inserted outlives the restore: on 2026-12-24 four of six read CAUGHT for the first one's row, and
  only `RESTORE FAILED` on the last line said so. This script gives each mutant its own copy of the
  database, built up to the migrations under test, and puts the mutant in the file's place too, so a
  test that runs the migration with `\i` meets it. Name each mutant
  `mut/<name>@<migration>.sql@<test>.sql` and set `NEW="<migration>.sql …"`. About three minutes for
  eleven mutants.

## 4. Validate on production's rows, rolled back

Install the new definition under a temporary name inside `begin; … rollback;`:
- a view as `create temporary view x_new as <definition>`;
- a function as `market.<name>_check`.

Then:
- **Compare row for row with the live object** for real symbols, AAPL, MSFT, 005930.KS, SAP.DE,
  7203.T, VOD.L and NVDA among them, using `except all` both ways. **Read the rows that changed,
  never the count.** This found the IFRS opening balances SEC dates the day after a year end, which
  no fixture had.
- **Time the app's own reads** (the probes in `.github/scripts/check_anon_read_latency.py`), best of
  3, old against new. Pair each timing with its own statement: a parser that took the row counts
  for times reported identical figures.
- **A read-only session cannot create a temporary table.** Use a `materialized` CTE.

## 5. Ship and re-measure

PR → the 11 checks (compare with a known-good PR) → merge → `deploy.yml`.

After the deploy:
- confirm `supabase_migrations.schema_migrations` lists the new version;
- confirm `docker inspect … State.StartedAt` on the three Dagster services is unchanged
  (`muffin-deploy`);
- once `pgrep -fc '[m]uffin-db-backup.sh'` reads 0, run
  `BASE=https://supabase.<domain> ANON=<anon key> python3 .github/scripts/check_anon_read_latency.py`;
- read the served rows for the cases that motivated the change.

## Traps, each met on 2026-10-17 or 10-18

| Symptom | Cause |
|---|---|
| The first file of the legacy set fails at random | The image's init runs a temporary server on the socket. Wait on `psql -h localhost`, which only the real server answers |
| `rsync: mkdir … failed` | rsync creates only the last path component |
| The rest of a script silently vanishes | `docker exec -i` inside `ssh … 'bash -s'` eats the script's stdin; use `< /dev/null` where the SQL is in `-c` |
| `zsh: =====: not found` | zsh expands a word starting with `=`; never `echo =====` |
| `set -- $q` loops over one word | zsh does not word-split; use a function |
| A remote command prints nothing for hours, and the node runs nothing | this machine slept and the ssh connection died silently; `timeout` plus `-o ServerAliveInterval=30` |
| `\gset` stops the script with no row printed | an unnamed column (`?column?`) is not a variable name; alias every column it sets |
| A before/after read of a serving view times out in the rolled-back check | a join from a temp table cannot carry the symbol filter into the view's window; read each symbol with a constant |
| A diff shows no `diff` header lines | busybox `diff` prints none; grep `+++` |
| `unterminated quoted string` in psql | an apostrophe in an `\echo` |
| `MUTATION DID NOT APPLY`, and its fingerprint equals the restored one | the mutated view selects a column its `GROUP BY` lacks, so `create or replace` fails; add the column to the `GROUP BY` too (met 2026-10-18, #446) |
| A DATA migration's mutants read MISSED, and the restore fails | a mutant applied on top of a database the real migration already changed cannot undo it (the version is already raised, the new row already there), and the next mutant's row outlives the restore. Give a data migration a guard that sets the state before it inside its own transaction and runs the file with `\i` (repo-relative), and replay it with `replay_filemut.sh` (met 2026-11-27, EDINET's total label) |
| A data or grant mutation is "caught" for the wrong reason, or the final restore fails | re-applying a migration does not undo a mutation: `on conflict do nothing` keeps an added or rewritten row, and `add column if not exists` keeps a dropped constraint dropped. Write a restore that deletes first, then `\i`s the migrations, and put it outside the mutation glob: `NEW=/mut/restore/restore.sql` (met 2026-10-28) |
| A test reading a view your migration drops passes on the first pass and fails on the second | the bundle step re-applies the stale `schemas/` file, which recreates the view; grep `tests/` for any object you drop, and always run the second pass (met 2026-10-25, #466) |
