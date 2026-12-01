#!/usr/bin/env bash
# A fake `oc` for the return-path tests (test-return-guard.sh). It never reaches a cluster: it serves and edits
# $FAKE_OC/objects.json (a List of Kubernetes objects) and logs every call to $FAKE_OC/calls.log.
#
# Pods follow their Deployment: a template change (patch, set env) rolls the env out to the matching pods, unless
# $FAKE_OC/stuck-rollout-<deployment> exists. Restarting the backup re-reads its ConfigMap into the file its pod mounts
# ($FAKE_OC/files/<pod><path with / as _>), unless $FAKE_OC/stale-backup-mount exists. Failures to inject:
#   fail-get-<Kind>  fail-patch-<Kind>  fail-exec  fail-rollout-<deployment>  noop-patch (accepted, changes nothing)
#   noop-maintenance (maintenance.php succeeds and changes nothing)
# Legacy's maintenance: $FAKE_OC/maintenance (the CLI file) and $FAKE_OC/maintenance_enabled (the setting), for the
# pods of Deployment `php`; any other php Deployment (a Pass C fixture's) has its own: maintenance-<deployment> and
# maintenance_enabled-<deployment>. Label selectors: key=value, key!=value, key and !key terms, comma-separated.
set -euo pipefail
D=${FAKE_OC:?}
O="$D/objects.json"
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
save() { jq "$@" "$O" > "$D/o.tmp" && mv "$D/o.tmp" "$O"; }
# The database a container's env selects: DB_NAME's value, or the Secret key it references.
DBNAME='def dbname($all): ((.env // []) | map(select(.name == "DB_NAME")) | first) as $e
  | if $e == null then "" elif $e.value then $e.value
    else ($e.valueFrom.secretKeyRef as $r | [$all.items[] | select(.kind == "Secret" and .metadata.name == $r.name) | .data[$r.key] | @base64d] | first // "") end;'
rollout() {  # <deployment>: its pods take the template's containers, unless the rollout is stuck
  [ -f "$D/stuck-rollout-$1" ] && return 0
  save --arg d "$1" '([.items[] | select(.kind == "Deployment" and .metadata.name == $d)] | first) as $dep
    | if $dep == null then . else
        (.items[] | select(.kind == "Pod" and ((.metadata.labels // {}) as $l | $dep.spec.selector.matchLabels | to_entries | all($l[.key] == .value))) | .spec.containers)
          |= $dep.spec.template.spec.containers end'
}
restart_backup() {  # the restarted backup pod re-reads its ConfigMap file (subPath mounts read only at start)
  [ -f "$D/stale-backup-mount" ] && return 0
  jq -r '.items[] | select(.kind == "ConfigMap" and .metadata.name == "moodle-db-backup-storage-config") | .data["backup-file"]' "$O" \
    > "$D/files/backup-1_conf_backup.conf"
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
      def term($l): if startswith("!") then $l[.[1:]] == null
        elif test("!=") then (split("!=") as [$a, $b] | $l[$a] != $b)
        elif test("=") then (split("=") as [$a, $b] | $l[$a] == $b)
        else $l[.] != null end;
      def lab($s): if $s == "" then true else (.metadata.labels // {}) as $l | ($s | split(",") | all(term($l))) end;
      def pha($f): if $f == "" then true else ($f | split("=")) as [$a, $b] | (if $a == "status.phase" then .status.phase == $b else true end) end;
      [.items[] | select(.kind as $k | $ks | index($k) != null) | select($name == "" or .metadata.name == $name)
       | select(lab($sel)) | select(pha($fsel))]' "$O")
    if [ -n "$name" ] && [ "$(jq length <<< "$items")" = 0 ]; then
      echo "Error from server (NotFound): $(jq -r '.[0] | ascii_downcase' <<< "$ks")s \"$name\" not found" >&2; exit 1
    fi
    case "$out" in
      json) if [ -n "$name" ]; then jq '.[0]' <<< "$items"; else jq '{apiVersion: "v1", kind: "List", items: .}' <<< "$items"; fi ;;
      name) jq -r '.[] | "\(.kind | ascii_downcase)/\(.metadata.name)"' <<< "$items" ;;
      "") jq -r '.[] | .metadata.name' <<< "$items" ;;
      'jsonpath={.spec.replicas}') jq -r '.[0].spec.replicas // empty' <<< "$items" ;;
      'jsonpath={.status.readyReplicas}') jq -r '.[0].status.readyReplicas // empty' <<< "$items" ;;
      'jsonpath={.spec.suspend}') jq -r '.[0].spec.suspend // empty' <<< "$items" ;;
      'jsonpath={.data.backup-file}') jq -r '.[0].data["backup-file"] // empty' <<< "$items" ;;
      'jsonpath={.items[0].metadata.name}') jq -r '.[0].metadata.name // empty' <<< "$items" ;;
      'jsonpath={.spec.template.spec.containers[*].env[?(@.name=="DB_NAME")].value}')
        jq -r '[.[0].spec.template.spec.containers[].env[]? | select(.name == "DB_NAME") | .value // empty] | join(" ")' <<< "$items" ;;
      'jsonpath={range .items[*]}{.metadata.name}{"\t"}{.spec.to.name}{" "}{range .spec.alternateBackends[*]}{.name}{" "}{end}{"\n"}{end}')
        jq -r '.[] | "\(.metadata.name)\t\(.spec.to.name) \([(.spec.alternateBackends // [])[] | .name + " "] | join(""))"' <<< "$items" ;;
      'jsonpath={.metadata.annotations.haproxy\.router\.openshift\.io/ip_whitelist}')
        jq -r '.[0].metadata.annotations["haproxy.router.openshift.io/ip_whitelist"] // empty' <<< "$items" ;;
      *) echo "fake oc: unsupported output '$out'" >&2; exit 2 ;;
    esac ;;
  exec)
    if [ -f "$D/fail-exec" ]; then echo "error: injected exec failure" >&2; exit 1; fi
    target=""
    while [ $# -gt 0 ] && [ "$1" != -- ]; do case "$1" in -n|-c) shift 2 ;; -i) shift ;; *) target=$1; shift ;; esac; done
    shift
    pod=$target; dep=""
    if [ "${target#deploy/}" != "$target" ]; then   # deploy/<name>: one of its pods
      dep=${target#deploy/}
      pod=$(jq -r --arg d "${target#deploy/}" '(.items[] | select(.kind == "Deployment" and .metadata.name == $d)) as $dep
        | [.items[] | select(.kind == "Pod" and .metadata.deletionTimestamp == null and ((.metadata.labels // {}) as $l
            | $dep.spec.selector.matchLabels | to_entries | all($l[.key] == .value))) | .metadata.name] | first // ""' "$O")
      [ -n "$pod" ] || { echo "error: no running pod for $target" >&2; exit 1; }
    else   # a pod: the Deployment whose selector matches it
      dep=$(jq -r --arg p "$pod" '([.items[] | select(.kind == "Pod" and .metadata.name == $p)] | first // {}) as $pd
        | [.items[] | select(.kind == "Deployment" and ((($pd.metadata.labels // {})) as $l
            | .spec.selector.matchLabels | to_entries | all($l[.key] == .value))) | .metadata.name] | first // ""' "$O")
    fi
    M="$D/maintenance"; ME="$D/maintenance_enabled"
    if [ -n "$dep" ] && [ "$dep" != php ]; then M="$D/maintenance-$dep"; ME="$D/maintenance_enabled-$dep"; fi
    case "$*" in
      php)  # which-db.php on stdin
        cat > /dev/null
        db=$(jq -r --arg p "$pod" "$DBNAME"' . as $all | .items[] | select(.kind == "Pod" and .metadata.name == $p) | .spec.containers[0] | dbname($all)' "$O")
        echo "dbname=$db dbhost=mariadb-galera connected=yes version=2024100711.04" ;;
      "php -r "*) echo "   php connects to ${!#} as the pod's own account, version 2024100711.04" ;;
      "test -f /var/www/moodledata/climaintenance.html") [ -f "$M" ] ;;
      *"climaintenance.html && echo true || echo false") if [ -f "$M" ]; then echo true; else echo false; fi ;;
      "php /var/www/html/admin/cli/cfg.php --name=maintenance_enabled") cat "$ME" 2>/dev/null || echo 0 ;;
      "php /var/www/html/admin/cli/maintenance.php "*) [ -f "$D/noop-maintenance" ] && exit 0
        case "${!#}" in --enable) touch "$M" ;; --enableold) echo 1 > "$ME" ;;
          --disable) rm -f "$M"; echo 0 > "$ME" ;; *) exit 2 ;; esac ;;
      "rm -f /var/www/moodledata/climaintenance.html") rm -f "$M" ;;
      "sh -c if [ -d "*) f="$D/files/$pod$(tr '/' '_' <<< "${!#}")"; [ -f "$f" ] && cat "$f" ;;
      *) echo "fake oc: unsupported exec in $pod: $*" >&2; exit 2 ;;
    esac ;;
  debug)  # the cron probe: a pod from deploy/<name>'s template, running which-db.php's code
    dep=""; while [ $# -gt 0 ] && [ "$1" != -- ]; do case "$1" in -n) shift 2 ;; deploy/*) dep=${1#deploy/}; shift ;; *) shift ;; esac; done
    db=$(jq -r --arg d "$dep" "$DBNAME"' . as $all | .items[] | select(.kind == "Deployment" and .metadata.name == $d) | .spec.template.spec.containers[0] | dbname($all)' "$O")
    echo "dbname=$db dbhost=mariadb-galera connected=yes version=2024100711.04" ;;
  patch)
    ref=""; type=""; pfile=""; pinline=""
    while [ $# -gt 0 ]; do
      case "$1" in -n) shift 2 ;; --type=*) type=${1#--type=}; shift ;; --patch-file=*) pfile=${1#--patch-file=}; shift ;; -p) pinline=$2; shift 2 ;; *) ref=$1; shift ;; esac
    done
    kind=$(kindof "${ref%%/*}"); name=${ref#*/}
    if [ -f "$D/fail-patch-$kind" ]; then echo "error: injected failure patching $ref" >&2; exit 1; fi
    if [ -f "$D/noop-patch" ]; then echo "$ref patched"; exit 0; fi
    patch=${pinline:-$(cat "$pfile")}
    if [ "$type" = json ]; then
      save --arg k "$kind" --arg n "$name" --argjson p "$patch" '(.items[] | select(.kind == $k and .metadata.name == $n)) |=
        reduce $p[] as $op (.; ($op.path | ltrimstr("/") | split("/") | map(if test("^[0-9]+$") then tonumber else . end)) as $path
          | if ($op.op == "replace" or $op.op == "add") then setpath($path; $op.value) else error("unsupported op") end)'
    else
      save --arg k "$kind" --arg n "$name" --argjson p "$patch" '(.items[] | select(.kind == $k and .metadata.name == $n)) |= (. * $p)'
    fi
    [ "$kind" = Deployment ] && rollout "$name"
    echo "$ref patched" ;;
  set)  # set env -n <ns> deploy/<name> K=V
    [ "${1:-}" = env ] || { echo "fake oc: unsupported set $*" >&2; exit 2; }; shift
    dep=""; kv=""; while [ $# -gt 0 ]; do case "$1" in -n) shift 2 ;; deploy/*) dep=${1#deploy/}; shift ;; *) kv=$1; shift ;; esac; done
    save --arg d "$dep" --arg k "${kv%%=*}" --arg v "${kv#*=}" '(.items[] | select(.kind == "Deployment" and .metadata.name == $d) | .spec.template.spec.containers[0].env)
      |= ((. // []) | map(select(.name != $k)) + [{name: $k, value: $v}])'
    rollout "$dep"
    echo "deployment.apps/$dep updated" ;;
  rollout)
    sub=$1; shift; dep=""
    while [ $# -gt 0 ]; do case "$1" in -n) shift 2 ;; deploy/*) dep=${1#deploy/}; shift ;; *) shift ;; esac; done
    case "$sub" in
      restart) [ "$dep" = moodle-db-backup-storage ] && restart_backup; echo "deployment.apps/$dep restarted" ;;
      status) if [ -f "$D/fail-rollout-$dep" ]; then echo "error: deployment \"$dep\" exceeded its progress deadline" >&2; exit 1; fi
              echo "deployment \"$dep\" successfully rolled out" ;;
      *) echo "fake oc: unsupported rollout $sub" >&2; exit 2 ;;
    esac ;;
  replace|create)
    file=""; while [ $# -gt 0 ]; do case "$1" in -n) shift 2 ;; -f) file=$2; shift 2 ;; *) shift ;; esac; done
    obj=$(if [ "$file" = - ]; then cat; else cat "$file"; fi)
    kind=$(jq -r .kind <<< "$obj")
    if [ -f "$D/fail-patch-$kind" ]; then echo "error: injected failure writing $kind" >&2; exit 1; fi
    if [ -f "$D/noop-patch" ]; then echo "$kind replaced"; exit 0; fi
    save --argjson o "$obj" 'del(.items[] | select(.kind == $o.kind and .metadata.name == $o.metadata.name)) | .items += [$o]'
    echo "$(jq -r '.kind | ascii_downcase' <<< "$obj")/$(jq -r .metadata.name <<< "$obj") ${verb}d" ;;
  annotate)
    [ -f "$D/allow-annotate" ] || { echo "fake oc: annotate not permitted in this case" >&2; exit 3; }
    name=$2; shift 2; kv=""
    while [ $# -gt 0 ]; do case "$1" in -n) shift 2 ;; --overwrite) shift ;; *) kv=$1; shift ;; esac; done
    if [ "${kv%-}" != "$kv" ] && [ "${kv#*=}" = "$kv" ]; then
      save --arg n "$name" --arg k "${kv%-}" '(.items[] | select(.kind == "Route" and .metadata.name == $n) | .metadata.annotations) |= del(.[$k])'
    else
      save --arg n "$name" --arg k "${kv%%=*}" --arg v "${kv#*=}" '(.items[] | select(.kind == "Route" and .metadata.name == $n) | .metadata.annotations[$k]) = $v'
    fi ;;
  *) echo "fake oc: '$verb' is not supported" >&2; exit 3 ;;
esac
