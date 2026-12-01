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
# V1503: the switch (SW*), the switch back (U*) and state-restore (SR*). V1504 (F*): a Pass C fixture beside an open
# legacy dev on the same server, a full return into the fixture, and legacy left exactly as it was.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d "${RG_TEST_DIR:-${TMPDIR:-/tmp}}/rg-test.XXXXXX")   # RG_TEST_DIR: where to work (default TMPDIR)
C="rg-guard-test-$$"
cleanup() { podman rm -f "$C" >/dev/null 2>&1 || true; chmod -R u+w "$W" 2>/dev/null || true; rm -rf "$W"; }
trap cleanup EXIT
REAL_HOME=$HOME; REAL_PODMAN=$(command -v podman)
mkdir -p "$W/bin"
# The scripts find private files under $HOME, so HOME is sandboxed; podman keeps its machine connection under the real one.
printf '#!/bin/sh\nHOME=%q exec %q "$@"\n' "$REAL_HOME" "$REAL_PODMAN" > "$W/bin/podman"; chmod 755 "$W/bin/podman"
export HOME="$W/home" KUBECONFIG=/dev/null FAKE_OC="$W/oc" PATH="$W/bin:$PATH"
export RG_TERMINATING_WAIT=5 RG_IMPORT_WAIT=5 PROVE_WAIT=5 RP_LOCAL_PASS_FILE="$W/root.pass" TARGET="local:$C"
NS=950003-dev
P="$HOME/Moodle/private-backups"
R="$P/returns"
FROZEN="$P/frozen-checksums-$NS-prereturn-t.tsv"
G="$HERE/return-guard.sh"; IMP="$HERE/bailout-import.sh"; CLEAN="$HERE/legacy-cleanup.sh"; SWITCH="$HERE/bailout-switch.sh"
mkdir -p "$P" "$W/bin" "$FAKE_OC/files"

# --- the fake oc -------------------------------------------------------------------------------------------------------
cp "$HERE/test-fake-oc.sh" "$W/bin/oc"; chmod 755 "$W/bin/oc"
echo "https://api.test.example:6443" > "$FAKE_OC/server"

