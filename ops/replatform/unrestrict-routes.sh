#!/usr/bin/env bash
# Undo restrict-routes.sh (replatform runbook S15). CHANGES THE CLUSTER with --apply.
#
#   [RETURN_ID=<id> TARGET=<t>] [LEGACY_TARGET=<target>] unrestrict-routes.sh <namespace> <state dir> <route>... [--apply]
#
# Puts each Route's ip_whitelist back exactly as restrict-routes.sh recorded it: the old value, or no annotation at all.
# The record is renamed to .restored once the Route reads back correctly. Without --apply: shows the change only.
# V1501: opening legacy while it runs on a returned database is that return's commit point (§14.8). With --apply, if
# anything in the namespace names the legacy target's return database (legacy's moodle_bailout), the return's commit
# must already be recorded (RETURN_ID, TARGET; return-guard.sh commit), so abort and clean-up refuse that database from
# then on. At §13.3 legacy names only its frozen database and nothing more is needed.
# V1504: the legacy target is the return's (RETURN_ID), else LEGACY_TARGET (required in a namespace holding a Pass C
# fixture), else legacy's own; every Route named must be one of that target's (its label selector), so a fixture's Route
# can't be opened under legacy's gate, nor the reverse.
set -euo pipefail
NS=${1:?namespace}; STATE=${2:?state dir}; shift 2
APPLY=0; routes=()
for a in "$@"; do if [ "$a" = --apply ]; then APPLY=1; else routes+=("$a"); fi; done
[ "${#routes[@]}" -gt 0 ] || { echo "no Routes named" >&2; exit 2; }
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/return-guard.sh"
if [ -n "${RETURN_ID:-}" ]; then
  [ -n "${TARGET:-}" ] || { echo "RETURN_ID needs TARGET too" >&2; exit 2; }
  . "$HERE/rp-mariadb-target.sh"
  rg_load
  [ "$NS" = "$RG_NS" ] || rg_die "namespace $NS is not return $RETURN_ID's ($RG_NS)"
else
  lt_resolve "$NS"; rg_target_vars
fi
mine=$(oc get routes -n "$NS" -l "$LT_SELECTOR" -o json | jq -r '.items[].metadata.name') \
  || { echo "could not read $NS's Routes: nothing changed" >&2; exit 1; }
for r in "${routes[@]}"; do
  grep -qx -- "$r" <<< "$mine" || { echo "Route $r is not one of legacy target $LT_NAME's ($LT_SELECTOR): nothing changed" >&2; exit 1; }
done
if [ "$APPLY" -eq 1 ]; then
  named=$(rg_consumers "$NS") || { echo "could not read $NS to check for a returned database: nothing changed" >&2; exit 1; }
  if [ -n "$named" ]; then
    [ -n "${RETURN_ID:-}" ] || {
      echo "legacy names $RG_DB ($(tr '\n' ' ' <<< "$named")): give RETURN_ID and TARGET, with the return's commit recorded (return-guard.sh commit)" >&2; exit 1; }
    rg_has committed && [ "$(rg_tag_field "$(rg_tag)" 4)" = live ] \
      || rg_die "return $RETURN_ID isn't committed: record it first (RETURN_ID=$RETURN_ID TARGET=$TARGET return-guard.sh commit)"
    echo "return $RETURN_ID is committed: legacy may open on $RG_DB"
  fi
fi
KEY=haproxy.router.openshift.io/ip_whitelist
for r in "${routes[@]}"; do
  rec="$STATE/$r.ip_whitelist"
  [ -f "$rec" ] || { echo "no record for $r in $STATE" >&2; exit 1; }
  read -r kind value < "$rec" || true
  case "$kind" in
    ABSENT) arg="$KEY-"; want="" ;;
    VALUE) arg="$KEY=$value"; want="$value" ;;
    *) echo "unreadable record $rec" >&2; exit 1 ;;
  esac
  if [ "$APPLY" -eq 0 ]; then echo "Route $r: would set ${arg}"; continue; fi
  oc annotate route "$r" -n "$NS" "$arg" --overwrite
  got=$(oc get route "$r" -n "$NS" -o jsonpath="{.metadata.annotations.haproxy\.router\.openshift\.io/ip_whitelist}")
  [ "$got" = "$want" ] || { echo "Route $r: annotation reads back as '$got', expected '$want'" >&2; exit 1; }
  mv "$rec" "$rec.restored"
  echo "Route $r: ip_whitelist restored ($kind)"
done
[ "$APPLY" -eq 1 ] || echo "dry run only: rerun with --apply to change the Routes"
