#!/usr/bin/env bash
# Local tests for fixture.sh (Pass C's isolated legacy fixture, runbook §9) and restart-proof.sh's fixture mode. Nothing
# here can reach a cluster: `oc` is test-fake-oc.sh (KUBECONFIG=/dev/null too); the database server is a throwaway
# MariaDB 10.6.20 container; the fixture's volumes are directories in a second container; the registry is a throwaway
# registry:2 on a private podman network. Needs podman (machine started), jq, python3, openssl.
#
#   ops/replatform/test-fixture.sh        exit 0 when every case behaves as expected (a few minutes)
#
# R*: the render (fixture.jq) of a synthetic package shaped like test's, and every refusal; L: the code list.
# C*: check, read-only, and what it refuses. B*: build, with legacy dev's objects, database and grants unchanged, the
# fixture's account confined to its own database, and a second build changing nothing; the restart proof's fixture
# mode. D*: delete, what it refuses, and nothing of the fixture left afterwards.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d "${RG_TEST_DIR:-${TMPDIR:-/tmp}}/fx-test.XXXXXX")
C="fx-db-$$"; V="fx-vol-$$"; REG="fx-reg-$$"; NET="fx-net-$$"
IMG=docker.io/library/mariadb:10.6.20; REGISTRY_IMAGE=docker.io/library/registry:2.8.3; SKOPEO=quay.io/skopeo/stable:v1.16.1
# The volumes' stand-in runs the fixture php image's base (Debian trixie, GNU tar 1.35): tar 1.30 (the MariaDB image's)
# extracts onto a root it doesn't own without complaint, 1.35 refuses, as dev showed on 2026-12-01.
VOL_IMAGE=docker.io/library/debian:trixie-slim
cleanup() {
  podman rm -f "$C" "$V" "$REG" >/dev/null 2>&1 || true; podman network rm "$NET" >/dev/null 2>&1 || true
  chmod -R u+w "$W" 2>/dev/null || true; rm -rf "$W"
}
trap cleanup EXIT
REAL_HOME=$HOME; REAL_PODMAN=$(command -v podman)
mkdir -p "$W/bin"
printf '#!/bin/sh\nHOME=%q exec %q "$@"\n' "$REAL_HOME" "$REAL_PODMAN" > "$W/bin/podman"; chmod 755 "$W/bin/podman"
export HOME="$W/home" KUBECONFIG=/dev/null FAKE_OC="$W/oc" PATH="$W/bin:$PATH"
export RP_LOCAL_PASS_FILE="$W/root.pass" TARGET="local:$C" PROVE_WAIT=5
export FX_PUSH_REGISTRY="$REG:5000" FX_PUSH_AUTH=none FX_PUSH_TLS_VERIFY=false FX_PODMAN_NETWORK="$NET"
export FX_CRON_WAIT_TRIES=1 FX_CRON_WAIT_SECONDS=1
unset LEGACY_TARGET
NS=950003-dev; FX="$HERE/fixture.sh"; LBL=replatform.psa-moodle/fixture
RET="$HOME/Moodle/private-backups/returns"
mkdir -p "$RET" "$FAKE_OC/files"
cp "$HERE/test-fake-oc.sh" "$W/bin/oc"; chmod 755 "$W/bin/oc"
echo "https://api.test.example:6443" > "$FAKE_OC/server"; echo "$REG:5000" > "$FAKE_OC/registry"

# --- assertions ----------------------------------------------------------------------------------------------------------
ok=0; bad=0
expect() {  # expect <pass|fail> <case> <command...>
  local want=$1 name=$2 got; shift 2
  if "$@" > "$W/out.log" 2>&1; then got=pass; else got=fail; fi
  if [ "$got" = "$want" ]; then ok=$((ok + 1)); printf 'ok    %s\n' "$name"
  else bad=$((bad + 1)); printf 'FAIL  %s: expected %s, got %s\n' "$name" "$want" "$got"; tail -25 "$W/out.log" | sed 's/^/      | /'; fi
}
says() {
  if grep -qF -- "$1" "$W/out.log"; then ok=$((ok + 1)); printf 'ok      ...says "%s"\n' "$1"
  else bad=$((bad + 1)); printf 'FAIL    ...output lacks "%s"\n' "$1"; tail -25 "$W/out.log" | sed 's/^/      | /'; fi
}
holds() {  # holds <what> <command...>: the command succeeds
  local what=$1; shift
  if "$@" >/dev/null 2>&1; then ok=$((ok + 1)); printf 'ok      ...%s\n' "$what"
  else bad=$((bad + 1)); printf 'FAIL    ...%s\n' "$what"; fi
}
jqtrue() { jq -e "$2" "$1" >/dev/null; }   # jqtrue <file> <expression>
in_db() { podman exec -i "$C" "$@"; }
in_vol() { podman exec -i "$V" "$@"; }

# --- a synthetic recovery package shaped like test's (runbook §9; the real one is private) --------------------------------
mkimage() {  # <dir> <seed>: a one-layer image in skopeo's dir: layout; prints its digest
  local d=$1 t diffid lsum lsize csum csize
  t=$(mktemp -d "$W/img.XXXXXX"); mkdir -p "$t/root" "$d"
  printf '%s\n' "$2" > "$t/root/seed.txt"
  (cd "$t/root" && COPYFILE_DISABLE=1 tar -cf "$t/layer.tar" seed.txt)
  diffid=$(shasum -a 256 < "$t/layer.tar" | cut -d' ' -f1)
  gzip -n -c "$t/layer.tar" > "$t/layer.tar.gz"
  lsum=$(shasum -a 256 < "$t/layer.tar.gz" | cut -d' ' -f1); lsize=$(wc -c < "$t/layer.tar.gz" | tr -d ' ')
  printf '{"architecture":"arm64","os":"linux","config":{},"rootfs":{"type":"layers","diff_ids":["sha256:%s"]}}' "$diffid" > "$t/config.json"
  csum=$(shasum -a 256 < "$t/config.json" | cut -d' ' -f1); csize=$(wc -c < "$t/config.json" | tr -d ' ')
  cp "$t/layer.tar.gz" "$d/$lsum"; cp "$t/config.json" "$d/$csum"
  printf '{"schemaVersion":2,"mediaType":"application/vnd.docker.distribution.manifest.v2+json","config":{"mediaType":"application/vnd.docker.container.image.v1+json","size":%s,"digest":"sha256:%s"},"layers":[{"mediaType":"application/vnd.docker.image.rootfs.diff.tar.gzip","size":%s,"digest":"sha256:%s"}]}' \
    "$csize" "$csum" "$lsize" "$lsum" > "$d/manifest.json"
  printf 'Directory Transport Version: 1.1\n' > "$d/version"
  echo "sha256:$(shasum -a 256 < "$d/manifest.json" | cut -d' ' -f1)"
}
CONFIG_PHP='<?php  // Moodle configuration file
unset($CFG);
global $CFG;
$CFG = new stdClass();
$CFG->dbtype    = '"'"'mariadb'"'"';
$CFG->dbhost    = $_SERVER['"'"'DB_HOST'"'"'];
$CFG->dbname    = $_SERVER['"'"'DB_NAME'"'"'];
// $CFG->session_redis_auth = '"'"'x'"'"';
$CFG->session_handler_class = '"'"'\core\session\redis'"'"';
// $CFG->session_handler_class = '"'"'\core\session\file'"'"';
$CFG->session_redis_host = $_SERVER['"'"'REDIS_HOST'"'"'];
$CFG->dataroot  = '"'"'/var/www/moodledata'"'"';
require_once(__DIR__ . '"'"'/lib/setup.php'"'"');'
CRON_CONFIG=${CONFIG_PHP/\$CFG->session_handler_class = /\/\/ \$CFG->session_handler_class = }
DEFAULT_CONF='upstream  backend  {
    server   php:9000 max_fails=6 fail_timeout=30s;
    server   php-backup:9000 backup;
}
server {
    listen 8080 default_server;
    root /var/www/html;
    location ~ \.php$ {
        fastcgi_pass             backend;
        include                  fastcgi_params;
    }
}'
CRON_SH='#!/bin/bash
backup_dir="/tmp/file-backups/moodledata"
src_dir="/var/www/moodledata"

