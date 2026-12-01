#!/usr/bin/env bash
# shellcheck shell=bash
# Return guard (replatform runbook §14; review V1501): a return's identity, its durable state, and the FRESH proof required
# before anything creates, hands over or drops the return database (legacy's `moodle_bailout`). Fail-closed: a read that
# fails, an object that names the database, a terminating pod or any mismatch means STOP, and nothing is changed.
#
#   TARGET=<t> [LEGACY_TARGET=<target>] return-guard.sh new <namespace> <capture> <frozen-checksum file>
#                                                       §14.0: start a return; prints RETURN_ID
#   RETURN_ID=<id> TARGET=<t> return-guard.sh status    the record, the journal and the database's tag (read-only)
#   RETURN_ID=<id> TARGET=<t> return-guard.sh check     the fresh proof a drop would need, nothing changed (read-only)
#   RETURN_ID=<id> TARGET=<t> return-guard.sh commit    §14.8, before unrestrict-routes.sh: legacy runs on the returned
#                                                       database from now on; abort and clean-up refuse it for good
#   RETURN_ID=<id> TARGET=<t> return-guard.sh close     end a return that was never handed over and whose database is gone
#
# TARGET is as in rp-mariadb-target.sh (galera:<ns>/<pod> or local:<container>). LEGACY_TARGET is the legacy returned
# into (legacy-target.sh, review V1504): legacy's own objects by default, or a Pass C fixture, which is required by name
# in a namespace holding one. It decides the return database, the import account, the application account, the frozen
# database, the consumers and the backup. Afterwards the return's record decides, and a different LEGACY_TARGET is refused.
#
# Identity. `new` writes a private record, ~/Moodle/private-backups/returns/<RETURN_ID>/record.env (read-only once
# written), binding: the cluster (API server), the workload namespace, the legacy target (its name and the bundle's
# SHA-256), the database server (TARGET's Galera namespace or local container), the capture (SHA-256 of its SHA256SUMS,
# and the capture must be the target's), the frozen-checksum record (SHA-256) and, from the first import, the dump
# (SHA-256). Every script that uses the return checks every binding first; RETURN_ID replaces CAPTURE and LEGACY_TARGET.
# One open return at a time per return database on a server: its name is fixed per target.
#
# State. An append-only journal (events.log) and, durably on the database server itself, the database's COMMENT:
#   psa-return id=<RETURN_ID> attempt=<n> nonce=<16 hex> state=<loading|loaded|handover|live>
# Each import attempt has a new nonce, so a database is this attempt's only if its comment carries the attempt's nonce:
# a stale journal, another return's database or a hand-made one never match. `handover` is set before the switch grants
# anything; `live` by `commit`. Ordinary abort and clean-up refuse `live` (and anything committed in the journal), even in
# maintenance with nobody connected: retiring a live returned database is a separately planned change with its own
# backup. There is no force flag.
#
# The fresh proof (rg_prove_disuse), immediately before an import or a drop; completed checklist marks are not proof:
#   ownership    the tag is this return's latest attempt and in a state the operation allows; nothing committed
#   pods         none terminating (their environment can't be proven current), waiting up to RG_TERMINATING_WAIT s
#   consumers    no workload template (Deployments, StatefulSets, DaemonSets, CronJobs, DeploymentConfigs, live
#                ReplicaSets and Jobs, at any replica count), pod, ConfigMap or Secret they reference names the
#                database; Secrets are read only to test for the name, never printed
#   mounted      each running pod that mounts a database-selecting ConfigMap (db-consumers.md; the backup mounts its
#                file with subPath, which never follows the ConfigMap) sees a file that doesn't name it
#   fence        verify-legacy-fenced.sh passes for the target, and its application account has no connection on any node
#   connections  on EVERY node: none with the database as default, none by the import account
#   privileges   no account but the import account holds a privilege that applies to the database
#   Galera       every node Primary and Synced
# The drop itself re-reads the tag in the same SQL session and drops only if it is unchanged (rg_drop).
#
# Sourced by bailout-import.sh, bailout-switch.sh, legacy-cleanup.sh and unrestrict-routes.sh (after
# rp-mariadb-target.sh, for admin_sql and each_node_sql). Local negative tests: test-return-guard.sh.
set -o pipefail

