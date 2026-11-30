#!/usr/bin/env bash
# Local negative tests for the return guard (review V1501): return-guard.sh, bailout-import.sh (import and --abort),
# bailout-switch.sh's guard, legacy-cleanup.sh (resuming, and a full abandon without handover) and unrestrict-routes.sh's
# commit gate. Nothing here can reach a cluster: `oc` is a fake that serves JSON fixtures (KUBECONFIG=/dev/null too), and
# the database server is a throwaway local MariaDB 10.6.20 container. Needs podman (machine started), jq, python3, openssl.
#
#   ops/replatform/test-return-guard.sh        exit 0 when every case behaves as expected (about 3 minutes)
#
# Codex's cases: a paused live moodle_bailout (P*), stale progress (S*), a failed read (R*) and a partially restored
# consumer (C*); with ownership, binding and commit cases. Galera's per-node behaviour is proven in dev (Set A drill 4).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d "${RG_TEST_DIR:-${TMPDIR:-/tmp}}/rg-test.XXXXXX")   # RG_TEST_DIR: where to work (default TMPDIR)
C="rg-guard-test-$$"
cleanup() { podman rm -f "$C" >/dev/null 2>&1 || true; rm -rf "$W"; }
trap cleanup EXIT
REAL_HOME=$HOME; REAL_PODMAN=$(command -v podman)
mkdir -p "$W/bin"
# The scripts find private files under $HOME, so HOME is sandboxed; podman keeps its machine connection under the real one.
printf '#!/bin/sh\nHOME=%q exec %q "$@"\n' "$REAL_HOME" "$REAL_PODMAN" > "$W/bin/podman"; chmod 755 "$W/bin/podman"
export HOME="$W/home" KUBECONFIG=/dev/null FAKE_OC="$W/oc" PATH="$W/bin:$PATH"
export RG_TERMINATING_WAIT=5 RG_IMPORT_WAIT=5 RP_LOCAL_PASS_FILE="$W/root.pass" TARGET="local:$C"
NS=950003-dev
P="$HOME/Moodle/private-backups"
R="$P/returns"
FROZEN="$P/frozen-checksums-$NS-prereturn-t.tsv"
G="$HERE/return-guard.sh"; IMP="$HERE/bailout-import.sh"; CLEAN="$HERE/legacy-cleanup.sh"; SWITCH="$HERE/bailout-switch.sh"
mkdir -p "$P" "$W/bin" "$FAKE_OC/files"

