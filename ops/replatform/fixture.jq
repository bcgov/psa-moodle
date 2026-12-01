# The Pass C fixture's objects, rendered from a legacy recovery package (replatform runbook §9 "Isolated legacy
# fixture for Pass C"; J3, S8, V1504). A pure function of its inputs: fixture.sh renders, builds and deletes with it, and
# restart-proof.sh compares the running fixture with it, so what runs is exactly what was reviewed. Anything in the
# package this transform doesn't recognise is an error, never passed through.
#
# Inputs (from fixture.sh): $D $C $S $P, the package's deployments, configmaps, services and PVCs (each a List, as
# --slurpfile gives it: [List]); $t the
# target (test, prod); $ns the namespace; $n the target bundle's names (php web cron code_pvc data_pvc); $digests, each
# container's image digest as the package copied it (images/<container>/manifest.json); $data_size, the data PVC's size.
# Output: {objects: [...], loader: <Pod>, overlays: [{path, configmap, key}]}.
#
# The recorded differences from the package (runbook §9), and nothing else:
#   names and labels  every object is fx-<target>-<name> or the bundle's name, labelled replatform.psa-moodle/fixture=<t>;
#                     pods are labelled deployment=<their Deployment> and the fixture label, so no legacy selector
#                     (deployment=php, app=cron, ...) matches them
#   replicas          0 as created; fixture.sh starts one of each
#   images            the package's own copies, pushed into this namespace's registry by the same digests; no
#                     imagePullSecrets (the namespace's own registry needs none)
#   database          DB_USER, DB_PASSWORD and DB_NAME from fx-<t>-moodle-secrets: its own account and database
#   sessions          files in dataroot instead of Redis: an active `\core\session\redis` handler becomes
#                     `\core\session\file`, REDIS_HOST names nothing (.invalid) and REDIS_PASSWORD is dropped
#   web               nginx's upstream is the fixture's php Service; the php-backup server is dropped
#   cron              cron.sh without its daily moodledata tarball (S16: the fixture's data enters no backup), so
#                     file-backup-data is an emptyDir
#   moodle-shared     its own PVC, fx-<t>-shared (cachedir and tempdir must be shared by php and cron)
#   network           egress only to DNS, legacy dev's Galera on 3306 and the fixture's own pods (8080, 9000)
#   no Route          reviewers, if any, through a separate restricted Route (S15)

def die($m): error("fixture render: " + $m);
def fxlabel: {"replatform.psa-moodle/fixture": $t};
def pfx: "fx-" + $t + "-";
def meta($name): {name: $name, namespace: $ns, labels: fxlabel};
def podlabels($name): {"deployment": $name} + fxlabel;
def comps: [{c: "php", d: $n.php}, {c: "web", d: $n.web}, {c: "cron", d: $n.cron}];
def one($list; $what): if ($list | length) == 1 then $list[0] else die("the package has \($list | length) \($what)") end;
def pkg($L; $kind; $name): one([$L[0].items[] | select(.metadata.name == $name)]; "\($kind)s named \($name)");   # --slurpfile

# --- file transforms: each accepts only the text it knows -------------------------------------------------------------

# config.php: an active Redis session handler becomes Moodle's file handler (sessions in dataroot/sessions). A config
# with no active handler (cron's: commented out) already uses files and is unchanged.
def config_php:
  split("\n") as $l
  | [$l[] | select(test("^\\s*\\$CFG->session_handler_class\\s*="))] as $act
  | if ($act | length) == 0 then .
    elif ($act | length) == 1 and ($act[0] | test("^\\$CFG->session_handler_class = '\\\\core\\\\session\\\\redis';\\s*$")) then
      [$l[] | if test("^\\$CFG->session_handler_class = ")
              then "$CFG->session_handler_class = '\\core\\session\\file';  // Pass C fixture: no Redis (runbook §9)"
              else . end] | join("\n")
    else die("config.php sets session_handler_class in a way this transform doesn't know: \($act | join(" | "))") end;

