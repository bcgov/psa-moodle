#!/usr/bin/env bash
# Load a checked return dump into `moodle_bailout` through a restricted account (replatform runbook §8.3 Return, RB13,
# E5, §14.3). CHANGES THE TARGET DATABASE SERVER: each run is an approved E5 step. Guarded by return-guard.sh (V1501).
# The names here are legacy's; a return into a Pass C fixture uses the fixture's own return database and import account
# (its legacy target, bound in the return's record: legacy-target.sh, V1504).
#
#   RETURN_ID=<id> TARGET=galera:<ns>/<pod> bailout-import.sh <dump.sql.gz>   import: a new attempt
#   RETURN_ID=<id> TARGET=galera:<ns>/<pod> bailout-import.sh --abort          recover an interrupted or failed attempt
#
# Import:
#   1. bailout-dump-check.sh must accept the dump, and it must be this return's dump (bound by SHA-256 at the first
#      attempt; a different dump is a different return).
#   2. The guard's fresh proof (import): nothing committed or handed over; `moodle_bailout` and the import account don't
#      exist; no privilege applies to the name; nothing in the namespace names it; legacy fenced and drained.
#   3. CREATE DATABASE (never IF NOT EXISTS) with this attempt's tag, state `loading`; the account `moodle_bailout_import`
#      with privileges on `moodle_bailout`.* ONLY.
#   4. Load the dump as that account, with `moodle_bailout` as the default database.
#   5. The tag set to `loaded`; the account dropped.
# Abort: drops the import account and `moodle_bailout` only if the guard proves (abort) that it is this return's latest
#   attempt, tagged `loading` or `loaded`, never handed over, and unused: no consumer, connection, privilege other than
#   the import account's, terminating pod, or unfenced legacy. A handed-over return is undone by legacy-cleanup.sh.
#   The frozen `moodle` is never touched.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/rp-mariadb-target.sh"
. "$HERE/return-guard.sh"
rg_load
read -r att nonce < <(rg_attempt)

if [ "${1:-}" = "--abort" ]; then
  rg_has committed && rg_die "return $RETURN_ID was committed: $RG_DB is legacy's live database"
  rg_has handover-started && rg_die "return $RETURN_ID was handed over: undo it with legacy-cleanup.sh, not --abort"
  tag=$(rg_tag) || rg_die "could not read the database server"
  target_rm /tmp/rp-import.cnf || true   # an interrupted load can leave the account's client file behind
  if [ "$tag" = absent ]; then
    rg_import_account_idle_drop || rg_die "$RG_DB is absent, but the import account could not be proven idle and dropped"
    rg_event "aborted attempt=$att: $RG_DB absent; import account dropped if it existed"
    echo "nothing to drop: $RG_DB does not exist; the import account is gone"; exit 0
  fi
  rg_prove_disuse abort || rg_die "NOT PROVEN: $RG_DB is left exactly as it is"
  rg_drop "${tag#present }" || rg_die "the drop failed, or $RG_DB's tag changed after the proof: nothing more is done"
  rg_event "aborted attempt=$att: import account and $RG_DB dropped"
  echo "aborted attempt $att: $RG_DB and the import account dropped; the frozen $RG_FROZEN_DB is untouched"; exit 0
fi

DUMP=${1:?dump.sql.gz}
"$HERE/bailout-dump-check.sh" "$DUMP" | tail -3
SUM=$(shasum -a 256 "$DUMP" | cut -d' ' -f1)
rg_bind_dump "$SUM"
rg_prove_disuse import || rg_die "NOT PROVEN: nothing was created"

att=$((att + 1)); nonce=$(openssl rand -hex 8)
rg_event "attempt n=$att nonce=$nonce creating"
admin_sql <<SQL || rg_die "could not create $RG_DB (attempt $att): see the error above"
CREATE DATABASE \`$RG_DB\` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci
  COMMENT 'psa-return id=$RETURN_ID attempt=$att nonce=$nonce state=loading';
SQL
rg_event "created attempt=$att"
PW=$(openssl rand -hex 24)
admin_sql <<SQL || rg_die "could not create the import account (attempt $att): recover with --abort"
CREATE USER '$RG_IMPORT_USER'@'%' IDENTIFIED BY '$PW';
GRANT ALL PRIVILEGES ON \`$RG_DB\`.* TO '$RG_IMPORT_USER'@'%';
SQL
echo "created $RG_DB (attempt $att, tagged loading) and $RG_IMPORT_USER (privileges on $RG_DB.* only)"

printf '[client]\nuser=%s\npassword=%s\n' "$RG_IMPORT_USER" "$PW" | put_file /tmp/rp-import.cnf
# Also when the load is interrupted (Ctrl-C, a lost connection): the client file goes, and the journal says so. Set A
# drill 4 (2026-12-01) interrupted a load and found the journal silent about it; the tag and --abort were right anyway.
start=$SECONDS; phase=loading
trap 'target_rm /tmp/rp-import.cnf >/dev/null 2>&1 || true
  [ "$phase" != loading ] || rg_event "interrupted attempt=$att during the load after $((SECONDS - start)) s: recover with --abort"' EXIT
if gzip -dc "$DUMP" | target_mariadb --defaults-extra-file=/tmp/rp-import.cnf --database="$RG_DB"; then
  phase=loaded
  target_rm /tmp/rp-import.cnf
else
  phase=failed
  target_rm /tmp/rp-import.cnf
  rg_event "load-failed attempt=$att seconds=$((SECONDS - start))"
  rg_die "LOAD FAILED after $((SECONDS - start)) s (attempt $att): recover with --abort"
fi
rg_set_tag loaded "$att" "$nonce" || rg_die "loaded, but the tag could not be set to loaded: recover with --abort"
admin_sql -e "DROP USER IF EXISTS '$RG_IMPORT_USER'@'%'"
tables=$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '$RG_DB'")
rg_event "loaded attempt=$att seconds=$((SECONDS - start)) tables=$tables"
echo "attempt $att loaded in $((SECONDS - start)) s: $RG_DB has $tables tables, tagged loaded; import account dropped"
