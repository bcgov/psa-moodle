#!/usr/bin/env bash
# Infrastructure-only legacy fence for an abandoned return (replatform runbook V601, H3, §14 "Abandon and resume").
# OpenShift API only: works with legacy PHP or Galera down. CHANGES THE CLUSTER. Dry run unless --apply.
#
#   [LEGACY_TARGET=<target>] legacy-fence-infra.sh <namespace> <fence Service> [--apply]
#
# Points every Route that reaches the target legacy's web or php (primary or alternate backend) at the fence Service,
# scales its cron to 0, then runs verify-legacy-fenced.sh. The target (legacy-target.sh, V1504) is legacy's own objects
# unless LEGACY_TARGET names a Pass C fixture; in a namespace holding a fixture it must be given.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/legacy-target.sh"
. "$HERE/legacy-services.sh"
NS=${1:?namespace}
FENCE=${2:?fence Service}
APPLY=0; [ "${3:-}" = "--apply" ] && APPLY=1
lt_resolve "$NS"
run() { echo "   $(printf '%q ' "$@")"; if [ "$APPLY" -eq 1 ]; then "$@"; fi; }
echo "target: $LT_NAME (web $LT_WEB, php $LT_PHP, cron $LT_CRON)"

oc get svc "$FENCE" -n "$NS" >/dev/null || { echo "fence Service $FENCE not found" >&2; exit 1; }
port=$(oc get svc "$FENCE" -n "$NS" -o jsonpath='{.spec.ports[0].targetPort}')
[[ $port =~ ^[0-9]+$ ]] || port="\"$port\""
services=$(legacy_services "$NS") || { echo "could not read $LT_WEB/$LT_PHP or the Services: nothing changed" >&2; exit 1; }
routes=$(oc get routes -n "$NS" -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.to.name}{" "}{range .spec.alternateBackends[*]}{.name}{" "}{end}{"\n"}{end}') \
  || { echo "could not read the Routes: nothing changed" >&2; exit 1; }

while IFS=$'\t' read -r route backends; do
  [ -n "$route" ] || continue
  hit=0; for b in $backends; do grep -qx "$b" <<< "$services" && hit=1; done
  [ "$hit" -eq 1 ] || continue
  echo "Route $route reaches legacy ($backends) -> $FENCE"
  run oc patch route "$route" -n "$NS" --type=json -p "[
    {\"op\":\"replace\",\"path\":\"/spec/to\",\"value\":{\"kind\":\"Service\",\"name\":\"$FENCE\",\"weight\":100}},
    {\"op\":\"replace\",\"path\":\"/spec/port\",\"value\":{\"targetPort\":$port}}]"
  if [ "$APPLY" -eq 1 ]; then
    oc patch route "$route" -n "$NS" --type=json -p '[{"op":"remove","path":"/spec/alternateBackends"}]' 2>/dev/null || true
  fi
done <<< "$routes"

[ "$(oc get deploy "$LT_CRON" -n "$NS" -o jsonpath='{.spec.replicas}')" = 0 ] || run oc scale -n "$NS" "deploy/$LT_CRON" --replicas=0

if [ "$APPLY" -eq 1 ]; then
  csel=$(lt_selector_of "$LT_CRON" "$NS") || { echo "could not read deploy/$LT_CRON's selector" >&2; exit 1; }
  for _ in $(seq 1 30); do
    [ "$(oc get pods -n "$NS" -l "$csel" -o json | jq '.items | length')" = 0 ] && break; sleep 5
  done
  "$HERE/verify-legacy-fenced.sh" "$NS"
else
  echo "dry run: nothing changed"
fi
