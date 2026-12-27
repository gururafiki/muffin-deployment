#!/usr/bin/env bash
# replay_two_pass.sh <test> <migration file> <fingerprint sql> <mutants dir>
#   the whole of step 3 in one command, run from the repo's root (or a worktree's) on this computer:
#   pass 1 applies everything and regenerates the bundle, which is copied into stack/supabase/schemas/;
#   pass 2 must match it, pass every test, and catch every mutant (*.sql, a changed copy of the migration's
#   functions or views each). About three minutes. Pass 1 may say BUNDLE DIFFERS; pass 2 may not.
# e.g. replay_two_pass.sh stack/supabase/tests/a-x.sql 2026…_x.sql "select md5(pg_get_functiondef('market.x()'::regprocedure))" /tmp/mut
set -u
D=/tmp/claude-replay; M=$4; H=$(dirname "$0")/replay.sh; X=$(mktemp -d)
F='^ok|^tests|CAUGHT|MISSED|FAIL|DIFFERS|CHANGED|APPLY'
run() { { echo "TEST=$1"; echo "NEW=stack/supabase/migrations/$2"; echo "SIG=\"$3\""; cat "$H"; } \
  | timeout 1500 ssh -o ServerAliveInterval=30 muffin 'bash -s' > "$X/out" 2>&1; grep -E "$F" "$X/out" | cut -c1-200; }
sync() { timeout 120 rsync -a --delete stack/supabase/ "muffin:$D/repo/stack/supabase/"; }
timeout 20 ssh muffin "mkdir -p $D/repo/stack $D/repo/.github $D/mut && find $D/mut -type f -delete" || exit 1
sync && timeout 60 rsync -a .github/scripts/ "muffin:$D/repo/.github/scripts/" || exit 1
echo "== pass 1"; run "$1" "$2" "$3"
timeout 60 rsync -a --delete "muffin:$D/extracted/" "$X/extracted/" || exit 1
[ "$(ls "$X/extracted" | wc -l)" -gt 100 ] || { echo "the regenerated bundle is not whole: schemas/ left alone"; exit 1; }
rsync -a --delete "$X/extracted/" stack/supabase/schemas/ && sync || exit 1
timeout 60 rsync -a --include='*.sql' --exclude='*' "$M/" "muffin:$D/mut/" || exit 1
echo "== pass 2"; run "$1" "$2" "$3"; date -u +%T
