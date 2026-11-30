#!/usr/bin/env bash
# Hand legacy over to `moodle_bailout` (replatform runbook §14.6, D3, DR01, DR02, DR05, V506). CHANGES THE CLUSTER.
# Dry run unless --apply. The return (RETURN_ID, return-guard.sh) gives the capture bailout-unswitch.sh undoes it from.
#
#   RETURN_ID=<id> TARGET=galera:<ns>/<galera pod> bailout-switch.sh <namespace> [--apply]
#
# 0. The guard (V1501): `moodle_bailout` must be this return's latest import, tagged `loaded` (or `handover`, when a
#    switch that stopped part-way is run again), and nothing committed. With --apply its tag becomes `handover` and the
#    journal records it BEFORE anything is granted, so from here on --abort refuses it and only legacy-cleanup.sh (which
#    switches back and proves it first) or the commit (§14.8) can follow.
# 1. GRANT the application account (default `moodle`) on moodle_bailout.*, then prove a php pod connects to
#    moodle_bailout with its own credentials, before anything switches.
# 2. DB_NAME=moodle_bailout on every env consumer in db-consumers.md (php, cron, pod-health-monitor); wait for php.
# 3. Prove each consumer: which-db.php in every php pod; cron (at 0) through a probe pod from its own template; the
#    health monitor's template. A consumer with no evidence fails the handover.
# 4. Retarget the database backup (moodle-db-backup-storage-config) to moodle_bailout: exactly one target line, read
#    back, the backup restarted and its rollout complete, and the target seen inside the running pod (V1503).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
NS=${1:?namespace}
APPLY=0; [ "${2:-}" = "--apply" ] && APPLY=1
APP_USER=${APP_USER:-moodle}
ENV_CONSUMERS=${ENV_CONSUMERS:-"php cron pod-health-monitor"}
BACKUP_CM=${BACKUP_CM:-moodle-db-backup-storage-config}
. "$HERE/rp-mariadb-target.sh"
. "$HERE/which-db.sh"
. "$HERE/return-guard.sh"
rg_load
[ "$NS" = "$RG_NS" ] || rg_die "namespace $NS is not return $RETURN_ID's ($RG_NS)"
[ "$APP_USER" = "$RG_APP_USER" ] || rg_die "APP_USER $APP_USER is not return $RETURN_ID's ($RG_APP_USER)"
step() { echo "== $*"; }
run() { echo "   $(printf '%q ' "$@")"; if [ "$APPLY" -eq 1 ]; then "$@"; fi; }

step "0. the return: $RETURN_ID (capture $CAPTURE)"
rg_has committed && rg_die "return $RETURN_ID is committed already"
tag=$(rg_tag) || rg_die "could not read the database server"
rg_tag_mine "$tag" || rg_die "$RG_DB is not this return's latest import (${tag#present })"
state=$(rg_tag_field "$tag" 4)
case "$state" in loaded|handover) ;; *) rg_die "$RG_DB is '$state': only a loaded import is handed over" ;; esac
read -r att nonce < <(rg_attempt)
echo "   $RG_DB: attempt $att, $state"
if [ "$APPLY" -eq 1 ]; then
  [ "$state" = handover ] || rg_set_tag handover "$att" "$nonce" || rg_die "could not tag $RG_DB as handed over: nothing switched"
  rg_event "handover-started attempt=$att"
fi

step "1. grant $APP_USER on moodle_bailout.* and prove a php pod connects to it"
if [ "$APPLY" -eq 1 ]; then
  admin_sql -e "GRANT ALL PRIVILEGES ON moodle_bailout.* TO '$APP_USER'@'%'"
  oc exec -n "$NS" deploy/php -c php -- php -r '
    $m = @new mysqli(getenv("DB_HOST"), getenv("DB_USER"), getenv("DB_PASSWORD"), "moodle_bailout");
    if ($m->connect_errno) { fwrite(STDERR, "cannot connect to moodle_bailout: {$m->connect_error}\n"); exit(1); }
    $v = $m->query("SELECT value FROM config WHERE name = \"version\"")->fetch_row()[0];
    echo "   php connects to moodle_bailout as ", getenv("DB_USER"), ", version $v\n";'
else
  echo "   GRANT ALL PRIVILEGES ON moodle_bailout.* TO '$APP_USER'@'%'; then a mysqli connect from deploy/php"
fi