RG_HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
RG_ROOT=${RG_ROOT:-$HOME/Moodle/private-backups/returns}
. "$RG_HERE/legacy-target.sh"
# The names below come from the legacy target (rg_target_vars), never from the environment: set by rg_new and rg_load.
RG_DB=""; RG_IMPORT_USER=""; RG_DB_CONFIGMAPS=""
RG_TAG_RE='^present psa-return id=([a-z0-9-]+-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{4}) attempt=([0-9]+) nonce=([0-9a-f]{16}) state=(loading|loaded|handover|live)$'

rg_die() { echo "RETURN GUARD: $*" >&2; exit 1; }
rg_target_vars() {  # after lt_use / lt_resolve: the return's names are the target's
  RG_DB=$LT_RETURN_DB; RG_IMPORT_USER=$LT_IMPORT_USER; RG_DB_CONFIGMAPS=$LT_BACKUP_CM
}
_rg_need() {  # every name-matching check needs the target's names: an empty one would match everything
  [ -n "$RG_DB" ] && [ -n "$RG_IMPORT_USER" ] || { echo "return guard: no legacy target loaded" >&2; return 1; }
}
rg_sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
rg_get() { sed -n "s/^$1=//p" "$RG_REC" | head -1; }
rg_event() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*" >> "$RG_LOG"; }
rg_has() { awk -v e="$1" '$2 == e {f = 1} END {exit !f}' "$RG_LOG"; }
rg_scope() {  # the database server TARGET names: galera:<namespace> or local:<container>
  case "${TARGET:-}" in
    galera:?*/?*) local s=${TARGET#galera:}; echo "galera:${s%%/*}" ;;
    local:?*) echo "$TARGET" ;;
    *) return 1 ;;
  esac
}
rg_attempt() {  # "<n> <nonce>" of the latest import attempt in the journal ("0 -" before the first)
  awk '$2 == "attempt" {n = $3; c = $4} END {sub(/^n=/, "", n); sub(/^nonce=/, "", c); print (n == "" ? 0 : n), (c == "" ? "-" : c)}' "$RG_LOG"
}
rg_tag() {  # "absent", or "present <comment>"; fails if the server can't be read
  local out
  _rg_need || return 1
  out=$(admin_sql -N -B -e "SELECT CONCAT('present ', SCHEMA_COMMENT) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '$RG_DB'") || return 1
  if [ -z "$out" ]; then echo absent; else echo "$out"; fi
}
rg_tag_field() { if [[ "$1" =~ $RG_TAG_RE ]]; then echo "${BASH_REMATCH[$2]}"; fi; }   # 1 id, 2 attempt, 3 nonce, 4 state
rg_tag_mine() {  # the tag names this return's latest attempt
  local att nonce
  read -r att nonce < <(rg_attempt)
  [[ "$1" =~ $RG_TAG_RE ]] && [ "${BASH_REMATCH[1]}" = "$RETURN_ID" ] && [ "${BASH_REMATCH[2]}" = "$att" ] && [ "${BASH_REMATCH[3]}" = "$nonce" ]
}
rg_set_tag() {  # <state> <attempt> <nonce>, then read it back
  local want="psa-return id=$RETURN_ID attempt=$2 nonce=$3 state=$1"
  admin_sql -e "ALTER DATABASE \`$RG_DB\` COMMENT '$want'" || return 1
  [ "$(rg_tag)" = "present $want" ] || { echo "the tag of $RG_DB did not read back as: $want" >&2; return 1; }
}