mkdir -p "$backup_dir"

while true; do
  /usr/local/bin/php /var/www/html/admin/cli/cron.php >&1

  # Create daily backup if not already done
  today=$(date +"%Y-%m-%d")
  backup_file="${backup_dir}/${today}-moodledata.tar.gz"
  if [ ! -f "$backup_file" ]; then
    echo "Creating backup: $backup_file"
    tar -czf "$backup_file" -C "$src_dir" .
    # Prune old backups, keep only the most recent
    echo "Pruning old backups..."
    ls -1t "$backup_dir"/*-moodledata.tar.gz | tail -n +2 | xargs -r rm --
  fi

  sleep 60
done
'
REDIS_STATS='<?php echo "redis stats";'
make_package() {  # <dir>
  local pk=$1 dphp dweb dcron code
  mkdir -p "$pk/manifests" "$pk/images" "$pk/code"
  dphp=$(mkimage "$pk/images/php" "php $pk"); dweb=$(mkimage "$pk/images/web" "web $pk"); dcron=$(mkimage "$pk/images/cron" "cron $pk")
  jq -n --arg dphp "$dphp" --arg dweb "$dweb" --arg dcron "$dcron" '
    def img($n; $d): "image-registry.openshift-image-registry.svc:5000/950003-test/\($n)-security-patch@\($d)";
    def sref($n; $k): {name: $n, valueFrom: {secretKeyRef: {name: "moodle-secrets", key: $k}}};
    def env($redispw): [{name: "APP_NAME", value: "moodle"}, {name: "SITE_URL", value: "https://moodle-950003-test.example"},
      {name: "DB_HOST", value: "mariadb-galera"}, sref("DB_USER"; "database-user"), sref("DB_PASSWORD"; "database-password"),
      sref("DB_NAME"; "database-name"), {name: "REDIS_HOST", value: "redis-proxy"}, {name: "REDIS_PORT", value: "6450"}]
      + (if $redispw then [{name: "REDIS_PASSWORD", value: "not-a-real-password"}] else [] end);
    def pvc($n; $c): {name: $n, persistentVolumeClaim: {claimName: $c}};
    def cm($n; $c): {name: $n, configMap: {defaultMode: 420, name: $c}};
    def base: {dnsPolicy: "ClusterFirst", restartPolicy: "Always", schedulerName: "default-scheduler", securityContext: {},
      terminationGracePeriodSeconds: 30, imagePullSecrets: [{name: "artifactory-m950-learning"}, {name: "default-dockercfg-x"}]};
    def dep($n; $labels; $spec; $strategy): {apiVersion: "apps/v1", kind: "Deployment", metadata: {name: $n, labels: {template: "moodle"}},
      spec: {progressDeadlineSeconds: 600, replicas: 3, revisionHistoryLimit: 10, selector: {matchLabels: $labels}, strategy: $strategy,
        template: {metadata: {creationTimestamp: null, labels: $labels, annotations: {"kubectl.kubernetes.io/restartedAt": "2026-09-04T16:02:22-07:00"}},
          spec: (base + $spec)}}};
    def rolling: {type: "RollingUpdate", rollingUpdate: {maxSurge: "25%", maxUnavailable: "25%"}};
    {apiVersion: "v1", kind: "List", items: [
      dep("php"; {deployment: "php"}; {
        containers: [{name: "php", image: img("php"; $dphp), imagePullPolicy: "Always", env: env(false),
          ports: [{containerPort: 9000, protocol: "TCP"}], resources: {requests: {cpu: "100m", memory: "128Mi"}, limits: {cpu: "1500m"}},
          terminationMessagePath: "/dev/termination-log", terminationMessagePolicy: "File",
          volumeMounts: [{name: "moodle-config", mountPath: "/var/www/html/config.php", subPath: "config.php"},
            {name: "php-fpm-config", mountPath: "/usr/local/etc/php-fpm.d/zz-docker.conf", subPath: "zz-docker.conf"},
            {name: "redis-stats", mountPath: "/var/www/html/redis-stats.php", subPath: "redis-stats.php"},
            {name: "moodle-data", mountPath: "/var/www/moodledata"}, {name: "moodle-app-data", mountPath: "/var/www/html"},
            {name: "file-backup-data", mountPath: "/tmp/file-backups"}, {name: "moodle-shared", mountPath: "/var/shared"},
            {name: "filecache", mountPath: "/mnt/ramdisk/filecache"}, {name: "moodle-env", mountPath: ".env", subPath: ".env"}]}],
        volumes: [cm("moodle-config"; "moodle-config"), cm("php-fpm-config"; "php-fpm-config"), cm("redis-stats"; "redis-stats"),
          pvc("moodle-data"; "moodle-data"), pvc("moodle-app-data"; "moodle-app-data"), pvc("file-backup-data"; "file-backup-data"),
          pvc("moodle-shared"; "moodle-shared"), cm("php-config"; "php-config"),
          {name: "moodle-env", configMap: {defaultMode: 420, name: "moodle-env", items: [{key: ".env", path: "./.env"}]}},
          {name: "filecache", emptyDir: {}}]}; rolling),
      dep("web"; {deployment: "web"}; {
        containers: [{name: "web", image: img("web"; $dweb), imagePullPolicy: "Always",
          ports: [{containerPort: 8080, protocol: "TCP"}], resources: {requests: {cpu: "25m", memory: "192Mi"}},
          terminationMessagePath: "/dev/termination-log", terminationMessagePolicy: "File",
          volumeMounts: [{name: "moodle-data", mountPath: "/var/www/moodledata"}, {name: "moodle-app-data", mountPath: "/var/www/html"},
            {name: "web-config", mountPath: "/etc/nginx/conf.d/default.conf", subPath: "default.conf"}]}],
        volumes: [pvc("moodle-data"; "moodle-data"), pvc("moodle-app-data"; "moodle-app-data"), cm("web-config"; "web-config-statuslock")]}; rolling),
      dep("cron"; {app: "cron"}; {
        containers: [{name: "cron", image: img("cron"; $dcron), imagePullPolicy: "Always", env: env(true), resources: {},
          terminationMessagePath: "/dev/termination-log", terminationMessagePolicy: "File",
          volumeMounts: [{name: "moodle-data", mountPath: "/var/www/moodledata"}, {name: "moodle-app-data", mountPath: "/var/www/html"},
            {name: "file-backup-data", mountPath: "/tmp/file-backups"}, {name: "moodle-shared", mountPath: "/var/shared"},
            {name: "cron-config", mountPath: "/var/www/html/config.php", subPath: "config.php"},
            {name: "cron-shell", mountPath: "/usr/local/bin/cron.sh", subPath: "cron.sh"}]}],
        volumes: [pvc("moodle-data"; "moodle-data"), pvc("moodle-app-data"; "moodle-app-data"), pvc("file-backup-data"; "file-backup-data"),
          pvc("moodle-shared"; "moodle-shared"), cm("cron-config"; "cron-config"), cm("cron-shell"; "cron-shell")]}; {type: "Recreate"})]}' \
    > "$pk/manifests/deployments.json"
  jq -n --arg config "$CONFIG_PHP" --arg cronconfig "$CRON_CONFIG" --arg conf "$DEFAULT_CONF" --arg cronsh "$CRON_SH" --arg stats "$REDIS_STATS" '
    def cm($n; $d): {apiVersion: "v1", kind: "ConfigMap", metadata: {name: $n}, data: $d};
    {apiVersion: "v1", kind: "List", items: [cm("moodle-config"; {"config.php": $config}), cm("cron-config"; {"config.php": $cronconfig}),
      cm("php-fpm-config"; {"zz-docker.conf": "[www]\nlisten = 9000\nphp_value[session.save_handler] = redis\nphp_value[session.save_path] = tcp://redis-proxy:6379\n"}),
      cm("redis-stats"; {"redis-stats.php": $stats}), cm("moodle-env"; {".env": "APP=moodle\n"}),
      cm("web-config-statuslock"; {"default.conf": $conf}), cm("web-config"; {"default.conf": "unused"}),
      cm("cron-shell"; {"cron.sh": $cronsh}), cm("unrelated"; {"x": "y"})]}' > "$pk/manifests/configmaps.json"
  jq -n '{apiVersion: "v1", kind: "List", items: [
    {kind: "Service", metadata: {name: "php"}, spec: {selector: {deployment: "php"}, ports: [{name: "9000-tcp", port: 9000, protocol: "TCP", targetPort: 9000}], clusterIP: "10.0.0.1"}},
    {kind: "Service", metadata: {name: "php-backup"}, spec: {selector: {deployment: "php"}, ports: [{port: 9000, protocol: "TCP", targetPort: 9000}]}},
    {kind: "Service", metadata: {name: "web"}, spec: {selector: {deployment: "web"}, ports: [{name: "8080-tcp", port: 8080, protocol: "TCP", targetPort: 8080}]}},
    {kind: "Service", metadata: {name: "mariadb-galera"}, spec: {selector: {"app.kubernetes.io/instance": "mariadb-galera", "app.kubernetes.io/name": "mariadb-galera"},
      ports: [{name: "mysql", port: 3306, protocol: "TCP", targetPort: "mysql"}]}}]}' > "$pk/manifests/services.json"
  jq -n 'def pvc($n; $s; $m): {kind: "PersistentVolumeClaim", metadata: {name: $n},
      spec: {accessModes: [$m], storageClassName: "netapp-file-standard", resources: {requests: {storage: $s}}}};
    {apiVersion: "v1", kind: "List", items: [pvc("moodle-app-data"; "2Gi"; "ReadWriteMany"), pvc("moodle-data"; "12Gi"; "ReadWriteMany"),
      pvc("moodle-shared"; "100Mi"; "ReadWriteMany"), pvc("file-backup-data"; "8Gi"; "ReadWriteMany")]}' > "$pk/manifests/persistentvolumeclaims.json"
  jq -n '{apiVersion: "v1", kind: "List", items: [{kind: "Route", metadata: {name: "moodle-web"}, spec: {host: "moodle-950003-test.example", to: {name: "web"}}}]}' \
    > "$pk/manifests/routes.json"
  code=$(mktemp -d "$W/code.XXXXXX"); mkdir -p "$code/lib" "$code/admin/cli"
  printf '%s' "$CONFIG_PHP" > "$code/config.php"; printf '%s' "$REDIS_STATS" > "$code/redis-stats.php"
  echo '<?php // setup' > "$code/lib/setup.php"; echo '<?php $version = 2024100711.03;' > "$code/version.php"
  echo '<?php // cron' > "$code/admin/cli/cron.php"; echo 'generated' > "$code/.env.generated"
  (cd "$code" && COPYFILE_DISABLE=1 tar -czf "$pk/code/code.tar.gz" .)
  (cd "$code" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256) > "$pk/code/code.sha256"
  (cd "$pk" && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 > SHA256SUMS)
}
resum() { (cd "$1" && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 > SHA256SUMS); }
variant() {  # variant <name> <file under manifests> <jq>: a copy of the package with one manifest changed
  local v="$W/pkg-$1"; rm -rf "$v"; cp -R "$W/pkg" "$v"
  jq "$3" "$W/pkg/manifests/$2" > "$v/manifests/$2"; resum "$v"; echo "$v"
}
cmtext() {  # cmtext <name> <ConfigMap> <key> <sed program>: a copy whose ConfigMap key is edited
  local v="$W/pkg-$1"; rm -rf "$v"; cp -R "$W/pkg" "$v"
  jq --arg cm "$2" --arg k "$3" --arg t "$(jq -r --arg cm "$2" --arg k "$3" '.items[] | select(.metadata.name == $cm) | .data[$k]' "$W/pkg/manifests/configmaps.json" | sed "$4")" \
    '(.items[] | select(.metadata.name == $cm) | .data[$k]) = $t' "$W/pkg/manifests/configmaps.json" > "$v/manifests/configmaps.json"
  resum "$v"; echo "$v"
}

echo "== R: the render of a package shaped like test's"
make_package "$W/pkg"
R="$W/render.json"
expect pass "R1 render" sh -c "'$FX' render test '$W/pkg' > '$R'"
holds "19 objects, every one labelled fixture=test, in $NS" jqtrue "$R" \
  '(.objects | length) == 19 and all(.objects[]; .metadata.labels["'"$LBL"'"] == "test" and .metadata.namespace == "'"$NS"'")'
holds "every name is fx-test-*" jqtrue "$R" 'all(.objects[]; .metadata.name | startswith("fx-test-"))'
holds "Deployments fx-test-php/web/cron at 0, pods labelled deployment=<name> + fixture" jqtrue "$R" \
  '[.objects[] | select(.kind == "Deployment") | [.metadata.name, .spec.replicas, (.spec.template.metadata.labels | keys)]]
   == [["fx-test-php", 0, ["deployment", "'"$LBL"'"]], ["fx-test-web", 0, ["deployment", "'"$LBL"'"]], ["fx-test-cron", 0, ["deployment", "'"$LBL"'"]]]'
holds "claims only fx-test-app-data, fx-test-data, fx-test-shared; file-backup-data an emptyDir" jqtrue "$R" \
  '([.objects[] | select(.kind == "Deployment") | .spec.template.spec.volumes[] | .persistentVolumeClaim.claimName // empty] | unique)
     == ["fx-test-app-data", "fx-test-data", "fx-test-shared"]
   and all(.objects[] | select(.kind == "Deployment") | .spec.template.spec.volumes[] | select(.name == "file-backup-data"); .emptyDir == {})'
holds "the database comes from fx-test-moodle-secrets only, legacy's keys" jqtrue "$R" \
  '[.objects[] | select(.kind == "Deployment") | .. | .secretKeyRef? // empty | "\(.name):\(.key)"] | unique
   == ["fx-test-moodle-secrets:database-name", "fx-test-moodle-secrets:database-password", "fx-test-moodle-secrets:database-user"]'
holds "images in this namespace's registry, by the package's digests; no pull secrets" jqtrue "$R" \
  'all(.objects[] | select(.kind == "Deployment") | .spec.template.spec; (.imagePullSecrets == null)
     and all(.containers[]; .image | test("^image-registry.openshift-image-registry.svc:5000/950003-dev/fx-test-(php|web|cron)@sha256:[0-9a-f]{64}$")))'
holds "digests unchanged from the package" test "$(jq -r '[.objects[] | select(.kind == "Deployment") | .spec.template.spec.containers[0].image | sub("^.*@"; "")] | join(" ")' "$R")" \
  = "$(jq -r '[.items[] | .spec.template.spec.containers[0].image | sub("^.*@"; "")] | join(" ")' "$W/pkg/manifests/deployments.json")"
holds "no Redis: REDIS_HOST names nothing, REDIS_PASSWORD gone" jqtrue "$R" \
  '[.objects[] | select(.kind == "Deployment") | .spec.template.spec.containers[].env[]? | select(.name | startswith("REDIS"))]
   == [{name: "REDIS_HOST", value: "no-redis.invalid"}, {name: "REDIS_PORT", value: "6450"}, {name: "REDIS_HOST", value: "no-redis.invalid"}, {name: "REDIS_PORT", value: "6450"}]'
holds "php's config.php: the file session handler, one line changed" test "$(diff <(printf '%s\n' "$CONFIG_PHP") <(jq -r '.objects[] | select(.metadata.name == "fx-test-moodle-config") | .data["config.php"]' "$R") | grep -c '^[<>]')" = 2
holds "...and it is \\core\\session\\file" jqtrue "$R" '.objects[] | select(.metadata.name == "fx-test-moodle-config") | .data["config.php"] | test("\n\\$CFG->session_handler_class = .\\\\core\\\\session\\\\file.;")'
holds "cron's config.php unchanged (its handler is commented out)" test "$(jq -r '.objects[] | select(.metadata.name == "fx-test-cron-config") | .data["config.php"]' "$R")" = "$CRON_CONFIG"
holds "nginx: fx-test-php:9000 the only server, php-backup gone" jqtrue "$R" \
  '.objects[] | select(.metadata.name == "fx-test-web-config-statuslock") | .data["default.conf"] | test("server   fx-test-php:9000 max_fails") and (test("php-backup|[^-]php:9000") | not)'
holds "cron.sh: the loop without the tarball" jqtrue "$R" \
  '.objects[] | select(.metadata.name == "fx-test-cron-shell") | .data["cron.sh"] | test("admin/cli/cron.php") and test("sleep 60") and (test("tar |backup") | not)'
holds "ConfigMaps: the mounted ones and php-config's inert reference; unrelated ones not copied" jqtrue "$R" \
  '[.objects[] | select(.kind == "ConfigMap") | .metadata.name] == ["fx-test-cron-config", "fx-test-cron-shell", "fx-test-moodle-config", "fx-test-moodle-env", "fx-test-php-fpm-config", "fx-test-redis-stats", "fx-test-web-config-statuslock"]
   and any(.objects[] | select(.kind == "Deployment" and .metadata.name == "fx-test-php") | .spec.template.spec.volumes[]; .configMap.name == "fx-test-php-config")'
holds "Services select only fixture pods" jqtrue "$R" \
  '[.objects[] | select(.kind == "Service") | [.metadata.name, .spec.selector.deployment, .spec.selector["'"$LBL"'"], .spec.ports[0].port]] == [["fx-test-php", "fx-test-php", "test", 9000], ["fx-test-web", "fx-test-web", "test", 8080]]'
holds "egress: DNS, Galera 3306, the fixture's own 8080/9000; nothing else" jqtrue "$R" \
  '.objects[] | select(.kind == "NetworkPolicy") | .spec.policyTypes == ["Egress"] and (.spec.egress | length) == 3
   and .spec.egress[1].to == [{podSelector: {matchLabels: {"app.kubernetes.io/instance": "mariadb-galera", "app.kubernetes.io/name": "mariadb-galera"}}}]
   and .spec.egress[2].to == [{podSelector: {matchLabels: {"'"$LBL"'": "test"}}}]'
holds "PVCs 2Gi, 4Gi and 100Mi" jqtrue "$R" '[.objects[] | select(.kind == "PersistentVolumeClaim") | .spec.resources.requests.storage] == ["2Gi", "4Gi", "100Mi"]'
holds "the loader: fixture labels, both volumes, a deadline" jqtrue "$R" \
  '.loader.metadata.name == "fx-test-loader" and .loader.metadata.labels["'"$LBL"'"] == "test" and .loader.spec.activeDeadlineSeconds > 0
   and ([.loader.spec.volumes[].persistentVolumeClaim.claimName] == ["fx-test-app-data", "fx-test-data"])'
holds "nothing points at legacy's objects: every ConfigMap, claim and Secret reference is fx-test-*, no 950003-test image" jqtrue "$R" \
  '([.objects[], .loader | .. | objects | (.configMap?.name, .persistentVolumeClaim?.claimName, .secretKeyRef?.name) | select(. != null)]
    | all(startswith("fx-test-")))
   and ([.objects[] | .. | strings | select(test("950003-test/"))] | length) == 0'
expect pass "R2 the same render twice" sh -c "'$FX' render test '$W/pkg' | cmp - '$R'"
expect fail "R3 another target's package" "$FX" render prod "$W/pkg"; says "not 950003-prod's"
for c in \
  "R4|another Secret|deployments.json|(.items[0].spec.template.spec.containers[0].env[3].valueFrom.secretKeyRef.name) = \"other\"|which the fixture doesn't provide" \
  "R5|a Secret key that isn't the variable's|deployments.json|(.items[0].spec.template.spec.containers[0].env[3].valueFrom.secretKeyRef.key) = \"database-name\"|which the fixture doesn't provide" \
  "R6|envFrom|deployments.json|(.items[1].spec.template.spec.containers[0].envFrom) = [{configMapRef: {name: \"x\"}}]|envFrom" \
  "R7|an unknown volume claim|deployments.json|(.items[1].spec.template.spec.volumes[0].persistentVolumeClaim.claimName) = \"other-data\"|claims other-data" \
  "R8|an image by tag|deployments.json|(.items[1].spec.template.spec.containers[0].image) = \"registry/web:latest\"|isn't pinned by digest" \
  "R9|a secret volume|deployments.json|(.items[2].spec.template.spec.volumes) += [{name: \"s\", secret: {secretName: \"x\"}}]|of a kind the fixture doesn't provide" \
  "R10|an init container|deployments.json|(.items[0].spec.template.spec.initContainers) = [{name: \"i\"}]|init containers" \
  "R11|a mounted ConfigMap the package lacks|deployments.json|(.items[1].spec.template.spec.volumes[2].configMap.name) = \"missing-cm\"|mounted ConfigMaps the package doesn't hold" \
  "R12|two containers|deployments.json|(.items[1].spec.template.spec.containers) += [{name: \"side\", image: (\"x@sha256:\" + (\"0\" * 64))}]|2 containers"; do
  IFS='|' read -r id what file prog msg <<< "$c"
  v=$(variant "$id" "$file" "$prog")
  expect fail "$id refuses $what" "$FX" render test "$v"; says "$msg"
done
v=$(cmtext R13 moodle-config config.php 's/core\\session\\redis/core\\session\\database/')
expect fail "R13 refuses an unknown session handler" "$FX" render test "$v"; says "session_handler_class in a way"
v=$(cmtext R14 web-config-statuslock default.conf 's/    server   php-backup:9000 backup;/    server   redis-proxy:6379;/')
expect fail "R14 refuses another upstream server" "$FX" render test "$v"; says "names other backends: redis-proxy:6379"
v=$(cmtext R15 web-config-statuslock default.conf 's/include                  fastcgi_params;/proxy_pass http:\/\/elsewhere;/')
expect fail "R15 refuses a proxy_pass" "$FX" render test "$v"; says "names other backends: http://elsewhere"
v=$(cmtext R16 cron-shell cron.sh 's/  sleep 60/  curl -s https:\/\/example.org; sleep 60/')
expect fail "R16 refuses a cron.sh it doesn't know" "$FX" render test "$v"; says "cron.sh is not the loop"
v="$W/pkg-R17"; rm -rf "$v"; cp -R "$W/pkg" "$v"; rm -rf "$v/images/web"; resum "$v"
expect fail "R17 refuses a package without an image copy" "$FX" render test "$v"; says "no copy of the web image"
v="$W/pkg-R18"; rm -rf "$v"; cp -R "$W/pkg" "$v"; mkimage "$v/images/web" "another image" >/dev/null; resum "$v"
expect fail "R18 refuses an image copy whose digest isn't the template's" "$FX" render test "$v"; says "holds no copy of container web's image"
echo "== L: the code list a fixture php pod must see"
expect pass "L1 code-list" sh -c "'$FX' code-list test '$W/pkg' > '$W/codelist'"
holds "only config.php differs from the package's list" test "$(diff "$W/pkg/code/code.sha256" "$W/codelist" | grep -c '^[<>]')" = 2
holds "...and config.php's hash is the rendered ConfigMap's" grep -q "^$(jq -j '.objects[] | select(.metadata.name == "fx-test-moodle-config") | .data["config.php"]' "$R" | shasum -a 256 | cut -d' ' -f1)  ./config.php$" "$W/codelist"

# --- legacy dev, its database and the fixture's inputs --------------------------------------------------------------------
echo "== setup: MariaDB 10.6.20 ($C), the volumes' stand-in ($V, Debian trixie), registry:2 ($REG), fake oc"
openssl rand -hex 16 > "$RP_LOCAL_PASS_FILE"
printf 'MARIADB_ROOT_PASSWORD=%s\n' "$(cat "$RP_LOCAL_PASS_FILE")" > "$W/db.env"
podman network create "$NET" >/dev/null
# As dev's Galera (2026-12-07: log_bin=1, log_bin_trust_function_creators=0): an account without SUPER can't create a
# trigger (error 1419), so the fixture's account can't load prod's.
podman run -d --name "$C" --platform linux/arm64 --env-file "$W/db.env" "$IMG" \
  --log-bin=mysql-bin --server-id=1 --log-bin-trust-function-creators=0 >/dev/null
podman run -d --name "$V" --platform linux/arm64 --entrypoint sleep "$VOL_IMAGE" infinity >/dev/null
podman run -d --name "$REG" --network "$NET" "$REGISTRY_IMAGE" >/dev/null
in_vol mkdir -p /fx/code /fx/data; in_vol chmod 0777 /fx/code /fx/data
echo "$V" > "$FAKE_OC/exec-fx-test-loader"
# As on OpenShift: the loader runs as an unprivileged uid that doesn't own the volumes' roots (2026-12-01: extracting
# test's code as that user failed on the archive's `./` entry; root here never did). 1001 stands for the namespace's
# arbitrary uid, which rootless Podman can't map.
echo 1001 > "$FAKE_OC/exec-user-fx-test-loader"
echo "$V:/fx/code" > "$FAKE_OC/pvc-dir-fx-test-app-data"; echo "$V:/fx/data" > "$FAKE_OC/pvc-dir-fx-test-data"
. "$HERE/rp-mariadb-target.sh"
for _ in $(seq 1 90); do admin_sql -e 'SELECT 1' >/dev/null 2>&1 && break; sleep 1; done
echo "   $(admin_sql -N -B -e 'SELECT VERSION()')"
printf '[client]\nuser=root\npassword=%s\n' "$(cat "$RP_LOCAL_PASS_FILE")" | in_db sh -c 'umask 077; cat > /tmp/t.cnf'
admin_sql <<SQL
CREATE DATABASE moodle;
CREATE TABLE moodle.config (id INT PRIMARY KEY, name VARCHAR(64), value TEXT);
INSERT INTO moodle.config VALUES (1, 'version', '2024100715');
CREATE USER 'moodle'@'%' IDENTIFIED BY '$(openssl rand -hex 12)';
GRANT ALL PRIVILEGES ON moodle.* TO 'moodle'@'%';
CREATE DATABASE srcfx;
CREATE TABLE srcfx.config (id INT PRIMARY KEY, name VARCHAR(64), value TEXT);
INSERT INTO srcfx.config VALUES (1, 'version', '2024100711.03'), (2, 'wwwroot', 'https://moodle-950003-test.example');
CREATE TABLE srcfx.course (id INT PRIMARY KEY, fullname VARCHAR(128));
INSERT INTO srcfx.course VALUES (1, 'Site'), (2, 'A course on test');
CREATE TABLE srcfx.course_log (id INT AUTO_INCREMENT PRIMARY KEY, courseid INT);
CREATE DATABASE srcr;
CREATE TABLE srcr.t (id INT PRIMARY KEY);
CREATE PROCEDURE srcr.p() SELECT 1;
CREATE DATABASE srcq;
CREATE TABLE srcq.course (id INT PRIMARY KEY);
CREATE TRIGGER srcq.trg_q BEFORE DELETE ON srcq.course FOR EACH ROW INSERT INTO moodle.config (id, name) VALUES (OLD.id + 100, 'from a fixture');
USE srcfx;
-- As prod's: the trigger was created under another database collation, so mariadb-dump brackets it with
-- ALTER DATABASE lines naming the source database.
ALTER DATABASE srcfx CHARACTER SET latin1 COLLATE latin1_swedish_ci;
CREATE TRIGGER trg_course_delete BEFORE DELETE ON course FOR EACH ROW INSERT INTO course_log (courseid) VALUES (OLD.id);
ALTER DATABASE srcfx CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
SQL
dump() { in_db mariadb-dump --defaults-extra-file=/tmp/t.cnf --single-transaction --quick --no-tablespaces --routines --triggers --events "$@"; }
# Prod's dump names its source, `moodle`, in the lines around its trigger: in dev that is legacy dev's own database.
dump srcfx | sed 's/^ALTER DATABASE `srcfx` /ALTER DATABASE `moodle` /' | gzip > "$W/dump.sql.gz"
dump srcr | gzip > "$W/dump-routine.sql.gz"
gzip -dc "$W/dump.sql.gz" | awk '!d && /^DROP TABLE IF EXISTS/ {print "ALTER DATABASE `moodle` CHARACTER SET latin1 COLLATE latin1_swedish_ci ;"; d = 1} {print}' \
  | gzip > "$W/dump-alter.sql.gz"
dump --databases srcfx | gzip > "$W/dump-databases.sql.gz"
dump srcq | gzip > "$W/dump-qualified.sql.gz"   # its trigger names srcq and legacy's moodle: the account must refuse it
gzip -dc "$W/dump.sql.gz" | sed '$d' | sed '$d' | gzip > "$W/dump-short.sql.gz"
holds "the dump carries a DEFINER=root trigger (as prod's does)" sh -c "gzip -dc '$W/dump.sql.gz' | grep -q 'DEFINER=\`root\`@\`localhost\`.*TRIGGER'"
holds "...bracketed by two ALTER DATABASE \`moodle\` lines (as prod's is)" test "$(gzip -dc "$W/dump.sql.gz" | grep -c '^ALTER DATABASE `moodle` CHARACTER SET')" = 2
holds "the routine dump carries a procedure" sh -c "gzip -dc '$W/dump-routine.sql.gz' | grep -q 'PROCEDURE'"
MOODLE_CS=$(admin_sql -N -B -e "SELECT DEFAULT_CHARACTER_SET_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle'")
make_files() {  # <dest> [skip-lang|skip-secret]: an offsite-copy.sh-shaped copy (parts, manifest, sums)
  local d=$1 s h c; s=$(mktemp -d "$W/src.XXXXXX"); mkdir -p "$d" "$s/secret/key" "$s/lang/en_local"
  for c in "a file" "another file"; do
    h=$(printf '%s' "$c" | shasum -a 1 | cut -d' ' -f1); mkdir -p "$s/filedir/${h:0:2}/${h:2:2}"; printf '%s' "$c" > "$s/filedir/${h:0:2}/${h:2:2}/$h"
  done
  echo key > "$s/secret/key/sodium.key"; chmod 400 "$s/secret/key/sodium.key"
  echo '<?php $string["x"] = "y";' > "$s/lang/en_local/moodle.php"
  [ "${2:-}" = skip-lang ] && rm -rf "$s/lang"
  [ "${2:-}" = skip-secret ] && rm -rf "$s/secret"
  (cd "$s" && COPYFILE_DISABLE=1 tar -cf "$d/part-01.tar" filedir)
  local more=(); for c in secret lang; do if [ -d "$s/$c" ]; then more+=("$c"); fi; done
  (cd "$s" && COPYFILE_DISABLE=1 tar -cf "$d/part-02.tar" ${more[@]+"${more[@]}"})
  (cd "$s" && find . -type f -exec shasum -a 256 {} + | sed -E 's#^([0-9a-f]{64})  (\./)?#\1  #' | LC_ALL=C sort) > "$d/manifest.sha256"
  (cd "$d" && shasum -a 256 part-*.tar > SHA256SUMS.txt)
}
make_files "$W/files"; make_files "$W/files-nolang" skip-lang; make_files "$W/files-nosecret" skip-secret
cp -R "$W/files" "$W/files-bad"; printf 'x' >> "$W/files-bad/part-02.tar"

GAL='{"app.kubernetes.io/instance": "mariadb-galera", "app.kubernetes.io/name": "mariadb-galera"}'
legacy_dev() {  # legacy dev's objects, as 950003-dev holds them (names, labels, selectors, policies, quotas)
  jq -n --argjson g "$GAL" '
  def sref: {name: "DB_NAME", valueFrom: {secretKeyRef: {name: "moodle-secrets", key: "database-name"}}};
  def dep($n; $l; $c): {kind: "Deployment", metadata: {name: $n, labels: {template: "moodle"}},
    spec: {replicas: 1, selector: {matchLabels: $l}, template: {metadata: {labels: $l}, spec: {containers: [{name: $c, env: [sref]}]}}}, status: {readyReplicas: 1}};
  def pod($n; $l): {kind: "Pod", metadata: {name: $n, labels: $l}, spec: {containers: [{name: "x", env: [sref]}]}, status: {phase: "Running"}};
  def np($n; $sel; $types; $extra): {kind: "NetworkPolicy", metadata: {name: $n}, spec: ({podSelector: $sel, policyTypes: $types} + $extra)};
  def quota($n; $scopes; $hard; $used): {kind: "ResourceQuota", metadata: {name: $n}, spec: {scopes: $scopes}, status: {hard: $hard, used: $used}};
  {kind: "List", items: [
    dep("php"; {deployment: "php"}; "php"), dep("web"; {deployment: "web"}; "web"), dep("cron"; {app: "cron"}; "cron"),
    {kind: "StatefulSet", metadata: {name: "mariadb-galera"}, spec: {replicas: 5, selector: {matchLabels: $g}, template: {metadata: {labels: $g}, spec: {containers: [{name: "mariadb-galera"}]}}}},
    pod("php-1"; {deployment: "php"}), pod("web-1"; {deployment: "web"}), pod("cron-1"; {app: "cron"}), pod("mariadb-galera-0"; $g),
    {kind: "Service", metadata: {name: "php"}, spec: {selector: {deployment: "php"}}}, {kind: "Service", metadata: {name: "php-backup"}, spec: {selector: {deployment: "php"}}},
    {kind: "Service", metadata: {name: "web"}, spec: {selector: {deployment: "web"}}}, {kind: "Service", metadata: {name: "mariadb-galera"}, spec: {selector: $g}},
    {kind: "Service", metadata: {name: "redis-proxy"}, spec: {selector: {deployment: "redis-proxy"}}},
    {kind: "Route", metadata: {name: "moodle"}, spec: {to: {name: "web"}}},
    np("allow-all-internal"; {}; ["Ingress"]; {ingress: [{from: [{namespaceSelector: {matchLabels: {environment: "dev", name: "950003"}}}]}]}),
    np("deny-by-default"; {}; ["Ingress"]; {}),
    np("mariadb-galera"; {matchLabels: $g}; ["Ingress", "Egress"]; {ingress: [{ports: [{port: 3306}]}], egress: [{}]}),
    np("psa-moodle-to-elm-mock"; {matchExpressions: [{key: "app.kubernetes.io/instance", operator: "In", values: ["psa-moodle"]},
      {key: "app.kubernetes.io/component", operator: "In", values: ["php", "cron"]}]}; ["Egress"]; {egress: [{ports: [{port: 8080}]}]}),
    {kind: "Secret", metadata: {name: "moodle-secrets"}, data: {"database-name": "bW9vZGxl"}},
    {kind: "ConfigMap", metadata: {name: "moodle-config"}, data: {"config.php": "legacy dev"}},
    quota("compute-long-running-quota"; ["NotTerminating"]; {"requests.cpu": "4", "requests.memory": "32Gi"}; {"requests.cpu": "1415m", "requests.memory": "3848Mi"}),
    quota("compute-time-bound-quota"; ["Terminating"]; {"requests.cpu": "4", "requests.memory": "32Gi"}; {"requests.cpu": "0", "requests.memory": "0"}),
    quota("storage-quota"; []; {"requests.storage": "96Gi", "persistentvolumeclaims": "60"}; {"requests.storage": "62814Mi", "persistentvolumeclaims": "12"}),
    quota("storage-netapp-file-standard-quota"; []; {"netapp-file-standard.storageclass.storage.k8s.io/requests.storage": "96Gi"};
      {"netapp-file-standard.storageclass.storage.k8s.io/requests.storage": "57694Mi"}),
    {kind: "LimitRange", metadata: {name: "default-limits"}, spec: {limits: [{type: "Container", defaultRequest: {cpu: "50m", memory: "256Mi"}}]}}]}'
}
reset_ns() { legacy_dev > "$FAKE_OC/objects.json"; rm -f "$FAKE_OC"/fail-* "$FAKE_OC/cron-ok"; }
mod() { jq "$1" "$FAKE_OC/objects.json" > "$FAKE_OC/o.tmp" && mv "$FAKE_OC/o.tmp" "$FAKE_OC/objects.json"; }
legacy_state() {  # legacy dev as the fixture must leave it: its objects, its database's content and its account's grants
  jq -S -c '[.items[] | select(((.metadata.labels // {})["'"$LBL"'"] // "") == "")]' "$FAKE_OC/objects.json" | shasum -a 256 | cut -d' ' -f1
  admin_sql -N -B -e "CHECKSUM TABLE moodle.config EXTENDED; SHOW GRANTS FOR 'moodle'@'%'; SELECT SCHEMA_NAME FROM information_schema.SCHEMATA ORDER BY 1"
}
mutations() { grep -cE '^oc (create|replace|patch|set|scale|delete|annotate|apply|rollout restart)' "$FAKE_OC/calls.log" || true; }
CHECK=("$FX" check test "$W/pkg" "$W/dump.sql.gz" "$W/files")

echo "== C: check (read-only)"
reset_ns; : > "$FAKE_OC/calls.log"
expect pass "C1 check beside legacy dev" "${CHECK[@]}"; says "ready; check changed nothing"
says "3 tables"; says "1 trigger(s)"; says "no other egress policy selects one"; says "quota storage-quota requests.storage"
holds "check made no change (no mutating oc call)" test "$(mutations)" = 0
holds "...and no fixture database or account" test "$(admin_sql -N -B -e "SELECT (SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME LIKE 'moodle\\_fx\\_%') + (SELECT COUNT(*) FROM mysql.user WHERE User LIKE 'moodle\\_fx\\_%')")" = 0
mod '.items += [{kind: "NetworkPolicy", metadata: {name: "allow-all-egress"}, spec: {podSelector: {}, policyTypes: ["Egress"], egress: [{}]}}]'
expect fail "C2 refuses: an egress policy for every pod would widen the fixture's" "${CHECK[@]}"; says "NetworkPolicy/allow-all-egress also selects fixture Deployment/fx-test-php"
reset_ns; mod '.items += [{kind: "Service", metadata: {name: "stray"}, spec: {selector: {"'"$LBL"'": "test"}}}]'
expect fail "C3 refuses: a live Service would select fixture pods" "${CHECK[@]}"; says "Service/stray selects fixture"
reset_ns; mod '.items += [{kind: "Deployment", metadata: {name: "legacy-ish"}, spec: {selector: {matchLabels: {deployment: "fx-test-web"}}, template: {metadata: {labels: {deployment: "fx-test-web"}}}}}]'
expect fail "C4 refuses: a live Deployment's selector would adopt fixture pods" "${CHECK[@]}"; says "Deployment/legacy-ish selects fixture Deployment/fx-test-web"
reset_ns; mod '.items += [{kind: "ConfigMap", metadata: {name: "fx-test-moodle-config"}, data: {}}]'
expect fail "C5 refuses: an object with a fixture name it didn't make" "${CHECK[@]}"; says "without the fixture label"
reset_ns
expect fail "C6 refuses: not enough free space on a node" env FX_GALERA_RESERVE_KIB=999999999999 "${CHECK[@]}"; says "free space: a node has less"
mod '(.items[] | select(.metadata.name == "storage-quota") | .status.used["requests.storage"]) = "95Gi"'
expect fail "C7 refuses: the quota can't take the PVCs" "${CHECK[@]}"; says "only"
reset_ns
expect fail "C8 refuses a dump that names its database (USE, CREATE DATABASE)" "$FX" check test "$W/pkg" "$W/dump-databases.sql.gz" "$W/files"; says "reach outside its own database"
expect fail "C9 refuses a dump without its footer" "$FX" check test "$W/pkg" "$W/dump-short.sql.gz" "$W/files"; says "footer"
expect fail "C10 refuses files whose part changed" "$FX" check test "$W/pkg" "$W/dump.sql.gz" "$W/files-bad"; says "doesn't match SHA256SUMS.txt"
expect fail "C11 refuses files without secret/" "$FX" check test "$W/pkg" "$W/dump.sql.gz" "$W/files-nosecret"; says "lacks filedir/ or secret/"
expect pass "C11b accepts files without lang/ (test's and prod's lang/ are empty)" "$FX" check test "$W/pkg" "$W/dump.sql.gz" "$W/files-nolang"; says "(0 in lang/)"
mkdir -p "$W/targets"; cp "$HERE"/targets/*.env "$W/targets/"; sed -i '' 's/^LT_DB=.*/LT_DB=moodle/' "$W/targets/fixture-test.env"
expect fail "C12 refuses a bundle that disagrees with the builder" env LT_TARGETS_DIR="$W/targets" "${CHECK[@]}"; says "this builder makes moodle_fx_test"
expect fail "C13 refuses a TARGET other than legacy dev's Galera" env TARGET=galera:950003-test/mariadb-galera-0 "${CHECK[@]}"; says "TARGET must be galera:950003-dev"
mkdir -p "$RET/950003-dev-open-1"; printf 'TARGET_NAME=fixture-test\nDB=moodle_fx_test_bailout\n' > "$RET/950003-dev-open-1/record.env"
echo "2026-12-01T00:00:00Z created" > "$RET/950003-dev-open-1/events.log"
expect fail "C14 refuses while a return into the fixture is open" "${CHECK[@]}"; says "a return into fixture-test is open"
echo "2026-12-01T00:01:00Z closed" >> "$RET/950003-dev-open-1/events.log"
expect pass "C15 ...and passes once it is closed" "${CHECK[@]}"
: > "$FAKE_OC/calls.log"
expect pass "C16 check of the cluster alone, before the dump and files exist" env FX_DUMP_BYTES=419430400 "$FX" check test "$W/pkg" - -
says "SKIP  the dump and the files"; says "the cluster is ready; the dump and the files are still to be checked"
holds "...and it changed nothing" test "$(mutations)" = 0
expect fail "C17 ...but not without the dump's expected size" "$FX" check test "$W/pkg" - -; says "FX_DUMP_BYTES"
expect fail "C18 ...and build never runs without its inputs" env FX_DUMP_BYTES=1 "$FX" build test "$W/pkg" - - --apply; says "only check runs without inputs"
expect fail "C19 refuses an ALTER DATABASE that isn't around a trigger" "$FX" check test "$W/pkg" "$W/dump-alter.sql.gz" "$W/files"; says "ALTER DATABASE outside a trigger block"
expect fail "C20 refuses a routine (only triggers are created for the account)" "$FX" check test "$W/pkg" "$W/dump-routine.sql.gz" "$W/files"; says "not exactly one trigger"
expect fail "C21 refuses a trigger that names another database" "$FX" check test "$W/pkg" "$W/dump-qualified.sql.gz" "$W/files"; says "qualifies a name with something other than OLD or NEW"