# --- fixtures: a fenced, drained legacy namespace -------------------------------------------------------------------
base_objects() {
  jq -n '
  def sref: {name: "DB_NAME", valueFrom: {secretKeyRef: {name: "moodle-secrets", key: "database-name"}}};
  def dep($n; $r; $labels; $spec): {kind: "Deployment", metadata: {name: $n, labels: {}},
    spec: {replicas: $r, selector: {matchLabels: $labels}, template: {metadata: {labels: $labels}, spec: $spec}}, status: {readyReplicas: $r}};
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
    {kind: "CronJob", metadata: {name: "legacy-cleanup-job", labels: {}}, spec: {suspend: false, jobTemplate: {spec: {template: {spec: {containers: [{name: "x"}]}}}}}},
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
  rm -f "$FAKE_OC"/fail-* "$FAKE_OC"/stuck-rollout-* "$FAKE_OC/dc-api" "$FAKE_OC/allow-annotate" "$FAKE_OC/stale-backup-mount" \
    "$FAKE_OC/noop-patch" "$FAKE_OC/noop-maintenance"
  touch "$FAKE_OC/maintenance"; echo 0 > "$FAKE_OC/maintenance_enabled"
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
MARK=$(wc -l < "$FAKE_OC/calls.log")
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
if tail -n +"$((MARK + 1))" "$FAKE_OC/calls.log" | grep -qE '^oc (set|patch|scale|replace|create|delete|rollout|apply|annotate)'; then
  bad=$((bad + 1)); echo "FAIL    ...a refused abort changed the cluster"; else ok=$((ok + 1)); echo "ok      ...the refused aborts changed nothing in the cluster"; fi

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
touch "$FAKE_OC/fail-rollout-php"
expect fail "switch --apply stops part-way (php's rollout fails), after tagging, granting and switching env" "$SWITCH" "$NS" --apply
says "exceeded its progress deadline"
rm -f "$FAKE_OC/fail-rollout-php"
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
touch "$FAKE_OC/fail-rollout-php"
expect fail "switch --apply (stops part-way, as before)" "$SWITCH" "$NS" --apply
rm -f "$FAKE_OC/fail-rollout-php"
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

# --- V1503: the switch, the switch back and state-restore stop on errors and prove their result ---------------------
echo "== V1503: switch, switch back, state restore (return 3)"
admin_sql -e "DROP DATABASE moodle_bailout; REVOKE ALL PRIVILEGES ON moodle_bailout.* FROM 'moodle'@'%'"   # return 2's, retired by hand
reset_fixture
"$HERE/state-capture.sh" "$NS" v1503-t > "$W/out.log" 2>&1 && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL  state-capture of the fixture"; tail "$W/out.log"; }
expect pass "new: return 3 (capture v1503-t)" "$G" new "$NS" v1503-t "$FROZEN"
RETURN_ID=$(tail -1 "$W/out.log")
expect pass "import (return 3)" "$IMP" "$W/return.sql.gz"
grants() { admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMA_PRIVILEGES WHERE GRANTEE = '''moodle''@''%''' AND TABLE_SCHEMA = 'moodle_bailout'"; }
kept() { if [ "$(grants)" != 0 ]; then ok=$((ok + 1)); echo "ok      ...the grant stays"; else bad=$((bad + 1)); echo "FAIL    ...the grant was revoked"; fi; }
mod '(.items[] | select(.kind == "ConfigMap") | .data["backup-file"]) = "mariadb=mariadb-galera:3306/moodle_prod\n0 1 * * * default ./backup.sh -s\n"'
expect fail "SW1 switch: no '/moodle' target line in the backup's ConfigMap stops it (no silent no-op)" "$SWITCH" "$NS" --apply
says "needs exactly one 'mariadb=...' target line"
mod '(.items[] | select(.kind == "ConfigMap") | .data["backup-file"]) = "mariadb=mariadb-galera:3306/moodle\n0 1 * * * default ./backup.sh -s\n"'
touch "$FAKE_OC/stale-backup-mount"
expect fail "SW2 switch: the restarted backup still reads moodle (stale mount) stops it" "$SWITCH" "$NS" --apply
says "the running backup doesn't read moodle_bailout"
rm -f "$FAKE_OC/stale-backup-mount"
expect pass "SW3 switch: run again, it finds the target already retargeted, restarts, sees it in the pod" "$SWITCH" "$NS" --apply
says "already retargeted"
says "the running backup reads moodle_bailout"
journal | grep -q 'handover-proven attempt=1' && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...no handover-proven"; }

export CAPTURE=v1503-t
expect pass "U1 unswitch (dry run): differences are the documented status, nothing changed" "$HERE/bailout-unswitch.sh" "$NS"
says "dry run, nothing changed"
touch "$FAKE_OC/fail-get-ConfigMap"
expect fail "U2 unswitch (dry run): a failed read is not swallowed" "$HERE/bailout-unswitch.sh" "$NS"
says "the comparison itself failed"
rm -f "$FAKE_OC/fail-get-ConfigMap"; touch "$FAKE_OC/fail-patch-ConfigMap"
expect fail "U3 unswitch: the ConfigMap's patch fails" "$HERE/bailout-unswitch.sh" "$NS" --apply
says "NOT UNSWITCHED"
kept
rm -f "$FAKE_OC/fail-patch-ConfigMap"; touch "$FAKE_OC/noop-patch"
expect fail "U4 unswitch: a patch that is accepted but doesn't take fails the post-apply comparison" "$HERE/bailout-unswitch.sh" "$NS" --apply
says "POST-APPLY COMPARISON FAILED"
kept
rm -f "$FAKE_OC/noop-patch"; touch "$FAKE_OC/stale-backup-mount"
expect fail "U5 unswitch: the restarted backup still reads moodle_bailout" "$HERE/bailout-unswitch.sh" "$NS" --apply
says "the running backup still reads"
kept
rm -f "$FAKE_OC/stale-backup-mount"
mod '.items += [{kind: "Deployment", metadata: {name: "reporting", labels: {}}, spec: {replicas: 0, selector: {matchLabels: {app: "reporting"}},
     template: {metadata: {labels: {app: "reporting"}}, spec: {containers: [{name: "r", env: [{name: "DB_NAME", value: "moodle_bailout"}]}]}}}}]'
expect fail "U6 unswitch: a consumer the capture doesn't cover still names it" "$HERE/bailout-unswitch.sh" "$NS" --apply
says "Deployment/reporting"
kept
mod 'del(.items[] | select(.kind == "Deployment" and .metadata.name == "reporting"))
     | .items += [{kind: "Pod", metadata: {name: "php-old", labels: {deployment: "php"}, deletionTimestamp: "2026-11-30T00:00:00Z"},
                   spec: {containers: [{name: "php", env: [{name: "DB_NAME", value: "moodle_bailout"}]}]}, status: {phase: "Running"}}]'
