#!/usr/bin/env bash
# Copy a set of paths out of a pod in verified chunks (runbook S12 off-site copy, §13.3, §14.8). Read-only on the cluster:
# only `oc exec` running grep, find, sha256sum and tar in an existing pod.
#
#   [CONTAINER=<name>] [LIST=<file in the pod>] [REQUIRED=<local file>] \
#     offsite-copy.sh <namespace> <pod> <root in pod> <dest dir> <chunk>...
#
#   chunk     a shell glob relative to <root>, expanded IN the pod ('filedir/0*', 'lang', 'secret'); with LIST, an
#             extended regex selecting lines of that in-pod path list instead ('^filedir/0', '^(lang|secret)$').
#             Every path a chunk selects must exist: a glob that matches nothing, a regex that selects nothing, or a
#             listed path that is missing fails the copy (review V1502), however valid the rest of the tar is.
#   REQUIRED  a local file of paths relative to <root>, one per line: the artifacts the set must contain (S12: the
#             database backup, the inventories, lang/, secret/). A file must be in the copy; a directory must have at
#             least one file in it. Each is checked against the source manifest and the copy.
#
# Why: in Pass B run 2 two single `oc exec ... tar` streams of about 130 MiB arrived short with exit status 0, and this
# script's first version measured each chunk with pipelines that hid errors in the pod and compared the copy with that
# same stream (review V1502). Now, for each chunk:
#   1. a SOURCE MANIFEST, read in the pod separately from the copy: the SHA-256 of every file the chunk selects
#      (`find ... -exec sha256sum`, whose own status counts), ended by a trailer with its line count and its own
#      SHA-256, so a manifest that arrives short is caught too;
#   2. the chunk streamed as one tar (`tar -cf - <paths>`; `oc exec` must succeed: tar's own status comes back);
#   3. the chunk counts only when its tar extracts cleanly and the extracted files equal the manifest exactly: the same
#      paths, each with the same SHA-256. Otherwise it is fetched again, up to 3 times (the manifest too).
# Keep chunks to tens of MiB.
# 2026-12-01 (test's Set B copy): one file's 62 MiB stream arrived 0.4 to 1.3 MiB short three times running, with status
# 0, while the same `oc exec` with a pause before the pod's command exits arrived whole every time: whatever is still in
# transit when the command exits is lost. So the pod's commands pause before they exit (OFFSITE_PAUSE seconds, default
# 2); the checks above still decide whether a chunk counts.
#
# Writes <dest>/part-NN.tar, <dest>/manifest.sha256 (the source manifest: private, it names paths) and
# <dest>/SHA256SUMS.txt (the parts); extracts everything into <dest>/verify and checks it against the manifest, REQUIRED
# and, for each file under a filedir/ path, its SHA-1 against its name. Prints counts only, never names; the details of
# anything that failed go to <dest>/failures.txt. Exit 0 only if all of it holds.
set -euo pipefail
NS=${1:?namespace}; POD=${2:?pod}; ROOT=${3:?root in pod}; DEST=${4:?dest dir}; shift 4
[ "$#" -gt 0 ] || { echo "no chunks given" >&2; exit 2; }
umask 077
mkdir -p "$DEST"; [ -z "$(ls -A "$DEST" 2>/dev/null)" ] || { echo "$DEST is not empty" >&2; exit 2; }
c=(); [ -n "${CONTAINER:-}" ] && c=(-c "$CONTAINER")
LIST=${LIST:-}
PAUSE=${OFFSITE_PAUSE:-2}
[[ "$PAUSE" =~ ^[0-9]+$ ]] || { echo "OFFSITE_PAUSE must be a whole number of seconds" >&2; exit 2; }
REQUIRED=${REQUIRED:-}
[ -z "$REQUIRED" ] || [ -s "$REQUIRED" ] || { echo "REQUIRED file $REQUIRED is missing or empty" >&2; exit 2; }
FAIL="$DEST/failures.txt"; : > "$FAIL"

# In the pod: select the chunk's paths ($1 root, $2 chunk, $3 list or empty; $4 the pause before exit) and require
# every one to exist.
# shellcheck disable=SC2016  # expanded by the pod's shell
SELECT='pause=$4
cd "$1" || exit 1
if [ -n "$3" ]; then
  sel=$(grep -E "$2" "$3") || { echo "the regex selects nothing in the list, or the list is unreadable: $2" >&2; exit 3; }
  set -f; IFS="
"; set -- $sel; set +f; unset IFS
else
  eval "set -- $2"
fi
[ "$#" -gt 0 ] || { echo "the chunk selects nothing: $2" >&2; exit 3; }
for p in "$@"; do [ -e "$p" ] || { echo "missing in the pod: $p" >&2; exit 3; }; done
'
# shellcheck disable=SC2016
MANIFEST="$SELECT"'if command -v find >/dev/null 2>&1; then
  m=$(find "$@" -type f -exec sha256sum {} +) || exit 4
else   # no find (Crunchy'"'"'s pgBackRest containers): list with tar, hash each regular file (not links or directories)
  m=$(tar -c -f - "$@" | tar -t -f - | while IFS= read -r f; do [ -f "$f" ] && [ ! -L "$f" ] || continue; sha256sum "$f" || exit 4; done) || exit 4
fi
[ -n "$m" ] || { echo "the chunk selects no files" >&2; exit 3; }
printf "%s\n" "$m"
printf "END %s %s\n" "$(printf "%s\n" "$m" | wc -l | tr -d " ")" "$(printf "%s\n" "$m" | sha256sum | cut -d" " -f1)"
sleep "$pause"'
# shellcheck disable=SC2016
STREAM="$SELECT"'tar -cf - "$@"; rc=$?; sleep "$pause"; exit "$rc"'