# rg_load: RETURN_ID must name a record whose every binding matches this context. Sets RG_DIR, RG_REC, RG_LOG, RG_NS,
# RG_APP_USER, RG_FROZEN, RG_FROZEN_DB, RG_CAPTURE; exports CAPTURE (refusing a different one given by hand).
rg_load() {
  local scope server cap pod gns tname
  [ -n "${RETURN_ID:-}" ] || rg_die "RETURN_ID is required (return-guard.sh new prints it)"
  [[ "$RETURN_ID" =~ ^[a-z0-9-]+-[0-9]{8}T[0-9]{6}Z-[0-9a-f]{4}$ ]] || rg_die "malformed RETURN_ID: $RETURN_ID"
  RG_DIR="$RG_ROOT/$RETURN_ID"; RG_REC="$RG_DIR/record.env"; RG_LOG="$RG_DIR/events.log"
  [ -f "$RG_REC" ] && [ -f "$RG_LOG" ] || rg_die "no record of return $RETURN_ID under $RG_ROOT"
  ! grep -qvE '^[A-Z_]+=[^[:space:]]*$' "$RG_REC" || rg_die "record $RG_REC is malformed"
  [ "$(rg_get RETURN_ID)" = "$RETURN_ID" ] || rg_die "record $RG_REC names another return"
  tname=$(rg_get TARGET_NAME)
  [ -n "$tname" ] || rg_die "record $RG_REC names no legacy target (made before V1504): finish or close it with the tools of that time"
  [ -z "${LEGACY_TARGET:-}" ] || [ "$LEGACY_TARGET" = "$tname" ] \
    || rg_die "return $RETURN_ID is into target $tname, not LEGACY_TARGET=$LEGACY_TARGET"
  lt_use "$tname"
  [ "$LT_SUM" = "$(rg_get TARGET_SUM)" ] || rg_die "target $tname's bundle has changed since the return began"
  rg_target_vars
  [ "$(rg_get DB)" = "$RG_DB" ] && [ "$(rg_get IMPORT_USER)" = "$RG_IMPORT_USER" ] || rg_die "record names another database or import account"
  [ "$(rg_get APP_USER)" = "$LT_APP_USER" ] && [ "$(rg_get FROZEN_DB)" = "$LT_DB" ] \
    || rg_die "record's application account or frozen database is not target $tname's"
  scope=$(rg_scope) || rg_die "TARGET must be galera:<ns>/<pod> or local:<container>"
  [ "$scope" = "$(rg_get SCOPE)" ] || rg_die "TARGET's server ($scope) is not this return's ($(rg_get SCOPE))"
  server=$(oc whoami --show-server) || rg_die "could not read the cluster identity (oc whoami --show-server)"
  [ "$server" = "$(rg_get SERVER)" ] || rg_die "logged in to $server; return $RETURN_ID belongs to $(rg_get SERVER)"
  RG_NS=$(rg_get NS); RG_APP_USER=$(rg_get APP_USER); RG_FROZEN=$(rg_get FROZEN)
  # shellcheck disable=SC2034  # used by the scripts that source this one
  RG_FROZEN_DB=$(rg_get FROZEN_DB)
  RG_CAPTURE=$(rg_get CAPTURE)
  cap="$HOME/Moodle/private-backups/state-$RG_NS-$RG_CAPTURE"
  [ -f "$cap/SHA256SUMS" ] && [ "$(rg_sha "$cap/SHA256SUMS")" = "$(rg_get CAPTURE_SUM)" ] \
    && (cd "$cap" && shasum -a 256 -c SHA256SUMS >/dev/null 2>&1) \
    || rg_die "capture $RG_CAPTURE is missing or has changed since the return began"
  [ -f "$RG_FROZEN" ] && [ "$(rg_sha "$RG_FROZEN")" = "$(rg_get FROZEN_SUM)" ] \
    || rg_die "frozen-checksum record $RG_FROZEN is missing or has changed since the return began"
  if [ -n "${CAPTURE:-}" ] && [ "$CAPTURE" != "$RG_CAPTURE" ]; then rg_die "CAPTURE=$CAPTURE is not this return's capture ($RG_CAPTURE)"; fi
  export CAPTURE=$RG_CAPTURE
  case "$TARGET" in galera:*)
    pod=${TARGET#*/}; gns=${scope#galera:}
    oc get pod "$pod" -n "$gns" -o json \
      | jq -e '.status.phase == "Running" and .metadata.deletionTimestamp == null
               and any(.metadata.ownerReferences[]?; .kind == "StatefulSet" and .name == "mariadb-galera")' >/dev/null \
      || rg_die "$TARGET is not a running node of mariadb-galera in $gns" ;;
  esac
}