echo "== B: build"
reset_ns; : > "$FAKE_OC/calls.log"; before=$(legacy_state)
expect pass "B1 build without --apply is a dry run" "$FX" build test "$W/pkg" "$W/dump.sql.gz" "$W/files"; says "build changed nothing"
holds "...no mutating oc call" test "$(mutations)" = 0
holds "...no fixture database" test "$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle_fx_test'")" = 0
touch "$FAKE_OC/cron-ok"
expect fail "B2a a dump whose trigger names other databases is refused before Galera" "$FX" build test "$W/pkg" "$W/dump-qualified.sql.gz" "$W/files" --apply
says "qualifies a name with something other than OLD or NEW"
holds "...no fixture database" test "$(admin_sql -N -B -e "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle_fx_test'")" = 0
holds "...legacy's moodle untouched" test "$(legacy_state | grep -v '^moodle_fx_test$')" = "$before"
expect pass "B2b delete clears the failed build" "$FX" delete test --apply; says "FIXTURE DELETED (S16)"
holds "...nothing of it left" jqtrue "$FAKE_OC/objects.json" 'all(.items[]; (.metadata.labels["'"$LBL"'"] // "") == "")'
expect pass "B2 build --apply" "$FX" build test "$W/pkg" "$W/dump.sql.gz" "$W/files" --apply
says "fx-test-php: sha256:"; says "read back from the registry"; says "PersistentVolumeClaim/fx-test-shared created"
says "loaded in"; says "the dump's 3 tables and 1 trigger(s), on 1 node(s); tagged loaded"
says "fx-test-app-data: the package's 6 files"; says "fx-test-data: the copy's 4 files"; says "fx-test-loader deleted"
says "read-only checks passed"; says "check 3 code"; says "FIXTURE BUILT"
holds "every rendered object exists with its render hash, plus the Secret; no loader" jqtrue "$FAKE_OC/objects.json" \
  '([.items[] | select(.metadata.labels["'"$LBL"'"] == "test" and .kind != "Pod" and .kind != "Secret") | .metadata.annotations["replatform.psa-moodle/fixture-render"] | select(. != null)] | length) == 19
   and any(.items[]; .kind == "Secret" and .metadata.name == "fx-test-moodle-secrets") and (any(.items[]; .metadata.name == "fx-test-loader") | not)'
