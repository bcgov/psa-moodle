#!/usr/bin/env bash
# Ordered legacy clean-up after an abandoned return (replatform runbook V702, V601, H3; guarded by return-guard.sh,
# V1501). CHANGES THE CLUSTER. Dry run unless --apply. Each step needs the previous one; a step that can't run stops it
# and every later step, and nothing is changed partially. Progress is kept per return, in the return's own folder
# (pending-cleanup.md): re-running resumes from the first step not done, and another return's progress never counts.
#
#   RETURN_ID=<id> TARGET=galera:<ns>/<galera pod> legacy-cleanup.sh <namespace> [--apply]
#
# The names below are legacy's own. Every one comes from the return's legacy target (legacy-target.sh, bound in its
# record; V1504), so a return into a Pass C fixture cleans up the fixture's php, cron, accounts and databases only.
# Refused outright: a committed return (its database is legacy's live database; retiring it is a separately planned
# change with its own backup), and, on every run, a legacy that verify-legacy-fenced.sh doesn't prove fenced (a Route
# that reaches legacy means it may be serving: switching it back would put users on the frozen copy).
#   1. maintenance and drain: legacy CLI maintenance (`maintenance.php --enable`), then wait until the application
#      account has NO connection on any Galera node, idle ones included, for 60 s and no legacy cron pod exists (V1006:
#      with dbpersist=0 a connection, even a sleeping one, is a request or cron run still in progress). Needs legacy
#      PHP and Galera.
# Resuming (V1006): when step 1 is already done, the drain is checked again (maintenance file present, 15 quiet
# seconds) before any later step runs.
#   2. switch back and prove it: bailout-unswitch.sh (DB_NAME, backup target, then REVOKE on moodle_bailout.*), with the
#      return's capture. Skipped, and recorded as skipped, only when the journal and the database's tag show no handover
#      AND nothing in the namespace names moodle_bailout right now.
#   3. frozen checksums: frozen-checksums.sh compare against the return's record (taken AFTER the switch, V702).
#   4. remove the return's resources: when moodle_bailout exists, the guard's fresh proof (cleanup) and, if step 3 ran
#      in an earlier run, the frozen checksums again; then the import account and moodle_bailout are dropped only if the
#      database's tag is unchanged at that moment. Then the return is closed.
# While anything is pending: no Route reaches legacy, legacy cron stays at 0, and legacy is not reopened or used as a
# return target or last resort (H3).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
NS=${1:?namespace}
APPLY=0; [ "${2:-}" = "--apply" ] && APPLY=1
. "$HERE/rp-mariadb-target.sh"
. "$HERE/return-guard.sh"
rg_load
[ "$NS" = "$RG_NS" ] || rg_die "namespace $NS is not return $RETURN_ID's ($RG_NS)"
rg_has committed && rg_die "return $RETURN_ID was committed: legacy runs on $RG_DB. Retiring it is a separately planned change with its own backup, not a clean-up"
export APP_USER=$RG_APP_USER   # bailout-unswitch.sh revokes this account's grant
FROZEN=$RG_FROZEN
PENDING="$RG_DIR/pending-cleanup.md"
umask 077
[ -f "$PENDING" ] || printf '# Pending legacy clean-up: %s, return %s\n\nStarted %s. Legacy stays fenced until all four steps are done.\n\n' "$NS" "$RETURN_ID" "$(date -u +%FT%TZ)" > "$PENDING"
done_step() { grep -q "^- \[x\] step $1 " "$PENDING"; }
mark() { printf -- '- [x] step %s %s (%s)\n' "$1" "$2" "$(date -u +%FT%TZ)" >> "$PENDING"; rg_event "cleanup step=$1 done"; }
stop() { printf -- '- [ ] step %s blocked: %s (%s)\n' "$1" "$2" "$(date -u +%FT%TZ)" >> "$PENDING"; echo "STOPPED at step $1: $2; later steps wait" >&2; exit 1; }
php_pod() {  # a running pod of the target's php (V1504: legacy's `deployment=php` was written in here)
  local sel; sel=$(lt_selector_of "$LT_PHP" 2>/dev/null) || return 1
  oc get pods -n "$NS" -l "$sel" --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}' 2>/dev/null
}
# drain <step> <quiet seconds needed> <max 5-second polls>: no app connection on any node and no legacy cron pod.
drain() {
  local q=0 csel
  for _ in $(seq 1 "$3"); do
    busy=$(app_connections "$APP_USER") || stop "$1" "could not count connections on every Galera node"
    csel=$(lt_selector_of "$LT_CRON") || stop "$1" "could not read deploy/$LT_CRON's selector"
    cron=$(oc get pods -n "$NS" -l "$csel" --no-headers 2>/dev/null | wc -l | tr -d ' ')
    if [ "$busy" = 0 ] && [ "$cron" = 0 ]; then q=$((q + 5)); else q=0; fi
    [ "$q" -ge "$2" ] && return 0
    sleep 5
  done
  return 1
}

