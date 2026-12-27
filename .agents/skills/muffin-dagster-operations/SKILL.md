---
name: muffin-dagster-operations
description:
  Use when operating the deployed Dagster ingestion — checking last night's runs, finding why a run
  failed or an automation condition never fired, reading what a partition actually wrote, launching
  a backfill or a one-off materialisation, or recovering after an outage or a roll.
license: GPL-3.0
metadata:
  author: muffin
  version: '1.0.0'
---

# Operate the deployed Dagster

All reads go through the node (`muffin-reach-deployed-services`): the `dagster` database on
`supabase-db`, and GraphQL from inside `muffin_dagster-webserver`. The scripts sit beside this file.
**A run that SUCCEEDED proves nothing about its data. Read the counters and the tables.**

| Thing | Where |
|---|---|
| Services | `muffin_dagster-webserver`, `muffin_dagster-daemon`, `muffin_muffin-ingest` (code location; runs are its child processes) |
| Run storage | database `dagster`: `runs`, `run_tags`, `event_logs`, `asset_daemon_asset_evaluations`, `job_ticks`, `instigators` |
| Raw Parquet | `/var/lib/muffin-ingest/raw/<asset>/<partition>.parquet` in the `muffin_muffin-ingest` container |
| Instance config | `muffin-deployment/stack/dagster/dagster.yaml`: `max_concurrent_runs: 4`, of which two may be tagged `muffin/background` (every floor run, and any `dagster_gql.py` launch with a negative priority), pools `default_limit: 1`, `granularity: op`, `op_granularity_run_buffer: 3` (all since 2026-12-25; the buffer lets a run start while its first step's pool is busy, or single-step `sql` runs never start beside two-step ones): **a pool is held by the step that names it, not by its run**, so a started run may wait between its steps. The PDF readers (`cninfo_segment`, `mops_segment`, `hkex_segment`) hold `pdf`, every other stage 2 `sql`, and all of Yahoo is `yfinance`. `run_monitoring` (since 2026-10-04) ends a run past its `dagster/max_runtime` tag (each job's work plus 30 minutes for waiting, `lib/runtime.py`), six hours on anything without one, fails a run stuck starting for 300 s, and frees a dead run's slots within ~3 minutes (`free_slots_after_run_end_seconds`) |
| Nightly schedules (UTC) | `daily_fx`, `daily_indices` at 00:00 and `nightly_prices` at 00:00 (a run's stage 2 and the next run's downloads overlap since 2026-12-25; the two short lanes carry `dagster/priority: 1` and go first, since 2026-09-25). `nightly_prices` resumes after the last key the previous night asked for (`muffin/sweep_last` on every run); `heartbeat` at :07 hourly (no pool). Symbology: `new_symbols_needed` seeds the grid every 6 h, `symbology_rungs` (code location) requests the rungs, the default sensor adopts. **Nothing prunes** — `prune_dagster_storage` was deleted 2026-09-20 because it destroyed the partition grid the price sweep reads; The day-partitioned price lane (`daily_prices`, `raw_price_bars`, the day `price_bar`) and the `ingest` ledger were deleted 2026-10-04: a symbol the provider rejected alone is a `miss` in `market.identifier_probe` (provider `yfinance`), skipped for 30 days while the security keeps that symbol. |
| Daily company lane (UTC) | `yahoo_companies` at 03:30, since 2026-10-18: a seventh of the universe a day (~1,810 companies) in runs of 100, each resuming after the previous day's last key, `dagster/max_runtime` 3,600 s. Its `dagster/priority` 1 (since 2026-11-04) puts it ahead of the 03:00 stale-miss runs: on 2026-11-05 the day ran 03:30:45–05:05, and every `sql` lane created meanwhile waited until it ended. `derived_security_metrics` runs `derive_security_metrics` and `derive_ttm` at :17 and :47. The stock page's Refresh button launches one partition with `force: true`, `dagster/max_runtime=600` and `muffin/reason=refresh button: <SYMBOL>`. Since 2026-11-21 the job also reads each company's news (`raw_yahoo_news` → `company_news`, Yahoo's RSS feed, one request a company) and parses Yahoo's stored earnings (`yahoo_earnings`, no request); on 2026-11-22 the day ran 03:31–04:58 with both. |
| Morning lanes (UTC) | `nasdaq_earnings_window` at 07:10 (one `nasdaq_day` partition per day from today−7 to today+21; ~2 minutes) and `macro_daily` at 07:40 (one `macro_indicator` partition per enabled series; `new_macro_series` adds a new row's partition). Their checks are WARN: `nasdaq_window_is_current`, `news_is_current`, `macro_series_fresh`. Nasdaq history before the window is an operator backfill of `raw_nasdaq_earnings,nasdaq_earnings`; a day Nasdaq answers `data: null` is an empty day, not a failure. |

## Last night, in order

1. **Runs and waits.** `wait_s` far above a few seconds means queued behind a pool or the four
   run slots. Time spent waiting INSIDE a run, for the next step's slot, is in `run_s`: the event log
   says "waiting for concurrency slots", and `select * from pending_steps` lists who waits for what.
   ```sql
   select left(run_id, 8) run, pipeline_name job, status, backfill_id,
          to_char(create_timestamp, 'MM-DD HH24:MI:SS') created,
          round((start_time - extract(epoch from create_timestamp))::numeric) wait_s,
          round((end_time - start_time)::numeric) run_s
   from runs where create_timestamp > now() - interval '1 day' order by create_timestamp;
   ```
   `start_time`/`end_time` are epoch floats. `create_timestamp` is UTC without a zone.
2. **What each run wrote:** `scripts/run_events.py` (its docstring has the query). **Sum the outcome
   counters against `subjects`.** A gap is a branch that failed to count: on 2026-09-17 the 09-16
   price partition read `answered=5974 empty=586 unasked=0` of 12,017. **Sum once per run:** a
   run's metadata is copied onto every partition's materialization, so summing over all events
   multiplies each run's counters by its width. Take `distinct on (run_id, asset_key)`.
3. **Count the tables per date.** In a `single_run` range, every partition carries the RUN's
   metadata, so a day with no rows reads the same as its neighbours.
   ```sql
   select trade_date, count(*) from market.price_bar where trade_date >= current_date - 7 group by 1 order by 1;
   select as_of, count(*) from market.fx_rate where as_of >= current_date - 7 group by 1 order by 1;
   select as_of, count(*) from market.index_return group by 1 order by 1;
   select as_of, count(*) from market.security_return group by 1 order by 1;
   ```
   A trading day's bars fill over a ROTATION, not in one night: `nightly_prices` extends ~2,500
   securities a night, each to its newest bar, so a date reaches ~11.6k bars about five nights
   later. And at 00:00 UTC Yahoo has no close yet for part of the newest day: 465 of 1,654 on
   2026-10-07, in 28 countries. Stage 2 refuses those, and the next visit's 7-day re-read fills
   them. Judge a night by its runs' counters, not by yesterday's row count.

   **Since 2026-10-10 the night asks Yahoo's chart directly** (`raw_price_chart`), so a security's
   first visit loads its whole history (`plan_never_loaded`), and later visits extend it by a week
   (`plan_extend`). A split since the load reloads it (`reloaded_after_split`), as does a load 90
   days old (`plan_reload_due`). The outcome counters `answered + empty + absent + not_daily +
   unreadable + transport + unasked + not_askable` sum to `requested`. In `price_bar_history`:
   - `labels_changed` counts the securities whose newest bar changed label. It is large on a
     security's first visit, while a guessed label is replaced, and about 0 after.
   - `bars_unlabelled` covers codes `market.currency` lacks (named in `unknown_currencies`) and bars
     before a change of unit or inside a bounce.
   - `retracted` counts bars on dates the documents no longer hold; the first visits remove the
     openbb lane's holiday filler.

   **A short day is often a holiday.** Split it by market (the symbol's suffix) before calling it a
   gap. On 2026-10-09 every Taiwanese and Korean bar was missing, and from 10-05 to 10-07 every
   Shanghai and Shenzhen one.

   Expect ~41 FX rates,
   549 index rows plus 77 sector rows, and `security_return` at the newest trading day — it rebuilds
   itself after `nightly_prices`. Launch it by hand only to recover a night.

   **An FX weekday with no rates is not always a failure.** Since muffin-ingest#111 (2026-10-13),
   `fx_rate` fails a weekday only when every body was produced before the day ended (a stale
   cache). A day Yahoo left out of a fresh body materialises empty and is named in its
   `provider_skipped_days` metadata. Each night also offers the days before its own, insert-only,
   so a day Yahoo fills late arrives the next night by itself (`refilled`): Yahoo filled Monday
   2026-10-12 about 21 hours after it ended.
4. **The company lane (03:30).** Two sets of outcomes, each summing to `requested` together with
   `not_askable` and `limited_out`:
   - `raw_yahoo_summary`: `summary_answered + summary_empty + summary_absent + summary_unreadable +
     summary_transport + summary_not_due + summary_unasked`;
   - `raw_yahoo_statements`: `statements_fetched + statements_partial + statements_failed +
     statements_not_due + statements_skipped + statements_unasked`.

   Expect `throttled 0` and `crumb_rejected 0`. The first day (2026-10-18) read 1,726 answered + 35
   not askable + 1 transport = 1,762. A visit with nothing due asks nothing: the summary is due
   after 7 days, the statements after an earnings date or at 90 days. The checks
   `statements_carry_a_currency` and `fundamental_units_are_conventional` must pass;
   `no_company_is_far_behind_the_rotation` warns until the first rotation completes (2026-10-24).
5. **Where the night's time went.** Read the steps, not the runs: every run also spends ~15 s
   starting up, which `run_s` includes.
   ```sql
   select e.event::json->'dagster_event'->>'step_key' step, count(*),
          round(sum((e.event::json->'dagster_event'->'event_specific_data'->>'duration_ms')::numeric) / 1000) total_s
     from event_logs e join runs r on r.run_id = e.run_id
    where r.pipeline_name = 'nightly_prices' and r.create_timestamp > now() - interval '1 day'
      and e.dagster_event_type = 'STEP_SUCCESS'
    group by 1 order by 1;
   ```
   On 2026-10-11, `raw_price_chart` took 3,635 s: 25 requests a run, 1.4 s apart, so the spacing is
   the bound. `price_bar_history` took 1,503 s, the two checks 556 s, and start-up about 1,540 s
   across 100 runs. Deriving a rate from the night's total instead is how the chart lane's spacing
   ended up at less than half the intended rate.

## Why a run failed

**Start with `scripts/failed_runs.sh [hours]`**, above all after a roll: it groups the failed runs by what they
ran and the error that ended them. A run a restart stopped has no step error. On 2026-12-27, six runs that
failed on a division by zero were taken for restarts for an hour, because they stood among twenty that
were, and every company's figures waited.

`scripts/run_events.py` over the run's `STEP_FAILURE` and `ENGINE_EVENT` rows. The exception is in
`event_specific_data.error`. A run that died before any step (for example, importing definitions)
has it on an `ENGINE_EVENT`. `user_message` is empty.

**A run the monitor ended** shows only `DagsterExecutionInterruptedError` on its step. The reason,
"Exceeded maximum runtime of N seconds", is on the run's `PIPELINE_FAILURE` in
`dagster_event.message`, which the script prints. Raise the job's `dagster/max_runtime` only after
reading why the run took that long.

## Why an automation condition did not fire

The daemon stores an evaluation whenever the result changes:
- `asset_daemon_asset_evaluations`, keyed `asset_key = '["<asset>"]'`, with `num_requested`.
- Print the tree with `scripts/evaluation_tree.py`; the false branch is the reason. For
  `security_return` it was `any_deps_missing: true` (one `price_bar` day and unfilled history keys).
- Sensor ticks: `job_ticks`, with the sensor's name at `tick_body::json->>'job_name'`. `SKIPPED`
  every 30 s is a healthy sensor with nothing to do. An automation sensor requests on its FIRST
  tick and skips while that backfill is in progress, so read the OLDEST tick after a change — the
  newest three all read SKIPPED on a sensor that has just launched 6,984 partitions.
- **No evaluation row at all, for an asset that has a condition, means the daemon never received
  the condition.** A condition containing any Python subclass of `AutomationCondition` is not
  serialisable, so the code location ships the daemon a display snapshot and `None`
  (`external_data.resolve_automation_condition_args`); the UI still shows the condition. Measured
  2026-09-24: the symbology rungs requested nothing over 1,807 ticks. Such an asset must be targeted
  by a `use_user_code_server=True` sensor — here `symbology_rungs`, type `AUTOMATION` — and
  `tests/test_automation_is_evaluable.py` fails the build when one is not.
- **A failed request is "handled".** `since_last_handled` counts `newly_requested() |
  newly_updated() | initial_evaluation()` (`automation_condition.py`, 1.13.22), so the REQUEST
  satisfies it whatever the run then does, and `eager()` never re-requests a partition whose run
  failed. Measured 2026-09-24: two failed ranges of 200 sat unrequested while ~120 later runs
  drained around them. After fixing the cause, backfill the partitions whose upstream is
  materialised and whose own is not — nothing else will.
- **A run left `STARTED` after a roll holds its run slot, and any pool its step had, for ever.** The roll killed its process,
  and run monitoring cannot see that, because `DefaultRunLauncher` does not support worker health
  checks. The roll fails such runs itself since muffin-deployment#387. When it could not — it
  exited early, or could not list them — fail each one inside the webserver container with
  `instance.report_run_failed(instance.get_run_by_id(<id>))`.

## Launch

`scripts/dagster_gql.py`, run inside the webserver container. `--dry-run` prints the variables.

```bash
G='docker exec -i $(docker ps -qf name=muffin_dagster-webserver) python -'
ssh muffin "$G job --name nightly_prices --partitions <security_id>,<security_id> --reason live-subset-<date> --max-runtime 1800" < scripts/dagster_gql.py
ssh muffin "$G job --name yahoo_companies --partitions <security_id> --reason refetch-<why> --max-runtime 600 --op-config raw_yahoo_company.force=true" < scripts/dagster_gql.py
ssh muffin "$G backfill --assets raw_price_chart,price_bar_history --partitions <security_id>,<security_id> --reason recovery-<date>" < scripts/dagster_gql.py
ssh muffin "$G materialize --assets security_return --reason <why>" < scripts/dagster_gql.py
ssh muffin "$G backfill-status --id <backfillId>" < scripts/dagster_gql.py
```

- **`job` runs the real job, one partition a run**, with the job's own checks. **Not with its
  `run_tags`:** a GraphQL launch carries only the tags it sends, and `define_asset_job(run_tags=…)`
  reaches only the runs a schedule or sensor creates. Measured 2026-10-18 on `yahoo_companies`: the
  scheduled runs carry `dagster/max_runtime=1800`, and a GraphQL-launched run carried none. So pass
  `--max-runtime` every time. That is the shape a live tiny subset should take.
- **`--op-config op.key=value` sets run config.** A company-lane run fetches only what is due, so a
  hand launch for a company visited this week asks nothing; `raw_yahoo_company.force=true` refetches
  its summary and statements. For one stock, the Refresh button (`security-refresh`) does the same. `backfill` runs no checks, and `materialize` takes no
  partition. Nothing launched by hand moves the price rotation, which reads only its schedule's runs.
- **A stage-2 replay over files on disk needs its lane's re-parse switch, or it does nothing.**
  `backfill` takes `--op-config` too, and gives it to every run the backfill creates. The SEC filer
  lane's stage 2 parses only filers whose raw was fetched by the same run, so on 2026-11-01 a
  replay of `sec_filing,filer_profile,security_former_name,sec_fiscal_calendar,sec_statement`
  succeeded and reported `filers_unchanged=1`, writing nothing. With
  `--op-config sec_filer_facts.reparse=true` it re-read Equinor's files and replaced its calendar,
  with no SEC request. Read the run's counters before believing a replay.
- **`--max-runtime SECONDS` gives a hand-launched run its own limit.** Without it the monitor
  allows six hours. The monitor checks at its next poll, so a run can overshoot by about two
  minutes: on 2026-10-04 a run with a 30 s limit was cancelled after 104 s.

- **Name the checks you want.** `materialize` runs an asset's checks only when they are listed in
  `--checks asset:check,…`. Without the flag the launch sends an empty check selection, which means
  none: on 2026-10-03 `security_listing` materialized and `listing_covers_legacy` never ran.
- **A newly deployed `eager()` asset does not fire by itself.** The first evaluation counts as
  handled, so `newly_missing` cancels. Materialize it once by hand (measured on `security_listing`
  in Dagster 1.13.22).
- **A backfill relaunch should name only what is missing.** Read
  `instance.get_materialized_partitions(AssetKey(...))` in the webserver container and launch the
  difference.
- **A whole dynamic grid is `--partitions grid:<name>`** (for example `grid:security`, 12,846 keys
  on 2026-11-08). The script reads the keys from the instance, because Linux refuses a single
  argument over 128 KB. A stage-2 replay over every stored document is one such backfill.
- **Name every missing partition.** One day left outside a backfill range kept an `eager()` asset
  blocked.
- **A long backfill yields with `--priority -1`.** The queue dequeues the highest `dagster/priority`
  first, and a GraphQL backfill carries none (0), the same as `nightly_prices` and automation runs.
  So a backfill still queued at 00:00 would interleave with the price night in creation order.
  Scheduled runs carry 0, 1 (companies) or 2 (FX, indices), so −1 runs only in the gaps (used for
  the SEC segment re-read, 2026-11-14).
- **`--exclude first..last` holds back a chunk that fails every time** while the rest of a grid
  drains: the keys from first to last, in grid order, are left out. Keep it aligned to the run
  width, or every chunk after it shifts. On 2026-11-14 one filer's raw file OOM-killed its
  `sec_segment` chunk on every pass until muffin-ingest#177.
- **A price recovery names securities, never dates.** The lane is partitioned by security, and each
  run extends its securities from their own newest bar. A night that stopped early left its last
  asked key in the `muffin/sweep_last` tag; the next night resumes after it by itself.
- **At most four runs at once, and each holds its run slot while its next step waits.** Priority orders
  the queue only. Give a backfill a negative priority: it then carries `muffin/background`, and two
  such runs are the most that start at once. A run launched from the UI carries neither.
- **Do not roll while a long run is in flight.** The roll kills it (`muffin-deploy`) and reports
  it failed; its log names each (`<id>  __ASSET_JOB: STARTED -> FAILURE`). Re-execute what it
  killed with `reexecute --runs <full id>,<full id>`: ALL_STEPS keeps the parent's partition range
  and tags, so a backfill's run counts for its backfill again, and an eager run (which a kill
  leaves "handled") is not left until its upstream next updates.
- **Look for a failed run's child before re-running it.** A retried run keeps its FAILURE status, so a
  backfill whose five failures had been re-queued the day before read as five failures nobody had
  touched, and they were queued twice (2026-12-23). List them with their retries:
  ```sql
  select left(f.run_id, 8), t.value backfill,
         (select string_agg(left(c.run_id, 8) || '=' || c.status, ',') from run_tags p
            join runs c using (run_id) where p.key = 'dagster/parent_run_id' and p.value = f.run_id) retried
    from runs f join run_tags t using (run_id)
   where t.key = 'dagster/backfill' and f.status = 'FAILURE'
     and f.create_timestamp > now() at time zone 'utc' - interval '6 days';
  ```
- **A lane fetched through http-cache** (FX spot) can receive the previous day's body. Check
  `docker service logs muffin_http-cache --since 1h` for `STALE`, and check the table, not the run.

## Before a schedule fires

A schedule that reads state (the price sweep reads its own previous runs) can be checked against
the deployed code before its tick, read-only:

```bash
ssh muffin "$G schedule-dry-run --schedule nightly_prices --at 2026-09-26T00:00:00" < scripts/dagster_gql.py
```

It prints the request count, the run-key range, and every tag with its distinct values. For
`nightly_prices`, expect ~100 requests, one `muffin/sweep_night`, and one `muffin/sweep_last`.

- **It shows the RunRequest's own tags only.** A job's `run_tags` (`dagster/priority` on
  `daily_fx` and `daily_indices`) are merged in when the run is created. Check those on the runs
  themselves, or by importing the definitions in the `muffin_muffin-ingest` container.
- **To check a change before merging it,** exec the new module's source in the webserver container
  and call the schedule with
  `dg.build_schedule_context(instance=dg.DagsterInstance.get(), scheduled_execution_time=…)`. That
  is how muffin-ingest#78 was evaluated against production's run storage before its PR.

## Before a sensor is started

**Count a stopped sensor's first tick before starting it.** Its first tick has no cursor, and a
sensor that treats "never collected" as due can request a whole grid on it, at whatever time the
start or the roll happens. Read-only, and it stores no cursor:

```bash
ssh muffin "$G sensor-dry-run --sensor sec_filers_due" < scripts/dagster_gql.py                # first tick
ssh muffin "$G sensor-dry-run --sensor sec_filers_due --cursor 2026-10-31" < scripts/dagster_gql.py
```

It prints the run count, the next cursor, any partitions added or removed, every tag with its
distinct values, and the leaf entries of each mapping the run configs name.

- **A run count is not a work count when runs cover chunks.** `sec_filers_due` requests one run per
  50-filer chunk holding a due filer, and its 30-day floor is hash-spread, so ~120 filers a day land
  in ~60 chunks whether or not anything else is due. On 2026-11-01, mid-grid, the first tick was 74
  runs for 2,475 never-collected filers plus 129 on the floor; after the grid it is the floor alone,
  in about as many runs. Count the due filers with the module's own rule in the
  `muffin_muffin-ingest` container (`partitions.on_floor`, and the grid less
  `get_materialized_partitions(raw_sec_companyfacts)`).
- The sensor's own log line (`N filers due in M runs`) is not returned by a dry run.

## The segment lanes: drain, read a pass, start a floor

Four regulators, each with its own filer grid: `sec_filer` (shared with the SEC filer lane),
`cninfo_filer`, `dart_filer`, `nse_filer`. Each lane's queue is an asset check:
`every_sec_filing_was_read`, `every_cninfo_report_was_read`, `every_dart_filing_was_read`,
`every_nse_filing_was_read` (metadata `never_read`, `behind_the_parser`).

- **A history or a parser bump drains by backfill, never by the floor.** A floor schedule treats a
  filer never collected as due, so its first tick would ask the whole grid at priority 0, ahead of
  the night. Launch both stages over the grid at priority −1 with a run limit:
  ```bash
  ssh muffin "$G backfill --assets raw_cninfo_filings,cninfo_segment --partitions grid:cninfo_filer --priority -1 --max-runtime 1800 --reason <why>" < scripts/dagster_gql.py
  ```
  **DART runs its stages as separate backfills** (`raw_dart_filings`, pool `dart`; then
  `dart_segment`, pool `sql`), because DART is slow from outside Korea and a run held every pool it
  touched until 2026-12-25. Both stages in one backfill would work now. Run stage 2 once stage 1 has
  nothing unasked.
- **A run's budget is in bytes, so a pass leaves reports unasked.** Read the pass, then launch the
  next while `*_unasked` is non-zero:
  ```bash
  ssh muffin "docker exec -i \$(docker ps -qf name=muffin_dagster-webserver) python - <backfillId>" < scripts/backfill_counters.py
  ```
  CNINFO pass 2 (2026-11-20) read 7,665 reports and left 16,796 of 24,661; DART stage 1 pass 2
  fetched 2,380 archives and left 1,375. Outcome counters sum to their `*_named` or `filings`;
  `failed` must be 0.
- **Split a no-result counter by the population before scaling.** CNINFO pass 1's `no_table` 643 of
  714 was 0 of 562 Shenzhen reports against 61 of 163 Shanghai: the reader could not read half of
  China. After the composition reader, pass 2's was 809 of 7,665.
- **China's PDFs are pruned to 5 GB** by `cninfo_retention` (every 15 minutes) whatever the drain
  fetches (26 GB in pass 2); `cninfo_reports_within_cap` watches it.
- **Start a floor after its drain, with a dry run first** (`schedule-dry-run`, above):
  `nse_filers_floor`'s next ticks were 19 and 16 small runs once all 642 filers were collected.
  Then declare it `RUNNING` in code, or a state reset stops it.
- **A floor visits its whole grid, and that is cheap.** Stage 1 skips a filing list younger than
  29 days (muffin-ingest#197) and still plans the reports the stored list names, so a re-queued
  report is fetched on the next visit. Measured 2026-11-25: DART's ticks read every filer as
  `list_fresh`, named 0 archives and fetched 0 bytes.
- **CNINFO's history walk is op config:** `--op-config raw_cninfo_filings.history_pages=3` asks the
  older search pages, which hold ~8 full reports a filer from 2003-2019. Passes 7 and 8 ran that
  way; FY2006 and earlier mostly read into no table.
- **A re-queue after a reader fix is a one-shot migration, sized from the gate**
  (`dagster-pipeline-local-test`, "Gate a reader change"): re-queue the populations whose reports
  the gate changed, never every report the reader touches. Then drain by backfill as above.
  Since 2026-11-26 each regulator has its own `market.segment_parser` row, and a bump re-queues
  that regulator's WHOLE history. For SEC that is ~148,000 filings, most no longer in raw, and it
  passes `sec_instances_due`'s 2,000 cap, so SEC fixes stay targeted one-shots.

## Replay stage 2 on the stored files

No provider call. It reproduces exactly what a partition's rule saw:

```bash
ssh muffin 'docker exec -i $(docker ps -qf name=muffin_muffin-ingest) python -' <<'PY'
import pyarrow.parquet as pq
rows = pq.read_table("/var/lib/muffin-ingest/raw/raw_index_bars/2026-09-16.parquet").to_pylist()
# …then call the library rule (muffin_ingest.derive.returns, muffin_ingest.facets.prices) on them
PY
```

This is how the NaN close on 2026-09-16 was found: 60 of 61 series ended on a bar whose
`close` was `nan`.

## Check stored request URLs for credentials

Stage 1 stores each document's `url` beside its body, and raw files are kept for good. A keyed
provider redacts its credential parameter in its adapter, as the Yahoo summary does with
`crumb=redacted` (`dagster-ingestion-best-practices`, raw layer). After a keyed provider's first
live run, confirm on the node that nothing slipped through:

```bash
ssh muffin 'docker exec -i $(docker ps -qf name=muffin_muffin-ingest) python -' < scripts/scan_raw_urls.py
```

It reads only the `url` column of every raw file. It flags any `crumb` other than `redacted`, any
credential-named query parameter, and any URL containing the value of a credential variable in the
container. It prints names and counts, never a value. On 2026-10-20 it read 61,588 files and 62,959
URLs in about two minutes at a 134 MB peak, and every one of the 5,176 summary URLs carried
`crumb=redacted`. Run it outside the run windows, because it shares the code-location container's
memory limit with every run.
