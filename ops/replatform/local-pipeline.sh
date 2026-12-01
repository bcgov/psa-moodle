#!/usr/bin/env bash
# Local conversions (runbook §8.3 local-pipeline.sh, §8.4 steps 1, 2 and 5):
#   forward, legacy MariaDB -> Postgres, and reverse, Postgres -> a fresh MariaDB `moodle_bailout` (D3).
#
# Runs entirely on the laptop, on a Podman network created with --internal (no internet).
# Data, code copies, logs and outputs stay in an owner-only work folder (S9); nothing goes to git.
#
#   local-pipeline.sh <env> <step>
#     env:  prod | test | dev
#     step: start-mariadb | load (DUMP=<file.sql.gz>) | prepare-code | schema-check | clean-source | e7-uninstall |
#           normalise-nulls | version-check | start-postgres | migrate | counts | dump | reverse | reverse-counts |
#           load-pg (DUMP=<new stack pg_dump -Fc>) | reverse-version-check (LEGACY_NS=<ns>; LEGACY_TARGET=<fixture> in Pass C) |
#           all (prepare-code through dump)
#
# Expects (made by the operator, see the runbook):
#   - container rp-mariadb-<env> on network replatform-local, with the environment's dump loaded into `moodle`;
#   - the exact legacy code tree in $CODE_SRC (default ~/Moodle/private-backups/legacy-code-20261125/<env>/html);
#   - the conversion image localhost/psa-moodle-convert:dev (ops/replatform/Containerfile.convert).
set -euo pipefail

ENV_NAME=${1:?env (prod|test|dev)}
STEP=${2:?step}
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$HOME/Moodle/private-backups/replatform-local-20261125}
CODE_SRC=${CODE_SRC:-$HOME/Moodle/private-backups/legacy-code-20261125/$ENV_NAME/html}
CODE=$WORK/code-$ENV_NAME
SCRATCH=$WORK/dataroot-$ENV_NAME
LOGS=$WORK/logs
NET=replatform-local
MARIA=rp-mariadb-$ENV_NAME
RETURN=rp-mariadb-$ENV_NAME-return
PG=rp-postgres-$ENV_NAME
IMAGE=localhost/psa-moodle-convert:dev
PASS=$(cat "$WORK/.dbpass")
umask 077
mkdir -p "$LOGS" "$SCRATCH"

log() { printf '%s [%s %s] %s\n' "$(date -u +%FT%TZ)" "$ENV_NAME" "$STEP" "$*" | tee -a "$LOGS/pipeline-$ENV_NAME.log" >&2; }
# No -i: an exec that reads stdin would swallow the input of any surrounding `while read` loop.
maria() { podman exec "$MARIA" mariadb -uroot -p"$PASS" -N -B moodle "$@"; }

pg() { podman exec "$PG" psql -U moodle -d moodle -AtF $'\t' "$@"; }

start_maria_container() { # name, database
  podman rm -f "$1" >/dev/null 2>&1 || true
  podman volume rm -f "$1" >/dev/null 2>&1 || true
  podman run -d --name "$1" --network "$NET" --platform linux/arm64 -v "$1:/var/lib/mysql" \
    -e MARIADB_ROOT_PASSWORD="$PASS" -e MARIADB_DATABASE="$2" docker.io/library/mariadb:10.6.20 \
    --character-set-server=utf8mb4 --collation-server=utf8mb4_unicode_ci --max-allowed-packet=1G \
    --innodb-buffer-pool-size="${MARIA_BUFFER:-1G}" --innodb-log-file-size=512M \
    --innodb-flush-log-at-trx-commit=2 --skip-log-bin >/dev/null
  # The entrypoint runs a temporary server first; wait for the real one to accept the root password.
  for _ in $(seq 1 90); do
    podman exec "$1" mariadb -uroot -p"$PASS" -N -e "select 1" >/dev/null 2>&1 && return 0; sleep 2
  done
  log "MariaDB $1 did not start"; exit 1
}