# --- the fake oc -------------------------------------------------------------------------------------------------------
cat > "$W/bin/oc" <<'FAKE'
#!/usr/bin/env bash
# Fake oc for test-return-guard.sh: serves $FAKE_OC/objects.json. Mutations other than a permitted annotate fail.
set -euo pipefail
D=${FAKE_OC:?}
printf 'oc %s\n' "$*" >> "$D/calls.log"
kindof() {
  case "$1" in
    deploy|deployment|deployments) echo Deployment ;; sts|statefulset|statefulsets) echo StatefulSet ;;
    ds|daemonset|daemonsets) echo DaemonSet ;; rs|replicaset|replicasets) echo ReplicaSet ;;
    rc|replicationcontroller|replicationcontrollers) echo ReplicationController ;;
    cronjob|cronjobs) echo CronJob ;; job|jobs) echo Job ;; pod|pods) echo Pod ;;
    svc|service|services) echo Service ;; route|routes) echo Route ;;
    cm|configmap|configmaps) echo ConfigMap ;; secret|secrets) echo Secret ;;
    dc|deploymentconfig|deploymentconfigs) echo DeploymentConfig ;;
    *) echo "fake oc: unknown kind $1" >&2; exit 2 ;;
  esac
}
verb=${1:-}; shift || true
case "$verb" in
  whoami) if [ "${1:-}" = --show-server ]; then cat "$D/server"; else echo tester; fi ;;
  api-resources) if [ -f "$D/dc-api" ]; then echo deploymentconfigs.apps.openshift.io; fi ;;
  get)
    kinds=$1; shift; name=""; out=""; sel=""; fsel=""
    if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then name=$1; shift; fi
    while [ $# -gt 0 ]; do
      case "$1" in
        -o) out=$2; shift 2 ;; -l) sel=$2; shift 2 ;; -n) shift 2 ;;
        --field-selector=*) fsel=${1#--field-selector=}; shift ;;
        *) shift ;;
      esac
    done
    ks="[]"
    for k in ${kinds//,/ }; do
      kk=$(kindof "$k")
      if [ -f "$D/fail-get-$kk" ]; then echo "error: injected failure reading $kk" >&2; exit 1; fi
      ks=$(jq -c --arg k "$kk" '. + [$k]' <<< "$ks")
    done
    items=$(jq -c --argjson ks "$ks" --arg name "$name" --arg sel "$sel" --arg fsel "$fsel" '
      def lab($s): if $s == "" then true else (.metadata.labels // {}) as $l
        | ($s | split(",") | all(split("=") as [$a, $b] | $l[$a] == $b)) end;
      def pha($f): if $f == "" then true else ($f | split("=")) as [$a, $b] | (if $a == "status.phase" then .status.phase == $b else true end) end;
      [.items[] | select(.kind as $k | $ks | index($k) != null) | select($name == "" or .metadata.name == $name)
       | select(lab($sel)) | select(pha($fsel))]' "$D/objects.json")
    if [ -n "$name" ] && [ "$(jq length <<< "$items")" = 0 ]; then
      echo "Error from server (NotFound): $(jq -r '.[0] | ascii_downcase' <<< "$ks")s \"$name\" not found" >&2; exit 1
    fi
    case "$out" in
      json) if [ -n "$name" ]; then jq '.[0]' <<< "$items"; else jq '{apiVersion: "v1", kind: "List", items: .}' <<< "$items"; fi ;;
      name) jq -r '.[] | "\(.kind | ascii_downcase)/\(.metadata.name)"' <<< "$items" ;;
      "") jq -r '.[] | .metadata.name' <<< "$items" ;;
      'jsonpath={.spec.replicas}') jq -r '.[0].spec.replicas // empty' <<< "$items" ;;
      'jsonpath={.items[0].metadata.name}') jq -r '.[0].metadata.name // empty' <<< "$items" ;;
      'jsonpath={range .items[*]}{.metadata.name}{"\t"}{.spec.to.name}{" "}{range .spec.alternateBackends[*]}{.name}{" "}{end}{"\n"}{end}')
        jq -r '.[] | "\(.metadata.name)\t\(.spec.to.name) \([(.spec.alternateBackends // [])[] | .name + " "] | join(""))"' <<< "$items" ;;
      'jsonpath={.metadata.annotations.haproxy\.router\.openshift\.io/ip_whitelist}')
        jq -r '.[0].metadata.annotations["haproxy.router.openshift.io/ip_whitelist"] // empty' <<< "$items" ;;
      *) echo "fake oc: unsupported output '$out'" >&2; exit 2 ;;
    esac ;;
  exec)
    if [ -f "$D/fail-exec" ]; then echo "error: injected exec failure" >&2; exit 1; fi
    pod=""
    while [ $# -gt 0 ] && [ "$1" != -- ]; do case "$1" in -n|-c) shift 2 ;; -i) shift ;; *) pod=$1; shift ;; esac; done
    shift
    case "$*" in
      "test -f /var/www/moodledata/climaintenance.html") [ -f "$D/maintenance" ] ;;
      "php /var/www/html/admin/cli/maintenance.php --enable") touch "$D/maintenance" ;;
      "sh -c "*) f="$D/files/$pod$(tr '/' '_' <<< "${!#}")"; [ -f "$f" ] && cat "$f" ;;
      *) echo "fake oc: unsupported exec in $pod: $*" >&2; exit 2 ;;
    esac ;;
  annotate)
    [ -f "$D/allow-annotate" ] || { echo "fake oc: annotate not permitted in this case" >&2; exit 3; }
    name=$2; shift 2; kv=""
    while [ $# -gt 0 ]; do case "$1" in -n) shift 2 ;; --overwrite) shift ;; *) kv=$1; shift ;; esac; done
    if [ "${kv%-}" != "$kv" ] && [ "${kv#*=}" = "$kv" ]; then
      jq --arg n "$name" --arg k "${kv%-}" '(.items[] | select(.kind == "Route" and .metadata.name == $n) | .metadata.annotations) |= del(.[$k])' "$D/objects.json" > "$D/o.tmp"
    else
      jq --arg n "$name" --arg k "${kv%%=*}" --arg v "${kv#*=}" '(.items[] | select(.kind == "Route" and .metadata.name == $n) | .metadata.annotations[$k]) = $v' "$D/objects.json" > "$D/o.tmp"
    fi
    mv "$D/o.tmp" "$D/objects.json" ;;
  *) echo "fake oc: '$verb' is not permitted in these tests" >&2; exit 3 ;;
