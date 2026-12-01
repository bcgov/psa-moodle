#!/usr/bin/env bash
# Local tests for offsite-copy.sh (review V1502). A fake `oc` runs the pod's commands locally against a test tree and
# injects the faults: a stream that arrives short or corrupted with exit status 0 (Pass B run 2), an exec that fails, a
# manifest that arrives short, a path missing or unreadable in the "pod", and the exit race (2026-12-01: output still in
# transit when the pod's command exits is lost). Nothing here can reach a cluster.
#
#   ops/replatform/test-offsite-copy.sh      exit 0 when every case behaves as expected (well under a minute)
#   POD_IMAGE=<image> ops/replatform/test-offsite-copy.sh   the pod's commands run in that image instead (podman),
#                                            e.g. debian:bookworm-slim (dash) or alpine (busybox)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d "${RG_TEST_DIR:-${TMPDIR:-/tmp}}/offsite-test.XXXXXX")
trap 'chmod -R u+w "$W" 2>/dev/null || true; rm -rf "$W"' EXIT
export KUBECONFIG=/dev/null FAKE="$W/fake" PATH="$W/bin:$PATH" POD_DIR="$W/pod" POD_IMAGE=${POD_IMAGE:-}
export OFFSITE_PAUSE=0   # the pause before the pod's commands exit; only the exit-race cases need one
mkdir -p "$W/bin" "$FAKE"
# The exit race: copies its input on, but whatever arrived less than D seconds before end of input (the pod's command
# exiting) is lost, as `oc exec` lost a 62 MiB stream's last MiB on 2026-12-01.
cat > "$FAKE/race.py" <<'PY'
import sys, time
D = float(sys.argv[1]); held = []; out = sys.stdout.buffer; inp = sys.stdin.buffer.raw
while True:
    b = inp.read(65536); now = time.monotonic()
    while held and now - held[0][0] >= D:
        out.write(held.pop(0)[1])
    if not b:
        break
    held.append((now, b))
out.flush()
PY
# The pod has sha256sum; macOS has shasum.
printf '#!/bin/sh\nexec shasum -a 256 "$@"\n' > "$W/bin/sha256sum"; chmod 755 "$W/bin/sha256sum"
cat > "$W/bin/oc" <<'EOF'
#!/usr/bin/env bash
# Fake oc: `oc exec ... -- <command>` runs <command> here. Faults are flag files in $FAKE (the *-once ones are used up).
set -uo pipefail
[ "${1:-}" = exec ] || { echo "fake oc: only exec is supported" >&2; exit 3; }
shift; while [ $# -gt 0 ] && [ "$1" != -- ]; do shift; done; shift
kind=manifest; case "${3:-}" in *"tar -cf"*) kind=stream ;; esac
once() { if [ -f "$FAKE/$1" ]; then rm -f "$FAKE/$1"; return 0; fi; return 1; }
if [ "$kind" = stream ] && once fail-exec-once; then echo "error: injected exec failure" >&2; exit 1; fi
out=$(mktemp "$FAKE/out.XXXXXX")
race=(cat); [ -f "$FAKE/exit-race" ] && race=(python3 -I "$FAKE/race.py" 0.5)
if [ -n "$POD_IMAGE" ]; then podman run --rm -i -v "$POD_DIR:$POD_DIR" "$POD_IMAGE" "$@" | "${race[@]}" > "$out"; rc=${PIPESTATUS[0]}
else "$@" | "${race[@]}" > "$out"; rc=${PIPESTATUS[0]}; fi
if [ "$kind" = stream ] && { once truncate-once || [ -f "$FAKE/truncate-always" ]; }; then
  head -c $(($(wc -c < "$out") / 2)) "$out"; rm -f "$out"; exit 0          # short, with exit status 0
fi
if [ "$kind" = stream ] && once corrupt-once; then
  python3 -I -c 'import sys; p = sys.argv[1]; b = bytearray(open(p, "rb").read()); b[len(b) // 2] ^= 0xFF; open(p, "wb").write(b)' "$out"
fi
if [ "$kind" = manifest ] && once truncate-manifest-once; then head -n 2 "$out"; rm -f "$out"; exit 0; fi
cat "$out"; rm -f "$out"; exit "$rc"
EOF
chmod 755 "$W/bin/oc"

# --- the "pod": a moodledata backup set, a database backup, and its path list ---------------------------------------
POD="$W/pod"; mkdir -p "$POD/lang/en_local" "$POD/secret" "$POD/db"
for _ in 1 2 3 4 5 6; do
  head -c 4096 /dev/urandom > "$W/blob"; s=$(shasum -a 1 "$W/blob" | cut -d' ' -f1)
  mkdir -p "$POD/filedir/${s:0:2}/${s:2:2}"; mv "$W/blob" "$POD/filedir/${s:0:2}/${s:2:2}/$s"
done
echo '<?php $string["thislanguage"] = "English (local)";' > "$POD/lang/en_local/langconfig.php"
head -c 64 /dev/urandom > "$POD/secret/key"
echo "backup-label=20261130-000000F" > "$POD/db/backup.info"
head -c 204800 /dev/urandom > "$POD/db/base.tar"
(cd "$POD" && find filedir -type f; printf 'lang\nsecret\ndb\n') > "$POD/list.txt"
printf 'lang\nsecret/\ndb/backup.info\ndb/base.tar\n' > "$W/required.txt"
OC="$HERE/offsite-copy.sh"