holds "Deployments at 1, each with a running pod" jqtrue "$FAKE_OC/objects.json" \
  '[.items[] | select(.kind == "Deployment" and (.metadata.name | startswith("fx-test-"))) | .spec.replicas] == [1, 1, 1]
   and ([.items[] | select(.kind == "Pod" and (.metadata.name | startswith("fx-test-")))] | length) == 3'
for c in php web cron; do
  d=$(jq -r --arg c "$c" '.objects[] | select(.kind == "Deployment" and .metadata.name == "fx-test-\($c)") | .spec.template.spec.containers[0].image | sub("^.*@"; "")' "$R")
  holds "registry holds fx-test-$c at the package's digest" sh -c "podman run --rm --network '$NET' '$SKOPEO' inspect --raw --tls-verify=false 'docker://$REG:5000/$NS/fx-test-$c@$d' | shasum -a 256 | grep -q '^${d#sha256:} '"
done
holds "moodle_fx_test holds the dump's tables, tagged loaded" test "$(admin_sql -N -B -e "SELECT CONCAT(SCHEMA_COMMENT, ' ', (SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = 'moodle_fx_test'))
  FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle_fx_test'")" = "psa-fixture target=test dump=$(shasum -a 256 "$W/dump.sql.gz" | cut -c1-16) state=loaded 3"