# nginx default.conf: the upstream's php server becomes the fixture's php Service, php-backup is dropped, and nothing
# else may name a host: every upstream server, fastcgi_pass and proxy_pass is checked after the change.
def nginx_conf:
  split("\n") as $l
  | "^\\s*server\\s+php:9000(\\s|;)" as $main | "^\\s*server\\s+php-backup:9000(\\s|;)" as $backup
  | if ([$l[] | select(test($main))] | length) != 1 or ([$l[] | select(test($backup))] | length) > 1
    then die("the web config's upstream isn't one php:9000 server (and at most one php-backup:9000)") else . end
  | [$l[] | select(test($backup) | not) | if test($main) then sub("php:9000"; $n.php + ":9000") else . end] as $out
  | [$out[] | select(test("^\\s*#") | not)
      | (capture("^\\s*server\\s+(?<h>[^\\s;{]+)") | .h | select(. != ($n.php + ":9000"))),   # not `server {`
        (capture("fastcgi_pass\\s+(?<h>[^\\s;]+)") | .h | select(. != "backend")),
        (capture("proxy_pass\\s+(?<h>[^\\s;]+)") | .h)] as $other
  | if ($other | length) > 0 then die("the web config names other backends: \($other | unique | join(" "))")
    else $out | join("\n") end;

# cron.sh: the package's loop must be exactly legacy's known one (cron.php every 60 s plus the daily moodledata tarball);
# the fixture's is the same loop without the tarball.
def cron_sh:
  [split("\n")[] | sub("^\\s+"; "") | sub("\\s+$"; "") | select(. != "" and (startswith("#") | not))] as $got
  | ["backup_dir=\"/tmp/file-backups/moodledata\"", "src_dir=\"/var/www/moodledata\"", "mkdir -p \"$backup_dir\"",
     "while true; do", "/usr/local/bin/php /var/www/html/admin/cli/cron.php >&1",
     "today=$(date +\"%Y-%m-%d\")", "backup_file=\"${backup_dir}/${today}-moodledata.tar.gz\"",
     "if [ ! -f \"$backup_file\" ]; then", "echo \"Creating backup: $backup_file\"",
     "tar -czf \"$backup_file\" -C \"$src_dir\" .", "echo \"Pruning old backups...\"",
     "ls -1t \"$backup_dir\"/*-moodledata.tar.gz | tail -n +2 | xargs -r rm --", "fi", "sleep 60", "done"] as $known
  | if $got != $known then die("cron.sh is not the loop this transform knows; review it before building a fixture")
    else "#!/bin/bash\n# Pass C fixture (replatform runbook §9): the package's cron loop without its daily moodledata tarball (S16).\nwhile true; do\n  /usr/local/bin/php /var/www/html/admin/cli/cron.php >&1\n  sleep 60\ndone\n" end;