# Per-table exact row counts, sorted, as "table<TAB>count" (prefix stripped).
counts_maria() { # container, database
  local tables q
  tables=$(podman exec "$1" mariadb -uroot -p"$PASS" -N -B -e \
    "select table_name from information_schema.tables where table_schema='$2' order by 1")
  q=$(echo "$tables" | awk '{printf "%sSELECT \x27%s\x27, COUNT(*) FROM `%s`", (NR>1?" UNION ALL ":""), $1, $1}')
  podman exec "$1" mariadb -uroot -p"$PASS" -N -B "$2" -e "$q" | sort
}
counts_pg() {
  local q
  # Moodle's tables only: a Crunchy dump also brings pg_stat_statements' views into public (Pass B run 2).
  q=$(pg -c "select substr(table_name,5) from information_schema.tables where table_schema='public' and table_type='BASE TABLE' and table_name like 'mdl\\_%' order by 1" \
      | awk '{printf "%sSELECT \x27%s\x27, COUNT(*) FROM mdl_%s", (NR>1?" UNION ALL ":""), $1, $1}')
  pg -c "$q" | sort
}

# Run PHP from the work copy of the exact code, against the source database.
php_src() {
  podman run --rm --network "$NET" --platform linux/arm64 --user 0 \
    -v "$CODE:/var/www/html" -v "$SCRATCH:/data/moodledata" \
    -e SRC_DBTYPE=mariadb -e SRC_DBHOST="$MARIA" -e SRC_DBUSER=root -e SRC_DBPASS="$PASS" -e SRC_PREFIX='' \
    "$IMAGE" php "$@"
}

start_mariadb() { start_maria_container "$MARIA" moodle; log "started $MARIA"; }

load_dump() {
  local dump=${DUMP:?set DUMP=<file.sql.gz>} start=$SECONDS
  if [ -f "$(dirname "$dump")/SHA256SUMS.txt" ]; then
    (cd "$(dirname "$dump")" && grep " $(basename "$dump")\$" SHA256SUMS.txt | shasum -a 256 -c -) >&2
  fi
  gzip -dc "$dump" | podman exec -i "$MARIA" mariadb -uroot -p"$PASS" moodle
  log "loaded $(basename "$dump") in $((SECONDS - start))s: $(maria -e "select count(*) from information_schema.tables where table_schema='moodle'") tables, version $(maria -e "select value from config where name='version'")"
}

prepare_code() {
  log "work copy of $CODE_SRC"
  rsync -a --delete "$CODE_SRC/" "$CODE/"
  cp "$HERE/migrate-config.php" "$CODE/config.php"
  podman run --rm --platform linux/arm64 "$IMAGE" sh -c 'php -v | head -1; php -m | tr "\n" " "' >> "$LOGS/runtime-versions.txt"
  log "code version: $(grep -E '^\s*\$release' "$CODE/version.php")"
}

schema_check() {
  log "check_database_schema.php (expect only the §5.2 items)"
  php_src admin/cli/check_database_schema.php > "$LOGS/schema-$ENV_NAME-before.txt" 2>&1 || true
  log "$(wc -l < "$LOGS/schema-$ENV_NAME-before.txt") lines -> $LOGS/schema-$ENV_NAME-before.txt"
}

clean_source() {
  # The reviewed extra tables and the trigger (§5.2, O4). In the LOCAL COPY only.
  local extra
  extra=$(maria -e "SELECT table_name FROM information_schema.tables WHERE table_schema='moodle' AND (
      table_name LIKE 'bht\\_%' OR table_name IN ('course_completion_criteria_log','local_psaelmsync_enrol',
      'local_psaelmsync_logs_backup','local_psaelmsync_logs_backup_20240522','local_psaelmsync_logs_backup2',
      'local_psaelmsync_logs_bad_restore','local_psaelmsync_logs_copy2','local_psaelmsync_logs_muckedup'))")
  log "dropping $(echo "$extra" | grep -c . || true) extra tables and the trigger"
  maria -e "DROP TRIGGER IF EXISTS trg_log_completion_criteria_delete"
  [ -n "$extra" ] && maria -e "DROP TABLE $(echo "$extra" | sed 's/.*/`&`/' | paste -sd, -)"
  log "tables now: $(maria -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='moodle'")"
}