rg_bind_dump() {  # <sha256>: the first import binds the return to its dump; every later one must be that dump
  local bound
  bound=$(awk '$2 == "dump" {sub(/^sum=/, "", $3); print $3; exit}' "$RG_LOG")
  if [ -z "$bound" ]; then rg_event "dump sum=$1"
  elif [ "$bound" != "$1" ]; then rg_die "this return's dump is $bound; $1 is another (a new dump is a new return)"; fi
}

rg_wait_no_terminating() {  # <namespace>: 0 once no pod is terminating; 1 after RG_TERMINATING_WAIT s or a read failure
  local n waited=0
  while :; do
    n=$(oc get pods -n "$1" -o json | jq '[.items[] | select(.metadata.deletionTimestamp != null)] | length') || return 1
    [ "$n" = 0 ] && return 0
    [ "$waited" -ge "${RG_TERMINATING_WAIT:-300}" ] && { echo "$n pod(s) still terminating" >&2; return 1; }
    sleep 5; waited=$((waited + 5))
  done
}

# Every object that could run Moodle code or select a database: templates whatever their replica count, live
# ReplicaSets/ReplicationControllers (a rollout in progress), unfinished Jobs, pods not yet finished. For each, whether
# its spec names the database itself, and which Secrets it references (env, envFrom, volumes, projected volumes).
RG_JQ_SCAN='
def spec: if .kind == "Pod" then .spec elif .kind == "CronJob" then .spec.jobTemplate.spec.template.spec else .spec.template.spec end;
def current: if (.kind == "ReplicaSet" or .kind == "ReplicationController") then ((.spec.replicas // 0) > 0 or (.status.replicas // 0) > 0)
  elif .kind == "Job" then ([.status.conditions[]? | select((.type == "Complete" or .type == "Failed") and .status == "True")] | length) == 0
  elif .kind == "Pod" then (.status.phase != "Succeeded" and .status.phase != "Failed")
  else true end;
def cs: (.containers // []) + (.initContainers // []) + (.ephemeralContainers // []);
[.[].items[] | select(current) | spec as $s | select($s != null)
 | {id: "\(.kind)/\(.metadata.name)",
    direct: ($s | tostring | contains($db)),
    secrets: ([($s | cs[] | (.env // [])[] | .valueFrom.secretKeyRef.name // empty),
               ($s | cs[] | (.envFrom // [])[] | .secretRef.name // empty),
               ($s | (.volumes // [])[] | .secret.secretName // empty),
               ($s | (.volumes // [])[] | (.projected.sources // [])[] | .secret.name // empty)] | unique)}]'

rg_consumers() {  # <namespace>: prints one line per object that names the database; 1 if anything can't be read
  local ns=$1 objs dcs apis cms scan s sj flagged="[]"
  _rg_need || return 1
  objs=$(oc get deploy,sts,ds,rs,rc,cronjob,job,pods -n "$ns" -o json) || return 1
  apis=$(oc api-resources --api-group=apps.openshift.io -o name) || return 1
  if grep -q '^deploymentconfigs' <<< "$apis"; then
    dcs=$(oc get deploymentconfigs -n "$ns" -o json 2>/dev/null) || return 1   # stderr: the API's deprecation warning
  else dcs='{"items": []}'; fi
  cms=$(oc get configmaps -n "$ns" -o json) || return 1
  scan=$(printf '%s\n%s\n' "$objs" "$dcs" | jq -c -s --arg db "$RG_DB" "$RG_JQ_SCAN") || return 1
  for s in $(jq -r '[.[].secrets[]] | unique[]' <<< "$scan"); do
    if ! sj=$(oc get secret "$s" -n "$ns" -o json 2>/dev/null); then
      oc get secret "$s" -n "$ns" -o name 2>&1 | grep -q NotFound && continue   # nothing there can name it
      return 1
    fi
    [ "$(jq --arg db "$RG_DB" '[(.data // {})[] | @base64d | contains($db)] | any' <<< "$sj")" = true ] \
      && flagged=$(jq -c --arg s "$s" '. + [$s]' <<< "$flagged")
  done
  jq -r --argjson f "$flagged" '.[] | select(.direct or any(.secrets[]; . as $x | ($f | index($x)) != null))
    | .id + (if .direct then "" else " (through a Secret it references)" end)' <<< "$scan" || return 1
  jq -r --arg db "$RG_DB" '.items[] | select([(.data // {})[] | tostring | contains($db)] | any) | "ConfigMap/\(.metadata.name)"' <<< "$cms"
}

rg_mounted_configs() {  # <namespace>: the running pods whose mounted database configuration names the database
  local l
  l=$(rg_mounted_list "$1") || return 1
  awk -F'\t' '$2 == "yes" {print $1}' <<< "$l"
}
rg_mounted_list() {  # <namespace>: "Pod/<name>:<path><TAB>yes|no" (names the database?) for every running pod's mount of a
  # database-selecting ConfigMap (db-consumers.md), read inside the pod; 1 if a read fails
  local ns=$1 mounts pod c path out
  _rg_need || return 1
  mounts=$(oc get pods -n "$ns" -o json | jq -r --arg cms " $RG_DB_CONFIGMAPS " '.items[]
    | select(.status.phase == "Running" and .metadata.deletionTimestamp == null)
    | .metadata.name as $p | (.spec.volumes // []) as $v | .spec.containers[] | .name as $c | (.volumeMounts // [])[]
    | .name as $vn | ([$v[] | select(.name == $vn) | .configMap.name // empty] | first // "") as $cm
    | select($cm != "" and ($cms | contains(" " + $cm + " "))) | "\($p)\t\($c)\t\(.mountPath)"') || return 1
  while IFS=$'\t' read -r pod c path; do
    [ -n "$pod" ] || continue
    out=$(oc exec -n "$ns" "$pod" -c "$c" -- sh -c 'if [ -d "$1" ]; then cat "$1"/*; else cat "$1"; fi' sh "$path") || return 1
    if grep -q "$RG_DB" <<< "$out"; then printf 'Pod/%s:%s\tyes\n' "$pod" "$path"; else printf 'Pod/%s:%s\tno\n' "$pod" "$path"; fi
  done <<< "$mounts"
}

# rg_prove_disuse <import|abort|cleanup|check>: the fresh proof, one line per check; 1 unless every check passes.
#   import   before CREATE DATABASE: the database and the import account don't exist, no privilege applies to the name
#   abort    an interrupted import: this attempt's database, never handed over (waits RG_IMPORT_WAIT s for its connection)
#   cleanup  an abandoned return, after the switch back: this attempt's database, in any state but live
#   check    as cleanup, reporting only
rg_prove_disuse() {
  local mode=$1 fail=0 tag state named res n others allowed="" waited=0 limit=0
  _rg_ok() { printf '   ok    %s\n' "$*"; }
  _rg_no() { printf '   FAIL  %s\n' "$*"; fail=1; }
  echo "== fresh proof ($mode): $RG_DB on $(rg_scope), namespace $RG_NS, target $LT_NAME, return $RETURN_ID"

  if rg_has committed; then _rg_no "the journal records the commit: $RG_DB is legacy's live database"; fi
  if tag=$(rg_tag); then
    state=$(rg_tag_field "$tag" 4)
    if [ "$mode" = import ]; then
      if [ "$tag" = absent ]; then _rg_ok "$RG_DB does not exist"; else _rg_no "$RG_DB exists (${tag#present })"; fi
      if rg_has handover-started; then _rg_no "the journal records a handover"; fi
    elif [ "$tag" = absent ]; then
      if [ "$mode" = check ]; then _rg_ok "$RG_DB does not exist: nothing to drop"; else _rg_no "$RG_DB does not exist"; fi
    elif ! rg_tag_mine "$tag"; then _rg_no "$RG_DB is not this return's latest attempt (its tag: ${tag#present })"
    elif [ "$state" = live ]; then _rg_no "$RG_DB is tagged live: the return was committed"
    elif [ "$mode" = abort ] && { [ "$state" = handover ] || rg_has handover-started; }; then
      _rg_no "$RG_DB was handed over: legacy-cleanup.sh undoes that, not --abort"
    else _rg_ok "$RG_DB is this return's attempt $(rg_tag_field "$tag" 2), state $state, nothing committed"; fi
  else _rg_no "could not read $RG_DB's tag"; fi

  if [ "$mode" = import ]; then
    if n=$(admin_sql -N -B -e "SELECT COUNT(*) FROM mysql.user WHERE User = '$RG_IMPORT_USER'"); then
      if [ "$n" = 0 ]; then _rg_ok "no import account"; else _rg_no "the import account exists: abort the earlier attempt first"; fi
    else _rg_no "could not read the accounts"; fi
  else allowed="'$RG_IMPORT_USER'@'%'"; fi

  if rg_wait_no_terminating "$RG_NS"; then _rg_ok "no pod terminating"; else _rg_no "pods still terminating, or the pods can't be read"; fi

  if named=$(rg_consumers "$RG_NS"); then
    if [ -z "$named" ]; then _rg_ok "no workload template, pod, ConfigMap or referenced Secret names $RG_DB"
    else _rg_no "named by: $(tr '\n' ' ' <<< "$named")"; fi
  else _rg_no "could not read every workload, pod, ConfigMap and referenced Secret"; fi

  if res=$(rg_mounted_configs "$RG_NS"); then
    if [ -z "$res" ]; then _rg_ok "running pods' mounted database configuration (${RG_DB_CONFIGMAPS:-none in target $LT_NAME}) doesn't name $RG_DB"
    else _rg_no "mounted configuration still names $RG_DB: $(tr '\n' ' ' <<< "$res")"; fi
  else _rg_no "could not read a running pod's mounted database configuration"; fi

  if res=$("$RG_HERE/verify-legacy-fenced.sh" "$RG_NS" 2>&1); then _rg_ok "legacy ($LT_NAME) fenced: no Route reaches it, cron 0, no Moodle Job"
  else _rg_no "legacy not fenced: $(grep -E '^FAIL|rror' <<< "$res" | head -3 | tr '\n' ' ')"; fi
  if n=$(app_connections "$RG_APP_USER"); then
    if [ "$n" = 0 ]; then _rg_ok "$RG_APP_USER: no connection on any node"; else _rg_no "$RG_APP_USER: $n connection(s), legacy is not drained"; fi
  else _rg_no "could not count $RG_APP_USER's connections on every node"; fi

  [ "$mode" = abort ] && limit=${RG_IMPORT_WAIT:-120}
  while :; do
    if ! res=$(each_node_sql "SELECT COUNT(*) FROM information_schema.PROCESSLIST WHERE DB = '$RG_DB' OR USER = '$RG_IMPORT_USER'"); then
      _rg_no "could not read the connections on every node"; break
    fi
    n=$(awk -F'\t' '{t += $2} END {print t + 0}' <<< "$res")
    if [ "$n" = 0 ]; then _rg_ok "no connection to $RG_DB or by the import account, on $(grep -c . <<< "$res") node(s)"; break; fi
    if [ "$waited" -ge "$limit" ]; then _rg_no "$n connection(s) to $RG_DB or by the import account"; break; fi
    sleep 5; waited=$((waited + 5))
  done

  if res=$(admin_sql -N -B -e "SELECT GRANTEE FROM information_schema.SCHEMA_PRIVILEGES WHERE '$RG_DB' LIKE TABLE_SCHEMA
      UNION SELECT GRANTEE FROM information_schema.TABLE_PRIVILEGES WHERE TABLE_SCHEMA = '$RG_DB'
      UNION SELECT GRANTEE FROM information_schema.COLUMN_PRIVILEGES WHERE TABLE_SCHEMA = '$RG_DB'"); then
    others=$(grep -vxF -e "$allowed" <<< "$res" | grep . || true)
    if [ -z "$others" ]; then _rg_ok "no account but the import account holds a privilege on $RG_DB"
    else _rg_no "privileges on $RG_DB held by: $(tr '\n' ' ' <<< "$others")"; fi
  else _rg_no "could not read the privileges"; fi

  case "$TARGET" in galera:*)
    if res=$(each_node_sql "SELECT CONCAT_WS(' ',
        (SELECT VARIABLE_VALUE FROM information_schema.GLOBAL_STATUS WHERE VARIABLE_NAME = 'WSREP_CLUSTER_STATUS'),
        (SELECT VARIABLE_VALUE FROM information_schema.GLOBAL_STATUS WHERE VARIABLE_NAME = 'WSREP_LOCAL_STATE_COMMENT'))"); then
      others=$(awk -F'\t' '$2 != "Primary Synced"' <<< "$res")
      if [ -z "$others" ]; then _rg_ok "Galera: every node Primary and Synced"; else _rg_no "Galera: $(tr '\t\n' ': ' <<< "$others")"; fi
    else _rg_no "could not read every Galera node's state"; fi ;;
  esac
  return $fail
}

rg_drop() {  # <tag without "present ">: drops the import account and the database only if the tag still reads that, in
  # the same session (a prepared statement chosen by the comparison; a mismatch selects an unknown column and stops)
  admin_sql <<SQL
SET @want = '$1';
SET @have = (SELECT SCHEMA_COMMENT FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '$RG_DB');
SET @q = IF(@have <=> @want, 'DROP USER IF EXISTS ''$RG_IMPORT_USER''@''%''', 'SELECT return_database_tag_changed');
PREPARE s FROM @q; EXECUTE s; DEALLOCATE PREPARE s;
SET @q = IF(@have <=> @want, 'DROP DATABASE \`$RG_DB\`', 'SELECT return_database_tag_changed');
PREPARE s FROM @q; EXECUTE s; DEALLOCATE PREPARE s;
SQL
}

rg_import_account_idle_drop() {  # the database is gone; drop a leftover import account once nothing uses it
  local res n
  res=$(each_node_sql "SELECT COUNT(*) FROM information_schema.PROCESSLIST WHERE USER = '$RG_IMPORT_USER'") || return 1
  n=$(awk -F'\t' '{t += $2} END {print t + 0}' <<< "$res")
  [ "$n" = 0 ] || { echo "the import account still has $n connection(s)" >&2; return 1; }
  admin_sql -e "DROP USER IF EXISTS '$RG_IMPORT_USER'@'%'"
}

rg_new() {  # <namespace> <capture> <frozen-checksum file>
  local ns=$1 capture=$2 frozen=$3 scope server cap r tag n id dir
  [[ "$ns" =~ ^[a-z0-9-]+$ ]] && [[ "$capture" =~ ^[A-Za-z0-9._-]+$ ]] || rg_die "namespace or capture name has unexpected characters"
  [[ "$frozen" =~ ^/[^[:space:]]+$ ]] || rg_die "give the frozen-checksum record as an absolute path without spaces"
  scope=$(rg_scope) || rg_die "TARGET must be galera:<ns>/<pod> or local:<container>"
  lt_resolve "$ns"
  rg_target_vars
  cap="$HOME/Moodle/private-backups/state-$ns-$capture"
  [ -f "$cap/SHA256SUMS" ] && (cd "$cap" && shasum -a 256 -c SHA256SUMS >/dev/null 2>&1) \
    || rg_die "no intact capture at $cap (state-capture.sh $ns $capture first)"
  [ "$(lt_capture_target "$cap")" = "$LT_NAME" ] || rg_die "capture $capture is target $(lt_capture_target "$cap")'s, not $LT_NAME's"
  [ -s "$frozen" ] || rg_die "no frozen-checksum record at $frozen (frozen-checksums.sh record first)"
  server=$(oc whoami --show-server) || rg_die "could not read the cluster identity"
  for r in "$RG_ROOT"/*/record.env; do
    [ -f "$r" ] || continue
    [ "$(sed -n 's/^SCOPE=//p' "$r")" = "$scope" ] && [ "$(sed -n 's/^DB=//p' "$r")" = "$RG_DB" ] || continue
    awk '$2 == "closed" || $2 == "committed" {f = 1} END {exit !f}' "$(dirname "$r")/events.log" \
      || rg_die "return $(basename "$(dirname "$r")") into $RG_DB on $scope is still open: finish it first (legacy-cleanup.sh, or return-guard.sh close)"
  done
  tag=$(rg_tag) || rg_die "could not read the database server"
  [ "$tag" = absent ] || rg_die "$RG_DB already exists on $scope (${tag#present }); it isn't this return's: find out whose it is"
  n=$(admin_sql -N -B -e "SELECT COUNT(*) FROM mysql.user WHERE User = '$RG_IMPORT_USER'") || rg_die "could not read the accounts"
  [ "$n" = 0 ] || rg_die "the import account $RG_IMPORT_USER already exists on $scope"
  id="$ns-$(date -u +%Y%m%dT%H%M%SZ)-$(openssl rand -hex 2)"
  dir="$RG_ROOT/$id"
  ( umask 077; mkdir -p "$dir"
    printf '%s\n' "RETURN_ID=$id" "SERVER=$server" "NS=$ns" "SCOPE=$scope" "TARGET_NAME=$LT_NAME" "TARGET_SUM=$LT_SUM" \
      "DB=$RG_DB" "IMPORT_USER=$RG_IMPORT_USER" "APP_USER=$LT_APP_USER" "FROZEN_DB=$LT_DB" "CAPTURE=$capture" \
      "CAPTURE_SUM=$(rg_sha "$cap/SHA256SUMS")" "FROZEN=$frozen" "FROZEN_SUM=$(rg_sha "$frozen")" "CREATED=$(date -u +%FT%TZ)" \
      > "$dir/record.env"
    chmod 400 "$dir/record.env"
    printf '%s created ns=%s scope=%s target=%s capture=%s\n' "$(date -u +%FT%TZ)" "$ns" "$scope" "$LT_NAME" "$capture" > "$dir/events.log" )
  echo "$id"
}

rg_status() {
  local tag
  echo "== record $RG_REC"; sed 's/^/   /' "$RG_REC"
  echo "== journal"; sed 's/^/   /' "$RG_LOG"
  tag=$(rg_tag) || rg_die "could not read the database server"
  echo "== $RG_DB on $(rg_scope): ${tag}"
  if [ "$tag" != absent ]; then
    if rg_tag_mine "$tag"; then echo "   this return's latest attempt"; else echo "   NOT this return's latest attempt"; fi
  fi
}

rg_commit() {
  local tag att nonce
  if rg_has committed; then echo "already committed"; return 0; fi
  tag=$(rg_tag) || rg_die "could not read the database server"
  rg_tag_mine "$tag" || rg_die "$RG_DB is not this return's latest attempt (${tag#present })"
  [ "$(rg_tag_field "$tag" 4)" = handover ] || rg_die "$RG_DB is '$(rg_tag_field "$tag" 4)': the commit follows a proven handover (§14.6)"
  rg_has handover-proven || rg_die "the journal has no proven handover (bailout-switch.sh --apply)"
  read -r att nonce < <(rg_attempt)
  rg_set_tag live "$att" "$nonce" || rg_die "could not record the commit on $RG_DB"
  rg_event "committed attempt=$att"
  echo "committed: $RG_DB is legacy's live database; abort and clean-up refuse it from now on"
}

rg_close() {
  local tag n
  if rg_has closed; then echo "already closed"; return 0; fi
  rg_has committed && rg_die "a committed return isn't closed: its database is live"
  rg_has handover-started && rg_die "this return was handed over: legacy-cleanup.sh switches back, drops and closes it"
  tag=$(rg_tag) || rg_die "could not read the database server"
  [ "$tag" = absent ] || rg_die "$RG_DB still exists: bailout-import.sh --abort first"
  n=$(admin_sql -N -B -e "SELECT COUNT(*) FROM mysql.user WHERE User = '$RG_IMPORT_USER'") || rg_die "could not read the accounts"
  [ "$n" = 0 ] || rg_die "the import account still exists: bailout-import.sh --abort first"
  rg_event closed
  echo "return $RETURN_ID closed"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  . "$RG_HERE/rp-mariadb-target.sh"
  case "${1:-}" in
    new) [ $# -eq 4 ] || rg_die "usage: TARGET=<t> return-guard.sh new <namespace> <capture> <frozen-checksum file>"; rg_new "$2" "$3" "$4" ;;
    status) rg_load; rg_status ;;
    check) rg_load; rg_prove_disuse check ;;
    commit) rg_load; rg_commit ;;
    close) rg_load; rg_close ;;
    *) rg_die "usage: return-guard.sh new|status|check|commit|close (see the header)" ;;
  esac
fi
