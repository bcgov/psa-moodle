#!/usr/bin/env bash
# Restore LEGACY state exactly from a named capture (replatform runbook S14).
#
#   state-restore.sh <namespace> <name> [<helm release of the new stack>] [--apply]
#
# The capture's own target (legacy-target.sh, V1504; captures from before V1504 are legacy's) decides which php,
# maintenance paths and cron workers are used; LEGACY_TARGET, if given, must be that target, and the target's bundle
# must be the one the capture recorded. A capture only holds its target's objects, so a fixture's restore can't touch
# legacy dev, nor the reverse.
#
# Without --apply it is a dry run: it compares the capture with the cluster and prints each difference and the command
# that would fix it. With --apply it runs those commands, then compares again and fails unless the namespace now matches
# the capture. Every change needs its own approval (CLAUDE.md).
# Exit status: 0 matches (or restored and matching); 3 dry run with differences; anything else is a failure. A read or
# apply error stops it (only NotFound counts as missing), and with --apply, php not rolling out or maintenance not
# restorable and read back stops it BEFORE cron and Routes (review V1503).
#
# Restored: legacy Deployment/StatefulSet replicas; each legacy container's env array (DB_NAME, MANUAL_MODE) when it
# differs; legacy CronJob suspend flags; every Route captured (whole object: backend, alternates, annotations, TLS);
# legacy maintenance mode (file and setting). Objects of the new stack's Helm release are skipped: Helm owns them,
# and writer-fence.sh / writer-unfence.sh drive them (V501).
#
# RESTORE_SCOPE is REQUIRED (review V1005): `all`, or a comma list of replicas,env,cronjobs,configmaps,routes,maintenance.
# For example RESTORE_SCOPE=routes when abandoning a return, RESTORE_SCOPE=env,configmaps in bailout-unswitch.sh.
#
# Order (V1005, S14): ingress stays where it is until legacy is back in its captured maintenance state.
#   1. container env and ConfigMaps;  2. replicas, except cron workers (CRON_WORKLOADS, default the target's cron);
#   3. wait for legacy php;  4. maintenance mode, switching without an unprotected interval;
#   5. cron workers' replicas and CronJob suspend flags;  6. Routes, last.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/legacy-target.sh"
NS=${1:?namespace}
NAME=${2:?capture name}
REL=""
APPLY=0
for a in "${@:3}"; do
  case "$a" in --apply) APPLY=1 ;; *) REL=$a ;; esac
done
CAP="$HOME/Moodle/private-backups/state-$NS-$NAME"
[ -d "$CAP" ] || { echo "no capture $CAP" >&2; exit 1; }
(cd "$CAP" && shasum -a 256 -c SHA256SUMS >/dev/null) || { echo "capture checksums do not match" >&2; exit 1; }
CAPTARGET=$(lt_capture_target "$CAP")
[ -z "${LEGACY_TARGET:-}" ] || [ "$LEGACY_TARGET" = "$CAPTARGET" ] \
  || { echo "capture '$NAME' is target $CAPTARGET's, not LEGACY_TARGET=$LEGACY_TARGET's: nothing done" >&2; exit 1; }
lt_use "$CAPTARGET"
capsum=$(sed -n 's/^target_sum: //p' "$CAP/meta.txt" | head -1)
[ -z "$capsum" ] || [ "$capsum" = "$LT_SUM" ] \
  || { echo "target $LT_NAME's bundle has changed since capture '$NAME' was taken: nothing done" >&2; exit 1; }
[ -n "${RESTORE_SCOPE:-}" ] || { echo "RESTORE_SCOPE is required: all, or a list of replicas,env,cronjobs,configmaps,routes,maintenance" >&2; exit 2; }
[ "$RESTORE_SCOPE" = all ] && RESTORE_SCOPE=replicas,env,cronjobs,configmaps,routes,maintenance
for x in ${RESTORE_SCOPE//,/ }; do
  case "$x" in replicas|env|cronjobs|configmaps|routes|maintenance) ;; *) echo "unknown RESTORE_SCOPE item: $x" >&2; exit 2 ;; esac
done
SCOPE=",$RESTORE_SCOPE,"
CRON_WORKLOADS=" ${CRON_WORKLOADS:-Deployment/$LT_CRON} "
in_scope() { [[ "$SCOPE" == *",$1,"* ]]; }
TMP=$(mktemp -d "$HOME/Moodle/private-backups/.restore-XXXXXX"); trap 'rm -rf "$TMP"' EXIT
changes=0

