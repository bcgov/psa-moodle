#!/usr/bin/env bash
# Pass C's isolated legacy fixture (replatform runbook §9 "Isolated legacy fixture for Pass C"; J3, S8, S16, V1504):
# test's (or prod's) legacy, started in 950003-dev from its recovery package alone, beside legacy dev and the new stack,
# on its own database on legacy dev's Galera. Pass C returns into it (§14 with LEGACY_TARGET=fixture-<target>).
#
#   fixture.sh render    <target> <package>                        local: the fixture's objects (JSON)
#   fixture.sh code-list <target> <package>                        local: the code a fixture php pod must see
#   fixture.sh check     <target> <package> <dump> <files>         read-only: everything build needs; changes nothing
#   FX_DUMP_BYTES=<n> fixture.sh check <target> <package> - -      read-only: the cluster's part alone, before the
#                                                                  target's dump and files exist (a dump of n bytes)
#   fixture.sh build     <target> <package> <dump> <files> [--apply]   CHANGES THE CLUSTER; a dry run without --apply
#   fixture.sh delete    <target> [--apply]                        CHANGES THE CLUSTER: S16 deletion, then verified
#
#   TARGET=galera:950003-dev/<galera pod> for check, build and delete (rp-mariadb-target.sh)
#
# <target>   test or prod. Its bundle (targets/fixture-<target>.env) names everything; this script refuses a bundle that
#            disagrees with the names it builds, since the return tooling finds the fixture only through the bundle.
# <package>  the target's recovery package (recovery-package.sh 950003-<target>): manifests, image copies, code
# <dump>     the target's verified dump: `mariadb-dump --single-transaction ... moodle | gzip`, one database, footer
# <files>    the target's verified moodledata copy (offsite-copy.sh: part-NN.tar, SHA256SUMS.txt, manifest.sha256),
#            its referenced filedir plus secret/, and lang/ if the target has files there (test's and prod's lang/ are
#            empty: their language customisations live in the database, tool_customlang)
#
# What it builds is fixture.jq's render of the package, nothing else; the recorded differences are listed there. The
# php-fpm pool still names redis-proxy for sessions (php_value, which Moodle's file handler overrides per request), and
# the fixture's egress policy blocks Redis anyway: the fixture can't reach legacy dev's Redis.
#
# build, in order; each phase checks what exists and continues only from a state it recognises (a re-run after a
# failure resumes; anything else stops with "delete first"):
#   0. check (below); --apply needs every check to pass
#   1. images     ImageStreams fx-<t>-php/web/cron, then the package's own copies pushed by digest (skopeo
#                 --preserve-digests) and read back from the registry by that digest
#   2. objects    every rendered object, created with the hash of its render; an existing one must carry the same hash
#   3. database   moodle_fx_<t> (tagged loading), its account (privileges on it only), the Secret; the dump copied into
#                 a Galera pod and checked by SHA-256 there, loaded AS THAT ACCOUNT (so nothing outside moodle_fx_<t> can
#                 be written), definers dropped; then its tables equal the dump's on every node, tagged loaded
#   4. files      a loader pod (the fixture's php image; the egress policy) extracts the package's code and the copy's
#                 parts into the fixture's volumes; each volume then equals its list file for file (SHA-256, in the pod)
#   5. start      php, web and cron at 1; which-db.php and the cron probe on moodle_fx_<t>; restart-proof.sh's checks
# check (read-only): the bundle; the package's checksums and source; the render; the dump (footer, nothing outside its
#   own database, its tables); the files (parts, manifest, filedir/ and secret/, size); no live selector reaches a fixture
#   pod and no fixture selector reaches a live pod; no other egress policy selects fixture pods; Galera: its Service, 5
#   nodes Synced, free space on every node for the dump twice over (data and binlog) plus a reserve; the quota; and
#   what of the fixture exists already, including its databases and accounts.
# delete: refuses while a return into the fixture is open, or if anything labelled as the fixture is named otherwise;
#   scales it to 0, drops its databases (only those tagged as the fixture's or a return's) and accounts, deletes every
#   labelled object, then proves nothing of it is left, by label, by name prefix and on every Galera node.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/legacy-target.sh"
usage() { sed -n '2,13p' "$0" >&2; exit 2; }
CMD=${1:-}; T=${2:-}
case "$CMD" in render|code-list|check|build|delete) ;; *) usage ;; esac
[[ "$T" =~ ^(test|prod)$ ]] || usage
NS=950003-dev   # the only namespace for experiments (CLAUDE.md); a fixture is never built anywhere else
P="fx-$T-"; LABEL="$LT_FIXTURE_LABEL=$T"; SECRET="${P}moodle-secrets"; LOADER="${P}loader"
DATA_SIZE=${FX_DATA_SIZE:-4Gi}
RESERVE_KIB=${FX_GALERA_RESERVE_KIB:-1048576}           # free space every Galera node keeps beyond the load (1 GiB)
SKOPEO_IMAGE=quay.io/skopeo/stable:v1.16.1
KINDS=deployments,replicasets,pods,services,routes,configmaps,secrets,persistentvolumeclaims,networkpolicies,imagestreams,jobs
die() { echo "fixture $T: $*" >&2; exit 1; }
log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"; }
WORK=$(mktemp -d); CLEANUP=()
cleanup() { local c; for c in ${CLEANUP[@]+"${CLEANUP[@]}"}; do eval "$c" >/dev/null 2>&1 || true; done; rm -rf "$WORK"; }
trap cleanup EXIT
umask 077