says "1 trigger(s) created by the administrator, defined for moodle_fx_test"
holds "legacy's moodle keeps its character set: the dump's ALTER DATABASE \`moodle\` lines never ran" \
  test "$(admin_sql -N -B -e "SELECT DEFAULT_CHARACTER_SET_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = 'moodle'")" = "$MOODLE_CS"
holds "the trigger now belongs to the fixture's account (created by the administrator for it)" test "$(admin_sql -N -B -e "SELECT DEFINER FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'moodle_fx_test'")" = "moodle_fx_test@%"
FXPW=$(jq -r '.items[] | select(.kind == "Secret" and .metadata.name == "fx-test-moodle-secrets") | .data["database-password"] | @base64d' "$FAKE_OC/objects.json")
printf '[client]\nuser=moodle_fx_test\npassword=%s\n' "$FXPW" | in_db sh -c 'umask 077; cat > /tmp/fx.cnf'
holds "the fixture's account reads its own database" in_db mariadb --defaults-extra-file=/tmp/fx.cnf -N -e "SELECT value FROM moodle_fx_test.config WHERE name = 'version'"
holds "...the trigger fires for it (a delete logs a row; rolled back)" test "$(in_db mariadb --defaults-extra-file=/tmp/fx.cnf -N -B -e \
  "START TRANSACTION; DELETE FROM moodle_fx_test.course WHERE id = 2; SELECT COUNT(*) FROM moodle_fx_test.course_log; ROLLBACK;")" = 1