expect fail "U7 unswitch: a php pod still terminating (PROVE_WAIT)" "$HERE/bailout-unswitch.sh" "$NS" --apply
says "still terminating"
kept
mod 'del(.items[] | select(.kind == "Pod" and .metadata.name == "php-old"))'
expect pass "U8 unswitch: restored, compared, rolled out, every consumer proven, then the grant revoked" "$HERE/bailout-unswitch.sh" "$NS" --apply
says "unswitched and proven"
if [ "$(grants)" = 0 ]; then ok=$((ok + 1)); else bad=$((bad + 1)); echo "FAIL    ...the grant is still there"; fi
unset CAPTURE

route_to() { jq -r '.items[] | select(.kind == "Route" and .metadata.name == "moodle") | .spec.to.name' "$FAKE_OC/objects.json"; }
mod '(.items[] | select(.kind == "Route") | .spec.to.name) = "web"'; rm -f "$FAKE_OC/maintenance"
"$HERE/state-capture.sh" "$NS" v1503-open > "$W/out.log" 2>&1 && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL  state-capture (open)"; tail "$W/out.log"; }
mod '(.items[] | select(.kind == "Route") | .spec.to.name) = "maintenance-message"'; touch "$FAKE_OC/maintenance"
mod '(.items[] | select(.kind == "Deployment" and .metadata.name == "php") | .status) = {}'
expect fail "SR1 restore --apply: maintenance can't be restored (php not ready), so it stops before Routes" \
  env RESTORE_SCOPE=maintenance,routes "$HERE/state-restore.sh" "$NS" v1503-open --apply
says "Cron and Routes were NOT restored"
[ "$(route_to)" = maintenance-message ] && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...the Route moved: $(route_to)"; }
mod '(.items[] | select(.kind == "Deployment" and .metadata.name == "php") | .status) = {readyReplicas: 1}'
touch "$FAKE_OC/noop-maintenance"
expect fail "SR2 restore --apply: maintenance doesn't read back as captured, so it stops before Routes" \
  env RESTORE_SCOPE=maintenance,routes "$HERE/state-restore.sh" "$NS" v1503-open --apply
says "reads back as file=true"
[ "$(route_to)" = maintenance-message ] && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...the Route moved: $(route_to)"; }
rm -f "$FAKE_OC/noop-maintenance"; touch "$FAKE_OC/fail-get-Route"
expect fail "SR3 restore --apply: a Route that can't be read is an error, not 'missing'" env RESTORE_SCOPE=routes "$HERE/state-restore.sh" "$NS" v1503-open --apply
says "Route/moodle could not be read"
rm -f "$FAKE_OC/fail-get-Route"; touch "$FAKE_OC/fail-get-CronJob"
expect fail "SR4 restore (dry run): a CronJob that can't be read is an error" env RESTORE_SCOPE=cronjobs "$HERE/state-restore.sh" "$NS" v1503-open
says "CronJob/legacy-cleanup-job could not be read"
rm -f "$FAKE_OC/fail-get-CronJob"
expect pass "SR5 restore --apply: maintenance restored and read back, Routes last, then compared again" \
  env RESTORE_SCOPE=maintenance,routes "$HERE/state-restore.sh" "$NS" v1503-open --apply
says "restored: matches capture"
[ "$(route_to)" = web ] && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...the Route wasn't restored: $(route_to)"; }

# --- V1504: a Pass C fixture beside an open legacy dev ---------------------------------------------------------------
echo "== V1504: a Pass C fixture beside an open legacy dev (return 4 into fixture-test)"
admin_sql <<SQL
CREATE DATABASE moodle_fx_test;
CREATE TABLE moodle_fx_test.config (id INT PRIMARY KEY, name VARCHAR(64), value TEXT);
INSERT INTO moodle_fx_test.config VALUES (1, 'version', '2024100711.03');
CREATE TABLE moodle_fx_test.course (id INT PRIMARY KEY, fullname VARCHAR(128));
INSERT INTO moodle_fx_test.course VALUES (1, 'Site'), (2, 'Course on the fixture');
CREATE USER 'moodle_fx_test'@'%' IDENTIFIED BY '$APPPW';
GRANT ALL PRIVILEGES ON moodle_fx_test.* TO 'moodle_fx_test'@'%';
SQL
FXFROZEN="$P/frozen-checksums-$NS-fx.tsv"
DB=moodle_fx_test "$HERE/frozen-checksums.sh" record "$FXFROZEN" >/dev/null
reset_fixture
# Legacy dev open: its Route on web, cron running, no maintenance. The fixture fenced and frozen beside it.
mod '(.items[] | select(.kind == "Route" and .metadata.name == "moodle") | .spec.to.name) = "web"
     | (.items[] | select(.kind == "Deployment" and .metadata.name == "cron") | .spec.replicas) = 1'