step "2. DB_NAME=moodle_bailout on: $ENV_CONSUMERS"
for d in $ENV_CONSUMERS; do run oc set env -n "$NS" "deploy/$d" DB_NAME=moodle_bailout; done
run oc rollout status -n "$NS" deploy/php --timeout=600s

step "3. prove every consumer"
if [ "$APPLY" -eq 1 ]; then
  bad=0
  prove_php moodle_bailout || bad=1
  prove_cron moodle_bailout || bad=1
  for d in $ENV_CONSUMERS; do
    v=$(oc get deploy "$d" -n "$NS" -o jsonpath='{.spec.template.spec.containers[*].env[?(@.name=="DB_NAME")].value}')
    echo "   $d template DB_NAME=$v"; [ "$v" = "moodle_bailout" ] || bad=1
  done
  [ "$bad" -eq 0 ] || { echo "HANDOVER NOT PROVEN: undo with bailout-unswitch.sh $NS --apply" >&2; exit 1; }
else
  echo "   which-db.php in every php pod; cron probe via oc debug; DB_NAME in each template"
fi

step "4. retarget the database backup ($BACKUP_CM) and restart it"
if [ "$APPLY" -eq 1 ]; then
  # Exactly one `mariadb=...:<port>/moodle` target line, changed and read back, then seen inside the restarted pod: the
  # substitution used to succeed silently when it matched nothing (review V1503).
  undo="undo with: RETURN_ID=$RETURN_ID TARGET=$TARGET bailout-unswitch.sh $NS --apply (or legacy-cleanup.sh)"
  cm=$(oc get configmap "$BACKUP_CM" -n "$NS" -o json)
  count() { jq -r --arg re "$1" '(.data["backup-file"] // "") | split("\n") | map(select(test($re))) | length' <<< "$cm"; }
  nm=$(count '^mariadb=[^ ]*/moodle$'); nb=$(count '^mariadb=[^ ]*/moodle_bailout$')
  if [ "$nm" = 1 ] && [ "$nb" = 0 ]; then
    # resourceVersion is kept, so the replace fails if the ConfigMap changed since it was read
    jq '.data["backup-file"] |= (split("\n") | map(if test("^mariadb=[^ ]*/moodle$") then sub("/moodle$"; "/moodle_bailout") else . end) | join("\n"))' \
      <<< "$cm" | oc replace -f -
  elif [ "$nm" = 0 ] && [ "$nb" = 1 ]; then
    echo "   already retargeted (a switch that stopped after this point); restarting and proving it"
  else
    echo "HANDOVER NOT PROVEN: $BACKUP_CM needs exactly one 'mariadb=...' target line (on moodle: $nm, on moodle_bailout: $nb); $undo" >&2; exit 1
  fi
  got=$(oc get configmap "$BACKUP_CM" -n "$NS" -o json | jq -r '.data["backup-file"] // ""')
  if ! grep -qE '^mariadb=[^ ]*/moodle_bailout$' <<< "$got" || grep -qE '^mariadb=[^ ]*/moodle$' <<< "$got"; then
    echo "HANDOVER NOT PROVEN: the backup target did not read back as moodle_bailout; $undo" >&2; exit 1
  fi
  echo "   backup target: $(grep -E '^mariadb=' <<< "$got")"
  oc rollout restart -n "$NS" deploy/moodle-db-backup-storage
  oc rollout status -n "$NS" deploy/moodle-db-backup-storage --timeout=300s
  rg_wait_no_terminating "$NS" || { echo "HANDOVER NOT PROVEN: pods still terminating; $undo" >&2; exit 1; }
  seen=$(rg_mounted_list "$NS") || { echo "HANDOVER NOT PROVEN: the running backup's target can't be read; $undo" >&2; exit 1; }
  [ -n "$seen" ] && ! grep -q $'\tno$' <<< "$seen" \
    || { echo "HANDOVER NOT PROVEN: the running backup doesn't read moodle_bailout ($(tr '\t\n' ': ' <<< "$seen")); $undo" >&2; exit 1; }
  echo "   the running backup reads moodle_bailout"
  rg_event "handover-proven attempt=$att"
else
  echo "   backup-file: mariadb=mariadb-galera:3306/moodle -> /moodle_bailout; oc rollout restart deploy/moodle-db-backup-storage"
fi
[ "$APPLY" -eq 1 ] && echo "handover done and proven" || echo "dry run: nothing changed"