holds "...but the account itself can't create a trigger (error 1419, binary logging as in dev)" sh -c "podman exec -i '$C' mariadb --defaults-extra-file=/tmp/fx.cnf \
  -e 'CREATE TRIGGER moodle_fx_test.trg_x BEFORE INSERT ON moodle_fx_test.course_log FOR EACH ROW SET NEW.courseid = NEW.courseid' 2>&1 | grep -q 'SUPER privilege and binary logging'"
holds "...and can't read legacy's moodle" sh -c "! podman exec -i '$C' mariadb --defaults-extra-file=/tmp/fx.cnf -e 'SELECT * FROM moodle.config' 2>/dev/null"
holds "...or create a database" sh -c "! podman exec -i '$C' mariadb --defaults-extra-file=/tmp/fx.cnf -e 'CREATE DATABASE fx_escape' 2>/dev/null"
holds "the code volume equals the package's list" test "$(in_vol sh -c 'cd /fx/code && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum' | shasum -a 256)" = "$(shasum -a 256 < "$W/pkg/code/code.sha256")"
holds "the data volume equals the copy's manifest, sodium.key still 0400" sh -c "[ \"\$(podman exec '$V' sh -c 'cd /fx/data && find . -type f -exec sha256sum {} +' | sed -E 's#^([0-9a-f]{64})  (\\./)?#\\1  #' | LC_ALL=C sort | shasum -a 256)\" = \"\$(shasum -a 256 < '$W/files/manifest.sha256')\" ] && [ \"\$(podman exec '$V' stat -c %a /fx/data/secret/key/sodium.key)\" = 400 ]"
holds "legacy dev unchanged: objects, moodle's content, its account's grants, the database list but moodle_fx_test" \
  test "$(legacy_state | grep -v '^moodle_fx_test$')" = "$before"