rm -f "$FAKE_OC/maintenance"
mod 'def L: {"replatform.psa-moodle/fixture": "test"};
  def sref: {name: "DB_NAME", valueFrom: {secretKeyRef: {name: "fx-test-secrets", key: "database-name"}}};
  def dep($n; $r; $pl; $spec): {kind: "Deployment", metadata: {name: $n, labels: L},
    spec: {replicas: $r, selector: {matchLabels: $pl}, template: {metadata: {labels: ($pl + L)}, spec: $spec}}, status: {readyReplicas: $r}};
  .items += [
    dep("fx-test-php"; 1; {deployment: "fx-test-php"}; {containers: [{name: "php", env: [sref]}]}),
    dep("fx-test-web"; 1; {deployment: "fx-test-web"}; {containers: [{name: "web"}]}),
    dep("fx-test-cron"; 0; {deployment: "fx-test-cron"}; {containers: [{name: "cron", env: [sref]}]}),
    {kind: "Pod", metadata: {name: "fx-test-php-1", labels: ({deployment: "fx-test-php"} + L)}, spec: {containers: [{name: "php", env: [sref]}]}, status: {phase: "Running"}},
    {kind: "Secret", metadata: {name: "fx-test-secrets", labels: L}, data: {"database-name": ("moodle_fx_test" | @base64)}},
    {kind: "Service", metadata: {name: "fx-test-web", labels: L}, spec: {selector: {deployment: "fx-test-web"}}},
    {kind: "Service", metadata: {name: "fx-test-php", labels: L}, spec: {selector: {deployment: "fx-test-php"}}},
    {kind: "Route", metadata: {name: "fx-test", labels: L, annotations: {}}, spec: {to: {name: "maintenance-message"}}}]'
touch "$FAKE_OC/maintenance-fx-test-php"; echo 0 > "$FAKE_OC/maintenance_enabled-fx-test-php"
legacy_state() {  # everything of legacy's: its objects, maintenance, the server's accounts and legacy's return database
  { jq -S '[.items[] | select((.metadata.labels // {})["replatform.psa-moodle/fixture"] == null)]' "$FAKE_OC/objects.json"
    for f in maintenance maintenance_enabled; do [ -e "$FAKE_OC/$f" ] && echo "$f: $(cat "$FAKE_OC/$f")"; done
    admin_sql -N -B -e "SHOW GRANTS FOR 'moodle'@'%'"
    admin_sql -N -B -e "SELECT CONCAT(SCHEMA_NAME, ' ', SCHEMA_COMMENT) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME IN ('moodle', 'moodle_bailout')"
  } | shasum -a 256
}
before=$(legacy_state)

expect fail "F1 no target given where a fixture exists: the capture refuses" "$HERE/state-capture.sh" "$NS" passc-any
says "holds a Pass C fixture"
[ ! -e "$P/state-$NS-passc-any" ] && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...a partial capture was left"; }
expect fail "F1 ...and so does the fence check" "$HERE/verify-legacy-fenced.sh" "$NS"
says "LEGACY_TARGET=legacy or LEGACY_TARGET=fixture-<target>"
expect pass "F2 legacy's capture: only legacy's objects" env LEGACY_TARGET=legacy "$HERE/state-capture.sh" "$NS" passc-legacy
c="$P/state-$NS-passc-legacy"
if ! grep -q 'fx-test' "$c/workloads.json" "$c/routes.json" && grep -q '"moodle"' "$c/routes.json" && grep -qx 'target: legacy' "$c/meta.txt"; then
  ok=$((ok + 1)); echo "ok      ...no fixture object in it, legacy's Route is"; else bad=$((bad + 1)); echo "FAIL    ...legacy's capture has the wrong objects"; fi