# Which file transform applies to a ConfigMap key: by where the package's own templates mount it.
def mounts: [comps[] | pkg($D; "Deployment"; .c).spec.template.spec as $s
  | $s.containers[] | .volumeMounts[]? | select(.subPath) as $m
  | ($s.volumes[] | select(.name == $m.name) | .configMap.name // empty) as $cm
  | {configmap: $cm, key: $m.subPath, path: $m.mountPath}];
def transform_for($cm; $key):
  [mounts[] | select(.configmap == $cm and .key == $key) | .path] | unique as $paths
  | if $paths == [] then "none"
    elif $paths == ["/var/www/html/config.php"] then "config"
    elif $paths == ["/etc/nginx/conf.d/default.conf"] then "nginx"
    elif $paths == ["/usr/local/bin/cron.sh"] then "cron"
    elif any($paths[]; IN("/var/www/html/config.php", "/etc/nginx/conf.d/default.conf", "/usr/local/bin/cron.sh"))
    then die("ConfigMap \($cm) key \($key) is mounted at \($paths | join(", ")): ambiguous")
    else "none" end;

# --- objects ---------------------------------------------------------------------------------------------------------

# The only Secret the fixture provides: fx-<t>-moodle-secrets, with legacy's own three database keys (fixture.sh writes
# them for the fixture's account and database; legacy's root-password key has no counterpart).
def secret_keys: {"DB_USER": "database-user", "DB_PASSWORD": "database-password", "DB_NAME": "database-name"};
def env_tx:
  map(if (.valueFrom // null) != null then
        if (.valueFrom | keys) == ["secretKeyRef"] and .valueFrom.secretKeyRef.name == "moodle-secrets"
           and secret_keys[.name] == .valueFrom.secretKeyRef.key
        then .valueFrom.secretKeyRef.name = (pfx + "moodle-secrets")
        else die("env \(.name) comes from \(.valueFrom | tojson), which the fixture doesn't provide") end
      elif .name == "REDIS_PASSWORD" then empty
      elif .name == "REDIS_HOST" then .value = "no-redis.invalid"
      else . end);

def vol_tx:
  if .persistentVolumeClaim then
    .persistentVolumeClaim.claimName as $c
    | if $c == "moodle-app-data" then .persistentVolumeClaim.claimName = $n.code_pvc
      elif $c == "moodle-data" then .persistentVolumeClaim.claimName = $n.data_pvc
      elif $c == "moodle-shared" then .persistentVolumeClaim.claimName = (pfx + "shared")
      elif $c == "file-backup-data" then {name: .name, emptyDir: {}}
      else die("volume \(.name) claims \($c), which the fixture doesn't provide") end
  elif .configMap then .configMap.name = (pfx + .configMap.name)
  elif .emptyDir then .
  else die("volume \(.name) is of a kind the fixture doesn't provide (\(keys - ["name"] | join(",")))") end;

def image_tx:
  ((.image | capture("@(?<d>sha256:[0-9a-f]{64})$") | .d) // die("container \(.name)'s image isn't pinned by digest")) as $d
  | if ($digests[.name] // "") != $d then die("the package holds no copy of container \(.name)'s image at \($d)") else . end
  | .image = "image-registry.openshift-image-registry.svc:5000/\($ns)/\(pfx + .name)@\($d)";

def container_tx:
  if ((.envFrom // []) | length) > 0 then die("container \(.name) has envFrom, which the fixture doesn't provide") else . end
  | (if .env then .env |= env_tx else . end) | (if .env == [] then del(.env) else . end)
  | image_tx;

def deployment($c; $d):
  pkg($D; "Deployment"; $c) as $p
  | if ($p.spec.template.spec.containers | length) != 1 then die("\($c) has \($p.spec.template.spec.containers | length) containers") else . end
  | if (($p.spec.template.spec.initContainers // []) | length) > 0 then die("\($c) has init containers") else . end
  | if ($p.spec.template.spec.containers[0].name) != $c then die("\($c)'s container is named \($p.spec.template.spec.containers[0].name)") else . end
  | {apiVersion: "apps/v1", kind: "Deployment", metadata: meta($d),
     spec: (($p.spec | with_entries(select(.key | IN("progressDeadlineSeconds", "revisionHistoryLimit", "strategy"))))
       + {replicas: 0, selector: {matchLabels: podlabels($d)},
          template: ($p.spec.template
            | .metadata.labels = podlabels($d)
            | .spec |= (del(.imagePullSecrets) | .volumes |= map(vol_tx) | .containers |= map(container_tx)))})};

# Every ConfigMap the three templates name and the package holds. A named one the package doesn't hold must be on a
# volume no container mounts (kubelet ignores those): test's php names `php-config`, which test doesn't have. Its
# reference stays, renamed and as inert as in test.
def configmaps:
  [comps[] | pkg($D; "Deployment"; .c).spec.template.spec as $s | $s.volumes[]? | select(.configMap) | .name as $v
   | {cm: .configMap.name, mounted: any($s.containers[].volumeMounts[]?; .name == $v)}] as $refs
  | [$C[0].items[].metadata.name] as $have
  | [$refs[] | select(.mounted and (.cm as $c | $have | index($c) | not)) | .cm] as $missing
  | if ($missing | length) > 0 then die("mounted ConfigMaps the package doesn't hold: \($missing | unique | join(" "))") else . end
  | [$refs[].cm | select(. as $c | $have | index($c))] | unique;
def configmap($name):
  pkg($C; "ConfigMap"; $name) as $cm
  | if (($cm.binaryData // {}) | length) > 0 then die("ConfigMap \($name) has binary data") else . end
  | {apiVersion: "v1", kind: "ConfigMap", metadata: meta(pfx + $name),
     data: (($cm.data // {}) | with_entries(.key as $k | .value |= (
       transform_for($name; $k) as $how
       | if $how == "config" then config_php elif $how == "nginx" then nginx_conf
         elif $how == "cron" then cron_sh else . end)))};

def service($from; $to):
  pkg($S; "Service"; $from) as $s
  | {apiVersion: "v1", kind: "Service", metadata: meta($to),
     spec: {type: "ClusterIP", selector: podlabels($to),
            ports: [$s.spec.ports[] | {name, port, protocol, targetPort} | with_entries(select(.value != null))]}};

def pvc($from; $to; $size):
  pkg($P; "PersistentVolumeClaim"; $from) as $p
  | {apiVersion: "v1", kind: "PersistentVolumeClaim", metadata: meta($to),
     spec: {accessModes: $p.spec.accessModes, storageClassName: $p.spec.storageClassName,
            resources: {requests: {storage: ($size // $p.spec.resources.requests.storage)}}}};

def imagestream($c): {apiVersion: "image.openshift.io/v1", kind: "ImageStream", metadata: meta(pfx + $c),
                      spec: {lookupPolicy: {local: false}}};

def egress:
  (pkg($S; "Service"; "mariadb-galera").spec.selector // die("the package's mariadb-galera Service has no selector")) as $galera
  | {apiVersion: "networking.k8s.io/v1", kind: "NetworkPolicy", metadata: meta(pfx + "egress"),
     spec: {podSelector: {matchLabels: fxlabel}, policyTypes: ["Egress"],
            egress: [
              # DNS: 5353 is the cluster DNS pods' port after the Service's DNAT (OVN), 53 everything else (as the chart)
              {ports: [{protocol: "UDP", port: 53}, {protocol: "TCP", port: 53},
                       {protocol: "UDP", port: 5353}, {protocol: "TCP", port: 5353}]},
              {to: [{podSelector: {matchLabels: $galera}}], ports: [{protocol: "TCP", port: 3306}]},
              {to: [{podSelector: {matchLabels: fxlabel}}], ports: [{protocol: "TCP", port: 8080}, {protocol: "TCP", port: 9000}]}]}};

# The loader: the fixture's own php image, no network beyond the egress policy, both volumes, a deadline so it can't
# linger (it counts against the time-bound quota). fixture.sh creates it for the data phase and deletes it after.
def loader:
  (deployment("php"; $n.php).spec.template.spec.containers[0].image) as $img
  | {apiVersion: "v1", kind: "Pod", metadata: (meta(pfx + "loader") | .labels += {"deployment": (pfx + "loader")}),
     spec: {restartPolicy: "Never", activeDeadlineSeconds: 14400,
            containers: [{name: "loader", image: $img, command: ["sleep", "14400"],
              resources: {requests: {cpu: "50m", memory: "256Mi"}, limits: {memory: "1Gi"}},
              volumeMounts: [{name: "code", mountPath: "/fx/code"}, {name: "data", mountPath: "/fx/data"}]}],
            volumes: [{name: "code", persistentVolumeClaim: {claimName: $n.code_pvc}},
                      {name: "data", persistentVolumeClaim: {claimName: $n.data_pvc}}]}};

# Files the fixture's php container mounts over its code (config.php, redis-stats.php): restart-proof.sh expects these
# from the rendered ConfigMaps instead of the package's code list.
def overlays:
  [deployment("php"; $n.php).spec.template.spec as $s | $s.containers[0].volumeMounts[]
   | select(.subPath and (.mountPath | startswith("/var/www/html/"))) as $m
   | ($s.volumes[] | select(.name == $m.name) | .configMap.name // empty) as $cm
   | {path: ("./" + ($m.mountPath | ltrimstr("/var/www/html/"))), configmap: $cm, key: $m.subPath}];

{objects: (
   [comps[].c | imagestream(.)]
   + [pvc("moodle-app-data"; $n.code_pvc; null), pvc("moodle-data"; $n.data_pvc; $data_size),
      pvc("moodle-shared"; pfx + "shared"; null)]
   + [configmaps[] | configmap(.)]
   + [service("php"; $n.php), service("web"; $n.web)]
   + [egress]
   + [comps[] | deployment(.c; .d)]),
 loader: loader,
 overlays: overlays}