remote() { oc exec -n "$NS" "$POD" ${c[@]+"${c[@]}"} -- sh -c "$1" sh "$ROOT" "$2" "$LIST" "$PAUSE"; }
norm() { sed -E 's#^([0-9a-f]{64})  (\./)?#\1  #' | LC_ALL=C sort; }   # "<sha256>  <path>", sorted, no leading ./
manifest_ok() {  # <file>: the trailer is intact and matches the lines before it; strips it
  local last
  last=$(tail -1 "$1")
  [[ "$last" =~ ^END\ ([0-9]+)\ ([0-9a-f]{64})$ ]] || return 1
  sed '$d' "$1" > "$1.body"
  [ "$(grep -c . "$1.body" || true)" = "${BASH_REMATCH[1]}" ] \
    && [ "$(shasum -a 256 < "$1.body" | cut -d' ' -f1)" = "${BASH_REMATCH[2]}" ] || return 1
  norm < "$1.body" > "$1"; rm -f "$1.body"
}
# A source can hold read-only directories (a published backup set is made read-only): extracted as they are, a later part
# can't add to them and rm can't remove them. Make the local copy owner-writable after each extraction.
untar() { tar -C "$1" -xf "$2" && chmod -R u+w "$1"; }
clear_dir() { [ ! -e "$1" ] || { chmod -R u+w "$1" 2>/dev/null || true; rm -rf "$1"; }; }
copy_matches() {  # <dir> <manifest>: the files under <dir> are exactly the manifest's, each with its SHA-256
  [ "$(cd "$1" && find . -type f -exec shasum -a 256 {} + | norm)" = "$(cat "$2")" ]
}

n=0
for chunk in "$@"; do
  n=$((n + 1))
  part=$(printf '%s/part-%02d.tar' "$DEST" "$n"); man=$(printf '%s/manifest-%02d.sha256' "$DEST" "$n")
  ok=0
  for try in 1 2 3; do
    rc=0; remote "$MANIFEST" "$chunk" > "$man" 2>>"$FAIL" || rc=$?   # oc exec returns the pod command's own status
    if [ "$rc" -eq 0 ] && manifest_ok "$man"; then ok=1; break; fi
    if [ "$rc" -eq 3 ] || [ "$rc" -eq 4 ]; then break; fi   # missing or unreadable in the pod: retrying won't help
    echo "chunk $n: try $try, the source manifest didn't arrive intact; retrying" >&2
  done
  [ "$ok" = 1 ] || { echo "chunk $n: no source manifest (a path is missing or unreadable in the pod, or the read failed); details in $FAIL" >&2; exit 1; }
  ok=0
  for try in 1 2 3; do
    clear_dir "$DEST/try"; mkdir "$DEST/try"
    if remote "$STREAM" "$chunk" > "$part" 2>>"$FAIL" && untar "$DEST/try" "$part" 2>>"$FAIL" && copy_matches "$DEST/try" "$man"; then
      ok=1; break
    fi
    echo "chunk $n: try $try didn't arrive intact (stream, tar or manifest mismatch); retrying" >&2
  done
  clear_dir "$DEST/try"
  [ "$ok" = 1 ] || { echo "chunk $n failed 3 times; details in $FAIL" >&2; exit 1; }
done
(cd "$DEST" && shasum -a 256 part-*.tar > SHA256SUMS.txt)
LC_ALL=C sort -u "$DEST"/manifest-*.sha256 > "$DEST/manifest.sha256"; rm -f "$DEST"/manifest-*.sha256

# The whole set: extracted, equal to the source manifest, every REQUIRED artifact present, filedir names = SHA-1.
mkdir "$DEST/verify"
for p in "$DEST"/part-*.tar; do untar "$DEST/verify" "$p"; done
want=$(grep -c . "$DEST/manifest.sha256" || true)
have=$(find "$DEST/verify" -type f | wc -l | tr -d ' ')
fail=0
copy_matches "$DEST/verify" "$DEST/manifest.sha256" || { fail=1; echo "the extracted set differs from the source manifest" >> "$FAIL"; }
req=0; reqok=0
if [ -n "$REQUIRED" ]; then
  while IFS= read -r r || [ -n "$r" ]; do
    r=${r#./}; r=${r%/}; [ -n "$r" ] || continue
    req=$((req + 1))
    if awk -v r="$r" '{p = substr($0, 67)} p == r || index(p, r "/") == 1 {f = 1} END {exit !f}' "$DEST/manifest.sha256"; then
      reqok=$((reqok + 1))
    else
      fail=1; echo "required, not in the copy: $r" >> "$FAIL"
    fi
  done < "$REQUIRED"
fi
bad=0; checked=0
while IFS= read -r -d '' f; do
  checked=$((checked + 1))
  [ "$(shasum -a 1 "$f" | cut -d' ' -f1)" = "$(basename "$f")" ] || { bad=$((bad + 1)); echo "filedir SHA-1 mismatch: ${f#"$DEST/verify/"}" >> "$FAIL"; }
done < <(find "$DEST/verify" -path '*/filedir/*' -type f -print0)
[ "$bad" = 0 ] || fail=1
echo "chunks: $n; files: $want in the source manifest, $have extracted; required: $reqok of $req; filedir SHA-1 checked: $checked, mismatches: $bad"
[ "$fail" = 0 ] && [ "$have" = "$want" ] || { echo "OFF-SITE COPY NOT VERIFIED: details in $FAIL" >&2; exit 1; }
echo "off-site copy verified"
