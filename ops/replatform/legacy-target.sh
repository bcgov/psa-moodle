# shellcheck shell=bash
# Which legacy the replatform tooling operates on (replatform runbook §9 Pass C, §14; review V1504). Sourced; also a
# small command (below). Read-only.
#
# A target is a bundle, ops/replatform/targets/<name>.env, naming every legacy object, path, database and account the
# tooling touches, and the label selector that scopes captures and restores to that legacy's own objects:
#   legacy          legacy's own objects: legacy dev, test and prod use the same names, each in its own namespace
#   fixture-test    Pass C's isolated legacy fixture for test, in 950003-dev: the names it must be built with
#   fixture-prod    the same for prod's Pass C
# Before V1504 these names were written into each script, so in a namespace holding a fixture beside legacy dev, the
# tooling could only ever act on legacy dev (Codex: `LEGACY_NS=950003-dev` doesn't select the fixture).
#
# LEGACY_TARGET=<name> selects one. It is REQUIRED in a namespace that holds a Pass C fixture (any workload, Service or
# Route labelled replatform.psa-moodle/fixture), so a command meant for the fixture can never fall through to legacy dev,
# nor the reverse; elsewhere the default is `legacy`. A return binds its target and the bundle's SHA-256
# (return-guard.sh new): with RETURN_ID the return's target is used and a different LEGACY_TARGET is refused. A capture
# records its target, and state-restore.sh restores with that one only.
#
#   legacy-target.sh show <namespace>     the target that applies there, and its values
#   legacy-target.sh render <manifest>    the manifest with every ${VAR} substituted: LT_* from the target (LEGACY_TARGET
#                                         required), anything else from the environment (e.g. OPS_IMAGE); fails if any
#                                         has no value, so a Job can't be applied with an empty volume or image
#
# Provides: lt_use <name>, lt_resolve <namespace>, lt_selector_of <deployment> [<namespace>], lt_capture_target <dir>,
# and the values LT_NAME LT_SUM and the keys below. LT_TARGETS_DIR (default ./targets) exists for the local tests.
LT_HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LT_TARGETS_DIR=${LT_TARGETS_DIR:-$LT_HERE/targets}
LT_FIXTURE_LABEL=replatform.psa-moodle/fixture
LT_KEYS="LT_SELECTOR LT_PHP LT_PHP_CONTAINER LT_WEB LT_CRON LT_ENV_CONSUMERS LT_BACKUP LT_BACKUP_CM LT_CODE_PVC LT_DATA_PVC
LT_CODE LT_DATA LT_DB LT_APP_USER LT_RETURN_DB LT_IMPORT_USER"

lt_die() { echo "LEGACY TARGET: $*" >&2; exit 1; }

_lt_is() {  # <kind> <value>: the value has that kind's shape
  local n='[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?'
  case "$1" in
    name) [[ "$2" =~ ^${n}$ ]] ;;
    names) [[ "$2" =~ ^${n}( ${n})*$ ]] ;;
    optname) [ -z "$2" ] || [[ "$2" =~ ^${n}$ ]] ;;
    path) [[ "$2" =~ ^/[A-Za-z0-9_./-]*$ ]] && [[ "$2" != *..* ]] ;;
    sql) [[ "$2" =~ ^[a-z][a-z0-9_]{0,63}$ ]] ;;
    selector) [[ "$2" =~ ^!?[a-z0-9]([-a-z0-9./]*[a-z0-9])?(=[a-z0-9]([-a-z0-9_.]*[a-z0-9])?)?$ ]] ;;
    *) return 1 ;;
  esac
}