esac
FAKE
chmod 755 "$W/bin/oc"
echo "https://api.test.example:6443" > "$FAKE_OC/server"

# --- fixtures: a fenced, drained legacy namespace -------------------------------------------------------------------
base_objects() {
  jq -n '
  def sref: {name: "DB_NAME", valueFrom: {secretKeyRef: {name: "moodle-secrets", key: "database-name"}}};
  def dep($n; $r; $labels; $spec): {kind: "Deployment", metadata: {name: $n, labels: {}},
    spec: {replicas: $r, selector: {matchLabels: $labels}, template: {metadata: {labels: $labels}, spec: $spec}}};
  def backupspec: {volumes: [{name: "config-vol", configMap: {name: "moodle-db-backup-storage-config"}}],
    containers: [{name: "backup-storage", volumeMounts: [{name: "config-vol", mountPath: "/conf/backup.conf", subPath: "backup-file"}]}]};
  {kind: "List", items: [
    dep("php"; 1; {deployment: "php"}; {containers: [{name: "php", env: [sref]}]}),
    dep("web"; 1; {deployment: "web"}; {containers: [{name: "web"}]}),
    dep("cron"; 0; {app: "cron"}; {containers: [{name: "cron", env: [sref]}]}),
    dep("pod-health-monitor"; 0; {app: "phm"}; {containers: [{name: "health-monitor", env: [sref]}]}),
    dep("moodle-db-backup-storage"; 1; {app: "backup"}; backupspec),
    {kind: "Pod", metadata: {name: "php-1", labels: {deployment: "php"}}, spec: {containers: [{name: "php", env: [sref]}]}, status: {phase: "Running"}},
    {kind: "Pod", metadata: {name: "backup-1", labels: {app: "backup"}}, spec: backupspec, status: {phase: "Running"}},
    {kind: "ReplicaSet", metadata: {name: "php-old-revision"}, spec: {replicas: 0,
      template: {spec: {containers: [{name: "php", env: [{name: "DB_NAME", value: "moodle_bailout"}]}]}}}, status: {replicas: 0}},
    {kind: "Job", metadata: {name: "finished-job"}, spec: {template: {spec: {containers: [{name: "x", args: ["moodle_bailout"]}]}}},
      status: {conditions: [{type: "Complete", status: "True"}]}},
    {kind: "Secret", metadata: {name: "moodle-secrets"}, data: {"database-name": "bW9vZGxl", "database-user": "bW9vZGxl", "database-password": "c2VjcmV0"}},
    {kind: "ConfigMap", metadata: {name: "moodle-db-backup-storage-config"}, data: {"backup-file": "mariadb=mariadb-galera:3306/moodle\n0 1 * * * default ./backup.sh -s\n"}},
    {kind: "Service", metadata: {name: "web"}, spec: {selector: {deployment: "web"}}},
    {kind: "Service", metadata: {name: "php"}, spec: {selector: {deployment: "php"}}},
    {kind: "Service", metadata: {name: "maintenance-message"}, spec: {selector: {app: "maintenance-message"}}},
    {kind: "Route", metadata: {name: "moodle", annotations: {}}, spec: {to: {name: "maintenance-message"}}}
  ]}'
}
reset_fixture() {
  base_objects > "$FAKE_OC/objects.json"
  rm -f "$FAKE_OC"/fail-* "$FAKE_OC/dc-api" "$FAKE_OC/allow-annotate"
  touch "$FAKE_OC/maintenance"
  printf 'mariadb=mariadb-galera:3306/moodle\n0 1 * * * default ./backup.sh -s\n' > "$FAKE_OC/files/backup-1_conf_backup.conf"
}
mod() { jq "$1" "$FAKE_OC/objects.json" > "$FAKE_OC/o.tmp" && mv "$FAKE_OC/o.tmp" "$FAKE_OC/objects.json"; }
legacy_on_bailout() {  # the handover's effect: php and cron templates name moodle_bailout
  mod '(.items[] | select(.kind == "Deployment" and (.metadata.name == "php" or .metadata.name == "cron")) | .spec.template.spec.containers[0].env)
       = [{name: "DB_NAME", value: "moodle_bailout"}]'
}

