#!/usr/bin/env bash
# Hand legacy over to `moodle_bailout` (replatform runbook §14.6, D3, DR01, DR02, DR05, V506). CHANGES THE CLUSTER.
# Dry run unless --apply. The return (RETURN_ID, return-guard.sh) gives the capture bailout-unswitch.sh undoes it from.
#
#   RETURN_ID=<id> TARGET=galera:<ns>/<galera pod> bailout-switch.sh <namespace> [--apply]
#
# Every name below is the return's legacy target's (legacy-target.sh, bound in the return's record; review V1504):
# legacy's own `moodle_bailout`, `moodle`, php, cron, pod-health-monitor and backup, or a Pass C fixture's own names, which
# have no backup and no health monitor. Nothing here can act on another legacy than the return's.
# 0. The guard (V1501): the return database must be this return's latest import, tagged `loaded` (or `handover`, when a
#    switch that stopped part-way is run again), and nothing committed. With --apply its tag becomes `handover` and the
#    journal records it BEFORE anything is granted, so from here on --abort refuses it and only legacy-cleanup.sh (which
#    switches back and proves it first) or the commit (§14.8) can follow.
# 1. GRANT the target's application account on the return database, then prove a php pod connects to it with its own
#    credentials, before anything switches.
# 2. DB_NAME=<return database> on every env consumer of the target (db-consumers.md; legacy: php, cron,
#    pod-health-monitor); wait for php.
# 3. Prove each consumer: which-db.php in every php pod; cron (at 0) through a probe pod from its own template; each
#    consumer's template. A consumer with no evidence fails the handover.
# 4. Retarget the target's database backup (legacy: moodle-db-backup-storage-config) to the return database: exactly one
#    target line, read back, the backup restarted and its rollout complete, and the target seen inside the running pod
#    (V1503). A target without a backup (a fixture) records that there is none.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
NS=${1:?namespace}
APPLY=0; [ "${2:-}" = "--apply" ] && APPLY=1
. "$HERE/rp-mariadb-target.sh"
. "$HERE/return-guard.sh"
. "$HERE/which-db.sh"
rg_load
[ "$NS" = "$RG_NS" ] || rg_die "namespace $NS is not return $RETURN_ID's ($RG_NS)"
# The target defines these; an environment value that disagrees is a mistake, not an override (V1504).
[ -z "${APP_USER:-}" ] || [ "$APP_USER" = "$RG_APP_USER" ] || rg_die "APP_USER $APP_USER is not return $RETURN_ID's ($RG_APP_USER)"
[ -z "${ENV_CONSUMERS:-}" ] || [ "$ENV_CONSUMERS" = "$LT_ENV_CONSUMERS" ] || rg_die "ENV_CONSUMERS comes from target $LT_NAME ($LT_ENV_CONSUMERS)"
[ -z "${BACKUP_CM:-}" ] || [ "$BACKUP_CM" = "$LT_BACKUP_CM" ] || rg_die "BACKUP_CM comes from target $LT_NAME (${LT_BACKUP_CM:-none})"
APP_USER=$RG_APP_USER; ENV_CONSUMERS=$LT_ENV_CONSUMERS; BACKUP_CM=$LT_BACKUP_CM; BACKUP=$LT_BACKUP
step() { echo "== $*"; }
run() { echo "   $(printf '%q ' "$@")"; if [ "$APPLY" -eq 1 ]; then "$@"; fi; }

step "0. the return: $RETURN_ID into $LT_NAME (capture $CAPTURE)"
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

step "1. grant $APP_USER on $RG_DB.* and prove a php pod ($LT_PHP) connects to it"
if [ "$APPLY" -eq 1 ]; then
  admin_sql -e "GRANT ALL PRIVILEGES ON \`$RG_DB\`.* TO '$APP_USER'@'%'"
  # shellcheck disable=SC2016  # PHP code: expanded by php, not the shell
  oc exec -n "$NS" "deploy/$LT_PHP" -c "$LT_PHP_CONTAINER" -- php -r '
    $db = $argv[1];
    $m = @new mysqli(getenv("DB_HOST"), getenv("DB_USER"), getenv("DB_PASSWORD"), $db);
    if ($m->connect_errno) { fwrite(STDERR, "cannot connect to $db: {$m->connect_error}\n"); exit(1); }
    $v = $m->query("SELECT value FROM config WHERE name = \"version\"")->fetch_row()[0];
    echo "   php connects to $db as ", getenv("DB_USER"), ", version $v\n";' -- "$RG_DB"
else
  echo "   GRANT ALL PRIVILEGES ON \`$RG_DB\`.* TO '$APP_USER'@'%'; then a mysqli connect from deploy/$LT_PHP"
fi

