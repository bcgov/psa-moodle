#!/usr/bin/env bash
# Per-table CHECKSUM TABLE of legacy's frozen database (replatform runbook §8.3 frozen-checksums, V504, V702).
# Read-only. Taken at `prereturn` (§14.0); compared after any abandoned return, AFTER the consumers are switched back.
#
#   TARGET=galera:<ns>/<pod> [LEGACY_TARGET=<target>] frozen-checksums.sh record  <file>
#   TARGET=galera:<ns>/<pod> [LEGACY_TARGET=<target>] frozen-checksums.sh compare <file>     exit 1 if any table differs
#
# The database is the legacy target's (legacy-target.sh, V1504: legacy's `moodle`, or a Pass C fixture's own), resolved
# in the Galera namespace (LEGACY_TARGET is required there while a fixture exists); DB=<name> overrides it.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/rp-mariadb-target.sh"
. "$HERE/legacy-target.sh"
MODE=${1:?record|compare}
FILE=${2:?file}
if [ -z "${DB:-}" ]; then
  case "${TARGET:-}" in
    galera:?*/?*) gns=${TARGET#galera:}; lt_resolve "${gns%%/*}" ;;
    *) lt_use "${LEGACY_TARGET:-legacy}" ;;
  esac
  DB=$LT_DB
fi
[[ "$DB" =~ ^[a-z][a-z0-9_]{0,63}$ ]] || { echo "not a database name: $DB" >&2; exit 2; }

current() {
  local tables
  tables=$(admin_sql -N -B -e "SELECT CONCAT('\`$DB\`.\`', table_name, '\`') FROM information_schema.tables
                               WHERE table_schema='$DB' AND table_type='BASE TABLE' ORDER BY table_name" | paste -sd, -)
  admin_sql -N -B -e "CHECKSUM TABLE $tables EXTENDED" | sed "s/^$DB\.//" | LC_ALL=C sort
}

case "$MODE" in
  record)
    umask 077; current > "$FILE"
    echo "recorded $(wc -l < "$FILE" | tr -d ' ') tables of $DB in $FILE" ;;
  compare)
    if diff <(LC_ALL=C sort "$FILE") <(current) > "$FILE.diff"; then
      echo "frozen $DB matches the record ($(wc -l < "$FILE" | tr -d ' ') tables)"; rm -f "$FILE.diff"
    else
      echo "FROZEN $DB DIFFERS from the record: $(grep -c '^>' "$FILE.diff") table(s); see $FILE.diff"; exit 1
    fi ;;
  *) echo "record|compare" >&2; exit 2 ;;
esac
