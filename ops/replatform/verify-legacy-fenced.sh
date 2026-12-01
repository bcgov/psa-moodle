#!/usr/bin/env bash
# Verify the legacy fence for an abandoned return WITHOUT PHP or SQL (replatform runbook V504, V601, V704, H3).
# Read-only: only `oc get`.
#
#   [LEGACY_TARGET=<target>] verify-legacy-fenced.sh <namespace>
#
# The invariant is by backend: no Route in the namespace reaches a Service that selects the target legacy's web or php
# pods (Routes on the fence page or on the new stack both satisfy it); its cron is desired at 0 with 0 pods; and no Job
# that runs its Moodle code (mounts its code volume) is active. It stops NEW ingress only: requests legacy already
# accepted may still be running (V702), which is why legacy-cleanup.sh starts with a drain.
#
# The target (legacy-target.sh, V1504) is legacy's own objects unless LEGACY_TARGET names a Pass C fixture; in a
# namespace holding a fixture it must be given. Every read fails closed: a Route, pod or Job list that can't be read is
# a FAIL, never an empty list.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/legacy-target.sh"
. "$HERE/legacy-services.sh"
NS=${1:?namespace}
lt_resolve "$NS"
fail=0
check() { if [ "$2" -eq 0 ]; then printf 'ok    %s\n' "$1"; else printf 'FAIL  %s: %s\n' "$1" "$3"; fail=1; fi; }
echo "target: $LT_NAME (web $LT_WEB, php $LT_PHP, cron $LT_CRON)"

if services=$(legacy_services "$NS") \
   && routes=$(oc get routes -n "$NS" -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.to.name}{" "}{range .spec.alternateBackends[*]}{.name}{" "}{end}{"\n"}{end}'); then
  echo "Services reaching legacy web/php: $(echo $services)"
  routed=""
  while IFS=$'\t' read -r route backends; do
    [ -n "$route" ] || continue
    for b in $backends; do grep -qx "$b" <<< "$services" && routed="$routed $route->$b"; done
  done <<< "$routes"
  check "no Route reaches legacy" "$(if [ -z "$routed" ]; then echo 0; else echo 1; fi)" "$routed"
else
  check "no Route reaches legacy" 1 "the Deployments $LT_WEB/$LT_PHP, the Services or the Routes can't be read"
fi

desired=$(oc get deploy "$LT_CRON" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo missing)
# Count pods by the Deployment's own selector: legacy's pod labels differ between Deployments.
if csel=$(lt_selector_of "$LT_CRON" "$NS" 2>/dev/null) && pods=$(oc get pods -n "$NS" -l "$csel" -o json | jq '.items | length'); then :
else pods=unreadable; fi
check "legacy cron desired 0, no pods" "$(if [ "$desired" = 0 ] && [ "$pods" = 0 ]; then echo 0; else echo 1; fi)" "desired=$desired pods=$pods"

# Legacy Jobs that run Moodle code are the ones using legacy's code volume.
if active=$(oc get jobs -n "$NS" -o json | jq -r --arg pvc "$LT_CODE_PVC" '.items[] | select((.status.active // 0) > 0)
     | select(any(.spec.template.spec.volumes[]?; .persistentVolumeClaim.claimName == $pvc)) | .metadata.name'); then
  check "no active legacy Moodle Job" "$(if [ -z "$active" ]; then echo 0; else echo 1; fi)" "$(echo $active)"
else
  check "no active legacy Moodle Job" 1 "the Jobs can't be read"
fi

[ "$fail" -eq 0 ] && echo "LEGACY FENCED (new ingress stopped)" || { echo "LEGACY NOT FENCED"; exit 1; }