expect pass "B3 a second build --apply changes nothing" "$FX" build test "$W/pkg" "$W/dump.sql.gz" "$W/files" --apply
says "exists, as rendered"; says "already loaded from this dump"; says "already holds the package's code"; says "already holds the copy"; says "FIXTURE BUILT"
holds "...the same objects" test "$(jq '[.items[] | select(.metadata.labels["'"$LBL"'"] == "test")] | length' "$FAKE_OC/objects.json")" = 23
in_vol sh -c 'echo "// half-written" >> /fx/code/version.php'
expect pass "B3b a build after an interrupted code load extracts it again" "$FX" build test "$W/pkg" "$W/dump.sql.gz" "$W/files" --apply
says "fx-test-app-data: the package's 6 files"; says "FIXTURE BUILT"
in_vol sh -c 'echo "<?php // not the package" > /fx/code/extra.php'
expect fail "B3c ...but refuses a code volume holding files the package doesn't have" "$FX" build test "$W/pkg" "$W/dump.sql.gz" "$W/files" --apply
says "it holds other files; delete the fixture first"
in_vol rm -f /fx/code/extra.php
expect fail "B4 a build from another dump refuses (the database isn't that dump's)" "$FX" build test "$W/pkg" "$W/dump-databases.sql.gz" "$W/files" --apply
says "reach outside its own database"
gzip -dc "$W/dump.sql.gz" | sed 's/A course on test/A changed course/' | gzip > "$W/dump-other.sql.gz"
expect fail "B5 a build from another valid dump refuses: delete first" "$FX" build test "$W/pkg" "$W/dump-other.sql.gz" "$W/files" --apply
says "not loaded from this dump: delete the fixture first"
expect fail "B6 restart proof without a target is refused where a fixture exists" "$HERE/restart-proof.sh" "$NS" "$W/pkg"; says "holds a Pass C fixture"
expect pass "B7 restart proof, fixture mode" env LEGACY_TARGET=fixture-test "$HERE/restart-proof.sh" "$NS" "$W/pkg"
says "check 1-2 fx-test-php: template = package"; says "check 3 code: fx-test-php-fake-0 sees the package's 6 files exactly"; says "check 5 cron"
mod '(.items[] | select(.kind == "Deployment" and .metadata.name == "fx-test-web") | .spec.template.spec.containers[0].env) = [{name: "X", value: "drift"}]'
expect fail "B8 the restart proof catches a template that drifted from the package" env LEGACY_TARGET=fixture-test "$HERE/restart-proof.sh" "$NS" "$W/pkg"
says "fx-test-web: live pod template differs"
mod '(.items[] | select(.kind == "Deployment" and .metadata.name == "fx-test-web") | .spec.template.spec.containers[0]) |= del(.env)'
mod '(.items[] | select(.kind == "ConfigMap" and .metadata.name == "fx-test-moodle-config") | .data["config.php"]) += "\n// drift"'
expect fail "B9 the restart proof catches a config.php that isn't the render's" env LEGACY_TARGET=fixture-test "$HERE/restart-proof.sh" "$NS" "$W/pkg"
says "code in fx-test-php-fake-0 differs from the package"
mod '(.items[] | select(.kind == "ConfigMap" and .metadata.name == "fx-test-moodle-config") | .data["config.php"]) |= sub("\n// drift$"; "")'
expect pass "B10 ...and passes again once it is" env LEGACY_TARGET=fixture-test "$HERE/restart-proof.sh" "$NS" "$W/pkg"

