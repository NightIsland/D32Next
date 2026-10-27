#!/bin/bash
# Snapshot every branch, worktree and uncommitted change into one git bundle in
# the outputs folder (Architect then copies it to the user's Mac).
set -e
cd "$(dirname "$0")/.."
snap() {  # $1 = worktree dir, $2 = ref name
  local T; T=$(mktemp -d)
  GIT_INDEX_FILE=$T/idx git -C "$1" read-tree HEAD
  GIT_INDEX_FILE=$T/idx git -C "$1" add -u 2>/dev/null || true
  # untracked sources only: skip build/obj/out directories and logs
  git -C "$1" ls-files -o --exclude-standard -- rtl sim tools docs fw \
    | grep -v -E '(^|/)(build|obj|out)[^/]*/|\.log$|\.bin$|\.ppm$' \
    | (cd "$1" && GIT_INDEX_FILE=$T/idx xargs -r git add -- 2>/dev/null) || true
  local TREE; TREE=$(GIT_INDEX_FILE=$T/idx git -C "$1" write-tree)
  git update-ref "refs/wip/$2" "$(git -C "$1" commit-tree "$TREE" -p HEAD -m "auto snapshot $(date -u +%FT%TZ)")"
  rm -rf "$T"
}
git worktree list --porcelain | awk '/^worktree /{print $2}' | while read w; do
  snap "$w" "auto-$(basename "$w")"
done
out=/mnt/user-data/outputs/d32next.bundle
git bundle create "$out" --all >/dev/null 2>&1
echo "bundle: $out ($(du -h "$out" | cut -f1)), HEAD $(git log --oneline -1)"
