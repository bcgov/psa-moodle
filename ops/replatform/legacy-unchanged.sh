#!/usr/bin/env bash
# Prove that a Pass C fixture's work left legacy itself as it was (replatform runbook §9 Pass C; review V1504: "make
# proofs use those same targets and demonstrate legacy dev unchanged"). Read-only: `oc get`, and `oc exec` running
# which-db.php in legacy's php pods.
#
#   [RELEASE=<new stack's release, default psa-moodle>] legacy-unchanged.sh <namespace> <capture of legacy>
#
# The capture is legacy's own (LEGACY_TARGET=legacy state-capture.sh), taken before the fixture's work began. Legacy is
# always legacy's own target here, whatever LEGACY_TARGET the shell has set.
#   1. state-restore.sh dry run of the capture, every scope: legacy's replicas, env (DB_NAME), CronJobs, the backup's
#      ConfigMap, Routes and maintenance match it exactly (the new stack's release is skipped, as in a restore);
#   2. which-db.php in every legacy php pod: on legacy's own database;
#   3. nothing in the namespace names legacy's return database.
# Legacy's cron probe isn't run (it creates a pod); its template is covered by step 1. Exit 0 only if all three hold.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
NS=${1:?namespace}; CAPTURE=${2:?capture of legacy}
export LEGACY_TARGET=legacy
. "$HERE/return-guard.sh"
. "$HERE/which-db.sh"
lt_use legacy; rg_target_vars
CAP="$HOME/Moodle/private-backups/state-$NS-$CAPTURE"
[ -d "$CAP" ] || { echo "no capture $CAP" >&2; exit 1; }
[ "$(lt_capture_target "$CAP")" = legacy ] || { echo "capture $CAPTURE is target $(lt_capture_target "$CAP")'s, not legacy's" >&2; exit 1; }
fail=0
echo "== 1. legacy against capture $CAPTURE (every scope; dry run)"
rc=0; RESTORE_SCOPE=all "$HERE/state-restore.sh" "$NS" "$CAPTURE" "${RELEASE:-psa-moodle}" || rc=$?
if [ "$rc" = 0 ]; then echo "ok    legacy matches capture $CAPTURE"; else echo "FAIL  legacy differs from capture $CAPTURE (listed above; exit $rc)"; fail=1; fi
echo "== 2. legacy php on $LT_DB"
if prove_php "$LT_DB"; then echo "ok    every legacy php pod is on $LT_DB"; else echo "FAIL  a legacy php pod is not on $LT_DB, or can't be asked"; fail=1; fi
echo "== 3. nothing names $RG_DB"
if named=$(rg_consumers "$NS"); then
  if [ -z "$named" ]; then echo "ok    nothing in $NS names $RG_DB"; else echo "FAIL  named by: $(tr '\n' ' ' <<< "$named")"; fail=1; fi
else echo "FAIL  could not read every workload, pod, ConfigMap and referenced Secret"; fail=1; fi
[ "$fail" = 0 ] && echo "LEGACY UNCHANGED" || { echo "LEGACY CHANGED, or not proven: investigate before anything else" >&2; exit 1; }
