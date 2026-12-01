#!/usr/bin/env bash
# Shared proof helpers for bailout-switch.sh and bailout-unswitch.sh (runbook §14.6, V506, DR01). Sourced, not run.
# Needs NS, HERE and a loaded legacy target (legacy-target.sh: LT_PHP, LT_PHP_CONTAINER, LT_CRON; review V1504: these
# were legacy's own `php` and `cron`, so a Pass C fixture's return could only ever prove legacy dev). Read-only except
# the short-lived `oc debug` probe pod.
#
#   prove_php <db>    wait until no php pod is terminating (PROVE_WAIT s, default 300; 1 if one still is), then
#                     which-db.php in every php pod (selected by the php Deployment's own selector); 1 if any is not on
#                     <db> or can't be asked
#   prove_cron <db>   a probe pod from cron's own template (cron stays at 0); 1 unless it connects to <db>
#
# Pass B run 2 (2026-11-27) found both proofs broken: the pod list included a pod still terminating after
# `rollout status` returned, and `oc debug -- <command>` does not pass stdin, so the probe's php never got its script.
# The probe now passes which-db.php as `php -r` code (opening tag removed).

prove_php() {
  local want=$1 bad=0 pod out pods n waited=0 sel
  sel=$(lt_selector_of "$LT_PHP") || { echo "   php: deploy/$LT_PHP or its selector can't be read" >&2; return 1; }
  # A terminating pod may still be serving with the old environment: wait it out (PROVE_WAIT s, default 300), and fail
  # if it is still there (review V1503: the wait used to end without failing).
  while :; do
    n=$(oc get pods -n "$NS" -l "$sel" -o json | jq '[.items[] | select(.metadata.deletionTimestamp != null)] | length') \
      || { echo "   php: pods unreadable" >&2; return 1; }
    [ "$n" = 0 ] && break
    [ "$waited" -ge "${PROVE_WAIT:-300}" ] && { echo "   php: $n pod(s) still terminating after ${PROVE_WAIT:-300} s: not proven" >&2; return 1; }
    sleep 5; waited=$((waited + 5))
  done
  pods=$(oc get pods -n "$NS" -l "$sel" -o json | jq -r '.items[] | select(.metadata.deletionTimestamp == null) | .metadata.name') \
    || { echo "   php: pods unreadable" >&2; return 1; }
  [ -n "$pods" ] || { echo "   php: no running pod" >&2; return 1; }
  for pod in $pods; do
    out=$(oc exec -i -n "$NS" "$pod" -c "$LT_PHP_CONTAINER" -- php < "$HERE/which-db.php") || { echo "   php $pod: which-db.php failed" >&2; bad=1; continue; }
    echo "   php $pod: $out"
    grep -q "^dbname=$want .*connected=yes" <<< "$out" || bad=1
  done
  return $bad
}

prove_cron() {
  local want=$1 code out
  code=$(sed '1{/^<?php/d;}' "$HERE/which-db.php")
  out=$(oc debug -n "$NS" "deploy/$LT_CRON" --one-container -- php -r "$code" 2>/dev/null | grep '^dbname=' || true)
  echo "   cron probe: ${out:-no output}"
  grep -q "^dbname=$want .*connected=yes" <<< "$out"
}