if [ "$APPLY" -eq 0 ]; then
  echo "dry run, return $RETURN_ID. Steps done so far:"; grep '^- ' "$PENDING" || echo "  none"
  echo "legacy php pod: $(php_pod || echo none); galera: $(admin_sql -N -B -e 'SELECT 1' 2>/dev/null || echo unreachable)"
  rg_prove_disuse check || true
  exit 0
fi

# Every run: legacy must be fenced before anything else (Abandon step 1, V704).
"$HERE/verify-legacy-fenced.sh" "$NS" || stop 1 "legacy is not fenced: fence it first (legacy-fence-infra.sh, §14 Abandon step 1)"
tag=$(rg_tag) || stop 1 "could not read the database server"
[ "$(rg_tag_field "$tag" 4)" = live ] && stop 1 "$RG_DB is tagged live: the return was committed"

# 1. Maintenance and drain.
if ! done_step 1; then
  pod=$(php_pod) || true
  [ -n "$pod" ] || stop 1 "no running legacy php pod"
  admin_sql -N -B -e 'SELECT 1' >/dev/null 2>&1 || stop 1 "Galera unreachable"
  oc exec -n "$NS" "$pod" -c "$LT_PHP_CONTAINER" -- php "$LT_CODE/admin/cli/maintenance.php" --enable || stop 1 "maintenance.php failed"
  drain 1 60 180 || stop 1 "legacy did not drain within 15 minutes (connections=$busy cron pods=$cron)"
  mark 1 "maintenance on, drained"
else
  # Resuming: prove again that nothing has started since (V1006).
  pod=$(php_pod) || true
  [ -n "$pod" ] || stop 2 "resuming: no running legacy php pod to check maintenance"
  oc exec -n "$NS" "$pod" -c "$LT_PHP_CONTAINER" -- test -f "$LT_DATA/climaintenance.html" || stop 2 "resuming: legacy maintenance is off"
  drain 2 15 12 || stop 2 "resuming: legacy is not quiet (connections=$busy cron pods=$cron)"
fi

# 2. Switch back and prove it.
if ! done_step 2; then
  handed=0
  rg_has handover-started && handed=1
  [ "$(rg_tag_field "$tag" 4)" = handover ] && handed=1
  named=$(rg_consumers "$NS") || stop 2 "could not read the namespace's workloads, pods, ConfigMaps or referenced Secrets"
  if [ "$handed" -eq 1 ] || [ -n "$named" ]; then
    "$HERE/bailout-unswitch.sh" "$NS" --apply || stop 2 "bailout-unswitch.sh did not prove the switch back"
    mark 2 "consumers on $RG_FROZEN_DB, proven; grant revoked"
  else
    mark 2 "skipped: no handover in the journal or the tag, and nothing names $RG_DB (checked now)"
  fi
fi

# 3. Frozen checksums, after the switch.
fresh3=0
if ! done_step 3; then
  [ -f "$FROZEN" ] || stop 3 "no prereturn checksum record at $FROZEN"
  DB=$RG_FROZEN_DB "$HERE/frozen-checksums.sh" compare "$FROZEN" || stop 3 "the frozen $RG_FROZEN_DB differs from its prereturn record: investigate before anything else"
  mark 3 "frozen $RG_FROZEN_DB matches its prereturn record"
  fresh3=1
fi

# 4. Remove the return's resources, on fresh proof only.
if ! done_step 4; then
  tag=$(rg_tag) || stop 4 "could not read the database server"
  if [ "$tag" = absent ]; then
    rg_import_account_idle_drop || stop 4 "$RG_DB is absent, but the import account could not be proven idle and dropped"
    mark 4 "nothing to drop: $RG_DB absent (checked now); import account dropped if it existed"
  else
    if [ "$fresh3" -eq 0 ]; then
      DB=$RG_FROZEN_DB "$HERE/frozen-checksums.sh" compare "$FROZEN" || stop 4 "the frozen $RG_FROZEN_DB differs from its prereturn record"
    fi
    rg_prove_disuse cleanup || stop 4 "NOT PROVEN that nothing uses $RG_DB: it stays as it is"
    rg_drop "${tag#present }" || stop 4 "the drop failed, or $RG_DB's tag changed after the proof"
    mark 4 "import account and $RG_DB dropped on fresh proof"
  fi
fi
rg_event closed
echo "clean-up complete, return $RETURN_ID closed; legacy may be considered again only by its own approval"
