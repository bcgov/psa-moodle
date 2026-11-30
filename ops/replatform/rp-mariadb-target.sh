# shellcheck shell=bash
# Sourced by the return scripts: how to reach the MariaDB that holds legacy's frozen `moodle`.
#
#   TARGET=galera:<namespace>/<pod>   legacy Galera; admin credentials stay inside the pod (Bitnami password file)
#   TARGET=local:<container>          a local stand-in for rehearsals; root password from $RP_LOCAL_PASS_FILE
#
# Provides:
#   admin_sql [mariadb args]   run SQL from stdin as the database administrator
#   put_file <path>            write stdin to <path> inside the target (mode 600), e.g. a client defaults file
#   target_mariadb [args]      run the mariadb client inside the target with the given arguments, SQL on stdin
#   target_rm <path>           remove a file inside the target
#   each_node_sql <query>      run one read-only query on EVERY node (Galera: each Running pod of the StatefulSet, which
#                              must all be running and all answer); prints "<node><TAB><result>" per node; 1 otherwise.
#                              Legacy php reaches Galera through a Service that spreads connections across nodes, so one
#                              node's processlist is not enough.
#   app_connections <user>     connections of <user> on every node (each_node_sql). Idle (Sleep) ones count too:
#                              legacy runs with dbpersist=0, so a connection means a PHP request or cron run (V1006).
# Nothing here prints a password, and none is passed on a command line.
case "${TARGET:?set TARGET=galera:<ns>/<pod> or local:<container>}" in
  galera:*)
    _ns=${TARGET#galera:}; _ns=${_ns%%/*}; _pod=${TARGET#*/}
    _exec() { oc exec -i -n "$_ns" "$_pod" -c mariadb-galera -- "$@"; }
    admin_sql() { _exec sh -c 'exec mariadb -u"$MARIADB_ROOT_USER" -p"$(cat "$MARIADB_ROOT_PASSWORD_FILE")" "$@"' sh "$@"; }
    ;;
  local:*)
    _c=${TARGET#local:}
    _exec() { podman exec -i "$_c" "$@"; }
    admin_sql() {
      { printf '[client]\nuser=root\npassword=%s\n' "$(cat "${RP_LOCAL_PASS_FILE:?}")"; } | _exec sh -c 'umask 077; cat > /tmp/rp-admin.cnf'
      _exec mariadb --defaults-extra-file=/tmp/rp-admin.cnf "$@"; local s=$?
      _exec rm -f /tmp/rp-admin.cnf; return $s
    }
    ;;
  *) echo "TARGET must be galera:<ns>/<pod> or local:<container>" >&2; exit 2 ;;
esac
put_file() { _exec sh -c 'umask 077; cat > "$1"' sh "$1"; }
target_mariadb() { _exec mariadb "$@"; }
target_rm() { _exec rm -f "$1"; }
each_node_sql() {
  local q=$1 p pods want out
  case "$TARGET" in
    galera:*)
      want=$(oc get sts mariadb-galera -n "$_ns" -o jsonpath='{.spec.replicas}') || return 1
      pods=$(oc get pods -n "$_ns" -l app.kubernetes.io/name=mariadb-galera --field-selector=status.phase=Running -o name) || return 1
      [ -n "$want" ] && [ "$(wc -w <<< "$pods" | tr -d ' ')" = "$want" ] \
        || { echo "galera: $(wc -w <<< "$pods" | tr -d ' ') of ${want:-?} nodes running" >&2; return 1; }
      for p in $pods; do
        out=$(oc exec -i -n "$_ns" "${p#pod/}" -c mariadb-galera -- sh -c \
              'exec mariadb -u"$MARIADB_ROOT_USER" -p"$(cat "$MARIADB_ROOT_PASSWORD_FILE")" -N -B -e "$1"' sh "$q") || return 1
        [ -n "$out" ] || return 1
        printf '%s\t%s\n' "${p#pod/}" "$out"
      done ;;
    local:*) out=$(admin_sql -N -B -e "$q") || return 1; [ -n "$out" ] || return 1; printf '%s\t%s\n' "$_c" "$out" ;;
  esac
}
app_connections() {
  local res
  res=$(each_node_sql "SELECT COUNT(*) FROM information_schema.processlist WHERE user = '$1'") || return 1
  awk -F'\t' '{t += $2} END {print t + 0}' <<< "$res"
}