# --- assertions ----------------------------------------------------------------------------------------------------------
ok=0; bad=0
expect() {  # expect <pass|fail> <case> <command...>
  local want=$1 name=$2 got; shift 2
  if "$@" > "$W/out.log" 2>&1; then got=pass; else got=fail; fi
  if [ "$got" = "$want" ]; then ok=$((ok + 1)); printf 'ok    %s\n' "$name"
  else bad=$((bad + 1)); printf 'FAIL  %s: expected %s, got %s\n' "$name" "$want" "$got"; tail -25 "$W/out.log" | sed 's/^/      | /'; fi
}
says() {  # says <text>: the last command's output contains it
  if grep -qF -- "$1" "$W/out.log"; then ok=$((ok + 1)); printf 'ok      ...says "%s"\n' "$1"
  else bad=$((bad + 1)); printf 'FAIL    ...output lacks "%s"\n' "$1"; tail -25 "$W/out.log" | sed 's/^/      | /'; fi
}
db_is() {  # db_is <absent|present>
  local n; n=$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle_bailout'")
  if { [ "$1" = absent ] && [ "$n" = 0 ]; } || { [ "$1" = present ] && [ "$n" = 1 ]; }; then ok=$((ok + 1)); printf 'ok      ...moodle_bailout %s\n' "$1"
  else bad=$((bad + 1)); printf 'FAIL    ...moodle_bailout should be %s\n' "$1"; fi
}
tag() { admin_sql -N -B -e "SELECT SCHEMA_COMMENT FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle_bailout'"; }
journal() { cat "$R/$RETURN_ID/events.log"; }
in_container() { podman exec -i "$C" "$@"; }