ok=0; bad=0; k=0
run() {  # run <pass|fail> <case> [VAR=value ...] -- <chunks...>: a fresh destination each time
  local want=$1 name=$2 got; shift 2
  local env=(); while [ "$1" != -- ]; do env+=("$1"); shift; done; shift
  k=$((k + 1)); DEST="$W/dest-$k"
  if env ${env[@]+"${env[@]}"} "$OC" ns pod "$POD" "$DEST" "$@" > "$W/out.log" 2>&1; then got=pass; else got=fail; fi
  if [ "$got" = "$want" ]; then ok=$((ok + 1)); printf 'ok    %s\n' "$name"
  else bad=$((bad + 1)); printf 'FAIL  %s: expected %s, got %s\n' "$name" "$want" "$got"; sed 's/^/      | /' "$W/out.log" | tail -15; fi
}
says() {  # says <text> [file]: the last run's output (or <file>) contains it
  local f=${2:-$W/out.log}
  if grep -qF -- "$1" "$f" 2>/dev/null; then ok=$((ok + 1)); printf 'ok      ...says "%s"\n' "$1"
  else bad=$((bad + 1)); printf 'FAIL    ...lacks "%s"\n' "$1"; tail -15 "$W/out.log" | sed 's/^/      | /'; fi
}
L="LIST=$POD/list.txt"; R="REQUIRED=$W/required.txt"

echo "== a whole set, by path list"
run pass "the set: filedir, lang, secret, the database backup; every file against the source manifest" "$L" "$R" -- '^filedir/' '^(lang|secret|db)$'
says "files: 10 in the source manifest, 10 extracted; required: 4 of 4; filedir SHA-1 checked: 6, mismatches: 0"
says "off-site copy verified"
[ -s "$DEST/manifest.sha256" ] && [ -s "$DEST/SHA256SUMS.txt" ] && ok=$((ok + 1)) || { bad=$((bad + 1)); echo "FAIL    ...manifest or part sums missing"; }

echo "== missing artifacts fail, however valid the tar"
run fail "Codex's repro: one existing and one nonexistent artifact (globs)" -- 'lang' 'nonexistent'
says "missing in the pod: nonexistent" "$DEST/failures.txt"
victim=$(grep -m1 '^filedir/' "$POD/list.txt"); mv "$POD/$victim" "$W/victim"
run fail "a listed file missing in the pod" "$L" -- '^filedir/'
says "missing in the pod: $victim" "$DEST/failures.txt"
mv "$W/victim" "$POD/$victim"
run fail "a regex that selects nothing" "$L" -- '^nothing'
says "selects nothing" "$DEST/failures.txt"
printf 'lang\ndb/missing.info\n' > "$W/required-missing.txt"
run fail "a REQUIRED artifact the chunks don't cover" "$L" "REQUIRED=$W/required-missing.txt" -- '^(lang|secret|db)$'
says "required: 1 of 2"
says "required, not in the copy: db/missing.info" "$DEST/failures.txt"
if [ -z "$POD_IMAGE" ]; then   # root in a container reads anything
  chmod 000 "$POD/secret/key"
  run fail "a file unreadable in the pod (no retries: it won't change)" "$L" -- '^secret$'
  says "no source manifest"
  chmod 600 "$POD/secret/key"
fi

echo "== faults in transit are caught and retried"
touch "$FAKE/truncate-once"
run pass "a stream that arrives short with exit status 0 (Pass B run 2)" "$L" -- '^db$'
says "didn't arrive intact"
touch "$FAKE/corrupt-once"
run pass "a stream corrupted in transit" "$L" -- '^db$'
says "didn't arrive intact"
touch "$FAKE/fail-exec-once"
run pass "an exec that fails" "$L" -- '^db$'
says "didn't arrive intact"
touch "$FAKE/truncate-manifest-once"
run pass "a source manifest that arrives short" "$L" -- '^db$'
says "the source manifest didn't arrive intact; retrying"
touch "$FAKE/truncate-always"
run fail "a stream that never arrives whole" "$L" -- '^db$'
says "failed 3 times"
rm -f "$FAKE/truncate-always"
touch "$FAKE/exit-race"
run fail "the exit race without a pause: the output still in transit at exit is lost (2026-12-01)" "$L" OFFSITE_PAUSE=0 -- '^db$'
says "no source manifest"
run pass "the exit race with a pause before exit: manifests and streams arrive whole" "$L" "$R" OFFSITE_PAUSE=1 -- '^filedir/' '^(lang|secret|db)$'
says "files: 10 in the source manifest, 10 extracted; required: 4 of 4; filedir SHA-1 checked: 6, mismatches: 0"
rm -f "$FAKE/exit-race"
run fail "a pause that isn't a whole number of seconds is refused" OFFSITE_PAUSE=1.5 -- 'lang'
says "OFFSITE_PAUSE must be a whole number of seconds"

echo "== content and destination"
victim=$(grep -m1 '^filedir/' "$POD/list.txt"); head -c 4096 /dev/urandom > "$POD/$victim"
run fail "a filedir file whose content isn't its name" "$L" -- '^filedir/'
says "mismatches: 1"
mkdir -p "$W/dest-busy"; touch "$W/dest-busy/x"
if "$OC" ns pod "$POD" "$W/dest-busy" 'lang' > "$W/out.log" 2>&1; then bad=$((bad + 1)); echo "FAIL  a non-empty destination was used"
else ok=$((ok + 1)); echo "ok    a non-empty destination is refused"; fi

echo
echo "passed $ok, failed $bad"
[ "$bad" -eq 0 ]