do_cmd() { # description, command...
  changes=$((changes + 1))
  echo "DIFF  $1"
  echo "      $(printf '%q ' "${@:2}")"
  if [ "$APPLY" -eq 1 ]; then "${@:2}"; fi
}
is_release() { # labels json -> true if the object belongs to the new stack's release, or to its Crunchy cluster (whose
  # own objects, such as the backup CronJobs, carry the operator's label instead; Pass B, 2026-11-26)
  [ -n "$REL" ] && [ "$(jq -r --arg r "$REL" '(.["app.kubernetes.io/instance"] == $r)
    or (.["postgres-operator.crunchydata.com/cluster"] == ($r + "-pg"))' <<< "${1:-{\}}")" = "true" ]
}

# 1. Container env (workloads) and, below, ConfigMaps.
current=$(oc get deploy,sts -n "$NS" -o json)
is_cron() { [[ "$CRON_WORKLOADS" == *" $1 "* ]]; }
replicas_step() { # $1 = cron | other
  while read -r item; do
    kind=$(jq -r .kind <<< "$item"); name=$(jq -r .name <<< "$item"); labels=$(jq -c .labels <<< "$item")
    lkind=$(tr '[:upper:]' '[:lower:]' <<< "$kind")   # macOS bash 3.2 has no ${var,,}
    is_release "$labels" && continue
    if is_cron "$kind/$name"; then [ "$1" = cron ] || continue; else [ "$1" = other ] || continue; fi
    live=$(jq -c --arg k "$kind" --arg n "$name" '.items[] | select(.kind == $k and .metadata.name == $n)' <<< "$current")
    [ -n "$live" ] || continue
    want=$(jq -r .replicas <<< "$item"); have=$(jq -r .spec.replicas <<< "$live")
    [ "$want" != "$have" ] && do_cmd "$kind/$name replicas $have -> $want" oc scale -n "$NS" "$lkind/$name" --replicas="$want"
  done < <(jq -c '.[]' "$CAP/workloads.json")
  return 0   # a last `[ ] && do_cmd` that found nothing to do must not stop the script under set -e
}
while read -r item; do
  kind=$(jq -r .kind <<< "$item"); name=$(jq -r .name <<< "$item"); labels=$(jq -c .labels <<< "$item")
  lkind=$(tr '[:upper:]' '[:lower:]' <<< "$kind")
  is_release "$labels" && continue
  live=$(jq -c --arg k "$kind" --arg n "$name" '.items[] | select(.kind == $k and .metadata.name == $n)' <<< "$current")
  if [ -z "$live" ]; then echo "MISSING $kind/$name (not recreated by this script)"; changes=$((changes + 1)); continue; fi
  n=$(jq '.env | length' <<< "$item")
  in_scope env || n=0
  for ((i = 0; i < n; i++)); do
    cname=$(jq -r ".env[$i].container" <<< "$item"); wantenv=$(jq -c ".env[$i].env" <<< "$item")
    idx=$(jq --arg c "$cname" '[.spec.template.spec.containers[].name] | index($c)' <<< "$live")
    haveenv=$(jq -c --argjson i "$idx" '.spec.template.spec.containers[$i].env // []' <<< "$live")
    if [ "$(jq -S . <<< "$wantenv")" != "$(jq -S . <<< "$haveenv")" ]; then
      jq -n --argjson i "$idx" --argjson v "$wantenv" \
        '[{op: "replace", path: "/spec/template/spec/containers/\($i)/env", value: $v}]' > "$TMP/$kind-$name-$i.json"
      do_cmd "$kind/$name container $cname env differs ($(jq -r '[.[].name] | join(",")' <<< "$wantenv"))" \
        oc patch -n "$NS" "$lkind/$name" --type=json --patch-file="$TMP/$kind-$name-$i.json"
    fi
  done
done < <(jq -c '.[]' "$CAP/workloads.json")

# 1b. ConfigMaps that select a database (db-consumers.md), data exactly as captured. Older captures have none.
if in_scope configmaps && [ -f "$CAP/configmaps.json" ]; then
  while read -r cm; do
    name=$(jq -r .name <<< "$cm"); want=$(jq -S .data <<< "$cm")
    # A failed read is not a difference (Pass B run 2 reported a phantom one): retry once, and stop if it still fails.
    # Only NotFound counts as missing.
    if ! live=$(oc get configmap "$name" -n "$NS" -o json 2>"$TMP/cm-err"); then
      sleep 2
      if ! live=$(oc get configmap "$name" -n "$NS" -o json 2>"$TMP/cm-err"); then
        grep -q NotFound "$TMP/cm-err" && live='{}' \
          || { echo "ERROR ConfigMap/$name could not be read: $(head -1 "$TMP/cm-err")" >&2; exit 1; }
      fi
    fi
    have=$(jq -S '.data // {}' <<< "$live")
    if [ "$want" != "$have" ]; then
      jq -n --argjson d "$want" '{data: $d}' > "$TMP/cm-$name.json"
      do_cmd "ConfigMap/$name data differs" oc patch -n "$NS" "configmap/$name" --type=merge --patch-file="$TMP/cm-$name.json"
    fi
  done < <(jq -c '.[]' "$CAP/configmaps.json")
fi

# 2. Replicas, except cron workers.
in_scope replicas && replicas_step other

# 3. Wait for legacy php before touching maintenance (apply only). From here on, anything unresolved stops the restore
# BEFORE cron and Routes, so nothing reopens on a state that isn't the captured one (review V1503).
stop_before_ingress() { echo "STOP: $1. Cron and Routes were NOT restored." >&2; exit 1; }
if [ "$APPLY" -eq 1 ] && in_scope maintenance && in_scope replicas; then
  oc rollout status "deploy/$LT_PHP" -n "$NS" --timeout=10m || stop_before_ingress "legacy php ($LT_PHP) did not finish rolling out"
fi

# 4. Legacy maintenance mode. Needs legacy php running; in a dry run that is reported, never guessed, and with --apply
# it stops the restore. Every switch keeps some maintenance active throughout (V1005): Moodle's --enableold sets the web
# setting and leaves the CLI file, so going from CLI to web maintenance is --enableold first and then removing the file,
# never --disable in between. After an apply, the mode must read back as captured.
wantfile=$(jq -r .climaintenance_file "$CAP/maintenance.json"); wantset=$(jq -r .maintenance_enabled "$CAP/maintenance.json")
if in_scope maintenance && [ "$wantfile" != "null" ]; then
  if [ "$(oc get deploy "$LT_PHP" -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" = "" ]; then
    [ "$APPLY" -eq 1 ] && stop_before_ingress "maintenance can't be restored: legacy php is not ready or unreadable (captured file=$wantfile setting=$wantset)"
    echo "SKIP  maintenance: legacy php not ready (captured file=$wantfile setting=$wantset)"; changes=$((changes + 1))
  else
    mphp() { oc exec -n "$NS" "deploy/$LT_PHP" -c "$LT_PHP_CONTAINER" -- php "$LT_CODE/admin/cli/maintenance.php" "$@"; }
    readfile() { oc exec -n "$NS" "deploy/$LT_PHP" -c "$LT_PHP_CONTAINER" -- sh -c "test -f $LT_DATA/climaintenance.html && echo true || echo false"; }
    readset() { oc exec -n "$NS" "deploy/$LT_PHP" -c "$LT_PHP_CONTAINER" -- php "$LT_CODE/admin/cli/cfg.php" --name=maintenance_enabled 2>/dev/null | tail -1; }
    havefile=$(readfile); haveset=$(readset)
    if [ "$wantfile" != "$havefile" ] || [ "$wantset" != "$haveset" ]; then
      if [ "$wantfile" = true ]; then
        do_cmd "maintenance $havefile/$haveset -> CLI ($wantfile/$wantset)" mphp --enable
      elif [ "$wantset" != "0" ] && [ -n "$wantset" ]; then
        [ "$haveset" = 1 ] || do_cmd "maintenance $havefile/$haveset -> web: set it first" mphp --enableold
        [ "$havefile" = true ] && do_cmd "maintenance -> web: then remove the CLI file" \
          oc exec -n "$NS" "deploy/$LT_PHP" -c "$LT_PHP_CONTAINER" -- rm -f "$LT_DATA/climaintenance.html"
      else
        do_cmd "maintenance $havefile/$haveset -> off" mphp --disable
      fi
      if [ "$APPLY" -eq 1 ]; then
        nowfile=$(readfile); nowset=$(readset)
        [ "$nowfile" = "$wantfile" ] && [ "$nowset" = "$wantset" ] \
          || stop_before_ingress "maintenance reads back as file=$nowfile setting=$nowset, not the captured $wantfile/$wantset"
      fi
    fi
  fi
fi

# 5. Cron workers' replicas, then CronJobs: only once maintenance is as captured.
in_scope replicas && replicas_step cron

# 5b. CronJobs.
in_scope cronjobs && while read -r cj; do
  is_release "$(jq -c .labels <<< "$cj")" && continue
  name=$(jq -r .name <<< "$cj"); want=$(jq -r .suspend <<< "$cj")
  # A failed read is not a difference: only NotFound counts as missing (V1503).
  if ! have=$(oc get cronjob "$name" -n "$NS" -o jsonpath='{.spec.suspend}' 2>"$TMP/cj-err"); then
    grep -q NotFound "$TMP/cj-err" || { echo "ERROR CronJob/$name could not be read: $(head -1 "$TMP/cj-err")" >&2; exit 1; }
    echo "MISSING CronJob/$name (not recreated by this script)"; changes=$((changes + 1)); continue
  fi
  [ "$have" = "" ] && have=false
  [ "$want" != "$have" ] && do_cmd "CronJob/$name suspend $have -> $want" \
    oc patch -n "$NS" "cronjob/$name" --type=merge -p "{\"spec\":{\"suspend\":$want}}"
done < <(jq -c '.[]' "$CAP/cronjobs.json")

# 6. Routes, LAST: whole objects, exactly as captured.
in_scope routes && while read -r route; do
  name=$(jq -r .metadata.name <<< "$route")
  is_release "$(jq -c '.metadata.labels // {}' <<< "$route")" && continue   # the release's own Route is Helm's
  # A failed read is not a missing Route: only NotFound is (V1503).
  if raw=$(oc get route "$name" -n "$NS" -o json 2>"$TMP/rt-err"); then
    live=$(jq -c 'del(.status, .metadata.resourceVersion, .metadata.uid, .metadata.creationTimestamp, .metadata.generation,
      .metadata.managedFields)' <<< "$raw")
  else
    grep -q NotFound "$TMP/rt-err" || { echo "ERROR Route/$name could not be read: $(head -1 "$TMP/rt-err")" >&2; exit 1; }
    live=""
  fi
  # Ignore kubectl's last-applied-configuration: `oc replace` rewrites it whenever it exists, so a restored Route could
  # never compare equal (Pass B window 1, 2026-11-26). It is tooling bookkeeping, not routing.
  cmp() { jq -S '{spec, annotations: (.metadata.annotations // {} | del(.["openshift.io/host.generated"], .["kubectl.kubernetes.io/last-applied-configuration"])), labels: (.metadata.labels // {})}'; }
  if [ -z "$live" ] || [ "$(cmp <<< "$route")" != "$(cmp <<< "$live")" ]; then
    echo "$route" > "$TMP/route-$name.json"
    if [ -z "$live" ]; then
      do_cmd "Route/$name missing" oc create -n "$NS" -f "$TMP/route-$name.json"
    else
      do_cmd "Route/$name differs (backend now $(jq -r .spec.to.name <<< "$live"), captured $(jq -r .spec.to.name <<< "$route"))" \
        oc replace -n "$NS" -f "$TMP/route-$name.json"
    fi
  fi
done < <(jq -c '.[]' "$CAP/routes.json")

if [ "$changes" -eq 0 ]; then echo "matches capture '$NAME'"; exit 0; fi
if [ "$APPLY" -eq 0 ]; then echo "$changes difference(s); dry run, nothing changed"; exit 3; fi
# After an apply, compare again: success means the namespace now matches the capture in every scope restored (V1503).
echo "applied $changes change(s); comparing with capture '$NAME' again"
if RESTORE_SCOPE=$RESTORE_SCOPE "$0" "$NS" "$NAME" ${REL:+"$REL"}; then echo "restored: matches capture '$NAME'"; exit 0; fi
echo "POST-APPLY COMPARISON FAILED: the namespace still differs from capture '$NAME' (listed above)" >&2
exit 1