expect pass "F3 the fixture's capture: only its objects, its own maintenance" env LEGACY_TARGET=fixture-test "$HERE/state-capture.sh" "$NS" passc-fx
c="$P/state-$NS-passc-fx"
if [ "$(jq -r '[.[].name] | join(" ")' "$c/workloads.json")" = "fx-test-php fx-test-web fx-test-cron" ] \
   && [ "$(jq -r '[.[].metadata.name] | join(" ")' "$c/routes.json")" = fx-test ] && [ "$(jq .climaintenance_file "$c/maintenance.json")" = true ]; then
  ok=$((ok + 1)); echo "ok      ...fx-test-php/web/cron, Route fx-test, CLI maintenance on"; else bad=$((bad + 1)); echo "FAIL    ...the fixture's capture has the wrong objects"; fi
expect pass "F4 the fixture is fenced while legacy dev is open" env LEGACY_TARGET=fixture-test "$HERE/verify-legacy-fenced.sh" "$NS"
expect fail "F4 ...and legacy dev itself is not" env LEGACY_TARGET=legacy "$HERE/verify-legacy-fenced.sh" "$NS"
says "moodle->web"
expect fail "F5 a return into the fixture refuses legacy's capture" env LEGACY_TARGET=fixture-test "$G" new "$NS" passc-legacy "$FXFROZEN"
says "capture passc-legacy is target legacy's, not fixture-test's"
expect pass "F5 new: return 4 into fixture-test (beside return 3's still-open moodle_bailout)" env LEGACY_TARGET=fixture-test "$G" new "$NS" passc-fx "$FXFROZEN"
RETURN_ID=$(tail -1 "$W/out.log")
grep -qx 'TARGET_NAME=fixture-test' "$R/$RETURN_ID/record.env" && grep -qx 'DB=moodle_fx_test_bailout' "$R/$RETURN_ID/record.env" \
  && grep -qx 'APP_USER=moodle_fx_test' "$R/$RETURN_ID/record.env" && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...record: $(cat "$R/$RETURN_ID/record.env")"; }
expect fail "F6 the return refuses another LEGACY_TARGET" env LEGACY_TARGET=legacy "$G" status
says "is into target fixture-test, not LEGACY_TARGET=legacy"
expect pass "F7 import into the fixture's own return database" "$IMP" "$W/return.sql.gz"
[ "$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle_fx_test_bailout'")" = 1 ] \
  && [ "$(admin_sql -N -B -e "SELECT COUNT(*) FROM mysql.user WHERE User = 'moodle_fx_test_import'")" = 0 ] \
  && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...moodle_fx_test_bailout missing, or its import account left"; }
expect pass "F8 switch the fixture: its consumers, its account, no backup" "$SWITCH" "$NS" --apply
says "target fixture-test has no database backup"
says "php fx-test-php-1: dbname=moodle_fx_test_bailout"
fxdb() { jq -r --arg d "$1" '.items[] | select(.kind == "Deployment" and .metadata.name == $d) | .spec.template.spec.containers[0].env[] | select(.name == "DB_NAME") | .value // "secret"' "$FAKE_OC/objects.json"; }
[ "$(fxdb fx-test-php)" = moodle_fx_test_bailout ] && [ "$(fxdb fx-test-cron)" = moodle_fx_test_bailout ] && [ "$(fxdb php)" = secret ] \
  && [ "$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMA_PRIVILEGES WHERE GRANTEE = '''moodle_fx_test''@''%''' AND TABLE_SCHEMA = 'moodle_fx_test_bailout'")" != 0 ] \
  && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...fixture php=$(fxdb fx-test-php) cron=$(fxdb fx-test-cron), legacy php=$(fxdb php)"; }
expect pass "F9 legacy dev unchanged while the fixture runs on its returned database" "$HERE/legacy-unchanged.sh" "$NS" passc-legacy
says "LEGACY UNCHANGED"
expect pass "F10 abandon the fixture's return: switched back, proven, dropped, closed (drains 60 s)" "$CLEAN" "$NS" --apply
says "unswitched and proven"
grep -q 'step 2 consumers on moodle_fx_test, proven' "$R/$RETURN_ID/pending-cleanup.md" && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...step 2 not recorded"; }
[ "$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle_fx_test_bailout'")" = 0 ] \
  && [ "$(fxdb fx-test-php)" = secret ] && journal | grep -q ' closed$' && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...not cleaned up"; }
