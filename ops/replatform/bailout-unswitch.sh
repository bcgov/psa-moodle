#!/usr/bin/env bash
# Undo the handover (replatform runbook §14.6 undo, D3, V702 cleanup step 2). CHANGES THE CLUSTER. Dry run unless --apply.
#
#   RETURN_ID=<id> TARGET=galera:<ns>/<galera pod> [RELEASE=psa-moodle] bailout-unswitch.sh <namespace> [--apply]
#
# The return's record gives everything (V1504): its capture, its legacy target (legacy-target.sh: legacy's own objects
# or a Pass C fixture's) and that target's return database, frozen database, application account, consumers and backup.
# Before V1504 this script read none of the record: run on its own, as the switch's undo message says, it fell back to a
# capture named `prereturn` and to legacy's own names.
# 1. Restores, from the capture, every consumer's env (DB_NAME back to its Secret reference) and the database-selecting
#    ConfigMaps, using state-restore.sh, which stops on any read or apply error and then compares its result with the
#    capture (review V1503: this step's errors used to be ignored). A dry run accepts only "matches" or "differences".
# 2. Rolls out: the backup restarted, if the target has one (it mounts its target with subPath, which never follows the
#    ConfigMap), then every consumer's rollout complete.
# 3. Proves, fresh: php (every pod; none left terminating) and cron (probe pod) use the frozen database; nothing in the
#    namespace names the return database (templates at any replica count, pods, ConfigMaps, the Secrets they reference);
#    the running backup's mounted target doesn't name it; no pod terminating.
# 4. Only then REVOKEs the application account's privileges on the return database (if it has any).
# Routes, replicas and maintenance are NOT changed here; they belong to other steps.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
NS=${1:?namespace}
APPLY=0; [ "${2:-}" = "--apply" ] && APPLY=1
. "$HERE/rp-mariadb-target.sh"
. "$HERE/return-guard.sh"
. "$HERE/which-db.sh"
rg_load   # exports CAPTURE (refusing a different one) and LEGACY_TARGET
[ "$NS" = "$RG_NS" ] || rg_die "namespace $NS is not return $RETURN_ID's ($RG_NS)"
APP_USER=$RG_APP_USER; FROZEN_DB=$RG_FROZEN_DB
echo "== 1. env and backup target from the $CAPTURE capture (return $RETURN_ID, target $LT_NAME)"
# The release name makes state-restore skip the new stack's Helm-owned Deployments: without it, the fenced stack's env
# would go back to its unfenced values (Pass B run 2 dry run, 2026-11-27).
if [ "$APPLY" -eq 0 ]; then
  rc=0; RESTORE_SCOPE=env,configmaps "$HERE/state-restore.sh" "$NS" "$CAPTURE" "${RELEASE:-psa-moodle}" || rc=$?
  case "$rc" in
    0|3) echo "dry run: nothing changed"; exit 0 ;;   # 3 = differences listed above, the documented dry-run status
    *) echo "the comparison itself failed ($rc): nothing to show" >&2; exit 1 ;;
  esac
fi
RESTORE_SCOPE=env,configmaps "$HERE/state-restore.sh" "$NS" "$CAPTURE" "${RELEASE:-psa-moodle}" --apply \
  || { echo "NOT UNSWITCHED: state-restore.sh stopped or its result doesn't match the capture; the grant stays" >&2; exit 1; }
echo "== 2. roll out"
if [ -n "$LT_BACKUP" ]; then
  oc rollout restart -n "$NS" "deploy/$LT_BACKUP"
  oc rollout status -n "$NS" "deploy/$LT_BACKUP" --timeout=300s
fi
for d in $LT_ENV_CONSUMERS; do oc rollout status -n "$NS" "deploy/$d" --timeout=600s; done
echo "== 3. prove every consumer is back on $FROZEN_DB"
bad=0
prove_php "$FROZEN_DB" || bad=1
prove_cron "$FROZEN_DB" || bad=1
if rg_wait_no_terminating "$NS"; then echo "   no pod terminating"; else echo "   pods still terminating, or unreadable" >&2; bad=1; fi
if named=$(rg_consumers "$NS"); then
  if [ -z "$named" ]; then echo "   nothing in $NS names $RG_DB"; else echo "   still naming $RG_DB: $(tr '\n' ' ' <<< "$named")" >&2; bad=1; fi
else echo "   could not read every workload, pod, ConfigMap and referenced Secret" >&2; bad=1; fi
nobackup=""; [ -n "$LT_BACKUP" ] || nobackup=" (target $LT_NAME has no backup)"
if mounted=$(rg_mounted_configs "$NS"); then
  if [ -z "$mounted" ]; then echo "   the running backup's target doesn't name $RG_DB$nobackup"
  else echo "   the running backup still reads: $(tr '\n' ' ' <<< "$mounted")" >&2; bad=1; fi
else echo "   could not read the running backup's mounted target" >&2; bad=1; fi
[ "$bad" -eq 0 ] || { echo "NOT PROVEN: the grant stays until every consumer is back on $FROZEN_DB" >&2; exit 1; }
echo "== 4. revoke $APP_USER on $RG_DB.*"
# Only a grant that exists: a switch that stopped before its GRANT left none, and REVOKE of a missing grant is an error.
# The grant's database is stored as written, so the escaped form (`moodle\_bailout`) counts too.
esc=${RG_DB//_/\\_}
granted=$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMA_PRIVILEGES
  WHERE GRANTEE = '''$APP_USER''@''%''' AND TABLE_SCHEMA IN ('$RG_DB', '$esc')")
if [ "$granted" != 0 ]; then admin_sql -e "REVOKE ALL PRIVILEGES ON \`$RG_DB\`.* FROM '$APP_USER'@'%'"; else echo "   no grant to revoke"; fi
echo "unswitched and proven"