lt_use() {  # <name>: load targets/<name>.env as data (nothing in it is executed), check every value, export the choice
  local name=$1 f line k v re
  [[ "$name" =~ ^[a-z0-9-]+$ ]] || lt_die "malformed target name: $name"
  f="$LT_TARGETS_DIR/$name.env"
  [ -f "$f" ] || lt_die "no target '$name' ($f)"
  for k in $LT_KEYS; do unset "$k"; done
  re="^(LT_[A-Z_]+)=('([^']*)'|([^[:space:]'#]*))[[:space:]]*(#.*)?$"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    [[ "$line" =~ $re ]] || lt_die "$f: unreadable line: $line"
    k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[3]}${BASH_REMATCH[4]}
    [[ " $(echo $LT_KEYS) " == *" $k "* ]] || lt_die "$f: unknown key $k"
    printf -v "$k" '%s' "$v"
  done < "$f"
  for k in $LT_KEYS; do [ -n "${!k+x}" ] || lt_die "$f: $k is missing"; done
  _lt_is selector "$LT_SELECTOR" || lt_die "$f: LT_SELECTOR is not a single label term: $LT_SELECTOR"
  for k in LT_PHP LT_PHP_CONTAINER LT_WEB LT_CRON LT_CODE_PVC LT_DATA_PVC; do _lt_is name "${!k}" || lt_die "$f: $k is not a name: ${!k}"; done
  _lt_is names "$LT_ENV_CONSUMERS" || lt_die "$f: LT_ENV_CONSUMERS is not a list of names"
  for k in LT_BACKUP LT_BACKUP_CM; do _lt_is optname "${!k}" || lt_die "$f: $k is not a name: ${!k}"; done
  { [ -z "$LT_BACKUP" ] && [ -z "$LT_BACKUP_CM" ]; } || { [ -n "$LT_BACKUP" ] && [ -n "$LT_BACKUP_CM" ]; } \
    || lt_die "$f: LT_BACKUP and LT_BACKUP_CM are both set or both empty"
  for k in LT_CODE LT_DATA; do _lt_is path "${!k}" || lt_die "$f: $k is not an absolute path: ${!k}"; done
  for k in LT_DB LT_APP_USER LT_RETURN_DB LT_IMPORT_USER; do _lt_is sql "${!k}" || lt_die "$f: $k is not a database or account name: ${!k}"; done
  [ "$LT_RETURN_DB" != "$LT_DB" ] || lt_die "$f: the return database can't be the frozen one"
  [[ " $LT_ENV_CONSUMERS " == *" $LT_PHP "* ]] && [[ " $LT_ENV_CONSUMERS " == *" $LT_CRON "* ]] \
    || lt_die "$f: LT_ENV_CONSUMERS must include LT_PHP and LT_CRON"
  LT_NAME=$name
  LT_SUM=$(shasum -a 256 "$f" | cut -d' ' -f1)
  export LEGACY_TARGET=$name
}

lt_resolve() {  # <namespace>: LEGACY_TARGET if given; otherwise `legacy`, unless the namespace holds a Pass C fixture
  local ns=$1 fx
  if [ -n "${LEGACY_TARGET:-}" ]; then lt_use "$LEGACY_TARGET"; return 0; fi
  fx=$(oc get deploy,sts,cronjob,route,svc -n "$ns" -l "$LT_FIXTURE_LABEL" -o name) \
    || lt_die "could not read $ns to check for a Pass C fixture: nothing done"
  [ -z "$fx" ] || lt_die "$ns holds a Pass C fixture ($(head -3 <<< "$fx" | tr '\n' ' ')): say which legacy with LEGACY_TARGET=legacy or LEGACY_TARGET=fixture-<target>"
  lt_use legacy
}

lt_selector_of() {  # <deployment> [<namespace>]: its pods' selector as k=v,...; 1 if it can't be read or is empty
  local s
  s=$(oc get deploy "$1" -n "${2:-$NS}" -o json | jq -r '.spec.selector.matchLabels // {} | to_entries
    | map("\(.key)=\(.value)") | join(",")') || return 1
  [ -n "$s" ] || return 1
  echo "$s"
}

lt_capture_target() {  # <capture dir>: the target it was taken for (captures from before V1504 are legacy's)
  local t
  t=$(sed -n 's/^target: //p' "$1/meta.txt" 2>/dev/null | head -1)
  echo "${t:-legacy}"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  case "${1:-}" in
    show)
      [ $# -eq 2 ] || lt_die "usage: legacy-target.sh show <namespace>"
      lt_resolve "$2"
      printf '%s=%s\n' LT_NAME "$LT_NAME" LT_SUM "$LT_SUM"
      for k in $LT_KEYS; do printf '%s=%s\n' "$k" "${!k}"; done ;;
    render)
      [ $# -eq 2 ] && [ -f "$2" ] || lt_die "usage: LEGACY_TARGET=<name> [VAR=...] legacy-target.sh render <manifest>"
      [ -n "${LEGACY_TARGET:-}" ] || lt_die "render needs LEGACY_TARGET: the manifest acts on that legacy's objects"
      lt_use "$LEGACY_TARGET"
      vars=$(grep -oE '\$\{[A-Za-z_][A-Za-z0-9_]*\}' "$2" | sort -u | tr -d '${}' || true)
      list=""
      for v in $vars; do
        [ -n "${!v:-}" ] || lt_die "$2 uses \${$v}, which has no value (target $LT_NAME, or the environment)"
        export "${v?}"; list="$list \${$v}"
      done
      if [ -n "$list" ]; then envsubst "$list" < "$2"; else cat "$2"; fi ;;
    *) lt_die "usage: legacy-target.sh show <namespace> | render <manifest> (see the header)" ;;
  esac
fi
