#!/usr/bin/env bash
# Per-table CHECKSUM TABLE of legacy's frozen database (replatform runbook §8.3 frozen-checksums, V504, V702).
# Read-only. Taken at `prereturn` (§14.0); compared after any abandoned return, AFTER the consumers are switched back.
#
#   TARGET=galera:<ns>/<pod> [LEGACY_TARGET=<target>] frozen-checksums.sh record  <file>
#   TARGET=galera:<ns>/<pod> [LEGACY_TARGET=<target>] frozen-checksums.sh compare <file>     exit 1 if any table differs
#   Exit 2: a read that stayed short or failed after 3 tries (nothing recorded, nothing compared): never a pass.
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

# One complete read into $1: the query must succeed and return exactly one checksum line per base table, or the read is
# retried (3 tries). Over `oc exec` a large result can arrive cut short with no error (2026-12-07, prod's fixture: 529 of
# 716 lines), which a plain diff would report as a change, and which a record would keep as a silently partial baseline.
current() {
  local out=$1 tables n try
  for try in 1 2 3; do
    if tables=$(set -o pipefail; admin_sql -N -B -e "SELECT CONCAT('\`$DB\`.\`', table_name, '\`') FROM information_schema.tables
                                 WHERE table_schema='$DB' AND table_type='BASE TABLE' ORDER BY table_name" | paste -sd, -) \
       && [ -n "$tables" ] \
       && n=$(printf '%s\n' "$tables" | tr ',' '\n' | wc -l | tr -d ' ') \
       && (set -o pipefail; admin_sql -N -B -e "CHECKSUM TABLE $tables EXTENDED" | sed "s/^$DB\.//" | LC_ALL=C sort) > "$out" \
       && [ "$(wc -l < "$out" | tr -d ' ')" = "$n" ] \
       && ! awk -F'\t' 'NF != 2 || $2 == "NULL" {bad=1} END {exit !bad}' "$out"; then
      return 0
    fi
    echo "short or failed read of $DB (try $try: $(wc -l < "$out" 2>/dev/null | tr -d ' ') of ${n:-?} tables)" >&2
    sleep 5
  done
  return 1
}

case "$MODE" in
  record)
    umask 077
    current "$FILE.tmp" || { rm -f "$FILE.tmp"; echo "SHORT READ: could not read every table of $DB; nothing recorded" >&2; exit 2; }
    mv "$FILE.tmp" "$FILE"
    echo "recorded $(wc -l < "$FILE" | tr -d ' ') tables of $DB in $FILE" ;;
  compare)
    umask 077
    current "$FILE.now" || { rm -f "$FILE.now"; echo "SHORT READ: could not read every table of $DB; not compared (not a difference)" >&2; exit 2; }
    if diff <(LC_ALL=C sort "$FILE") "$FILE.now" > "$FILE.diff"; then
      echo "frozen $DB matches the record ($(wc -l < "$FILE" | tr -d ' ') tables)"; rm -f "$FILE.diff" "$FILE.now"
    else
      echo "FROZEN $DB DIFFERS from the record: $(grep -c '^>' "$FILE.diff") table(s) changed or added, $(grep -c '^<' "$FILE.diff") changed or gone; see $FILE.diff"
      rm -f "$FILE.now"; exit 1
    fi ;;
  *) echo "record|compare" >&2; exit 2 ;;
esac