pre_version_check() {
  # S7, V1013: before ANYTHING writes to the copy (clean-source, E7, the NULL fill), the database and the code must agree
  # on every version. Read directly, without booting Moodle. A source that already had E7 has no githubsync rows: its
  # code folder is dropped first (local files only), exactly as E7 would.
  if [ -z "$(maria -e "SELECT 1 FROM config_plugins WHERE plugin='local_githubsync' LIMIT 1")" ]; then rm -rf "$CODE/local/githubsync"; fi
  podman run --rm --network "$NET" --platform linux/arm64 -v "$CODE:/code:ro" -v "$HERE/version-compare.php:/vc.php:ro" \
    -e SRC_DBHOST="$MARIA" -e SRC_DBUSER=root -e SRC_DBPASS="$PASS" "$IMAGE" php /vc.php /code \
    > "$LOGS/pre-version-$ENV_NAME.txt" 2>&1 || { log "STOP before any change: $(tail -n +2 "$LOGS/pre-version-$ENV_NAME.txt" | tr '\n' ' ')"; exit 1; }
  log "$(tail -1 "$LOGS/pre-version-$ENV_NAME.txt") ($(head -1 "$LOGS/pre-version-$ENV_NAME.txt"))"
}

e7_uninstall() {
  # G1/E7: remove local_githubsync with Moodle's own uninstaller, then drop its code (the new image excludes it).
  if [ -n "$(maria -e "SELECT 1 FROM config_plugins WHERE plugin='local_githubsync' LIMIT 1")" ]; then
    log "uninstalling local_githubsync (E7 commands, local copy)"
    # A reused scratch dataroot keeps Moodle's component cache from an earlier run, built without the plugin, and the
    # uninstaller then reports "Unknown plugin". Start from empty caches (local scratch only).
    rm -rf "$SCRATCH/cache" "$SCRATCH/localcache" "$SCRATCH/muc"
    php_src admin/cli/uninstall_plugins.php --plugins=local_githubsync --run > "$LOGS/e7-$ENV_NAME.txt" 2>&1 || true
    if [ -n "$(maria -e "SELECT 1 FROM config_plugins WHERE plugin='local_githubsync' LIMIT 1")" ]; then
      log "STOP: the uninstall left local_githubsync's rows ($(tail -1 "$LOGS/e7-$ENV_NAME.txt"))"; exit 1
    fi
  else
    log "local_githubsync not installed in this copy"
  fi
  rm -rf "$CODE/local/githubsync"
  # uninstall_plugin() blanks allversionshash (lib/adminlib.php), which makes Moodle report "upgrade pending" and
  # stops cron until upgrade.php recomputes it. With every version unchanged, upgrade.php only refreshes the hashes,
  # the cache revision counters and registrationpending (verified on the prod copy, 2026-11-25). E7 needs this step too.
  # V1013: the refresh may change only the documented settings (seen on the prod copy, 2026-11-25); anything else stops.
  maria -e "SELECT name, value FROM config ORDER BY name" > "$LOGS/e7-config-before-$ENV_NAME.tsv"
  maria -e "SELECT plugin, name, value FROM config_plugins ORDER BY plugin, name" > "$LOGS/e7-cfgplugins-before-$ENV_NAME.tsv"
  php_src admin/cli/upgrade.php --non-interactive > "$LOGS/e7-upgrade-$ENV_NAME.txt" 2>&1
  log "$(grep -o 'Command line upgrade.*' "$LOGS/e7-upgrade-$ENV_NAME.txt" | tail -1)"
  maria -e "SELECT name, value FROM config ORDER BY name" > "$LOGS/e7-config-after-$ENV_NAME.tsv"
  maria -e "SELECT plugin, name, value FROM config_plugins ORDER BY plugin, name" > "$LOGS/e7-cfgplugins-after-$ENV_NAME.tsv"
  local changed
  changed=$( { diff "$LOGS/e7-config-before-$ENV_NAME.tsv" "$LOGS/e7-config-after-$ENV_NAME.tsv" | awk -F'\t' '/^[<>]/ {sub(/^[<>] /, "", $1); print "config/" $1}'
               diff "$LOGS/e7-cfgplugins-before-$ENV_NAME.tsv" "$LOGS/e7-cfgplugins-after-$ENV_NAME.tsv" | awk -F'\t' '/^[<>]/ {sub(/^[<>] /, "", $1); print $1 "/" $2}'; } | sort -u \
           | grep -vxE 'config/(allcomponenthash|allversionshash|jsrev|langrev|localcachedirpurged|registrationpending|scheduledtaskreset|templaterev|themerev)|theme_[a-z0-9_]+/themerev' || true)
  [ -z "$changed" ] || { log "STOP: E7's upgrade.php changed settings outside the documented refresh: $(echo $changed)"; exit 1; }
  log "E7 refresh changed only the documented hashes, cache revisions and registrationpending"
  log "githubsync rows left: $(maria -e "SELECT COUNT(*) FROM config_plugins WHERE plugin='local_githubsync'")"
}