step "2. DB_NAME=$RG_DB on: $ENV_CONSUMERS"
for d in $ENV_CONSUMERS; do run oc set env -n "$NS" "deploy/$d" DB_NAME="$RG_DB"; done
run oc rollout status -n "$NS" "deploy/$LT_PHP" --timeout=600s

step "3. prove every consumer"
if [ "$APPLY" -eq 1 ]; then
  bad=0
  prove_php "$RG_DB" || bad=1
  prove_cron "$RG_DB" || bad=1
  for d in $ENV_CONSUMERS; do
    v=$(oc get deploy "$d" -n "$NS" -o jsonpath='{.spec.template.spec.containers[*].env[?(@.name=="DB_NAME")].value}')
    echo "   $d template DB_NAME=$v"; [ "$v" = "$RG_DB" ] || bad=1
  done
  [ "$bad" -eq 0 ] || { echo "HANDOVER NOT PROVEN: undo with bailout-unswitch.sh $NS --apply" >&2; exit 1; }
else
  echo "   which-db.php in every $LT_PHP pod; a $LT_CRON probe via oc debug; DB_NAME in each template"
fi

step "4. retarget the database backup (${BACKUP_CM:-none in target $LT_NAME}) and restart it"
if [ -z "$BACKUP" ]; then
  echo "   target $LT_NAME has no database backup (a fixture's database never enters one, §9): nothing to retarget"
  [ "$APPLY" -eq 1 ] && rg_event "handover-proven attempt=$att (no backup in target $LT_NAME)"
elif [ "$APPLY" -eq 1 ]; then
  # Exactly one `mariadb=...:<port>/<frozen db>` target line, changed and read back, then seen inside the restarted pod:
  # the substitution used to succeed silently when it matched nothing (review V1503).
  undo="undo with: RETURN_ID=$RETURN_ID TARGET=$TARGET bailout-unswitch.sh $NS --apply (or legacy-cleanup.sh)"
  from="^mariadb=[^ ]*/$RG_FROZEN_DB\$"; to="^mariadb=[^ ]*/$RG_DB\$"
  cm=$(oc get configmap "$BACKUP_CM" -n "$NS" -o json)
  count() { jq -r --arg re "$1" '(.data["backup-file"] // "") | split("\n") | map(select(test($re))) | length' <<< "$cm"; }
  nm=$(count "$from"); nb=$(count "$to")
  if [ "$nm" = 1 ] && [ "$nb" = 0 ]; then
    # resourceVersion is kept, so the replace fails if the ConfigMap changed since it was read
    jq --arg re "$from" --arg from "/$RG_FROZEN_DB\$" --arg to "/$RG_DB" \
      '.data["backup-file"] |= (split("\n") | map(if test($re) then sub($from; $to) else . end) | join("\n"))' \
      <<< "$cm" | oc replace -f -
  elif [ "$nm" = 0 ] && [ "$nb" = 1 ]; then
    echo "   already retargeted (a switch that stopped after this point); restarting and proving it"
  else
    echo "HANDOVER NOT PROVEN: $BACKUP_CM needs exactly one 'mariadb=...' target line (on $RG_FROZEN_DB: $nm, on $RG_DB: $nb); $undo" >&2; exit 1
  fi
  got=$(oc get configmap "$BACKUP_CM" -n "$NS" -o json | jq -r '.data["backup-file"] // ""')
  if ! grep -qE "$to" <<< "$got" || grep -qE "$from" <<< "$got"; then
    echo "HANDOVER NOT PROVEN: the backup target did not read back as $RG_DB; $undo" >&2; exit 1
  fi
  echo "   backup target: $(grep -E '^mariadb=' <<< "$got")"
  oc rollout restart -n "$NS" "deploy/$BACKUP"
  oc rollout status -n "$NS" "deploy/$BACKUP" --timeout=300s
  rg_wait_no_terminating "$NS" || { echo "HANDOVER NOT PROVEN: pods still terminating; $undo" >&2; exit 1; }
  seen=$(rg_mounted_list "$NS") || { echo "HANDOVER NOT PROVEN: the running backup's target can't be read; $undo" >&2; exit 1; }
  [ -n "$seen" ] && ! grep -q $'\tno$' <<< "$seen" \
    || { echo "HANDOVER NOT PROVEN: the running backup doesn't read $RG_DB ($(tr '\t\n' ': ' <<< "$seen")); $undo" >&2; exit 1; }
  echo "   the running backup reads $RG_DB"
  rg_event "handover-proven attempt=$att"
else
  echo "   backup-file: mariadb=...:<port>/$RG_FROZEN_DB -> /$RG_DB; oc rollout restart deploy/$BACKUP"
fi
[ "$APPLY" -eq 1 ] && echo "handover done and proven" || echo "dry run: nothing changed"
