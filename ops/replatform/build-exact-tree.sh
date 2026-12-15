#!/usr/bin/env bash
# Build a target's exact Moodle code tree from public commits and prove it is the recorded one (runbook C10, C13).
# A legacy environment (dev, test, prod) must equal the code copied from its legacy pods; a release target (kind
# "release", e.g. release-4.5.17) must equal the tree recorded from its first reviewed build.
#
#   build-exact-tree.sh build <env> <out dir>     clone core + add-ons at exact-code.json's commits, apply the overlay,
#                                                 drop the excluded paths, and refuse unless the tree hash matches;
#                                                 then apply any recorded hotfixes (H1) and check hotfix_tree_sha256
#   build-exact-tree.sh hash  <env> <sha256 list> the tree hash of a checksum list made the same way, e.g. the list taken
#                                                 from a legacy pod (`find . -type f -print0 | LC_ALL=C sort -z |
#                                                 xargs -0 sha256sum`), to record or recheck tree_sha256
#
# Tree hash: SHA-256 of the checksum list (`<sha256>  ./<path>`, paths in C-locale order), after removing .git
# metadata, the excluded top-level entries and paths, and (where legacy's build stripped them) .gitignore files.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
J="$HERE/exact-code.json"
MODE=${1:?build|hash}; ENVN=${2:?env}
jq -e --arg e "$ENVN" '.environments[$e]' "$J" >/dev/null || { echo "no environment $ENVN in exact-code.json" >&2; exit 2; }
cfg() { jq -r --arg e "$ENVN" ".environments[\$e]$1" "$J"; }
KIND=$(cfg '.kind // "legacy"')
if [ "$KIND" = release ]; then WHAT="the recorded release tree"; else WHAT="legacy's code"; fi

# Filter a checksum list on stdin with the agreed exclusions; print the tree hash.
tree_hash() {
  local strip; strip=$(cfg .strip_gitignore)
  awk -v tops="$(jq -r '.exclude_top_level | join(" ")' "$J")" -v paths="$(jq -r '.exclude_paths | join(" ")' "$J")" \
      -v strip="$strip" '
    BEGIN { n = split(tops, t, " "); m = split(paths, q, " ") }
    {
      p = substr($0, 67)                                   # after "<64 hex>  "
      if (p ~ /\/\.git(\/|$)/) next
      if (strip == "true" && p ~ /(^|\/)\.gitignore$/) next
      for (i = 1; i <= n; i++) if (p == "./" t[i] || index(p, "./" t[i] "/") == 1) next
      for (i = 1; i <= m; i++) if (p == "./" q[i] || index(p, "./" q[i] "/") == 1) next
      print
    }' | sha256sum | cut -d' ' -f1
}

if [ "$MODE" = hash ]; then tree_hash < "${3:?sha256 list}"; exit 0; fi
[ "$MODE" = build ] || { echo "build|hash" >&2; exit 2; }

OUT=${3:?out dir}
[ ! -e "$OUT" ] || [ -z "$(ls -A "$OUT")" ] || { echo "$OUT must be empty" >&2; exit 1; }
fetch() { # dir repo commit
  mkdir -p "$1"; git -C "$1" init -q; git -C "$1" remote add origin "$2"
  git -C "$1" fetch -q --depth 1 origin "$3"; git -C "$1" checkout -q FETCH_HEAD
  git -C "$1" submodule -q update --init --recursive --depth 1
  [ "$(git -C "$1" rev-parse HEAD)" = "$3" ] || { echo "$2: got $(git -C "$1" rev-parse HEAD), wanted $3" >&2; exit 1; }
}
fetch "$OUT" "$(jq -r .core_repo "$J")" "$(cfg .core_commit)"
echo "core $(cfg .core_commit | cut -c1-12)"
while IFS=$'\t' read -r path repo commit; do
  rm -rf "${OUT:?}/$path"; fetch "$OUT/$path" "$repo" "$commit"; echo "$path ${commit:0:12}"
done < <(cfg '.addons[] | [.path, .repo, .commit] | @tsv')
(cd "$HERE/../.." && cp -R "$(cfg .overlay)/." "$OUT/")
find "$OUT" -name .git -prune -exec rm -rf {} +
[ "$(cfg .strip_gitignore)" = true ] && find "$OUT" -name .gitignore -type f -delete
for p in $(jq -r '.exclude_paths[]' "$J"); do rm -rf "${OUT:?}/$p"; done

want=$(cfg .tree_sha256)
have=$(cd "$OUT" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | tree_hash)
echo "tree hash $have"
if [ -z "$want" ]; then
  if [ "$KIND" = release ]; then echo "exact-code.json has no tree_sha256 for $ENVN: review this build, then record the hash above" >&2
  else echo "exact-code.json has no tree_sha256 for $ENVN: record it from the legacy copy first" >&2; fi
  exit 1
fi
[ "$have" = "$want" ] || { echo "MISMATCH: $ENVN tree is not $WHAT (want $want): refusing" >&2; exit 1; }
echo "$ENVN: the tree equals $WHAT ($(cfg .release))"

# Recorded hotfixes (runbook S7, H1): reviewed patches applied on top of the tree just proven, each to one add-on
# directory, exactly (no fuzz). They may not touch version.php or db/, so every version and the schema stay the tree's
# own and the return path (§14, reverse-version-check) is unaffected. The result must equal hotfix_tree_sha256.
if [ "$(cfg '.hotfixes // [] | length')" -gt 0 ]; then
  ROOT=$(cd "$HERE/../.." && pwd)
  while IFS=$'\t' read -r id path patchfile; do
    p="$ROOT/$patchfile"
    [ -f "$p" ] || { echo "hotfix $id: no patch file $patchfile" >&2; exit 1; }
    if sed -nE 's#^(\+\+\+|---) ([ab]/)?([^[:space:]]+).*#\3#p' "$p" | grep -E '(^|/)version\.php$|^db/'; then
      echo "hotfix $id touches version.php or db/: not allowed (it would change versions or the schema): refusing" >&2
      exit 1
    fi
    patch -p1 -N -F0 -s -d "$OUT/$path" -i "$p" || { echo "hotfix $id does not apply exactly to $path: refusing" >&2; exit 1; }
    echo "hotfix $id applied to $path ($(sha256sum "$p" | cut -c1-12))"
  done < <(cfg '.hotfixes[] | [.id, .path, .patch] | @tsv')
  want=$(cfg '.hotfix_tree_sha256 // ""')
  have=$(cd "$OUT" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | tree_hash)
  echo "tree hash with hotfixes $have"
  [ -n "$want" ] || { echo "exact-code.json has no hotfix_tree_sha256 for $ENVN: record it after review" >&2; exit 1; }
  [ "$have" = "$want" ] || { echo "MISMATCH: $ENVN tree with hotfixes is not the reviewed one (want $want): refusing" >&2; exit 1; }
  echo "$ENVN: $WHAT plus the recorded hotfixes ($(cfg '.hotfixes | map(.id) | join(", ")'))"
fi