normalise_nulls() {
  # §5.2 nullable drift: legacy left some XMLDB NOT NULL columns nullable, and a few rows hold NULL. The target is
  # built from XMLDB, so fill those NULLs with Moodle's own default, in the LOCAL COPY only, and record each change
  # for compare-content's expected differences. A NOT NULL column with no default and NULL rows stops the pipeline.
  local out="$LOGS/normalised-nulls-$ENV_NAME.tsv" nullable stop=0
  : > "$out"
  nullable=$(maria -e "SELECT CONCAT(table_name, '.', column_name) FROM information_schema.columns
                       WHERE table_schema='moodle' AND is_nullable='YES'")
  while IFS=$'\t' read -r t c _type def; do
    grep -qxF "$t.$c" <<< "$nullable" || continue
    n=$(maria -e "SELECT COUNT(*) FROM \`$t\` WHERE \`$c\` IS NULL" < /dev/null)
    [ "$n" -gt 0 ] || continue
    if [ "$def" = NODEFAULT ]; then
      log "STOP: $t.$c has $n NULL rows and no XMLDB default; decide by hand"; stop=1; continue
    fi
    maria -e "UPDATE \`$t\` SET \`$c\` = '${def//\'/\'\'}' WHERE \`$c\` IS NULL" < /dev/null
    printf '%s\t%s\t%s\t%s\n' "$t" "$c" "$n" "$def" >> "$out"
    log "$t.$c: $n NULL -> '$def'"
  done < <(python3 "$HERE/xmldb-notnull.py" "$CODE")
  [ "$stop" -eq 0 ] || exit 1
  log "normalised $(wc -l < "$out" | tr -d ' ') columns -> $out"
}

version_check() {
  # S7: stop if the database and the code disagree on any version.
  log "upgrade.php --is-pending (exit 0 = nothing pending)"
  if php_src admin/cli/upgrade.php --is-pending > "$LOGS/version-$ENV_NAME.txt" 2>&1; then
    log "versions match"
  else
    log "VERSION MISMATCH, stop (see $LOGS/version-$ENV_NAME.txt)"; exit 1
  fi
}

start_postgres() {
  podman rm -f "$PG" >/dev/null 2>&1 || true
  podman volume rm -f "$PG" >/dev/null 2>&1 || true
  podman run -d --name "$PG" --network "$NET" --platform linux/arm64 -v "$PG:/var/lib/postgresql/data" \
    -e POSTGRES_USER=moodle -e POSTGRES_PASSWORD="$PASS" -e POSTGRES_DB=moodle \
    -e POSTGRES_INITDB_ARGS="--encoding=UTF8 --locale=en_US.UTF-8" \
    docker.io/library/postgres:15.15 -c shared_buffers=1GB -c maintenance_work_mem=512MB \
    -c max_wal_size=4GB -c synchronous_commit=off >/dev/null
  for _ in $(seq 1 60); do podman exec "$PG" pg_isready -U moodle -d moodle >/dev/null 2>&1 && break; sleep 2; done
  sleep 3
  log "postgres: $(podman exec "$PG" psql -U moodle -d moodle -Atc "select version()" | cut -c1-40), collation $(podman exec "$PG" psql -U moodle -d moodle -Atc "select datcollate from pg_database where datname='moodle'")"
}

migrate() {
  log "tool_dbtransfer migrate.php -> pgsql, prefix mdl_"
  local start=$SECONDS
  php_src admin/tool/dbtransfer/cli/migrate.php --dbtype=pgsql --dbhost="$PG" --dbname=moodle \
    --dbuser=moodle --dbpass="$PASS" --prefix=mdl_ > "$LOGS/migrate-$ENV_NAME.txt" 2>&1 \
    || { log "MIGRATE FAILED after $((SECONDS - start))s (see $LOGS/migrate-$ENV_NAME.txt)"; exit 1; }
  log "migrate done in $((SECONDS - start))s"
}

counts() {
  # Forward: identical per-table row counts, apart from tables tool_dbtransfer skips (not in XMLDB).
  counts_maria "$MARIA" moodle > "$LOGS/counts-$ENV_NAME-mariadb.tsv"
  counts_pg > "$LOGS/counts-$ENV_NAME-postgres.tsv"
  local skipped
  skipped=$(comm -23 <(cut -f1 "$LOGS/counts-$ENV_NAME-mariadb.tsv") <(cut -f1 "$LOGS/counts-$ENV_NAME-postgres.tsv") | tr '\n' ' ')
  log "not converted (not in XMLDB): ${skipped:-none}"
  if join -t $'\t' "$LOGS/counts-$ENV_NAME-mariadb.tsv" "$LOGS/counts-$ENV_NAME-postgres.tsv" | awk -F'\t' '$2!=$3{print; bad=1} END{exit bad}'; then
    log "row counts identical: $(wc -l < "$LOGS/counts-$ENV_NAME-postgres.tsv" | tr -d ' ') tables, $(awk -F'\t' '{s+=$2} END{print s}' "$LOGS/counts-$ENV_NAME-postgres.tsv") rows"
  else
    log "ROW COUNT MISMATCH (above)"; exit 1
  fi
}

reverse() {
  # Return direction (§14.2): Postgres -> an empty MariaDB `moodle_bailout`, prefix '' as legacy uses.
  start_maria_container "$RETURN" moodle_bailout
  log "tool_dbtransfer migrate.php pgsql -> mariadb moodle_bailout, prefix ''"
  local start=$SECONDS
  podman run --rm --network "$NET" --platform linux/arm64 --user 0 \
    -v "$CODE:/var/www/html" -v "$SCRATCH:/data/moodledata" \
    -e SRC_DBTYPE=pgsql -e SRC_DBHOST="$PG" -e SRC_DBUSER=moodle -e SRC_DBPASS="$PASS" -e SRC_PREFIX=mdl_ \
    ${RP_DEBUG:+-e RP_DEBUG=1} "$IMAGE" php admin/tool/dbtransfer/cli/migrate.php --dbtype=mariadb --dbhost="$RETURN" \
    --dbname=moodle_bailout --dbuser=root --dbpass="$PASS" --prefix='' > "$LOGS/reverse-$ENV_NAME.txt" 2>&1 \
    || { log "REVERSE FAILED after $((SECONDS - start))s (see $LOGS/reverse-$ENV_NAME.txt)"; exit 1; }
  log "reverse done in $((SECONDS - start))s"
}

reverse_counts() {
  counts_pg > "$LOGS/counts-$ENV_NAME-postgres.tsv"
  counts_maria "$RETURN" moodle_bailout > "$LOGS/counts-$ENV_NAME-bailout.tsv"
  if diff "$LOGS/counts-$ENV_NAME-postgres.tsv" "$LOGS/counts-$ENV_NAME-bailout.tsv" >&2; then
    log "reverse row counts identical: $(wc -l < "$LOGS/counts-$ENV_NAME-bailout.tsv" | tr -d ' ') tables, $(awk -F'\t' '{s+=$2} END{print s}' "$LOGS/counts-$ENV_NAME-bailout.tsv") rows"
  else
    log "REVERSE ROW COUNT MISMATCH (above)"; exit 1
  fi
}

load_pg() {
  # §14.2 step 1: a pg_dump -Fc of the NEW stack's database into a fresh local Postgres. Crunchy adds what stock Postgres
  # lacks or Moodle doesn't own: the pgaudit extension (not installed locally), pg_stat_statements, and grants to the
  # backup role (not created locally). Skip all three; everything else must restore, in one transaction.
  local dump=${DUMP:?set DUMP=<file.dump>} start=$SECONDS
  start_postgres
  podman cp "$dump" "$PG:/tmp/in.dump"
  podman exec "$PG" sh -c "pg_restore -l /tmp/in.dump | grep -v -E 'EXTENSION - (pgaudit|pg_stat_statements)|COMMENT - EXTENSION (pgaudit|pg_stat_statements)' > /tmp/in.list"
  podman exec "$PG" pg_restore -U moodle --no-owner --no-acl --role=moodle --exit-on-error --single-transaction \
    -L /tmp/in.list -d moodle /tmp/in.dump || { log "LOCAL RESTORE FAILED: $dump"; exit 1; }
  podman exec "$PG" rm -f /tmp/in.dump /tmp/in.list
  log "loaded $(basename "$dump") into $PG in $((SECONDS - start))s: $(pg -c "select count(*) from information_schema.tables where table_schema='public' and table_type='BASE TABLE' and table_name like 'mdl\\_%'") mdl_ tables (pgaudit, pg_stat_statements and grants skipped)"
}

reverse_version_check() {
  # §14.2 step 5 (Pass B run 2): legacy's ACTUAL code against the returned moodle_bailout, before anything touches
  # legacy. A plugin in legacy's code but not in the returned data (E7 not yet done on that legacy, as in dev) makes
  # legacy report an upgrade pending after the switch, and cron refuses to run. Reads only the version.php files from a
  # legacy php pod (read-only), then compares them with version-compare.php, allowing nothing.
  # V1504: the legacy is LEGACY_TARGET's (legacy-target.sh): legacy's own php, or a Pass C fixture's, whose code is the
  # target's own release (test 2024100711.03, prod .04), never legacy dev's 2024100715.
  local ns=${LEGACY_NS:?set LEGACY_NS=<legacy namespace>} vc="$WORK/legacy-versions-$ENV_NAME"
  . "$HERE/legacy-target.sh"
  lt_resolve "$ns"
  [ -n "$WORK" ] && rm -rf "$vc" && mkdir -p "$vc"
  oc exec -n "$ns" "deploy/$LT_PHP" -c "$LT_PHP_CONTAINER" -- sh -c "cd $LT_CODE && find . -name version.php | tar -cf - -T -" \
    | tar -C "$vc" -xf - || { log "STOP: could not read legacy's version files from $ns ($LT_NAME, deploy/$LT_PHP)"; exit 1; }
  podman run --rm --network "$NET" --platform linux/arm64 -v "$vc:/code:ro" -v "$HERE/version-compare.php:/vc.php:ro" \
    -e SRC_DBHOST="$RETURN" -e SRC_DBUSER=root -e SRC_DBPASS="$PASS" -e SRC_DBNAME=moodle_bailout "$IMAGE" php /vc.php /code \
    > "$LOGS/reverse-version-$ENV_NAME.txt" 2>&1 \
    || { log "STOP: legacy's code ($ns, $LT_NAME) and the returned data disagree: $(tail -n +2 "$LOGS/reverse-version-$ENV_NAME.txt" | tr '\n' ' ')"; exit 1; }
  log "legacy's code ($ns, $LT_NAME) and the returned data: $(tail -1 "$LOGS/reverse-version-$ENV_NAME.txt") ($(head -1 "$LOGS/reverse-version-$ENV_NAME.txt"))"
}

dump() {
  local out
  out="$WORK/$ENV_NAME-postgres-$(date -u +%Y%m%dT%H%M%SZ).dump"
  podman exec "$PG" pg_dump -U moodle -d moodle -Fc > "$out"
  shasum -a 256 "$out" >> "$WORK/SHA256SUMS.txt"
  log "pg_dump -Fc -> $out ($(du -h "$out" | cut -f1))"
}

case "$STEP" in
  start-mariadb)  start_mariadb ;;
  load)           load_dump ;;
  prepare-code)   prepare_code ;;
  schema-check)   schema_check ;;
  clean-source)   clean_source ;;
  e7-uninstall)   e7_uninstall ;;
  normalise-nulls) normalise_nulls ;;
  pre-version-check) pre_version_check ;;
  version-check)  version_check ;;
  start-postgres) start_postgres ;;
  migrate)        migrate ;;
  counts)         counts ;;
  dump)           dump ;;
  load-pg)        load_pg ;;
  reverse)        reverse ;;
  reverse-counts) reverse_counts ;;
  reverse-version-check) reverse_version_check ;;
  all) prepare_code; schema_check; pre_version_check; clean_source; e7_uninstall; normalise_nulls; version_check; start_postgres; migrate; counts; dump ;;
  *) echo "unknown step: $STEP" >&2; exit 2 ;;
esac