echo "== D: delete"
: > "$FAKE_OC/calls.log"
expect pass "D1 delete without --apply is a dry run" "$FX" delete test; says "dry run: would scale fixture-test to 0"
holds "...no mutating oc call" test "$(mutations)" = 0
mkdir -p "$RET/950003-dev-open-2"; printf 'TARGET_NAME=fixture-test\nDB=moodle_fx_test_bailout\n' > "$RET/950003-dev-open-2/record.env"
echo "2026-12-01T01:00:00Z created" > "$RET/950003-dev-open-2/events.log"
expect fail "D2 refuses while a return into the fixture is open" "$FX" delete test --apply; says "still open"
echo "2026-12-01T01:30:00Z committed" >> "$RET/950003-dev-open-2/events.log"
mod '(.items[] | select(.kind == "ConfigMap" and .metadata.name == "moodle-config") | .metadata.labels) = {"'"$LBL"'": "test"}'
expect fail "D3 refuses when something labelled as the fixture isn't named fx-test-*" "$FX" delete test --apply; says "not named fx-test-*"
mod '(.items[] | select(.kind == "ConfigMap" and .metadata.name == "moodle-config")) |= del(.metadata.labels)'
admin_sql -e "ALTER DATABASE moodle_fx_test COMMENT 'someone else'"
expect fail "D4 refuses to drop a moodle_fx_test that isn't tagged as the fixture's" "$FX" delete test --apply; says "isn't tagged as fixture-test's"
admin_sql -e "ALTER DATABASE moodle_fx_test COMMENT 'psa-fixture target=test dump=x state=loaded'"
admin_sql -e "CREATE DATABASE moodle_fx_test_bailout COMMENT 'psa-return id=x attempt=1 nonce=y state=live'; CREATE USER 'moodle_fx_test_import'@'%' IDENTIFIED BY 'x'"
expect pass "D5 delete --apply" "$FX" delete test --apply; says "FIXTURE DELETED (S16)"
holds "nothing labelled or named fx-test-* left" jqtrue "$FAKE_OC/objects.json" \
  'all(.items[]; (.metadata.labels["'"$LBL"'"] // "") == "" and (.metadata.name | startswith("fx-test-") | not))'
holds "no fixture database or account left" test "$(admin_sql -N -B -e "SELECT (SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME LIKE 'moodle\\_fx\\_%') + (SELECT COUNT(*) FROM mysql.user WHERE User LIKE 'moodle\\_fx\\_%')")" = 0
holds "the volumes' stand-ins are empty" test "$(in_vol sh -c 'find /fx/code /fx/data -mindepth 1 | wc -l' | tr -d ' ')" = 0
holds "legacy dev unchanged after the whole cycle" test "$(legacy_state)" = "$before"
expect pass "D6 delete again: nothing to do, and verified" "$FX" delete test --apply; says "FIXTURE DELETED (S16)"
expect pass "D7 check passes again on the clean namespace" "${CHECK[@]}"

echo
echo "passed $ok, failed $bad"
[ "$bad" = 0 ]
