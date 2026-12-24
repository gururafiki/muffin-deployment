#!/usr/bin/env bash
# Mutations of a migration that writes ROWS (a control table, a re-queue), each in its own database.
#
# replay.sh applies every mutant to one database and restores it with the real migration, which works
# where the migration REPLACES an object. A row a mutant inserted stays behind, so every later mutant
# reads CAUGHT for the first one's row (2026-12-24: four of six). Here the database is built up to the
# migrations under test, copied per mutant, and dropped. The mutant also stands in the migration's
# place on disk, because a re-queue's test runs the file again with \i (that alone hid four mutants).
#
# Usage: on the node, after the rsync of ../SKILL.md, with NEW="<migration>.sql <migration>.sql" (the
# migrations under test, by file name, in order) set above this script. Each mutant is
# /tmp/claude-replay/mut/<name>@<migration>.sql@<test>.sql: a whole mutated copy of that migration,
# judged by that test.
set -uo pipefail
C=claude-replay-pg
docker rm -fv $C >/dev/null 2>&1 || true
docker run -d --name $C -e POSTGRES_PASSWORD=postgres -v /tmp/claude-replay/repo:/repo:ro -v /tmp/claude-replay/mut:/mut:ro postgres:17-alpine >/dev/null
for i in $(seq 1 60); do
  docker exec -e PGPASSWORD=postgres $C psql -h localhost -U postgres -q -c "create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;" >/dev/null 2>&1 && break
  sleep 1
done
X() { docker exec -e PGPASSWORD=postgres -e NEW="$NEW" -w /work $C sh -c "$1" < /dev/null; }
docker exec $C cp -r /repo /work
P='psql -h localhost -U postgres -q -v ON_ERROR_STOP=1'
X "for pass in 1 2; do for f in \$(ls stack/supabase/migrations-legacy/*.sql | sort); do $P --single-transaction -f \$f > /tmp/o 2>&1 || { echo LEGACY FAIL \$f; grep -m1 ERROR /tmp/o; exit 1; }; done; done
for f in \$(ls stack/supabase/migrations/*.sql | grep -v _baseline.sql | sort); do case \" \$NEW \" in *\" \$(basename \$f) \"*) continue;; esac; $P --single-transaction -f \$f > /tmp/o 2>&1 || { echo MIGRATION FAIL \$f; cat /tmp/o; exit 1; }; done; echo 'ok every migration but the ones under test'" || exit 1
run() { # <database> <mutant file or ''> <migration it replaces> <test>
  X "M=stack/supabase/migrations; [ -z '$2' ] || cp /mut/'$2' \$M/$3
     psql -h localhost -U postgres -d template1 -q -c 'create database $1 template postgres'; r=0
     for f in \$NEW; do $P -d $1 --single-transaction -f \$M/\$f > /tmp/m 2>&1 || { r=2; grep -m1 ERROR /tmp/m; break; }; done
     [ \$r = 2 ] || { $P -d $1 -f stack/supabase/tests/$4 > /tmp/t 2>&1; r=\$?; grep -m1 -E 'ERROR|EXCEPTION|(got|want):' /tmp/t | cut -c1-240; [ \$r = 0 ] || r=3; }
     psql -h localhost -U postgres -d template1 -q -c 'drop database $1'
     [ -z '$2' ] || cp /repo/\$M/$3 \$M/$3; exit \$r"
}
for t in $(ls /tmp/claude-replay/mut | sed 's/.*@//' | sort -u); do
  out=$(run clean "" none "$t") && echo "ok the real migrations pass $t" || echo "CLEAN RUN FAILS $t: $out"
done
n=0
for f in /tmp/claude-replay/mut/*@*@*.sql; do
  b=$(basename "$f"); n=$((n + 1)); m=${b#*@}; t=${m#*@}; m=${m%@*}
  out=$(run "m$n" "$b" "$m" "$t"); case $? in 0) echo "MISSED  ${b%%@*}";; 2) echo "MUTATION DID NOT APPLY  ${b%%@*}: $out";; *) echo "CAUGHT  ${b%%@*}: $out";; esac
done
docker rm -fv $C >/dev/null