expect pass "F11 legacy dev unchanged afterwards" "$HERE/legacy-unchanged.sh" "$NS" passc-legacy
[ "$(legacy_state)" = "$before" ] && ok=$((ok + 1)) && echo "ok      ...legacy's objects, maintenance, grants and moodle_bailout exactly as before" \
  || { bad=$((bad + 1)); echo "FAIL    ...something of legacy's changed"; }
expect pass "F11 ...legacy's frozen moodle unchanged too" env DB=moodle "$HERE/frozen-checksums.sh" compare "$FROZEN"
expect fail "F12 a fixture's capture is never restored as legacy's" env LEGACY_TARGET=legacy RESTORE_SCOPE=all "$HERE/state-restore.sh" "$NS" passc-fx
says "capture 'passc-fx' is target fixture-test's"
expect fail "F13 a fixture's Route isn't opened under legacy's gate" env -u RETURN_ID LEGACY_TARGET=legacy "$HERE/unrestrict-routes.sh" "$NS" "$W/rstate" fx-test
says "Route fx-test is not one of legacy target legacy's"
expect pass "F14 render: the return Job mounts the fixture's volume" env LEGACY_TARGET=fixture-test OPS_IMAGE=registry.example/ops@sha256:0 "$HERE/legacy-target.sh" render "$HERE/return-files-job.yaml"
grep -q 'claimName: "fx-test-data"' "$W/out.log" && ! grep -qE '\$\{(LT_[A-Z_]+|OPS_IMAGE)\}' "$W/out.log" && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...rendered claim or leftover variable"; }
expect fail "F14 ...and refuses a variable with no value" env LEGACY_TARGET=fixture-test OPS_IMAGE= "$HERE/legacy-target.sh" render "$HERE/return-files-job.yaml"
says "uses \${OPS_IMAGE}, which has no value"
expect fail "F14 ...and a render with no target" env -u LEGACY_TARGET OPS_IMAGE=x "$HERE/legacy-target.sh" render "$HERE/return-files-job.yaml"
says "render needs LEGACY_TARGET"
# Bundles are data, checked value by value; a bundle changed during a return stops it.
TD="$W/targets"; cp -R "$HERE/targets" "$TD"
printf 'LT_SURPRISE=1\n' >> "$TD/fixture-test.env"
expect fail "F15 a bundle with an unknown key" env LT_TARGETS_DIR="$TD" LEGACY_TARGET=fixture-test "$HERE/legacy-target.sh" show "$NS"
says "unknown key LT_SURPRISE"
cp "$HERE/targets/fixture-test.env" "$TD/fixture-test.env"; sed -i.bak 's/^LT_RETURN_DB=.*/LT_RETURN_DB=moodle_fx_test/' "$TD/fixture-test.env"
expect fail "F15 a bundle whose return database is its frozen one" env LT_TARGETS_DIR="$TD" LEGACY_TARGET=fixture-test "$HERE/legacy-target.sh" show "$NS"
says "can't be the frozen one"
cp "$HERE/targets/fixture-test.env" "$TD/fixture-test.env"; printf "LT_PHP='\$(touch %s/pwned)'\n" "$W" >> "$TD/fixture-test.env"
expect fail "F15 a value that would run code is refused, not run" env LT_TARGETS_DIR="$TD" LEGACY_TARGET=fixture-test "$HERE/legacy-target.sh" show "$NS"
[ ! -e "$W/pwned" ] && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...the bundle ran code"; }
cp "$HERE/targets/fixture-test.env" "$TD/fixture-test.env"
expect pass "F16 return 5 with a copied bundle" env LT_TARGETS_DIR="$TD" LEGACY_TARGET=fixture-test "$G" new "$NS" passc-fx "$FXFROZEN"
RETURN_ID=$(tail -1 "$W/out.log")
echo "# a later edit" >> "$TD/fixture-test.env"
expect fail "F16 the bundle changed after the return began: refused" env LT_TARGETS_DIR="$TD" "$G" status
says "bundle has changed since the return began"
cp "$HERE/targets/fixture-test.env" "$TD/fixture-test.env"
expect pass "F16 ...and with it restored, the return closes" env LT_TARGETS_DIR="$TD" "$G" close

echo
echo "passed $ok, failed $bad"
[ "$bad" -eq 0 ]
