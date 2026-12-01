# shellcheck shell=bash
# Sourced: list the Services whose selector reaches legacy web or php pods (replatform runbook V704).
#   legacy_services <namespace>   prints one Service name per line; 1 if a Deployment or the Services can't be read
# A Service reaches legacy if its selector is a subset of the labels of a pod from the target's web or php Deployment
# (legacy-target.sh: LT_WEB, LT_PHP; selected by their own pod templates, so it works while they are scaled to 0 too).
# Fails closed (V1504): a missing Deployment used to be skipped, and with both missing nothing could ever "reach legacy".
legacy_services() {
  local ns=$1 labels d l
  [ -n "${LT_NAME:-}" ] || { echo "legacy_services: no legacy target loaded" >&2; return 1; }
  labels="[]"
  for d in "$LT_WEB" "$LT_PHP"; do
    l=$(oc get deploy "$d" -n "$ns" -o json | jq -c '.spec.template.metadata.labels // {}') || return 1
    labels=$(jq -c --argjson l "$l" '. + [$l]' <<< "$labels")
  done
  oc get svc -n "$ns" -o json | jq -r --argjson pods "$labels" '.items[]
    | select(.spec.selector != null)
    | . as $s | select(any($pods[]; . as $l | ($s.spec.selector | to_entries | all(.value == $l[.key]))))
    | .metadata.name'
}
