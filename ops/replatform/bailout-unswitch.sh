#!/usr/bin/env bash
# Undo the handover (replatform runbook §14.6 undo, D3, V702 cleanup step 2). CHANGES THE CLUSTER. Dry run unless --apply.
#
#   TARGET=galera:<ns>/<galera pod> [RELEASE=psa-moodle] [CAPTURE=<name>] bailout-unswitch.sh <namespace> [--apply]
#
# CAPTURE is the return's capture (legacy-cleanup.sh sets it from RETURN_ID; default `prereturn`).
# 1. Restores, from the capture, every consumer's env (DB_NAME back to its Secret reference) and the database-selecting
#    ConfigMaps, using state-restore.sh, which stops on any read or apply error and then compares its result with the
#    capture (review V1503: this step's errors used to be ignored). A dry run accepts only "matches" or "differences".
# 2. Rolls out: the backup restarted (it mounts its target with subPath, which never follows the ConfigMap), then every
#    consumer's rollout complete.
# 3. Proves, fresh: php (every pod; none left terminating) and cron (probe pod) use `moodle`; nothing in the namespace
#    names moodle_bailout (templates at any replica count, pods, ConfigMaps, the Secrets they reference); the running
#    backup's mounted target doesn't name it; no pod terminating.
# 4. Only then REVOKEs the application account's privileges on moodle_bailout.* (if it has any).
# Routes, replicas and maintenance are NOT changed here; they belong to other steps.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
NS=${1:?namespace}
APPLY=0; [ "${2:-}" = "--apply" ] && APPLY=1
APP_USER=${APP_USER:-moodle}
ENV_CONSUMERS=${ENV_CONSUMERS:-"php cron pod-health-monitor"}
. "$HERE/rp-mariadb-target.sh"
. "$HERE/which-db.sh"
. "$HERE/return-guard.sh"
CAPTURE=${CAPTURE:-prereturn}
CAP="$HOME/Moodle/private-backups/state-$NS-$CAPTURE"
[ -d "$CAP" ] || { echo "no $CAPTURE capture" >&2; exit 1; }

echo "== 1. env and backup target from the $CAPTURE capture"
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
oc rollout restart -n "$NS" deploy/moodle-db-backup-storage
oc rollout status -n "$NS" deploy/moodle-db-backup-storage --timeout=300s
for d in $ENV_CONSUMERS; do oc rollout status -n "$NS" "deploy/$d" --timeout=600s; done

echo "== 3. prove every consumer is back on moodle"
bad=0
prove_php moodle || bad=1
prove_cron moodle || bad=1
if rg_wait_no_terminating "$NS"; then echo "   no pod terminating"; else echo "   pods still terminating, or unreadable" >&2; bad=1; fi
if named=$(rg_consumers "$NS"); then
  if [ -z "$named" ]; then echo "   nothing in $NS names moodle_bailout"; else echo "   still naming moodle_bailout: $(tr '\n' ' ' <<< "$named")" >&2; bad=1; fi
else echo "   could not read every workload, pod, ConfigMap and referenced Secret" >&2; bad=1; fi
if mounted=$(rg_mounted_configs "$NS"); then
  if [ -z "$mounted" ]; then echo "   the running backup's target doesn't name moodle_bailout"; else echo "   the running backup still reads: $(tr '\n' ' ' <<< "$mounted")" >&2; bad=1; fi
else echo "   could not read the running backup's mounted target" >&2; bad=1; fi
[ "$bad" -eq 0 ] || { echo "NOT PROVEN: the grant stays until every consumer is back on moodle" >&2; exit 1; }

echo "== 4. revoke $APP_USER on moodle_bailout.*"
# Only a grant that exists: a switch that stopped before its GRANT left none, and REVOKE of a missing grant is an error.
granted=$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMA_PRIVILEGES
  WHERE GRANTEE = '''$APP_USER''@''%''' AND TABLE_SCHEMA IN ('moodle_bailout', 'moodle\\_bailout')")
if [ "$granted" != 0 ]; then admin_sql -e "REVOKE ALL PRIVILEGES ON moodle_bailout.* FROM '$APP_USER'@'%'"; else echo "   no grant to revoke"; fi
echo "unswitched and proven"