# --- setup ---------------------------------------------------------------------------------------------------------------
echo "== setup: throwaway MariaDB 10.6.20 ($C), fake oc, private folder under $W"
openssl rand -hex 16 > "$RP_LOCAL_PASS_FILE"; APPPW=$(openssl rand -hex 12)
printf 'MARIADB_ROOT_PASSWORD=%s\n' "$(cat "$RP_LOCAL_PASS_FILE")" > "$W/db.env"
podman run -d --name "$C" --platform linux/arm64 --env-file "$W/db.env" docker.io/library/mariadb:10.6.20 >/dev/null
. "$HERE/rp-mariadb-target.sh"
for _ in $(seq 1 90); do admin_sql -e 'SELECT 1' >/dev/null 2>&1 && break; sleep 1; done
echo "   $(admin_sql -N -B -e 'SELECT VERSION()')"
printf '[client]\nuser=root\npassword=%s\n' "$(cat "$RP_LOCAL_PASS_FILE")" | in_container sh -c 'umask 077; cat > /tmp/t.cnf'
printf '[client]\nuser=moodle\npassword=%s\n' "$APPPW" | in_container sh -c 'umask 077; cat > /tmp/m.cnf'
admin_sql <<SQL
CREATE DATABASE moodle;
CREATE TABLE moodle.config (id INT PRIMARY KEY, name VARCHAR(64), value TEXT);
INSERT INTO moodle.config VALUES (1, 'version', '2024100711.04');
CREATE TABLE moodle.course (id INT PRIMARY KEY, fullname VARCHAR(128));
INSERT INTO moodle.course VALUES (1, 'Site'), (2, 'Course on the frozen database');
CREATE DATABASE src;
CREATE TABLE src.config (id INT PRIMARY KEY, name VARCHAR(64), value TEXT);
INSERT INTO src.config VALUES (1, 'version', '2024100711.04');
CREATE TABLE src.course (id INT PRIMARY KEY, fullname VARCHAR(128));
INSERT INTO src.course VALUES (1, 'Site'), (2, 'Course on the frozen database'), (3, 'Course made on the new site');
CREATE USER 'moodle'@'%' IDENTIFIED BY '$APPPW';
GRANT ALL PRIVILEGES ON moodle.* TO 'moodle'@'%';
SQL
in_container mariadb-dump --defaults-extra-file=/tmp/t.cnf --single-transaction src | gzip > "$W/return.sql.gz"
admin_sql -e "INSERT INTO src.course VALUES (4, 'A later change')"
in_container mariadb-dump --defaults-extra-file=/tmp/t.cnf --single-transaction src | gzip > "$W/other.sql.gz"
DB=moodle "$HERE/frozen-checksums.sh" record "$FROZEN" >/dev/null
mkdir -p "$P/state-$NS-prereturn-t"; echo '[]' > "$P/state-$NS-prereturn-t/workloads.json"
(cd "$P/state-$NS-prereturn-t" && shasum -a 256 ./*.json > SHA256SUMS)
reset_fixture

# --- identity --------------------------------------------------------------------------------------------------------------
echo "== a return's identity"
admin_sql -e "CREATE DATABASE moodle_bailout"
expect fail "new: refused while a moodle_bailout it didn't make exists" "$G" new "$NS" prereturn-t "$FROZEN"
says "isn't this return's"
admin_sql -e "DROP DATABASE moodle_bailout; CREATE USER 'moodle_bailout_import'@'%' IDENTIFIED BY 'x'"
expect fail "new: refused while an import account exists" "$G" new "$NS" prereturn-t "$FROZEN"
says "the import account moodle_bailout_import already exists"
admin_sql -e "DROP USER 'moodle_bailout_import'@'%'"
expect pass "new: starts a return" "$G" new "$NS" prereturn-t "$FROZEN"
export RETURN_ID; RETURN_ID=$(tail -1 "$W/out.log"); echo "   return 1: $RETURN_ID"
expect fail "new: one open return per database server" "$G" new "$NS" prereturn-t "$FROZEN"
says "still open"

# --- import ----------------------------------------------------------------------------------------------------------------
echo "== import"
expect pass "import: attempt 1 loads, tagged loaded, import account dropped" "$IMP" "$W/return.sql.gz"
[[ "$(tag)" =~ ^psa-return\ id=$RETURN_ID\ attempt=1\ nonce=[0-9a-f]{16}\ state=loaded$ ]] && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...tag: $(tag)"; }
expect fail "S1 import: a retry over the existing database is refused" "$IMP" "$W/return.sql.gz"
says "moodle_bailout exists"
expect fail "import: a different dump is refused" "$IMP" "$W/other.sql.gz"
says "is another"
db_is present

# --- abort: every refusal leaves the database in place --------------------------------------------------------------------
echo "== --abort refusals"
good=$(tag)
admin_sql -e "ALTER DATABASE moodle_bailout COMMENT 'psa-return id=$RETURN_ID attempt=1 nonce=0000000000000000 state=loaded'"
expect fail "S2 abort: a tag from another attempt (stale journal) is refused" "$IMP" --abort
says "not this return's latest attempt"
admin_sql -e "ALTER DATABASE moodle_bailout COMMENT '$good'"
podman exec -d "$C" mariadb --defaults-extra-file=/tmp/t.cnf moodle_bailout -e "SELECT SLEEP(12)" >/dev/null
sleep 1
expect fail "abort: a connection using moodle_bailout (waited RG_IMPORT_WAIT)" "$IMP" --abort
says "connection(s) to moodle_bailout"
podman exec -d "$C" mariadb --defaults-extra-file=/tmp/m.cnf moodle -e "SELECT SLEEP(12)" >/dev/null
sleep 1
expect fail "abort: legacy's application account still connected (not drained)" "$IMP" --abort
says "legacy is not drained"
sleep 8
touch "$FAKE_OC/fail-get-Pod"
expect fail "R1 abort: the pods can't be read" "$IMP" --abort
says "the pods can't be read"
rm "$FAKE_OC/fail-get-Pod"; touch "$FAKE_OC/fail-get-Secret"
expect fail "R2 abort: a referenced Secret can't be read" "$IMP" --abort
says "could not read every workload"
rm "$FAKE_OC/fail-get-Secret"; touch "$FAKE_OC/fail-exec"
expect fail "R3 abort: the backup pod's mounted configuration can't be read" "$IMP" --abort
says "could not read a running pod's mounted database configuration"
rm "$FAKE_OC/fail-exec"
if podman pause "$C" >/dev/null 2>&1; then
  expect fail "R4 abort: the database server can't be read" "$IMP" --abort
  says "could not read the database server"
  podman unpause "$C" >/dev/null
fi
mod '(.items[] | select(.kind == "Route") | .spec.to.name) = "web"'
expect fail "abort: legacy not fenced (a Route reaches it)" "$IMP" --abort
says "legacy not fenced"
reset_fixture
mod '.items += [{kind: "Pod", metadata: {name: "php-2", labels: {deployment: "php"}, deletionTimestamp: "2026-11-30T00:00:00Z"}, spec: {containers: [{name: "php"}]}, status: {phase: "Running"}}]'
expect fail "abort: a pod still terminating (waited RG_TERMINATING_WAIT)" "$IMP" --abort
says "terminating"
reset_fixture
mod '(.items[] | select(.kind == "Deployment" and .metadata.name == "pod-health-monitor") | .spec.template.spec.containers[0].env) = [{name: "DB_NAME", value: "moodle_bailout"}]'
expect fail "C1 abort: a stopped workload's template (replicas 0) names it" "$IMP" --abort
says "Deployment/pod-health-monitor"
reset_fixture
mod '.items += [{kind: "Secret", metadata: {name: "phm-db"}, data: {name: "bW9vZGxlX2JhaWxvdXQ="}}]
     | (.items[] | select(.kind == "Deployment" and .metadata.name == "pod-health-monitor") | .spec.template.spec.containers[0].envFrom) = [{secretRef: {name: "phm-db"}}]'
expect fail "abort: named through a Secret a template references (resolved privately)" "$IMP" --abort
says "through a Secret it references"
if grep -q 'bW9vZGxlX2JhaWxvdXQ' "$W/out.log"; then bad=$((bad + 1)); echo "FAIL    ...printed the Secret's data"; else ok=$((ok + 1)); fi
reset_fixture
printf 'mariadb=mariadb-galera:3306/moodle_bailout\n0 1 * * * default ./backup.sh -s\n' > "$FAKE_OC/files/backup-1_conf_backup.conf"
expect fail "C2 abort: the running backup still reads a configuration naming it (subPath)" "$IMP" --abort
says "mounted configuration still names"
reset_fixture
mod '(.items[] | select(.kind == "ConfigMap") | .data["backup-file"]) = "mariadb=mariadb-galera:3306/moodle_bailout\n"'
expect fail "abort: a ConfigMap names it" "$IMP" --abort
says "ConfigMap/moodle-db-backup-storage-config"
reset_fixture
mod '(.items[] | select(.kind == "Pod" and .metadata.name == "php-1") | .spec.containers[0].env) = [{name: "DB_NAME", value: "moodle_bailout"}]'
expect fail "C3 abort: a running pod still has the old environment (template restored)" "$IMP" --abort
says "Pod/php-1"
reset_fixture; touch "$FAKE_OC/dc-api"
mod '.items += [{kind: "DeploymentConfig", metadata: {name: "old-dc"}, spec: {replicas: 0, template: {spec: {containers: [{name: "x", env: [{name: "DB_NAME", value: "moodle_bailout"}]}]}}}}]'
expect fail "abort: a DeploymentConfig names it" "$IMP" --abort
says "DeploymentConfig/old-dc"
reset_fixture
admin_sql -e "GRANT SELECT ON moodle_bailout.* TO 'moodle'@'%'"
expect fail "abort: the application account holds a privilege on it" "$IMP" --abort
says "privileges on moodle_bailout held by"
admin_sql -e "REVOKE SELECT ON moodle_bailout.* FROM 'moodle'@'%'"
expect fail "rg_drop: refuses when the tag differs at the moment of the drop" bash -c \
  '. "$1/rp-mariadb-target.sh"; . "$1/return-guard.sh"; rg_drop "psa-return id=x attempt=1 nonce=0000000000000000 state=loaded"' sh "$HERE"
says "return_database_tag_changed"
db_is present

echo "== --abort"
expect pass "abort: this attempt's unused database is dropped (old revisions and finished Jobs don't count)" "$IMP" --abort
db_is absent
expect pass "abort: again, with nothing left, is harmless" "$IMP" --abort
says "nothing to drop"

# --- handover, then an abandoned return's clean-up ------------------------------------------------------------------
echo "== handover and clean-up (return 1)"
expect pass "import: attempt 2 loads" "$IMP" "$W/return.sql.gz"
expect pass "switch (dry run): accepts this return's loaded import" "$SWITCH" "$NS"
good=$(tag)
admin_sql -e "ALTER DATABASE moodle_bailout COMMENT 'psa-return id=$RETURN_ID attempt=1 nonce=0000000000000000 state=loaded'"
expect fail "switch: refuses a database that isn't this return's latest import" "$SWITCH" "$NS"
says "is not this return's latest import"
admin_sql -e "ALTER DATABASE moodle_bailout COMMENT '$good'"
expect fail "switch --apply stops part-way here (no cluster), after tagging and granting" "$SWITCH" "$NS" --apply
says "fake oc: unsupported exec"
[[ "$(tag)" == *"state=handover" ]] && journal | grep -q handover-started && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...handover not recorded before the grant: $(tag)"; }
expect fail "abort: a handed-over database is refused" "$IMP" --abort
says "handed over"
legacy_on_bailout; mod '(.items[] | select(.kind == "Deployment" and .metadata.name == "php") | .spec.replicas) = 0 | del(.items[] | select(.kind == "Pod" and .metadata.name == "php-1"))'
expect fail "P1 check: a paused moodle_bailout (php 0, cron 0, maintenance, nobody connected) still named by templates" "$G" check
says "Deployment/php"
reset_fixture
printf -- '- [x] step %s earlier run (2026-11-30T00:00:00Z)\n' 1 2 3 >> "$R/$RETURN_ID/pending-cleanup.md"
expect fail "C4/S3 clean-up: marks from an earlier run aren't proof; the grant the switch left stops step 4" "$CLEAN" "$NS" --apply
says "privileges on moodle_bailout held by: 'moodle'@'%'"
admin_sql -e "REVOKE ALL PRIVILEGES ON moodle_bailout.* FROM 'moodle'@'%'"
mod '(.items[] | select(.kind == "Deployment" and .metadata.name == "pod-health-monitor") | .spec.template.spec.containers[0].env) = [{name: "DB_NAME", value: "moodle_bailout"}]'
expect fail "C5 clean-up: a consumer the switch back missed stops step 4" "$CLEAN" "$NS" --apply
says "NOT PROVEN"
db_is present
reset_fixture
expect pass "clean-up: resumes at step 4, re-checks the frozen database, proves, drops, closes" "$CLEAN" "$NS" --apply
says "frozen moodle matches"
db_is absent
journal | grep -q ' closed$' && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...return 1 not closed"; }

# --- a full abandon with no handover -------------------------------------------------------------------------------------
echo "== abandon without a handover (return A; step 1 drains for 60 s)"
printf -- '- [x] step %s from the old per-namespace file\n' 1 2 3 4 > "$P/pending-cleanup-$NS.md"
expect pass "new: return A" "$G" new "$NS" prereturn-t "$FROZEN"
RETURN_ID=$(tail -1 "$W/out.log")
expect pass "import (return A)" "$IMP" "$W/return.sql.gz"
rm -f "$FAKE_OC/maintenance"
expect pass "S4 clean-up from scratch: another file's marks ignored, step 2 skipped, database dropped" "$CLEAN" "$NS" --apply
grep -q 'step 1 maintenance on, drained' "$R/$RETURN_ID/pending-cleanup.md" && grep -q 'step 2 skipped' "$R/$RETURN_ID/pending-cleanup.md" \
  && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...return A's own progress: $(cat "$R/$RETURN_ID/pending-cleanup.md")"; }
db_is absent

# --- the commit ----------------------------------------------------------------------------------------------------------
echo "== commit (return 2)"
expect pass "new: return 2" "$G" new "$NS" prereturn-t "$FROZEN"
RETURN_ID=$(tail -1 "$W/out.log")
expect pass "import (return 2)" "$IMP" "$W/return.sql.gz"
expect fail "commit: refused before a handover" "$G" commit
says "the commit follows a proven handover"
expect fail "switch --apply (stops part-way, as before)" "$SWITCH" "$NS" --apply
expect fail "commit: refused without a proven handover" "$G" commit
says "the journal has no proven handover"
printf '%s handover-proven attempt=1\n' "$(date -u +%FT%TZ)" >> "$R/$RETURN_ID/events.log"
legacy_on_bailout
mkdir -p "$W/rr"; echo ABSENT > "$W/rr/moodle.ip_whitelist"; touch "$FAKE_OC/allow-annotate"
expect fail "unrestrict: legacy on moodle_bailout with no RETURN_ID is refused" env -u RETURN_ID "$HERE/unrestrict-routes.sh" "$NS" "$W/rr" moodle --apply
says "give RETURN_ID and TARGET"
expect fail "unrestrict: refused before the commit is recorded" "$HERE/unrestrict-routes.sh" "$NS" "$W/rr" moodle --apply
says "isn't committed"
expect pass "commit" "$G" commit
[[ "$(tag)" == *"state=live" ]] && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...tag after commit: $(tag)"; }
expect pass "unrestrict: allowed once the commit is recorded" "$HERE/unrestrict-routes.sh" "$NS" "$W/rr" moodle --apply
says "ip_whitelist restored (ABSENT)"
expect fail "P2 abort: a committed (live) database is refused" "$IMP" --abort
says "was committed"
mod '(.items[] | select(.kind == "Deployment" and .metadata.name == "php") | .spec.replicas) = 0 | del(.items[] | select(.kind == "Pod" and .metadata.name == "php-1"))'
expect fail "P2 clean-up: a committed return is refused, paused with nobody connected" "$CLEAN" "$NS" --apply
says "was committed"
expect fail "close: a committed return isn't closed" "$G" close
says "its database is live"
expect fail "new: refused while the live moodle_bailout exists" "$G" new "$NS" prereturn-t "$FROZEN"
says "already exists"
db_is present

# --- bindings ---------------------------------------------------------------------------------------------------------------
echo "== bindings (return 2)"
expect pass "status: the record matches" "$G" status
cp "$P/state-$NS-prereturn-t/workloads.json" "$W/w.json"; chmod u+w "$P/state-$NS-prereturn-t/workloads.json"
echo '[{}]' > "$P/state-$NS-prereturn-t/workloads.json"
expect fail "binding: the capture changed" "$G" status
says "is missing or has changed since the return began"
cp "$W/w.json" "$P/state-$NS-prereturn-t/workloads.json"
cp "$FROZEN" "$W/f.tsv"; echo "extra 1" >> "$FROZEN"
expect fail "binding: the frozen-checksum record changed" "$G" status
says "frozen-checksum record"
cp "$W/f.tsv" "$FROZEN"
expect fail "binding: another database server" env TARGET=local:another "$G" status
says "is not this return's (local:rg-guard-test"
echo "https://api.other.example:6443" > "$FAKE_OC/server"
expect fail "binding: logged in to another cluster" "$G" status
says "logged in to https://api.other.example:6443"
echo "https://api.test.example:6443" > "$FAKE_OC/server"
expect fail "binding: a different capture given by hand" env CAPTURE=prereturn "$G" status
says "CAPTURE=prereturn is not this return's capture"
expect fail "binding: a malformed RETURN_ID" env RETURN_ID=../../x "$G" status
says "malformed RETURN_ID"
expect fail "binding: an unknown RETURN_ID" env RETURN_ID=950003-dev-20990101T000000Z-abcd "$G" status
says "no record of return"

echo
grep -qE '^oc (set|patch|scale|replace|create|delete|rollout|debug|apply)' "$FAKE_OC/calls.log" \
  && { bad=$((bad + 1)); echo "FAIL  a mutating oc call was attempted:"; grep -E '^oc (set|patch|scale|replace|create|delete|rollout|debug|apply)' "$FAKE_OC/calls.log" | head; }
echo "passed $ok, failed $bad"
[ "$bad" -eq 0 ]