lt_use "fixture-$T"
# The bundle and this builder agree name for name.
for pair in "LT_PHP=${P}php" "LT_WEB=${P}web" "LT_CRON=${P}cron" "LT_PHP_CONTAINER=php" "LT_CODE_PVC=${P}app-data" \
            "LT_DATA_PVC=${P}data" "LT_CODE=/var/www/html" "LT_DATA=/var/www/moodledata" "LT_DB=moodle_fx_$T" \
            "LT_APP_USER=moodle_fx_$T" "LT_RETURN_DB=moodle_fx_${T}_bailout" "LT_IMPORT_USER=moodle_fx_${T}_import" \
            "LT_SELECTOR=$LABEL" "LT_ENV_CONSUMERS=${P}php ${P}cron" "LT_BACKUP=" "LT_BACKUP_CM="; do
  k=${pair%%=*}; v=${pair#*=}
  [ "${!k}" = "$v" ] || die "bundle fixture-$T sets $k=${!k}; this builder makes $v"
done
TAG="psa-fixture target=$T"   # the fixture database's COMMENT starts with this; delete drops nothing else

# --- local: render ---------------------------------------------------------------------------------------------------
render() {  # <package>: the render (objects, loader, overlays), keys sorted
  local pkg=$1 f c digests='{}' names src
  for f in deployments configmaps services persistentvolumeclaims; do
    [ -f "$pkg/manifests/$f.json" ] || die "$pkg is not a recovery package (no manifests/$f.json)"
  done
  # A fixture is built only from its own target's package.
  src=$(jq -r '.items[] | select(.metadata.name == "php") | .spec.template.spec.containers[0].image' "$pkg/manifests/deployments.json" \
        | sed -n 's#^image-registry\.openshift-image-registry\.svc:5000/\([^/]*\)/.*#\1#p')
  [ "$src" = "950003-$T" ] || die "package $pkg is ${src:-an unknown namespace}'s, not 950003-$T's"
  for c in php web cron; do
    [ -f "$pkg/images/$c/manifest.json" ] || die "the package holds no copy of the $c image (images/$c/manifest.json)"
    digests=$(jq -c --arg c "$c" --arg d "sha256:$(shasum -a 256 "$pkg/images/$c/manifest.json" | cut -d' ' -f1)" \
      '. + {($c): $d}' <<< "$digests")
  done
  names=$(jq -n -c --arg php "$LT_PHP" --arg web "$LT_WEB" --arg cron "$LT_CRON" --arg code "$LT_CODE_PVC" \
    --arg data "$LT_DATA_PVC" '{php: $php, web: $web, cron: $cron, code_pvc: $code, data_pvc: $data}')
  jq -n -S -f "$HERE/fixture.jq" --arg t "$T" --arg ns "$NS" --argjson n "$names" --argjson digests "$digests" \
    --arg data_size "$DATA_SIZE" --slurpfile D "$pkg/manifests/deployments.json" \
    --slurpfile C "$pkg/manifests/configmaps.json" --slurpfile S "$pkg/manifests/services.json" \
    --slurpfile P "$pkg/manifests/persistentvolumeclaims.json"
}
# The code list a fixture php pod must see: the package's own, except the files the fixture mounts over the code
# (config.php, redis-stats.php), whose expected SHA-256 is that of the rendered ConfigMap key.
code_list() {  # <package> <render file>
  local pkg=$1 r=$2 path cm key sum list
  list=$(cat "$pkg/code/code.sha256")
  while IFS=$'\t' read -r path cm key; do
    sum=$(jq -j --arg cm "$cm" --arg k "$key" '.objects[] | select(.kind == "ConfigMap" and .metadata.name == $cm)
      | .data[$k] // error("no key")' "$r" | shasum -a 256 | cut -d' ' -f1)
    awk -v p="$path" 'substr($0, 67) == p {f = 1} END {exit !f}' <<< "$list" || die "the package's code list has no $path"
    list=$(awk -v p="$path" -v s="$sum" 'substr($0, 67) == p {print s "  " p; next} {print}' <<< "$list")
  done < <(jq -r '.overlays[] | [.path, .configmap, .key] | @tsv' "$r")
  printf '%s\n' "$list"
}

# --- local: inputs ---------------------------------------------------------------------------------------------------
check_package() {  # <package> (its source namespace is checked by render)
  local pkg=$1
  [ -f "$pkg/SHA256SUMS" ] && (cd "$pkg" && shasum -a 256 -c SHA256SUMS --quiet >/dev/null 2>&1) \
    || die "package $pkg: missing or failing SHA256SUMS"
  [ -f "$pkg/code/code.tar.gz" ] && [ -s "$pkg/code/code.sha256" ] || die "package $pkg has no code copy"
  # The code is extracted without its first component (the volume root's `./` entry, below), so every member must be
  # under ./ or it would land in the wrong place.
  [ "$(tar -tzf "$pkg/code/code.tar.gz" | awk '!/^\.\// {n++} END {print n + 0}')" = 0 ] \
    || die "package $pkg: code.tar.gz has members outside ./"
  echo "ok    package $(basename "$pkg"): checksums, 950003-$T's, $(grep -c . "$pkg/code/code.sha256") code files"
}
# Not a full allowlist (the account that loads it can't write outside its own database: Set A drill 5), but a dump
# that tries is refused before it gets near Galera. Row data (INSERT lines) is never scanned or printed.
#
# Triggers (prod's dump has one, trg_log_completion_criteria_delete): dev's Galera logs binary (log_bin=1,
# log_bin_trust_function_creators=0), so an account without SUPER can't create one (error 1419). Each trigger block
# (`DELIMITER ;;` to `DELIMITER ;`, with the SET lines around it) is taken out of the load and created afterwards by the
# administrator, with the fixture's account as its definer. mariadb-dump brackets a trigger made under another database
# collation with `ALTER DATABASE \`<source>\` CHARACTER SET .. COLLATE .. ;` lines (prod's name `moodle`, which in dev is
# legacy dev's own database): those are allowed only right around a trigger block, and never sent to Galera.
# Refused here: any other ALTER DATABASE, a block that isn't exactly one trigger (a routine or event), and a trigger
# whose text qualifies a name with anything but OLD or NEW (it could reach another database as the administrator).
ALTER_DB_RE='^ALTER DATABASE `[^`]+` CHARACTER SET [A-Za-z0-9_]+ COLLATE [A-Za-z0-9_]+ ;$'
DUMP_TRIGGER_SQL="$WORK/dump.triggers.sql"
split_triggers() {  # stdin: the dump's lines without INSERTs. stdout: the rest; trigger blocks to $1; problems to $2
  awk -v trig="$1" -v err="$2" -v alter_re="$ALTER_DB_RE" '
    function flush(  i) { for (i = 1; i <= ns; i++) print sets[i]; ns = 0 }
    function problem(m) { print m > err; bad = 1 }
    function check_block(  b) {
      b = body
      if (gsub(/\/\*!50003 CREATE\*\//, "", b) != 1 || b !~ /^ *\/\*!50017 DEFINER=`[^`]*`@`[^`]*`\*\/ \/\*!50003 TRIGGER (`[^`]+`|[A-Za-z0-9_$]+)(\.(`[^`]+`|[A-Za-z0-9_$]+))? /)
        { problem("a DELIMITER block that is not exactly one trigger (a routine or event?)"); return }
      sub(/^ *\/\*!50017 DEFINER=`[^`]*`@`[^`]*`\*\//, "", b)
      gsub(/'\''([^'\''\\]|\\.)*'\''/, "", b)                       # string literals
      gsub(/(^|[^A-Za-z0-9_$`])[Oo][Ll][Dd]\.|(^|[^A-Za-z0-9_$`])[Nn][Ee][Ww]\./, " ", b)
      if (b ~ /`[^`]+`[ ]*\.|(^|[^A-Za-z0-9_$`.])[A-Za-z_][A-Za-z0-9_$]*[ ]*\./)
        problem("a trigger qualifies a name with something other than OLD or NEW (another database?)")
    }
    {
      line = $0; isalter = (line ~ alter_re); isset = (line ~ /^\/\*!50003 SET [^;]*\*\/ ;$/)
      if (st == 1) { print line > trig; if (line == "DELIMITER ;") { check_block(); st = 2 } else body = body " " line; next }
      if (line == "DELIMITER ;;") {
        for (i = 1; i <= ns; i++) print sets[i] > trig; ns = 0
        print line > trig; st = 1; body = ""; pending = 0; next
      }
      if (st == 2) { if (isset) { print line > trig; next } st = 0; if (isalter) next }
      if (isalter) { if (pending) problem("ALTER DATABASE outside a trigger block"); pending = 1; flush(); next }
      if (isset) { sets[++ns] = line; next }
      if (pending) { problem("ALTER DATABASE outside a trigger block"); pending = 0 }
      flush(); print line
    }
    END { if (st == 1) problem("a DELIMITER block without its end"); if (pending) problem("ALTER DATABASE outside a trigger block"); flush() }'
}
DUMP_TABLES="$WORK/dump.tables"
check_dump() {  # <dump.sql.gz>: sets DUMP_SUM DUMP_BYTES DUMP_TRIGGERS; writes the trigger blocks to $DUMP_TRIGGER_SQL
  local d=$1 last bad
  [ -f "$d" ] || die "no dump at $d"
  gzip -t "$d" 2>/dev/null || die "dump $d: not a complete gzip file"
  last=$(gzip -dc "$d" | awk 'NF {l = $0} END {print l}')
  [[ "$last" == "-- Dump completed on "* ]] || die "dump $d: no '-- Dump completed' footer, so it may be incomplete"
  : > "$DUMP_TRIGGER_SQL"; : > "$WORK/dump.problems"
  gzip -dc "$d" | grep -v '^INSERT INTO ' | split_triggers "$DUMP_TRIGGER_SQL" "$WORK/dump.problems" > "$WORK/dump.rest"
  [ ! -s "$WORK/dump.problems" ] || die "dump $d: $(sort -u "$WORK/dump.problems" | paste -sd ';' -)"
  bad=$(grep -ciE '^[[:space:]]*(USE|GRANT|REVOKE|INSTALL|UNINSTALL|FLUSH|PURGE|SHUTDOWN|KILL|(CREATE|DROP|ALTER)[[:space:]]+(DATABASE|SCHEMA|USER|SERVER|ROLE)|RENAME[[:space:]]+USER|SET[[:space:]]+(PASSWORD|GLOBAL|ROLE|DEFAULT[[:space:]]+ROLE)|CHANGE[[:space:]]+MASTER|LOAD[[:space:]]+DATA)([[:space:]]|;|$)' "$WORK/dump.rest" || true)
  [ "$bad" = 0 ] || die "dump $d: $bad statement(s) reach outside its own database (USE, CREATE DATABASE, GRANT, ...)"
  gzip -dc "$d" | sed -n 's/^CREATE TABLE `\([A-Za-z0-9_]*\)` (.*/\1/p' | LC_ALL=C sort > "$DUMP_TABLES"
  [ -s "$DUMP_TABLES" ] || die "dump $d creates no tables"
  [ "$(wc -l < "$DUMP_TABLES")" = "$(LC_ALL=C sort -u "$DUMP_TABLES" | wc -l)" ] || die "dump $d creates a table twice"
  DUMP_TRIGGERS=$(gzip -dc "$d" | grep -v '^INSERT INTO ' | grep -cE '^/\*!50003 CREATE\*/ .*TRIGGER' || true)
  [ "$(grep -c '^DELIMITER ;;$' "$DUMP_TRIGGER_SQL" || true)" = "$DUMP_TRIGGERS" ] \
    || die "dump $d: $DUMP_TRIGGERS trigger(s) but $(grep -c '^DELIMITER ;;$' "$DUMP_TRIGGER_SQL" || true) trigger block(s)"
  DUMP_BYTES=$(gzip -dc "$d" | wc -c | tr -d ' ')
  DUMP_SUM=$(shasum -a 256 "$d" | cut -d' ' -f1)
  echo "ok    dump $(basename "$d"): footer, nothing outside its database, $(grep -c . "$DUMP_TABLES") tables, $DUMP_TRIGGERS trigger(s) (created by the administrator), $((DUMP_BYTES / 1048576)) MiB"
}
check_files() {  # <offsite-copy dest>: sets FILES_BYTES
  local f=$1 parts sums p
  [ -f "$f/SHA256SUMS.txt" ] && [ -s "$f/manifest.sha256" ] || die "$f is not an offsite-copy.sh copy"
  (cd "$f" && shasum -a 256 -c SHA256SUMS.txt --quiet >/dev/null 2>&1) || die "$f: a part doesn't match SHA256SUMS.txt"
  parts=$(find "$f" -maxdepth 1 -name 'part-*.tar' | wc -l | tr -d ' '); sums=$(grep -c . "$f/SHA256SUMS.txt")
  [ "$parts" = "$sums" ] && [ "$parts" -gt 0 ] || die "$f: $parts parts, $sums sums"
  awk '{p = substr($0, 67)} p ~ /^secret\// {s = 1} p ~ /^filedir\// {d = 1} END {exit !(s && d)}' \
    "$f/manifest.sha256" || die "$f lacks filedir/ or secret/ (both come from the copy, S12)"
  langs=$(awk '{p = substr($0, 67)} p ~ /^lang\// {n++} END {print n + 0}' "$f/manifest.sha256")
  FILES_BYTES=0
  for p in "$f"/part-*.tar; do FILES_BYTES=$((FILES_BYTES + $(wc -c < "$p"))); done
  echo "ok    files $(basename "$f"): $parts parts verified, $(grep -c . "$f/manifest.sha256") files ($langs in lang/), $((FILES_BYTES / 1048576)) MiB"
}

# --- cluster: read-only ----------------------------------------------------------------------------------------------
SELJQ='
  def sel_match($sel; $labels):
    if $sel == null then false else
      (($sel.matchLabels // {}) | to_entries | all(.value == ($labels[.key] // null)))
      and (($sel.matchExpressions // []) | all(
        .key as $k | .values as $vs | ($labels[$k] // null) as $v
        | if .operator == "In" then ($v != null and ($vs | index($v)) != null)
          elif .operator == "NotIn" then ($v == null or ($vs | index($v)) == null)
          elif .operator == "Exists" then ($labels | has($k))
          elif .operator == "DoesNotExist" then ($labels | has($k) | not)
          else false end))
    end;
  def as_sel: if . == null or . == {} then null else {matchLabels: .} end;'
check_cluster() {  # <render file>: prints ok/FAIL lines; returns 1 on any FAIL
  local r=$1 fail=0 out gsel want q h ap
  # Files, not arguments: a namespace's objects outgrow the argument list (2026-12-01, against 950003-dev).
  oc get deployments,statefulsets,daemonsets,replicasets,cronjobs,jobs,pods,services,networkpolicies,poddisruptionbudgets \
     -n "$NS" -o json > "$WORK/live.json" || { echo "FAIL  could not read the namespace's workloads, Services and policies"; return 1; }
  # Selectors both ways, and egress: NetworkPolicies are additive, so any other Egress policy that selects a fixture
  # pod widens what it may reach.
  out=$(jq -r --slurpfile L "$WORK/live.json" --arg lk "$LT_FIXTURE_LABEL" --arg t "$T" "$SELJQ"'
    (.objects + [.loader]) as $mine
    | [$mine[] | if .kind == "Deployment" then {who: "Deployment/\(.metadata.name)", labels: .spec.template.metadata.labels}
                 elif .kind == "Pod" then {who: "Pod/\(.metadata.name)", labels: .metadata.labels} else empty end] as $newpods
    | [$mine[] | if .kind == "Service" then {who: "Service/\(.metadata.name)", sel: (.spec.selector | as_sel)}
                 elif .kind == "Deployment" then {who: "Deployment/\(.metadata.name)", sel: .spec.selector}
                 elif .kind == "NetworkPolicy" then {who: "NetworkPolicy/\(.metadata.name)", sel: .spec.podSelector}
                 else empty end] as $newsels
    | [$L[0].items[] | select(((.metadata.labels // {})[$lk] // "") != $t)] as $others
    | [$others[] | if (.kind | IN("Deployment","StatefulSet","DaemonSet","ReplicaSet","Job")) then
                     {who: "\(.kind)/\(.metadata.name)", labels: (.spec.template.metadata.labels // {})}
                   elif .kind == "CronJob" then {who: "CronJob/\(.metadata.name)", labels: (.spec.jobTemplate.spec.template.metadata.labels // {})}
                   elif .kind == "Pod" then {who: "Pod/\(.metadata.name)", labels: (.metadata.labels // {})} else empty end] as $oldpods
    | [$others[] | if .kind == "Service" then {who: "Service/\(.metadata.name)", sel: (.spec.selector | as_sel)}
                   elif (.kind | IN("Deployment","StatefulSet","DaemonSet","ReplicaSet")) then {who: "\(.kind)/\(.metadata.name)", sel: .spec.selector}
                   elif .kind == "PodDisruptionBudget" then {who: "PodDisruptionBudget/\(.metadata.name)", sel: (.spec.selector // null)}
                   elif .kind == "NetworkPolicy" and ((.spec.podSelector // {}) != {}) then {who: "NetworkPolicy/\(.metadata.name)", sel: .spec.podSelector}
                   else empty end] as $oldsels
    | ([$newsels[] as $s | $oldpods[] | select(sel_match($s.sel; .labels)) | "FAIL  fixture \($s.who) selects \(.who)"]
       + [$oldsels[] as $s | $newpods[] | select(sel_match($s.sel; .labels)) | "FAIL  \($s.who) selects fixture \(.who)"]
       + [$others[] | select(.kind == "NetworkPolicy")
          | select((((.spec.policyTypes // []) | index("Egress")) != null) or (.spec.egress != null))
          | .metadata.name as $np | (.spec.podSelector // {}) as $ps
          | $newpods[] | select(sel_match($ps; .labels))
          | "FAIL  NetworkPolicy/\($np) also selects fixture \(.who): its egress would add to the fixture'"'"'s"]) as $f
    | if ($f | length) > 0 then $f[] else "ok    selectors: no live selector reaches a fixture pod, no fixture selector a live pod; no other egress policy selects one" end' "$r") \
    || { echo "FAIL  the selector check itself failed"; return 1; }
  printf '%s\n' "$out"; grep -q '^FAIL' <<< "$out" && fail=1
  # Galera: the fixture's egress names its pods by the Service's selector; every node Synced and with room.
  gsel=$(oc get svc mariadb-galera -n "$NS" -o json | jq -c '.spec.selector') || { echo "FAIL  no mariadb-galera Service"; return 1; }
  want=$(jq -c '.objects[] | select(.kind == "NetworkPolicy") | .spec.egress[1].to[0].podSelector.matchLabels' "$r")
  if [ "$gsel" = "$want" ]; then echo "ok    mariadb-galera selects $gsel, as the egress policy expects"
  else echo "FAIL  mariadb-galera selects $gsel; the egress policy allows $want"; fail=1; fi
  q="SELECT COALESCE((SELECT VARIABLE_VALUE FROM information_schema.GLOBAL_STATUS WHERE VARIABLE_NAME = 'WSREP_LOCAL_STATE_COMMENT'), 'no-wsrep')"
  if h=$(each_node_sql "$q"); then
    if [ "${TARGET%%:*}" = galera ] && grep -qv $'\tSynced$' <<< "$h"; then echo "FAIL  Galera nodes not all Synced: $(tr '\n' ' ' <<< "$h")"; fail=1
    else echo "ok    database server: $(grep -c . <<< "$h") node(s), $(cut -f2 <<< "$h" | sort -u | tr '\n' ' ')"; fi
  else echo "FAIL  could not ask every database node"; fail=1; fi
  if ap=$(node_free_kib); then
    need=$(( DUMP_BYTES * 2 / 1024 + RESERVE_KIB ))
    if awk -F'\t' -v n="$need" '$2 < n {bad = 1} END {exit bad}' <<< "$ap"; then
      echo "ok    free space: every node has at least $((need / 1024)) MiB (the dump twice, for its data and binlog, plus $((RESERVE_KIB / 1024)) MiB): $(awk -F'\t' '{printf "%s %d MiB  ", $1, $2 / 1024}' <<< "$ap")"
    else
      echo "FAIL  free space: a node has less than $((need / 1024)) MiB: $(awk -F'\t' '{printf "%s %d MiB  ", $1, $2 / 1024}' <<< "$ap")"; fail=1
    fi
  else echo "FAIL  could not read every node's free space"; fail=1; fi
  check_quota "$r" || fail=1
  return "$fail"
}
node_free_kib() {  # every database node: <node>\t<available KiB> on its data volume
  local p pods want
  case "$TARGET" in
    galera:*)
      want=$(oc get sts mariadb-galera -n "$NS" -o jsonpath='{.spec.replicas}') || return 1
      pods=$(oc get pods -n "$NS" -l app.kubernetes.io/name=mariadb-galera --field-selector=status.phase=Running -o name) || return 1
      [ "$(wc -w <<< "$pods" | tr -d ' ')" = "$want" ] || return 1
      for p in $pods; do
        printf '%s\t%s\n' "${p#pod/}" "$(oc exec -n "$NS" "${p#pod/}" -c mariadb-galera -- df -Pk /bitnami/mariadb | awk 'NR == 2 {print $4}')"
      done ;;
    local:*) printf '%s\t%s\n' "${TARGET#local:}" "$(podman exec "${TARGET#local:}" df -Pk /var/lib/mysql | awk 'NR == 2 {print $4}')" ;;
  esac
}
QTYJQ='
  def qty: if type == "number" then . else
    (capture("^(?<n>[0-9.]+)(?<u>[A-Za-z]*)$") // error("quantity \(.)")) as $q
    | ($q.n | tonumber) * ({"": 1, "m": 0.001, "k": 1e3, "M": 1e6, "G": 1e9, "T": 1e12,
                           "Ki": 1024, "Mi": 1048576, "Gi": 1073741824, "Ti": 1099511627776}[$q.u] // error("unit \($q.u)")) end;'
check_quota() {  # <render file>: the PVCs not yet created, and one of each pod plus the loader, fit every quota
  local r=$1 out
  oc get resourcequota -n "$NS" -o json > "$WORK/quota.json" && oc get limitrange -n "$NS" -o json > "$WORK/lr.json" \
    && oc get persistentvolumeclaims -n "$NS" -l "$LABEL" -o json > "$WORK/pvcs.json" || { echo "FAIL  could not read the quotas"; return 1; }
  out=$(jq -r --slurpfile Q "$WORK/quota.json" --slurpfile LR "$WORK/lr.json" --slurpfile E "$WORK/pvcs.json" "$QTYJQ"'
    ([$LR[0].items[].spec.limits[] | select(.type == "Container") | .defaultRequest // {}] | add // {}) as $def
    | [$E[0].items[].metadata.name] as $have
    | [.objects[] | select(.kind == "PersistentVolumeClaim" and (.metadata.name as $n | $have | index($n) | not))] as $pvcs
    | def req($c; $k): (($c.resources.requests // {})[$k] // $def[$k] // "0") | qty;
      ([.objects[] | select(.kind == "Deployment") | .spec.template.spec.containers[]]) as $long
    | {storage: ([$pvcs[].spec.resources.requests.storage | qty] | add // 0),
       class: ([$pvcs[] | {c: .spec.storageClassName, s: (.spec.resources.requests.storage | qty)}]),
       cpu: ([$long[] | req(.; "cpu")] | add // 0), memory: ([$long[] | req(.; "memory")] | add // 0),
       lcpu: req(.loader.spec.containers[0]; "cpu"), lmemory: req(.loader.spec.containers[0]; "memory")} as $need
    | [$Q[0].items[] | .metadata.name as $q | (.spec.scopes // []) as $sc | .status.hard as $h | .status.used as $u
       | ($h | keys[]) as $k | (($h[$k] | qty) - (($u[$k] // "0") | qty)) as $free
       | (if $k == "requests.storage" then $need.storage
          elif ($k | endswith(".storageclass.storage.k8s.io/requests.storage")) then
            ($k | rtrimstr(".storageclass.storage.k8s.io/requests.storage")) as $cl | ([$need.class[] | select(.c == $cl) | .s] | add // 0)
          elif $k == "requests.cpu" then (if ($sc | index("Terminating")) then $need.lcpu else $need.cpu end)
          elif $k == "requests.memory" then (if ($sc | index("Terminating")) then $need.lmemory else $need.memory end)
          else 0 end) as $want
       | select($want > 0) | {q: $q, k: $k, want: $want, free: $free}]
    | map(if .want <= .free then "ok    quota \(.q) \(.k): needs \(.want), \(.free) free" else "FAIL  quota \(.q) \(.k): needs \(.want), only \(.free) free" end)[]' "$r") \
    || { echo "FAIL  the quota check itself failed"; return 1; }
  printf '%s\n' "$out"; ! grep -q '^FAIL' <<< "$out"
}
# What of the fixture exists. Objects: by the label and by the name prefix; Secrets by name only, never read.
fixture_objects() {  # kind/name lines, by label
  oc get "$KINDS" -n "$NS" -l "$LABEL" -o name
}
prefixed_objects() {  # kind/name lines whose name starts with fx-<t>-, labelled or not
  oc get "$KINDS" -n "$NS" -o name | awk -F/ -v p="$P" 'index($2, p) == 1'
}
db_tag() {  # <database>: "absent" or its COMMENT
  local c
  c=$(admin_sql -N -B -e "SELECT CONCAT('present ', SCHEMA_COMMENT) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '$1'") || return 1
  if [ -z "$c" ]; then echo absent; else echo "${c#present }"; fi
}
user_exists() { [ "$(admin_sql -N -B -e "SELECT COUNT(*) FROM mysql.user WHERE User = '$1'")" != 0 ]; }
open_returns() {  # returns into this fixture that are neither closed nor committed
  local root=${RG_ROOT:-$HOME/Moodle/private-backups/returns} r
  for r in "$root"/*/record.env; do
    [ -f "$r" ] || continue
    [ "$(sed -n 's/^TARGET_NAME=//p' "$r")" = "fixture-$T" ] || [ "$(sed -n 's/^DB=//p' "$r")" = "$LT_RETURN_DB" ] || continue
    awk '$2 == "closed" || $2 == "committed" {f = 1} END {exit !f}' "$(dirname "$r")/events.log" 2>/dev/null \
      || basename "$(dirname "$r")"
  done
}
state() {  # what of the fixture exists (read-only)
  local objs pre stray
  objs=$(fixture_objects) || die "could not list the fixture's objects"
  pre=$(prefixed_objects) || die "could not list objects by name"
  stray=$(comm -13 <(sort <<< "$objs") <(sort <<< "$pre"))
  [ -z "$stray" ] || die "objects named $P* without the fixture label: $(tr '\n' ' ' <<< "$stray")(not built by this script: find out whose)"
  stray=$(awk -F/ -v p="$P" 'NF && index($2, p) != 1' <<< "$objs")
  [ -z "$stray" ] || die "objects labelled $LABEL but not named $P*: $(tr '\n' ' ' <<< "$stray")(delete would remove them: find out whose)"
  echo "state objects: $(grep -c . <<< "$objs" || true) labelled; database $LT_DB: $(db_tag "$LT_DB"); return database $LT_RETURN_DB: $(db_tag "$LT_RETURN_DB")"
  echo "state accounts: $LT_APP_USER $(user_exists "$LT_APP_USER" && echo exists || echo absent), $LT_IMPORT_USER $(user_exists "$LT_IMPORT_USER" && echo exists || echo absent); open returns: $(open_returns | tr '\n' ' ')"
}

# --- build phases (CHANGE THE CLUSTER) --------------------------------------------------------------------------------
render_hash() { jq -S -c 'del(.metadata.annotations["replatform.psa-moodle/fixture-render"])' | shasum -a 256 | cut -d' ' -f1; }
create_object() {  # <object JSON>: created with its render hash; an existing one must carry the same hash
  local obj=$1 kind name h live
  kind=$(jq -r .kind <<< "$obj"); name=$(jq -r .metadata.name <<< "$obj"); h=$(render_hash <<< "$obj")
  if live=$(oc get "$kind" "$name" -n "$NS" -o json 2>/dev/null); then
    [ "$(jq -r '.metadata.annotations["replatform.psa-moodle/fixture-render"] // ""' <<< "$live")" = "$h" ] \
      || die "$kind/$name exists and isn't this render's: delete the fixture first"
    echo "   $kind/$name exists, as rendered"
  else
    jq --arg h "$h" '.metadata.annotations["replatform.psa-moodle/fixture-render"] = $h' <<< "$obj" | oc create -f - >/dev/null \
      || die "could not create $kind/$name"
    echo "   $kind/$name created"
  fi
}
phase_images() {  # <render file>
  local r=$1 reg auth c d got tls=() net=()
  log "1. images: ImageStreams, then the package's copies by digest"
  while IFS= read -r o; do create_object "$o"; done < <(jq -c '.objects[] | select(.kind == "ImageStream")' "$r")
  reg=${FX_PUSH_REGISTRY:-$(oc registry info --public)} || die "no public registry route"
  auth="$WORK/auth"; mkdir -p "$auth"
  if [ -n "${FX_PUSH_REGISTRY:-}" ] && [ "${FX_PUSH_AUTH:-}" = none ]; then echo '{"auths": {}}' > "$auth/auth.json"
  else oc whoami -t | podman login --authfile "$auth/auth.json" -u unused --password-stdin "$reg" >/dev/null || die "registry login failed"; fi
  [ "${FX_PUSH_TLS_VERIFY:-true}" = true ] || tls=(--dest-tls-verify=false)
  [ -z "${FX_PODMAN_NETWORK:-}" ] || net=(--network "$FX_PODMAN_NETWORK")
  for c in php web cron; do
    d=$(jq -r --arg i "$P$c" '.objects[] | select(.kind == "Deployment") | .spec.template.spec.containers[].image
         | select(test("/" + $i + "@")) | sub("^.*@"; "")' "$r")
    podman run --rm ${net[@]+"${net[@]}"} -v "$auth:/auth:ro" -v "$PKG/images/$c:/src:ro" "$SKOPEO_IMAGE" copy --quiet \
      --preserve-digests --dest-authfile /auth/auth.json ${tls[@]+"${tls[@]}"} dir:/src "docker://$reg/$NS/$P$c:package" </dev/null \
      || die "push of $c failed"
    got=$(podman run --rm ${net[@]+"${net[@]}"} -v "$auth:/auth:ro" "$SKOPEO_IMAGE" inspect --raw --authfile /auth/auth.json \
          ${tls[@]+"${tls[@]/--dest-/--}"} "docker://$reg/$NS/$P$c@$d" </dev/null | shasum -a 256 | cut -d' ' -f1)
    [ "sha256:$got" = "$d" ] || die "$c: the registry's manifest at $d hashes to sha256:$got"
    echo "   $P$c: $d, read back from the registry"
  done
}
phase_objects() {  # <render file>
  log "2. objects: PVCs, ConfigMaps, Services, the egress policy, Deployments at 0"
  while IFS= read -r o; do create_object "$o"; done < <(jq -c '.objects[] | select(.kind != "ImageStream")' "$1")
}
# Definers are dropped (outside row data): a trigger, routine, view or event then belongs to the loading account,
# which can't create one for root (Set A drill 5: DEFINER=root is refused). Test's dump has none; prod's has a trigger.
# shellcheck disable=SC2016  # sed, in the pod
DEFINERS='/^INSERT INTO /!{s#/\*!50[0-9]{3} DEFINER=`[^`]*`@`[^`]*`( SQL SECURITY [A-Z]+)? *\*/ ?##g;s#^CREATE DEFINER=`[^`]*`@`[^`]*` #CREATE #}'
# The trigger blocks and the ALTER DATABASE lines around them never reach the loading account (check_dump allowed them
# only there): the administrator creates the triggers afterwards, from check_dump's copy of the blocks.
# shellcheck disable=SC2016  # sed, in the pod
NO_TRIGGERS='/^DELIMITER ;;$/,/^DELIMITER ;$/d;/^ALTER DATABASE `[^`]+` CHARACTER SET [A-Za-z0-9_]+ COLLATE [A-Za-z0-9_]+ ;$/d'
phase_db() {
  local tag pw got n
  log "3. database: $LT_DB on $TARGET, as its own account"
  tag=$(db_tag "$LT_DB") || die "could not read the database server"
  case "$tag" in
    absent)
      ! user_exists "$LT_APP_USER" || die "the account $LT_APP_USER exists without $LT_DB: delete the fixture first"
      ! oc get secret "$SECRET" -n "$NS" -o name >/dev/null 2>&1 || die "secret/$SECRET exists without $LT_DB: delete the fixture first"
      admin_sql -e "CREATE DATABASE \`$LT_DB\` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci
        COMMENT '$TAG dump=${DUMP_SUM:0:16} state=loading'" || die "could not create $LT_DB"
      pw=$(openssl rand -hex 24)
      admin_sql <<SQL || die "could not create $LT_APP_USER: delete the fixture, then build again"
CREATE USER '$LT_APP_USER'@'%' IDENTIFIED BY '$pw';
GRANT ALL PRIVILEGES ON \`$LT_DB\`.* TO '$LT_APP_USER'@'%';
SQL
      printf '%s' "$pw" > "$WORK/pw"
      jq -n --arg n "$SECRET" --arg ns "$NS" --arg lk "$LT_FIXTURE_LABEL" --arg t "$T" --arg u "$LT_APP_USER" \
        --arg db "$LT_DB" --rawfile pw "$WORK/pw" '{apiVersion: "v1", kind: "Secret", type: "Opaque",
          metadata: {name: $n, namespace: $ns, labels: {($lk): $t}},
          data: {"database-user": ($u | @base64), "database-name": ($db | @base64), "database-password": ($pw | @base64)}}' \
        | oc create -f - >/dev/null || die "could not create secret/$SECRET"
      echo "   created $LT_DB (tagged loading), $LT_APP_USER (privileges on $LT_DB.* only) and secret/$SECRET"
      # The dump goes into the pod as a file and is checked there before anything reads it: a short stream would
      # otherwise load short and still exit 0.
      CLEANUP+=("target_rm /tmp/fx-dump.sql.gz" "target_rm /tmp/fx-load.cnf")
      _exec sh -c 'umask 077; cat > /tmp/fx-dump.sql.gz' < "$DUMP" || die "could not copy the dump in"
      got=$(_exec sha256sum /tmp/fx-dump.sql.gz | cut -d' ' -f1)
      [ "$got" = "$DUMP_SUM" ] || die "the dump arrived as $got, not $DUMP_SUM: nothing loaded; delete the fixture, then build again"
      printf '[client]\nuser=%s\npassword=%s\n' "$LT_APP_USER" "$pw" | put_file /tmp/fx-load.cnf
      rm -f "$WORK/pw"; pw=""
      local start=$SECONDS
      _exec bash -o pipefail -c 'gzip -dc /tmp/fx-dump.sql.gz | sed -E -e "$2" -e "$3" | mariadb --defaults-extra-file=/tmp/fx-load.cnf --database="$1"' \
        bash "$LT_DB" "$DEFINERS" "$NO_TRIGGERS" || die "LOAD FAILED after $((SECONDS - start)) s: delete the fixture, then build again"
      target_rm /tmp/fx-dump.sql.gz; target_rm /tmp/fx-load.cnf
      echo "   loaded in $((SECONDS - start)) s"
      if [ "$DUMP_TRIGGERS" -gt 0 ]; then
        # As the administrator (dev's binary log refuses the account, error 1419), defined for the fixture's account, so
        # each runs with its privileges only. check_dump refused any trigger naming another database.
        sed -E "s#/\\*!50017 DEFINER=\`[^\`]*\`@\`[^\`]*\`\\*/#/*!50017 DEFINER=\`$LT_APP_USER\`@\`%\`*/#" "$DUMP_TRIGGER_SQL" \
          | admin_sql --database="$LT_DB" || die "TRIGGERS FAILED: delete the fixture, then build again"
        echo "   $DUMP_TRIGGERS trigger(s) created by the administrator, defined for $LT_APP_USER"
      fi ;;
    "$TAG dump=${DUMP_SUM:0:16} state=loaded")
      oc get secret "$SECRET" -n "$NS" -o name >/dev/null || die "$LT_DB is loaded but secret/$SECRET is missing: delete the fixture first"
      echo "   $LT_DB is already loaded from this dump" ;;
    *) die "$LT_DB exists as '$tag', not loaded from this dump: delete the fixture first" ;;
  esac
  got=$(admin_sql -N -B -e "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$LT_DB' AND TABLE_TYPE = 'BASE TABLE'" | LC_ALL=C sort)
  [ "$got" = "$(cat "$DUMP_TABLES")" ] || die "$LT_DB's tables differ from the dump's ($(grep -c . <<< "$got") of $(grep -c . "$DUMP_TABLES"))"
  n=$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = '$LT_DB'")
  [ "$n" = "$DUMP_TRIGGERS" ] || die "$LT_DB has $n trigger(s); the dump has $DUMP_TRIGGERS"
  got=$(each_node_sql "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$LT_DB' AND TABLE_TYPE = 'BASE TABLE'") \
    || die "could not count $LT_DB's tables on every node"
  awk -F'\t' -v n="$(grep -c . "$DUMP_TABLES")" '$2 != n {bad = 1} END {exit bad}' <<< "$got" \
    || die "a node doesn't have all of $LT_DB's tables: $(tr '\n' ' ' <<< "$got")"
  admin_sql -e "ALTER DATABASE \`$LT_DB\` COMMENT '$TAG dump=${DUMP_SUM:0:16} state=loaded'" || die "could not tag $LT_DB loaded"
  echo "   $LT_DB: the dump's $(grep -c . "$DUMP_TABLES") tables and $n trigger(s), on $(grep -c . <<< "$got") node(s); tagged loaded"
}
lx() { oc exec -i -n "$NS" "$LOADER" -c loader -- "$@"; }
# shellcheck disable=SC2016  # in the pod
TREE='cd "$1" && find . -path ./.snapshot -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum'
# Extraction runs as the namespace's own (non-root) user, which doesn't own the volumes' roots. The code tar starts with
# `./` (mode 777), and GNU tar changes an existing directory's mode even with --no-overwrite-dir, so on 2026-12-01 test's
# code failed with "Cannot change mode". The code is therefore extracted without that first component (CODE_XTAR; every
# member is under ./, checked with the package). The copy's parts name only paths below the root.
XTAR=(tar --no-overwrite-dir)
CODE_XTAR=("${XTAR[@]}" --strip-components=1)
phase_files() {  # <render file>
  local r=$1 want got p
  log "4. files: the package's code into $LT_CODE_PVC, the copy into $LT_DATA_PVC, through $LOADER"
  if ! oc get pod "$LOADER" -n "$NS" -o name >/dev/null 2>&1; then create_object "$(jq -c .loader "$r")"; fi
  CLEANUP+=("oc delete pod $LOADER -n $NS --wait=false")
  oc wait --for=condition=Ready "pod/$LOADER" -n "$NS" --timeout=600s >/dev/null || die "$LOADER didn't start"
  # Code: the volume must end up equal to the package's list, file for file. A volume that doesn't (empty, or an
  # interrupted earlier load: this is the fixture's own volume) is extracted again; anything left over then fails it.
  want=$(shasum -a 256 < "$PKG/code/code.sha256" | cut -d' ' -f1)
  if [ "$(lx sh -c "$TREE" sh /fx/code | shasum -a 256 | cut -d' ' -f1)" = "$want" ]; then
    echo "   $LT_CODE_PVC already holds the package's code"
  else
    lx "${CODE_XTAR[@]}" -xzf - -C /fx/code < "$PKG/code/code.tar.gz" || die "extracting the code failed"
    got=$(lx sh -c "$TREE" sh /fx/code | shasum -a 256 | cut -d' ' -f1)
    [ "$got" = "$want" ] || die "$LT_CODE_PVC doesn't equal the package's code list, even extracted again: it holds other files; delete the fixture first"
  fi
  echo "   $LT_CODE_PVC: the package's $(grep -c . "$PKG/code/code.sha256") files, each with its SHA-256"
  # Files: every part, then the volume equals the copy's manifest (exactly, when it started empty).
  lx sh -c 'umask 077; cat > /tmp/fx-manifest' < "$FILES/manifest.sha256" || die "could not copy the manifest in"
  [ "$(lx sha256sum /tmp/fx-manifest | cut -d' ' -f1)" = "$(shasum -a 256 < "$FILES/manifest.sha256" | cut -d' ' -f1)" ] \
    || die "the manifest arrived changed"
  # Files: every manifest entry present with its SHA-256 means a finished load (Moodle adds its own files once the
  # fixture runs). Otherwise every part is extracted again and the volume must then equal the manifest exactly.
  if lx sh -c 'cd /fx/data && sha256sum -c --status /tmp/fx-manifest' 2>/dev/null; then
    echo "   $LT_DATA_PVC already holds the copy"
  else
    for p in "$FILES"/part-*.tar; do
      lx "${XTAR[@]}" -xf - -C /fx/data < "$p" || die "extracting $(basename "$p") failed"
    done
    # shellcheck disable=SC2016
    got=$(lx sh -c 'cd /fx/data && find . -path ./.snapshot -prune -o -type f -print0 | xargs -0 -r sha256sum' \
          | sed -E 's#^([0-9a-f]{64})  (\./)?#\1  #' | LC_ALL=C sort | shasum -a 256 | cut -d' ' -f1)
    [ "$got" = "$(shasum -a 256 < "$FILES/manifest.sha256" | cut -d' ' -f1)" ] \
      || die "$LT_DATA_PVC doesn't equal the copy's manifest after extraction: it holds other files; delete the fixture first"
  fi
  lx sh -c 'cd /fx/data && sha256sum -c --status /tmp/fx-manifest' || die "$LT_DATA_PVC fails the copy's manifest"
  echo "   $LT_DATA_PVC: the copy's $(grep -c . "$FILES/manifest.sha256") files, each with its SHA-256"
  oc delete pod "$LOADER" -n "$NS" --wait=true >/dev/null || die "could not delete $LOADER"
  echo "   $LOADER deleted"
}
phase_start() {
  local d
  log "5. start: $LT_PHP, $LT_WEB and $LT_CRON at 1, then proven on $LT_DB"
  for d in $LT_PHP $LT_WEB $LT_CRON; do
    [ "$(oc get deploy "$d" -n "$NS" -o jsonpath='{.spec.replicas}')" = 1 ] || oc scale -n "$NS" "deploy/$d" --replicas=1 >/dev/null
  done
  for d in $LT_PHP $LT_WEB $LT_CRON; do oc rollout status -n "$NS" "deploy/$d" --timeout=600s >/dev/null || die "$d didn't roll out"; done
  export LEGACY_TARGET="fixture-$T"
  # shellcheck source=which-db.sh
  . "$HERE/which-db.sh"
  prove_php "$LT_DB" || die "a fixture php pod isn't on $LT_DB"
  prove_cron "$LT_DB" || die "the fixture's cron isn't on $LT_DB"
  for _ in $(seq 1 "${FX_CRON_WAIT_TRIES:-12}"); do
    oc logs -n "$NS" "deploy/$LT_CRON" --since=10m 2>/dev/null | grep -q 'Cron run completed correctly' && break
    sleep "${FX_CRON_WAIT_SECONDS:-20}"
  done
  "$HERE/restart-proof.sh" "$NS" "$PKG" || die "the restart proof's checks failed"
}

target_ok() {
  case "$TARGET" in
    local:*) ;;                     # the tests' stand-in database
    "galera:$NS/"*) ;;
    *) die "TARGET must be galera:$NS/<pod>: legacy dev's Galera" ;;
  esac
}

# --- commands --------------------------------------------------------------------------------------------------------
case "$CMD" in
  render) PKG=${3:?package}; render "$PKG" ;;
  code-list) PKG=${3:?package}; render "$PKG" > "$WORK/render.json"; code_list "$PKG" "$WORK/render.json" ;;
  check|build)
    PKG=${3:?package}; DUMP=${4:?dump}; FILES=${5:?files}
    APPLY=0; [ "$CMD" = build ] && [ "${6:-}" = --apply ] && APPLY=1
    INPUTS=1
    if [ "$DUMP" = - ] || [ "$FILES" = - ]; then
      [ "$CMD" = check ] && [ "$DUMP" = - ] && [ "$FILES" = - ] || die "only check runs without inputs, and then without both (- -)"
      [[ "${FX_DUMP_BYTES:-}" =~ ^[0-9]+$ ]] || die "without the dump, give its expected size: FX_DUMP_BYTES=<bytes>"
      INPUTS=0; DUMP_BYTES=$FX_DUMP_BYTES
    fi
    . "$HERE/rp-mariadb-target.sh"
    target_ok
    echo "== fixture-$T in $NS: the package, the dump and the files (local)"
    check_package "$PKG"
    if [ "$INPUTS" = 1 ]; then check_dump "$DUMP"; check_files "$FILES"
    else echo "SKIP  the dump and the files: not given (free space is checked for a dump of $((DUMP_BYTES / 1048576)) MiB)"; fi
    render "$PKG" > "$WORK/render.json" || die "the render failed: see above"
    echo "ok    render: $(jq '.objects | length' "$WORK/render.json") objects; PVCs $(jq -r '[.objects[] | select(.kind == "PersistentVolumeClaim") | "\(.metadata.name) \(.spec.resources.requests.storage)"] | join(", ")' "$WORK/render.json")"
    if [ "$INPUTS" = 1 ]; then
      limit=$(jq -r '.objects[] | select(.kind == "PersistentVolumeClaim" and .metadata.name == "'"$LT_DATA_PVC"'") | .spec.resources.requests.storage' "$WORK/render.json" \
              | jq -R "$QTYJQ"' qty')
      if [ "$((FILES_BYTES + 1073741824))" -le "${limit%.*}" ]; then echo "ok    the copy fits $LT_DATA_PVC with 1 GiB to spare"
      else die "the copy ($((FILES_BYTES / 1048576)) MiB) doesn't fit $LT_DATA_PVC with 1 GiB to spare: set FX_DATA_SIZE"; fi
    fi
    echo "== $NS (read-only)"
    rc=0; check_cluster "$WORK/render.json" || rc=1
    state
    [ -z "$(open_returns)" ] || { echo "FAIL  a return into fixture-$T is open"; rc=1; }
    if [ "$rc" != 0 ]; then echo "NOT READY: nothing was changed" >&2; exit 1; fi
    if [ "$INPUTS" = 0 ]; then echo "the cluster is ready; the dump and the files are still to be checked. check changed nothing"; exit 0; fi
    if [ "$APPLY" = 0 ]; then
      echo "ready; $CMD changed nothing. With build --apply: the phases in this script's header, in order"
      exit 0
    fi
    log "== building fixture-$T in $NS"
    phase_images "$WORK/render.json"; phase_objects "$WORK/render.json"; phase_db; phase_files "$WORK/render.json"; phase_start
    log "FIXTURE BUILT: fixture-$T runs its package's code and images on $LT_DB. Next (runbook §9): legacy-unchanged.sh;
the restart proof with --apply (LEGACY_TARGET=fixture-$T restart-proof.sh $NS <package> --apply) is a separate approval" ;;
  delete)
    APPLY=0; [ "${3:-}" = --apply ] && APPLY=1
    . "$HERE/rp-mariadb-target.sh"
    target_ok
    open=$(open_returns)
    [ -z "$open" ] || die "returns into fixture-$T are still open: $(tr '\n' ' ' <<< "$open")(finish or close them first)"
    state
    objs=$(fixture_objects)
    fxtag=$(db_tag "$LT_DB"); rtag=$(db_tag "$LT_RETURN_DB")
    case "$fxtag" in absent|"$TAG "*) ;; *) die "$LT_DB exists but isn't tagged as fixture-$T's ($fxtag): not dropping it" ;; esac
    case "$rtag" in absent|"psa-return "*) ;; *) die "$LT_RETURN_DB exists but isn't tagged as a return's ($rtag): not dropping it" ;; esac
    if [ "$APPLY" = 0 ]; then
      echo "dry run: would scale fixture-$T to 0, drop $LT_DB ($fxtag) and $LT_RETURN_DB ($rtag), drop $LT_APP_USER and $LT_IMPORT_USER, delete $(grep -c . <<< "$objs" || true) labelled object(s), then verify"
      exit 0
    fi
    log "== deleting fixture-$T (S16)"
    for d in $LT_PHP $LT_WEB $LT_CRON; do
      if oc get deploy "$d" -n "$NS" -o name >/dev/null 2>&1; then oc scale -n "$NS" "deploy/$d" --replicas=0 >/dev/null; fi
    done
    oc delete pod "$LOADER" -n "$NS" --ignore-not-found --wait=true >/dev/null
    for _ in $(seq 1 60); do
      [ -z "$(oc get pods -n "$NS" -l "$LABEL" -o name)" ] && break; sleep 5
    done
    [ -z "$(oc get pods -n "$NS" -l "$LABEL" -o name)" ] || die "fixture pods still running: nothing dropped"
    n=$(app_connections "$LT_APP_USER") || die "could not count $LT_APP_USER's connections"
    [ "$n" = 0 ] || die "$LT_APP_USER still has $n connection(s): nothing dropped"
    [ "$fxtag" = absent ] || admin_sql -e "DROP DATABASE \`$LT_DB\`"
    [ "$rtag" = absent ] || admin_sql -e "DROP DATABASE \`$LT_RETURN_DB\`"
    admin_sql -e "DROP USER IF EXISTS '$LT_APP_USER'@'%'; DROP USER IF EXISTS '$LT_IMPORT_USER'@'%'"
    if [ -n "$objs" ]; then oc delete "$KINDS" -n "$NS" -l "$LABEL" --wait=true >/dev/null || die "deleting the labelled objects failed"; fi
    # Verified: nothing labelled, nothing with the prefix, and on every node neither database nor account.
    l1=$(fixture_objects) && l2=$(prefixed_objects) || die "could not list what is left: NOT VERIFIED"
    [ -z "$l1$l2" ] || die "still present: $(printf '%s\n%s\n' "$l1" "$l2" | sort -u | tr '\n' ' ')"
    got=$(each_node_sql "SELECT CONCAT((SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME IN ('$LT_DB', '$LT_RETURN_DB')),
      '/', (SELECT COUNT(*) FROM mysql.user WHERE User IN ('$LT_APP_USER', '$LT_IMPORT_USER')))") || die "could not ask every node"
    awk -F'\t' '$2 != "0/0" {bad = 1} END {exit bad}' <<< "$got" || die "a node still has a fixture database or account: $(tr '\n' ' ' <<< "$got")"
    log "FIXTURE DELETED (S16): fixture-$T in $NS: $(grep -c . <<< "$objs" || true) object(s), $LT_DB and $LT_RETURN_DB, $LT_APP_USER and $LT_IMPORT_USER; none left on $(grep -c . <<< "$got") node(s). Record this line, dated, in the window log." ;;
esac
